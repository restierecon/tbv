#!/bin/bash

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=tests/lib.sh
. "$HERE/../../../tests/lib.sh"

echo "== adopt-plan.sh / record-gate.sh / land-slice.sh — one call per Director step =="
d=$(make_risk_repo "[]")
jq -n --argjson a "$(plan_slice S010)" --argjson b "$(plan_slice S011 '["S010"]')" '[$a, $b]' > "$d/vault/plan-draft.json"

status=0; out=$(in_repo "$d" "$ADOPT" S011) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "S011 needs S010" && [ "$(jq '.slices | length' "$d/vault/task-tree.json")" = "0" ]; then
  ok "adopt-plan refuses a slice whose dependency stays behind in the draft"
else
  bad "adopt-plan refuses a slice whose dependency stays behind in the draft" "exit $status: $out"
fi
cp "$d/vault/plan-draft.json" "$d/good.json"
jq '.[0].title = "Cart persistence layer"' "$d/good.json" > "$d/vault/plan-draft.json"
status=0; out=$(in_repo "$d" "$ADOPT") || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "check-plan.sh failed" && [ "$(jq '.slices | length' "$d/vault/task-tree.json")" = "0" ]; then
  ok "adopt-plan runs check-plan.sh first and adopts nothing from a draft that fails it"
else
  bad "adopt-plan runs check-plan.sh first and adopts nothing from a draft that fails it" "exit $status: $out"
fi
mv "$d/good.json" "$d/vault/plan-draft.json"
status=0; out=$(in_repo "$d" "$ADOPT") || status=$?
if [ "$status" -eq 0 ] && echo "$out" | grep -q "^ADOPTED: 2 of 2 slices, draft deleted" && echo "$out" | grep -q "^RISK: S010 class=low" \
   && [ "$(jq -c '[.slices[].id]' "$d/vault/task-tree.json")" = '["S010","S011"]' ] \
   && [ "$(jq -s '[.[] | select(.event == "risk")] | length' "$d/vault/log.jsonl")" = "2" ] \
   && [ ! -e "$d/vault/plan-draft.json" ] && [ -z "$(git -C "$d" status --porcelain)" ] \
   && [ "$(git -C "$d" log -1 --format=%s)" = "chore(vault): adopt plan S010 S011" ]; then
  ok "adopt-plan copies the slices, records each risk assessment, deletes the draft and commits — one call"
else
  bad "adopt-plan copies the slices, records each risk assessment, deletes the draft and commits — one call" "exit $status: $out / $(git -C "$d" status --porcelain)"
fi
jq -n --argjson a "$(plan_slice S010)" '[$a]' > "$d/vault/plan-draft.json"
status=0; out=$(in_repo "$d" "$ADOPT") || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "already in vault/task-tree.json: S010"; then ok "adopt-plan never adopts a slice twice"; else bad "adopt-plan never adopts a slice twice" "exit $status: $out"; fi
out=$(in_repo "$d" "$ADOPT" --discard)
if echo "$out" | grep -q "^DISCARDED" && [ ! -e "$d/vault/plan-draft.json" ]; then ok "adopt-plan --discard deletes a rejected draft"; else bad "adopt-plan --discard deletes a rejected draft" "$out"; fi

slice_change "$d" S010 "cart work"
P10=$(pid_of "$d" S010)
before=$(wc -l < "$d/vault/log.jsonl")
status=0; out=$(in_repo "$d" "$RECORD" S010 reviewer PASS) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "reviewer takes one of: APPROVED REJECTED BLOCKED" && [ "$(wc -l < "$d/vault/log.jsonl")" -eq "$before" ]; then
  ok "record-gate refuses a verdict the gate can't give and records nothing"
else
  bad "record-gate refuses a verdict the gate can't give and records nothing" "exit $status: $out"
fi
status=0; out=$(in_repo "$d" "$RECORD" S099 automated FAIL) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "S099 is not in vault/task-tree.json"; then ok "record-gate refuses a slice that isn't live"; else bad "record-gate refuses a slice that isn't live" "exit $status: $out"; fi
status=0; out=$(in_repo "$d" "$RECORD" S010 automated FAIL --gate-line "GATE: PASS @ sha=abc1234 patch_id=$P10") || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "disagrees with the gate line" && [ "$(wc -l < "$d/vault/log.jsonl")" -eq "$before" ]; then
  ok "record-gate refuses a verdict that contradicts the gate line it was handed"
else
  bad "record-gate refuses a verdict that contradicts the gate line it was handed" "exit $status: $out"
fi
status=0; out=$(in_repo "$d" "$RECORD" S010 automated PASS --gate-line "GATE: PASS @ sha=abc1234 patch_id=$P10") || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "no gate.sh receipt of a PASS at patch_id $P10" && [ "$(wc -l < "$d/vault/log.jsonl")" -eq "$before" ]; then
  ok "record-gate refuses an automated PASS that gate.sh never wrote a receipt for, however the line reads"
else
  bad "record-gate refuses an automated PASS that gate.sh never wrote a receipt for, however the line reads" "exit $status: $out"
fi
seed_receipt "$d" "$P10" FAIL
status=0; out=$(in_repo "$d" "$RECORD" S010 automated PASS --patch-id "$P10") || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "no gate.sh receipt of a PASS"; then
  ok "record-gate refuses a PASS when the last full gate at that patch_id failed"
else
  bad "record-gate refuses a PASS when the last full gate at that patch_id failed" "exit $status: $out"
fi
seed_receipt "$d" "$P10"
status=0; out=$(in_repo "$d" "$RECORD" S010 automated PASS --gate-line "GATE: PASS @ sha=abc1234 patch_id=$P10") || status=$?
last=$(tail -1 "$d/vault/log.jsonl")
if [ "$status" -eq 0 ] && echo "$out" | grep -q "^RECORDED: S010 automated PASS" \
   && [ "$(jq -r '.slices[] | select(.id == "S010") | .gates.automated' "$d/vault/task-tree.json")" = "PASS" ] \
   && [ "$(jq -r '"\(.event) \(.verdict) \(.sha) \(.patch_id)"' <<<"$last")" = "gate PASS abc1234 $P10" ] \
   && [ -z "$(git -C "$d" status --porcelain)" ] && [ "$(git -C "$d" log -1 --format=%s)" = "chore(vault): record automated PASS (S010)" ]; then
  ok "record-gate writes task-tree.json, logs sha and patch_id from the gate line, and commits — one call"
else
  bad "record-gate writes task-tree.json, logs sha and patch_id from the gate line, and commits — one call" "exit $status: $out / $last"
fi
in_repo "$d" "$RECORD" S010 auditor "skip: no trigger" >/dev/null
if [ "$(jq -r '.slices[] | select(.id == "S010") | .gates.auditor' "$d/vault/task-tree.json")" = "skip: no trigger" ] \
   && [ "$(tail -1 "$d/vault/log.jsonl" | jq -r '"\(.event) \(.verdict)"')" = "auditor skip: no trigger" ]; then
  ok "a gate that doesn't apply is recorded as skip: <reason> in both places"
else
  bad "a gate that doesn't apply is recorded as skip: <reason> in both places" "$(tail -1 "$d/vault/log.jsonl")"
fi

main_before=$(git -C "$d" rev-parse main)
status=0; out=$(in_repo "$d" "$LAND" S010) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "S010 can't land until the risk gate passes" && echo "$out" | grep -q "reviewer: no reviewer verdict" \
   && [ "$(git -C "$d" rev-parse main)" = "$main_before" ] && git -C "$d" rev-parse -q --verify slice/S010 >/dev/null; then
  ok "land-slice runs the merge check itself and lands nothing without every control"
else
  bad "land-slice runs the merge check itself and lands nothing without every control" "exit $status: $out"
fi
expect_block "guard.sh runs the merge check on land-slice.sh too" guard_in "$d" "$LAND S010"
expect_block "guard.sh reads a quoted slice id after land-slice.sh" guard_in "$d" "$HOME/.tbv/scripts/land-slice.sh 'S010' -m 'feat: x (S010)'"
expect_block "a subagent can't run record-gate.sh" guard_in "$d" "$RECORD S010 reviewer APPROVED" reviewer
expect_block "a subagent can't run land-slice.sh" guard_in "$d" "$LAND S010" builder
expect_block "a subagent can't run adopt-plan.sh" guard_in "$d" "$ADOPT" planner
in_repo "$d" "$RECORD" S010 reviewer APPROVED --patch-id "$P10" --evidence unit-test-verified >/dev/null
expect_allow "guard.sh lets land-slice.sh through once the controls are in" guard_in "$d" "$LAND S010"
git -C "$d" checkout -q slice/S010
status=0; out=$(in_repo "$d" "$LAND" S010) || status=$?
tree_s010=$(jq -c '.slices[] | select(.id == "S010") | [.status, .gates.risk]' "$d/vault/task-tree.json")
merge_line=$(jq -c 'select(.event == "merge")' "$d/vault/log.jsonl" | tail -1)
if [ "$status" -eq 0 ] && echo "$out" | grep -q "^LANDED: S010 at [0-9a-f]* · tag S010-done · branch deleted" \
   && [ "$(git -C "$d" branch --show-current)" = "main" ] && grep -q "cart work" "$d/src/app.txt" \
   && git -C "$d" rev-parse -q --verify refs/tags/S010-done >/dev/null && ! git -C "$d" rev-parse -q --verify slice/S010 >/dev/null \
   && [ "$tree_s010" = '["done","PASS"]' ] && [ "$(jq -r .patch_id <<<"$merge_line")" = "$P10" ] \
   && jq -e '.verdict == "done" and (.signals[0] | startswith("low requires"))' <<<"$merge_line" >/dev/null \
   && [ "$(git -C "$d" log -1 --format=%s S010-done)" = "feat: Shopper can keep cart S010 (S010)" ] \
   && [ -z "$(git -C "$d" status --porcelain --untracked-files=no)" ]; then
  ok "land-slice squash-merges from a serial slice checkout, tags, logs merge done with the CONTROLS line, records the risk gate and deletes the branch"
else
  bad "land-slice squash-merges from a serial slice checkout, tags, logs merge done with the CONTROLS line, records the risk gate and deletes the branch" "exit $status: $out / $tree_s010 / $merge_line"
fi

git -C "$d" branch -q slice/S011 S010-done~1
wt="$d/.worktrees/S011"
git -C "$d" worktree add -q "$wt" slice/S011
echo "cart rewrite" >> "$wt/src/app.txt"
git -C "$wt" commit -q -am "rewrite the same line"
P11=$(pid_of "$d" S011)
seed_receipt "$d" "$P11"
in_repo "$d" "$RECORD" S011 automated PASS --patch-id "$P11" >/dev/null
in_repo "$d" "$RECORD" S011 reviewer APPROVED --patch-id "$P11" --evidence unit-test-verified >/dev/null
main_before=$(git -C "$d" rev-parse main)
status=0; out=$(in_repo "$d" "$LAND" S011) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "conflict: src/app.txt" && echo "$out" | grep -q "re-dispatch its builder once" \
   && [ "$(git -C "$d" rev-parse main)" = "$main_before" ] && [ -z "$(git -C "$d" status --porcelain --untracked-files=no)" ]; then
  ok "land-slice finds a conflict before touching main and points at the rebase step"
else
  bad "land-slice finds a conflict before touching main and points at the rebase step" "exit $status: $out"
fi
git -C "$wt" reset -q --hard main
mkdir -p "$wt/tests" && echo "share test" > "$wt/tests/share.txt"
git -C "$wt" add tests/share.txt && git -C "$wt" commit -q -m "rebased onto main"
P11=$(pid_of "$d" S011)
seed_receipt "$d" "$P11"
in_repo "$d" "$RECORD" S011 automated PASS --patch-id "$P11" >/dev/null
in_repo "$d" "$RECORD" S011 reviewer APPROVED --patch-id "$P11" --evidence unit-test-verified >/dev/null
git -C "$d" checkout -q -b scratch main
status=0; out=$(in_repo "$d" "$LAND" S011) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "on 'scratch' — land from main"; then ok "land-slice refuses to land from an unrelated branch"; else bad "land-slice refuses to land from an unrelated branch" "exit $status: $out"; fi
git -C "$d" checkout -q main
status=0; out=$(in_repo "$d" "$LAND" S011 -m "feat(cart): share a saved cart (S011)") || status=$?
if [ "$status" -eq 0 ] && [ ! -d "$wt" ] && ! git -C "$d" rev-parse -q --verify slice/S011 >/dev/null \
   && [ "$(git -C "$d" log -1 --format=%s S011-done)" = "feat(cart): share a saved cart (S011)" ] && [ -f "$d/tests/share.txt" ]; then
  ok "land-slice removes the slice's worktree with its branch, and takes a commit message"
else
  bad "land-slice removes the slice's worktree with its branch, and takes a commit message" "exit $status: $out"
fi
status=0; out=$(in_repo "$d" "$LAND" S011) || status=$?
if [ "$status" -eq 1 ]; then ok "land-slice refuses a slice that already landed"; else bad "land-slice refuses a slice that already landed" "exit $status: $out"; fi
rm -rf "$d"


summary
