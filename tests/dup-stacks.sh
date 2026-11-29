#!/bin/bash

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GATE="$ROOT/scripts/gate.sh"
ADAPTER="$ROOT/scripts/dup-report.py"
FIXTURE="$ROOT/tests/fixtures/dup/python"
PY="${PYTHON:-python3}"
command -v "$PY" >/dev/null 2>&1 || PY=python
JSCPD="${JSCPD:-npx --yes jscpd@4}"

pass=0
fail=0
ok()  { pass=$((pass + 1)); echo "  PASS  $1"; }
bad() { fail=$((fail + 1)); echo "  FAIL  $1 ($2)"; }

repo=$(mktemp -d)
(cd "$FIXTURE" && tar cf - --exclude=later .) | (cd "$repo" && tar xf -)
git -C "$repo" init -q -b main
git -C "$repo" config user.email test@test
git -C "$repo" config user.name test
mkdir -p "$repo/vault"
printf '.gate/\n' > "$repo/.gitignore"
printf '# Project\n## Gate\n- gate.dup: %s\n' \
  "rm -rf .gate/jscpd && $JSCPD --silent --gitignore --min-lines 5 --reporters json --output .gate/jscpd src >/dev/null && $PY \"$ADAPTER\" .gate/jscpd/jscpd-report.json" > "$repo/vault/project.md"
git -C "$repo" add -A
git -C "$repo" commit -q -m "sample project"

slice_with() {
  git -C "$repo" checkout -q main
  git -C "$repo" checkout -q -b "$1"
  cp "$FIXTURE/later/$2" "$repo/src/shop/invoice.py"
  git -C "$repo" add -A
  git -C "$repo" commit -q -m change
}

echo "== jscpd through the real gate =="
slice_with slice/copied invoice_copied.py
status=0; out=$(cd "$repo" && "$GATE" dup 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "^dup FAIL" \
   && echo "$out" | grep -qE "^  src/shop/(cart|invoice)\.py:[0-9]+-[0-9]+ ~ src/shop/(cart|invoice)\.py:[0-9]+-[0-9]+ \(1\.00\)" \
   && echo "$out" | grep -q "^GATE: FAIL (dup)"; then
  ok "a slice that pastes a copy of existing code fails the gate, both copies named"
else
  bad "a slice that pastes a copy of existing code fails the gate, both copies named" "exit $status: $out"
fi

slice_with slice/reused invoice_reused.py
status=0; out=$(cd "$repo" && "$GATE" dup 2>&1) || status=$?
if [ "$status" -eq 0 ] && echo "$out" | grep -q "^dup PASS"; then
  ok "a slice that calls the existing code passes the gate"
else
  bad "a slice that calls the existing code passes the gate" "exit $status: $out"
fi

rm -rf "$repo"
echo ""
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
