#!/bin/bash
set -e

REPO="$(cd "$(dirname "$0")" && pwd)"
SRC=$(mktemp -d)
trap 'rm -rf "$SRC"' EXIT
"$REPO/assemble.sh" "$SRC"
# shellcheck source=/dev/null
. "$SRC/scripts/jq-text.sh"
DEST="$HOME/.tbv"
CLAUDE="$HOME/.claude"
TS=$(date +%Y%m%d-%H%M%S)

if [ -n "${TBV_TOOLS:-}" ]; then
  TOOLS=" $(printf '%s' "$TBV_TOOLS" | tr ',' ' ') "
  for t in $TOOLS; do
    case "$t" in claude|copilot|cursor) ;; *) echo "install.sh: unknown tool '$t' in TBV_TOOLS (claude, copilot, cursor)" >&2; exit 1 ;; esac
  done
else
  TOOLS=" copilot "
  if [ -d "$CLAUDE" ] || command -v claude >/dev/null 2>&1; then TOOLS="$TOOLS claude "; fi
  if [ -d "$HOME/.cursor" ] || command -v cursor >/dev/null 2>&1 || command -v cursor-agent >/dev/null 2>&1 || [ "${CURSOR:-}" = "1" ]; then TOOLS="$TOOLS cursor "; fi
fi
want() { case "$TOOLS" in *" $1 "*) return 0 ;; esac; return 1; }

echo "Installing tbv → $DEST"
mkdir -p "$DEST"/{agents,scripts,skills,bin}

cp "$SRC/PROTOCOL.md" "$DEST/PROTOCOL.md"
rm -rf "$DEST"/agents/*.md "$DEST/scripts/codemap" "$DEST/context-firewall/firewall"
cp "$SRC"/agents/*.md "$DEST/agents/"
cp -R "$SRC/scripts/." "$DEST/scripts/"
cp -R "$SRC/context-firewall" "$DEST/"
cp -R "$SRC"/skills/* "$DEST/skills/"

if ! command -v jq >/dev/null 2>&1; then
  echo "  jq not found — fetching jq from github.com/jqlang/jq (checksum-pinned) into $DEST/bin"
  if fetched=$("$SRC/scripts/fetch-jq.sh" "$DEST/bin"); then
    echo "  jq → $fetched (the hook scripts find it there; no admin rights or PATH change needed)"
    # shellcheck source=/dev/null
    . "$SRC/scripts/jq-text.sh"
  fi
fi

install_skills() {
  mkdir -p "$1"
  cp -R "$SRC"/skills/* "$1/"
}

merge_settings() {
  jq -s '
    def union($a; $b): reduce ($a + $b)[] as $x ([]; if any(.[]; . == $x) then . else . + [$x] end);
    def commands: [.[]?.hooks[]?.command];
    .[0] as $mine | .[1] as $ours
    | if ($mine | type) != "object" then error("not an object") else $mine end
    | .env = (($ours.env // {}) + (.env // {}))
    | .permissions = ((.permissions // {})
        | .deny = union(.deny // []; $ours.permissions.deny // [])
        | .ask = union(.ask // []; $ours.permissions.ask // []))
    | .hooks = reduce ($ours.hooks | to_entries[]) as $e (.hooks // {};
        (.[$e.key] // []) as $have
        | .[$e.key] = $have + [$e.value[] | select(. as $g | any($have | commands[]; . == $g.hooks[0].command) | not)])
  ' "$1" "$2"
}

claude_status="not set up (no ~/.claude and no claude on PATH; TBV_TOOLS=claude,copilot sets it up anyway)"
if want claude; then
  mkdir -p "$CLAUDE"/{agents,skills}
  if [ -f "$CLAUDE/CLAUDE.md" ] && ! cmp -s "$SRC/PROTOCOL.md" "$CLAUDE/CLAUDE.md"; then
    cp "$CLAUDE/CLAUDE.md" "$CLAUDE/CLAUDE.md.bak-$TS"
    echo "  backed up existing CLAUDE.md → CLAUDE.md.bak-$TS"
  fi
  cp "$SRC/PROTOCOL.md" "$CLAUDE/CLAUDE.md"

  if [ -f "$CLAUDE/settings.json" ] && ! cmp -s "$SRC/settings.json" "$CLAUDE/settings.json"; then
    merged=$(mktemp)
    if command -v jq >/dev/null 2>&1 && merge_settings "$CLAUDE/settings.json" "$SRC/settings.json" > "$merged" 2>/dev/null; then
      if [ "$(jq -S . "$merged")" != "$(jq -S . "$CLAUDE/settings.json")" ]; then
        cp "$CLAUDE/settings.json" "$CLAUDE/settings.json.bak-$TS"
        cat "$merged" > "$CLAUDE/settings.json"
        echo "  merged this setup's hooks and permissions into your settings.json (yours kept; backup → settings.json.bak-$TS)"
      fi
    else
      cp "$SRC/settings.json" "$CLAUDE/settings.json.new-$TS"
      echo "  !! existing settings.json kept (it could not be merged: jq missing or the file is not valid JSON). Merge permissions+hooks from settings.json.new-$TS manually."
    fi
    rm -f "$merged"
  else
    cp "$SRC/settings.json" "$CLAUDE/settings.json"
  fi

  "$DEST/scripts/generate-agents.sh" claude "$CLAUDE/agents" >/dev/null
  install_skills "$CLAUDE/skills"
  claude_status="protocol → ~/.claude/CLAUDE.md, agents → ~/.claude/agents/, skills → ~/.claude/skills/, hooks and permissions → ~/.claude/settings.json"
fi

copilot_status="not selected (TBV_TOOLS leaves it out)"
if want copilot; then
  "$DEST/scripts/generate-agents.sh" copilot >/dev/null
  install_skills "$HOME/.copilot/skills"
  copilot_status="agents → ~/.copilot/agents/, skills → ~/.copilot/skills/, hooks SKIPPED (install jq, re-run)"
  if command -v jq >/dev/null 2>&1; then
    mkdir -p "$HOME/.copilot/hooks"
    scripts="$DEST/scripts" win_bash="" scripts_ps=""
    git_root=$(cygpath -u "$(cygpath -w / 2>/dev/null)" 2>/dev/null || true)
    if command -v cygpath >/dev/null 2>&1 && [ -x "${git_root%/}/bin/bash.exe" ]; then
      scripts=$(cygpath -m "$DEST/scripts")
      win_bash="$(cygpath -w /)\\bin\\bash.exe"
      win_bash=${win_bash//\'/\'\'}
      scripts_ps=${scripts//\'/\'\'}
    fi
    hooks_tmp=$(mktemp)
    jq -n --arg s "$scripts" --arg b "$win_bash" --arg p "$scripts_ps" --arg q "'" '
      def hook($name; $arg): {type: "command", command: ($s + "/" + $name + $arg), timeout: 60}
        + (if $b == "" then {} else ("& " + $q + $b + $q + " " + $q + $p + "/" + $name + $q + $arg + "; exit $LASTEXITCODE") as $ps | {windows: $ps, powershell: $ps} end);
      def hook($name): hook($name; "");
      {
        version: 1,
        hooks: {
          SessionStart: [hook("session-start.sh")],
          UserPromptSubmit: [hook("approve-chat.sh")],
          PreToolUse:   [hook("guard.sh"), hook("vault-guard.sh")],
          PostToolUse:  [hook("lint.sh"), hook("vault-guard.sh"), hook("tbv"; " hook")],
          PostToolUseFailure: [hook("vault-guard.sh")],
          SubagentStop: [hook("vault-guard.sh")],
          Stop:         [hook("checkpoint.sh")]
        }
      }' > "$hooks_tmp"
    copilot_hooks="$HOME/.copilot/hooks/tbv.json"
    if [ -f "$copilot_hooks" ] && ! cmp -s "$hooks_tmp" "$copilot_hooks"; then
      mv "$hooks_tmp" "$copilot_hooks.new-$TS"
      echo "  !! existing ~/.copilot/hooks/tbv.json kept. Merge hooks from tbv.json.new-$TS manually."
    else
      mv "$hooks_tmp" "$copilot_hooks"
    fi
    copilot_status="agents → ~/.copilot/agents/, skills → ~/.copilot/skills/, hooks → ~/.copilot/hooks/tbv.json (VS Code and the Copilot CLI both read it; leave chat.useClaudeHooks off, or every hook runs twice)"
  fi
fi

cursor_status="not detected (re-run with CURSOR=1 to set it up anyway)"
if want cursor; then
  "$DEST/scripts/generate-agents.sh" cursor >/dev/null
  install_skills "$HOME/.cursor/skills"
  if command -v jq >/dev/null 2>&1; then
    hooks_tmp=$(mktemp)
    jq -n --arg s "$DEST/scripts" '{
      version: 1,
      hooks: {
        sessionStart:         [{command: ($s + "/session-start.sh")}],
        beforeSubmitPrompt:   [{command: ($s + "/approve-chat.sh")}],
        preToolUse:           [{command: ($s + "/guard.sh"), failClosed: true}, {command: ($s + "/vault-guard.sh")}, {command: ($s + "/tbv pre"), matcher: "Shell"}],
        beforeShellExecution: [{command: ($s + "/guard.sh"), failClosed: true}],
        beforeReadFile:       [{command: ($s + "/guard.sh"), failClosed: true}],
        afterFileEdit:        [{command: ($s + "/lint.sh")}],
        postToolUse:          [{command: ($s + "/lint.sh")}, {command: ($s + "/vault-guard.sh")}],
        postToolUseFailure:   [{command: ($s + "/vault-guard.sh")}],
        subagentStart:        [{command: ($s + "/vault-guard.sh")}],
        subagentStop:         [{command: ($s + "/vault-guard.sh")}],
        stop:                 [{command: ($s + "/checkpoint.sh")}]
      }
    }' > "$hooks_tmp"
    cursor_hooks="$HOME/.cursor/hooks.json"
    if [ -f "$cursor_hooks" ] && ! cmp -s "$hooks_tmp" "$cursor_hooks"; then
      mv "$hooks_tmp" "$cursor_hooks.new-$TS"
      echo "  !! existing ~/.cursor/hooks.json kept. Merge hooks from hooks.json.new-$TS manually."
    else
      mv "$hooks_tmp" "$cursor_hooks"
    fi
    cursor_status="agents → ~/.cursor/agents/, skills → ~/.cursor/skills/, hooks → ~/.cursor/hooks.json"
  else
    cursor_status="agents → ~/.cursor/agents/, skills → ~/.cursor/skills/; hooks SKIPPED (install jq, re-run)"
  fi
fi

echo ""
n_agents=$(find "$SRC/agents" -name '*.md' | wc -l | tr -d ' ')
n_skills=$(find "$SRC/skills" -name SKILL.md | wc -l | tr -d ' ')
n_scripts=$(find "$SRC/scripts" -name '*.sh' | wc -l | tr -d ' ')
echo "Installed in ~/.tbv: $n_agents agents · $n_skills skills (incl. /init-codebase, /harvest) · $n_scripts scripts · PROTOCOL.md"
echo "Claude Code: $claude_status"
echo "GitHub Copilot (VS Code and CLI): $copilot_status"
echo "Cursor: $cursor_status"
echo ""
if "$DEST/scripts/tbv" config >/dev/null 2>&1; then
  echo "Context firewall: hooks compact noisy shell output (all of it in Claude Code, successful calls in Copilot, simple commands in Cursor); otherwise the agents run noisy commands through '~/.tbv/scripts/tbv run --' (see ~/.tbv/context-firewall/README.md)"
else
  echo "Context firewall: installed but inactive — needs Python 3.8+ on PATH (python3, python or py -3). Shell output passes through unchanged."
fi
if version=$("$DEST/scripts/harness.sh" stamp "$REPO" 2>/dev/null); then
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
echo "Next: open any project in Claude Code, Cursor or Copilot and run the init-codebase skill (/init-codebase)."
echo "Copilot cloud agent: run ~/.tbv/scripts/cloud-agent.sh in the project and commit what it writes."
echo "First feature: run /grill before decomposing. Dial starts at supervised — earn semi via features/learning-loop/evals/."
