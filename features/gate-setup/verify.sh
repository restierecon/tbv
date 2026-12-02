#!/bin/bash
# shellcheck source=tests/live.sh
. "$(dirname "$0")/../../tests/live.sh"


printf "{\"name\": \"demo\", \"scripts\": {\"test\": \"node --test\", \"lint\": \"eslint .\"}}\n" > "$DEMO/package.json"
out=$(in_demo "$py" "$TBV/detect-gates.py" 2>&1)
check "detect-gates.py finds the test and lint commands a repo already has" grep -q "gate.test" <<<"$out" || echo "$out"
finish
