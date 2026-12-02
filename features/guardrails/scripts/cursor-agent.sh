#!/bin/bash

input=$(cat)
pass() { printf '%s\n' "$input"; exit 0; }
event=$(printf '%s' "$input" | jq -r '.hook_event_name // ""' 2>/dev/null) || pass
root=$(printf '%s' "$input" | jq -r '.cwd // .workspace_roots[0]? // "."' 2>/dev/null)
common=$(git -C "${root:-.}" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || pass
dir="$common/skeletoncrew-vault-guard/agents"

if [ "$event" = subagentStart ]; then
  id=$(printf '%s' "$input" | jq -r '.subagent_id // ""' | tr -cd 'A-Za-z0-9_-')
  mkdir -p "$dir" && printf '%s' "$input" | jq -r '.subagent_type // ""' > "$dir/${id:-agent}"
  pass
fi

find "$dir" -type f -mmin +60 -delete 2>/dev/null
# shellcheck disable=SC2012
if [ "$event" = subagentStop ]; then
  agent=$(ls -tr "$dir" 2>/dev/null | head -1)
else
  agent=$(ls -t "$dir" 2>/dev/null | head -1)
fi
[ -n "$agent" ] || pass
type=$(cat "$dir/$agent")
if [ "$event" = subagentStop ]; then rm -f "$dir/$agent"; else touch "$dir/$agent"; fi
printf '%s' "$input" | jq -c --arg id "$agent" --arg t "$type" '. + {agent_id: $id, agent_type: $t}'
