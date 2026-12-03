#!/bin/bash

REPO="$(cd "$(dirname "$0")/.." && pwd)"
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
"$REPO/scripts/assemble.sh" "$build"
cd "$REPO" && "$build/scripts/verify-features.sh" "$@"
