#!/bin/bash
# shellcheck source=tests/live.sh
. "$(dirname "$0")/../../tests/live.sh"

mkdir -p "$DEMO/src"
echo base > "$DEMO/src/app.txt"
printf '.gate/\n' > "$DEMO/.gitignore"
printf '## demo - Demo\n- code: src/, demo.txt, .gitignore\n' > "$DEMO/FEATURES.md"
jq -n '[{id: "S001", feature: "demo", title: "Shopper can keep a cart", so_that: "my picks survive", status: "todo",
  depends_on: [], auditor_triggers: [], ui_contract: null, contract: "none: no acceptance tests to lock in a demo",
  acceptance_criteria: ["the cart survives a reload"], verify: "gate.sh", retry_count: 0,
  risk: {dimensions: {blast_radius: 1, reversibility: 1, security: 0, complexity: 1, uncertainty: 1},
         rationale: "one file", hazards: [], scope: {change: "append a line", files: ["src/*"], unchanged: ["demo.txt"], regressions: []},
         rollback: "revert the squash commit"},
  gates: {self_review: null, automated: null, reviewer: null, auditor: null, risk: null}}]' > "$DEMO/vault/plan-draft.json"
git -C "$DEMO" add -A && git -C "$DEMO" commit -q -m "plan"

out=$(in_demo "$TBV/adopt-plan.sh" 2>&1)
check "adopt-plan.sh checks the plan and adopts the slice" grep -q "^ADOPTED: 1 of 1" <<<"$out" || echo "$out"
git -C "$DEMO" checkout -q -b slice/S001
echo kept >> "$DEMO/src/app.txt"
git -C "$DEMO" commit -q -am "feat(demo): keep the cart (S001)"
line=$(in_demo "$TBV/gate.sh" 2>&1 | tail -1)
check "the full gate passes the slice and prints a GATE line" grep -q "^GATE: PASS @ sha=" <<<"$line" || echo "$line"
patch=$(sed -n 's/.*patch_id=\([0-9a-f]*\).*/\1/p' <<<"$line")
git -C "$DEMO" checkout -q main
out=$(in_demo "$TBV/record-gate.sh" S001 automated PASS --gate-line "$line" 2>&1)
check "record-gate.sh records the gate from its receipt" grep -q "^RECORDED: S001 automated PASS" <<<"$out" || echo "$out"
in_demo "$TBV/record-gate.sh" S001 reviewer APPROVED --patch-id "$patch" --evidence unit-test-verified >/dev/null 2>&1
in_demo "$TBV/record-gate.sh" S001 auditor "skip: no trigger" >/dev/null 2>&1
git -C "$DEMO" checkout -q slice/S001
out=$(in_demo "$TBV/land-slice.sh" S001 2>&1)
check "land-slice.sh passes the risk gate, squash-merges and tags the slice" grep -q "^LANDED: S001" <<<"$out" || echo "$out"
check "the slice's change is on main" grep -q kept <<<"$(git -C "$DEMO" show main:src/app.txt)"
finish
