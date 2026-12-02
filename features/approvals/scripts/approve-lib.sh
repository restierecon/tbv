#!/bin/bash
# shellcheck disable=SC2034,SC2154

approve_setup() {
  command -v jq >/dev/null 2>&1 || refuse "jq is required (brew install jq · winget install jqlang.jq · apt install jq)"
  common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || refuse "not inside a git repo"
  root=$(dirname "$common")
  ledger="$common/tbv/approvals.jsonl"
  base="${GATE_BASE:-main}"
  tree="$root/vault/task-tree.json"
  approver=$(git -C "$root" config user.email 2>/dev/null)
  explicit=0
}

record() {
  mkdir -p "$(dirname "$ledger")" || refuse "cannot create $(dirname "$ledger")"
  jq -cn --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --argjson entry "$1" \
    --arg approver "${approver:-unknown}" --arg user "${USER:-$(id -un 2>/dev/null)}" \
    '{ts: $ts} + $entry + {approver: $approver, user: $user}' >> "$ledger" || refuse "could not write $ledger"
  "$here/vault-guard.sh" --human-snapshot </dev/null >/dev/null 2>&1
}

last_decision() {
  [ -f "$ledger" ] || return 0
  jq -Rc --argjson m "$1" 'fromjson? | select(type == "object") | select(. as $e | $m | to_entries | all(.value == $e[.key]))' "$ledger" \
    | jq -rs 'sort_by(.ts // "") | last | .decision // ""'
}

previously_denied() {
  [ "$explicit" = 1 ] && return 1
  [ "$(last_decision "$1")" = deny ]
}

assessment() {
  local id="$1" show head_line
  if ! show=$("$here/risk-gate.sh" show "$id" 2>&1); then
    [ "$explicit" = 0 ] || echo "the risk gate can't show $id: $(printf '%s\n' "$show" | head -1)" >&2
    return 1
  fi
  head_line=$(printf '%s\n' "$show" | sed -n 's/^RISK: [^ ]* \(class=.*\)/\1/p' | head -1)
  class=$(printf '%s\n' "$head_line" | sed -n 's/.*class=\([a-z]*\).*/\1/p')
  score=$(printf '%s\n' "$head_line" | sed -n 's/.*score=\([0-9]*\).*/\1/p')
  hash=$(printf '%s\n' "$head_line" | sed -n 's/.*hash=\([0-9a-f]*\).*/\1/p')
  { [ -n "$class" ] && [ -n "$score" ] && [ -n "$hash" ]; } || { echo "could not read the assessment of $id" >&2; return 1; }
  assessment_text="$show"
}

brief() {
  jq -r --arg id "$1" '.slices[]? | select(.id == $id)
    | "--- change brief ---",
      "\(.id): \(.title // "(no title)")",
      (if .so_that then "so that: \(.so_that)" else empty end),
      (if .risk.scope.change then "change: \(.risk.scope.change)" else empty end),
      (if (.acceptance_criteria // []) | length > 0 then "acceptance:", ((.acceptance_criteria // [])[] | "  - \(.)") else empty end),
      (if (.risk.hazards // []) | length > 0 then "hazards: \(.risk.hazards | join(", "))" else empty end),
      (if .risk.rationale then "why this class: \(.risk.rationale)" else empty end)' "$tree" 2>/dev/null
}

title_of() {
  jq -r --arg id "$1" '[.slices[]? | select(.id == $id)][0].title // ""' "$tree" 2>/dev/null
}

patch_of() {
  git -C "$root" diff "$base...slice/$1" -- . ':(exclude)vault' | git patch-id --stable | cut -d' ' -f1
}

controls_of() {
  "$here/risk-gate.sh" check "$1" merge 2>&1 | grep -E '^(NOTE|CONTROLS|RISK):'
}

risk_entry() {
  jq -cn --arg slice "$1" --arg kind "$2" --arg decision "$3" --arg class "$class" --argjson score "$score" \
    --arg hash "$hash" --arg patch "${4:-}" \
    '{slice: $slice, kind: $kind, decision: $decision, class: $class, score: $score, hash: $hash}
     + (if $patch != "" then {patch_id: $patch} else {} end)'
}

risk_match() {
  jq -cn --arg s "$1" --arg k "$2" --arg h "$hash" --arg p "${3:-}" \
    '{slice: $s, kind: $k, hash: $h} + (if $p != "" then {patch_id: $p} else {} end)'
}

merge_ready() {
  local out="$1" line
  [ "$explicit" = 1 ] && return 0
  while IFS= read -r line; do
    case "$line" in
      ''|NOTE:*|CONTROLS:*|RISK:*|human-approval:*|deep-tests:*) ;;
      *) return 1 ;;
    esac
  done <<<"$out"
  return 0
}

pending_kinds() {
  local id="$1" out note patch
  out=$("$here/risk-gate.sh" check "$id" build 2>&1)
  if printf '%s\n' "$out" | grep -q '^authorization:'; then
    previously_denied "$(risk_match "$id" authorize)" || printf 'authorize\t-\t-\n'
  fi
  note=$(printf '%s\n' "$out" | grep -m1 "^NOTE: $id was reassessed down")
  if [ -n "$note" ]; then
    previously_denied "$(risk_match "$id" downgrade)" || printf 'downgrade\t-\t%s\n' "${note#NOTE: }"
  fi
  git -C "$root" rev-parse -q --verify "slice/$id^{commit}" >/dev/null || return 0
  out=$("$here/risk-gate.sh" check "$id" merge 2>&1)
  printf '%s\n' "$out" | grep -qE '^(human-approval|deep-tests):' || return 0
  merge_ready "$out" || return 0
  patch=$(patch_of "$id")
  [ -n "$patch" ] || return 0
  previously_denied "$(risk_match "$id" merge "$patch")" || printf 'merge\t%s\t-\n' "$patch"
}

ui_pending() {
  local contract="$1" uhash
  uhash=$("$here/ui-approval.sh" hash "$contract" 2>/dev/null) || return 1
  if [ "$explicit" = 0 ]; then
    "$here/ui-approval.sh" check "$contract" >/dev/null 2>&1 && return 1
    previously_denied "$(jq -cn --arg c "$contract" --arg h "$uhash" '{kind: "ui", contract: $c, hash: $h}')" && return 1
  fi
  printf '%s\n' "$uhash"
}

ui_entry() {
  jq -cn --arg c "$1" --arg d "$2" --arg h "$3" '{kind: "ui", contract: $c, decision: $d, hash: $h}'
}

ui_contracts() {
  local f
  for f in "$root"/vault/ui/*/contract.md; do
    [ -f "$f" ] && printf 'vault/ui/%s/contract.md\n' "$(basename "$(dirname "$f")")"
  done
}

ui_summary() {
  local contract="$1" dir
  dir="$root/$(dirname "$contract")"
  head -40 "$root/$contract"
  echo "--- files approved together ---"
  (cd "$dir" && find . -type f | LC_ALL=C sort | sed 's|^\./|  |')
  [ -f "$dir/prototype.html" ] && echo "open the prototype: $dir/prototype.html"
  return 0
}

slice_ids() {
  [ -f "$tree" ] || return 0
  jq -r '.slices[]? | select((.status // "") != "done") | .id // empty' "$tree" 2>/dev/null
}

slice_known() {
  [ -f "$tree" ] && jq -e --arg id "$1" '[.slices[]? | select(.id == $id)] | length > 0' "$tree" >/dev/null 2>&1
}
