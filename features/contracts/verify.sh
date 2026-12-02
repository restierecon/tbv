#!/bin/bash
# shellcheck source=tests/live.sh
. "$(dirname "$0")/../../tests/live.sh"


printf "%s\n" "# Demo" "## Gate" "- gate.test: true" "- gate.test.focus: sh" > "$DEMO/vault/project.md"
jq ".slices += [{id: \"C001\", feature: \"demo\", title: \"Shopper can keep a cart\", so_that: \"my picks survive\", status: \"todo\", depends_on: [], auditor_triggers: [],
  acceptance_criteria: [\"the cart file exists\"], verify: \"gate.sh\", retry_count: 0, contract: {tests: [\"tests/cart_test.sh\"], budget: 5},
  risk: {dimensions: {blast_radius: 1, reversibility: 1, security: 0, complexity: 1, uncertainty: 1}, rationale: \"one file\", hazards: [],
         scope: {change: \"add a file\", files: [\"src/*\", \"tests/*\"], unchanged: [], regressions: []}, rollback: \"revert\"}}]" "$DEMO/vault/task-tree.json" > "$DEMO/t.json"
mv "$DEMO/t.json" "$DEMO/vault/task-tree.json"
git -C "$DEMO" add -A && git -C "$DEMO" commit -q -m "adopt C001"
git -C "$DEMO" checkout -q -b slice/C001
mkdir -p "$DEMO/tests" "$DEMO/src"
echo "test -f src/cart.txt" > "$DEMO/tests/cart_test.sh"
git -C "$DEMO" add -A && git -C "$DEMO" commit -q -m "test: cart file exists"
out=$(in_demo "$TBV/contract.sh" lock C001 2>&1)
check "contract.sh confirms the acceptance test is red and locks it" grep -q "^CONTRACT: LOCKED C001 .*red=confirmed" <<<"$out" || echo "$out"
echo cart > "$DEMO/src/cart.txt"
git -C "$DEMO" add -A && git -C "$DEMO" commit -q -m "feat: cart"
out=$(in_demo "$TBV/gate.sh" contract 2>&1)
check "the gate passes a build that leaves the locked test alone" grep -q "^contract PASS" <<<"$out" || echo "$out"
echo true > "$DEMO/tests/cart_test.sh"
git -C "$DEMO" commit -q -am "weaken the test"
out=$(in_demo "$TBV/gate.sh" contract 2>&1)
check "the gate fails a build that weakens the locked test" grep -q "^contract FAIL" <<<"$out" || echo "$out"
finish
