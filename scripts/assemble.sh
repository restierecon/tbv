#!/bin/bash
set -e

REPO="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:?usage: assemble.sh <dir>}"

mkdir -p "$OUT"/{agents,scripts,skills,context-firewall}
cp "$REPO/features/protocol/PROTOCOL.md" "$REPO/features/protocol/workflow.json" "$REPO/features/install/settings.json" "$OUT/"
cp "$REPO"/features/*/agents/*.md "$OUT/agents/"
for dir in "$REPO"/features/*/scripts "$REPO"/features/*/skills; do
  cp -R "$dir/." "$OUT/$(basename "$dir")/"
done
cp -R "$REPO"/features/context-firewall/{firewall,tbv.py,tbv.ps1,README.md} "$OUT/context-firewall/"
find "$OUT" -name __pycache__ -prune -exec rm -rf {} +
chmod +x "$OUT"/scripts/*.sh "$OUT"/scripts/*.py "$OUT"/scripts/tbv
