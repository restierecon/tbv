#!/bin/bash
# shellcheck source=tests/live.sh
. "$(dirname "$0")/../../tests/live.sh"


printf "def route(a):\n    if a:\n        return 1\n    return 2\n" > "$DEMO/app.py"
printf "SF:app.py\nDA:1,1\nDA:2,1\nDA:3,0\nDA:4,1\nend_of_record\n" > "$DEMO/cov.lcov"
out=$(in_demo "$py" "$TBV/crap-score.py" cov.lcov app.py 2>&1)
check "crap-score.py scores a function from an lcov report" grep -q "^app.py:1-4 [0-9.]* route" <<<"$out" || echo "$out"
finish
