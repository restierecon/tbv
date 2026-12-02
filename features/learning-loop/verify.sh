#!/bin/bash
# shellcheck source=tests/live.sh
. "$(dirname "$0")/../../tests/live.sh"

out=$(in_demo "$TBV/log-event.sh" S001 gate FAIL --category test-quality --signal "timeout in cart test" 2>&1)
logged() { jq -e 'select(.slice == "S001" and .event == "gate" and .verdict == "FAIL")' "$DEMO/vault/log.jsonl" >/dev/null; }
check "log-event.sh appends the verdict to the project log" logged || echo "$out"
finish
