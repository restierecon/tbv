#!/bin/bash

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=tests/lib.sh
. "$HERE/../../../tests/lib.sh"

echo "== jq-text.sh — native Windows jq writes CRLF; the scripts must not see the CR =="
crlf_bin=$(mktemp -d)
real_jq=$(command -v jq)
# shellcheck disable=SC2016
printf '#!/bin/bash\n"%s" "$@" | sed "s/$/\\r/"\nexit "${PIPESTATUS[0]}"\n' "$real_jq" > "$crlf_bin/jq"
chmod +x "$crlf_bin/jq"
got=$(PATH="$crlf_bin:$PATH" bash -c '. "$1"; jq -rn "\"S001\"" | od -An -c | tr -d " \n"' _ "$ROOT/scripts/jq-text.sh")
if [ "$got" = 'S001\n' ]; then ok "with a CRLF jq, the helper strips the CR from jq's output"; else bad "with a CRLF jq, the helper strips the CR from jq's output" "got: $got"; fi
status=0; PATH="$crlf_bin:$PATH" bash -c '. "$1"; jq -en false >/dev/null' _ "$ROOT/scripts/jq-text.sh" || status=$?
if [ "$status" -eq 1 ]; then ok "the helper keeps jq's exit status (jq -e false still exits 1)"; else bad "the helper keeps jq's exit status (jq -e false still exits 1)" "exit $status"; fi
lf_bin=$(mktemp -d)
# shellcheck disable=SC2016
printf '#!/bin/bash\n"%s" "$@" | tr -d "\\r"\nexit "${PIPESTATUS[0]}"\n' "$real_jq" > "$lf_bin/jq"
chmod +x "$lf_bin/jq"
got=$(PATH="$lf_bin:$PATH" bash -c '. "$1"; type -t jq' _ "$ROOT/scripts/jq-text.sh")
if [ "$got" = "file" ]; then ok "with a jq that writes plain LF, the helper leaves jq alone"; else bad "with a jq that writes plain LF, the helper leaves jq alone" "jq is a $got"; fi
repo=$(make_repo)
(cd "$repo" && PATH="$crlf_bin:$PATH" "$LOG_EVENT" S001 gate PASS --patch-id abc >/dev/null 2>&1)
if [ -s "$repo/tbv/log.jsonl" ] && ! grep -q $'\r' "$repo/tbv/log.jsonl" && [ "$(tail -1 "$repo/tbv/log.jsonl" | jq -r .patch_id)" = "abc" ]; then
  ok "log-event.sh writes a clean LF line even when jq writes CRLF"
else
  bad "log-event.sh writes a clean LF line even when jq writes CRLF" "$(od -c "$repo/tbv/log.jsonl" | tail -3)"
fi
rm -rf "$repo" "$crlf_bin" "$lf_bin"

echo "== jq without admin rights — ~/.tbv/bin and fetch-jq.sh =="
jq_name=jq
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) jq_name=jq.exe ;; esac
sha256_of() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1 | tr -d '*'; }
nojq_home=$(mktemp -d)
nojq_path=$(mktemp -d)
mkdir -p "$nojq_home/.tbv/bin"
# shellcheck disable=SC2016
printf '#!/bin/bash\nexec "%s" "$@"\n' "$real_jq" > "$nojq_home/.tbv/bin/jq"
chmod +x "$nojq_home/.tbv/bin/jq"
# shellcheck disable=SC2016
got=$(env HOME="$nojq_home" PATH="$nojq_path" "$(command -v bash)" -c '. "$1"; jq -rn "\"S001\""' _ "$ROOT/scripts/jq-text.sh" 2>/dev/null | tr -d '\r')
if [ "$got" = "S001" ]; then ok "with no jq on PATH, the helper finds the one in ~/.tbv/bin"; else bad "with no jq on PATH, the helper finds the one in ~/.tbv/bin" "got: $got"; fi
got=$(HOME="$nojq_home" bash -c '. "$1"; type -P jq' _ "$ROOT/scripts/jq-text.sh")
if [ "$got" = "$real_jq" ]; then ok "a jq already on PATH wins over ~/.tbv/bin"; else bad "a jq already on PATH wins over ~/.tbv/bin" "got: $got"; fi
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) ;;
  *)
    shadows=() nojq_dirs=""
    IFS=: read -ra path_dirs <<< "$PATH"
    for d in "${path_dirs[@]}"; do
      if [ -e "$d/jq" ]; then
        s=$(mktemp -d); ln -s "$d"/* "$s/" 2>/dev/null; rm -f "$s/jq"; shadows+=("$s"); d=$s
      fi
      nojq_dirs="${nojq_dirs:+$nojq_dirs:}$d"
    done
    status=0
    echo '{"tool_name":"Bash","tool_input":{"command":"git push --force origin main"}}' \
      | env HOME="$nojq_home" PATH="$nojq_dirs" bash "$GUARD" >/dev/null 2>&1 || status=$?
    allow=0
    echo '{"tool_name":"Bash","tool_input":{"command":"ls"}}' \
      | env HOME="$nojq_home" PATH="$nojq_dirs" bash "$GUARD" >/dev/null 2>&1 || allow=$?
    leaked=$(env PATH="$nojq_dirs" bash -c 'command -v jq')
    if [ -n "$leaked" ]; then
      bad "guard.sh enforces its rules with only the ~/.tbv/bin jq" "could not hide the system jq: $leaked"
    elif [ "$status" -eq 2 ] && [ "$allow" -eq 0 ]; then
      ok "guard.sh enforces its rules with only the ~/.tbv/bin jq"
    else
      bad "guard.sh enforces its rules with only the ~/.tbv/bin jq" "force-push exit $status (want 2), ls exit $allow (want 0)"
    fi
    rm -rf "${shadows[@]}" ;;
esac
rm -rf "$nojq_home" "$nojq_path"

src=$(mktemp -d)
cp "$real_jq" "$src/release-jq"
cp "$real_jq" "$src/probe-$jq_name"
dest=$(mktemp -d)
if ! "$src/probe-$jq_name" --version >/dev/null 2>&1; then
  echo "  SKIP  fetch-jq.sh installs a download whose checksum matches (this machine's jq at $real_jq doesn't run once copied, e.g. a package-manager shim)"
else
  status=0; out=$("$FETCH_JQ" "$dest/bin" --url "$(file_url "$src/release-jq")" --sha256 "$(sha256_of "$src/release-jq")" 2>&1) || status=$?
  if [ "$status" -eq 0 ] && [ "$out" = "$dest/bin/$jq_name" ] && [ "$("$dest/bin/$jq_name" -rn '"ok"' | tr -d '\r')" = "ok" ]; then
    ok "fetch-jq.sh installs a download whose checksum matches, and prints where"
  else
    bad "fetch-jq.sh installs a download whose checksum matches, and prints where" "exit $status: $out"
  fi
fi
rm -rf "$dest"; dest=$(mktemp -d)
status=0; out=$("$FETCH_JQ" "$dest/bin" --url "$(file_url "$src/release-jq")" --sha256 0000000000000000000000000000000000000000000000000000000000000000 2>&1) || status=$?
if [ "$status" -ne 0 ] && echo "$out" | grep -q "checksum mismatch" && [ -z "$(ls -A "$dest/bin" 2>/dev/null)" ]; then
  ok "fetch-jq.sh refuses a download whose checksum doesn't match and leaves nothing behind"
else
  bad "fetch-jq.sh refuses a download whose checksum doesn't match and leaves nothing behind" "exit $status: $out; left: $(ls -A "$dest/bin" 2>/dev/null)"
fi
printf 'not a program\n' > "$src/broken"
status=0; out=$("$FETCH_JQ" "$dest/bin" --url "$(file_url "$src/broken")" --sha256 "$(sha256_of "$src/broken")" 2>&1) || status=$?
if [ "$status" -ne 0 ] && echo "$out" | grep -q "doesn't run" && [ -z "$(ls -A "$dest/bin" 2>/dev/null)" ]; then
  ok "fetch-jq.sh refuses a download that doesn't run, even with a matching checksum"
else
  bad "fetch-jq.sh refuses a download that doesn't run, even with a matching checksum" "exit $status: $out"
fi
status=0; out=$("$FETCH_JQ" "$dest/bin" --url "$(file_url "$src/release-jq")" 2>&1) || status=$?
if [ "$status" -ne 0 ] && echo "$out" | grep -q "go together"; then
  ok "fetch-jq.sh never takes a custom URL without its checksum"
else
  bad "fetch-jq.sh never takes a custom URL without its checksum" "exit $status: $out"
fi
rm -rf "$src" "$dest"
pinned=$(grep -cE '^    jq-(linux|macos)-(amd64|arm64)\) +sum=[0-9a-f]{64} ;;$|^    jq-windows-amd64\.exe\) sum=[0-9a-f]{64} ;;$' "$FETCH_JQ")
# shellcheck disable=SC2016
if [ "$pinned" -eq 5 ] && grep -q '"\$SRC/scripts/fetch-jq.sh" "\$DEST/bin"' "$INSTALL"; then
  ok "install.sh fetches a jq pinned by SHA-256 for every platform it supports"
else
  bad "install.sh fetches a jq pinned by SHA-256 for every platform it supports" "$pinned pinned checksums"
fi

echo "== Cursor hook payloads =="
status=0; out=$(cursor_shell 'git push --force origin main') || status=$?
if [ "$status" -eq 2 ] && [ "$(echo "$out" | jq -r .permission)" = "deny" ]; then
  ok "guard denies a Cursor shell command with deny JSON + exit 2"
else
  bad "guard denies a Cursor shell command with deny JSON + exit 2" "exit $status: $out"
fi
status=0; out=$(cursor_shell 'ls -la') || status=$?
if [ "$status" -eq 0 ] && [ "$(echo "$out" | jq -r .permission)" = "allow" ]; then
  ok "guard allows a safe Cursor shell command with allow JSON"
else
  bad "guard allows a safe Cursor shell command with allow JSON" "exit $status: $out"
fi
out=$(guard_bash 'ls -la')
if [ -z "$out" ]; then ok "guard prints nothing for Claude Code payloads"; else bad "guard prints nothing for Claude Code payloads" "$out"; fi

repo=$(make_repo)
git -C "$repo" checkout -q -b slice/S004
echo change > "$repo/file.txt"
before=$(commits "$repo")
(cd /tmp && jq -n --arg r "$repo" '{hook_event_name: "stop", status: "completed", workspace_roots: [$r]}' \
  | "$CHECKPOINT" >/dev/null 2>&1)
after=$(commits "$repo")
if [ "$after" -eq $((before + 1)) ]; then ok "checkpoint finds the project via workspace_roots"; else bad "checkpoint finds the project via workspace_roots" "commits $before->$after"; fi
rm -rf "$repo"

repo=$(make_repo)
printf '<!-- skeletoncrew:protocol:begin old -->\nstale\n<!-- skeletoncrew:protocol:end -->\n' > "$repo/AGENTS.md"
out=$(cd /tmp && jq -n --arg r "$repo" '{hook_event_name: "sessionStart", workspace_roots: [$r]}' \
  | AGENTS_MD_SRC="$ROOT/PROTOCOL.md" "$SESSION_START" 2>/dev/null)
if echo "$out" | jq -e '.additional_context | test("git reality check")' >/dev/null 2>&1 \
   && grep -q "Autonomous Engineering Protocol" "$repo/AGENTS.md" && ! grep -q "^stale$" "$repo/AGENTS.md"; then
  ok "session-start answers Cursor with additional_context JSON and refreshes AGENTS.md"
else
  bad "session-start answers Cursor with additional_context JSON and refreshes AGENTS.md" "$out"
fi
printf '<!-- skeletoncrew:protocol:begin old -->\nstale\n<!-- skeletoncrew:protocol:end -->\n' > "$repo/AGENTS.md"
(cd "$repo" && AGENTS_MD_SRC="$ROOT/PROTOCOL.md" "$SESSION_START" </dev/null >/dev/null 2>&1)
if ! grep -q "^stale$" "$repo/AGENTS.md"; then ok "session-start refreshes AGENTS.md under Claude Code too"; else bad "session-start refreshes AGENTS.md under Claude Code too" "still stale"; fi
rm -rf "$repo"

echo "== generate-agents.sh / agents-md.sh =="
gen=$(mktemp -d)
"$GENERATE" copilot "$gen/copilot" >/dev/null
"$GENERATE" cursor "$gen/cursor" >/dev/null
n_src=$(find "$ROOT/agents" -name '*.md' | wc -l)
if [ "$(find "$gen/copilot" -name '*.agent.md' | wc -l)" -eq $((n_src + 1)) ]; then
  ok "copilot target emits every agent plus the orchestrator"
else
  bad "copilot target emits every agent plus the orchestrator" "$(ls "$gen/copilot")"
fi
if grep -q "^readonly: true" "$gen/cursor/reviewer.md" && grep -q "^readonly: true" "$gen/cursor/auditor.md" \
   && grep -q "^readonly: false" "$gen/cursor/builder.md" && grep -q "^model: inherit" "$gen/cursor/reviewer.md"; then
  ok "cursor target maps write-less agents to readonly, every model to inherit"
else
  bad "cursor target maps write-less agents to readonly, every model to inherit" "$(grep -h '^readonly\|^model' "$gen"/cursor/*.md | tr '\n' ' ')"
fi
roster_ok=1
for f in "$ROOT"/agents/*.md; do
  grep -q "^agents: .*'$(basename "$f" .md)'" "$gen/copilot/orchestrator.agent.md" || roster_ok=0
done
if [ "$roster_ok" -eq 1 ]; then ok "copilot orchestrator may dispatch every agent in agents/"; else bad "copilot orchestrator may dispatch every agent in agents/" "$(grep '^agents:' "$gen/copilot/orchestrator.agent.md")"; fi
if grep -q "^readonly: true" "$gen/cursor/retro.md" && grep -q "^tools: \['read', 'search'\]" "$gen/copilot/retro.agent.md"; then
  ok "retro is read-only under Cursor and Copilot"
else
  bad "retro is read-only under Cursor and Copilot" "$(grep -h '^readonly\|^tools' "$gen/cursor/retro.md" "$gen/copilot/retro.agent.md")"
fi
if grep -q "^tools: \['read', 'edit', 'search', 'execute'\]" "$gen/copilot/builder.agent.md"; then
  ok "copilot collapses Write and Edit into one 'edit' toolset"
else
  bad "copilot collapses Write and Edit into one 'edit' toolset" "$(grep '^tools' "$gen/copilot/builder.agent.md")"
fi
if grep -qF 'Git\bin\bash.exe' "$gen/cursor/builder.md" && grep -qF 'Git\bin\bash.exe' "$gen/copilot/builder.agent.md" \
   && grep -qF 'Git\bin\bash.exe' "$gen/copilot/orchestrator.agent.md"; then
  ok "Cursor and Copilot agents say how to reach the bash scripts from PowerShell, Cursor's agent shell on Windows"
else
  bad "Cursor and Copilot agents say how to reach the bash scripts from PowerShell, Cursor's agent shell on Windows" "$(tail -2 "$gen/cursor/builder.md")"
fi
if grep -q "gate.sh once per slice" "$gen/copilot/orchestrator.agent.md" && ! grep -q "run gates" "$gen/copilot/orchestrator.agent.md"; then
  ok "copilot orchestrator runs gate 2 itself, so it sees a test line over the budget"
else
  bad "copilot orchestrator runs gate 2 itself, so it sees a test line over the budget" "$(grep -n 'gate' "$gen/copilot/orchestrator.agent.md")"
fi
skill_path=".tbv/skills/crap-hotspots/SKILL.md"
if grep -q "gate.crap.max" "$gen/cursor/builder.md" && grep -q "gate.crap.max" "$gen/copilot/builder.agent.md" \
   && grep -q "crap.log" "$gen/cursor/reviewer.md" && grep -q "crap.log" "$gen/copilot/reviewer.agent.md" \
   && grep -qF "$skill_path" "$gen/copilot/orchestrator.agent.md"; then
  ok "Cursor and Copilot agents carry the CRAP rules, and the orchestrator names the skill by path"
else
  bad "Cursor and Copilot agents carry the CRAP rules, and the orchestrator names the skill by path" "$(grep -l crap "$gen"/cursor/* "$gen"/copilot/* | tr '\n' ' ')"
fi
status=0; "$GENERATE" bogus >/dev/null 2>&1 || status=$?
if [ "$status" -eq 1 ]; then ok "unknown target exits 1"; else bad "unknown target exits 1" "exit $status"; fi
proj="$gen/proj"; mkdir -p "$proj"
first=$(AGENTS_MD_SRC="$ROOT/PROTOCOL.md" "$AGENTS_MD" "$proj")
second=$(AGENTS_MD_SRC="$ROOT/PROTOCOL.md" "$AGENTS_MD" "$proj")
if [ -n "$first" ] && [ -z "$second" ] && grep -q "Autonomous Engineering Protocol" "$proj/AGENTS.md"; then
  ok "agents-md creates AGENTS.md once and is a no-op when unchanged"
else
  bad "agents-md creates AGENTS.md once and is a no-op when unchanged" "first=$first second=$second"
fi
# shellcheck disable=SC2016
if grep -qF '& "$env:ProgramFiles\Git\bin\bash.exe" -c' "$proj/AGENTS.md"; then
  ok "AGENTS.md tells Cursor and Copilot how to reach the bash scripts from PowerShell"
else
  bad "AGENTS.md tells Cursor and Copilot how to reach the bash scripts from PowerShell" "$(sed -n '2,6p' "$proj/AGENTS.md")"
fi
if grep -q "A \`crap\` FAIL goes back to the builder, and so does a \`mutation\` FAIL" "$proj/AGENTS.md" && grep -qF "$skill_path" "$proj/AGENTS.md" \
   && grep -qF ".tbv/skills/mutation-survivors/SKILL.md" "$proj/AGENTS.md"; then
  ok "AGENTS.md gives Cursor and Copilot the CRAP gate rule and the skill's path"
else
  bad "AGENTS.md gives Cursor and Copilot the CRAP gate rule and the skill's path" "$(grep -n crap "$proj/AGENTS.md")"
fi
printf '# Mine above\n<!-- skeletoncrew:protocol:begin x -->\nstale\n<!-- skeletoncrew:protocol:end -->\n# Mine below\n' > "$proj/AGENTS.md"
AGENTS_MD_SRC="$ROOT/PROTOCOL.md" "$AGENTS_MD" "$proj" >/dev/null
if [ "$(head -1 "$proj/AGENTS.md")" = "# Mine above" ] && [ "$(tail -1 "$proj/AGENTS.md")" = "# Mine below" ] \
   && ! grep -q "^stale$" "$proj/AGENTS.md" && [ "$(grep -c 'skeletoncrew:protocol:begin' "$proj/AGENTS.md")" -eq 1 ]; then
  ok "agents-md replaces a stale block in place and keeps the user's own text"
else
  bad "agents-md replaces a stale block in place and keeps the user's own text" "$(head -3 "$proj/AGENTS.md")"
fi
printf '# Existing notes\n' > "$proj/AGENTS.md"
AGENTS_MD_SRC="$ROOT/PROTOCOL.md" "$AGENTS_MD" "$proj" >/dev/null
if [ "$(head -1 "$proj/AGENTS.md")" = "# Existing notes" ] && grep -q "skeletoncrew:protocol:end" "$proj/AGENTS.md"; then
  ok "agents-md appends the block to an AGENTS.md that has none"
else
  bad "agents-md appends the block to an AGENTS.md that has none" "$(head -3 "$proj/AGENTS.md")"
fi
rm -rf "$gen"

echo "== settings.json =="
if jq -e '.env.CLAUDE_CODE_USE_POWERSHELL_TOOL == "0"' "$ROOT/settings.json" >/dev/null; then
  ok "settings.json keeps Claude Code on Windows in Git Bash, the only shell guard.sh can read"
else
  bad "settings.json keeps Claude Code on Windows in Git Bash, the only shell guard.sh can read" "$(jq -c '.env' "$ROOT/settings.json")"
fi

echo "== install.sh — never clobbers what the user already has =="
home=$(mktemp -d)
mkdir -p "$home/.claude" "$home/.cursor"
echo '{"mine": true}' > "$home/.claude/settings.json"
echo "# my own global rules" > "$home/.claude/CLAUDE.md"
echo '{"mine": true}' > "$home/.cursor/hooks.json"
HOME="$home" TBV_OFFLINE=1 "$INSTALL" >/dev/null 2>&1
if [ "$(jq -r .mine "$home/.claude/settings.json")" = "true" ] && [ "$(jq -r .mine "$home"/.claude/settings.json.bak-*)" = "true" ]; then
  ok "install keeps what an existing settings.json holds and backs the file up"
else
  bad "install keeps what an existing settings.json holds and backs the file up" "$(ls "$home/.claude")"
fi
mapped=$(mktemp -d)
git -C "$mapped" init -q -b main && printf 'echo hi\n' > "$mapped/a.sh" && git -C "$mapped" add -A && git -C "$mapped" -c user.email=t@t -c user.name=t commit -q -m i
if (cd "$mapped" && "$home/.tbv/scripts/codebase-graph.py" build >/dev/null 2>&1) && [ -f "$mapped/.gate/graph.html" ] && [ ! -d "$home/.tbv/scripts/codemap/__pycache__" ]; then
  ok "the installed codebase-graph.py runs with its codemap package and leaves no bytecode behind"
else
  bad "the installed codebase-graph.py runs with its codemap package and leaves no bytecode behind" "$(ls "$home/.tbv/scripts")"
fi
rm -rf "$mapped"
if grep -q "my own global rules" "$home"/.claude/CLAUDE.md.bak-* 2>/dev/null && cmp -s "$ROOT/PROTOCOL.md" "$home/.claude/CLAUDE.md"; then
  ok "install backs up a differing CLAUDE.md before replacing it"
else
  bad "install backs up a differing CLAUDE.md before replacing it" "$(ls "$home/.claude")"
fi
if [ "$(jq -r .mine "$home/.cursor/hooks.json")" = "true" ] && ls "$home"/.cursor/hooks.json.new-* >/dev/null 2>&1; then
  ok "install keeps an existing Cursor hooks.json and drops the new one beside it"
else
  bad "install keeps an existing Cursor hooks.json and drops the new one beside it" "$(ls "$home/.cursor")"
fi
rm -rf "$home"

echo "== install.sh — settings merge and the version stamp =="
home=$(mktemp -d)
mkdir -p "$home/.claude"
echo '{"mine": true, "env": {"CLAUDE_CODE_USE_POWERSHELL_TOOL": "1"}, "permissions": {"deny": ["Bash(mine *)"]},
  "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "my-stop.sh"}]}, {"hooks": [{"type": "command", "command": "~/.tbv/scripts/checkpoint.sh"}]}]}}' > "$home/.claude/settings.json"
out=$(HOME="$home" TBV_OFFLINE=1 "$INSTALL" 2>&1)
s="$home/.claude/settings.json"
if [ "$(jq -r '.mine' "$s")" = "true" ] && [ "$(jq -r '.env.CLAUDE_CODE_USE_POWERSHELL_TOOL' "$s")" = "1" ] \
   && jq -e '.permissions.deny | index("Bash(mine *)") and index("Bash(sudo *)")' "$s" >/dev/null \
   && [ "$(jq -c '[.hooks.Stop[].hooks[].command]' "$s")" = '["my-stop.sh","bash ~/.tbv/scripts/claude-hook.sh checkpoint.sh"]' ] \
   && jq -e '.hooks.SessionStart[0].hooks[0].command == "bash ~/.tbv/scripts/claude-hook.sh session-start.sh"' "$s" >/dev/null; then
  ok "install adds its hooks and permissions to an existing settings.json, keeps every value of yours and replaces an older tbv hook"
else
  bad "install adds its hooks and permissions to an existing settings.json, keeps every value of yours and replaces an older tbv hook" "$(jq -c . "$s")"
fi
if [ "$(jq -r '.mine' "$home"/.claude/settings.json.bak-*)" = "true" ] && ! jq -e '.hooks.SessionStart' "$home"/.claude/settings.json.bak-* >/dev/null \
   && echo "$out" | grep -q "merged this setup's hooks"; then
  ok "the settings.json from before the merge is kept as a backup, and install says so"
else
  bad "the settings.json from before the merge is kept as a backup, and install says so" "$out"
fi
before=$(jq -cS . "$s")
sleep 1
HOME="$home" TBV_OFFLINE=1 "$INSTALL" >/dev/null 2>&1
if [ "$(jq -cS . "$s")" = "$before" ] && [ "$(find "$home/.claude" -name 'settings.json.bak-*' | wc -l | tr -d ' ')" = "1" ]; then
  ok "a second install changes nothing in settings.json and adds no hook twice"
else
  bad "a second install changes nothing in settings.json and adds no hook twice" "$(ls "$home/.claude")"
fi
if grep -q "^commit=$(git -C "$REPO" rev-parse HEAD)$" "$home/.tbv/tbv.version" && grep -q "^source=$REPO$" "$home/.tbv/tbv.version" \
   && grep -q ' scripts/gate.sh$' "$home/.tbv/tbv.manifest" && echo "$out" | grep -q "^Version: $(git -C "$REPO" rev-parse --short=7 HEAD) "; then
  ok "install records the commit it installed, where from, and a hash of every file it put in place"
else
  bad "install records the commit it installed, where from, and a hash of every file it put in place" "$(cat "$home/.tbv/tbv.version")"
fi
if [ -z "$(HOME="$home" TBV_OFFLINE=1 "$home/.tbv/scripts/harness.sh" check)" ] \
   && HOME="$home" TBV_OFFLINE=1 "$home/.tbv/scripts/tbv" version | grep -q "^status: up to date, files unmodified"; then
  ok "a fresh install checks out clean, and tbv version says so"
else
  bad "a fresh install checks out clean, and tbv version says so" "$(HOME="$home" TBV_OFFLINE=1 "$home/.tbv/scripts/tbv" version)"
fi
echo "not json" > "$s"
out=$(HOME="$home" TBV_OFFLINE=1 "$INSTALL" 2>&1)
if [ "$(cat "$s")" = "not json" ] && ls "$home"/.claude/settings.json.new-* >/dev/null 2>&1 && echo "$out" | grep -q "could not be merged"; then
  ok "a settings.json that can't be merged is left alone, with the new one beside it"
else
  bad "a settings.json that can't be merged is left alone, with the new one beside it" "$out"
fi
rm -rf "$home"

home=$(mktemp -d)
HOME="$home" TBV_OFFLINE=1 TBV_TOOLS=claude,cursor "$INSTALL" >/dev/null 2>&1
guard_cmd=$(jq -r '.hooks.PreToolUse[].hooks[].command | select(endswith(" guard.sh"))' "$home/.claude/settings.json" | sed "s#~#$home#")
claude_hook() { printf '%s' "$1" | HOME="$home" bash -c "$guard_cmd" >/dev/null 2>&1; }
push='{"hook_event_name": "preToolUse", "cursor_version": "3.0.0", "tool_name": "Shell", "tool_input": {"command": "git push --force origin main"}}'
s1=0; claude_hook "$push" || s1=$?
s2=0; claude_hook '{"hook_event_name": "PreToolUse", "tool_name": "Bash", "tool_input": {"command": "git push --force origin main"}}' || s2=$?
mv "$home/.cursor/hooks.json" "$home/.cursor/hooks.off"
s3=0; claude_hook "$push" || s3=$?
if [ "$s1" -eq 0 ] && [ "$s2" -eq 2 ] && [ "$s3" -eq 2 ]; then
  ok "Cursor runs tbv's ~/.claude/settings.json hooks once: they stand down only when Cursor's own hooks file is tbv's"
else
  bad "Cursor runs tbv's ~/.claude/settings.json hooks once: they stand down only when Cursor's own hooks file is tbv's" "cursor $s1, claude $s2, cursor without tbv hooks $s3 ($guard_cmd)"
fi
rm -rf "$home"

echo "== VS Code Local harness — native hooks file, its payloads and its edit tools =="
expect_block "guard blocks a .env edit inside VS Code's multi_replace_string_in_file" \
  copilot_call multi_replace_string_in_file '{"replacements":[{"filePath":"src/a.ts"},{"filePath":"config/.env"}]}'
expect_block "guard blocks a risk-policy edit sent as VS Code's apply_patch" \
  copilot_call apply_patch "$(patch_input tbv/risk-policy.json)"
expect_allow "guard allows an ordinary apply_patch" \
  copilot_call apply_patch "$(patch_input src/app.ts)"
expect_block "guard blocks an apply_patch that edits .env alongside .env.example" \
  copilot_call apply_patch "$(jq -n '{input: "*** Begin Patch\n*** Update File: .env.example\n@@\n-a\n+b\n*** Update File: .env\n@@\n-a\n+b\n*** End Patch"}')"
expect_block "guard blocks an apply_patch that moves a file onto the risk policy" \
  copilot_call apply_patch "$(jq -n '{input: "*** Begin Patch\n*** Update File: notes.txt\n*** Move to: tbv/risk-policy.json\n@@\n-a\n+b\n*** End Patch"}')"
expect_block "guard blocks an apply_patch that moves a file onto .env" \
  copilot_call apply_patch "$(jq -n '{input: "*** Begin Patch\n*** Update File: notes.txt\n*** Move to: .env\n@@\n-a\n+b\n*** End Patch"}')"
expect_block "guard blocks a builder brief missing headers sent as VS Code's runSubagent" \
  copilot_call runSubagent "$(jq -n --arg p "${FULL_BRIEF/VERIFY: x/}" '{agentName: "builder", prompt: $p}')"
expect_allow "guard allows a full reviewer brief sent as VS Code's runSubagent" \
  copilot_call runSubagent "$(jq -n --arg p "$FULL_BRIEF" '{agentName: "reviewer", prompt: $p}')"

expect_block "guard blocks a force push sent as VS Code's create_and_run_task (command plus args)" \
  copilot_call create_and_run_task '{"workspaceFolder":"/w","task":{"label":"x","type":"shell","command":"git","args":["push","--force","origin","main"]}}'
expect_block "guard blocks a force push typed into a terminal with VS Code's send_to_terminal" \
  copilot_call send_to_terminal '{"id":"t1","command":"git push -f"}'
expect_allow "guard allows an ordinary VS Code task" \
  copilot_call create_and_run_task '{"workspaceFolder":"/w","task":{"label":"t","type":"shell","command":"npm","args":["test"]}}'

home=$(mktemp -d)
fake=$(mktemp -d)
mkdir -p "$fake/root/bin" "$fake/bin"
touch "$fake/root/bin/bash.exe" && chmod +x "$fake/root/bin/bash.exe"
cat > "$fake/bin/cygpath" <<EOF
#!/bin/bash
case "\$1" in
  -w) echo 'C:\\Program Files\\Git' ;;
  -u) echo "$fake/root" ;;
  -m) echo "C:/Users/o'neil/.tbv/scripts" ;;
esac
EOF
chmod +x "$fake/bin/cygpath"
mkdir -p "$home/.cursor"
echo '{"version": 1, "hooks": {"stop": [{"command": "/old/.tbv/scripts/checkpoint.sh"}]}}' > "$home/.cursor/hooks.json"
HOME="$home" PATH="$fake/bin:$PATH" "$INSTALL" >/dev/null 2>&1
win=$(jq -r '.hooks.beforeShellExecution[0].command' "$home/.cursor/hooks.json" 2>/dev/null)
# shellcheck disable=SC2016
want='& '"'"'C:\Program Files\Git\bin\bash.exe'"'"' '"'"'C:/Users/o'"''"'neil/.tbv/scripts/guard.sh'"'"'; exit $LASTEXITCODE'
if [ "$win" = "$want" ] && jq -e '[.hooks[][].command | startswith("& ")] | all' "$home/.cursor/hooks.json" >/dev/null 2>&1 \
   && ! ls "$home"/.cursor/hooks.json.new-* >/dev/null 2>&1; then
  ok "on Windows, every Cursor hook runs its script through Git Bash, since Cursor starts hooks in PowerShell, and an older tbv hooks.json is replaced"
else
  bad "on Windows, every Cursor hook runs its script through Git Bash, since Cursor starts hooks in PowerShell, and an older tbv hooks.json is replaced" "$win $(ls "$home/.cursor")"
fi
win=$(jq -r '.hooks.PreToolUse[] | select(.command | endswith("/guard.sh")) | .windows' "$home/.copilot/hooks/tbv.json" 2>/dev/null)
# shellcheck disable=SC2016
want='& '"'"'C:\Program Files\Git\bin\bash.exe'"'"' '"'"'C:/Users/o'"''"'neil/.tbv/scripts/guard.sh'"'"'; exit $LASTEXITCODE'
if [ "$win" = "$want" ]; then
  ok "install gives VS Code a Windows command PowerShell 5.1 can run: & 'bash.exe' 'script'; exit \$LASTEXITCODE"
else
  bad "install gives VS Code a Windows command PowerShell 5.1 can run: & 'bash.exe' 'script'; exit \$LASTEXITCODE" "$win"
fi
win=$(jq -r '.hooks.PostToolUse[] | select(.command | endswith("/tbv hook")) | .windows' "$home/.copilot/hooks/tbv.json" 2>/dev/null)
# shellcheck disable=SC2016
want='& '"'"'C:\Program Files\Git\bin\bash.exe'"'"' '"'"'C:/Users/o'"''"'neil/.tbv/scripts/tbv'"'"' hook; exit $LASTEXITCODE'
if [ "$win" = "$want" ] && jq -e '[.hooks.PostToolUseFailure[] | select(.command | endswith("/tbv-guard.sh"))] | length == 1' "$home/.copilot/hooks/tbv.json" >/dev/null 2>&1; then
  ok "install gives Copilot the context firewall's PostToolUse hook and tbv-guard on PostToolUseFailure"
else
  bad "install gives Copilot the context firewall's PostToolUse hook and tbv-guard on PostToolUseFailure" "$win"
fi
rm -rf "$home" "$fake"

fakebin=$(mktemp -d)
# shellcheck disable=SC2016
printf '#!/bin/bash\n[ "$1" = check ] && { echo "E999 fake lint error"; exit 1; }\nexit 0\n' > "$fakebin/ruff"
chmod +x "$fakebin/ruff"
tmpdir=$(mktemp -d)
touch "$tmpdir/a.txt" "$tmpdir/b.py"
status=0
jq -n --arg a "$tmpdir/a.txt" --arg b "$tmpdir/b.py" '{tool_input: {replacements: [{filePath: $a}, {filePath: $b}]}}' \
  | PATH="$fakebin:$PATH" "$LINT" >/dev/null 2>&1 || status=$?
if [ "$status" -eq 2 ]; then ok "lint checks every file in VS Code's multi_replace_string_in_file"; else bad "lint checks every file in VS Code's multi_replace_string_in_file" "exit $status"; fi
status=0
patch_input "$tmpdir/b.py" | jq '{tool_input: .}' | PATH="$fakebin:$PATH" "$LINT" >/dev/null 2>&1 || status=$?
if [ "$status" -eq 2 ]; then ok "lint checks a file VS Code's apply_patch updates"; else bad "lint checks a file VS Code's apply_patch updates" "exit $status"; fi
rm -rf "$fakebin" "$tmpdir"

repo=$(make_repo)
echo '{"slices":[{"id":"S004","title":"User can sync","status":"todo","depends_on":[]}]}' > "$repo/tbv/task-tree.json"
out=$(cd /tmp && jq -n --arg r "$repo" '{hook_event_name: "SessionStart", source: "new", cwd: $r}' | "$SESSION_START" 2>/dev/null)
if [ "$(echo "$out" | jq -r '.hookSpecificOutput.hookEventName' 2>/dev/null)" = "SessionStart" ] \
   && echo "$out" | jq -r '.hookSpecificOutput.additionalContext' | grep -q "S004 · todo"; then
  ok "session-start answers a SessionStart payload with hookSpecificOutput JSON, which VS Code and Claude Code both read"
else
  bad "session-start answers a SessionStart payload with hookSpecificOutput JSON, which VS Code and Claude Code both read" "$out"
fi
rm -rf "$repo"

repo=$(make_tbv_repo)
vs_edit PreToolUse >/dev/null
echo '{"slices":[]}' > "$repo/tbv/task-tree.json"
status=0; out=$(vs_edit PostToolUse) || status=$?
if [ "$status" -eq 0 ] && grep -q '"slices":\[\]' "$repo/tbv/task-tree.json"; then
  ok "tbv-guard keeps the Director's task-tree.json edit made through VS Code's multi_replace_string_in_file"
else
  bad "tbv-guard keeps the Director's task-tree.json edit made through VS Code's multi_replace_string_in_file" "exit $status: $out"
fi
rm -rf "$repo"

home=$(mktemp -d)
HOME="$home" "$INSTALL" >/dev/null 2>&1
hooks="$home/.copilot/hooks/tbv.json"
missing=$(jq -r '.hooks[][].command' "$hooks" 2>/dev/null | tr -d '\r' | while IFS= read -r c; do [ -x "${c% hook}" ] || echo "$c"; done)
if jq -e '.version == 1
      and (.hooks | keys == ["PostToolUse","PostToolUseFailure","PreToolUse","SessionStart","Stop","SubagentStop","UserPromptSubmit"])
      and ([.hooks[][] | .type == "command" and .timeout == 60] | all)
      and (.hooks.UserPromptSubmit[0].command | endswith("/approve-chat.sh"))' "$hooks" >/dev/null 2>&1 \
   && [ -z "$missing" ] && jq -r '.hooks.PreToolUse[].command' "$hooks" | tr -d '\r' | grep -q 'guard.sh$'; then
  ok "install writes one hooks file VS Code and the Copilot CLI both read, with absolute paths to the installed scripts"
else
  bad "install writes one hooks file VS Code and the Copilot CLI both read, with absolute paths to the installed scripts" "missing: $missing $(cat "$hooks" 2>/dev/null)"
fi
echo '{"mine": true}' > "$hooks"
HOME="$home" "$INSTALL" >/dev/null 2>&1
if [ "$(jq -r .mine "$hooks")" = "true" ] && ls "$home"/.copilot/hooks/tbv.json.new-* >/dev/null 2>&1; then
  ok "install keeps an existing VS Code hooks file and drops the new one beside it, outside *.json"
else
  bad "install keeps an existing VS Code hooks file and drops the new one beside it, outside *.json" "$(ls "$home/.copilot/hooks")"
fi
rm -rf "$home"

echo "== Cursor generic tool hooks — preToolUse, postToolUse, failClosed =="
status=0; out=$(cursor_tool Write '{"file_path":"tbv/risk-policy.json","content":"{}"}') || status=$?
if [ "$status" -eq 2 ] && [ "$(echo "$out" | jq -r .permission)" = "deny" ]; then
  ok "guard denies a Cursor preToolUse Write to a human-only file with deny JSON + exit 2"
else
  bad "guard denies a Cursor preToolUse Write to a human-only file with deny JSON + exit 2" "exit $status: $out"
fi
status=0; out=$(cursor_tool Shell '{"command":"git push --force origin main"}') || status=$?
if [ "$status" -eq 2 ] && [ "$(echo "$out" | jq -r .permission)" = "deny" ]; then
  ok "guard denies a force push sent as Cursor's preToolUse Shell"
else
  bad "guard denies a force push sent as Cursor's preToolUse Shell" "exit $status: $out"
fi
status=0; out=$(cursor_tool Task "$(jq -n --arg p "${FULL_BRIEF/VERIFY: x/}" '{subagent_type: "builder", prompt: $p}')") || status=$?
if [ "$status" -eq 2 ] && echo "$out" | jq -r .agent_message | grep -q VERIFY; then
  ok "guard denies a Cursor Task spawn whose builder brief is missing a header"
else
  bad "guard denies a Cursor Task spawn whose builder brief is missing a header" "exit $status: $out"
fi
status=0; out=$(cursor_tool Read '{"file_path":"src/app.ts"}') || status=$?
if [ "$status" -eq 0 ] && [ "$(echo "$out" | jq -r .permission)" = "allow" ]; then
  ok "guard answers an ordinary Cursor preToolUse with allow JSON"
else
  bad "guard answers an ordinary Cursor preToolUse with allow JSON" "exit $status: $out"
fi

repo=$(make_tbv_repo)
out=$(jq -n --arg cwd "$repo" '{hook_event_name: "preToolUse", cwd: $cwd, tool_name: "Shell", tool_input: {command: "npm test"}}' | "$TBV_GUARD" 2>/dev/null)
echo '{"slices":[]}' > "$repo/tbv/task-tree.json"
status=0; out2=$(jq -n --arg cwd "$repo" '{hook_event_name: "postToolUse", cwd: $cwd, tool_name: "Shell", tool_input: {command: "npm test"}}' | "$TBV_GUARD" 2>/dev/null) || status=$?
if [ "$(echo "$out" | jq -r .permission)" = "allow" ] && [ "$status" -eq 0 ] \
   && echo "$out2" | jq -r .additional_context | grep -q "TBV CHANGED"; then
  ok "tbv-guard answers Cursor's preToolUse with allow JSON and reports tbv/ drift as postToolUse additional_context"
else
  bad "tbv-guard answers Cursor's preToolUse with allow JSON and reports tbv/ drift as postToolUse additional_context" "exit $status: $out / $out2"
fi
rm -rf "$repo"

repo=$(make_tbv_repo)
vg "$repo" PreToolUse "" Shell 'jq . tbv/task-tree.json > t && mv t tbv/task-tree.json' >/dev/null
echo '{"slices":[]}' > "$repo/tbv/task-tree.json"
status=0; out=$(vg "$repo" PostToolUse "" Shell 'jq . tbv/task-tree.json > t && mv t tbv/task-tree.json') || status=$?
if [ "$status" -eq 0 ] && ! echo "$out" | grep -q "TBV CHANGED"; then
  ok "the Director's tbv/ write through Cursor's Shell tool raises no TBV CHANGED"
else
  bad "the Director's tbv/ write through Cursor's Shell tool raises no TBV CHANGED" "exit $status: $out"
fi
rm -rf "$repo"

repo=$(make_tbv_repo)
start=$(jq -n --arg r "$repo" '{hook_event_name: "subagentStart", workspace_roots: [$r], subagent_id: "sub-1", subagent_type: "builder"}' | "$TBV_GUARD" 2>/dev/null)
status=0
jq -n --arg cwd "$repo" '{hook_event_name: "preToolUse", cwd: $cwd, tool_name: "Write", tool_input: {file_path: "tbv/task-tree.json"}}' | "$GUARD" >/dev/null 2>&1 || status=$?
echo '{"slices":[{"id":"S001","status":"done"}]}' > "$repo/tbv/task-tree.json"
out=$(jq -n --arg r "$repo" '{hook_event_name: "subagentStop", workspace_roots: [$r], subagent_type: "builder", status: "completed"}' | "$TBV_GUARD" 2>/dev/null)
after=0
jq -n --arg cwd "$repo" '{hook_event_name: "preToolUse", cwd: $cwd, tool_name: "Write", tool_input: {file_path: "tbv/task-tree.json"}}' | "$GUARD" >/dev/null 2>&1 || after=$?
if [ "$start" = '{"permission":"allow"}' ] && [ "$status" -eq 2 ] && [ -z "$out" ] && grep -q building "$repo/tbv/task-tree.json" && [ "$after" -eq 0 ]; then
  ok "in Cursor, which sends no agent_id, guard fences a subagent between subagentStart and subagentStop, and tbv-guard restores task-tree.json when it stops"
else
  bad "in Cursor, which sends no agent_id, guard fences a subagent between subagentStart and subagentStop, and tbv-guard restores task-tree.json when it stops" "$start / $status / $out / $after $(cat "$repo/tbv/task-tree.json")"
fi
rm -rf "$repo"

fakebin=$(mktemp -d)
tmpdir=$(mktemp -d)
# shellcheck disable=SC2016
printf '#!/bin/bash\n[ "$1" = format ] && touch "%s/formatted"\n[ "$1" = check ] && { echo "E999 fake lint error"; exit 1; }\nexit 0\n' "$tmpdir" > "$fakebin/ruff"
chmod +x "$fakebin/ruff"
touch "$tmpdir/b.py"
status=0
out=$(jq -n --arg f "$tmpdir/b.py" '{hook_event_name: "postToolUse", tool_name: "Write", tool_input: {file_path: $f}}' \
  | PATH="$fakebin:$PATH" "$LINT" 2>/dev/null) || status=$?
if [ "$status" -eq 0 ] && echo "$out" | jq -r .additional_context | grep -q "E999"; then
  ok "lint hands Cursor's postToolUse its errors as additional_context, the field Cursor shows the agent"
else
  bad "lint hands Cursor's postToolUse its errors as additional_context, the field Cursor shows the agent" "exit $status: $out"
fi
rm -f "$tmpdir/formatted"
status=0
for t in Read read_file; do
  jq -n --arg t "$t" --arg f "$tmpdir/b.py" '{tool_name: $t, tool_input: {file_path: $f, filePath: $f}}' \
    | PATH="$fakebin:$PATH" "$LINT" >/dev/null 2>&1 || status=$?
done
if [ "$status" -eq 0 ] && [ ! -e "$tmpdir/formatted" ]; then
  ok "lint never formats a file a Cursor or VS Code tool only read (neither runs matchers)"
else
  bad "lint never formats a file a Cursor or VS Code tool only read (neither runs matchers)" "exit $status"
fi
rm -rf "$fakebin" "$tmpdir"

home=$(mktemp -d)
mkdir -p "$home/.cursor"
HOME="$home" "$INSTALL" >/dev/null 2>&1
ch="$home/cursor-hooks.json"
# shellcheck disable=SC2016
jq --arg q "'" '.hooks[][] |= (.command |= (split($q) | if length > 3 then .[3] + (.[4] | rtrimstr("; exit $LASTEXITCODE")) else .[0] end))' "$home/.cursor/hooks.json" > "$ch" 2>/dev/null
missing=$(jq -r '.hooks[][].command' "$ch" 2>/dev/null | tr -d '\r' | while IFS= read -r c; do [ -x "${c% pre}" ] || echo "$c"; done)
if [ -z "$missing" ] && jq -e '.version == 1
     and ([.hooks.preToolUse[], .hooks.beforeShellExecution[], .hooks.beforeReadFile[]] | map(select(.command | endswith("/guard.sh"))) | length == 3 and all(.failClosed == true))
     and ([.hooks.preToolUse[], .hooks.postToolUse[], .hooks.postToolUseFailure[], .hooks.subagentStart[], .hooks.subagentStop[]] | map(select(.command | endswith("/tbv-guard.sh"))) | length == 5)
     and ([.hooks.preToolUse[] | select(.command | endswith("/tbv pre")) | .matcher] == ["Shell"])
     and ([.hooks.postToolUse[] | select(.command | endswith("/lint.sh"))] | length == 1)
     and (.hooks.beforeSubmitPrompt[0].command | endswith("/approve-chat.sh"))' "$ch" >/dev/null 2>&1; then
  ok "install wires guard (fail-closed), tbv-guard, lint and the context firewall onto Cursor's generic tool events"
else
  bad "install wires guard (fail-closed), tbv-guard, lint and the context firewall onto Cursor's generic tool events" "missing: $missing $(cat "$ch" 2>/dev/null)"
fi
rm -rf "$home"

echo "== install.sh — one install in ~/.tbv, one adapter per tool =="
home=$(mktemp -d)
status=0; out=$(HOME="$home" TBV_OFFLINE=1 TBV_TOOLS=cursor "$INSTALL" 2>&1) || status=$?
if [ "$status" -eq 0 ] && [ -x "$home/.tbv/scripts/gate.sh" ] && cmp -s "$ROOT/PROTOCOL.md" "$home/.tbv/PROTOCOL.md" \
   && [ -f "$home/.tbv/skills/grill/SKILL.md" ] && [ -f "$home/.cursor/skills/grill/SKILL.md" ] && [ -f "$home/.cursor/agents/builder.md" ] \
   && [ -f "$home/.cursor/hooks.json" ] && [ ! -e "$home/.claude" ] && [ ! -e "$home/.copilot" ]; then
  ok "TBV_TOOLS=cursor installs tbv with the Cursor adapter and creates nothing for Claude Code or Copilot"
else
  bad "TBV_TOOLS=cursor installs tbv with the Cursor adapter and creates nothing for Claude Code or Copilot" "exit $status: $(ls -a "$home") $out"
fi
if echo "$out" | grep -q '^Claude Code: not set up' && echo "$out" | grep -q '^GitHub Copilot (VS Code and CLI): not selected'; then
  ok "install says which tools it left alone"
else
  bad "install says which tools it left alone" "$out"
fi
rm -rf "$home"

home=$(mktemp -d)
status=0; out=$(HOME="$home" TBV_OFFLINE=1 TBV_TOOLS=claude,vim "$INSTALL" 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "unknown tool 'vim'" && [ ! -e "$home/.tbv" ]; then
  ok "an unknown tool in TBV_TOOLS stops the install before it writes anything"
else
  bad "an unknown tool in TBV_TOOLS stops the install before it writes anything" "exit $status: $out"
fi
rm -rf "$home"

home=$(mktemp -d)
HOME="$home" TBV_OFFLINE=1 TBV_TOOLS=claude,copilot "$INSTALL" >/dev/null 2>&1
if grep -q '^model: economy$' "$home/.tbv/agents/reviewer.md" && grep -q '^model: sonnet$' "$home/.claude/agents/reviewer.md" \
   && grep -q '^model: inherit$' "$home/.claude/agents/builder.md" && ! grep -q '^model:' "$home/.copilot/agents/reviewer.agent.md" \
   && [ "$(sed 1,6d "$home/.claude/agents/reviewer.md")" = "$(sed 1,6d "$ROOT/agents/reviewer.md")" ]; then
  ok "the economy tier becomes sonnet in Claude Code's agents and no model at all in Copilot's"
else
  bad "the economy tier becomes sonnet in Claude Code's agents and no model at all in Copilot's" "$(grep -H '^model' "$home/.tbv/agents/reviewer.md" "$home/.claude/agents/reviewer.md" "$home/.copilot/agents/reviewer.agent.md")"
fi
if cmp -s "$ROOT/PROTOCOL.md" "$home/.claude/CLAUDE.md" && [ -f "$home/.claude/skills/grill/SKILL.md" ] && [ -f "$home/.copilot/skills/grill/SKILL.md" ] \
   && [ ! -e "$home/.claude/scripts" ] && [ ! -e "$home/.cursor" ] \
   && [ "$(jq -r '[.hooks[][].hooks[].command] | map(select(startswith("bash ~/.tbv/scripts/") | not)) | length' "$home/.claude/settings.json")" = "0" ]; then
  ok "Claude Code gets the protocol, agents, skills and hooks that call ~/.tbv/scripts; no script lands in ~/.claude"
else
  bad "Claude Code gets the protocol, agents, skills and hooks that call ~/.tbv/scripts; no script lands in ~/.claude" "$(ls -a "$home" "$home/.claude")"
fi
if grep -q 'tbv run -- <command>' "$home/.copilot/agents/builder.agent.md" && ! grep -q 'tbv run -- <command>' "$home/.claude/agents/builder.md"; then
  ok "agents for tools with no output-compacting hook are told to run noisy commands through tbv run"
else
  bad "agents for tools with no output-compacting hook are told to run noisy commands through tbv run" "$(tail -3 "$home/.copilot/agents/builder.agent.md")"
fi
rm -rf "$home"

echo "== cloud-agent.sh — what GitHub Copilot's cloud agent reads from the repo =="
proj=$(mktemp -d)
status=0; out=$("$CLOUD" --source https://github.com/example/tbv --ref 0123abc "$proj" 2>&1) || status=$?
wf="$proj/.github/workflows/copilot-setup-steps.yml"
if [ "$status" -eq 0 ] && grep -q '^  copilot-setup-steps:$' "$wf" && grep -q 'git clone -q https://github.com/example/tbv ' "$wf" \
   && grep -q 'checkout -q --detach 0123abc$' "$wf" && grep -q 'TBV_TOOLS=copilot ' "$wf" && ! grep -q '#' "$wf"; then
  ok "the setup workflow has the job name the cloud agent looks for and installs tbv at a pinned commit"
else
  bad "the setup workflow has the job name the cloud agent looks for and installs tbv at a pinned commit" "exit $status: $out $(cat "$wf" 2>/dev/null)"
fi
ph="$proj/.github/hooks/tbv.json"
if jq -e '.version == 1 and (.hooks | keys == ["PostToolUse","PostToolUseFailure","PreToolUse","SessionStart","Stop","SubagentStop"])
     and ([.hooks[][] | .bash == .command and .timeoutSec == 60 and .powershell == "exit 0"] | all)
     and (.hooks.PreToolUse[0].bash | contains(".tbv/scripts/guard.sh")) and (.hooks.PostToolUse[2].bash | contains("exec \"$s\" hook;"))' "$ph" >/dev/null 2>&1; then
  ok "the project hooks file runs the same scripts on the same events as the user-level one"
else
  bad "the project hooks file runs the same scripts on the same events as the user-level one" "$(cat "$ph" 2>/dev/null)"
fi
cmd=$(jq -r '.hooks.PreToolUse[0].bash' "$ph" | tr -d '\r')
payload='{"hook_event_name":"PreToolUse","tool_name":"bash","tool_input":{"command":"git push --force origin main"}}'
chome=$(mktemp -d)
mkdir -p "$chome/.tbv"
cp -R "$ROOT/scripts" "$chome/.tbv/scripts"
status=0; out=$(printf '%s' "$payload" | HOME="$chome" GITHUB_ACTIONS=true bash -c "$cmd" 2>&1) || status=$?
if [ "$status" -eq 2 ] && echo "$out" | grep -q BLOCKED && echo "$out" | grep -q '"permissionDecision":"deny"'; then
  ok "on the runner the project hook runs guard.sh, which blocks the Copilot CLI's bash tool and answers with a deny decision"
else
  bad "on the runner the project hook runs guard.sh, which blocks the Copilot CLI's bash tool and answers with a deny decision" "exit $status: $out"
fi
mkdir -p "$chome/.copilot/hooks" && echo '{}' > "$chome/.copilot/hooks/tbv.json"
status=0; out=$(printf '%s' "$payload" | HOME="$chome" bash -c "$cmd" 2>&1) || status=$?
if [ "$status" -eq 0 ] && [ -z "$out" ]; then
  ok "on a machine with the user-level hooks the project hook stands down, so nothing runs twice"
else
  bad "on a machine with the user-level hooks the project hook stands down, so nothing runs twice" "exit $status: $out"
fi
empty=$(mktemp -d)
status=0; out=$(printf '%s' "$payload" | HOME="$empty" GITHUB_ACTIONS=true bash -c "$cmd" 2>&1) || status=$?
if [ "$status" -eq 2 ] && echo "$out" | grep -q 'not installed on this runner'; then
  ok "a runner where the setup step failed blocks every tool call instead of working unguarded"
else
  bad "a runner where the setup step failed blocks every tool call instead of working unguarded" "exit $status: $out"
fi
status=0; out=$(printf '%s' "$payload" | HOME="$empty" env -u GITHUB_ACTIONS bash -c "$cmd" 2>&1) || status=$?
if [ "$status" -eq 0 ]; then
  ok "a teammate's machine without tbv is not blocked by the project hook"
else
  bad "a teammate's machine without tbv is not blocked by the project hook" "exit $status: $out"
fi
rm -rf "$chome" "$empty"
before=$(cat "$wf" "$ph")
out=$("$CLOUD" --source https://github.com/example/tbv --ref 0123abc "$proj" 2>&1)
if [ "$(cat "$wf" "$ph")" = "$before" ] && ! echo "$out" | grep -q '^wrote' && [ ! -e "$proj/.github/agents" ]; then
  ok "a second run rewrites nothing, and no agents are written unless asked for"
else
  bad "a second run rewrites nothing, and no agents are written unless asked for" "$out"
fi
"$CLOUD" --with-agents --source https://github.com/example/tbv --ref 0123abc "$proj" >/dev/null 2>&1
if [ -f "$proj/.github/agents/orchestrator.agent.md" ] && [ -f "$proj/.github/agents/builder.agent.md" ]; then
  ok "--with-agents puts the Copilot agents in .github/agents, where the cloud agent finds them"
else
  bad "--with-agents puts the Copilot agents in .github/agents, where the cloud agent finds them" "$(ls "$proj/.github")"
fi
printf 'name: mine\njobs:\n  copilot-setup-steps:\n    runs-on: ubuntu-latest\n' > "$wf"
out=$("$CLOUD" --source https://github.com/example/tbv --ref 0123abc "$proj" 2>&1)
if [ "$(head -1 "$wf")" = "name: mine" ] && [ -f "$wf.tbv-new" ] && echo "$out" | grep -q 'kept your'; then
  ok "a setup workflow of your own is kept, with tbv's beside it to merge"
else
  bad "a setup workflow of your own is kept, with tbv's beside it to merge" "$out"
fi
for bad_source in /home/me/tbv 'https://x/y; rm -rf z'; do
  status=0; out=$("$CLOUD" --source "$bad_source" --ref 0123abc "$proj" 2>&1) || status=$?
  if [ "$status" -eq 1 ]; then ok "refuses a source a runner can't clone or a step can't carry safely: $bad_source"; else bad "refuses a source a runner can't clone or a step can't carry safely: $bad_source" "exit $status: $out"; fi
done
status=0
# shellcheck disable=SC2016
out=$("$CLOUD" --source https://github.com/example/tbv --ref '$(id)' "$proj" 2>&1) || status=$?
if [ "$status" -eq 1 ]; then ok "refuses a ref that isn't a commit, tag or branch name"; else bad "refuses a ref that isn't a commit, tag or branch name" "exit $status: $out"; fi
rm -rf "$proj"

echo "== Copilot harness payloads (PascalCase events, snake_case fields) and Cursor's prompt hook =="
repo=$(make_repo)
echo '{"slices":[{"id":"S004","title":"User can sync","status":"todo","depends_on":[]}]}' > "$repo/tbv/task-tree.json"
out=$(cd /tmp && jq -n --arg r "$repo" '{hook_event_name: "SessionStart", session_id: "s", timestamp: "2026-12-01T00:00:00Z", source: "new", cwd: $r}' | "$SESSION_START" 2>/dev/null)
if echo "$out" | jq -r '.additionalContext' | grep -q "S004 · todo"; then
  ok "session-start also answers with top-level additionalContext, the only field the Copilot harness reads"
else
  bad "session-start also answers with top-level additionalContext, the only field the Copilot harness reads" "$out"
fi
rm -rf "$repo"

fakebin=$(mktemp -d)
tmpdir=$(mktemp -d)
# shellcheck disable=SC2016
printf '#!/bin/bash\n[ "$1" = check ] && { echo "E999 fake lint error"; exit 1; }\nexit 0\n' > "$fakebin/ruff"
chmod +x "$fakebin/ruff"
touch "$tmpdir/b.py"
status=0
out=$(jq -n --arg f "$tmpdir/b.py" '{hook_event_name: "PostToolUse", timestamp: "2026-12-01T00:00:00Z", tool_name: "Edit", tool_input: {path: $f}, tool_result: {result_type: "success", text_result_for_llm: "ok"}}' \
  | PATH="$fakebin:$PATH" "$LINT" 2>/dev/null) || status=$?
if [ "$status" -eq 0 ] && echo "$out" | jq -r .additionalContext | grep -q "E999"; then
  ok "lint hands the Copilot harness its errors as additionalContext, since exit 2 there only warns the user"
else
  bad "lint hands the Copilot harness its errors as additionalContext, since exit 2 there only warns the user" "exit $status: $out"
fi
rm -rf "$fakebin" "$tmpdir"

repo=$(make_tbv_repo)
jq -n --arg cwd "$repo" '{hook_event_name: "PreToolUse", cwd: $cwd, tool_name: "Bash", tool_input: {command: "npm test"}}' | "$TBV_GUARD" >/dev/null 2>&1
echo '{"slices":[]}' > "$repo/tbv/task-tree.json"
status=0; out=$(jq -n --arg cwd "$repo" '{hook_event_name: "PostToolUse", timestamp: "2026-12-01T00:00:00Z", cwd: $cwd, tool_name: "Bash", tool_input: {command: "npm test"}, tool_result: {result_type: "success", text_result_for_llm: ""}}' | "$TBV_GUARD" 2>/dev/null) || status=$?
if [ "$status" -eq 0 ] && echo "$out" | jq -r .additionalContext | grep -q "TBV CHANGED"; then
  ok "tbv-guard reports tbv/ drift to the Copilot harness as additionalContext"
else
  bad "tbv-guard reports tbv/ drift to the Copilot harness as additionalContext" "exit $status: $out"
fi
rm -rf "$repo"

out=$(jq -n '{hook_event_name: "beforeSubmitPrompt", cursor_version: "3.0.0", prompt: "tbv approve S001"}' \
  | env -u CLAUDE_CODE_ENTRYPOINT "$ROOT/scripts/approve-chat.sh" 2>/dev/null)
if [ "$(echo "$out" | jq -r .continue)" = "false" ] && echo "$out" | jq -r .user_message | grep -q "your own terminal"; then
  ok "approve-chat, run by Cursor from ~/.claude/settings.json, stops the prompt in Cursor's own beforeSubmitPrompt format"
else
  bad "approve-chat, run by Cursor from ~/.claude/settings.json, stops the prompt in Cursor's own beforeSubmitPrompt format" "$out"
fi


summary
