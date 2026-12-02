#!/bin/bash

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=tests/lib.sh
. "$HERE/../../../tests/lib.sh"

echo "== log-event.sh — structured, append-only log =="
repo=$(make_repo)
: > "$repo/vault/log.jsonl"
echo "hand-written line from before the script" >> "$repo/vault/log.jsonl"
out=$(cd "$repo" && "$LOG_EVENT" S001 reviewer REJECTED --sha abc123 --attempt 1 --category error-handling \
  --signal "$(printf 'app.py:3 CRITICAL bare except\nswallows')" 2>&1)
line=$(tail -1 "$repo/vault/log.jsonl")
if [ -z "$out" ] && echo "$line" | jq -e '.slice == "S001" and .event == "reviewer" and .verdict == "REJECTED"
     and .sha == "abc123" and .attempt == 1 and .categories == ["error-handling"]
     and .signals == ["app.py:3 CRITICAL bare except swallows"]' >/dev/null 2>&1; then
  ok "writes one JSON line with verdict, sha, category and a single-line signal"
else
  bad "writes one JSON line with verdict, sha, category and a single-line signal" "$out | $line"
fi
long=$(printf 'x%.0s' $(seq 1 300))
(cd "$repo" && "$LOG_EVENT" S002 reviewer REJECTED --signal a --signal b --signal c --signal d --signal e --signal f --signal "$long" >/dev/null)
if tail -1 "$repo/vault/log.jsonl" | jq -e '(.signals | length) == 5' >/dev/null; then ok "caps signals at five"; else bad "caps signals at five" "$(tail -1 "$repo/vault/log.jsonl")"; fi
(cd "$repo" && "$LOG_EVENT" S002 reviewer REJECTED --signal "$long" >/dev/null)
if tail -1 "$repo/vault/log.jsonl" | jq -e '(.signals[0] | length) == 200' >/dev/null; then ok "truncates a signal to 200 chars"; else bad "truncates a signal to 200 chars" "$(tail -1 "$repo/vault/log.jsonl")"; fi
before=$(wc -l < "$repo/vault/log.jsonl")
s1=0; (cd "$repo" && "$LOG_EVENT" S001 bogus X >/dev/null 2>&1) || s1=$?
s2=0; (cd "$repo" && "$LOG_EVENT" S001 reviewer X --category nope >/dev/null 2>&1) || s2=$?
if [ "$s1" -eq 1 ] && [ "$s2" -eq 1 ] && [ "$(wc -l < "$repo/vault/log.jsonl")" -eq "$before" ]; then
  ok "rejects an unknown event or category and writes nothing"
else
  bad "rejects an unknown event or category and writes nothing" "exits $s1/$s2"
fi
out=$(cd "$repo" && "$LOG_EVENT" S001 reviewer REJECTED --category error-handling 2>&1)
if [ -z "$out" ]; then ok "no RETRO DUE when only one slice has the category"; else bad "no RETRO DUE when only one slice has the category" "$out"; fi
out=$(cd "$repo" && "$LOG_EVENT" S003 reviewer REJECTED --category error-handling --category other 2>&1)
if echo "$out" | grep -q "^RETRO DUE: error-handling recurred in S001, S003" && ! echo "$out" | grep -q "other"; then
  ok "prints RETRO DUE when a category recurs across two slices (ignores 'other' and hand-written non-JSON lines)"
else
  bad "prints RETRO DUE when a category recurs across two slices (ignores 'other' and hand-written non-JSON lines)" "$out"
fi
(cd "$repo" && "$LOG_EVENT" - retro "done" --signal "1 proposal" >/dev/null)
out=$(cd "$repo" && "$LOG_EVENT" S004 reviewer REJECTED --category error-handling 2>&1)
if [ -z "$out" ]; then ok "a retro line closes the window"; else bad "a retro line closes the window" "$out"; fi
git -C "$repo" worktree add -q "$repo/.worktrees/S005" -b slice/S005
(cd "$repo/.worktrees/S005" && "$LOG_EVENT" S005 gate PASS --sha def456 >/dev/null)
if tail -1 "$repo/vault/log.jsonl" | jq -e '.slice == "S005"' >/dev/null && [ ! -s "$repo/.worktrees/S005/vault/log.jsonl" ]; then
  ok "writes to the main checkout's log from inside a worktree"
else
  bad "writes to the main checkout's log from inside a worktree" "$(tail -1 "$repo/vault/log.jsonl")"
fi
(cd "$repo" && "$LOG_EVENT" S006 reviewer APPROVED --sha abc123 --patch-id 0f1e2d --evidence unit-test-verified >/dev/null)
if tail -1 "$repo/vault/log.jsonl" | jq -e '.patch_id == "0f1e2d" and .evidence == "unit-test-verified" and .sha == "abc123"' >/dev/null; then
  ok "records patch_id and evidence beside sha"
else
  bad "records patch_id and evidence beside sha" "$(tail -1 "$repo/vault/log.jsonl")"
fi
before=$(wc -l < "$repo/vault/log.jsonl")
status=0; (cd "$repo" && "$LOG_EVENT" S006 reviewer APPROVED --evidence looked-fine >/dev/null 2>&1) || status=$?
if [ "$status" -eq 1 ] && [ "$(wc -l < "$repo/vault/log.jsonl")" -eq "$before" ]; then
  ok "rejects an evidence rung outside the ladder and writes nothing"
else
  bad "rejects an evidence rung outside the ladder and writes nothing" "exit $status"
fi
rm -rf "$repo/vault"
status=0; (cd "$repo" && "$LOG_EVENT" S001 gate PASS >/dev/null 2>&1) || status=$?
if [ "$status" -eq 1 ]; then ok "fails without a vault"; else bad "fails without a vault" "exit $status"; fi
rm -rf "$repo"

echo "== wave checkpoint + retro wiring (protocol prose) =="
if sed -n '1,/git worktree add/p' "$ROOT/skills/parallel-dispatch/SKILL.md" | grep -qi 'throughput checkpoint'; then ok "parallel-dispatch opens with throughput checkpoint"; else bad "parallel-dispatch opens with throughput checkpoint" "missing before first step"; fi
if grep -q '^tools: Read, Grep, Glob$' "$ROOT/agents/retro.md" && grep -q 'never general-purpose' "$ROOT/skills/learning-loop/SKILL.md"; then ok "retro is spawned read-only by its tools"; else bad "retro is spawned read-only by its tools" "tools or spawn note changed"; fi
if grep -q 'lesson seen twice' "$ROOT/agents/retro.md"; then ok "retro turns a repeated lesson into a mechanism"; else bad "retro turns a repeated lesson into a mechanism" "missing"; fi
if grep -qF '.claude/projects/<slug>/' "$ROOT/agents/retro.md"; then ok "retro knows where Claude Code transcripts live"; else bad "retro knows where Claude Code transcripts live" "missing"; fi


summary
