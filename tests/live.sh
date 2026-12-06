# shellcheck shell=bash
# shellcheck disable=SC2034
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LIVE_HOME=$(mktemp -d)
DEMO=$(mktemp -d)
trap 'rm -rf "$LIVE_HOME" "$DEMO"' EXIT
TBV="$LIVE_HOME/.tbv/scripts"
pass=0
fail=0

HOME="$LIVE_HOME" TBV_TOOLS=claude,copilot,cursor TBV_OFFLINE=1 "$REPO/scripts/install.sh" > "$LIVE_HOME/install.log" 2>&1 || { cat "$LIVE_HOME/install.log"; exit 1; }

git -C "$DEMO" init -q -b main
git -C "$DEMO" config user.email live@example.com
git -C "$DEMO" config user.name live
mkdir -p "$DEMO/tbv"
printf '%s\n' '# Demo' '## Gate' '- gate.test: echo ok' '- gate.test.focus: printf "<%s>" {}' > "$DEMO/tbv/project.md"
echo '{"slices": []}' > "$DEMO/tbv/task-tree.json"
touch "$DEMO/tbv/log.jsonl"
echo demo > "$DEMO/demo.txt"
git -C "$DEMO" add -A
git -C "$DEMO" commit -q -m init

py=python3
command -v "$py" >/dev/null 2>&1 && "$py" -c pass >/dev/null 2>&1 || py=python

in_demo() { (cd "$DEMO" && HOME="$LIVE_HOME" TBV_OFFLINE=1 "$@"); }

hook() {
  local file="$1" event="$2" name="$3"
  case "$file" in
    claude) jq -r --arg e "$event" --arg n "$name" '.hooks[$e][].hooks[].command | select(endswith("/" + $n) or endswith(" " + $n))' "$LIVE_HOME/.claude/settings.json" ;;
    copilot) jq -r --arg e "$event" --arg n "$name" '.hooks[$e][].command | select(endswith("/" + $n))' "$LIVE_HOME/.copilot/hooks/tbv.json" ;;
    cursor) jq -r --arg e "$event" --arg n "$name" '.hooks[$e][].command | select(endswith("/" + $n) or contains("/" + $n + "\u0027"))' "$LIVE_HOME/.cursor/hooks.json" ;;
  esac | head -1 | tr -d '\r' | sed "s#^~#$LIVE_HOME#"
}

# shellcheck disable=SC2016
shell_for() {
  case "$1" in
    "& "*) printf '%s' 'MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL="*" powershell.exe -NoProfile -NonInteractive -Command "$0"' ;;
    *) printf '%s' "$1" ;;
  esac
}

run_hook() {
  local cmd
  cmd=$(hook "$1" "$2" "$3")
  [ -n "$cmd" ] || { echo "no $3 hook for $2 in $1's config"; return 9; }
  printf '%s' "$4" | in_demo bash -c "$(shell_for "$cmd")" "$cmd" 2>&1
}

HOSTS="$LIVE_HOME/hosts"
mkdir -p "$HOSTS"
for host in claude Code Cursor; do ln -s "$(command -v bash)" "$HOSTS/$host"; done

run_hook_in() {
  local cmd
  cmd=$(hook "$2" "$3" "$4")
  [ -n "$cmd" ] || { echo "no $4 hook for $3 in $2's config"; return 9; }
  printf '%s' "$5" | in_demo env -u CLAUDE_CODE_REMOTE CLAUDE_CODE_ENTRYPOINT=cli "$HOSTS/$1" -c "$(shell_for "$cmd"); exit \$?" "$cmd" 2>&1
}

check() {
  local name="$1"; shift
  if "$@"; then pass=$((pass + 1)); echo "  PASS  $name"; else fail=$((fail + 1)); echo "  FAIL  $name"; return 1; fi
}

finish() {
  echo "$pass passed, $fail failed"
  [ "$fail" -eq 0 ]
}
