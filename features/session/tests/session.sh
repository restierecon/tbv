#!/bin/bash

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=tests/lib.sh
. "$HERE/../../../tests/lib.sh"

hz() { HOME="$hhome" "$hhome/.tbv/scripts/harness.sh" "$@" 2>&1; }

echo "== session-start.sh — resume context in one injection =="
nv=$(mktemp -d)
out=$(cd "$nv" && "$SESSION_START" </dev/null 2>&1)
rm -rf "$nv"
if [ -z "$out" ]; then ok "silent without tbv/"; else bad "silent without tbv/" "$out"; fi
repo=$(make_repo)
echo '{"slices":[{"id":"S003","title":"User can export notes","status":"todo","depends_on":["S001"]}]}' \
  > "$repo/tbv/task-tree.json"
git -C "$repo" worktree add -q "$repo/.worktrees/S009" -b slice/S009
out=$(cd "$repo" && "$SESSION_START" </dev/null 2>&1)
if echo "$out" | grep -q "S003 · todo · \[S001\]" && echo "$out" | grep -q "leftover worktrees" \
   && echo "$out" | grep -q "S009" && ! echo "$out" | grep -q "init-codebase"; then
  ok "prints live-slice summary and leftover worktrees, no migration hint"
else
  bad "prints live-slice summary and leftover worktrees, no migration hint" "$out"
fi
rm -rf "$repo"

repo=$(make_repo)
mkdir -p "$repo/tbv/memory" "$repo/tbv/handoffs"
echo "SESSION-SENTINEL" > "$repo/tbv/memory/session.md"
echo "HANDOFF-SENTINEL" > "$repo/tbv/handoffs/current.md"
echo '{"slices":[{"id":"S007","status":"building","depends_on":[],"title":"User can resume"}]}' > "$repo/tbv/task-tree.json"
git -C "$repo" add -A && git -C "$repo" commit -q -m "old tbv"
out=$(cd "$repo" && "$SESSION_START" </dev/null 2>&1)
if [ "$(echo "$out" | grep -c 'init-codebase')" -eq 1 ] && echo "$out" | grep -q 'S007' \
   && ! echo "$out" | grep -q 'SENTINEL'; then
  ok "a retired memory layer gets a one-line migration hint, never injected"
else
  bad "a retired memory layer gets a one-line migration hint, never injected" "$out"
fi
if [ -f "$repo/tbv/memory/session.md" ] && [ -f "$repo/tbv/handoffs/current.md" ] \
   && [ -z "$(git -C "$repo" status --porcelain -- tbv)" ]; then
  ok "session-start deletes nothing from a retired memory layer"
else
  bad "session-start deletes nothing from a retired memory layer" "$(git -C "$repo" status --porcelain)"
fi
rm -rf "$repo"

echo "== harness.sh — a session is told when the install is outdated, modified or too old =="
hroot=$(mktemp -d)
horigin="$hroot/origin.git" hsrc="$hroot/src" hhome="$hroot/home"
git init -q --bare -b main "$horigin"
git init -q -b main "$hsrc"
git -C "$hsrc" config user.email t@t && git -C "$hsrc" config user.name t
mkdir -p "$hsrc/agents" "$hsrc/scripts" "$hhome/.tbv/agents"
cp -R "$ROOT/scripts" "$hhome/.tbv/scripts"
cp "$ROOT/scripts/gate.sh" "$hsrc/scripts/gate.sh"
echo one > "$hsrc/agents/a.md"
# shellcheck disable=SC2016
printf '#!/bin/bash\nsrc=$(cd "$(dirname "$0")/.." && pwd)\ncp "$src"/agents/*.md "$HOME/.tbv/agents/"\n"$HOME/.tbv/scripts/harness.sh" stamp "$src"\n' > "$hsrc/scripts/install.sh"
chmod +x "$hsrc/scripts/install.sh"
git -C "$hsrc" add -A && git -C "$hsrc" commit -q -m one
git -C "$hsrc" remote add origin "$horigin" && git -C "$hsrc" push -q -u origin main
hurl=$(git -C "$hsrc" remote get-url origin)
HOME="$hhome" "$hsrc/scripts/install.sh" >/dev/null
if [ -z "$(hz check)" ]; then ok "check is silent when the install matches its clone and the remote"; else bad "check is silent when the install matches its clone and the remote" "$(hz check)"; fi
echo two > "$hsrc/agents/a.md"
git -C "$hsrc" commit -q -am two
out=$(hz check)
if echo "$out" | grep -q "^outdated: .* is installed, and its clone at $hsrc is already at $(git -C "$hsrc" rev-parse --short=7 HEAD) — run: $hsrc/scripts/install.sh" \
   && echo "$out" | head -1 | grep -q "tell the human once"; then
  ok "a clone that was pulled but not installed is reported, with the command that fixes it"
else
  bad "a clone that was pulled but not installed is reported, with the command that fixes it" "$out"
fi
git -C "$hsrc" push -q origin main
git -C "$hsrc" reset -q --hard HEAD~1
HOME="$hhome" "$hsrc/scripts/install.sh" >/dev/null
out=$(hz check)
if echo "$out" | grep -q "^update available: $hurl is at $(git -C "$horigin" rev-parse --short=7 main), ahead of the clone at $hsrc — run: $hhome/.tbv/scripts/tbv update"; then
  ok "a remote that moved ahead of the clone is reported as an update"
else
  bad "a remote that moved ahead of the clone is reported as an update" "$out"
fi
mv "$horigin" "$horigin.away"
if hz check | grep -q "^update available"; then ok "the remote is asked at most once a day: the answer is cached"; else bad "the remote is asked at most once a day: the answer is cached" "$(hz check)"; fi
mv "$horigin.away" "$horigin"
if [ -z "$(TBV_OFFLINE=1 hz check)" ]; then ok "TBV_OFFLINE=1 never asks the remote"; else bad "TBV_OFFLINE=1 never asks the remote" "$(TBV_OFFLINE=1 hz check)"; fi
nv=$(mktemp -d)
out=$(cd "$nv" && HOME="$hhome" "$hhome/.tbv/scripts/session-start.sh" </dev/null 2>&1)
if echo "$out" | grep -q "^update available"; then ok "session-start passes the notice on in a project with no tbv/ commits"; else bad "session-start passes the notice on in a project with no tbv/ commits" "$out"; fi
out=$(cd "$nv" && echo '{"hook_event_name":"SessionStart"}' | HOME="$hhome" "$hhome/.tbv/scripts/session-start.sh" 2>&1)
if echo "$out" | jq -e '.hookSpecificOutput.additionalContext | test("update available")' >/dev/null 2>&1; then
  ok "the notice reaches Claude Code as SessionStart context"
else
  bad "the notice reaches Claude Code as SessionStart context" "$out"
fi
rm -rf "$nv"
echo "local edit" >> "$hsrc/agents/a.md"
status=0; out=$(hz update) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "uncommitted changes"; then ok "update refuses a clone with uncommitted changes"; else bad "update refuses a clone with uncommitted changes" "exit $status: $out"; fi
git -C "$hsrc" checkout -q -- agents/a.md
status=0; out=$(hz update) || status=$?
if [ "$status" -eq 0 ] && [ "$(cat "$hhome/.tbv/agents/a.md")" = "two" ] && [ -z "$(hz check)" ] \
   && grep -q "^commit=$(git -C "$horigin" rev-parse main)$" "$hhome/.tbv/tbv.version"; then
  ok "update fast-forwards the clone, reinstalls from it and leaves nothing to report"
else
  bad "update fast-forwards the clone, reinstalls from it and leaves nothing to report" "exit $status: $out"
fi
if hz update | grep -q "^already up to date"; then ok "update is a no-op when nothing changed"; else bad "update is a no-op when nothing changed" "$(hz update)"; fi
echo tampered >> "$hhome/.tbv/scripts/gate.sh"
rm "$hhome/.tbv/agents/a.md"
out=$(hz check)
if echo "$out" | grep -q "^modified: 2 installed file(s) no longer match what install.sh put there (first: agents/a.md)"; then
  ok "an installed file that was edited or deleted is reported"
else
  bad "an installed file that was edited or deleted is reported" "$out"
fi
status=0; out=$(hz status) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "^installed: " && echo "$out" | grep -q "^modified: 2"; then ok "status exits 1 and lists what is wrong"; else bad "status exits 1 and lists what is wrong" "exit $status: $out"; fi
HOME="$hhome" "$hsrc/scripts/install.sh" >/dev/null
proj=$(mktemp -d)
mkdir -p "$proj/tbv"
printf '# P\n- harness: 2099-01-01T00:00:00Z (abc1234)\n' > "$proj/tbv/project.md"
if hz require "$proj" | grep -q "^too old for this project: tbv/project.md needs harness 2099-01-01T00:00:00Z or newer"; then
  ok "a project that pins a newer harness than the one installed says so"
else
  bad "a project that pins a newer harness than the one installed says so" "$(hz require "$proj")"
fi
hz pin > "$proj/tbv/project.md"
if grep -q '^- harness: 20[0-9-]*T[0-9:]*Z ([0-9a-f]\{7\})$' "$proj/tbv/project.md" && [ -z "$(hz require "$proj")" ]; then
  ok "pin writes the installed revision, and a project pinned to it is satisfied"
else
  bad "pin writes the installed revision, and a project pinned to it is satisfied" "$(cat "$proj/tbv/project.md")"
fi
hook=$(hz project-hook | jq -r '.hooks.SessionStart[0].hooks[0].command')
empty=$(mktemp -d)
if HOME="$empty" sh -c "$hook" | grep -q "tbv is not installed on this machine.*git clone $hurl && ./scripts/install.sh" \
   && [ -z "$(HOME="$hhome" sh -c "$hook")" ]; then
  ok "the project hook speaks only on a machine with no install, and names the repository to clone"
else
  bad "the project hook speaks only on a machine with no install, and names the repository to clone" "$hook"
fi
git -C "$hsrc" remote set-url origin "https://user:s3cret@example.test/x.git"
HOME="$hhome" "$hsrc/scripts/install.sh" >/dev/null
if grep -q '^origin=https://example.test/x.git$' "$hhome/.tbv/tbv.version" && ! grep -q s3cret "$hhome/.tbv/tbv.version"; then
  ok "credentials in the clone's remote URL never reach the stamp"
else
  bad "credentials in the clone's remote URL never reach the stamp" "$(grep origin "$hhome/.tbv/tbv.version")"
fi
rm -rf "$hroot" "$proj" "$empty"
if [ -z "$("$ROOT/scripts/harness.sh" check 2>&1)" ]; then ok "check is silent when run from a clone, where nothing is installed"; else bad "check is silent when run from a clone, where nothing is installed" "$("$ROOT/scripts/harness.sh" check 2>&1)"; fi

echo "== memory layer retired (resume = session-start.sh + git + task-tree.json) =="
if [ ! -e "$ROOT/agents/scribe.md" ] && [ ! -e "$ROOT/skills/compaction" ]; then
  ok "scribe agent and compaction skill are not shipped"
else
  bad "scribe agent and compaction skill are not shipped" "still present"
fi
if grep -qE 'scribe|session\.md|hot\.md|handoffs' "$ROOT/PROTOCOL.md"; then
  bad "CLAUDE.md names no scribe or memory file" "$(grep -nE 'scribe|session\.md|hot\.md|handoffs' "$ROOT/PROTOCOL.md")"
else
  ok "CLAUDE.md names no scribe or memory file"
fi
if grep -qE 'Create directories:.*tbv/(memory|handoffs)|Create tbv/memory' "$ROOT/skills/init-codebase/SKILL.md"; then
  bad "init-codebase no longer creates the memory layer" "found"
else
  ok "init-codebase no longer creates the memory layer"
fi
if grep -q 'git rm -r' "$ROOT/skills/init-codebase/SKILL.md"; then
  ok "init-codebase migrates an old tbv/ folder with git rm"
else
  bad "init-codebase migrates an old tbv/ folder with git rm" "no migration step"
fi


summary
