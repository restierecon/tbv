#!/bin/bash
# shellcheck source=tests/live.sh
. "$(dirname "$0")/../../tests/live.sh"


noisy="$LIVE_HOME/noisy.py"
printf "%s\n" "import sys" "for i in range(400): print(\"2026-10-04T10:00:00Z INFO step\", i, \"ok\")" "print(\"FATAL: disk full\")" "sys.exit(4)" > "$noisy"
status=0
out=$(in_demo "$TBV/tbv" run -- "$py" "$noisy" 2>&1) || status=$?
check "tbv run keeps the command's exit code" test "$status" -eq 4
check "tbv run compacts 400 log lines and keeps the fatal one" grep -q "L401: FATAL: disk full" <<<"$out" || echo "$out"
check "the compacted output is far shorter than the original" test "$(wc -l <<<"$out")" -lt 60
out=$(in_demo "$TBV/tbv" stats 2>&1)
check "tbv stats counts the intercepted command" grep -q "Commands intercepted  1" <<<"$out" || echo "$out"
finish
