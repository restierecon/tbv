#!/bin/bash
# shellcheck source=tests/live.sh
. "$(dirname "$0")/../../tests/live.sh"

mutant() { jq -cn --arg id "$1" --arg s "$2" --argjson l "$3" '{id: $id, mutatorName: "EqualityOperator", status: $s, location: {start: {line: $l, column: 1}, end: {line: $l, column: 9}}}'; }
jq -n --argjson a "$(mutant 1 Killed 2)" --argjson b "$(mutant 2 Survived 3)" \
  '{schemaVersion: "1", thresholds: {high: 80, low: 60}, files: {"src/app.js": {language: "javascript", source: "", mutants: [$a, $b]}}}' > "$DEMO/mutation.json"
out=$(in_demo "$py" "$TBV/mutation-report.py" mutation.json 2>&1)
check "mutation-report.py reports a surviving mutant on its line" grep -q "^src/app.js:3 survived" <<<"$out" || echo "$out"
check "mutation-report.py reports a killed mutant on its line" grep -q "^src/app.js:2 killed" <<<"$out" || echo "$out"
finish
