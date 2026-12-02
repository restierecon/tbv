#!/bin/bash

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=tests/lib.sh
. "$HERE/../../../tests/lib.sh"

chat() {
  local dir="$1" prompt="$2" ep="${3:-cli}" flags=()
  [ -z "${4:-}" ] || flags=("$4")
  jq -n --arg p "$prompt" --arg c "$dir" '{hook_event_name: "UserPromptSubmit", prompt: $p, cwd: $c}' \
    | env -u CLAUDE_CODE_REMOTE CLAUDE_CODE_ENTRYPOINT="$ep" "$chatfake/claude" "${flags[@]}" -c "\"\$0\"; exit \$?" "$ROOT/scripts/approve-chat.sh"
}
diff_case() {
  local id="$1" file="$2" text="$3" hazards="${4:-[]}" p
  add_slice "$drepo" "$(risk_slice "$id" "$(dims 1 1 0 1 1)" '[]' "$hazards")"
  mkdir -p "$drepo/$(dirname "$file")"
  slice_change "$drepo" "$id" "$text" "$file"
  p=$(pid_of "$drepo" "$id")
  lg "$drepo" "$id" gate PASS --patch-id "$p"
  lg "$drepo" "$id" reviewer APPROVED --patch-id "$p" --evidence unit-test-verified
  rg "$drepo" check "$id" merge
}
expect_lift() {
  local desc="$1" want="$2" out
  shift 2
  out=$(diff_case "$@")
  if [ -z "$want" ]; then
    if echo "$out" | grep -q "^RISK: PASS merge" && ! echo "$out" | grep -q "^NOTE: the diff raises"; then ok "$desc"; else bad "$desc" "$out"; fi
  elif [ "$want" = same ]; then
    if echo "$out" | grep -q "^RISK: " && ! echo "$out" | grep -q "^NOTE: the diff raises"; then ok "$desc"; else bad "$desc" "$out"; fi
  elif echo "$out" | grep -q "^NOTE: the diff raises .* to $want " && echo "$out" | grep -q "^RISK: FAIL merge .* class=$want "; then
    ok "$desc"
  else
    bad "$desc" "$out"
  fi
}

echo "== risk-gate.sh — deterministic scoring, class boundaries and overrides =="
for c in "0 0 0 0 0:low 0" "0 0 0 2 4:low 20" "0 0 0 4 3:moderate 21" "0 0 3 4 3:moderate 40" \
         "0 0 3 3 4:elevated 41" "0 3 3 3 4:elevated 60" "1 3 3 1 4:high 61" "4 3 3 1 4:high 80" "3 3 3 4 4:critical 81"; do
  read -r a b cc d e <<<"${c%%:*}"
  expect_class "boundary: dimensions ${c%%:*} score ${c##* } → ${c#*:}" "$(risk_slice S100 "$(dims "$a" "$b" "$cc" "$d" "$e")")" "${c#*:}"
done
low=$(risk_slice S101 "$(dims 1 1 0 1 1)")
first=$("$RISK_GATE" score <<<"$low"); second=$("$RISK_GATE" score <<<"$low")
reordered=$(jq -cS '.risk.dimensions |= (to_entries | reverse | from_entries)' <<<"$low")
third=$("$RISK_GATE" score <<<"$reordered")
if [ -n "$first" ] && [ "$first" = "$second" ] && [ "$first" = "$third" ]; then
  ok "scoring is deterministic: same slice, same key order or not → same score, class and hash"
else
  bad "scoring is deterministic: same slice, same key order or not → same score, class and hash" "$first | $third"
fi
expect_class "a low score with a data-loss hazard is critical" \
  "$(risk_slice S102 "$(dims 1 1 0 1 1)" '[]' '["data-loss"]')" "critical 19"
expect_class "a low score with a destructive-op hazard is critical" \
  "$(risk_slice S102 "$(dims 1 1 0 1 1)" '[]' '["destructive-op"]')" "critical 19"
expect_class "security rated 4 is at least high" "$(risk_slice S102 "$(dims 0 0 4 0 0)")" "high 25"
expect_class "reversibility rated 4 is at least high" "$(risk_slice S102 "$(dims 0 4 0 0 0)")" "high 25"
expect_class "an auth trigger raises security to 4, so an auth slice is at least high" \
  "$(risk_slice S102 "$(dims 1 1 0 1 1)" '["auth"]')" "high 44"
expect_class "a user-input trigger raises security to 2" "$(risk_slice S102 "$(dims 1 1 0 1 1)" '["user-input"]')" "moderate 31"
deleting=$(jq -c '.acceptance_criteria = ["the shopper can delete a saved cart"]' <<<"$low")
out=$("$RISK_GATE" score <<<"$deleting" 2>&1); status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "the criteria mention data-loss"; then
  ok "criteria that mention deleting must declare data-loss or rule it out"
else
  bad "criteria that mention deleting must declare data-loss or rule it out" "exit $status: $out"
fi
expect_class "a hazard ruled out with a reason leaves the score in charge" \
  "$(jq -c '.risk.ruled_out = {"data-loss": "a soft delete the shopper can undo for 30 days"}' <<<"$deleting")" "low 19"
for bad_case in '.risk.score = 5:hand-set score' '.risk.class = "low" | .risk.hazards = ["money"]:hand-set class' \
                'del(.risk.rollback):missing rollback' '.risk.rollback = "n/a":placeholder rollback' \
                '.risk.hazards = ["data-loss"] | del(.risk.safeguards):critical without safeguards' \
                'del(.risk.scope.files):missing scope files' '.risk.dimensions.security = 5:dimension out of range' \
                'del(.risk):missing assessment' '.risk.scope.files = ["*"]:a catch-all scope'; do
  status=0; out=$(jq -c "${bad_case%%:*}" <<<"$low" | "$RISK_GATE" score 2>&1) || status=$?
  if [ "$status" -eq 1 ] && echo "$out" | grep -q '^RISK: INVALID'; then ok "invalid: ${bad_case##*:}"; else bad "invalid: ${bad_case##*:}" "exit $status: $out"; fi
done

echo "== risk-gate.sh — thresholds come from a human-only policy file =="
rrepo=$(make_repo)
echo '{"thresholds": {"moderate": 20}}' > "$rrepo/vault/risk-policy.json"
got=$(cd "$rrepo" && "$RISK_GATE" score <<<"$(risk_slice S103 "$(dims 0 0 0 2 4)")" | sed -n 's/^RISK: [^ ]* class=\([a-z]*\) score=\([0-9]*\).*/\1 \2/p')
if [ "$got" = "moderate 20" ]; then ok "vault/risk-policy.json moves a threshold"; else bad "vault/risk-policy.json moves a threshold" "$got"; fi
for policy in '{"thresholds": {"moderate": 50}}@@thresholds that do not rise' \
              '{"weights": {"blast_radius": 50}}@@weights that do not add to 100' 'nope@@a policy that is not JSON'; do
  printf '%s' "${policy%@@*}" > "$rrepo/vault/risk-policy.json"
  status=0; (cd "$rrepo" && "$RISK_GATE" score <<<"$low" >/dev/null 2>&1) || status=$?
  if [ "$status" -eq 2 ]; then ok "fails closed on ${policy#*@@}"; else bad "fails closed on ${policy#*@@}" "exit $status"; fi
done
rm -rf "$rrepo"

echo "== risk-gate.sh — the gate runs before any builder, and again before any merge =="

LOW=$(risk_slice S001 "$(dims 1 1 0 1 1)")
NOASSESS=$(jq -c '.id = "S004" | del(.risk)' <<<"$LOW")
HIGH=$(risk_slice S002 "$(dims 2 1 1 2 1)" '["auth"]' '["auth"]' | jq -c '.title = "Admin can reset a password" | .acceptance_criteria = ["an admin resets a password"]')
CRIT=$(risk_slice S003 "$(dims 1 1 0 1 1)" '[]' '["data-loss"]' | jq -c '.acceptance_criteria = ["the shopper can delete a saved cart"]')
repo=$(make_risk_repo "[$LOW, $HIGH, $CRIT, $NOASSESS]")

status=0; out=$(rg "$repo" check S001 build) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "no recorded risk assessment"; then ok "an unrecorded assessment blocks the build"; else bad "an unrecorded assessment blocks the build" "$out"; fi
expect_block "a builder can't spawn before its slice's risk is recorded" spawn_in "$repo" "$(brief S001 low)"
out=$(cd "$repo" && "$SESSION_START" </dev/null 2>&1)
if echo "$out" | grep -q "risk gate" && echo "$out" | grep -q "S004 · no valid risk assessment" && echo "$out" | grep -q "S001 · assessment not recorded"; then
  ok "session-start lists slices the risk gate is holding"
else
  bad "session-start lists slices the risk gate is holding" "$out"
fi
rg "$repo" assess S001 >/dev/null; rg "$repo" assess S002 >/dev/null; rg "$repo" assess S003 >/dev/null
if tail -3 "$repo/vault/log.jsonl" | jq -se 'map(.event == "risk" and (.score | type) == "number" and (.hash | length) == 12) | all' >/dev/null \
   && tail -3 "$repo/vault/log.jsonl" | jq -se 'map(.verdict) == ["low", "high", "critical"]' >/dev/null; then
  ok "assess records score, class and assessment hash in log.jsonl"
else
  bad "assess records score, class and assessment hash in log.jsonl" "$(tail -3 "$repo/vault/log.jsonl")"
fi
before=$(wc -l < "$repo/vault/log.jsonl")
rg "$repo" assess S001 >/dev/null
if [ "$(wc -l < "$repo/vault/log.jsonl")" -eq "$before" ]; then ok "re-assessing an unchanged slice records nothing new"; else bad "re-assessing an unchanged slice records nothing new" "grew"; fi
status=0; out=$(rg "$repo" assess S004) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "no risk assessment"; then ok "a slice without an assessment can't be recorded"; else bad "a slice without an assessment can't be recorded" "$out"; fi
expect_block "a builder for a slice with no assessment is blocked" spawn_in "$repo" "$(brief S004 low)"
expect_allow "a low-risk builder spawns with a matching RISK line" spawn_in "$repo" "$(brief S001 low)"
expect_block "a builder brief whose RISK line understates the class is blocked" spawn_in "$repo" "$(brief S002 low)"
expect_block "a builder brief with no RISK line is blocked" spawn_in "$repo" "$(brief S001 low | sed '/^RISK:/d')"
expect_allow "a high-risk builder may start (humans approve its merge, not its start)" spawn_in "$repo" "$(brief S002 high)"
expect_block "a high-risk builder can't drop to sonnet" spawn_in "$repo" "$(brief S002 high)" sonnet
expect_block "a high-risk builder can't drop to the economy tier under any tool's name for it" spawn_in "$repo" "$(brief S002 high)" fast
expect_allow "a high-risk builder may name the session model explicitly" spawn_in "$repo" "$(brief S002 high)" inherit
expect_allow "a low-risk builder may run on sonnet" spawn_in "$repo" "$(brief S001 low)" sonnet
status=0; out=$(rg "$repo" check S003 build) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "tbv approve S003"; then ok "a critical slice stops before building, naming the authorization"; else bad "a critical slice stops before building, naming the authorization" "$out"; fi
expect_block "a critical builder can't spawn without a human authorization" spawn_in "$repo" "$(brief S003 critical)"
chatfake=$(mktemp -d); ln -s "$(command -v bash)" "$chatfake/claude"
out=$(chat "$repo" "please review the plan")
if [ -z "$out" ]; then ok "the chat hook lets an ordinary message through untouched"; else bad "the chat hook lets an ordinary message through untouched" "$out"; fi
out=$(chat "$repo" "tbv approve")
if [ "$(jq -r .decision <<<"$out")" = block ] && jq -r .reason <<<"$out" | grep -q "S003 · authorize (critical)"; then
  ok "tbv approve in chat lists what waits on the human and never reaches the model"
else
  bad "tbv approve in chat lists what waits on the human and never reaches the model" "$out"
fi
out=$(chat "$repo" "tbv approve S003" | jq -r .reason)
code=$(printf '%s\n' "$out" | sed -n 's/^To approve, send:  tbv approve S003 \([0-9a-f]*\)$/\1/p')
if [ -n "$code" ] && echo "$out" | grep -q -- "--- change brief ---" && echo "$out" | grep -q "the shopper can delete a saved cart"; then
  ok "tbv approve <ID> in chat shows the change brief and a code bound to it"
else
  bad "tbv approve <ID> in chat shows the change brief and a code bound to it" "$out"
fi
lines_before=$(wc -l < "$repo/.git/tbv/approvals.jsonl" 2>/dev/null || echo 0)
out=$(chat "$repo" "tbv approve S003 abc123" | jq -r .reason)
if echo "$out" | grep -q "does not match" && [ "$(wc -l < "$repo/.git/tbv/approvals.jsonl" 2>/dev/null || echo 0)" -eq "$lines_before" ]; then
  ok "a chat approval with the wrong code records nothing"
else
  bad "a chat approval with the wrong code records nothing" "$out"
fi
out=$(chat "$repo" "tbv approve S003 $code" sdk-ts | jq -r .reason)
if echo "$out" | grep -q "surely yours" && [ "$(wc -l < "$repo/.git/tbv/approvals.jsonl" 2>/dev/null || echo 0)" -eq "$lines_before" ]; then
  ok "chat approval is refused outside an interactive session (SDK entrypoint)"
else
  bad "chat approval is refused outside an interactive session (SDK entrypoint)" "$out"
fi
if ps -o comm= -p $$ >/dev/null 2>&1; then
  out=$(chat "$repo" "tbv approve S003 $code" cli -p | jq -r .reason)
  if echo "$out" | grep -q "surely yours"; then
    ok "chat approval is refused under claude -p"
  else
    bad "chat approval is refused under claude -p" "$out"
  fi
else
  echo "  SKIP  chat approval under claude -p (no ps -o here, as in Git Bash; the entrypoint check still applies)"
fi
if ps -o comm= -p $$ >/dev/null 2>&1; then
  for host in code cursor copilot cursor-agent; do ln -s "$(command -v bash)" "$chatfake/$host"; done
  editor_chat() {
    local host="$1" payload="$2"
    printf '%s' "$payload" | env -u CLAUDE_CODE_ENTRYPOINT -u CURSOR_CODE_REMOTE "$chatfake/$host" -c "\"\$0\"; exit \$?" "$ROOT/scripts/approve-chat.sh"
  }
  vscode_payload() { jq -n --arg p "$1" --arg c "$repo" '{hook_event_name: "UserPromptSubmit", session_id: "s", timestamp: "2026-12-01T00:00:00Z", cwd: $c, prompt: $p}'; }
  cursor_payload() { jq -n --arg p "$1" --arg c "$repo" --arg g "${2:-}" '{hook_event_name: "beforeSubmitPrompt", cursor_version: "3.0.0", generation_id: $g, workspace_roots: [$c], prompt: $p}'; }
  out=$(editor_chat code "$(vscode_payload "tbv approve S003")")
  if [ "$(jq -r .continue <<<"$out")" = false ] && jq -r .stopReason <<<"$out" | grep -q -- "--- change brief ---" \
     && jq -r .stopReason <<<"$out" | grep -q "^To approve, send:  tbv approve S003 $code$"; then
    ok "VS Code's chat shows the change brief and the same code, as a stopReason that stops the prompt"
  else
    bad "VS Code's chat shows the change brief and the same code, as a stopReason that stops the prompt" "$out"
  fi
  out=$(editor_chat cursor "$(cursor_payload "tbv approve S003")")
  if [ "$(jq -r .continue <<<"$out")" = false ] && jq -r .user_message <<<"$out" | grep -q "^To approve, send:  tbv approve S003 $code$"; then
    ok "Cursor's chat shows the change brief and code as user_message, finding the project from workspace_roots"
  else
    bad "Cursor's chat shows the change brief and code as user_message, finding the project from workspace_roots" "$out"
  fi
  out=$(editor_chat cursor "$(vscode_payload "tbv approve S003 $code")" | jq -r .stopReason)
  if echo "$out" | grep -q "surely yours" && [ "$( (wc -l < "$repo/.git/tbv/approvals.jsonl") 2>/dev/null || echo 0)" -eq "$lines_before" ]; then
    ok "a VS Code-shaped approval that no VS Code window sent is refused"
  else
    bad "a VS Code-shaped approval that no VS Code window sent is refused" "$out"
  fi
  for cli in copilot cursor-agent; do
    out=$(editor_chat "$cli" "$(vscode_payload "tbv approve S003 $code")" | jq -r .stopReason)
    if echo "$out" | grep -q "surely yours" && [ "$( (wc -l < "$repo/.git/tbv/approvals.jsonl") 2>/dev/null || echo 0)" -eq "$lines_before" ]; then
      ok "chat approval is refused when a $cli CLI submitted the prompt"
    else
      bad "chat approval is refused when a $cli CLI submitted the prompt" "$out"
    fi
  done
  gen="tbvtest$$"
  first=$(editor_chat cursor "$(cursor_payload "tbv approve S003" "$gen")")
  second=$(editor_chat cursor "$(cursor_payload "tbv approve S003" "$gen")")
  rm -rf "${TMPDIR:-/tmp}/tbv-chat-$(id -u)/$gen"
  if jq -r .user_message <<<"$first" | grep -q "change brief" && [ -z "$second" ]; then
    ok "Cursor answers a prompt once when it runs the hook from both hooks.json and ~/.claude/settings.json"
  else
    bad "Cursor answers a prompt once when it runs the hook from both hooks.json and ~/.claude/settings.json" "first: $first second: $second"
  fi
else
  echo "  SKIP  chat approval from Cursor and VS Code (no ps -o here, as in Git Bash, so it refuses; see the next test)"
  out=$(printf '%s' "$(jq -n --arg c "$repo" '{hook_event_name: "UserPromptSubmit", timestamp: "t", cwd: $c, prompt: "tbv approve S003"}')" | "$ROOT/scripts/approve-chat.sh" | jq -r .stopReason)
  if echo "$out" | grep -q "surely yours"; then ok "without ps -o, chat approval from VS Code is refused"; else bad "without ps -o, chat approval from VS Code is refused" "$out"; fi
fi
out=$(chat "$repo" "tbv approve S003 $code" | jq -r .reason)
if echo "$out" | grep -q "recorded: authorize approve for S003" \
   && tail -1 "$repo/.git/tbv/approvals.jsonl" | jq -e '.kind == "authorize" and .decision == "approve" and .via == "chat"' >/dev/null \
   && rg "$repo" check S003 build | grep -q "^RISK: PASS build S003"; then
  ok "tbv approve <ID> <code> in chat records the authorization"
else
  bad "tbv approve <ID> <code> in chat records the authorization" "$out"
fi
out=$(chat "$repo" "tbv reject S003" | jq -r .reason)
if echo "$out" | grep -q "with the code shown"; then ok "tbv reject in chat needs the code"; else bad "tbv reject in chat needs the code" "$out"; fi
expect_block "the Director can't run the chat approval hook itself" guard_in "$repo" "echo '{}' | \$HOME/.tbv/scripts/approve-chat.sh"
expect_block "the Director can't type tbv reject into a shell" guard_in "$repo" "\$HOME/.tbv/scripts/tbv reject S003 abc123"
rm -rf "$chatfake"
seed_approval "$repo" S003 authorize deny "$(hash_in "$repo" S003)"
status=0; out=$(rg "$repo" check S003 build) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "denied by human@test"; then ok "a denied authorization keeps a critical slice stopped"; else bad "a denied authorization keeps a critical slice stopped" "$out"; fi
seed_approval "$repo" S003 authorize approve "$(hash_in "$repo" S003)"
expect_allow "a human authorization bound to the assessment lets a critical builder start" spawn_in "$repo" "$(brief S003 critical)"
printf '# P\n## Gate\n- gate.test: true\nAutonomy: full\n' > "$repo/vault/project.md"
git -C "$repo" commit -q -am "dial up"

echo "== risk-gate.sh — merges need every control the class requires =="
slice_change "$repo" S001 "low work"
P1=$(pid_of "$repo" S001)
expect_block "a low slice can't merge with no gate or reviewer verdict" guard_in "$repo" 'git merge --squash slice/S001'
lg "$repo" S001 gate PASS --patch-id "$P1"
lg "$repo" S001 reviewer REJECTED --patch-id "$P1" --category error-handling
expect_block "a REJECTED reviewer blocks the merge" guard_in "$repo" 'git merge --squash slice/S001'
lg "$repo" S001 reviewer APPROVED --patch-id "$P1" --evidence type-check-only
expect_allow "a low slice merges on gate PASS + reviewer APPROVED, no human (autonomous)" guard_in "$repo" 'git merge --squash slice/S001'
rm "$repo/.git/tbv/gate/$P1"
expect_block "a logged gate PASS with no gate.sh receipt behind it blocks the merge" guard_in "$repo" 'git merge --squash slice/S001'
seed_receipt "$repo" "$P1" FAIL
expect_block "a logged gate PASS blocks the merge when the last full gate at that patch_id failed" guard_in "$repo" 'git merge --squash slice/S001'
seed_receipt "$repo" "$P1"
cp "$repo/vault/project.md" "$repo/project.bak"
echo '- gate.ci: grep -qx {sha} ci-green.txt' >> "$repo/vault/project.md"
: > "$repo/ci-green.txt"
status=0; out=$(rg "$repo" check S001 merge) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "^ci: gate.ci did not report every job green at slice/S001" && echo "$out" | grep -q "missing: ci"; then
  ok "with gate.ci set, a slice whose CI is not green at its tip can't merge"
else
  bad "with gate.ci set, a slice whose CI is not green at its tip can't merge" "exit $status: $out"
fi
git -C "$repo" rev-parse slice/S001 > "$repo/ci-green.txt"
status=0; out=$(rg "$repo" check S001 merge) || status=$?
if [ "$status" -eq 0 ] && echo "$out" | grep -q "done: .*ci"; then ok "gate.ci gets the slice tip's full sha as {sha} and a green report lets it merge"; else bad "gate.ci gets the slice tip's full sha as {sha} and a green report lets it merge" "exit $status: $out"; fi
echo '- gate.ci: none' >> "$repo/project.bak"
cp "$repo/project.bak" "$repo/vault/project.md"
status=0; out=$(rg "$repo" check S001 merge) || status=$?
if [ "$status" -eq 0 ] && ! echo "$out" | grep -q "ci"; then ok "gate.ci: none, as the grill records it for a project with no remote CI, adds no control"; else bad "gate.ci: none, as the grill records it for a project with no remote CI, adds no control" "exit $status: $out"; fi
rm -f "$repo/project.bak" "$repo/ci-green.txt"
expect_block "an agent can't write a gate receipt from the shell" guard_in "$repo" "echo PASS > .git/tbv/gate/$P1"
expect_block "a subagent can't write a gate receipt with a file tool" write_in "$repo" "$repo/.git/tbv/gate/$P1" builder
lg "$repo" S001 gate FAIL --patch-id "$P1"
expect_block "a later gate FAIL blocks the merge" guard_in "$repo" 'git merge --squash slice/S001'
lg "$repo" S001 gate PASS --patch-id "$P1"
expect_allow "allows the merge again once the gate passes" guard_in "$repo" 'git merge --squash slice/S001'
same_second PASS 2099-01-01T00:00:00Z
same_second FAIL 2099-01-01T00:00:00Z
same_second PASS 2099-01-01T00:00:00Z
expect_allow "a PASS repeated in the same second after a FAIL still counts (identical lines are not collapsed)" guard_in "$repo" 'git merge --squash slice/S001'
wt=$(mktemp -d) && rmdir "$wt"
git -C "$repo" worktree add -q "$wt" slice/S001
jq -cn --arg p "$P1" '{ts: "2099-01-01T00:00:01Z", slice: "S001", event: "gate", verdict: "FAIL", patch_id: $p}' >> "$wt/vault/log.jsonl"
git -C "$wt" commit -q -am "log a FAIL on the slice branch"
git -C "$repo" worktree remove --force "$wt"
expect_block "a verdict committed only on the slice branch still counts at merge" guard_in "$repo" 'git merge --squash slice/S001'
same_second PASS 2099-01-01T00:00:02Z
expect_allow "a later PASS in the working log supersedes the branch's FAIL" guard_in "$repo" 'git merge --squash slice/S001'
git -C "$repo" branch -q -f slice/S001 slice/S001~1
slice_change "$repo" S001 "more low work"
expect_block "verdicts on an older patch_id don't carry to a changed diff" guard_in "$repo" 'git merge --squash slice/S001'

slice_change "$repo" S002 "high work"
P2=$(pid_of "$repo" S002)
H2=$(hash_in "$repo" S002)
lg "$repo" S002 gate PASS --patch-id "$P2"
lg "$repo" S002 reviewer APPROVED --patch-id "$P2" --evidence type-check-only
status=0; out=$(rg "$repo" check S002 merge) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "verified: reviewer evidence is type-check-only" && echo "$out" | grep -q "auditor: no auditor verdict" \
   && echo "$out" | grep -q "human-approval: a human runs ~/.tbv/scripts/tbv approve S002" && echo "$out" | grep -q "^CONTROLS: high requires"; then
  ok "a high slice lists every missing control: verification, auditor, human approval"
else
  bad "a high slice lists every missing control: verification, auditor, human approval" "$out"
fi
lg "$repo" S002 reviewer APPROVED --patch-id "$P2" --evidence unit-test-verified
lg "$repo" S002 auditor BLOCKED --patch-id "$P2"
seed_approval "$repo" S002 merge approve "$H2" "$P2"
expect_block "an auditor BLOCKED stops a high slice even with a human approval" guard_in "$repo" 'git merge --squash slice/S002'
lg "$repo" S002 auditor CLEARED --patch-id "$P2"
expect_allow "a high slice merges once reviewer, auditor and a bound human approval are in (dial: full)" guard_in "$repo" 'git merge --squash slice/S002'
seed_approval "$repo" S002 merge deny "$H2" "$P2"
expect_block "a later human denial blocks the merge" guard_in "$repo" 'git merge --squash slice/S002'
seed_approval "$repo" S002 merge approve "$H2" "$P2"
slice_change "$repo" S002 "sneaky extra line"
expect_block "a human approval is bound to the patch_id it saw" guard_in "$repo" 'git merge --squash slice/S002'
git -C "$repo" branch -q -f slice/S002 "slice/S002~1"
expect_allow "the approved patch_id merges again" guard_in "$repo" 'git merge --squash slice/S002'
printf '# P\n## Gate\n- gate.test: true\n' > "$repo/vault/project.md"
seed_approval "$repo" S002 merge deny "$H2" "$P2"
status=0; out=$(rg "$repo" check S002 merge) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "deep-tests: configure gate.mutation"; then ok "elevated+ needs deep tests: gate.mutation, live-verified, or a human"; else bad "elevated+ needs deep tests: gate.mutation, live-verified, or a human" "$out"; fi
printf '# P\n## Gate\n- gate.test: true\n- gate.mutation: echo no-mutants\n' > "$repo/vault/project.md"
out=$(rg "$repo" check S002 merge)
if echo "$out" | grep -q "done: .*deep-tests"; then ok "gate.mutation in the full gate satisfies deep tests"; else bad "gate.mutation in the full gate satisfies deep tests" "$out"; fi

echo "== risk-gate.sh — every route onto main goes through the merge check =="
for c in 'git merge slice/S004' 'git cherry-pick slice/S004' 'git rebase slice/S004' 'git rebase --onto slice/S004 main' \
         'git reset --soft slice/S004' 'git pull . slice/S004' 'git branch -f main slice/S004' 'git checkout -B main slice/S004' \
         'git push . slice/S004:main' 'git -C . merge --squash "slice/S004"' 'git checkout main && git merge --squash slice/S004' \
         'git update-ref refs/heads/main slice/S004'; do
  msg=$(jq -n --arg cwd "$repo" --arg c "$c" '{tool_name: "Bash", cwd: $cwd, tool_input: {command: $c}}' | "$GUARD" 2>&1 >/dev/null)
  if echo "$msg" | grep -q "slice/S004 can't land on main" && echo "$msg" | grep -q "RISK: FAIL merge S004"; then
    ok "the merge check blocks an unassessed slice landing via: $c"
  else
    bad "the merge check blocks an unassessed slice landing via: $c" "$msg"
  fi
done
msg=$(cd "$ROOT" && jq -n --arg cwd "$repo" '{tool_name: "Bash", cwd: $cwd, tool_input: {command: "git merge slice/S004"}}' | scripts/guard.sh 2>&1 >/dev/null)
if echo "$msg" | grep -q "RISK: FAIL merge S004" && ! echo "$msg" | grep -q "No such file"; then
  ok "guard.sh finds risk-gate.sh when invoked by a relative path"
else
  bad "guard.sh finds risk-gate.sh when invoked by a relative path" "$msg"
fi
expect_block "a slice that isn't in task-tree.json can't land" guard_in "$repo" 'git merge --squash slice/S999'
for c in 'git checkout -b slice/S004' 'git checkout -b slice/S004 main' 'git rebase main' 'git rebase main slice/S004' \
         'git merge-base main slice/S004' 'git log main..slice/S004' 'git branch -D slice/S004' 'git push -u origin slice/S004' \
         'git worktree add .worktrees/S004 -b slice/S004 main' 'git merge main'; do
  expect_allow "leaves alone: $c" guard_in "$repo" "$c"
done
nrepo=$(make_repo); rm -rf "$nrepo/vault"
expect_allow "a project without a vault keeps merging as before" guard_in "$nrepo" 'git merge --squash slice/S001'
rm -rf "$nrepo"

echo "== risk-gate.sh — scope expansion forces reassessment =="
git -C "$repo" checkout -q -b slice/S005 main
jq --argjson s "$(jq -c '.id = "S005"' <<<"$LOW")" '.slices += [$s]' "$repo/vault/task-tree.json" > "$repo/t.json" && mv "$repo/t.json" "$repo/vault/task-tree.json"
rg "$repo" assess S005 >/dev/null
echo "in scope" >> "$repo/src/app.txt"
git -C "$repo" add src && git -C "$repo" commit -q -m "in scope"
out=$(cd "$repo" && "$GATE" scope 2>&1)
if echo "$out" | grep -q "^scope PASS"; then ok "gate scope passes inside risk.scope.files"; else bad "gate scope passes inside risk.scope.files" "$out"; fi
printf '# Features\n' > "$repo/FEATURES.md"
git -C "$repo" add FEATURES.md && git -C "$repo" commit -q -m "map"
out=$(cd "$repo" && "$GATE" scope 2>&1)
if echo "$out" | grep -q "^scope PASS"; then ok "FEATURES.md is always in scope, so a slice can map what it adds"; else bad "FEATURES.md is always in scope, so a slice can map what it adds" "$out"; fi
mkdir -p "$repo/db" && echo "alter" > "$repo/db/migrate.sql"
git -C "$repo" add db && git -C "$repo" commit -q -m "drift"
status=0; out=$(cd "$repo" && "$GATE" scope 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "^scope FAIL .*SCOPE-EXPANSION" && echo "$out" | grep -q "db/migrate.sql"; then
  ok "gate scope fails a file outside the approved scope and names it"
else
  bad "gate scope fails a file outside the approved scope and names it" "exit $status: $out"
fi
git -C "$repo" checkout -q main
P5=$(pid_of "$repo" S005)
lg "$repo" S005 gate PASS --patch-id "$P5"; lg "$repo" S005 reviewer APPROVED --patch-id "$P5" --evidence unit-test-verified
status=0; out=$(rg "$repo" check S005 merge) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "scope expanded beyond risk.scope.files: db/migrate.sql"; then ok "an out-of-scope diff can't merge, whatever its verdicts"; else bad "an out-of-scope diff can't merge, whatever its verdicts" "$out"; fi
jq '(.slices[] | select(.id == "S005") | .risk) |= (.scope.files += ["db/*"] | .hazards = ["schema-migration"] | .dimensions.reversibility = 3)' \
  "$repo/vault/task-tree.json" > "$repo/t.json" && mv "$repo/t.json" "$repo/vault/task-tree.json"
status=0; out=$(rg "$repo" check S005 build) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "changed since it was recorded"; then ok "a widened scope blocks progress until it is reassessed"; else bad "a widened scope blocks progress until it is reassessed" "$out"; fi
rg "$repo" assess S005 >/dev/null
if tail -1 "$repo/vault/log.jsonl" | jq -e '.event == "risk" and .verdict == "elevated" and (.categories | index("risk-underestimate"))
     and any(.signals[]; startswith("reassessed from low"))' >/dev/null; then
  ok "reassessment that raises the class is logged as a risk-underestimate"
else
  bad "reassessment that raises the class is logged as a risk-underestimate" "$(tail -1 "$repo/vault/log.jsonl")"
fi
jq '(.slices[] | select(.id == "S005") | .risk) |= (.hazards = [] | .ruled_out = {"schema-migration": "fixture"} | .dimensions.reversibility = 0)' \
  "$repo/vault/task-tree.json" > "$repo/t.json" && mv "$repo/t.json" "$repo/vault/task-tree.json"
rg "$repo" assess S005 >/dev/null
out=$(rg "$repo" check S005 build)
if echo "$out" | grep -q "^RISK: PASS build S005 class=elevated" && echo "$out" | grep -q "reassessed down from elevated to low" \
   && echo "$out" | grep -q "tbv approve S005"; then
  ok "a reassessment can't lower the controls without a human: the highest recorded class still applies"
else
  bad "a reassessment can't lower the controls without a human: the highest recorded class still applies" "$out"
fi
expect_block "a builder brief can't claim the lowered class before a human accepts it" spawn_in "$repo" "$(brief S005 low)"
seed_approval "$repo" S005 downgrade approve "$(hash_in "$repo" S005)"
if rg "$repo" check S005 build | grep -q "^RISK: PASS build S005 class=low"; then ok "a human downgrade approval accepts the lower class"; else bad "a human downgrade approval accepts the lower class" "$(rg "$repo" check S005 build)"; fi

echo "== risk-gate.sh — the record is append-only and human approvals are human-only =="
head -1 "$repo/vault/log.jsonl" > "$repo/l" && git -C "$repo" add -A >/dev/null && git -C "$repo" commit -q -m "log" && cp "$repo/l" "$repo/vault/log.jsonl"
status=0; out=$(rg "$repo" check S001 build) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "append-only"; then ok "a rewritten log.jsonl fails the risk gate"; else bad "a rewritten log.jsonl fails the risk gate" "$out"; fi
crlf=$(mktemp -d)
git -C "$crlf" init -q -b main && git -C "$crlf" config user.email t@t && git -C "$crlf" config user.name t
mkdir -p "$crlf/vault" && printf '{"a":1}\n' > "$crlf/vault/log.jsonl" && jq -n --argjson s "$LOW" '{slices: [$s]}' > "$crlf/vault/task-tree.json"
git -C "$crlf" add -A && git -C "$crlf" commit -q -m init
git -C "$crlf" checkout -q -b other && echo '{"b":2}' >> "$crlf/vault/log.jsonl" && git -C "$crlf" commit -q -am more
git -C "$crlf" config core.autocrlf true && git -C "$crlf" checkout -q main
out=$(rg "$crlf" check S001 build)
if od -c "$crlf/vault/log.jsonl" | grep -q '\\r' && echo "$out" | grep -q "no recorded risk assessment" && ! echo "$out" | grep -q "append-only"; then
  ok "a log.jsonl that git checked out with CRLF (core.autocrlf) still counts as unchanged"
else
  bad "a log.jsonl that git checked out with CRLF (core.autocrlf) still counts as unchanged" "$(od -c "$crlf/vault/log.jsonl" | head -2) / $out"
fi
printf '{"a":2}\r\n' > "$crlf/vault/log.jsonl"
out=$(rg "$crlf" check S001 build)
if echo "$out" | grep -q "append-only"; then ok "a rewritten line still fails the append-only check under CRLF"; else bad "a rewritten line still fails the append-only check under CRLF" "$out"; fi
rm -rf "$crlf"
git -C "$repo" checkout -q -- vault/log.jsonl
expect_block "the Director can't Write the risk policy"        guard_file Write 'vault/risk-policy.json'
expect_block "the Director can't Edit the approvals ledger"    guard_file Edit '/repo/.git/tbv/approvals.jsonl'
expect_block "a subagent can't Write the approvals ledger"     guard_file Write '.git/tbv/approvals.jsonl' builder
expect_allow "anyone may read the approvals ledger"            guard_file Read '.git/tbv/approvals.jsonl'
expect_block "the Director can't append to the ledger in shell" guard_in "$repo" 'echo "{}" >> .git/tbv/approvals.jsonl'
expect_block "the Director can't run approve.sh"               guard_in "$repo" 'scripts/approve.sh S001'
expect_block "the Director can't run tbv approve"              guard_in "$repo" "\$HOME/.tbv/scripts/tbv approve S001"
expect_block "the Director can't run tbv approve after a cd"   guard_in "$repo" 'cd /tmp;tbv approve'
expect_block "the Director can't fake a pty for tbv approve"   guard_in "$repo" 'script -qc "tbv approve S001" /dev/null'
expect_block "the Director can't run tbv approve on a UI"      guard_in "$repo" 'bash ~/.tbv/scripts/tbv "approve" vault/ui/cart/contract.md'
expect_allow "the Director runs tbv version"                   guard_in "$repo" "\$HOME/.tbv/scripts/tbv version"
expect_allow "the Director may run the read-only ui-approval.sh check" guard_in "$repo" 'scripts/ui-approval.sh check vault/ui/cart/contract.md'
expect_block "the Director can't re-snapshot human-only files" guard_in "$repo" 'scripts/vault-guard.sh --human-snapshot'
expect_block "the Director can't overwrite the policy in shell" guard_in "$repo" 'printf x > vault/risk-policy.json'
expect_allow "the Director may commit the policy a human edited" guard_in "$repo" 'git add vault/risk-policy.json && git commit -m "chore: risk policy"'
expect_allow "the Director may read the ledger in shell"        guard_in "$repo" 'jq . .git/tbv/approvals.jsonl'
expect_block "a dot segment doesn't hide the risk policy from Write" guard_file Write 'vault/./risk-policy.json'
expect_block "a doubled slash doesn't hide the ledger from Edit"   guard_file Edit '/repo/.git//tbv/approvals.jsonl'
expect_block "a .. detour doesn't hide the ledger from Write"      guard_file Write '/repo/.git/hooks/../tbv/approvals.jsonl'
expect_block "vault-guard's snapshot store is human-only"          guard_file Write '/repo/.git/skeletoncrew-vault-guard/vault_risk-policy.json'
expect_block "a Windows path with backslashes doesn't hide the ledger from Write" guard_file Write 'C:\repo\.git\tbv\approvals.jsonl'
expect_block "a Windows path with backslashes doesn't hide the risk policy from Edit" guard_file Edit 'C:\Repo\Vault\Risk-Policy.json'
expect_block "a Windows path with backslashes doesn't hide a .env from Read" guard_file Read 'C:\proj\.env'
expect_block "a Windows path with backslashes doesn't hide secrets/ from Write" guard_file Write 'C:\proj\secrets\key.txt'
expect_allow "an ordinary Windows path is still writable"       guard_file Write 'C:\proj\src\app.py'
MSYS=winsymlinks:nativestrict ln -s "$repo/.git" "$repo/gl" 2>/dev/null
if [ -L "$repo/gl" ]; then
  status=0; guard_file Write "$repo/gl/tbv/approvals.jsonl" || status=$?
  if [ "$status" -eq 2 ]; then
    ok "a symlinked directory doesn't hide the ledger from Write"
  else
    bad "a symlinked directory doesn't hide the ledger from Write" "exit $status, expected 2; link: $(readlink "$repo/gl" 2>&1); cd -P: $(cd -P "$repo/gl/tbv" 2>&1 && pwd -P); realpath: $(realpath -m "$repo/gl/tbv/approvals.jsonl" 2>&1)"
  fi
  expect_block "a symlinked directory doesn't hide the ledger from a glob" guard_in "$repo" 'cp forged gl/t*/a*'
else
  echo "  SKIP  symlinked-directory ledger tests (this machine can't create a symlink: Git Bash without native symlink rights copies the directory instead)"
fi
rm -rf "$repo/gl"
expect_block "a glob doesn't hide the ledger from shell"           guard_in "$repo" 'echo x >> .git/tb*/approvals?jsonl'
expect_block "a cd into .git doesn't hide the ledger"              guard_in "$repo" 'cd .git && cd tb* && tee -a app*'
expect_block "the snapshot store is human-only in shell"           guard_in "$repo" 'cp forged .git/skeletoncrew-vault-guard/x'
expect_block "a glob doesn't hide approve.sh"                      guard_in "$repo" "$ROOT/scripts/appro*.sh S001"
expect_block "an agent can't unset CLAUDECODE"                     guard_in "$repo" 'unset CLAUDECODE; true'
expect_block "an agent can't scrub its environment"                guard_in "$repo" 'env -i PATH=/usr/bin bash run.sh'
expect_block "an agent can't open a pty from python"               guard_in "$repo" 'python3 -c "import pty; pty.spawn([\"sh\"])"'
expect_block "an agent can't wrap a command in unbuffer"           guard_in "$repo" 'unbuffer sh run.sh'
expect_block "a subagent can't write vault/ through a glob"        guard_in "$repo" 'echo x > vau?t/task-tree.json' builder
expect_allow "globs into the ledger are fine for reading"          guard_in "$repo" 'jq . .git/t*/a*'
expect_allow "a glob that can't reach a human-only file is fine"   guard_in "$repo" 'prettier --write *.json src/*.json'
expect_allow "copying build output with a glob is fine"            guard_in "$repo" 'mkdir -p build && cp -r dist/* build/'
expect_block "a subagent can't run risk-gate.sh"                guard_in "$repo" 'scripts/risk-gate.sh assess S001' builder
expect_allow "a subagent may read risk-gate.sh"                 guard_in "$repo" 'grep -n scope scripts/risk-gate.sh' builder
expect_allow "the Director runs risk-gate.sh"                   guard_in "$repo" 'scripts/risk-gate.sh assess S001'
nrepo=$(make_repo); rm -rf "$nrepo/vault"
expect_allow "outside a vault project, editing the risk-gate scripts is ordinary work" guard_in "$nrepo" 'shellcheck scripts/vault-guard.sh scripts/approve.sh'
expect_allow "outside a vault project, a subagent may run risk-gate.sh's tests" guard_in "$nrepo" 'bash -n scripts/risk-gate.sh' builder
rm -rf "$nrepo"
status=0; out=$(cd "$repo" && CLAUDECODE=1 "$APPROVE" S002 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "agent's shell"; then ok "tbv approve refuses inside an agent's shell"; else bad "tbv approve refuses inside an agent's shell" "exit $status: $out"; fi
fake=$(mktemp -d); ln -s "$(command -v bash)" "$fake/claude"
lines_before=$(wc -l < "$repo/.git/tbv/approvals.jsonl")
ancestor_refusal="agent's shell"
ps -o comm= -p $$ >/dev/null 2>&1 || ancestor_refusal="agent's shell|interactive terminal"
status=0; out=$(cd "$repo" && env -u CLAUDECODE "$fake/claude" -c "\"\$0\" S002; exit \$?" "$APPROVE" 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -qE "$ancestor_refusal" && [ "$(wc -l < "$repo/.git/tbv/approvals.jsonl")" -eq "$lines_before" ]; then
  ok "tbv approve refuses under a Claude Code process even with CLAUDECODE unset"
else
  bad "tbv approve refuses under a Claude Code process even with CLAUDECODE unset" "exit $status: $out"
fi
rm -rf "$fake"
lines_before=$(wc -l < "$repo/.git/tbv/approvals.jsonl")
status=0; out=$(cd "$repo" && echo y | env -u CLAUDECODE "$APPROVE" S002 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -qE "$refusal_ok" && [ "$(wc -l < "$repo/.git/tbv/approvals.jsonl")" -eq "$lines_before" ]; then
  ok "tbv approve refuses piped input and writes nothing"
else
  bad "tbv approve refuses piped input and writes nothing" "exit $status: $out"
fi
if ! under_claude && command -v python3 >/dev/null 2>&1 && python3 -c 'import os, pty; os.forkpty' >/dev/null 2>&1; then
  printf '# P\n## Gate\n- gate.test: true\n- gate.mutation: echo no-mutants\n' > "$repo/vault/project.md"
  mkdir -p "$repo/vault/ui/demo" && printf '# Demo\n' > "$repo/vault/ui/demo/contract.md"
  lines_before=$(wc -l < "$repo/.git/tbv/approvals.jsonl")
  status=0; out=$(cd "$repo" && pty_run "s" env -u CLAUDECODE TBV_DIFF_PAGER=cat "$ROOT/scripts/tbv" approve 2>&1) || status=$?
  if [ "$status" -eq 0 ] && echo "$out" | grep -q "=== UI demo" && ! echo "$out" | grep -q "=== S002 · merge ===" \
     && echo "$out" | grep -q "skipped" && [ "$(wc -l < "$repo/.git/tbv/approvals.jsonl")" -eq "$lines_before" ]; then
    ok "tbv approve with no argument lists what waits on a human, leaves out an already-denied merge, and skipping records nothing"
  else
    bad "tbv approve with no argument lists what waits on a human, leaves out an already-denied merge, and skipping records nothing" "exit $status: $(echo "$out" | tail -5)"
  fi
  rm -rf "$repo/vault/ui"
  status=0; out=$(cd "$repo" && pty_run "n" env -u CLAUDECODE TBV_DIFF_PAGER=cat "$APPROVE" S002 2>&1) || status=$?
  if [ "$status" -eq 1 ] && tail -1 "$repo/.git/tbv/approvals.jsonl" | jq -e '.decision == "deny" and .approver == "test@test"' >/dev/null \
     && echo "$out" | grep -q -- "--- change brief ---" && echo "$out" | grep -q "^S002: " && echo "$out" | grep -q "diff --git" \
     && ! rg "$repo" check S002 merge >/dev/null; then
    ok "a human at a real terminal sees the change brief and full diff, and n records a rejection"
  else
    bad "a human at a real terminal sees the change brief and full diff, and n records a rejection" "exit $status: $(echo "$out" | tail -3)"
  fi
  status=0; out=$(cd "$repo" && pty_run "y" env -u CLAUDECODE TBV_DIFF_PAGER=cat "$APPROVE" S002 2>&1) || status=$?
  if [ "$status" -eq 0 ] && tail -1 "$repo/.git/tbv/approvals.jsonl" | jq -e --arg p "$P2" '.decision == "approve" and .kind == "merge" and .patch_id == $p' >/dev/null \
     && rg "$repo" check S002 merge | grep -q "^RISK: PASS merge S002"; then
    ok "a human at a real terminal approves the merge, bound to its patch_id"
  else
    bad "a human at a real terminal approves the merge, bound to its patch_id" "exit $status: $(echo "$out" | tail -3)"
  fi
else
  echo "  SKIP  tbv approve pty tests (no python3 pty on this platform, or run under Claude Code, which tbv approve refuses)"
fi
rm -rf "$repo"

echo "== risk-gate.sh — calibration finds poor estimates, never loosens =="
repo=$(make_repo)
: > "$repo/vault/log.jsonl"
lg "$repo" S010 risk low --score 15 --hash aaaaaaaaaaaa
lg "$repo" S010 rollback REVERTED --category risk-underestimate --signal "broke checkout"
lg "$repo" S011 risk moderate --score 30 --hash bbbbbbbbbbbb
lg "$repo" S011 reviewer APPROVED
lg "$repo" S012 risk low --score 10 --hash cccccccccccc
lg "$repo" S012 scope EXPANDED --category scope-expansion
lg "$repo" S012 risk elevated --score 45 --hash dddddddddddd --category risk-underestimate
out=$(rg "$repo" calibrate)
if echo "$out" | grep -q "^CALIBRATION: 3 assessed slices" && echo "$out" | grep -q "UNDERESTIMATE?: S010 assessed low" \
   && echo "$out" | grep -q "UNDERESTIMATE?: S012 assessed low, reassessed elevated" && ! echo "$out" | grep -q "S011" \
   && [ ! -e "$repo/vault/risk-policy.json" ]; then
  ok "calibrate flags rollbacks and raised reassessments, and writes no policy"
else
  bad "calibrate flags rollbacks and raised reassessments, and writes no policy" "$out"
fi
status=0; (cd "$repo" && "$LOG_EVENT" S010 risk low --score 101 >/dev/null 2>&1) || status=$?
if [ "$status" -eq 1 ]; then ok "log-event.sh rejects a score over 100"; else bad "log-event.sh rejects a score over 100" "exit $status"; fi
rm -rf "$repo"

echo "== risk-gate.sh — hazards come from the diff, whatever the plan predicted =="
drepo=$(make_risk_repo "[]")
expect_lift "a plain change inside scope merges at the planned class" "" D001 src/app.txt "more"
expect_lift "a diff that touches an auth path lifts a low slice to high" high D002 src/auth/login.txt "x"
expect_lift "a lockfile in the diff lifts a low slice to elevated" elevated D003 src/package-lock.json "{}"
expect_lift "an added DROP TABLE line lifts a low slice to critical" critical D004 src/cleanup.txt "DROP TABLE carts;"
expect_lift "a .env file lifts to high" high D005 src/.env "KEY=1"
expect_lift "a .env.example file lifts nothing" "" D006 src/.env.example "KEY="
expect_lift "a hazard the plan already declared is not counted twice" same D008 src/migrations/001.txt "x" '["schema-migration"]'
expect_lift "an undeclared hazard lifts a slice that declared a different one" high D007 src/billing/note.txt "x" '["schema-migration"]'
out=$(rg "$drepo" check D003 merge)
if echo "$out" | grep -q "raises D003 from low to elevated — it touches new-dependency (src/package-lock.json)"; then
  ok "the note names the hazard and the file that raised the class"
else
  bad "the note names the hazard and the file that raised the class" "$out"
fi
out=$(rg "$drepo" check D007 merge)
if echo "$out" | grep -q "raises D007 from elevated to high — it touches money (src/billing/note.txt)"; then
  ok "the note gives the class the slice had and the class the diff needs"
else
  bad "the note gives the class the slice had and the class the diff needs" "$out"
fi
P2=$(pid_of "$drepo" D002)
lg "$drepo" D002 auditor CLEARED --patch-id "$P2"
status=0; out=$(rg "$drepo" check D002 merge) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "human-approval: a human runs ~/.tbv/scripts/tbv approve D002"; then
  ok "a diff-lifted slice waits for the human merge approval its new class requires"
else
  bad "a diff-lifted slice waits for the human merge approval its new class requires" "$out"
fi
seed_approval "$drepo" D002 merge approve "$(hash_in "$drepo" D002)" "$P2"
if rg "$drepo" check D002 merge | grep -q "^RISK: PASS merge D002 class=high"; then
  ok "the human merge approval lets the lifted slice land"
else
  bad "the human merge approval lets the lifted slice land" "$(rg "$drepo" check D002 merge)"
fi
git -C "$drepo" checkout -q slice/D002
out=$(cd "$drepo" && "$GATE" scope 2>&1)
git -C "$drepo" checkout -q main
if echo "$out" | grep -q "^scope PASS .*the diff touches auth (src/auth/login.txt), not in risk.hazards: the merge will need high controls"; then
  ok "the gate's scope step warns of the lift while the slice is still building"
else
  bad "the gate's scope step warns of the lift while the slice is still building" "$out"
fi
echo '{"diff_paths": {"auth": ""}}' > "$drepo/vault/risk-policy.json"
if rg "$drepo" check D002 merge | grep -q "^NOTE: the diff raises"; then
  bad "a human can switch a diff rule off in the policy file" "$(rg "$drepo" check D002 merge)"
else
  ok "a human can switch a diff rule off in the policy file"
fi
echo '{"diff_paths": {"auth": "("}}' > "$drepo/vault/risk-policy.json"
status=0; out=$(rg "$drepo" check D002 merge) || status=$?
if [ "$status" -eq 2 ] && echo "$out" | grep -q "must be valid regexes"; then ok "a broken diff rule fails closed"; else bad "a broken diff rule fails closed" "exit $status: $out"; fi
echo '{"diff_lines": {"typo": "x"}}' > "$drepo/vault/risk-policy.json"
status=0; out=$(rg "$drepo" check D002 merge) || status=$?
if [ "$status" -eq 2 ] && echo "$out" | grep -q "keys must be hazards"; then ok "a diff rule for an unknown hazard fails closed"; else bad "a diff rule for an unknown hazard fails closed" "exit $status: $out"; fi
rm -rf "$drepo"

echo "== risk gate wiring (protocol prose) =="
if grep -q '^## Risk Gate' "$ROOT/PROTOCOL.md" && grep -q 'risk-gate.sh check <ID> merge' "$ROOT/PROTOCOL.md" && grep -q 'You cannot approve' "$ROOT/PROTOCOL.md"; then
  ok "CLAUDE.md has the Risk Gate: merge check, and the Director can't approve"
else
  bad "CLAUDE.md has the Risk Gate: merge check, and the Director can't approve" "missing"
fi
if grep -q '^name: risk-gate$' "$ROOT/skills/risk-gate/SKILL.md" && grep -q 'aren.t configurable' "$ROOT/skills/risk-gate/SKILL.md"; then ok "risk-gate skill exists and keeps floors out of the policy"; else bad "risk-gate skill exists and keeps floors out of the policy" "missing"; fi
if grep -q 'SCOPE-EXPANSION' "$ROOT/agents/builder.md" && grep -q '^CHANGE PLAN:' "$ROOT/agents/builder.md" && grep -q '^PRESERVED:' "$ROOT/agents/builder.md"; then
  ok "builder plans the minimum necessary change, stops on scope expansion, reports preserved behavior"
else
  bad "builder plans the minimum necessary change, stops on scope expansion, reports preserved behavior" "builder.md changed"
fi
if grep -q 'PRESERVED line' "$ROOT/agents/reviewer.md" && grep -q 'risk.scope.files' "$ROOT/agents/reviewer.md"; then ok "reviewer checks scope and preserved behavior"; else bad "reviewer checks scope and preserved behavior" "missing"; fi
if grep -q 'Never propose loosening' "$ROOT/agents/retro.md" && grep -q 'risk-gate.sh calibrate' "$ROOT/skills/learning-loop/SKILL.md"; then ok "retro reads calibration and never loosens thresholds"; else bad "retro reads calibration and never loosens thresholds" "missing"; fi
if grep -q '"risk":' "$ROOT/skills/slice-planning/SKILL.md" && grep -q '^RISK: ' "$ROOT/skills/brief-contract/SKILL.md" && grep -q 'risk' "$ROOT/agents/planner.md"; then ok "planner, slice shape and builder brief carry the risk assessment"; else bad "planner, slice shape and builder brief carry the risk assessment" "missing"; fi
for f in "$ROOT/scripts/risk-gate.sh" "$ROOT/scripts/approve.sh" "$ROOT/scripts/tbv" "$ROOT/scripts/ui-approval.sh"; do
  if [ -x "$f" ]; then ok "$(basename "$f") is executable"; else bad "$(basename "$f") is executable" "mode"; fi
done
gen=$(mktemp -d); "$GENERATE" copilot "$gen" >/dev/null
if grep -q 'risk-gate.sh check <ID> merge' "$gen/orchestrator.agent.md" && grep -q 'never run it' "$gen/orchestrator.agent.md" && grep -q 'tbv approve' "$gen/orchestrator.agent.md"; then ok "the Copilot orchestrator runs the risk gate and never approves"; else bad "the Copilot orchestrator runs the risk gate and never approves" "missing"; fi
rm -rf "$gen"


summary
