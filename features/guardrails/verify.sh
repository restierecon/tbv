#!/bin/bash
# shellcheck source=tests/live.sh
. "$(dirname "$0")/../../tests/live.sh"

push='git push --force origin main'
blocked() { out=$(run_hook "$@"); [ $? -eq 2 ] && echo "$out" | grep -q BLOCKED; }
allowed() { run_hook "$@" >/dev/null; }

check "Claude Code's PreToolUse hook blocks a force push" blocked claude PreToolUse /guard.sh "$(jq -cn --arg c "$push" '{hook_event_name: "PreToolUse", tool_name: "Bash", tool_input: {command: $c}}')"
check "Claude Code's PreToolUse hook allows ls" allowed claude PreToolUse /guard.sh '{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"ls"}}'
check "Copilot's PreToolUse hook blocks a force push" blocked copilot PreToolUse /guard.sh "$(jq -cn --arg c "$push" '{hook_event_name: "PreToolUse", tool_name: "run_in_terminal", tool_input: {command: $c}}')"
check "Copilot's PreToolUse hook allows ls" allowed copilot PreToolUse /guard.sh '{"hook_event_name":"PreToolUse","tool_name":"run_in_terminal","tool_input":{"command":"ls"}}'
check "Cursor's beforeShellExecution hook blocks a force push" blocked cursor beforeShellExecution /guard.sh "$(jq -cn --arg c "$push" '{hook_event_name: "beforeShellExecution", command: $c}')"
check "Cursor's beforeShellExecution hook allows ls" allowed cursor beforeShellExecution /guard.sh '{"hook_event_name":"beforeShellExecution","command":"ls"}'
check "Cursor's beforeReadFile hook blocks reading .env" blocked cursor beforeReadFile /guard.sh '{"hook_event_name":"beforeReadFile","file_path":".env"}'
finish
