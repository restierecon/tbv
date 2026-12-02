#!/bin/bash

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=tests/lib.sh
. "$HERE/../../../tests/lib.sh"

echo "== gate.sh — mutation step =="
repo=$(make_gate_repo '')
mkdir -p "$repo/src"
printf 'def a():\n    return 1\n\n\ndef b():\n    return 2\n' > "$repo/app.py"
printf 'def m():\n    return 4\n' > "$repo/src/mod.py"
git -C "$repo" add -A && git -C "$repo" commit -q -m "base code"
git -C "$repo" checkout -q -b slice/S001
printf 'def a():\n    return 10\n\n\ndef b():\n    return 2\n' > "$repo/app.py"
printf 'def m():\n    return 40\n' > "$repo/src/mod.py"
git -C "$repo" commit -q -am "feat: touch a and m"
mutation_gate 'app.py:2 killed 10 -> 11\napp.py:6 survived 2 -> 3\nsrc/mod.py:2 timeout 40 -> 0\n'
if [ "$status" -eq 0 ] && echo "$out" | grep -q "^mutation PASS.*score 100% on 2 touched mutants (min 80%)"; then
  ok "mutation ignores survivors on lines the diff does not touch"
else
  bad "mutation ignores survivors on lines the diff does not touch" "exit $status: $out"
fi
mutation_gate 'app.py:2 killed a\napp.py:2 survived b\n'
if [ "$status" -eq 1 ] && echo "$out" | grep -q "^mutation FAIL.*score 50% on 2 touched mutants, under gate.mutation.min (80%)" \
   && echo "$out" | grep -q "^  survived: app.py:2 survived b" && echo "$out" | grep -q "^STEPS: FAIL (mutation)"; then
  ok "mutation fails a touched score under the min and lists each survivor"
else
  bad "mutation fails a touched score under the min and lists each survivor" "exit $status: $out"
fi
mutation_gate 'app.py:2 killed a\napp.py:2 killed b\napp.py:2 killed c\napp.py:2 killed d\napp.py:2 no-coverage e\n'
if [ "$status" -eq 0 ] && echo "$out" | grep -q "score 80%" && echo "$out" | grep -q "^  survived: app.py:2 no-coverage e"; then
  ok "mutation passes a score equal to the min, still listing its survivors"
else
  bad "mutation passes a score equal to the min, still listing its survivors" "exit $status: $out"
fi
mutation_gate 'app.py:2 killed a\napp.py:2 survived b\n' '- gate.mutation.min: 50'
if [ "$status" -eq 0 ]; then ok "mutation honors gate.mutation.min"; else bad "mutation honors gate.mutation.min" "exit $status: $out"; fi
mutation_gate 'src\\mod.py:2 survived m\r\n'
if [ "$status" -eq 1 ] && echo "$out" | grep -q "score 0% on 1 touched"; then
  ok "mutation reads CRLF output with backslash paths, as Windows tools print them"
else
  bad "mutation reads CRLF output with backslash paths, as Windows tools print them" "exit $status: $out"
fi
for bad_min in lots 101 -5; do
  rm -f "$repo/.gate/mutation.log"
  mutation_gate 'app.py:2 killed a\n' "- gate.mutation.min: $bad_min"
  if [ "$status" -eq 1 ] && echo "$out" | grep -q "gate.mutation.min must be a whole percent" && [ ! -f "$repo/.gate/mutation.log" ]; then
    ok "gate.mutation.min '$bad_min' fails before the command runs"
  else
    bad "gate.mutation.min '$bad_min' fails before the command runs" "exit $status: $out"
  fi
done
mutation_gate 'all good\n'
if [ "$status" -eq 1 ] && echo "$out" | grep -q "^mutation FAIL.*printed no"; then
  ok "mutation fails output it can't parse instead of passing on nothing"
else
  bad "mutation fails output it can't parse instead of passing on nothing" "exit $status: $out"
fi
mutation_gate 'no-mutants\n'
if [ "$status" -eq 0 ] && echo "$out" | grep -q "^mutation PASS.*touches no mutated line"; then
  ok "mutation passes a report that says it generated no mutants"
else
  bad "mutation passes a report that says it generated no mutants" "exit $status: $out"
fi
mutation_gate 'lib.py:1 survived x\n'
if [ "$status" -eq 0 ] && echo "$out" | grep -q "touches no mutated line"; then
  ok "mutation passes when no mutant sits on a touched line"
else
  bad "mutation passes when no mutant sits on a touched line" "exit $status: $out"
fi
# shellcheck disable=SC2016
printf '# Project\n## Gate\n- gate.test: echo ok\n- gate.mutation: cat "$GATE_MUTATION_FILES" > vault/seen.txt; echo no-mutants\n' > "$repo/vault/project.md"
status=0; out=$(cd "$repo" && "$GATE" mutation 2>&1) || status=$?
if [ "$status" -eq 0 ] && [ "$(cat "$repo/vault/seen.txt")" = "$(printf 'app.py\nsrc/mod.py')" ]; then
  ok "mutation hands its command the touched files, so the tool mutates only those"
else
  bad "mutation hands its command the touched files, so the tool mutates only those" "exit $status: $out / $(cat "$repo/vault/seen.txt" 2>/dev/null)"
fi
printf '# Project\n## Gate\n- gate.test: echo ok\n- gate.mutation: exit 3\n' > "$repo/vault/project.md"
status=0; out=$(cd "$repo" && "$GATE" mutation 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "^mutation FAIL (exit 3"; then ok "mutation fails when its command fails"; else bad "mutation fails when its command fails" "exit $status: $out"; fi
printf '# Project\n## Gate\n- gate.test: false\n- gate.mutation: cat vault/mut.txt\n' > "$repo/vault/project.md"
printf 'app.py:2 survived a\n' > "$repo/vault/mut.txt"
status=0; out=$(cd "$repo" && "$GATE" test mutation 2>&1) || status=$?
if echo "$out" | grep -q "^mutation SKIP (test failed" && echo "$out" | grep -q "^STEPS: FAIL (test) — only test mutation, not a gate verdict"; then
  ok "mutation skips after a failed test step"
else
  bad "mutation skips after a failed test step" "exit $status: $out"
fi
printf '# Project\n## Gate\n- gate.test: echo ok\n' > "$repo/vault/project.md"
out=$(cd "$repo" && "$GATE" mutation 2>&1)
if echo "$out" | grep -q "^mutation SKIP (no gate.mutation"; then ok "mutation skips without a gate.mutation line"; else bad "mutation skips without a gate.mutation line" "$out"; fi
mutation_gate 'app.py:2 killed a\n'
out=$(cd "$repo" && GATE_BASE=trunk "$GATE" mutation 2>&1)
if echo "$out" | grep -q "^mutation SKIP (no trunk branch"; then ok "mutation skips when the base branch is missing"; else bad "mutation skips when the base branch is missing" "$out"; fi
mutation_gate 'app.py:2 killed a\n' '' all
if [ "$status" -eq 0 ] && echo "$out" | grep -q "^mutation PASS" \
   && [ "$(echo "$out" | grep -n '^mutation' | cut -d: -f1)" -gt "$(echo "$out" | grep -n '^test' | cut -d: -f1)" ]; then
  ok "a full gate runs mutation after test"
else
  bad "a full gate runs mutation after test" "exit $status: $out"
fi
rm -rf "$repo"


summary
