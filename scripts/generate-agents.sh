#!/bin/bash
set -e

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$HERE")"
# shellcheck disable=SC2034
AGENTS_SRC="$ROOT/agents"
ADAPTERS="$ROOT/adapters"
# shellcheck source=/dev/null
. "$HERE/tbv-config.sh"

adapter_names() {
  local f
  for f in "$ADAPTERS"/*.sh; do
    [ -e "$f" ] && basename "$f" .sh
  done
}

usage() {
  echo "usage: $(basename "$0") <$(adapter_names | paste -sd '|' -)> [dest]" >&2
  exit 1
}

manifest_field() {
  awk '/^---$/{n++; next} n==1' "$1" | sed -n "s/^$2: //p" | head -1
}

manifest_body() {
  awk '/^---$/{n++; next} n>=2' "$1"
}

to_yaml_list() {
  local csv="$1" first=1 result="["
  IFS=',' read -ra items <<< "$csv"
  for i in "${items[@]}"; do
    [ $first -eq 0 ] && result+=", "
    result+="'$i'"
    first=0
  done
  echo "${result}]"
}

# shellcheck disable=SC2016
windows_note() {
  printf '\n%s\n%s\n%s\n%s\n%s\n' \
    'Scripts in ~/.tbv/scripts are bash. On Windows, run them from Git Bash or WSL; from' \
    "PowerShell, go through Git Bash: \`& \"\$env:ProgramFiles\\Git\\bin\\bash.exe\" -c '~/.tbv/scripts/gate.sh test -- <targets>'\`" \
    'No hook compacts shell output in this tool: for a noisy command outside gate.sh (a test' \
    'run, a build, a long diff or search), run it as `~/.tbv/scripts/tbv run -- <command>` and' \
    'fetch omitted parts with `~/.tbv/scripts/tbv artifact <id>`.'
}

TARGET="${1:-}"
case "$TARGET" in ""|*[!a-z0-9_]*) usage ;; esac
[ -f "$ADAPTERS/$TARGET.sh" ] || usage
# shellcheck source=/dev/null
. "$ADAPTERS/$TARGET.sh"
default_dir_var="${TARGET}_agents_dir"
DEST="${2:-${!default_dir_var:-}}"
[ -n "$DEST" ] || { echo "$(basename "$0"): the $TARGET adapter has no default agents folder; pass one" >&2; exit 1; }
mkdir -p "$DEST"
"${TARGET}_agents" "$DEST"
