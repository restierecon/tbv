#!/bin/bash
# shellcheck disable=SC2034,SC2154,SC2088
# shellcheck source=/dev/null
[ -f "$(dirname "$0")/jq-text.sh" ] && . "$(dirname "$0")/jq-text.sh"

input=$(cat)
case "$input" in *tbv*) ;; *) exit 0 ;; esac
command -v jq >/dev/null 2>&1 || exit 0
prompt=$(jq -r '.prompt // ""' <<<"$input" 2>/dev/null | tr -d '\r' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
read -ra words <<<"$prompt"
[ "${words[0]:-}" = tbv ] || exit 0
case "${words[1]:-}" in approve|reject) ;; *) exit 0 ;; esac
[ "${#words[@]}" -le 4 ] || exit 0
[ "$(printf '%s\n' "$prompt" | wc -l | tr -d ' ')" -le 1 ] || exit 0

dialect=claude
if jq -e 'has("cursor_version")' <<<"$input" >/dev/null 2>&1; then
  dialect=cursor
elif jq -e 'has("timestamp")' <<<"$input" >/dev/null 2>&1; then
  dialect=vscode
fi

once_per_prompt() {
  local gen dir
  gen=$(jq -r '.generation_id // ""' <<<"$input" 2>/dev/null)
  case "$gen" in ''|*[!A-Za-z0-9._-]*) return 0 ;; esac
  dir="${TMPDIR:-/tmp}/tbv-chat-$(id -u 2>/dev/null || echo u)"
  mkdir -p "$dir" 2>/dev/null || return 0
  find "$dir" -mindepth 1 -maxdepth 1 -mmin +1440 -exec rm -rf {} + 2>/dev/null
  mkdir "$dir/$gen" 2>/dev/null
}
if [ "$dialect" = cursor ]; then once_per_prompt || exit 0; fi

say() {
  case "$dialect" in
    cursor) jq -n --arg r "$1" '{continue: false, user_message: $r}' ;;
    vscode) jq -n --arg r "$1" '{continue: false, stopReason: $r, decision: "block", reason: $r}' ;;
    *) jq -n --arg r "$1" '{decision: "block", reason: $r}' ;;
  esac
  exit 0
}
refuse() { say "tbv approve: $1"; }

verb="${words[1]}" target="${words[2]:-}" code="${words[3]:-}"
terminal="~/.tbv/scripts/tbv approve${target:+ $target}"

host_kind() {
  local comm="${1##*/}" args="$2"
  case "$comm" in
    claude|claude.exe) echo claude; return ;;
    copilot|copilot.exe|cursor-agent|cursor-agent.exe|grok|grok.exe) echo cli; return ;;
  esac
  case "$args" in
    *@github/copilot*|*cursor-agent*|*@anthropic-ai/claude-code*|*/claude-code/cli.js*) echo cli; return ;;
  esac
  case "$comm" in
    Cursor|cursor|Cursor.exe|"Cursor Helper"*) echo cursor; return ;;
    Code|code|Code.exe|code-insiders|"Code - Insiders"*|"Code Helper"*|"Code - Insiders Helper"*) echo vscode; return ;;
  esac
  case "$args" in
    */Cursor.app/*) echo cursor; return ;;
    *"/Visual Studio Code.app/"*|*"/Visual Studio Code - Insiders.app/"*) echo vscode; return ;;
  esac
}

nearest_host() {
  local pid="$PPID" n=0 comm args kind
  while [ "${pid:-0}" -gt 1 ] && [ "$n" -lt 64 ]; do
    comm=$(ps -o comm= -p "$pid" 2>/dev/null) || return 1
    args=$(ps -o args= -p "$pid" 2>/dev/null)
    kind=$(host_kind "$comm" "$args")
    if [ -n "$kind" ]; then
      printf '%s\n%s\n' "$kind" "$args"
      return 0
    fi
    pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ') || return 1
    n=$((n + 1))
  done
  return 1
}

interactive_session() {
  local found kind args
  if [ "$dialect" = claude ]; then
    local allowed=" ${TBV_CHAT_ENTRYPOINTS:-cli claude-vscode} "
    case "$allowed" in *" ${CLAUDE_CODE_ENTRYPOINT:-none} "*) ;; *) return 1 ;; esac
    [ -z "${CLAUDE_CODE_REMOTE:-}" ] || return 1
  fi
  if ! ps -o comm= -p $$ >/dev/null 2>&1; then
    [ "$dialect" = claude ]
    return
  fi
  found=$(nearest_host) || return 1
  kind=$(printf '%s\n' "$found" | head -1)
  args=$(printf '%s\n' "$found" | sed 1d)
  case "$dialect" in
    cursor) [ "$kind" = cursor ] && [ -z "${CURSOR_CODE_REMOTE:-}" ]; return ;;
    vscode) [ "$kind" = vscode ]; return ;;
  esac
  [ "$kind" = claude ] || return 1
  case " $args " in *" -p "*|*" --print "*|*" --print="*|*" --output-format"*|*" --input-format"*|*" --sdk-url"*) return 1 ;; esac
  return 0
}

interactive_session || refuse "chat approval works only where the message is surely yours: an interactive Claude Code session (not claude -p, the SDK, CI or a remote session), or the chat of a local Cursor or VS Code window (not a CLI, a cloud agent or a remote window). Run $terminal in your own terminal instead."

cwd=$(jq -r '(.cwd // "") as $c | if $c == "" then (.workspace_roots[0]? // "") else $c end' <<<"$input" 2>/dev/null)
[ -n "$cwd" ] || cwd="${CURSOR_PROJECT_DIR:-}"
if [ -n "$cwd" ] && [ -d "$cwd" ]; then cd "$cwd" || exit 0; fi
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/approve-lib.sh" || refuse "approve-lib.sh is missing next to this script; re-run install.sh"
approve_setup

max_lines="${TBV_CHAT_DIFF_LINES:-800}"

code_of() {
  printf '%s %s %s\n' "$1" "$2" "$3" | git hash-object --stdin | cut -c1-6
}

reply_lines() {
  printf 'To approve, send:  tbv approve %s %s\nTo reject, send:   tbv reject %s %s\n' "$1" "$2" "$1" "$2"
}

list_pending() {
  local id kind patch note out="" c t
  while IFS= read -r id; do
    [ -n "$id" ] || continue
    assessment "$id" || continue
    t=$(title_of "$id")
    while IFS=$'\t' read -r kind patch note; do
      [ -n "$kind" ] || continue
      out+="  $id · $kind ($class) — $t"$'\n'
    done < <(pending_kinds "$id" </dev/null)
  done < <(slice_ids)
  while IFS= read -r c; do
    ui_pending "$c" >/dev/null && out+="  UI · $c"$'\n'
  done < <(ui_contracts)
  [ -n "$out" ] || say "Nothing is waiting on you."
  say "Waiting on you:
$out
Send tbv approve <ID> (or tbv approve vault/ui/<feature>/contract.md) to see the change brief and diff."
}

show_slice() {
  local id="$1" kind patch note out c diff n
  out=""
  while IFS=$'\t' read -r kind patch note; do
    [ -n "$kind" ] || continue
    c=$(code_of "$kind" "$hash" "$patch")
    out+="=== $id · $kind ===
$(brief "$id")
$assessment_text
"
    case "$kind" in
      authorize) out+="Authorizing lets $id ($class, score $score) start building."$'\n' ;;
      downgrade) out+="$note"$'\n'"Accepting drops $id's controls to $class."$'\n' ;;
      merge)
        diff=$(git -C "$root" diff "$base...slice/$id" -- . ':(exclude)vault')
        n=$(printf '%s\n' "$diff" | wc -l | tr -d ' ')
        out+="--- diff of slice/$id against $base ($n lines) ---
$(git -C "$root" diff --stat "$base...slice/$id" -- . ':(exclude)vault')
"
        if [ "$n" -gt "$max_lines" ]; then
          out+="The diff is $n lines, more than chat shows ($max_lines). Review and approve it with $terminal in your own terminal."$'\n\n'
          continue
        fi
        out+="$diff
--- controls ---
$(controls_of "$id")
" ;;
    esac
    out+="$(reply_lines "$id" "$c")"$'\n\n'
  done < <(pending_kinds "$id" </dev/null)
  [ -n "$out" ] || say "Nothing about $id is waiting on you."
  say "$out"
}

decide_slice() {
  local id="$1" decision="$2" kind patch note c
  while IFS=$'\t' read -r kind patch note; do
    [ -n "$kind" ] || continue
    c=$(code_of "$kind" "$hash" "$patch")
    [ "$c" = "$code" ] || continue
    if [ "$kind" = merge ] && [ "$(git -C "$root" diff "$base...slice/$id" -- . ':(exclude)vault' | wc -l | tr -d ' ')" -gt "$max_lines" ]; then
      refuse "the diff of slice/$id is too long to approve from chat. Run $terminal in your own terminal."
    fi
    record "$(risk_entry "$id" "$kind" "$decision" "$([ "$patch" = - ] || printf '%s' "$patch")" | jq -c '. + {via: "chat"}')"
    say "recorded: $kind $decision for $id (class $class, hash $hash$([ "$patch" = - ] || printf ', patch_id %s' "$patch"))"
  done < <(pending_kinds "$id" </dev/null)
  refuse "code $code does not match anything pending for $id. If the slice changed after you looked, nothing was recorded: send tbv approve $id to see it as it is now."
}

show_ui() {
  local contract="$1" uhash c
  uhash=$(ui_pending "$contract") || say "Nothing about $contract is waiting on you."
  c=$(code_of ui "$uhash" "$contract")
  say "=== UI $(basename "$(dirname "$contract")") (hash $uhash) ===
$(ui_summary "$contract")

$(reply_lines "$contract" "$c")"
}

decide_ui() {
  local contract="$1" decision="$2" uhash
  uhash=$(ui_pending "$contract") || refuse "nothing about $contract is waiting on you"
  [ "$(code_of ui "$uhash" "$contract")" = "$code" ] \
    || refuse "code $code does not match $contract as it is now. If the folder changed after you looked, nothing was recorded: send tbv approve $contract to see it again."
  record "$(ui_entry "$contract" "$decision" "$uhash" | jq -c '. + {via: "chat"}')"
  say "recorded: ui $decision for $contract (hash $uhash)"
}

decision=approve
[ "$verb" = reject ] && decision=deny
[ "$verb" = reject ] && [ -z "$code" ] && refuse "send tbv reject <ID> <code>, with the code shown under the item"

if [ -z "$target" ]; then
  list_pending
fi
explicit=1
case "$target" in
  vault/ui/*/contract.md)
    [ -n "$code" ] && decide_ui "$target" "$decision"
    show_ui "$target" ;;
  vault/*|*/*) refuse "name a slice ID or vault/ui/<feature>/contract.md" ;;
esac
slice_known "$target" || refuse "slice $target is not in vault/task-tree.json"
assessment "$target" 2>/dev/null || refuse "$target has no recorded risk assessment yet"
[ -n "$code" ] && decide_slice "$target" "$decision"
show_slice "$target"
