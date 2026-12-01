#!/bin/bash

agent_detect_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
. "$agent_detect_root/scripts/tbv-config.sh"

agent_declared() {
  local kind="$1" f
  for f in "$agent_detect_root"/adapters/*.sh; do
    [ -f "$f" ] || continue
    tr -d '\r' < "$f" | sed -n "s/^[a-z0-9_]*_${kind}=\"\\(.*\\)\"\$/\\1/p"
  done
}

agent_processes() {
  { echo "claude claude.exe copilot copilot.exe cursor-agent cursor-agent.exe"; agent_declared processes; tbv_conf agent.processes | tr ',' ' '; } | tr ' ' '\n' | grep -v '^$' | sort -u
}

agent_cmdlines() {
  { echo "@anthropic-ai/claude-code /claude-code/cli.js @github/copilot cursor-agent"; agent_declared cmdlines; tbv_conf agent.cmdlines | tr ',' ' '; } | tr ' ' '\n' | grep -v '^$' | sort -u
}

agent_env_markers() {
  { echo "CLAUDECODE CURSOR_AGENT COPILOT_AGENT TBV_AGENT"; agent_declared env; } | tr ' ' '\n' | grep -E '^[A-Za-z_][A-Za-z0-9_]*$' | sort -u
}

agent_env_set() {
  local marker
  for marker in $(agent_env_markers); do
    [ -z "${!marker:-}" ] || { printf '%s\n' "$marker"; return 0; }
  done
  return 1
}

under_agent() {
  local pid="$PPID" n=0 comm args procs cmdlines p
  procs=$(agent_processes)
  cmdlines=$(agent_cmdlines)
  while [ "${pid:-0}" -gt 1 ] && [ "$n" -lt 64 ]; do
    comm=$(ps -o comm= -p "$pid" 2>/dev/null) || return 1
    args=$(ps -o args= -p "$pid" 2>/dev/null)
    printf '%s\n' "$procs" | grep -qxF -- "${comm##*/}" && return 0
    while IFS= read -r p; do
      [ -n "$p" ] || continue
      case "$args" in *"$p"*) return 0 ;; esac
    done <<< "$cmdlines"
    pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ') || return 1
    n=$((n + 1))
  done
  return 1
}
