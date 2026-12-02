#!/bin/bash

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=tests/lib.sh
. "$HERE/../../../tests/lib.sh"

expect_plan() {
  local out status=0
  out=$(cd "$proj" && "$CHECK_PLAN" "$PLANS/$2" 2>&1) || status=$?
  if [ "$status" -ne "$3" ]; then bad "$1" "exit $status, expected $3: $out"; return; fi
  if [ -n "$4" ] && ! grep -qF -- "$4" <<<"$out"; then bad "$1" "missing '$4' in: $out"; return; fi
  if [ "$(wc -l <<<"$out")" -gt 20 ]; then bad "$1" "output over 20 lines"; return; fi
  ok "$1"
}

echo "== check-plan.sh — plan draft validation =="
PLANS=$(mktemp -d)
cat > "$PLANS/good.json" <<'JSON'
[
  {"id": "S010", "title": "Shopper can save a cart", "so_that": "I don't lose my picks",
   "status": "todo", "depends_on": [], "auditor_triggers": [], "ui_contract": null, "acceptance_criteria": ["cart persists across reload"],
   "contract": {"tests": ["tests/cart"], "budget": 300},
   "verify": "tests/cart_test.sh", "retry_count": 0,
   "risk": {"dimensions": {"blast_radius": 1, "reversibility": 1, "security": 0, "complexity": 1, "uncertainty": 1},
            "rationale": "one module, a pattern the cart already uses", "hazards": [],
            "scope": {"change": "persist the cart to local storage", "files": ["src/cart/*", "tests/cart/*"],
                      "unchanged": ["checkout totals"], "regressions": ["cart badge count"]},
            "rollback": "revert the squash commit; nothing stored server-side"},
   "gates": {"self_review": null, "automated": "PASS", "reviewer": "APPROVED", "auditor": "skip: no auth, data access or external calls"}},
  {"id": "S011", "title": "Shopper can share a saved cart", "so_that": "a friend can buy for me",
   "status": "todo", "depends_on": ["S010", "S001", "S002"], "auditor_triggers": ["data-access", "user-input"],
   "ui_contract": "vault/ui/cart-share/contract.md", "acceptance_criteria": ["share link opens the cart"],
   "contract": "none: fixture",
   "verify": "tests/share_test.sh", "retry_count": 0,
   "risk": {"dimensions": {"blast_radius": 2, "reversibility": 1, "security": 3, "complexity": 2, "uncertainty": 1},
            "rationale": "a link exposes one cart to another user", "hazards": [],
            "scope": {"change": "share link that opens a read-only cart", "files": ["src/share/*", "tests/share/*"],
                      "unchanged": ["cart ownership"], "regressions": ["cart privacy"]},
            "rollback": "revert the squash commit; links stop resolving"},
   "gates": {"self_review": null, "automated": null, "reviewer": null, "auditor": null}}
]
JSON
jq '.[0] |= del(.so_that)'              "$PLANS/good.json" > "$PLANS/missing-so-that.json"
jq '.[0].title = "Cart persistence layer"' "$PLANS/good.json" > "$PLANS/bad-title.json"
jq '.[1].depends_on = ["S010", "S999"]' "$PLANS/good.json" > "$PLANS/unresolved-dep.json"
jq '.[0].depends_on = ["S011"]'         "$PLANS/good.json" > "$PLANS/cycle.json"
jq '.[0].gates.auditor = "skip"'        "$PLANS/good.json" > "$PLANS/bare-skip.json"
jq '.[0].gates.auditor = "skip:   "'    "$PLANS/good.json" > "$PLANS/blank-skip.json"
jq '.[0] |= del(.verify)'               "$PLANS/good.json" > "$PLANS/missing-verify.json"
jq '.[0] |= del(.auditor_triggers)'     "$PLANS/good.json" > "$PLANS/missing-triggers.json"
jq '.[1].auditor_triggers = ["database"]' "$PLANS/good.json" > "$PLANS/unknown-trigger.json"
proj=$(mktemp -d)
git -C "$proj" init -q -b main
mkdir -p "$proj/vault"
printf '# Stories\n\n## S001 — User can sign in\nAs a user...\n' > "$proj/vault/stories.md"
echo '{"slices": [{"id": "S002"}]}' > "$proj/vault/task-tree.json"
mkdir -p "$proj/vault/ui/cart-share"
printf '# Share cart\n' > "$proj/vault/ui/cart-share/contract.md"
approve_ui_in "$proj" vault/ui/cart-share/contract.md
expect_plan "good plan passes (deps via draft, stories.md, task-tree)" good.json 0 "OK"
expect_plan "a passing plan prints each slice's risk class and controls" good.json 0 "S011 · elevated"
jq '.[0] |= del(.risk)'                 "$PLANS/good.json" > "$PLANS/no-risk.json"
expect_plan "a slice without a risk assessment fails the plan" no-risk.json 1 "S010: no risk assessment"
expect_plan "missing so_that fails"        missing-so-that.json 1 "S010: missing so_that"
expect_plan "title without 'can' fails"    bad-title.json       1 "S010: title must read '<Actor> can <...>'"
expect_plan "unresolved dependency fails"  unresolved-dep.json  1 "S011: depends_on 'S999' unresolved"
expect_plan "dependency cycle fails"       cycle.json           1 "cycle among: S010, S011"
expect_plan "bare 'skip' gate fails"       bare-skip.json       1 "S010: gate 'auditor'"
expect_plan "whitespace-only skip reason fails" blank-skip.json 1 "S010: gate 'auditor'"
expect_plan "missing verify step fails"    missing-verify.json  1 "S010: missing verify step"
expect_plan "missing auditor_triggers fails, so no slice skips the hardening decision" missing-triggers.json 1 "S010: auditor_triggers must be an array"
expect_plan "an auditor trigger outside the vocabulary fails" unknown-trigger.json 1 'S011: auditor_trigger "database" unknown'
expect_plan "a missing draft fails"        nope.json            1 "no plan at"
jq '.[0] |= del(.ui_contract)'          "$PLANS/good.json" > "$PLANS/missing-ui.json"
jq '.[1].ui_contract = "src/ui.md"'     "$PLANS/good.json" > "$PLANS/bad-ui-path.json"
jq '.[1].ui_contract = "vault/ui/nope/contract.md"' "$PLANS/good.json" > "$PLANS/absent-ui.json"
expect_plan "missing ui_contract fails, so no slice skips the UI decision" missing-ui.json 1 "S010: missing ui_contract"
expect_plan "a ui_contract outside vault/ui/<slug>/contract.md fails" bad-ui-path.json 1 'S011: ui_contract "src/ui.md" must be null'
expect_plan "a ui_contract that does not exist fails" absent-ui.json 1 "S011: NOT APPROVED vault/ui/nope/contract.md — no such contract"
printf '# Features\n\n## cart - Cart\nA shopper keeps items to buy.\n- code: src/cart/\n' > "$proj/FEATURES.md"
expect_plan "with a FEATURES.md, a slice must name its feature" good.json 1 "S010: feature must name the FEATURES.md entry it belongs to (got: none)"
jq '.[0].feature = "cart" | .[1].feature = "cart"' "$PLANS/good.json" > "$PLANS/featured.json"
expect_plan "a slice in a mapped feature passes" featured.json 0 "OK"
jq '.[1].feature = "sharing"' "$PLANS/featured.json" > "$PLANS/new-feature.json"
expect_plan "a feature missing from FEATURES.md fails unless the slice adds it" new-feature.json 1 "S011: feature 'sharing' is not in FEATURES.md"
jq '.[1].risk.scope.files += ["FEATURES.md"]' "$PLANS/new-feature.json" > "$PLANS/adds-feature.json"
expect_plan "a slice that has FEATURES.md in scope may add its feature" adds-feature.json 0 "OK"
rm "$proj/FEATURES.md"
echo '<p>v2</p>' > "$proj/vault/ui/cart-share/prototype.html"
expect_plan "a ui_contract edited after the human approved it fails" good.json 1 "S011: NOT APPROVED vault/ui/cart-share/contract.md"
rm -rf "$proj" "$PLANS"
if grep -q '^tools: Read, Grep, Glob, Write$' "$ROOT/agents/planner.md"; then ok "planner keeps no shell: the Director runs check-plan.sh"; else bad "planner keeps no shell: the Director runs check-plan.sh" "tools changed"; fi
for s in clean-diff harden-diff mutation-survivors resilience deploy-readiness audit-and-privacy; do
  if grep -q "^name: $s$" "$ROOT/skills/$s/SKILL.md" 2>/dev/null; then ok "skill $s exists under its own name"; else bad "skill $s exists under its own name" "missing or misnamed"; fi
done
if grep -q 'resilience skill' "$ROOT/agents/builder.md" && grep -q 'resilience skill' "$ROOT/agents/reviewer.md" && grep -q 'resilience skill' "$ROOT/skills/slice-planning/SKILL.md"; then
  ok "builder, reviewer and slice-planning point outbound calls at the resilience skill"
else
  bad "builder, reviewer and slice-planning point outbound calls at the resilience skill" "missing"
fi
if grep -q 'deploy-readiness skill' "$ROOT/agents/builder.md" && grep -q 'deploy-readiness skill' "$ROOT/agents/reviewer.md" && grep -q 'deploy-readiness skill' "$ROOT/skills/slice-planning/SKILL.md"; then
  ok "builder, reviewer and slice-planning point config and startup at the deploy-readiness skill"
else
  bad "builder, reviewer and slice-planning point config and startup at the deploy-readiness skill" "missing"
fi
if grep -q 'audit-and-privacy skill' "$ROOT/agents/builder.md" && grep -q 'audit-and-privacy skill' "$ROOT/agents/reviewer.md" && grep -q 'audit-and-privacy skill' "$ROOT/skills/slice-planning/SKILL.md" && grep -q 'audit-and-privacy skill' "$ROOT/skills/grill/SKILL.md"; then
  ok "builder, reviewer, slice-planning and grill point personal data at the audit-and-privacy skill"
else
  bad "builder, reviewer, slice-planning and grill point personal data at the audit-and-privacy skill" "missing"
fi
if grep -q 'run the clean-diff skill' "$ROOT/agents/builder.md" && grep -q 'STANDING names harden-diff, run the' "$ROOT/agents/builder.md" \
   && grep -q '^CLEANED:' "$ROOT/agents/builder.md" && grep -q '^HARDENED:' "$ROOT/agents/builder.md"; then
  ok "builder runs clean-diff, and harden-diff when STANDING names it, and reports both"
else
  bad "builder runs clean-diff, and harden-diff when STANDING names it, and reports both" "builder.md changed"
fi
if grep -q 'HARDENED line maps every one' "$ROOT/agents/reviewer.md" && grep -q "gate's \`mutation\` step owns the score" "$ROOT/agents/reviewer.md"; then
  ok "reviewer checks the HARDENED line and criterion-line mutation survivors"
else
  bad "reviewer checks the HARDENED line and criterion-line mutation survivors" "reviewer.md changed"
fi


summary
