#!/bin/bash

REPO="$(cd "$(dirname "$0")/.." && pwd)"
if [ "$1" = "--affected" ]; then
  py="${PYTHON:-python3}"
  picked=()
  while IFS= read -r f; do picked+=("$f"); done < <(cd "$REPO" && "$py" features/codebase-map/scripts/codebase-graph.py features --paths tests --affected --base "${2:-main}" | tr -d '\r' | sed -n 's#^features/\([^/]*\)/tests/$#\1#p')
  set -- "${picked[@]}"
  [ $# -gt 0 ] || { echo "no feature tests cover this change"; exit 0; }
fi
skip=" "
if [ "$1" = "--except" ]; then
  shift
  skip=" $* "
  set --
fi

TBV_BUILD=$(mktemp -d)
export TBV_BUILD
"$REPO/scripts/assemble.sh" "$TBV_BUILD"

failed=()
for t in "$REPO"/features/*/tests/*.sh; do
  feature=$(basename "$(dirname "$(dirname "$t")")")
  case "$t" in *-stacks.sh) continue ;; esac
  case "$skip" in *" $feature "*) continue ;; esac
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
