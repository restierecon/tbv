#!/bin/bash
# shellcheck source=tests/live.sh
. "$(dirname "$0")/../../tests/live.sh"


out=$(HOME="$LIVE_HOME" TBV_OFFLINE=1 "$TBV/harness.sh" check 2>&1)
check "a fresh install checks out clean" test -z "$out" || echo "$out"
out=$(HOME="$LIVE_HOME" TBV_OFFLINE=1 "$TBV/tbv" version 2>&1)
check "tbv version reports an up-to-date, unmodified install" grep -q "^status: up to date, files unmodified" <<<"$out" || echo "$out"
for dir in .claude .copilot .cursor; do
  skills=$(find "$LIVE_HOME/$dir/skills" -name SKILL.md | wc -l | tr -d " ")
  check "every skill is installed for $dir ($skills)" test "$skills" -eq "$(find "$LIVE_HOME/.tbv/skills" -name SKILL.md | wc -l | tr -d " ")"
  check "the agents are installed for $dir" test -f "$LIVE_HOME/$dir/agents/builder.md" -o -f "$LIVE_HOME/$dir/agents/builder.agent.md"
done
out=$(HOME="$LIVE_HOME" "$TBV/validate-manifests.sh" 2>&1)
check "the installed skills and agents pass manifest validation" grep -q "manifests OK" <<<"$out" || echo "$out"
finish
