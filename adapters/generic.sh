#!/bin/bash
# shellcheck disable=SC2034,SC2153

generic_label="Any other agent (AGENTS.md)"
generic_skipped="not selected (no Codex, Gemini CLI, OpenCode, Aider, Goose, Amp, Crush, Qwen Code, Droid or Kiro on PATH; TBV_TOOLS=generic sets it up anyway)"
generic_clis="codex gemini opencode aider goose amp crush qwen droid kiro-cli"
generic_processes="codex codex.exe gemini gemini.exe opencode opencode.exe aider goose goose.exe amp crush qwen droid kiro-cli"
generic_cmdlines="@openai/codex @google/gemini-cli opencode-ai @sourcegraph/amp @charmland/crush @qwen-code/qwen-code bin/aider aider.main"
generic_env="TBV_AGENT"
generic_agents_dir=""
generic_tier_economy=""
generic_compacts_output=0

generic_detect() {
  local c
  for c in $generic_clis; do
    command -v "$c" >/dev/null 2>&1 && return 0
  done
  return 1
}

generic_dirs() {
  local raw d
  raw="${TBV_GENERIC_DIRS:-$(tbv_conf generic.dirs)}"
  printf '%s\n' "$raw" | tr ',' '\n' | while IFS= read -r d; do
    d=$(printf '%s' "$d" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
    [ -n "$d" ] || continue
    case "$d" in \~) d="$HOME" ;; \~/*) d="$HOME/${d#\~/}" ;; esac
    printf '%s\n' "$d"
  done
}

generic_agents() {
  local dest="$1" count=0 src_file name description body model
  for src_file in "$AGENTS_SRC"/*.md; do
    [ -e "$src_file" ] || continue
    name=$(basename "$src_file" .md)
    description=$(manifest_field "$src_file" description)
    model=$(tbv_tier_model generic "$(manifest_field "$src_file" model)")
    body=$(manifest_body "$src_file")
    {
      echo "---"
      echo "name: $name"
      echo "description: $description"
      case "$model" in ""|inherit) ;; *) echo "model: $model" ;; esac
      echo "---"
      echo "$body"
      windows_note
    } > "$dest/$name.md"
    count=$((count + 1))
  done
  echo "Generated $count role files -> $dest"
}

generic_install() {
  local d joined placed=()
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    mkdir -p "$d/agents"
    "$DEST/scripts/generate-agents.sh" generic "$d/agents" >/dev/null
    install_skills "$d/skills"
    placed+=("$d")
  done < <(generic_dirs)
  joined=$(IFS=,; echo "${placed[*]}")
  if [ ${#placed[@]} -eq 0 ]; then
    status="protocol → each project's AGENTS.md (/init-codebase), roles → ~/.tbv/agents/, skills → ~/.tbv/skills/; no hooks, so gate.sh and the approval scripts are the guardrails (set generic.dirs in ~/.tbv/config to copy agents and skills into your tool's folder)"
  else
    status="protocol → each project's AGENTS.md (/init-codebase), agents and skills → ${joined//,/, }; no hooks, so gate.sh and the approval scripts are the guardrails"
  fi
}
