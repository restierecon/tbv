#!/bin/bash
set -e

SRC="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=/dev/null
[ -f "$SRC/scripts/jq-text.sh" ] && . "$SRC/scripts/jq-text.sh"
DEST="$HOME/.tbv"
CLAUDE="$HOME/.claude"
TS=$(date +%Y%m%d-%H%M%S)

# shellcheck source=/dev/null
. "$SRC/scripts/tbv-config.sh"
ADAPTERS=""
for f in "$SRC"/adapters/*.sh; do
  [ -e "$f" ] || continue
  # shellcheck source=/dev/null
  . "$f"
  ADAPTERS="$ADAPTERS $(basename "$f" .sh)"
done
ADAPTERS="$ADAPTERS "
adapter_list=$(printf '%s' "$ADAPTERS" | xargs | sed 's/ /, /g')

requested="${TBV_TOOLS:-}"
[ -n "$requested" ] || requested=$(TBV_CONFIG="$DEST/config" tbv_conf tools)
if [ -n "$requested" ]; then
  TOOLS=" $(printf '%s' "$requested" | tr ',' ' ') "
  for t in $TOOLS; do
    case "$ADAPTERS" in *" $t "*) ;; *) echo "install.sh: unknown tool '$t' in TBV_TOOLS ($adapter_list)" >&2; exit 1 ;; esac
  done
else
  TOOLS=" "
  for t in $ADAPTERS; do
    if "${t}_detect"; then TOOLS="$TOOLS$t "; fi
  done
fi
want() { case "$TOOLS" in *" $1 "*) return 0 ;; esac; return 1; }

echo "Installing tbv → $DEST"
mkdir -p "$DEST"/{agents,adapters,scripts,skills,bin}

legacy=""
if [ -f "$CLAUDE/tbv.version" ] || { [ -f "$CLAUDE/scripts/guard.sh" ] && [ ! -L "$CLAUDE/scripts/guard.sh" ]; }; then
  legacy="$CLAUDE/tbv-legacy.bak-$TS"
  mkdir -p "$legacy/scripts"
  for f in "$SRC"/scripts/*; do
    old="$CLAUDE/scripts/$(basename "$f")"
    if [ -e "$old" ] && [ ! -L "$old" ]; then mv "$old" "$legacy/scripts/"; fi
  done
  for old in context-firewall tbv.version tbv.manifest tbv.remote; do
    if [ -e "$CLAUDE/$old" ] && [ ! -L "$CLAUDE/$old" ]; then mv "$CLAUDE/$old" "$legacy/$old"; fi
  done
  for old in "$CLAUDE"/bin/jq "$CLAUDE"/bin/jq.exe; do
    if [ -f "$old" ]; then mv "$old" "$DEST/bin/"; fi
  done
  echo "  moved the install from ~/.claude to ~/.tbv (the old scripts and version record → ~/.claude/tbv-legacy.bak-$TS)"
fi
if [ -f "$CLAUDE/scripts/generate-copilot-agents.sh" ]; then
  rm -f "$CLAUDE/scripts/generate-copilot-agents.sh"
fi

cp "$SRC/PROTOCOL.md" "$DEST/PROTOCOL.md"
rm -f "$DEST"/agents/*.md
cp "$SRC"/agents/*.md "$DEST/agents/"
rm -f "$DEST"/adapters/*.sh
cp "$SRC"/adapters/*.sh "$DEST/adapters/"
cp "$SRC"/scripts/*.sh "$SRC"/scripts/*.py "$SRC"/scripts/*.html "$SRC"/scripts/tbv "$DEST/scripts/"
rm -rf "$DEST/scripts/codemap"
cp -R "$SRC/scripts/codemap" "$DEST/scripts/codemap"
rm -rf "$DEST/scripts/codemap/__pycache__"
chmod +x "$DEST"/scripts/*.sh "$DEST"/scripts/*.py "$DEST"/scripts/tbv
mkdir -p "$DEST/context-firewall"
rm -rf "$DEST/context-firewall/firewall"
cp -R "$SRC/context-firewall/firewall" "$SRC/context-firewall/tbv.py" "$SRC/context-firewall/tbv.ps1" "$SRC/context-firewall/README.md" "$DEST/context-firewall/"
rm -rf "$DEST/context-firewall/firewall/__pycache__" "$DEST/context-firewall/firewall/adapters/__pycache__"
cp -R "$SRC"/skills/* "$DEST/skills/"

if [ -n "$legacy" ]; then
  probe=$(mktemp -d)
  ln -s "$DEST/scripts/gate.sh" "$probe/link" 2>/dev/null || true
  if [ -L "$probe/link" ]; then
    mkdir -p "$CLAUDE/scripts"
    for f in "$DEST"/scripts/*; do
      old="$CLAUDE/scripts/$(basename "$f")"
      [ -e "$old" ] || [ -L "$old" ] || ln -s "$f" "$old"
    done
    echo "  ~/.claude/scripts/<script> now links to ~/.tbv/scripts/<script>, so gate lines and project hooks written before the move keep working"
  else
    echo "  !! this system can't link the old script paths: change ~/.claude/scripts to ~/.tbv/scripts in each project's vault/project.md and .claude/settings.json"
  fi
  rm -f "$probe/link"
fi

if ! command -v jq >/dev/null 2>&1; then
  echo "  jq not found — fetching jq from github.com/jqlang/jq (checksum-pinned) into $DEST/bin"
  if fetched=$("$SRC/scripts/fetch-jq.sh" "$DEST/bin"); then
    echo "  jq → $fetched (the hook scripts find it there; no admin rights or PATH change needed)"
    # shellcheck source=/dev/null
    . "$SRC/scripts/jq-text.sh"
  fi
fi

retire() {
  if [ -e "$1" ]; then
    mv "$1" "$2.bak-$TS"
    echo "  retired $1 ($3) → $2.bak-$TS"
  fi
}

install_skills() {
  mkdir -p "$1"
  cp -R "$SRC"/skills/* "$1/"
}

merge_settings() {
  jq -s '
    def union($a; $b): reduce ($a + $b)[] as $x ([]; if any(.[]; . == $x) then . else . + [$x] end);
    def commands: [.[]?.hooks[]?.command];
    def moved: if type == "string" then sub("^(~|\\$HOME)/\\.claude/scripts/(?<rest>(session-start|guard|vault-guard|lint|checkpoint)\\.sh$|tbv )"; "~/.tbv/scripts/\(.rest)") else . end;
    def relocate: if type == "array" then map(if type == "object" and (.hooks | type) == "array" then .hooks |= map(if type == "object" and has("command") then .command |= moved else . end) else . end) else . end;
    .[0] as $mine | .[1] as $ours
    | if ($mine | type) != "object" then error("not an object") else $mine end
    | if (.hooks | type) == "object" then .hooks |= map_values(relocate) else . end
    | .env = (($ours.env // {}) + (.env // {}))
    | .permissions = ((.permissions // {})
        | .deny = union(.deny // []; $ours.permissions.deny // [])
        | .ask = union(.ask // []; $ours.permissions.ask // []))
    | .hooks = reduce ($ours.hooks | to_entries[]) as $e (.hooks // {};
        (.[$e.key] // []) as $have
        | .[$e.key] = $have + [$e.value[] | select(. as $g | any($have | commands[]; . == $g.hooks[0].command) | not)])
  ' "$1" "$2"
}

if [ ! -f "$DEST/config" ]; then
  cat > "$DEST/config" <<'CONFIG'
# tbv settings for this machine. install.sh writes only the tools= line, and only when TBV_TOOLS is set.
# tools=claude,copilot          the agent tools to set up (TBV_TOOLS=... ./install.sh records it here)
# model.economy=gpt-5-mini      the model behind the economy tier, for every tool
# model.economy.claude=sonnet   ... or for one tool (claude, copilot, cursor, generic)
# generic.dirs=~/.codex         folders that get agents/ and skills/ for the generic adapter
CONFIG
fi

summary=()
for t in $ADAPTERS; do
  label_var="${t}_label" skipped_var="${t}_skipped"
  if want "$t"; then
    status=""
    "${t}_install"
  else
    status="${!skipped_var}"
  fi
  summary+=("${!label_var}: $status")
done
if [ -n "${TBV_TOOLS:-}" ]; then
  TBV_CONFIG="$DEST/config" tbv_conf_set tools "$(printf '%s' "$TOOLS" | xargs | tr ' ' ',')"
fi

echo ""
n_agents=$(find "$SRC/agents" -name '*.md' | wc -l | tr -d ' ')
n_skills=$(find "$SRC/skills" -name SKILL.md | wc -l | tr -d ' ')
n_scripts=$(find "$SRC/scripts" -name '*.sh' | wc -l | tr -d ' ')
echo "Installed in ~/.tbv: $n_agents agents · $n_skills skills (incl. /init-codebase, /harvest) · $n_scripts scripts · PROTOCOL.md"
printf '%s\n' "${summary[@]}"
echo ""
if "$DEST/scripts/tbv" config >/dev/null 2>&1; then
  if want claude; then
    echo "Context firewall: Claude Code's PreToolUse/PostToolUse hooks compact noisy shell output; in every other tool the agents run noisy commands through '~/.tbv/scripts/tbv run --' (see ~/.tbv/context-firewall/README.md)"
  else
    echo "Context firewall: the agents run noisy commands through '~/.tbv/scripts/tbv run --'; ~/.tbv/scripts/tbv retrieves what it kept (see ~/.tbv/context-firewall/README.md)"
  fi
else
  echo "Context firewall: installed but inactive — needs Python 3.8+ on PATH (python3, python or py -3). Shell output passes through unchanged."
fi
if version=$("$DEST/scripts/harness.sh" stamp "$SRC" 2>/dev/null); then
  echo "Version: $version — '~/.tbv/scripts/tbv version' shows whether it is current; '~/.tbv/scripts/tbv update' pulls and reinstalls. Sessions are told when it falls behind."
else
  echo "Version: not recorded (git is needed to stamp the install); update checks are off."
fi
echo ""
echo "Recommended (optional) tools for full guardrails:"
command -v jq >/dev/null 2>&1       || echo "  jq (required by hook scripts): brew install jq · winget install jqlang.jq · apt install jq · or, without admin rights, save a jq binary as $DEST/bin/jq (jq.exe on Windows) and re-run"
command -v gitleaks >/dev/null 2>&1 || echo "  gitleaks (secret-scan before checkpoints): brew install gitleaks · winget install Gitleaks.Gitleaks"
command -v semgrep >/dev/null 2>&1  || echo "  semgrep (auditor scanner): brew install semgrep · pip install semgrep"
command -v ruff >/dev/null 2>&1     || echo "  ruff (python lint loop): pip install ruff"
echo ""
echo "Next: open any project in your agent (Claude Code, Cursor, Copilot, or any tool that reads AGENTS.md) and run the init-codebase skill (/init-codebase)."
echo "Copilot cloud agent: run ~/.tbv/scripts/cloud-agent.sh in the project and commit what it writes."
echo "First feature: run /grill before decomposing. Dial starts at supervised — earn semi via evals/."
