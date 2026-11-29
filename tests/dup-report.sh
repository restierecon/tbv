#!/bin/bash

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ADAPTER="$ROOT/scripts/dup-report.py"
PY="${PYTHON:-python3}"
command -v "$PY" >/dev/null 2>&1 && "$PY" -c pass >/dev/null 2>&1 || PY=python

pass=0
fail=0
ok()  { pass=$((pass + 1)); echo "  PASS  $1"; }
bad() { fail=$((fail + 1)); echo "  FAIL  $1 ($2)"; }

work=$(mktemp -d)
cp -R "$ROOT/tests/fixtures/dup/." "$work/"
cd "$work" || exit 1
here=$(pwd)
win=$(printf '%s' "$here" | sed 's#/#\\\\\\\\#g')
for f in jscpd-report.json cpd.xml cpd7.xml; do
  sed -e "s#@WINROOT@#$win#g" -e "s#@ROOT@#$here#g" "$f" > "$f.tmp" && mv "$f.tmp" "$f"
done

report() { "$PY" "$ADAPTER" "$@" 2>&1 | tr -d '\r'; }
expect_lines() {
  local desc="$1" want="$2"; shift 2
  local got
  got=$(report "$@")
  if [ "$got" = "$want" ]; then ok "$desc"; else bad "$desc" "got: $got"; fi
}

expect_lines "jscpd JSON: each clone pair on one line, absolute and backslash paths made relative to the repo" \
'src/a.py:1-16 1.00 src/b.py:3-18
web/x.js:10-15 1.00 web/y.js:20-25' jscpd-report.json

expect_lines "jscpd JSON with no clones prints no-duplicates" 'no-duplicates' jscpd-empty.json

expect_lines "PMD CPD XML (PMD 6): end line from the lines count, a 3-way clone as two pairs off the first file" \
'src/main/java/shop/A.java:5-16 1.00 src/main/java/shop/B.java:40-51
src/main/java/shop/A.java:5-16 1.00 src/main/java/shop/C.java:7-18' cpd.xml

expect_lines "PMD CPD XML (PMD 7): namespaced, endline read, file summary elements skipped" \
'src/A.java:3-11 1.00 src/B.java:30-38' cpd7.xml

expect_lines "PMD CPD XML with no duplications prints no-duplicates" 'no-duplicates' cpd-empty.xml

echo 'hello' > junk.txt
status=0; out=$("$PY" "$ADAPTER" junk.txt 2>&1) || status=$?
if [ "$status" -ne 0 ] && echo "$out" | grep -q "can't tell the format"; then ok "an unknown report format is an error, not no-duplicates"; else bad "an unknown report format is an error, not no-duplicates" "$out"; fi

status=0; out=$("$PY" "$ADAPTER" 2>&1) || status=$?
if [ "$status" -eq 2 ] && echo "$out" | grep -q "^usage:"; then ok "no argument prints usage"; else bad "no argument prints usage" "$out"; fi

cd "$ROOT" || exit 1
rm -rf "$work"
echo ""
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
