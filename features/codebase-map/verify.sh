#!/bin/bash
# shellcheck source=tests/live.sh
. "$(dirname "$0")/../../tests/live.sh"


printf "## demo - Demo\n- code: demo.txt\n" > "$DEMO/FEATURES.md"
git -C "$DEMO" add -A && git -C "$DEMO" commit -q -m map
out=$(in_demo "$py" "$TBV/codebase-graph.py" build 2>&1)
check "codebase-graph.py build writes the graph and its viewer" test -s "$DEMO/.gate/graph.json" -a -s "$DEMO/.gate/graph.html" || echo "$out"
out=$(in_demo "$py" "$TBV/codebase-graph.py" features 2>&1)
check "the feature map check passes a map that covers every file" grep -q "^PASS 1 features cover 1 of 1 files" <<<"$out" || echo "$out"
finish
