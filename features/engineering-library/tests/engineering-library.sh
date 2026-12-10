#!/bin/bash

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=tests/lib.sh
. "$HERE/../../../tests/lib.sh"

echo "== validate-manifests.sh — imported skills carry their LICENSE =="
vm=$(mktemp -d)
mkdir -p "$vm/scripts"
cp -R "$ROOT/agents" "$ROOT/skills" "$ROOT/PROTOCOL.md" "$ROOT/settings.json" "$vm/"
cp "$ROOT/scripts/validate-manifests.sh" "$vm/scripts/"
status=0; "$vm/scripts/validate-manifests.sh" >/dev/null 2>&1 || status=$?
if [ "$status" -eq 0 ]; then ok "repo manifests pass"; else bad "repo manifests pass" "exit $status"; fi
mkdir -p "$vm/skills/imported"
printf -- '---\nname: imported\ndescription: fixture\n---\nSource: pstack (MIT)\n' > "$vm/skills/imported/SKILL.md"
status=0; "$vm/scripts/validate-manifests.sh" >/dev/null 2>&1 || status=$?
if [ "$status" -ne 0 ]; then ok "pstack skill without LICENSE fails"; else bad "pstack skill without LICENSE fails" "exit 0, expected nonzero"; fi
echo "MIT" > "$vm/skills/imported/LICENSE"
status=0; "$vm/scripts/validate-manifests.sh" >/dev/null 2>&1 || status=$?
if [ "$status" -eq 0 ]; then ok "pstack skill with LICENSE passes"; else bad "pstack skill with LICENSE passes" "exit $status"; fi
rm -rf "$vm"

echo "== principles skill — index, references, LICENSE, checklist lines =="
if grep -q 'Copyright (c) 2026 Lauren Tan' "$PR/LICENSE" 2>/dev/null; then ok "principles ships pstack MIT LICENSE"; else bad "principles ships pstack MIT LICENSE" "missing"; fi
idx=$(grep -oE '\(references/[a-z-]+\.md\)' "$PR/SKILL.md" 2>/dev/null | tr -d '()')
missing=""; for r in $idx; do [ -f "$PR/$r" ] || missing="$missing $r"; done
if [ -n "$idx" ] && [ -z "$missing" ]; then ok "every principles index entry resolves"; else bad "every principles index entry resolves" "missing:${missing:- empty index}"; fi
refs=$(find "$PR/references" -name '*.md' 2>/dev/null | wc -l | tr -d ' ')
if [ "$refs" -eq "$(echo "$idx" | grep -c .)" ]; then ok "no unindexed principle references"; else bad "no unindexed principle references" "refs=$refs"; fi
if [ "$refs" -gt 0 ] && ! grep -lE '^(name|description):' "$PR"/references/*.md >/dev/null 2>&1; then ok "principle references carry no frontmatter"; else bad "principle references carry no frontmatter" "found or none"; fi
if grep -qE '\]\(\.\./|SKILL\.md\)' "$PR"/references/*.md 2>/dev/null; then bad "principle references have no pstack-relative links" "found"; else ok "principle references have no pstack-relative links"; fi
for p in prove-it-works test-behavior-not-implementation; do
  if grep -q "principles/$p" "$ROOT/agents/builder.md"; then ok "builder checklist cites $p"; else bad "builder checklist cites $p" "missing"; fi
done
for p in prove-it-works test-behavior-not-implementation subtract-before-you-add; do
  if grep -q "principles/$p" "$ROOT/agents/reviewer.md"; then ok "reviewer checklist cites $p"; else bad "reviewer checklist cites $p" "missing"; fi
done
if grep -q 'Tests target behavior, not implementation details' "$ROOT/agents/reviewer.md"; then bad "reviewer test-behavior line replaced, not duplicated" "old line still there"; else ok "reviewer test-behavior line replaced, not duplicated"; fi


echo "== apple-hig skill — named, linked to the HIG, wired into the loop =="
AH="$ROOT/skills/apple-hig/SKILL.md"
if grep -q '^name: apple-hig$' "$AH" 2>/dev/null; then ok "apple-hig skill exists under its own name"; else bad "apple-hig skill exists under its own name" "missing or misnamed"; fi
links=$(grep -oE 'https://developer\.apple\.com/design/human-interface-guidelines[^)]*' "$AH" 2>/dev/null | sort -u | wc -l | tr -d ' ')
if [ "$links" -ge 20 ]; then ok "apple-hig links its rules to HIG pages"; else bad "apple-hig links its rules to HIG pages" "$links links"; fi
missing=""
for f in agents/builder.md agents/reviewer.md skills/ui-prototype/SKILL.md skills/brief-contract/SKILL.md skills/frontend-ui-engineering/SKILL.md workflow.json; do
  grep -q 'apple-hig' "$ROOT/$f" || missing="$missing $f"
done
if [ -z "$missing" ]; then ok "builder, reviewer, ui-prototype, brief-contract and frontend-ui-engineering point Apple UI at apple-hig"; else bad "builder, reviewer, ui-prototype, brief-contract and frontend-ui-engineering point Apple UI at apple-hig" "missing:$missing"; fi

summary
