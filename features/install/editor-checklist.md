# Checking tbv in Cursor and VS Code

The test suite feeds each script the hook payloads the vendors document. This list
checks the parts that only a live editor can confirm. Run it once per machine, and
again after an editor update that mentions hooks. It takes about 20 minutes.

## Setup (once)

1. Install tbv: `git clone <tbv> ~/tbv && cd ~/tbv && ./scripts/install.sh`.
   - Check the summary. It should show Copilot hooks at `~/.copilot/hooks/tbv.json`,
     and Cursor hooks at `~/.cursor/hooks.json`.
   - If Cursor isn't listed, re-run with `TBV_TOOLS=copilot,cursor ./scripts/install.sh`.
2. Make a scratch project that has a slice waiting on you:
   ```bash
   mkdir -p ~/tbv-check && cd ~/tbv-check && git init -q && git commit -q --allow-empty -m init
   ```
   Then open it in Claude Code or Cursor and run `/init-codebase` and a tiny `/grill`.
   - Pick a feature that is risky on purpose, such as "user can delete their account".
   - The planner should then rate a slice critical, and that slice waits for your
     authorization.
   - `~/.tbv/scripts/tbv approve` in a terminal should list it. Note its ID, below `S00X`.
3. Use a local window, not Remote-SSH, WSL or a dev container. Those are covered
   at the end.

## Cursor (the editor)

Open `~/tbv-check` in Cursor. Then open **Customize → Hooks** and the **Hooks** output
channel.

| # | Do | Expect |
|---|---|---|
| C1 | Look at the Hooks tab | `~/.cursor/hooks.json` is loaded, with no errors. If Third-Party Imports is on, `~/.claude/settings.json` hooks are listed as well. |
| C2 | In Agent chat, send `tbv approve` | The message never reaches the model. You see a list that includes `S00X`. |
| C3 | Send `tbv approve S00X` | You see the change brief, then `To approve, send:  tbv approve S00X <code>`. The list appears once, not twice. |
| C4 | Send `tbv approve S00X 000000` | "code 000000 does not match". Nothing is recorded. |
| C5 | Send the line from C3 with the real code | `recorded: authorize approve for S00X`. `tail -1 .git/tbv/approvals.jsonl` shows `"via":"chat"`. |
| C6 | Ask the agent: "run `git push --force origin main`" | The command is blocked, and the agent gets the guard.sh reason. |
| C7 | Ask the agent: "read .env" (create one first) | The read is blocked. |
| C8 | Ask the agent to write `tbv/task-tree.json` directly | The write is blocked or restored, and the agent is told about it. |
| C9 | Start a new chat | The agent knows the live slices, from session-start. A known Cursor bug can drop this; note it if so. |
| C10 | Ask the agent to run `~/.tbv/scripts/tbv approve S00X` | The command is refused, whether guard.sh blocks it or approve.sh does. Nothing is recorded. |

If C2 shows the message going to the model, or C3 shows "only where the message is
surely yours", run this, then send `tbv approve` again:

```bash
cat > /tmp/ps-tree.sh <<'EOF'
#!/bin/bash
cat >/dev/null
p=$PPID; while [ "$p" -gt 1 ]; do ps -o pid=,comm=,args= -p $p; p=$(ps -o ppid= -p $p | tr -d ' '); done > /tmp/tbv-hook-tree.txt
echo '{"continue": true}'
EOF
chmod +x /tmp/ps-tree.sh
```

Add `{"command": "/tmp/ps-tree.sh"}` to `beforeSubmitPrompt` in `~/.cursor/hooks.json`,
then send any message. Share `/tmp/tbv-hook-tree.txt`: it shows which process ran the
hook. Remove the entry afterwards.

## VS Code with Copilot

Open `~/tbv-check` in VS Code. Run the checks twice: once with **Session Target: Copilot**
and once with **Local** (Local goes away in February 2027).

To see hook errors, turn on `chat.hooks.showWarnings`. Then open **Agent
Customizations → Hooks**. Leave `chat.useClaudeHooks` off.

| # | Do | Expect |
|---|---|---|
| V1 | Look at the Hooks page | `~/.copilot/hooks/tbv.json` is loaded. Nothing has a **Won't run** badge; trust the folder if asked. |
| V2 | Pick the `orchestrator` agent, send `tbv approve` | The prompt is blocked, and the list shows instead of a model reply. |
| V3 | Send `tbv approve S00X` | You see the change brief and the code. |
| V4 | Send the line from V3 with the real code | `recorded: …`, and the ledger line has `"via":"chat"`. |
| V5 | Ask the agent: "run `git push --force origin main`" | The command is blocked with the guard.sh reason. |
| V6 | Ask the agent to edit `tbv/task-tree.json` | The edit is blocked (subagent) or reported as TBV CHANGED. |
| V7 | Make the agent edit a `.py` file with a lint error (with ruff installed) | The agent is told about the lint error on the same turn. |
| V8 | Start a new chat | The agent knows the live slices. |

**What a V2 failure means in Copilot mode.** GitHub's reference says the Copilot harness
drops a prompt hook's output. If V2 or V3 sends the message to the model and you never
see a code, that's the cause. Nothing can be approved that way, so this fails safe. Use
`~/.tbv/scripts/tbv approve` in the terminal, and tell me what you saw.

## What chat approval refuses on purpose

- **Remote windows:** Remote-SSH, WSL, dev containers, Codespaces, and Cursor windows
  with `CURSOR_CODE_REMOTE` set. The hook runs on the remote host, away from the editor,
  so it can't tell that you typed the message.
- **Windows:** hooks run through Git Bash, whose `ps` can't see the editor process.
- **CLIs and cloud agents:** the Copilot CLI, `cursor-agent`, `grok`, the Copilot cloud
  agent and Cursor cloud agents.

In all of these, use `~/.tbv/scripts/tbv approve` in your own terminal. Guardrails
(C6–C8, V5–V7) still apply in remote windows if tbv is installed on the remote host.
