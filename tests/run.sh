#!/bin/bash

REPO="$(cd "$(dirname "$0")/.." && pwd)"
TBV_BUILD=$(mktemp -d)
export TBV_BUILD
"$REPO/assemble.sh" "$TBV_BUILD"

failed=()
for t in "$REPO"/features/*/tests/*.sh; do
  feature=$(basename "$(dirname "$(dirname "$t")")")
  case "$t" in *-stacks.sh) continue ;; esac
  if [ $# -gt 0 ]; then
    case " $* " in *" $feature "*) ;; *) continue ;; esac
  fi
  echo "## $feature: $(basename "$t")"
  "$t" || failed+=("${t#"$REPO"/}")
done
rm -rf "$TBV_BUILD"

echo ""
if [ ${#failed[@]} -eq 0 ]; then
  echo "all feature tests passed"
  exit 0
fi
echo "failed: ${failed[*]}"
exit 1
