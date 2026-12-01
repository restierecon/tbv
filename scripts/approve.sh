#!/bin/bash
# shellcheck disable=SC2034,SC2154
# shellcheck source=/dev/null
[ -f "$(dirname "$0")/jq-text.sh" ] && . "$(dirname "$0")/jq-text.sh"

usage() {
  echo "usage: tbv approve [<slice-id> | vault/ui/<feature-slug>/contract.md]" >&2
  echo "  no argument: walks through everything waiting on a human (authorizations, merges, downgrades, UI designs)" >&2
  echo "  <slice-id>:  that slice's pending approvals, including ones denied before" >&2
  echo "  <contract>:  that UI design, exactly as its folder is now" >&2
  echo "  each item shows a change brief (and for a merge, the full diff), then asks" >&2
  echo "  y (approve), n (reject, recorded), d (show the diff again), s or Enter (skip), q (quit)" >&2
  exit 2
}
refuse() { echo "tbv approve: $1" >&2; exit 1; }

case "${1:-}" in -h|--help) usage ;; esac
[ $# -le 1 ] || usage

under_agent() {
  local pid="$PPID" n=0 comm args
  while [ "${pid:-0}" -gt 1 ] && [ "$n" -lt 64 ]; do
    comm=$(ps -o comm= -p "$pid" 2>/dev/null) || return 1
    args=$(ps -o args= -p "$pid" 2>/dev/null)
    case "${comm##*/}" in claude|claude.exe|copilot|copilot.exe|cursor-agent|cursor-agent.exe) return 0 ;; esac
    case "$args" in *@anthropic-ai/claude-code*|*/claude-code/cli.js*|*@github/copilot*|*cursor-agent*) return 0 ;; esac
    pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ') || return 1
    n=$((n + 1))
  done
  return 1
}

for marker in CLAUDECODE CURSOR_AGENT COPILOT_AGENT TBV_AGENT; do
  [ -z "${!marker:-}" ] || refuse "refusing inside an agent's shell ($marker is set). Approval is a human decision: run this yourself in your own terminal."
done
under_agent && refuse "refusing inside an agent's shell (a Claude Code, Copilot CLI or Cursor agent process started this one). Approval is a human decision: run this yourself in your own terminal."
{ [ -t 0 ] && [ -t 1 ]; } || refuse "needs an interactive terminal. Run it yourself, outside any agent: approval is a human decision."
{ : </dev/tty; } 2>/dev/null || refuse "cannot open /dev/tty. Run it yourself in an interactive terminal."

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=/dev/null
. "$here/approve-lib.sh" || refuse "approve-lib.sh is missing next to this script; re-run install.sh"
approve_setup
offered=0 approved=0 denied=0 diff_range="" diff_id="" diff_patch=""

ask() {
  local answer keys="y/n/s/q"
  [ -z "$diff_range" ] || keys="y/n/d/s/q"
  offered=$((offered + 1))
  while :; do
    printf '\n%s [%s] ' "$1" "$keys" >/dev/tty
    IFS= read -r answer </dev/tty || { echo; echo "no answer read; stopping"; exit 1; }
    case "$(printf '%s' "$answer" | tr '[:upper:]' '[:lower:]')" in
      y|yes|approve) decision=approve; approved=$((approved + 1)); return 0 ;;
      n|no|reject) decision=deny; denied=$((denied + 1)); return 0 ;;
      d|diff) [ -z "$diff_range" ] || show_diff ;;
      ''|s|skip) decision=skip; return 0 ;;
      q|quit) finish ;;
    esac
  done
}

finish() {
  echo
  if [ "$offered" -eq 0 ]; then
    echo "Nothing is waiting on you."
  else
    echo "done: $approved approved, $denied denied, $((offered - approved - denied)) skipped. Decisions are in $ledger"
  fi
  [ "$denied" -eq 0 ] || exit 1
  exit 0
}

show_diff() {
  echo "--- diff of slice/$diff_id against $base (patch_id $diff_patch) ---"
  git -C "$root" diff --stat "$diff_range" -- . ':(exclude)vault' | cat
  git -C "$root" -c core.pager="${TBV_DIFF_PAGER:-less -RFX}" diff --color=auto "$diff_range" -- . ':(exclude)vault'
}

offer_risk() {
  local id="$1" kind="$2" question="$3" patch="${4:-}"
  printf '\n=== %s ===\n' "$id · $kind"
  brief "$id"
  printf '%s\n' "$assessment_text"
  [ -z "${5:-}" ] || printf '%s\n' "$5"
  if [ "$kind" = merge ]; then
    diff_id="$id" diff_range="$base...slice/$id" diff_patch="$patch"
    show_diff
    [ -z "${6:-}" ] || printf '%s\n' "$6"
  fi
  ask "$question"
  diff_range=""
  [ "$decision" = skip ] && return 0
  if [ "$kind" = merge ] && [ "$(patch_of "$id")" != "$patch" ]; then
    [ "$decision" = approve ] && approved=$((approved - 1))
    [ "$decision" = deny ] && denied=$((denied - 1))
    echo "slice/$id changed while you were reviewing it; nothing recorded. Run tbv approve $id again to see the new diff."
    return 0
  fi
  record "$(risk_entry "$id" "$kind" "$decision" "$patch")"
  echo "recorded: $kind $decision for $id (class $class, hash $hash${patch:+, patch_id $patch})"
}

slice_items() {
  local id="$1" kinds kind patch note
  assessment "$id" || return 0
  kinds=$(pending_kinds "$id")
  while IFS=$'\t' read -r kind patch note; do
    case "$kind" in
      authorize) offer_risk "$id" authorize "Authorize $id ($class, score $score) to start building?" ;;
      downgrade) offer_risk "$id" downgrade "Accept the lower class for $id? Its controls drop to $class." "" "$note" ;;
      merge) offer_risk "$id" merge "Approve merging slice/$id into $base? (y approve, n reject, d show the diff again)" "$patch" "" "--- controls ---
$(controls_of "$id")" ;;
    esac
  done <<<"$kinds"
}

ui_item() {
  local contract="$1" uhash slug
  uhash=$(ui_pending "$contract") || return 0
  slug=$(basename "$(dirname "$contract")")
  printf '\n=== UI %s (hash %s) ===\n' "$slug" "$uhash"
  ui_summary "$contract"
  ask "Approve the UI design $slug exactly as it is now?"
  [ "$decision" = skip ] && return 0
  record "$(ui_entry "$contract" "$decision" "$uhash")"
  echo "recorded: ui $decision for $contract (hash $uhash)"
}

target="${1:-}"
[ -n "$target" ] && explicit=1

case "$target" in
  vault/ui/*/contract.md) ui_item "$target" ;;
  vault/*|*/*) usage ;;
  '')
    ids=()
    while IFS= read -r id; do ids+=("$id"); done < <(slice_ids)
    for id in "${ids[@]}"; do slice_items "$id" </dev/null; done
    while IFS= read -r c; do ui_item "$c"; done < <(ui_contracts) ;;
  *)
    slice_known "$target" || refuse "slice $target is not in vault/task-tree.json"
    slice_items "$target"
    [ "$offered" -gt 0 ] || { echo "Nothing about $target is waiting on you."; exit 0; } ;;
esac
finish
