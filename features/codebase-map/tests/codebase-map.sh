#!/bin/bash

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=tests/lib.sh
. "$HERE/../../../tests/lib.sh"

echo "== gate.sh — arch step (fitness rules from main) =="
repo=$(arch_repo)
git -C "$repo" add -A && git -C "$repo" commit -q -m app
status=0; out=$(cd "$repo" && "$GATE" arch 2>&1) || status=$?
if [ "$status" -eq 0 ] && echo "$out" | grep -q "^arch SKIP (no vault/architecture.json on main)"; then
  ok "arch skips without a rules file on main"
else
  bad "arch skips without a rules file on main" "exit $status: $out"
fi
printf '{"forbid": [{"from": "app/domain/**", "to": "app/web/**", "why": "domain stays free of delivery"}]}\n' > "$repo/vault/architecture.json"
git -C "$repo" add -A && git -C "$repo" commit -q -m rules
git -C "$repo" checkout -q -b slice/S900
printf 'from app.web import routes\n' >> "$repo/app/domain/order.py"
git -C "$repo" commit -q -am "feat: reach into web"
status=0; out=$(cd "$repo" && "$GATE" arch 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "^arch FAIL" && echo "$out" | grep -q "app/domain/order.py depends on app/web/routes.py" \
   && echo "$out" | grep -q "new module cycle edge app/domain → app/web" && echo "$out" | grep -q "^STEPS: FAIL (arch)"; then
  ok "arch fails a forbidden import and the cycle it creates"
else
  bad "arch fails a forbidden import and the cycle it creates" "exit $status: $out"
fi
printf '{"forbid": []}\n' > "$repo/vault/architecture.json"
git -C "$repo" commit -q -am "chore: relax rules on the branch"
status=0; out=$(cd "$repo" && "$GATE" arch 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "must not depend on app/web"; then
  ok "arch reads rules from main, so a slice can't relax them on its branch"
else
  bad "arch reads rules from main, so a slice can't relax them on its branch" "exit $status: $out"
fi
tools="$repo-tools"
cp -R "$ROOT/scripts" "$tools"
status=0; out=$(cd "$repo/app" && "../../$(basename "$tools")/gate.sh" arch 2>&1) || status=$?
rm -rf "$tools"
if [ "$status" -eq 1 ] && echo "$out" | grep -q "must not depend on app/web" && ! echo "$out" | grep -qi "can't open file"; then
  ok "arch works when gate.sh is called by a relative path from a subdirectory"
else
  bad "arch works when gate.sh is called by a relative path from a subdirectory" "exit $status: $out"
fi
git -C "$repo" checkout -q main
git -C "$repo" checkout -q -b slice/S901
printf 'from app.domain.order import total as t\n' > "$repo/app/web/views.py"
git -C "$repo" add -A && git -C "$repo" commit -q -m "feat: allowed direction"
status=0; out=$(cd "$repo" && "$GATE" arch 2>&1) || status=$?
if [ "$status" -eq 0 ] && echo "$out" | grep -q "^arch PASS — 1 forbid rule(s), no new cycles"; then
  ok "arch passes imports in the allowed direction"
else
  bad "arch passes imports in the allowed direction" "exit $status: $out"
fi
rm -rf "$repo"

echo "== gate.sh — features step (the feature map) =="
repo=$(make_gate_repo '- gate.test: true')
mkdir -p "$repo/src/cart"
printf 'x = 1\n' > "$repo/src/cart/cart.py"
git -C "$repo" add -A && git -C "$repo" commit -q -m app
status=0; out=$(cd "$repo" && "$GATE" features 2>&1) || status=$?
if [ "$status" -eq 0 ] && echo "$out" | grep -q "^features SKIP (no FEATURES.md"; then
  ok "features skips without a FEATURES.md"
else
  bad "features skips without a FEATURES.md" "exit $status: $out"
fi
printf '# Features\n\n## cart - Cart\n- code: src/cart/\n\n## project - Project setup\n- code: file.txt\n' > "$repo/FEATURES.md"
git -C "$repo" add -A && git -C "$repo" commit -q -m map
git -C "$repo" checkout -q -b slice/S900
mkdir -p "$repo/src/pay"
printf 'x = 1\n' > "$repo/src/pay/pay.py"
git -C "$repo" add -A && git -C "$repo" commit -q -m "feat: pay"
status=0; out=$(cd "$repo/src" && "$GATE" features 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "^features FAIL — 1 problem(s) in FEATURES.md:" \
   && echo "$out" | grep -q "src/pay/pay.py is in no feature" && echo "$out" | grep -q "^STEPS: FAIL (features)"; then
  ok "features fails a slice that adds a file no feature covers, run from a subdirectory"
else
  bad "features fails a slice that adds a file no feature covers, run from a subdirectory" "exit $status: $out"
fi
printf '\n## pay - Pay\n- code: src/pay/\n' >> "$repo/FEATURES.md"
git -C "$repo" commit -q -am "feat: map pay"
status=0; out=$(cd "$repo" && "$GATE" features 2>&1) || status=$?
if [ "$status" -eq 0 ] && echo "$out" | grep -q "^features PASS — 3 features cover"; then
  ok "features passes once the slice maps its new file"
else
  bad "features passes once the slice maps its new file" "exit $status: $out"
fi
rm -rf "$repo"

echo "== reviewer — blast radius wiring =="
if grep -q 'Copyright (c) 2026 Lauren Tan' "$BR/LICENSE" 2>/dev/null; then ok "blast-radius ships pstack MIT LICENSE"; else bad "blast-radius ships pstack MIT LICENSE" "missing"; fi
# shellcheck disable=SC2016
if grep -qE 'arena|unslop|`how`|`why`|disable-model-invocation' "$BR/SKILL.md" 2>/dev/null; then bad "blast-radius has no pstack-only deps" "found"; else ok "blast-radius has no pstack-only deps"; fi
if grep -q 'blast-radius' "$REVIEWER"; then ok "reviewer process invokes blast-radius"; else bad "reviewer process invokes blast-radius" "missing"; fi
out_lines=$(sed -n '/^## Output Format/,$p' "$REVIEWER" | sed -n '2,/^## /p' | grep -v '^## ' | grep -c .)
if grep -q '^BLAST RADIUS:' "$REVIEWER" && grep -q '^SHA: .*EVIDENCE:' "$REVIEWER" && [ "$out_lines" -le 20 ]; then
  ok "reviewer output has BLAST RADIUS, keeps SHA/EVIDENCE, <= 20 lines"
else
  bad "reviewer output has BLAST RADIUS, keeps SHA/EVIDENCE, <= 20 lines" "out_lines=$out_lines"
fi

echo "== codebase map wiring =="
if grep -q 'codebase-graph.py impact --base main' "$ROOT/skills/blast-radius/SKILL.md"; then ok "blast-radius starts from the impact block"; else bad "blast-radius starts from the impact block" "missing"; fi
if grep -q 'codebase-graph.py build' "$ROOT/skills/architecture-review/SKILL.md"; then ok "architecture-review builds the map first"; else bad "architecture-review builds the map first" "missing"; fi
if grep -q '^DESIGN: complexity' "$ROOT/agents/reviewer.md"; then ok "reviewer reports a DESIGN line"; else bad "reviewer reports a DESIGN line" "missing"; fi
if grep -q 'vault/architecture.json' "$ROOT/skills/grill/SKILL.md" && grep -q 'architecture.json' "$ROOT/PROTOCOL.md"; then ok "grill and protocol name the fitness rules file"; else bad "grill and protocol name the fitness rules file" "missing"; fi
if [ -f "$ROOT/scripts/graph-viewer.html" ]; then ok "the install ships the graph viewer template"; else bad "the install ships the graph viewer template" "missing"; fi


echo "== feature map wiring =="
if grep -q 'Read FEATURES.md first' "$ROOT/PROTOCOL.md" && grep -q 'FEATURES.md' "$ROOT/skills/grill/SKILL.md" \
   && grep -q '"feature": "cart"' "$ROOT/skills/slice-planning/SKILL.md" && grep -q 'FEATURES.md' "$ROOT/skills/init-codebase/SKILL.md"; then
  ok "protocol, grill, slice-planning and init-codebase all use FEATURES.md"
else
  bad "protocol, grill, slice-planning and init-codebase all use FEATURES.md" "missing"
fi
if grep -q 'keep FEATURES.md true in the same diff' "$ROOT/agents/builder.md" && grep -q 'FEATURES.md still tells the truth' "$ROOT/agents/reviewer.md" \
   && grep -q 'feature: auth' "$ROOT/skills/harvest/SKILL.md"; then
  ok "builder keeps the map true, reviewer checks it, harvest records each story's feature"
else
  bad "builder keeps the map true, reviewer checks it, harvest records each story's feature" "missing"
fi

summary
