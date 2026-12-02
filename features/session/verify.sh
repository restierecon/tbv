#!/bin/bash
# shellcheck source=tests/live.sh
. "$(dirname "$0")/../../tests/live.sh"


for pair in claude:SessionStart copilot:SessionStart cursor:sessionStart; do
  out=$(run_hook "${pair%%:*}" "${pair#*:}" /session-start.sh "{\"hook_event_name\": \"${pair#*:}\"}")
  check "${pair%%:*}'s session start hook runs cleanly in a TBV project" test $? -eq 0 || echo "$out"
done
finish
