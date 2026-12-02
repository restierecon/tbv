#!/bin/bash
# shellcheck source=tests/live.sh
. "$(dirname "$0")/../../tests/live.sh"


echo wip >> "$DEMO/demo.txt"
in_demo "$TBV/gate.sh" test -- one "two words" >/dev/null 2>&1
check "a focused run passes its targets, each quoted, to gate.test.focus" grep -qx "<one><two words>" "$DEMO/.gate/test.log"
printf "## demo - Demo\n- code: demo.txt\n- tests: tests/demo/\n" > "$DEMO/FEATURES.md"
out=$(in_demo "$TBV/gate.sh" test --affected 2>&1)
check "test --affected runs the tests of the feature the change touches" grep -qx "<tests/demo/>" "$DEMO/.gate/test.log" || echo "$out"
git -C "$DEMO" checkout -q demo.txt
rm "$DEMO/FEATURES.md"
out=$(in_demo "$TBV/gate.sh" lint 2>&1)
check "a step with no command in project.md is skipped, not passed" grep -q "^lint SKIP" <<<"$out" || echo "$out"
finish
