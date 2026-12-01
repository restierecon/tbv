#!/bin/bash
# shellcheck disable=SC2034,SC2153

cursor_label="Cursor"
cursor_skipped="not detected (re-run with CURSOR=1 to set it up anyway)"
cursor_processes="cursor-agent cursor-agent.exe"
cursor_cmdlines="cursor-agent"
cursor_env="CURSOR_AGENT"
cursor_agents_dir="$HOME/.cursor/agents"
cursor_tier_economy=""
cursor_compacts_output=0

cursor_detect() {
  [ -d "$HOME/.cursor" ] || command -v cursor >/dev/null 2>&1 || command -v cursor-agent >/dev/null 2>&1 || [ "${CURSOR:-}" = "1" ]
}

cursor_agents() {
  local dest="$1" count=0 src_file name description ro body model
  for src_file in "$AGENTS_SRC"/*.md; do
    [ -e "$src_file" ] || continue
    name=$(basename "$src_file" .md)
    description=$(manifest_field "$src_file" description)
    model=$(tbv_tier_model cursor "$(manifest_field "$src_file" model)")
    ro=true
    manifest_field "$src_file" tools | grep -qE '(^|[ ,])(Write|Edit|MultiEdit)([ ,]|$)' && ro=false
    body=$(manifest_body "$src_file")
    {
      echo "---"
      echo "name: $name"
      echo "description: $description"
      echo "model: ${model:-inherit}"
      echo "readonly: $ro"
      echo "---"
      echo "$body"
      windows_note
    } > "$dest/$name.md"
    count=$((count + 1))
  done
  echo "Generated $count Cursor subagents -> $dest"
}

cursor_install() {
  local hooks_tmp cursor_hooks
  retire "$HOME/.cursor/agents/scribe.md" "$HOME/.cursor/scribe-agent.md" "vault memory layer dropped"
  "$DEST/scripts/generate-agents.sh" cursor >/dev/null
  install_skills "$HOME/.cursor/skills"
  status="agents → ~/.cursor/agents/, skills → ~/.cursor/skills/; hooks SKIPPED (install jq, re-run)"
  command -v jq >/dev/null 2>&1 || return 0
  hooks_tmp=$(mktemp)
  jq -n --arg s "$DEST/scripts" '{
    version: 1,
    hooks: {
      sessionStart:         [{command: ($s + "/session-start.sh")}],
      preToolUse:           [{command: ($s + "/guard.sh"), failClosed: true}, {command: ($s + "/vault-guard.sh")}],
      beforeShellExecution: [{command: ($s + "/guard.sh"), failClosed: true}],
      beforeReadFile:       [{command: ($s + "/guard.sh"), failClosed: true}],
      afterFileEdit:        [{command: ($s + "/lint.sh")}],
      postToolUse:          [{command: ($s + "/lint.sh")}, {command: ($s + "/vault-guard.sh")}],
      postToolUseFailure:   [{command: ($s + "/vault-guard.sh")}],
      subagentStop:         [{command: ($s + "/vault-guard.sh")}],
      stop:                 [{command: ($s + "/checkpoint.sh")}]
    }
  }' > "$hooks_tmp"
  cursor_hooks="$HOME/.cursor/hooks.json"
  if [ -f "$cursor_hooks" ] \
     && jq -e --arg old "$HOME/.claude/scripts/" '[.hooks[]?[]?.command] | length > 0 and all(.[]; type == "string" and startswith($old))' "$cursor_hooks" >/dev/null 2>&1; then
    mv "$cursor_hooks" "$cursor_hooks.bak-$TS"
    echo "  replaced ~/.cursor/hooks.json, which still ran the scripts from ~/.claude (old file → hooks.json.bak-$TS)"
  fi
  if [ -f "$cursor_hooks" ] && ! cmp -s "$hooks_tmp" "$cursor_hooks"; then
    mv "$hooks_tmp" "$cursor_hooks.new-$TS"
    echo "  !! existing ~/.cursor/hooks.json kept. Merge hooks from hooks.json.new-$TS manually."
  else
    mv "$hooks_tmp" "$cursor_hooks"
  fi
  status="agents → ~/.cursor/agents/, skills → ~/.cursor/skills/, hooks → ~/.cursor/hooks.json"
}
