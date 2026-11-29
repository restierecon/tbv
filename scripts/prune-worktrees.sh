#!/bin/bash

usage() { echo "usage: prune-worktrees.sh [--apply]" >&2; exit 1; }
die() { echo "prune-worktrees: $1" >&2; exit 1; }

apply=0
case "${1:-}" in
  "") ;;
  --apply) apply=1 ;;
  *) usage ;;
esac
[ $# -le 1 ] || usage

common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || die "not inside a git repo"
root=$(dirname "$common")
here=$(git rev-parse --show-toplevel 2>/dev/null)
g() { git -C "$root" "$@"; }

size() { du -sh "$1" 2>/dev/null | cut -f1; }

stale=$(g worktree prune --dry-run --verbose 2>&1)
if [ -n "$stale" ]; then
  if [ "$apply" -eq 1 ]; then
    g worktree prune && echo "PRUNED: git's records of worktree folders that no longer exist"
  else
    echo "WOULD PRUNE: git's records of worktree folders that no longer exist"
  fi
  printf '%s\n' "$stale" | sed 's/^/  /'
fi

removed=0 kept=0
while IFS=$'\t' read -r path branch; do
  [ -n "$path" ] || continue
  [ "$path" = "$root" ] && continue
  name="${branch#refs/heads/}"
  if [ "$path" = "$here" ]; then
    echo "KEEP   $path ($name): this shell is inside it — run from the main checkout"
    kept=$((kept + 1)); continue
  fi
  case "$name" in
    slice/*) id="${name#slice/}" ;;
    *) echo "KEEP   $path (${name:-detached}): not a slice worktree, so not this script's to judge"
       kept=$((kept + 1)); continue ;;
  esac
  if ! g rev-parse -q --verify "refs/tags/$id-done" >/dev/null; then
    echo "KEEP   $path ($name): $id has not landed — resume it, or abandon it by a human decision"
    kept=$((kept + 1)); continue
  fi
  dirty=$(git -C "$path" status --porcelain 2>/dev/null | head -5)
  if [ -n "$dirty" ]; then
    echo "KEEP   $path ($name): $id landed, but the worktree has uncommitted changes — a human decides whether they matter:"
    printf '%s\n' "$dirty" | sed 's/^/    /'
    kept=$((kept + 1)); continue
  fi
  freed=$(size "$path")
  if [ "$apply" -eq 0 ]; then
    echo "REMOVE $path ($name): $id landed, worktree clean${freed:+, frees $freed}"
    removed=$((removed + 1)); continue
  fi
  if g worktree remove "$path" 2>/dev/null; then
    g branch -q -D "$name" 2>/dev/null
    echo "REMOVED $path ($name)${freed:+, freed $freed}"
    removed=$((removed + 1))
  else
    echo "KEEP   $path ($name): git worktree remove refused it"
    kept=$((kept + 1))
  fi
done < <(g worktree list --porcelain | awk '
  /^worktree / { if (w != "") print w "\t" b; w = substr($0, 10); b = "" }
  /^branch /   { b = substr($0, 8) }
  END          { if (w != "") print w "\t" b }')

orphans=0
while IFS= read -r name; do
  [ -n "$name" ] || continue
  id="${name#slice/}"
  g rev-parse -q --verify "refs/tags/$id-done" >/dev/null || continue
  g worktree list --porcelain | grep -qxF "branch refs/heads/$name" && continue
  if [ "$apply" -eq 1 ]; then
    g branch -q -D "$name" && echo "REMOVED branch $name: $id landed"
  else
    echo "REMOVE branch $name: $id landed and no worktree uses it"
  fi
  orphans=$((orphans + 1))
done < <(g for-each-ref --format='%(refname:short)' 'refs/heads/slice/')

verb="would remove"
[ "$apply" -eq 1 ] && verb="removed"
echo "WORKTREES: $verb $removed, kept $kept; landed branches $verb: $orphans"
[ "$apply" -eq 0 ] && [ $((removed + orphans)) -gt 0 ] && echo "NEXT: re-run with --apply to remove them"
exit 0
