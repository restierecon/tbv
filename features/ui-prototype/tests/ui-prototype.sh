#!/bin/bash

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=tests/lib.sh
. "$HERE/../../../tests/lib.sh"

ui_check() { (cd "$urepo" && "$UI_CHECK" check "${1:-vault/ui/notes/contract.md}" 2>&1); }

echo "== ui-approval.sh / tbv approve — human-only UI approval =="
urepo=$(make_repo)
mkdir -p "$urepo/vault/ui/notes"
printf '# Notes\n' > "$urepo/vault/ui/notes/contract.md"
echo '<p>proto</p>' > "$urepo/vault/ui/notes/prototype.html"
status=0; out=$(ui_check) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "never approved"; then ok "an unapproved contract is NOT APPROVED"; else bad "an unapproved contract is NOT APPROVED" "exit $status: $out"; fi
approve_ui_in "$urepo" vault/ui/notes/contract.md
status=0; out=$(ui_check) || status=$?
if [ "$status" -eq 0 ] && echo "$out" | grep -q "^UI: APPROVED vault/ui/notes/contract.md hash=.* by human@test"; then ok "a human approval of the current folder is APPROVED"; else bad "a human approval of the current folder is APPROVED" "exit $status: $out"; fi
mkdir -p "$urepo/vault/ui/notes/shots" && echo png > "$urepo/vault/ui/notes/shots/empty-375.png"
status=0; out=$(ui_check) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "changed since"; then ok "adding a file to the folder after approval invalidates it"; else bad "adding a file to the folder after approval invalidates it" "exit $status: $out"; fi
rm -rf "$urepo/vault/ui/notes/shots"
status=0; ui_check >/dev/null || status=$?
if [ "$status" -eq 0 ]; then ok "restoring the approved folder restores the approval"; else bad "restoring the approved folder restores the approval" "exit $status"; fi
approve_ui_in "$urepo" vault/ui/notes/contract.md deny 2026-10-04T11:00:00Z
status=0; out=$(ui_check) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "last decision was 'deny'"; then ok "a later denial overrides an earlier approval"; else bad "a later denial overrides an earlier approval" "exit $status: $out"; fi
status=0; out=$(ui_check src/ui.md) || status=$?
if [ "$status" -eq 2 ] && echo "$out" | grep -q "must be vault/ui/<feature-slug>/contract.md"; then ok "a contract path outside vault/ui fails closed"; else bad "a contract path outside vault/ui fails closed" "exit $status: $out"; fi
lines_before=$(wc -l < "$urepo/.git/tbv/approvals.jsonl")
status=0; out=$(cd "$urepo" && CLAUDECODE=1 "$APPROVE_UI" vault/ui/notes/contract.md 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "agent's shell"; then ok "tbv approve refuses inside an agent's shell"; else bad "tbv approve refuses inside an agent's shell" "exit $status: $out"; fi
status=0; out=$(cd "$urepo" && env -u CLAUDECODE TBV_AGENT=1 "$APPROVE_UI" vault/ui/notes/contract.md 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "TBV_AGENT is set"; then ok "tbv approve refuses when TBV_AGENT marks a bring-your-own agent's shell"; else bad "tbv approve refuses when TBV_AGENT marks a bring-your-own agent's shell" "exit $status: $out"; fi
status=0; out=$(cd "$urepo" && echo y | env -u CLAUDECODE "$APPROVE_UI" vault/ui/notes/contract.md 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -qE "$refusal_ok" && [ "$(wc -l < "$urepo/.git/tbv/approvals.jsonl")" -eq "$lines_before" ]; then
  ok "tbv approve refuses piped input and writes nothing"
else
  bad "tbv approve refuses piped input and writes nothing" "exit $status: $out"
fi
rm -rf "$urepo"


summary
