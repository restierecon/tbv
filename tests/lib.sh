# shellcheck shell=bash
# shellcheck disable=SC2034
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ -z "${TBV_BUILD:-}" ]; then
  TBV_BUILD=$(mktemp -d)
  "$REPO/assemble.sh" "$TBV_BUILD"
fi
ROOT="$TBV_BUILD"

GUARD="$ROOT/scripts/guard.sh"
LINT="$ROOT/scripts/lint.sh"
CHECKPOINT="$ROOT/scripts/checkpoint.sh"
GATE="$ROOT/scripts/gate.sh"
SESSION_START="$ROOT/scripts/session-start.sh"
GENERATE="$ROOT/scripts/generate-agents.sh"
AGENTS_MD="$ROOT/scripts/agents-md.sh"
LOG_EVENT="$ROOT/scripts/log-event.sh"
FIND_COMMENTS="$ROOT/scripts/find-comments.sh"
INSTALL="$REPO/install.sh"
VAULT_GUARD="$ROOT/scripts/vault-guard.sh"

pass=0
fail=0

ok()  { pass=$((pass + 1)); echo "  PASS  $1"; }
under_claude() {
  local pid=$$ c
  while [ "${pid:-0}" -gt 1 ]; do
    c=$(ps -o comm= -p "$pid" 2>/dev/null) || return 1
    case "${c##*/}" in claude|claude.exe) return 0 ;; esac
    pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ') || return 1
  done
  return 1
}
refusal_ok="interactive terminal"
under_claude && refusal_ok="interactive terminal|agent's shell"
bad() { fail=$((fail + 1)); echo "  FAIL  $1 ($2)"; }

guard_bash() {
  local extra='{}'
  [ -n "$2" ] && extra=$(jq -n --arg t "$2" '{agent_id: "agent-test-1", agent_type: $t}')
  printf '%s' "$1" | jq -Rs --argjson x "$extra" \
    '{tool_name: "Bash", tool_input: {command: .}} + $x' | "$GUARD" 2>/dev/null
}

guard_file() {
  local extra='{}'
  [ -n "$3" ] && extra=$(jq -n --arg t "$3" '{agent_id: "agent-test-1", agent_type: $t}')
  jq -n --arg tool "$1" --arg fp "$2" --argjson x "$extra" \
    '{tool_name: $tool, tool_input: {file_path: $fp}} + $x' | "$GUARD" 2>/dev/null
}

guard_agent() {
  jq -n --arg tool "$1" --arg t "$2" --arg p "$3" \
    '{tool_name: $tool, tool_input: {subagent_type: $t, prompt: $p}}' | "$GUARD" 2>/dev/null
}

guard_nav() {
  if [ $# -ge 2 ]; then
    jq -n --arg tool "mcp__claude-in-chrome__$1" --arg u "$2" '{tool_name: $tool, tool_input: {url: $u, tabId: 1}}'
  else
    jq -n --arg tool "mcp__claude-in-chrome__$1" '{tool_name: $tool, tool_input: {}}'
  fi | "$GUARD" 2>/dev/null
}

expect_allow() {
  local desc="$1"; shift
  if "$@"; then ok "$desc"; else bad "$desc" "blocked, expected allow"; fi
}

expect_block() {
  local desc="$1"; shift
  local status=0
  "$@" || status=$?
  if [ "$status" -eq 2 ]; then ok "$desc"; else bad "$desc" "exit $status, expected 2"; fi
}


copilot_call() {
  local extra="${3:-}"
  [ -n "$extra" ] || extra='{}'
  jq -n --arg tool "$1" --argjson input "$2" --argjson x "$extra" '{tool_name: $tool, tool_input: $input} + $x' | "$GUARD" 2>/dev/null
}

FULL_BRIEF=$'GOAL: x\nSCOPE: x\nACCEPTANCE: x\nVERIFY: x\nFORBIDDEN: x\nREPORT: x\nSTANDING: none'

approve_ui_in() {
  local h
  h=$(cd "$1" && "$ROOT/scripts/ui-approval.sh" hash "$2") || return 1
  mkdir -p "$1/.git/tbv"
  jq -cn --arg c "$2" --arg h "$h" --arg d "${3:-approve}" --arg ts "${4:-2026-10-04T10:00:00Z}" \
    '{ts: $ts, kind: "ui", contract: $c, decision: $d, hash: $h, approver: "human@test", user: "human"}' \
    >> "$1/.git/tbv/approvals.jsonl"
}
make_repo() {
  local d
  d=$(mktemp -d)
  git -C "$d" init -q -b main
  git -C "$d" config user.email test@test
  git -C "$d" config user.name test
  mkdir -p "$d/vault" && touch "$d/vault/log.jsonl"
  echo init > "$d/file.txt"
  git -C "$d" add -A
  git -C "$d" commit -q -m "init"
  echo "$d"
}
commits() { git -C "$1" rev-list --count HEAD; }

checkpoint_with_gitleaks() {
  local fakebin repo before result status=0
  fakebin=$(mktemp -d)
  printf '%s\n' '#!/bin/bash' "$1" > "$fakebin/gitleaks"
  chmod +x "$fakebin/gitleaks"
  repo=$(make_repo)
  git -C "$repo" checkout -q -b slice/S030
  echo "secret" > "$repo/file.txt"
  before=$(commits "$repo")
  (cd "$repo" && PATH="$fakebin:$PATH" "$CHECKPOINT" </dev/null >/dev/null 2>&1) || status=$?
  result=1
  [ "$status" -eq 2 ] && [ "$(commits "$repo")" -eq "$before" ] && result=0
  rm -rf "$fakebin" "$repo"
  return $result
}

guard_builder_in() {
  jq -n --arg cwd "$1" --arg p "$2" \
    '{tool_name: "Agent", cwd: $cwd, tool_input: {subagent_type: "builder", prompt: $p}}' | "$GUARD" 2>/dev/null
}
HARD_BRIEF=$'SLICE: S021\nGOAL: x\nSCOPE: x\nACCEPTANCE: x\nVERIFY: x\nFORBIDDEN: x\nREPORT: x\nRISK: moderate\nSTANDING:\n1. Load the harden-diff skill: this slice crosses data-access, user-input.'
UI_BRIEF=$'SLICE: S023\nGOAL: x\nSCOPE: x\nACCEPTANCE: x\nVERIFY: x\nFORBIDDEN: x\nREPORT: x\nRISK: moderate\nSTANDING:\n1. Load the frontend-ui-engineering skill and build to vault/ui/cart/contract.md.'

make_gate_repo() {
  local d
  d=$(make_repo)
  printf '# Project\n## Gate\n%s\n' "$1" > "$d/vault/project.md"
  echo "$d"
}

WORKERS="$ROOT/scripts/test-workers.sh"


arch_repo() {
  local d
  d=$(make_gate_repo '- gate.test: true')
  mkdir -p "$d/app/domain" "$d/app/web"
  printf 'def total(x):\n    return x\n' > "$d/app/domain/order.py"
  printf 'from app.domain.order import total\n' > "$d/app/web/routes.py"
  touch "$d/app/__init__.py" "$d/app/domain/__init__.py" "$d/app/web/__init__.py"
  echo "$d"
}

crap_gate() {
  printf '# Project\n## Gate\n- gate.test: echo ok\n- gate.crap: cat vault/crap.txt\n%s\n' "$2" > "$repo/vault/project.md"
  printf '%b' "$1" > "$repo/vault/crap.txt"
  status=0
  if [ "${3:-crap}" = all ]; then
    out=$(cd "$repo" && "$GATE" 2>&1) || status=$?
  else
    out=$(cd "$repo" && "$GATE" "${3:-crap}" 2>&1) || status=$?
  fi
}

mutation_gate() {
  printf '# Project\n## Gate\n- gate.test: echo ok\n- gate.mutation: cat vault/mut.txt\n%s\n' "$2" > "$repo/vault/project.md"
  printf '%b' "$1" > "$repo/vault/mut.txt"
  status=0
  if [ "${3:-mutation}" = all ]; then
    out=$(cd "$repo" && "$GATE" 2>&1) || status=$?
  else
    out=$(cd "$repo" && "$GATE" "${3:-mutation}" 2>&1) || status=$?
  fi
}

FETCH_JQ="$ROOT/scripts/fetch-jq.sh"
file_url() { if command -v cygpath >/dev/null 2>&1; then echo "file:///$(cygpath -m "$1")"; else echo "file://$1"; fi; }

skips_case() {
  local desc="$1" want="$2" file="$3" text="$4" allow="${5:-}" repo status out
  repo=$(make_gate_repo "- gate.test: true${allow:+
- gate.skips.allow: $allow}")
  git -C "$repo" checkout -q -b slice/S001
  mkdir -p "$repo/$(dirname "$file")"
  printf '%s\n' "$text" > "$repo/$file"
  git -C "$repo" add -A && git -C "$repo" commit -q -m "slice work"
  status=0; out=$(cd "$repo" && "$GATE" skips 2>&1) || status=$?
  if [ "$want" = FAIL ] && [ "$status" -eq 1 ] && echo "$out" | grep -q "^skips FAIL" && echo "$out" | grep -qF "  $file:1: $text"; then
    ok "$desc"
  elif [ "$want" = PASS ] && [ "$status" -eq 0 ] && echo "$out" | grep -q "^skips PASS"; then
    ok "$desc"
  else
    bad "$desc" "exit $status: $out"
  fi
  rm -rf "$repo"
}

cursor_shell() {
  jq -n --arg c "$1" '{hook_event_name: "beforeShellExecution", command: $c, workspace_roots: ["/tmp"]}' \
    | "$GUARD" 2>/dev/null
}

APPROVE_UI="$ROOT/scripts/approve.sh"
UI_CHECK="$ROOT/scripts/ui-approval.sh"

CHECK_PLAN="$ROOT/scripts/check-plan.sh"


guard_raw() { printf '%s' "$1" | "$GUARD" >/dev/null 2>&1; }

vg() {
  local repo="$1" event="$2" agent="$3" tool="${4:-Bash}" cmd="${5:-true}"
  jq -n --arg cwd "$repo" --arg e "$event" --arg a "$agent" --arg t "$tool" --arg c "$cmd" \
    '{hook_event_name: $e, cwd: $cwd, tool_name: $t, tool_input: {command: $c}}
     + (if $a == "" then {} else {agent_id: "agent-1", agent_type: $a} end)' | "$VAULT_GUARD" 2>&1
}
make_vault_repo() {
  local d
  d=$(make_repo)
  mkdir -p "$d/vault"
  echo '{"slices":[{"id":"S001","status":"building"}]}' > "$d/vault/task-tree.json"
  git -C "$d" add -A && git -C "$d" commit -q -m vault
  (cd "$d" && "$VAULT_GUARD" --snapshot </dev/null)
  echo "$d"
}

RISK_GATE="$ROOT/scripts/risk-gate.sh"
APPROVE="$ROOT/scripts/approve.sh"
dims() { jq -cn --argjson a "$1" --argjson b "$2" --argjson c "$3" --argjson d "$4" --argjson e "$5" \
  '{blast_radius: $a, reversibility: $b, security: $c, complexity: $d, uncertainty: $e}'; }
risk_slice() {
  jq -cn --arg id "$1" --argjson d "$2" --argjson t "${3:-[]}" --argjson h "${4:-[]}" '{
    id: $id, title: "Shopper can keep a cart", so_that: "my picks survive", status: "todo", depends_on: [],
    auditor_triggers: $t, acceptance_criteria: ["the cart survives a reload"], verify: "gate.sh", retry_count: 0,
    risk: {dimensions: $d, rationale: "fixture ratings", hazards: $h,
           scope: {change: "the smallest change", files: ["src/*", "tests/*"], unchanged: ["checkout totals"], regressions: []},
           rollback: "revert the squash commit", safeguards: ["backup before deploy"]}}'
}
class_score() { "$RISK_GATE" score <<<"$1" 2>&1 | sed -n 's/^RISK: [^ ]* class=\([a-z]*\) score=\([0-9]*\).*/\1 \2/p'; }
expect_class() {
  local got
  got=$(class_score "$2")
  if [ "$got" = "$3" ]; then ok "$1"; else bad "$1" "got '$got', expected '$3'"; fi
}

make_risk_repo() {
  local d
  d=$(make_repo)
  mkdir -p "$d/src"
  echo base > "$d/src/app.txt"
  printf '# P\n## Gate\n- gate.test: true\n' > "$d/vault/project.md"
  jq -n --argjson s "$1" '{slices: $s}' > "$d/vault/task-tree.json"
  git -C "$d" add -A && git -C "$d" commit -q -m "plan"
  echo "$d"
}
slice_change() {
  git -C "$1" checkout -q -b "slice/$2" main 2>/dev/null || git -C "$1" checkout -q "slice/$2"
  echo "$3" >> "$1/${4:-src/app.txt}"
  git -C "$1" add "${4:-src/app.txt}" && git -C "$1" commit -q -m "work on $2"
  git -C "$1" checkout -q main
}
pid_of() { git -C "$1" diff "main...slice/$2" -- . ':(exclude)vault' | git patch-id --stable | cut -d' ' -f1; }
rg() { (cd "$1" && shift && "$RISK_GATE" "$@" 2>&1); }
seed_receipt() { mkdir -p "$1/.git/tbv/gate" && echo "${3:-PASS} $(git -C "$1" rev-parse HEAD)" > "$1/.git/tbv/gate/$2"; }
lg() {
  (cd "$1" && shift && "$LOG_EVENT" "$@" >/dev/null 2>&1) || return
  [ "$3 $4 $5" = "gate PASS --patch-id" ] && seed_receipt "$1" "$6"
  return 0
}
hash_in() { rg "$1" show "$2" | sed -n 's/.*hash=\([0-9a-f]*\).*/\1/p'; }
seed_approval() {
  mkdir -p "$1/.git/tbv"
  jq -cn --arg s "$2" --arg k "$3" --arg d "$4" --arg h "$5" --arg p "${6:-}" \
    '{ts: (now | todate), slice: $s, kind: $k, decision: $d, class: "x", score: 0, hash: $h, approver: "human@test"}
     + (if $p != "" then {patch_id: $p} else {} end)' >> "$1/.git/tbv/approvals.jsonl"
}
guard_in() {
  jq -n --arg cwd "$1" --arg c "$2" --arg a "${3:-}" \
    '{tool_name: "Bash", cwd: $cwd, tool_input: {command: $c}}
     + (if $a == "" then {} else {agent_id: "agent-1", agent_type: $a} end)' | "$GUARD" 2>/dev/null
}
write_in() {
  jq -n --arg cwd "$1" --arg fp "$2" --arg a "$3" \
    '{tool_name: "Write", cwd: $cwd, tool_input: {file_path: $fp}, agent_id: "agent-1", agent_type: $a}' | "$GUARD" 2>/dev/null
}
spawn_in() {
  jq -n --arg cwd "$1" --arg p "$2" --arg m "${3:-}" \
    '{tool_name: "Agent", cwd: $cwd, tool_input: ({subagent_type: "builder", prompt: $p} + (if $m == "" then {} else {model: $m} end))}' \
    | "$GUARD" 2>/dev/null
}
brief() { printf 'SLICE: %s\nGOAL: x\nSCOPE: x\nACCEPTANCE: x\nVERIFY: x\nFORBIDDEN: x\nREPORT: x\nRISK: %s — scope src/*\nSTANDING:\n1. Load the harden-diff skill: this slice crosses auth.\n' "$1" "$2"; }

same_second() { jq -cn --arg v "$1" --arg p "$P1" --arg t "$2" '{ts: $t, slice: "S001", event: "gate", verdict: $v, patch_id: $p}' >> "$repo/vault/log.jsonl"; }

pty_run() {
  python3 -c '
import os, sys, select
answer = sys.argv[1].encode() + b"\n"
pid, fd = os.forkpty()
if pid == 0:
    os.execvp(sys.argv[2], sys.argv[2:])
out = b""
sent = 0
while True:
    r, _, _ = select.select([fd], [], [], 30)
    if not r:
        break
    try:
        data = os.read(fd, 4096)
    except OSError:
        break
    if not data:
        break
    out += data
    if out.count(b"[y/n/") > sent:
        os.write(fd, answer)
        sent += 1
_, status = os.waitpid(pid, 0)
sys.stdout.write(out.decode(errors="replace"))
sys.exit(os.WEXITSTATUS(status))
' "$@"
}

ADOPT="$ROOT/scripts/adopt-plan.sh"
RECORD="$ROOT/scripts/record-gate.sh"
LAND="$ROOT/scripts/land-slice.sh"
in_repo() { (cd "$1" && shift && "$@" 2>&1); }
plan_slice() {
  risk_slice "$1" "$(dims 1 1 0 1 1)" | jq -c --argjson d "${2:-[]}" \
    '.title = "Shopper can keep cart \(.id)" | .depends_on = $d | .ui_contract = null | .contract = "none: fixture"
     | .gates = {self_review: null, automated: null, reviewer: null, auditor: null, risk: null}'
}

CONTRACT="$ROOT/scripts/contract.sh"
add_slice() {
  jq --argjson s "$2" '.slices += [$s]' "$1/vault/task-tree.json" > "$1/t.json" && mv "$1/t.json" "$1/vault/task-tree.json"
  rg "$1" assess "$(jq -r .id <<<"$2")" >/dev/null
}

ct() { (cd "$1" && shift && "$CONTRACT" "$@" 2>&1); }
contract_slice() { risk_slice "$1" "$(dims 1 1 0 1 1)" | jq -c --argjson c "$2" '.contract = $c'; }

REVIEWER="$ROOT/agents/reviewer.md"
BR="$ROOT/skills/blast-radius"

PR="$ROOT/skills/principles"

CV="$ROOT/skills/create-verification-skill"
MV="$ROOT/skills/maintain-verification-skill"
REVIEWER="$ROOT/agents/reviewer.md"

patch_input() { jq -n --arg p "$1" '{input: ("*** Begin Patch\n*** Update File: " + $p + "\n@@\n-a\n+b\n*** End Patch")}'; }
vs_edit() {
  jq -n --arg cwd "$repo" --arg e "$1" '{hook_event_name: $e, cwd: $cwd, tool_name: "multi_replace_string_in_file",
    tool_input: {replacements: [{filePath: "src/a.ts"}, {filePath: "vault/task-tree.json"}]}}' | "$VAULT_GUARD" 2>&1
}

cursor_tool() {
  local extra="${3:-}"
  [ -n "$extra" ] || extra='{}'
  jq -n --arg tool "$1" --argjson input "$2" --argjson x "$extra" \
    '{hook_event_name: "preToolUse", tool_name: $tool, tool_input: $input, workspace_roots: ["/tmp"]} + $x' | "$GUARD" 2>/dev/null
}

CLOUD="$ROOT/scripts/cloud-agent.sh"

summary() {
  echo ""
  echo "$pass passed, $fail failed"
  [ "$fail" -eq 0 ]
}
