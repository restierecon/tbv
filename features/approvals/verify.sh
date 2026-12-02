#!/bin/bash
# shellcheck source=tests/live.sh
. "$(dirname "$0")/../../tests/live.sh"

contract=vault/ui/cart/contract.md
mkdir -p "$DEMO/vault/ui/cart"
printf '# Cart\nA shopper sees their items and a total.\n' > "$DEMO/$contract"
printf '<p>cart</p>\n' > "$DEMO/vault/ui/cart/prototype.html"
git -C "$DEMO" add -A && git -C "$DEMO" commit -q -m "ui contract"

payload() {
  local extra='{}'
  case "$1" in
    copilot) extra='{"timestamp": "2026-12-02T10:00:00Z"}' ;;
    cursor) extra='{"cursor_version": "1.7.0"}' ;;
  esac
  jq -cn --arg e "$2" --arg p "$3" --arg g "live-$$-$RANDOM" --argjson x "$extra" '{hook_event_name: $e, prompt: $p, generation_id: $g} + $x'
}

approve_in() {
  local host="$1" tool="$2" event="$3" code out
  out=$(run_hook_in "$host" "$tool" "$event" approve-chat.sh "$(payload "$tool" "$event" "tbv approve $contract")")
  code=$(sed -n "s#.*tbv approve $contract \([0-9A-Za-z-]*\).*#\1#p" <<<"$out" | head -1)
  [ -n "$code" ] || { echo "$out"; return 1; }
  out=$(run_hook_in "$host" "$tool" "$event" approve-chat.sh "$(payload "$tool" "$event" "tbv approve $contract $code")")
  in_demo "$TBV/ui-approval.sh" check "$contract" >/dev/null 2>&1 || { echo "$out"; return 1; }
}

check "Claude Code: tbv approve in chat shows the brief and code, and the code records the approval" approve_in claude claude UserPromptSubmit
rm -f "$DEMO/.git/tbv/approvals.jsonl"
if ps -o comm= -p $$ >/dev/null 2>&1; then
  check "Copilot: the same approval flow through its prompt hook" approve_in Code copilot UserPromptSubmit
  rm -f "$DEMO/.git/tbv/approvals.jsonl"
  check "Cursor: the same approval flow through beforeSubmitPrompt" approve_in Cursor cursor beforeSubmitPrompt
else
  sent_to_terminal() { run_hook_in "$1" "$2" "$3" approve-chat.sh "$(payload "$2" "$3" "tbv approve $contract")" | grep -q "in your own terminal instead"; }
  check "Copilot: with no ps -o (Git Bash) chat approval points to the terminal" sent_to_terminal Code copilot UserPromptSubmit
  check "Cursor: with no ps -o (Git Bash) chat approval points to the terminal" sent_to_terminal Cursor cursor beforeSubmitPrompt
fi
refused() { run_hook_in Code cursor beforeSubmitPrompt approve-chat.sh "$(payload cursor beforeSubmitPrompt "tbv approve $contract")" | grep -q "works only where the message is surely yours"; }
check "a Cursor prompt that no Cursor window sent is refused" refused
echo '<p>changed</p>' > "$DEMO/vault/ui/cart/prototype.html"
unapproved() { ! in_demo "$TBV/ui-approval.sh" check "$contract" >/dev/null 2>&1; }
check "an approved UI contract stops passing once its folder changes" unapproved
finish
