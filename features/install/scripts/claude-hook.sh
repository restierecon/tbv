#!/bin/bash
# shellcheck source=/dev/null
. "$(dirname "$0")/jq-text.sh"

input=$(cat)
if printf '%s' "$input" | jq -e 'has("cursor_version")' >/dev/null 2>&1 \
   && jq -e '[.hooks[][].command] | any(contains(".tbv/scripts/"))' "$HOME/.cursor/hooks.json" >/dev/null 2>&1; then
  exit 0
fi
script="$(dirname "$0")/$1"
shift
printf '%s' "$input" | "$script" "$@"
