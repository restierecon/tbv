#!/bin/bash
# shellcheck source=tests/live.sh
. "$(dirname "$0")/../../tests/live.sh"

contract=vault/ui/cart/contract.md
mkdir -p "$DEMO/vault/ui/cart"
printf '# Cart\nA shopper sees their items and a total.\n' > "$DEMO/$contract"
printf '<p>cart</p>\n' > "$DEMO/vault/ui/cart/prototype.html"
git -C "$DEMO" add -A && git -C "$DEMO" commit -q -m "ui contract"

approve_in() {
  local host="$1" tool="$2" event="$3" code out
  out=$(run_hook_in "$host" "$tool" "$event" /approve-chat.sh "$(jq -cn --arg e "$event" --arg p "tbv approve $contract" '{hook_event_name: $e, prompt: $p, generation_id: "g1"}')")
  code=$(sed -n "s#.*tbv approve $contract \([0-9A-Za-z-]*\).*#\1#p" <<<"$out" | head -1)
  [ -n "$code" ] || { echo "$out"; return 1; }
  out=$(run_hook_in "$host" "$tool" "$event" /approve-chat.sh "$(jq -cn --arg e "$event" --arg p "tbv approve $contract $code" '{hook_event_name: $e, prompt: $p, generation_id: "g2"}')")
  in_demo "$TBV/ui-approval.sh" check "$contract" >/dev/null 2>&1 || { echo "$out"; return 1; }
}

check "Claude Code: tbv approve in chat shows the brief and code, and the code records the approval" approve_in claude claude UserPromptSubmit
rm -f "$DEMO/.git/tbv/approvals.jsonl"
check "Copilot: the same approval flow through its prompt hook" approve_in Code copilot UserPromptSubmit
rm -f "$DEMO/.git/tbv/approvals.jsonl"
check "Cursor: the same approval flow through beforeSubmitPrompt" approve_in Cursor cursor beforeSubmitPrompt
echo '<p>changed</p>' > "$DEMO/vault/ui/cart/prototype.html"
unapproved() { ! in_demo "$TBV/ui-approval.sh" check "$contract" >/dev/null 2>&1; }
check "an approved UI contract stops passing once its folder changes" unapproved
finish
