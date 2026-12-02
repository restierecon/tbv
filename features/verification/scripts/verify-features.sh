#!/bin/bash

DIR="$(cd "$(dirname "$0")" && pwd)"
top=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "verify-features.sh: not inside a git repo" >&2; exit 1; }
cd "$top" || exit 1
case "${1:-}" in
  --affected) scope=(--affected --base "${GATE_BASE:-main}") ;;
  "") scope=() ;;
  *) echo "usage: verify-features.sh [--affected]" >&2; exit 2 ;;
esac
py=python3
command -v "$py" >/dev/null 2>&1 && "$py" -c pass >/dev/null 2>&1 || py=python

scripts=()
while IFS= read -r path; do scripts+=("$path"); done < <("$py" "$DIR/codebase-graph.py" features --paths verify "${scope[@]}" | tr -d '\r')
if [ ${#scripts[@]} -eq 0 ]; then
  echo "VERIFY: none — no feature in scope has a verify: script in FEATURES.md"
  exit 0
fi

mkdir -p .gate/verify
failed=0
for path in "${scripts[@]}"; do
  log=".gate/verify/$(echo "$path" | tr '/' '_').log"
  start=$(date +%s)
  status=0
  case "$path" in
    *.sh) bash "$path" > "$log" 2>&1 || status=$? ;;
    *) "./$path" > "$log" 2>&1 || status=$? ;;
  esac
  secs=$(( $(date +%s) - start ))
  if [ "$status" -eq 0 ]; then
    echo "verify PASS $path (${secs}s)"
  else
    failed=$((failed + 1))
    echo "verify FAIL $path (exit $status, ${secs}s) — full log: $log"
    tail -"${GATE_EXCERPT_LINES:-30}" "$log" | while IFS= read -r line; do echo "  $line"; done
  fi
done

if [ "$failed" -eq 0 ]; then
  echo "VERIFY: PASS — ${#scripts[@]} of ${#scripts[@]} verify scripts"
  exit 0
fi
echo "VERIFY: FAIL — $failed of ${#scripts[@]} verify scripts"
exit 1
