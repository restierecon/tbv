#!/bin/bash
# shellcheck disable=SC2034,SC2153

claude_label="Claude Code"
claude_skipped="not set up (no ~/.claude and no claude on PATH; TBV_TOOLS=claude,copilot sets it up anyway)"
claude_processes="claude claude.exe"
claude_cmdlines="@anthropic-ai/claude-code /claude-code/cli.js"
claude_env="CLAUDECODE"
claude_agents_dir="$HOME/.claude/agents"
claude_tier_economy="sonnet"
claude_compacts_output=1

claude_detect() {
  [ -d "$HOME/.claude" ] || command -v claude >/dev/null 2>&1
}

claude_agents() {
  local dest="$1" count=0 src_file name model
  for src_file in "$AGENTS_SRC"/*.md; do
    [ -e "$src_file" ] || continue
    name=$(basename "$src_file" .md)
    model=$(tbv_tier_model claude "$(manifest_field "$src_file" model)")
    awk -v model="${model:-inherit}" '
      /^---$/ { n++ }
      n == 1 && /^model: / { print "model: " model; next }
      { print }
    ' "$src_file" > "$dest/$name.md"
    count=$((count + 1))
  done
  echo "Generated $count Claude Code subagents -> $dest"
}

claude_install() {
  local CLAUDE="$HOME/.claude" merged old
  mkdir -p "$CLAUDE"/{agents,skills}
  if [ -f "$CLAUDE/CLAUDE.md" ] && ! cmp -s "$SRC/PROTOCOL.md" "$CLAUDE/CLAUDE.md"; then
    cp "$CLAUDE/CLAUDE.md" "$CLAUDE/CLAUDE.md.bak-$TS"
    echo "  backed up existing CLAUDE.md → CLAUDE.md.bak-$TS"
  fi
  cp "$SRC/PROTOCOL.md" "$CLAUDE/CLAUDE.md"

  if [ -f "$CLAUDE/settings.json" ] && ! cmp -s "$SRC/settings.json" "$CLAUDE/settings.json"; then
    merged=$(mktemp)
    if command -v jq >/dev/null 2>&1 && merge_settings "$CLAUDE/settings.json" "$SRC/settings.json" > "$merged" 2>/dev/null; then
      if [ "$(jq -S . "$merged")" != "$(jq -S . "$CLAUDE/settings.json")" ]; then
        cp "$CLAUDE/settings.json" "$CLAUDE/settings.json.bak-$TS"
        cat "$merged" > "$CLAUDE/settings.json"
        echo "  merged this setup's hooks and permissions into your settings.json (yours kept; backup → settings.json.bak-$TS)"
      fi
    else
      cp "$SRC/settings.json" "$CLAUDE/settings.json.new-$TS"
      echo "  !! existing settings.json kept (it could not be merged: jq missing or the file is not valid JSON). Merge permissions+hooks from settings.json.new-$TS manually."
    fi
    rm -f "$merged"
  else
    cp "$SRC/settings.json" "$CLAUDE/settings.json"
  fi

  for old in init-vault harvest; do
    if [ -f "$CLAUDE/commands/$old.md" ]; then
      mv "$CLAUDE/commands/$old.md" "$CLAUDE/commands/$old.md.bak-$TS"
      echo "  retired commands/$old.md (now the $old skill) → $old.md.bak-$TS"
    fi
  done
  if [ -d "$CLAUDE/skills/init-vault" ]; then
    mv "$CLAUDE/skills/init-vault" "$CLAUDE/init-vault-skill.bak-$TS"
    echo "  retired skills/init-vault (renamed /init-codebase) → init-vault-skill.bak-$TS"
  fi
  retire "$CLAUDE/agents/scribe.md" "$CLAUDE/scribe-agent.md" "vault memory layer dropped"
  retire "$CLAUDE/skills/compaction" "$CLAUDE/compaction-skill" "vault memory layer dropped"
  "$DEST/scripts/generate-agents.sh" claude "$CLAUDE/agents" >/dev/null
  install_skills "$CLAUDE/skills"
  status="protocol → ~/.claude/CLAUDE.md, agents → ~/.claude/agents/, skills → ~/.claude/skills/, hooks and permissions → ~/.claude/settings.json"
}
