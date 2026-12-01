#!/bin/bash
# shellcheck disable=SC2034,SC2153

copilot_label="GitHub Copilot (VS Code and CLI)"
copilot_skipped="not selected (TBV_TOOLS leaves it out)"
copilot_processes="copilot copilot.exe"
copilot_cmdlines="@github/copilot"
copilot_env="COPILOT_AGENT"
copilot_agents_dir="$HOME/.copilot/agents"
copilot_tier_economy=""
copilot_compacts_output=0

copilot_detect() {
  return 0
}

copilot_map_tools() {
  local claude_tools="$1" t v
  local out=()
  IFS=',' read -ra parts <<< "$claude_tools"
  for t in "${parts[@]}"; do
    t="$(echo "$t" | xargs)"
    case "$t" in
      Read) v="read" ;;
      Write|Edit|MultiEdit) v="edit" ;;
      Grep|Glob) v="search" ;;
      Bash) v="execute" ;;
      mcp__*) continue ;;
      *) v="$t" ;;
    esac
    if [[ " ${out[*]} " != *" $v "* ]]; then
      out+=("$v")
    fi
  done
  (IFS=,; echo "${out[*]}")
}

copilot_agents() {
  local dest="$1" count=0 src_file name description yaml_tools body model names=()
  for src_file in "$AGENTS_SRC"/*.md; do
    [ -e "$src_file" ] || continue
    name=$(basename "$src_file" .md)
    description=$(manifest_field "$src_file" description)
    yaml_tools=$(to_yaml_list "$(copilot_map_tools "$(manifest_field "$src_file" tools)")")
    model=$(tbv_tier_model copilot "$(manifest_field "$src_file" model)")
    body=$(manifest_body "$src_file")
    {
      echo "---"
      echo "name: $name"
      echo "description: $description"
      echo "tools: $yaml_tools"
      case "$model" in ""|inherit) ;; *) echo "model: $model" ;; esac
      echo "user-invocable: false"
      echo "---"
      echo "$body"
      windows_note
    } > "$dest/$name.agent.md"
    names+=("$name")
    count=$((count + 1))
  done
  local roster roster_prose
  roster=$(to_yaml_list "$(IFS=,; echo "${names[*]}")")
  roster_prose=$(IFS=/; echo "${names[*]}")

  cat > "$dest/orchestrator.agent.md" <<AGENT
---
name: orchestrator
description: Coordinates the ${roster_prose} subagents through the Autonomous Engineering Protocol (in the project's AGENTS.md; the installed copy is ~/.tbv/PROTOCOL.md). Use for any feature or bugfix that should follow that workflow instead of an ad hoc chat edit.
tools: ['agent', 'read', 'edit', 'search', 'execute']
agents: ${roster}
---

You coordinate work through the Autonomous Engineering Protocol described in your
always-on instructions (the protocol block in AGENTS.md; read ~/.tbv/PROTOCOL.md if it is missing). You never write application code
yourself -- dispatch to the ${roster_prose} subagents and follow the
same decomposition, gating, and resolution rules the protocol defines for the
Director role. You do run ~/.tbv/scripts/gate.sh once per slice
yourself (Completion Gates step 2) and act on what it prints, including a test line
over gate.test.budget. A crap or mutation FAIL is a gate FAIL like any other: back to
the builder. For CRAP hotspots or mutation survivors outside a slice's diff
(architecture reviews, adopted codebases), follow ~/.tbv/skills/crap-hotspots/SKILL.md
or ~/.tbv/skills/mutation-survivors/SKILL.md. A builder brief starts with
SLICE: <ID>; when that slice's auditor_triggers is non-empty, its STANDING orders the
builder to follow ~/.tbv/skills/harden-diff/SKILL.md (brief-contract skill). A slice
with a contract gets the tester first, then ~/.tbv/scripts/contract.sh lock <ID>,
before its builder; a locked test is never edited by a builder. Every slice
carries a risk assessment: adopt an approved plan with ~/.tbv/scripts/adopt-plan.sh
(it runs risk-gate.sh assess on each slice), and merge with
~/.tbv/scripts/land-slice.sh <ID> (it runs risk-gate.sh check <ID> merge first); follow
~/.tbv/skills/risk-gate/SKILL.md for the controls each class needs. Human approvals
come only from approve-risk.sh and approve-ui.sh run by a human in their own terminal;
never run them or write their ledger. Record each gate verdict yourself with
~/.tbv/scripts/record-gate.sh <ID> <gate> <verdict> (task-tree.json, log.jsonl and a
commit in one call; other log lines through ~/.tbv/scripts/log-event.sh); subagents
report back as text only, never editing vault files directly.
AGENT
  windows_note >> "$dest/orchestrator.agent.md"
  count=$((count + 1))

  echo "Generated $count Copilot custom agents -> $dest"
}

copilot_install() {
  local scripts win_bash scripts_ps git_root hooks_tmp copilot_hooks
  retire "$HOME/.copilot/agents/scribe.agent.md" "$HOME/.copilot/scribe-agent.md" "vault memory layer dropped"
  "$DEST/scripts/generate-agents.sh" copilot >/dev/null
  install_skills "$HOME/.copilot/skills"
  status="agents → ~/.copilot/agents/, skills → ~/.copilot/skills/, hooks SKIPPED (install jq, re-run)"
  command -v jq >/dev/null 2>&1 || return 0
  mkdir -p "$HOME/.copilot/hooks"
  scripts="$DEST/scripts" win_bash="" scripts_ps=""
  git_root=$(cygpath -u "$(cygpath -w / 2>/dev/null)" 2>/dev/null || true)
  if command -v cygpath >/dev/null 2>&1 && [ -x "${git_root%/}/bin/bash.exe" ]; then
    scripts=$(cygpath -m "$DEST/scripts")
    win_bash="$(cygpath -w /)\\bin\\bash.exe"
    win_bash=${win_bash//\'/\'\'}
    scripts_ps=${scripts//\'/\'\'}
  fi
  hooks_tmp=$(mktemp)
  jq -n --arg s "$scripts" --arg b "$win_bash" --arg p "$scripts_ps" --arg q "'" '
    def hook($name): {type: "command", command: ($s + "/" + $name), timeout: 60}
      + (if $b == "" then {} else ("& " + $q + $b + $q + " " + $q + $p + "/" + $name + $q + "; exit $LASTEXITCODE") as $ps | {windows: $ps, powershell: $ps} end);
    {
      version: 1,
      hooks: {
        SessionStart: [hook("session-start.sh")],
        PreToolUse:   [hook("guard.sh"), hook("vault-guard.sh")],
        PostToolUse:  [hook("lint.sh"), hook("vault-guard.sh")],
        SubagentStop: [hook("vault-guard.sh")],
        Stop:         [hook("checkpoint.sh")]
      }
    }' > "$hooks_tmp"
  copilot_hooks="$HOME/.copilot/hooks/tbv.json"
  if [ -f "$copilot_hooks" ] && grep -qF '/.claude/scripts/' "$copilot_hooks" && ! grep -qF '/.tbv/scripts/' "$copilot_hooks"; then
    mv "$copilot_hooks" "$copilot_hooks.bak-$TS"
    echo "  replaced ~/.copilot/hooks/tbv.json, which still ran the scripts from ~/.claude (old file → tbv.json.bak-$TS)"
  fi
  if [ -f "$copilot_hooks" ] && ! cmp -s "$hooks_tmp" "$copilot_hooks"; then
    mv "$hooks_tmp" "$copilot_hooks.new-$TS"
    echo "  !! existing ~/.copilot/hooks/tbv.json kept. Merge hooks from tbv.json.new-$TS manually."
  else
    mv "$hooks_tmp" "$copilot_hooks"
  fi
  status="agents → ~/.copilot/agents/, skills → ~/.copilot/skills/, hooks → ~/.copilot/hooks/tbv.json (VS Code and the Copilot CLI both read it; leave chat.useClaudeHooks off, or every hook runs twice)"
}
