#!/bin/bash

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=tests/lib.sh
. "$HERE/../../../tests/lib.sh"

plan_with() { jq -n --argjson s "$(risk_slice S020 "$(dims 1 1 0 1 1)")" --argjson c "$1" '[$s | .contract = $c]' > "$cplans/p.json"; "$CONTRACT" lint "$cplans/p.json"; }

echo "== contract.sh — acceptance tests lock before the build and can't drift =="
crepo=$(make_risk_repo "[]")
printf '# P\n## Gate\n- gate.test: true\n- gate.test.focus: sh\n' > "$crepo/vault/project.md"
git -C "$crepo" commit -q -am "focus"
add_slice "$crepo" "$(contract_slice C001 '{"tests": ["tests/cart_test.sh"], "budget": 5}')"
git -C "$crepo" commit -q -am "adopt C001"
status=0; out=$(ct "$crepo" lock C001) || status=$?
if [ "$status" -eq 2 ] && echo "$out" | grep -q "no slice/C001 branch"; then ok "a contract can't lock before the tester has a branch"; else bad "a contract can't lock before the tester has a branch" "exit $status: $out"; fi
status=0; out=$(rg "$crepo" check C001 build) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "contract: the contract of C001 is not locked"; then
  ok "no builder starts on a slice whose contract is not locked"
else
  bad "no builder starts on a slice whose contract is not locked" "exit $status: $out"
fi
git -C "$crepo" checkout -q -b slice/C001
mkdir -p "$crepo/tests"
echo "true" > "$crepo/tests/cart_test.sh"
git -C "$crepo" add tests && git -C "$crepo" commit -q -m "test: green from the start"
status=0; out=$(ct "$crepo" lock C001) || status=$?
if [ "$status" -eq 2 ] && echo "$out" | grep -q "already pass"; then ok "tests that pass before the build can't be locked"; else bad "tests that pass before the build can't be locked" "exit $status: $out"; fi
echo "test -f src/cart.txt" > "$crepo/tests/cart_test.sh"
status=0; out=$(ct "$crepo" lock C001) || status=$?
if [ "$status" -eq 2 ] && echo "$out" | grep -q "uncommitted changes in the contract tests"; then ok "uncommitted tests can't be locked"; else bad "uncommitted tests can't be locked" "exit $status: $out"; fi
git -C "$crepo" commit -q -am "test: cart file exists"
status=0; out=$(ct "$crepo" lock C001) || status=$?
if [ "$status" -eq 0 ] && echo "$out" | grep -q "^CONTRACT: LOCKED C001 hash=[0-9a-f]\{12\} .*budget=5 red=confirmed revision=0" \
   && jq -e '.slices[] | select(.id == "C001") | .contract.locked.red == "confirmed"' "$crepo/vault/task-tree.json" >/dev/null \
   && tail -1 "$crepo/vault/log.jsonl" | jq -e '.event == "contract" and .verdict == "locked"' >/dev/null \
   && [ -z "$(git -C "$crepo" status --porcelain --untracked-files=no)" ]; then
  ok "lock confirms the tests are red, records the hash, logs it and commits — one call"
else
  bad "lock confirms the tests are red, records the hash, logs it and commits — one call" "exit $status: $out"
fi
if rg "$crepo" check C001 build | grep -q "^RISK: PASS build C001"; then ok "a locked contract lets the builder start"; else bad "a locked contract lets the builder start" "$(rg "$crepo" check C001 build)"; fi
if ct "$crepo" lock C001 | grep -q "already locked"; then ok "locking twice is a no-op"; else bad "locking twice is a no-op" "$(ct "$crepo" lock C001)"; fi
echo cart > "$crepo/src/cart.txt"
git -C "$crepo" add src && git -C "$crepo" commit -q -m "feat: cart"
out=$(cd "$crepo" && "$GATE" contract 2>&1)
if echo "$out" | grep -q "^contract PASS — 1 contract test files as locked (.*) · 1 of 5 budget lines"; then
  ok "the gate's contract step passes a build that leaves the tests alone and stays in budget"
else
  bad "the gate's contract step passes a build that leaves the tests alone and stays in budget" "$out"
fi
echo "true" > "$crepo/tests/cart_test.sh"
git -C "$crepo" commit -q -am "weaken the test"
status=0; out=$(cd "$crepo" && "$GATE" contract 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "^contract FAIL .*CONTRACT-DISPUTE" && echo "$out" | grep -q "tests/cart_test.sh"; then
  ok "a builder that edits a locked test turns the gate red and the file is named"
else
  bad "a builder that edits a locked test turns the gate red and the file is named" "exit $status: $out"
fi
PC=$(pid_of "$crepo" C001)
lg "$crepo" C001 gate PASS --patch-id "$PC"; lg "$crepo" C001 reviewer APPROVED --patch-id "$PC" --evidence unit-test-verified
status=0; out=$(rg "$crepo" check C001 merge) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "contract: the contract tests changed since they were locked"; then
  ok "an edited contract can't merge, whatever its verdicts"
else
  bad "an edited contract can't merge, whatever its verdicts" "exit $status: $out"
fi
status=0; out=$(ct "$crepo" lock C001) || status=$?
if [ "$status" -eq 2 ] && echo "$out" | grep -q "lock C001 --revise"; then ok "a plain re-lock never absorbs changed tests"; else bad "a plain re-lock never absorbs changed tests" "exit $status: $out"; fi
git -C "$crepo" reset -q --hard HEAD~1
seq 1 9 > "$crepo/src/more.txt"
git -C "$crepo" add src && git -C "$crepo" commit -q -m "feat: too much"
status=0; out=$(cd "$crepo" && "$GATE" contract 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "^contract FAIL — the diff changes 10 lines outside the contract tests, over the contract budget of 5 .*SCOPE-EXPANSION"; then
  ok "a diff over the contract budget turns the gate red"
else
  bad "a diff over the contract budget turns the gate red" "exit $status: $out"
fi
git -C "$crepo" reset -q --hard HEAD~1
printf 'test -f src/cart.txt\ntest -s src/cart.txt\n' > "$crepo/tests/cart_test.sh"
git -C "$crepo" commit -q -am "test: revise after a dispute"
status=0; out=$(ct "$crepo" lock C001 --revise) || status=$?
if [ "$status" -eq 0 ] && echo "$out" | grep -q "revision=1" && (cd "$crepo" && "$GATE" contract 2>&1) | grep -q "^contract PASS" \
   && tail -1 "$crepo/vault/log.jsonl" | jq -e '.verdict == "revised"' >/dev/null; then
  ok "one revision after a dispute re-locks the contract and is logged"
else
  bad "one revision after a dispute re-locks the contract and is logged" "exit $status: $out"
fi
echo "test -d src" >> "$crepo/tests/cart_test.sh"
git -C "$crepo" commit -q -am "test: revise again"
status=0; out=$(ct "$crepo" lock C001 --revise) || status=$?
if [ "$status" -eq 2 ] && echo "$out" | grep -q "second dispute is a human decision"; then ok "a second revision is refused: it goes to the human"; else bad "a second revision is refused: it goes to the human" "exit $status: $out"; fi
git -C "$crepo" reset -q --hard HEAD~1
git -C "$crepo" checkout -q main
PC=$(pid_of "$crepo" C001)
lg "$crepo" C001 gate PASS --patch-id "$PC"; lg "$crepo" C001 reviewer APPROVED --patch-id "$PC" --evidence unit-test-verified
if rg "$crepo" check C001 merge | grep -q "^RISK: PASS merge C001"; then
  ok "the merge check reads a lock committed on the slice branch"
else
  bad "the merge check reads a lock committed on the slice branch" "$(rg "$crepo" check C001 merge)"
fi
git -C "$crepo" checkout -q -- vault 2>/dev/null
add_slice "$crepo" "$(contract_slice C002 '{"tests": ["tests/list_test.sh"], "budget": 50}')"
add_slice "$crepo" "$(contract_slice C003 '"none: a docs-only slice"')"
git -C "$crepo" commit -q -am "adopt C002 C003"
git -C "$crepo" checkout -q -b slice/C002
mkdir -p "$crepo/tests"
echo "test -f src/list.txt" > "$crepo/tests/list_test.sh"; echo list > "$crepo/src/list.txt"
git -C "$crepo" add tests src && git -C "$crepo" commit -q -m "tests and code together"
status=0; out=$(ct "$crepo" lock C002) || status=$?
if [ "$status" -eq 2 ] && echo "$out" | grep -q "already changes files outside the contract tests (src/list.txt"; then
  ok "a branch that already holds implementation can't lock: tests come first"
else
  bad "a branch that already holds implementation can't lock: tests come first" "exit $status: $out"
fi
git -C "$crepo" checkout -q main
git -C "$crepo" checkout -q -b slice/C003
out=$(cd "$crepo" && "$GATE" contract 2>&1)
if echo "$out" | grep -q "^contract SKIP (slice C003 — none: a docs-only slice)"; then ok "a slice with no contract skips the step and says why"; else bad "a slice with no contract skips the step and says why" "$out"; fi
if rg "$crepo" check C003 build | grep -q "^RISK: PASS build C003"; then ok "a slice with no contract still builds"; else bad "a slice with no contract still builds" "$(rg "$crepo" check C003 build)"; fi
rm -rf "$crepo"

cplans=$(mktemp -d)
if jq -n --argjson s "$(risk_slice S020 "$(dims 1 1 0 1 1)")" '[$s]' > "$cplans/p.json" && "$CONTRACT" lint "$cplans/p.json" | grep -q "S020: missing contract"; then
  ok "a plan slice without a contract fails the plan"
else
  bad "a plan slice without a contract fails the plan" "$("$CONTRACT" lint "$cplans/p.json")"
fi
if plan_with '"none"' | grep -q 'must be an object or "none: <reason>"'; then ok "opting out of a contract needs a reason"; else bad "opting out of a contract needs a reason" "$(plan_with '"none"')"; fi
if plan_with '{"tests": ["tests/*"], "budget": 10}' | grep -q "plain repo paths (no globs)"; then ok "contract tests are plain paths, never globs"; else bad "contract tests are plain paths, never globs" "$(plan_with '{"tests": ["tests/*"], "budget": 10}')"; fi
if plan_with '{"tests": ["tests/a"], "budget": 0}' | grep -q "whole number of changed lines above 0"; then ok "a contract needs a budget above 0"; else bad "a contract needs a budget above 0" "$(plan_with '{"tests": ["tests/a"], "budget": 0}')"; fi
if [ -z "$(plan_with '{"tests": ["tests/a", "tests/b/"], "budget": 120}')" ]; then ok "a well-formed contract passes the lint"; else bad "a well-formed contract passes the lint" "$(plan_with '{"tests": ["tests/a", "tests/b/"], "budget": 120}')"; fi
rm -rf "$cplans"
expect_block "a tester spawn needs the full brief too" guard_agent Agent tester 'write tests'
expect_allow "a full brief spawns the tester" guard_agent Agent tester "$FULL_BRIEF"


summary
