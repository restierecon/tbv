# tbv (trust but verify): Autonomous Engineering Setup for Coding Agents

A lean, hardened multi-agent setup: 5 agents, 35 skills, mechanical guardrails,
git-backed resume (no memory files), a learning loop that turns repeated failures into fixes, a risk gate that scales controls to each change's risk, a codebase map with architecture fitness rules, and an autonomy dial you turn up only as trust is earned.
Works with Claude Code, Cursor and GitHub Copilot (VS Code, the Copilot CLI and the cloud agent): one install in `~/.tbv`, plus a thin adapter in each tool's own folder (see [Tools](#tools)).

Built on: vertical slices (tracer bullets) · red-green-refactor TDD · the test pyramid ·
deep modules and the deletion test (Ousterhout) · ADRs · OWASP · Conventional Commits ·
branch-per-slice trunk discipline · mechanisms-over-instructions (hooks + git, not hope).

## Quick start

macOS or Linux:

```bash
git clone https://github.com/restierecon/tbv ~/claude-setup
cd ~/claude-setup && ./scripts/install.sh
brew install jq gitleaks semgrep   # guardrail dependencies; on Linux, your package manager
```

The installer puts everything in `~/.tbv` and then sets up each tool it finds:

| Tool | Set up when | What lands in the tool's folder |
|---|---|---|
| Claude Code | `~/.claude` exists or `claude` is on PATH | `~/.claude/CLAUDE.md`, `agents/`, `skills/`, hooks and permissions merged into `settings.json` |
| GitHub Copilot (VS Code, CLI) | always | `~/.copilot/agents/`, `skills/`, `hooks/tbv.json` |
| Cursor | `~/.cursor` exists or `cursor` is on PATH | `~/.cursor/agents/`, `skills/`, `hooks.json` |

To choose yourself: `TBV_TOOLS=cursor ./scripts/install.sh`, or any comma-separated mix of
`claude`, `copilot` and `cursor`. A tool left out gets no files at all.

Already have a `~/.claude/settings.json`? The installer adds this setup's hooks and
permissions to it and keeps every value of yours; the file as it was is saved beside it
as `settings.json.bak-<timestamp>`. Re-running the installer adds nothing twice.

To see what is installed and whether it is current: `~/.tbv/scripts/tbv version`.
To upgrade: `~/.tbv/scripts/tbv update` (see
[Staying current](#staying-current)).

No jq and no admin rights? `install.sh` fetches the official jq 1.8.1 binary into
`~/.tbv/bin`, checks it against a pinned SHA-256, and the hook scripts find it
there (see [jq without admin rights](#jq-without-admin-rights)).

Windows: install [Git for Windows](https://git-scm.com/downloads/win), then run the same
clone and `./scripts/install.sh` in **Git Bash**, or work inside WSL, which is Linux. Guardrail
dependencies: `winget install jqlang.jq` and `winget install Gitleaks.Gitleaks`. Each
tool needs one setting there; see [Windows](#windows).

Then in any project:

```bash
cd your-project
claude                 # or open the project in Cursor, VS Code or the Copilot CLI
> /init-codebase       # one-time per project; asks for your lint/test/build commands
> /grill               # mandatory before any work — settles every human decision
```

After the grill, the Director dispatches the planner, shows you the slice table, and
builds. Nothing after the grill should need you unless a slice escalates.

## What's inside

| Path | What |
|---|---|
| FEATURES.md | Every feature and the folder it lives in. Start here; CI fails a file no feature covers |
| features/`<id>`/ | One folder per feature, holding its `scripts/`, `skills/`, `agents/` and `tests/` |
| scripts/ | `assemble.sh` gathers every feature folder into the flat layout below (`install.sh` and the tests use it); `install.sh` assembles, copies the result to `~/.tbv`, and sets up each tool |
| tests/ | `run.sh` runs every feature's tests, only the features you name (`tests/run.sh gate risk-gate`), every feature but those (`tests/run.sh --except gate risk-gate`), or only those your change affects (`tests/run.sh --affected`); `lib.sh` holds the shared helpers; `verify.sh` runs every feature's live `verify.sh`, built on `live.sh` (a scratch install and demo project) |

Installed layout in `~/.tbv`, assembled from the feature folders:

| Path | What |
|---|---|
| PROTOCOL.md | The protocol — the main session IS the Director. Installed as `~/.tbv/PROTOCOL.md`, copied to `~/.claude/CLAUDE.md` for Claude Code and into each project's AGENTS.md for every tool |
| agents/ | planner · tester · builder · reviewer · auditor · retro (least-privilege tools, model-per-agent) |
| skills/ | protocol-native: grill · ui-prototype · slice-planning · risk-gate · parallel-dispatch · architecture-review · learning-loop · configure-gates · test-speed · crap-hotspots · mutation-survivors · clean-diff · harden-diff · blast-radius · `/codebase-map` · brief-contract · `/init-codebase` · `/harvest` · `/create-verification-skill` · `/maintain-verification-skill` (opt-in, `/`-only: a project-local `verify-*` skill that lets the reviewer reach live-verified evidence) — plus a general engineering-practice library, a principles index (19 pstack principles, read on demand) and pstack's prose skills: unslop · technical-writing (docs/README/ADR work) (see Credits) |
| settings.json (Claude Code only, merged into `~/.claude`) | Claude Code's adapter: permission deny/ask lists + hooks on 6 events + env that keeps Claude Code on Windows in Git Bash. Copilot's and Cursor's hook files are generated by install.sh |
| context-firewall/ | `tbv` — the context firewall: artifact store, per-type compressors, retrieval, ranking, stats (Python 3.8+ stdlib, installed to `~/.tbv/context-firewall/`) |
| scripts/ | tbv (the firewall's bash entry point, `PreToolUse` rewrite and `PostToolUse` hook) · guard.sh (PreToolUse) · tbv-guard.sh (Pre/PostToolUse, SubagentStop — restores Director-only files) · claude-hook.sh (runs each `~/.claude/settings.json` hook, and stands it down when Cursor imports it beside tbv's own Cursor hooks) · lint.sh (PostToolUse) · checkpoint.sh (Stop) · session-start.sh (SessionStart) · codebase-graph.py + codemap/ + graph-viewer.html (code and workflow map of any repo, change impact, `arch` fitness check, drill-down HTML) · crap-score.py (lizard + coverage report → CRAP lines for `gate.crap`) · mutation-report.py (mutation tool report → mutant lines for `gate.mutation`) · detect-gates.py (reads a repo's manifests → the gate lines it supports today, and what each missing one needs) · gate.sh (quiet lint/types/test/build/a11y runner + diff-scoped CRAP, mutation, TODO/FIXME, no-comments and architecture-rule checks) · test-workers.sh (the per-gate worker budget behind `{workers}`, from CPUs, free memory, cgroup limits and running gates) · find-comments.sh (the comment detector behind that check) · log-event.sh (the Director's structured log.jsonl writer) · risk-gate.sh (scores each slice's risk, judges builder spawns and merges) · adopt-plan.sh · record-gate.sh · land-slice.sh (the Director's plan adoption, gate recording and merge, one call each) · approve.sh (`tbv approve`, the human's approval command — refuses inside an agent) · approve-chat.sh (`UserPromptSubmit` / Cursor's `beforeSubmitPrompt`, the same approvals typed as a chat message) · check-plan.sh (the Director's lint for a planner draft: fields, "Actor can" titles, resolvable acyclic `depends_on`, `auditor_triggers` from a fixed list, every `ui_contract` an approved contract, gates as a verdict or `skip: <reason>`) · generate-agents.sh (Copilot/Cursor agents, install-time) · fetch-jq.sh (checksum-pinned jq into ~/.tbv/bin when jq is missing, install-time) · agents-md.sh (protocol block in a project's AGENTS.md, for Cursor/Copilot) |

The workflow map's stage order is `features/protocol/workflow.json`, and the 16-task benchmark and scorecard are in `features/learning-loop/evals/`; run them before trusting the setup and again after any manifest edit.


## The loop
grill (mandatory; settles every human decision, including UI: a contract and a
clickable prototype the human approves before any slice is planned) → planner (vertical slices, all
autonomous, each with a risk assessment) → risk gate (score, class, controls; critical
stops for a human) → per slice on its own branch:
builder (minimum necessary change, test-first) → gate.sh once (incl. `scope`) → reviewer
(cold eyes + slop checklist) → auditor (security surfaces, and every high/critical slice) →
risk check (+ human approval for high/critical) → merge + tag → Director harvests the story.
Failures resolve through 3 self-healing tiers. A slice that exhausts them, hits the
budget ceiling (10 builder/reviewer/auditor calls), or fails a merge twice **escalates**:
it halts, lands in `tbv/flags/pending-review.md`, and goes back through the grill —
other slices keep going. Every 5 slices: architecture review.

## Learning loop
Every gate verdict goes into `tbv/log.jsonl` through `log-event.sh`, with the CRITICAL
critique lines and a category attached when a gate fails. Tier 3 tiebreaks, escalations
and your corrections are logged the same way. There are no memory files and reasoning
trails die with the session; this log is append-only, so the failure signal survives.

Every 5 slices, alongside architecture review (code lens), the `retro` agent reads the
log since the last retro (process lens). It only reports a failure that recurred across
two or more slices. It names the rule that let the failure through and proposes the
strongest fix: a check that fails mechanically before more manifest text. Proposals go
to `pending-review.md`; nothing is applied without you. Accepted global fixes land in
this repo; re-run `./scripts/install.sh` and the eval the proposal names. If the same category
fails in two slices before the counter comes round, `log-event.sh` prints `RETRO DUE`
and the retro runs before the next builder. Run it by hand with `/learning-loop`.

## Risk gate
Risk decides autonomy. The planner rates every slice on five dimensions (blast radius,
reversibility, security, complexity, uncertainty; 0-4 each) and names its hazards, its
minimum necessary change (`scope`: the change, the files, behavior that must not change,
regressions to watch) and its rollback. `risk-gate.sh` turns that into a 0-100 score
deterministically: round((25·blast + 25·reversibility + 25·security + 10·complexity +
15·uncertainty) / 4).

| Score | Class | Required controls (cumulative) |
|---|---|---|
| 0-20 | low | gate PASS + reviewer APPROVED (autonomous) |
| 21-40 | moderate | + reviewer evidence unit-test-verified or live-verified |
| 41-60 | elevated | + deep tests (`gate.mutation` or live-verified, else a human merge approval); builder on the session model |
| 61-80 | high | + auditor CLEARED + a human approval of the merge, bound to its patch-id |
| 81-100 | critical | + a human authorization before any build, bound to the assessment and its safeguards |

A low score can't hide a serious hazard: data-loss and destructive operations are always
critical; auth, secrets, sensitive data, money, irreversible changes and security or
reversibility rated 4 are at least high; migrations, external side effects and new
dependencies are at least elevated. Auditor triggers raise the security rating (an auth
slice is at least high). Words in a slice's criteria that suggest a hazard (delete,
password, payment…) must be declared or ruled out with a reason, or check-plan.sh fails.
Thresholds and weights can be changed in `tbv/risk-policy.json`. Only a human edits it;
agents are blocked from it, and a malformed policy fails closed. The floors can't be
configured away. See `skills/risk-gate/SKILL.md` for the rubric.

Enforcement is mechanical, not prose:
- **Before building** — guard.sh runs `risk-gate.sh check <ID> build` on every builder
  spawn: no recorded assessment, an assessment changed since it was recorded, a
  critical slice without a human authorization, a brief whose `RISK:` line names another
  class, or an economy-tier builder (`sonnet`, `fast`) on an elevated+ slice → the spawn is refused.
- **While building** — gate.sh's `scope` step fails any changed file outside
  `risk.scope.files`. The builder stops with SCOPE-EXPANSION; the Director logs it,
  re-rates the slice and records it again (`assess`). A higher class brings its controls
  (and invalidates approvals, which are tied to the assessment hash). A lower one needs a human
  `downgrade` approval, so reassessing can't be used to shed controls.
- **Before merging** — guard.sh runs `risk-gate.sh check <ID> merge` on any git command
  that would land `slice/<ID>` on main (merge, cherry-pick, rebase, pull, reset,
  update-ref, `branch -f`/`checkout -B` main, `push . x:main`). It reads the verdicts
  logged at the slice's current patch-id and the human approvals. Any gap blocks the merge.
- **Human approvals** — only `~/.tbv/scripts/tbv approve`, run by you in your own terminal. With no
  argument it walks through everything waiting on you (critical authorizations, merges,
  downgrades, UI designs). Each merge shows a change brief and the full diff
  before it asks you to approve or reject; `tbv approve <ID>` or
  `tbv approve <contract>` targets one. It refuses without a TTY or inside an agent's shell
  (CLAUDECODE set), shows you what you're approving, and appends your decision (git
  email, assessment hash, patch-id) to `.git/tbv/approvals.jsonl`. guard.sh blocks
  every agent, the Director included, from writing that ledger or running the command;
  tbv-guard.sh restores the ledger and the policy if any tool call changes them.
- **Approving from chat (Claude Code, Cursor, VS Code)** — in the chat of Claude Code,
  Cursor or VS Code you can type the same command as your message instead. A prompt hook
  (approve-chat.sh: `UserPromptSubmit` in Claude Code and VS Code, `beforeSubmitPrompt`
  in Cursor) catches it before the model sees it, so no model is involved:
  - `tbv approve` lists what is waiting on you.
  - `tbv approve S002` shows the change brief, the full diff (merges) and a 6-character
    code, a fingerprint of exactly what you were shown.
  - `tbv approve S002 3f9a1c` or `tbv reject S002 3f9a1c` records your decision
    (`"via": "chat"` in the ledger). If the slice changed after you looked, the code no
    longer matches and nothing is recorded; ask again to see the new diff.
  It works only where the message is surely yours. The hook walks up its parent
  processes to the first agent tool or editor it recognizes:
  - Claude Code: the nearest is `claude`, `CLAUDE_CODE_ENTRYPOINT` is `cli` or
    `claude-vscode` (`TBV_CHAT_ENTRYPOINTS` changes the list), not a remote session,
    and not `-p`/`--print` or SDK stream flags.
  - Cursor: the nearest is the Cursor app itself, not `cursor-agent`, `grok` or another
    CLI, and not a remote window (`CURSOR_CODE_REMOTE`). The answer is Cursor's
    `{"continue": false, "user_message": …}`. Cursor also runs `~/.claude/settings.json`
    hooks by default, so the hook answers each prompt once (keyed on `generation_id`).
  - VS Code: the nearest is the VS Code app (`code`, `Code Helper`, Insiders), not the
    Copilot CLI or a cloud agent's runner, and not a remote window (its server runs as
    `node`). The answer is `{"continue": false, "stopReason": …}`, which the Local
    target documents, plus `decision`/`reason`. The Copilot harness says a blocked
    prompt shows the hook's reason but documents no field for it; GitHub's hooks
    reference says it drops a hook file's prompt output. If it does, the diff never
    reaches you, so you never get a code and nothing can be approved: it fails safe.
    Check it once with [features/install/editor-checklist.md](features/install/editor-checklist.md).
  - On Windows the hook runs through Git Bash, whose `ps` can't see the editor's
    Windows processes, so chat approval refuses there: use the terminal command.
  A diff over 800 lines (`TBV_CHAT_DIFF_LINES`) goes to the terminal instead. Anything
  else you type passes through untouched.
- **Audit** — every assessment, reassessment, scope expansion, rollback and verdict is a
  log.jsonl line (`risk`, `scope`, `rollback` events carry score and hash); the check
  refuses a log.jsonl that no longer starts with its committed content.
  `risk-gate.sh audit <ID>` prints one slice's trail. `risk-gate.sh calibrate` lists
  slices whose class was likely too low, for the retro. It never changes thresholds.

- **Hazards from the diff** — the assessment is a prediction, so the merge check reads
  the real diff too. A changed path or added line that matches a hazard rule (an auth
  or billing path, a `.env` file, a migration, a lockfile, DROP TABLE) and is not in
  the slice's `hazards` raises its class to that hazard's floor for the merge, whatever
  the plan said or ruled out. gate.sh's `scope` line warns during the build. The rules
  are `diff_paths` and `diff_lines` in the human-only `tbv/risk-policy.json`.

The dial below adds oversight on top; it never removes a control the risk class requires.

## Contract
A slice is held to tests it did not write. Every slice in a plan carries a `contract`:
the paths of its acceptance tests and a budget of changed lines outside them, or
`"none: <reason>"` when no test can prove it.

1. The `tester` agent writes the acceptance tests on `slice/<ID>`, failing, and nothing
   else.
2. `contract.sh lock <ID>` refuses a branch that changes any other file, runs the tests
   and refuses ones that already pass, then records the hash of the test files in
   task-tree.json, logs it and commits.
3. guard.sh refuses a builder on a slice whose contract is not locked.
4. gate.sh's `contract` step and the merge check fail when a locked test changed or the
   diff is over budget.

A builder that thinks a test is wrong reports CONTRACT-DISPUTE; the tester revises the
test or upholds it, and `contract.sh lock <ID> --revise` re-locks once. A second
dispute on the same slice goes to the human.

What this does not cover: a test that encodes a wrong reading of the criteria is
enforced as written, and `red=unverified` in the lock line means no `gate.test.focus`
was configured to prove the tests failed first. The lock is a hash in task-tree.json,
which the Director can write; it stops a builder, not a Director that ignores the
protocol.

## UI prototype gate
Left alone, a builder designs UI from its training data's average: card grids, side
stripes, modals for everything, the happy path only. So UI is decided in the grill,
by the human, before planning (`ui-prototype` skill):

1. The grill classifies UI impact: **none**, **minor** (a change that follows a pattern
   the app already has) or **major** (a new screen, flow or layout).
2. Minor and major work get a contract, `tbv/ui/<feature>/contract.md`: purpose,
   hierarchy, every state (loading, empty, error, ...) with its copy, interactions,
   responsive rules, tokens and components, accessibility. Major work also gets
   `prototype.html`, one clickable file that uses the project's tokens and real copy
   and has a switcher for every state, plus screenshots at 375, 768 and 1280px.
3. You approve it yourself: `~/.tbv/scripts/tbv approve` (or `tbv approve tbv/ui/<feature>/contract.md`)
   in your own terminal. It refuses inside an agent's shell or
   without a TTY. It shows the contract and the files, then records your decision
   in `.git/tbv/approvals.jsonl`, bound to a hash of the whole folder, so
   any later edit to the contract, prototype or screenshots voids the approval.
4. Every slice that renders it carries `"ui_contract": "<path>"` (others `null`).
   `check-plan.sh` and `guard.sh` run `ui-approval.sh check` and refuse a slice whose
   contract is missing, unapproved or changed since approval; `guard.sh` also refuses
   its builder unless STANDING names `frontend-ui-engineering` and the contract path.
5. The builder builds the states with the project's real components. The reviewer
   compares each state with the approved screenshots on structure (regions, order,
   primary action, copy), not pixels: production code never matches a prototype pixel
   for pixel, so a pixel threshold against the prototype could never pass. A missing
   state or a changed hierarchy is CRITICAL.
6. `gate.a11y` (optional, see Gate commands) runs an accessibility checker on every slice.

A contract that turns out to be unbuildable goes back to the grill as a new
revision and a new approval. The builder never redesigns it.

## Autonomy dial (`tbv/project.md`)
- **supervised** (default) — every slice pauses for your approval after its gates
- **semi** — green slices merge; an escalation or an auditor finding pauses the queue
- **full** — everything green merges, flags reviewed async; sandbox/devcontainer only

At every setting, a high or critical slice still waits for your `tbv approve`.

Promotion past supervised needs a 10-slice clean streak *and* a dated passing
scorecard in `features/learning-loop/evals/` — see the promotion rule in its README.md.

## Gate commands
`gate.sh` reads one line per step from `tbv/project.md` (the configure-gates skill
writes them; see [Configured for you](#configured-for-you)):

```markdown
## Gate
- gate.lint: ruff check -q .
- gate.types: mypy src
- gate.test: python -m pytest -q
- gate.build: python -m build
```

Leave out a step your stack doesn't have — it reports SKIP. The exception is `test`:
without a `gate.test` line the gate fails, so an unconfigured project can't pass on
nothing. A project that really has no tests writes `- gate.test: none`. Two more steps are built in
and need no line; both look only at what the diff against `main` (`GATE_BASE` to
override) adds, outside `tbv/`:
- `markers` fails on an added TODO, FIXME or XXX.
- `skips` fails when the diff skips, focuses or deletes a test, so a green suite would
  not run it: `it.skip`, `test.only`, `xit`, `fit`, `@pytest.mark.skip` or `xfail`,
  `@unittest.skip`, `t.Skip`, `#[ignore]`, `@Disabled`, `@Ignore`, `[Fact(Skip = …)]`,
  or a deleted test file (a rename is fine). A conditional `skipif` passes. A skip a
  human has reviewed goes in `- gate.skips.allow: <regex>`, matched against the
  `<file>:<line>: <text>` or `<file>: deleted` line the step prints.
- `comments` fails on an added comment (see No comments below).

A third built-in, `scope`, fails a slice branch whose diff leaves the slice's approved
`risk.scope.files` (see Risk gate); it reports SKIP off a `slice/<ID>` branch or
without a task tree. A fourth, `arch`, fails an import the diff adds that breaks a rule
in `tbv/architecture.json`, or a new dependency cycle (see Codebase map); it reports
SKIP until that file exists on `main`. A fifth, `features`, fails when `FEATURES.md`
names a path that matches nothing or the diff adds a file no feature covers (see
Feature map); it reports SKIP when the repo has no `FEATURES.md`.

An optional `a11y` step runs any accessibility checker that exits non-zero on a
violation, e.g. axe over the app's pages from Playwright:

```markdown
- gate.a11y: npx playwright test tests/a11y --reporter=line
```

where each test in `tests/a11y` opens one page in each contract state and asserts
`(await new AxeBuilder({ page }).withTags(['wcag2a', 'wcag2aa']).analyze()).violations`
is empty (`@axe-core/playwright`). Without the line it reports SKIP.

Run `gate.sh test` for one step, no arguments for all thirteen; a misspelled step name is an
error, not a SKIP. Full logs land in `.gate/` (gitignored). The gate refuses to run on
uncommitted changes outside `tbv/` so `GATE: PASS @ sha=<sha> patch_id=<id>` always
describes that SHA. The patch-id hashes the diff against the base outside `tbv/`
(`none` when the diff is empty or the base is missing): a clean rebase keeps it, so
verdicts survive; any content change moves it, so verdicts go stale;
`GATE_ALLOW_DIRTY=1` overrides it for a local look.

### What counts as green
Only `gate.sh` with no arguments, on a clean checkout, gives a verdict. It ends with
`GATE: PASS` or `GATE: FAIL`, followed by `skipped=<steps>` when any step reported
SKIP, so a PASS that ran little says so. It also writes a receipt to
`.git/tbv/gate/<patch_id>`, which guard.sh keeps every agent from writing. A run of
named steps, or one under `GATE_ALLOW_DIRTY=1`, ends with `STEPS: PASS` or
`STEPS: FAIL` and writes no receipt: it is a look, not a verdict.
`record-gate.sh <ID> automated PASS` refuses a patch_id without a PASS receipt, and the
merge check refuses one too, so a pasted `GATE: PASS` line proves nothing. A later full
FAIL at the same patch_id replaces the receipt, so a flaky suite can't keep an old PASS.

### Remote CI (opt-in)
A local gate runs on one machine. When the project's CI runs elsewhere (other operating
systems, devices, a cloud), /grill asks once and records the answer in
`tbv/project.md`:

```markdown
- gate.ci: <a command that exits 0 only when every required CI job passed at {sha}>
```

or `- gate.ci: none`. TBV assumes no CI system, OS or cloud: the command is the
project's own, and `{sha}` becomes the full SHA of the `slice/<ID>` tip. Pending,
cancelled or missing jobs must exit non-zero. With a command set, the merge check
(`land-slice.sh`, and guard.sh on any merge) runs it and lists `ci` among the controls
the slice needs; push the slice branch and let its CI finish first. For example, on
GitHub with the `gh` CLI:

```markdown
- gate.ci: test "$(gh api 'repos/OWNER/REPO/commits/{sha}/check-runs?per_page=100' --jq '[.check_runs[] | select(.conclusion != "success" and .conclusion != "skipped")] | length')" = 0 && test "$(gh api 'repos/OWNER/REPO/commits/{sha}/check-runs' --jq .total_count)" -gt 0
```

Keep it a status query, not a CI run: it runs inside the merge check.

### Configured for you
The Director sets the gate up itself. It runs the configure-gates skill at
`/init-codebase`, and again the first time a gate run prints `SKIP (no gate.<step> …)`.
`detect-gates.py` reads the repo's manifests and config (pyproject.toml,
requirements, package.json and its lockfile, pom.xml, build.gradle, go.mod,
Cargo.toml) and labels each step:

```text
STACK: node (package.json, pnpm-lock.yaml)
READY  - gate.test: pnpm exec vitest run --coverage
READY  - gate.crap: python3 ~/.tbv/scripts/crap-score.py coverage/lcov.info -x '*.test.*' -x '*.spec.*' src
N/A    gate.types — plain JavaScript (no typescript with a tsconfig.json)
SLICE  gate.a11y — UI (react) without an accessibility check; add @playwright/test and @axe-core/playwright, … ⇒ - gate.a11y: …
SLICE  gate.mutation — add @stryker-mutator/core and @stryker-mutator/vitest-runner ⇒ - gate.mutation: …
IGNORE dist/ coverage/
```

- **READY** lines need nothing new: the repo already declares the tool. `--apply`
  writes them, plus `none` for steps that don't apply (`N/A`) and the `.gitignore`
  entries their output needs. The Director commits, runs the gate on main, and keeps
  only the lines that pass there. A line that finds real problems on main is dropped
  and becomes a cleanup card, so main stays green.
- **SLICE** lines need a dev dependency, config or tests in the project. They go
  through `/grill` as one tooling feature, since the Director never adds dependencies
  itself. **TOOL** lines need a machine tool (cargo-mutants, gremlins,
  gocover-cobertura, cargo-llvm-cov), with the install command. **ASK** lines are
  judgment calls, such as which stack `gate.crap` follows when there are two.
- It never changes a line a human wrote. A step you decline becomes
  `- gate.<step>: none`, and it never asks again.
- Coverage reports go into `.gate/` wherever the tool allows it (coverage.py,
  pytest-cov, Jest, Go, Rust), so they need no `.gitignore` entry. CI runs the
  detected Python lines through the real gate (`features/crap/tests/crap-stacks.sh`); the detector's
  rules for every stack are tested from sample manifests (`features/gate-setup/tests/detect-gates.sh`).

## Test speed
A slow suite costs every slice twice, since the builder and the Director each run it
in full, and every later slice too. Two optional lines keep that cost down:

```markdown
- gate.test.focus: python -m pytest -q {}
- gate.test.budget: 300
```

- **`gate.test.focus`** lets the builder run only the tests it is working on, on every
  red-green loop: `gate.sh test -- tests/test_notes.py` puts the targets where `{}` is
  (each one shell-quoted; with no `{}` they're appended). A focused run checks nothing
  else and runs on an uncommitted tree. It ends with `FOCUSED: PASS` or `FOCUSED: FAIL`,
  never `GATE:`, so it can't be passed off as a verdict. Without the line,
  `gate.sh test -- …` is an error, not a silent full-suite run.
  `gate.sh test --affected` picks the targets from [FEATURES.md](#feature-map): the
  `tests:` of each feature the change touches (committed against `GATE_BASE` or not
  yet committed), plus the features that `use` those. A changed file no feature covers
  runs every feature's tests. The full gate still runs the whole suite once before the
  slice is reported, so the scoped run speeds up the loop without dropping regression
  coverage.
- **`gate.test.budget`** is in seconds. A full test step that passes but takes longer
  prints `test PASS (612s) — over gate.test.budget (300s)`. The gate still passes,
  because the slice may not be what slowed the suite. The Director opens one
  pending-review entry and the `test-speed` skill takes it from there: measure,
  classify, grill, slice. A budget that isn't whole seconds fails before the suite runs.

### Test workers
Parallel slices each run their own gate, so a runner told to use every core (`-n auto`,
jest's default) runs once per gate and can exhaust memory. Before any step runs,
`gate.sh` sets a worker budget with `test-workers.sh`: the CPU count (capped by
any cgroup CPU quota), and the memory left after a 1 GiB reserve, at
a per-worker size. The lower of the two wins, split evenly across the gates running on
the machine at that moment, after subtracting what those gates claimed but haven't
used yet. The budget is never below 1. Memory comes from the OS's own source:

| OS (`uname -s`) | Free memory | Limits also honored |
|---|---|---|
| Linux, WSL | `/proc/meminfo` MemAvailable | cgroup v1/v2 memory limit and CPU quota, so containers and CI runners are sized by their own limit, not the host's |
| macOS | `hw.memsize`, `vm_stat` free + inactive pages | |
| FreeBSD, DragonFly | `hw.physmem`, `vm.stats.vm` free + inactive + cache pages | |
| Windows (Git Bash, MSYS2, Cygwin) | `/proc/meminfo` MemFree, else PowerShell `Win32_OperatingSystem` | |
| anything else | `/proc/meminfo` if present, else half the CPUs | |

```markdown
- gate.test: python -m pytest -q -n {workers}
- gate.workers.mb: 1536
- gate.workers.max: 8
```

- **`{workers}`** in any gate command (test, focus, build, crap, mutation, a11y)
  becomes the count, and the gate prints `workers 3 (8 CPUs, 9120 MiB free of 15890,
  1024 MiB/worker, 2 gate(s) running)` once. Use it in the runner's own flag: pytest-xdist
  `-n {workers}`, Jest `--maxWorkers={workers}`, Vitest 4+ `--maxWorkers={workers}` (1-3:
  `--minWorkers=1 --maxWorkers={workers}`, or they crash below the core count), Maven
  `-T {workers}`, Gradle `--max-workers={workers}`, Playwright `--workers={workers}`,
  Stryker `--concurrency {workers}`, PIT `-Dthreads={workers}`. detect-gates.py writes
  these flags for you, and the gate prints a `workers:` warning when jest, vitest,
  Playwright or Stryker runs without one.
- The count is also exported as `GATE_WORKERS`, `PYTEST_XDIST_AUTO_NUM_WORKERS`
  (so `-n auto` obeys it), `RUST_TEST_THREADS`, `NEXTEST_TEST_THREADS`,
  `CARGO_BUILD_JOBS` and `-p=` in `GOFLAGS`, unless the variable is already set.
- **The per-worker size is measured.** While a full `test`, `crap` or `mutation` step
  runs, the gate samples the memory of everything it started once a second (`ps`
  RSS) and stores peak ÷ workers + 25% in `.git/tbv-gate/worker-mb`, shared by every
  worktree. The next gate sizes workers by that or **`gate.workers.mb`** (default
  1024), whichever is larger, and says so: `… 1536 MiB/worker, size measured on earlier
  runs`. A lighter run lowers the stored size by a quarter at most; focused runs never
  change it. Where `ps -o rss` doesn't work (Git Bash), only `gate.workers.mb` counts.
- **An OOM kill is retried, not blamed on the code.** A step that exits 137, raises
  the cgroup's `oom_kill` count, or reports a SIGKILLed worker (`signal=SIGKILL`,
  `Killed: 9`) prints `test OOM (exit 137) — killed for memory at 4 workers; re-running
  once with 2`, re-runs at half the workers, and doubles the stored size. Killed again,
  or at one worker already, it fails with `OOM: killed for memory …, not a test
  verdict`, and the Director re-runs the gate once the other gates finish instead of
  sending it to the builder.
- **`gate.workers.max`** caps the count. `GATE_WORKERS=<n>` in the environment
  overrides the calculation, and `GATE_WORKERS_RESERVE_MB` changes the reserve.
- Running gates register a pid file in `$TMPDIR/tbv-gates-<uid>/` holding what they
  claimed (workers × size); dead entries are dropped on the next run. A gate starting
  next to another subtracts the part of that claim the other gate's processes don't
  use yet, so two gates starting seconds apart can't both size themselves against the
  same free memory. The split is fixed when a gate starts, so a gate started while two
  others run keeps its third after they finish.

The builder's rules keep new tests fast: each criterion is proven at the lowest layer
that can prove it, with at most one browser-driven test per slice; tests never wait on
a real clock; expensive setup is built once per run and reset per test. The reviewer
checks all three and, when `gate.test.focus` is set, times the slice's own tests.

## CRAP
CRAP (Change Risk Anti-Patterns) scores each function by complexity and missing
coverage: `comp² × (1 − cov)³ + comp`, where `comp` is cyclomatic complexity and `cov`
the covered fraction. A fully covered function scores its complexity; an untested one
roughly its complexity squared. The metric and the threshold of 30 come from crap4j
(Alberto Savoia and Bob Evans). Two optional lines turn it on:

```markdown
- gate.crap: python3 ~/.tbv/scripts/crap-score.py coverage.lcov src
- gate.crap.max: 30
```

- **`gate.crap`** is any command that prints one line per function:
  `<path>:<start>-<end> <score> <name>`, path relative to the repo root. Other lines
  are ignored; output with no such line at all fails the step, so a broken command
  can't pass on nothing. A line with only `<start>` counts as touched whenever its file
  is in the diff. CRLF output and backslash paths are accepted.
- The step fails only for functions the diff against `main` touches (an added line
  inside `<start>-<end>`) that score over **`gate.crap.max`** (default 30, decimals
  allowed). Existing hotspots don't block unrelated slices; the `crap-hotspots` skill
  plans them as their own slices from the architecture review or `/init-codebase`.
- It runs right after `test`, so the command can read the coverage file the test
  command just wrote; after a failed `test` it reports SKIP, since that coverage is
  stale. The full output stays in `.gate/crap.log` for the reviewer, which NITs touched
  functions over half the max.
- Any command that prints that format works. The setup ships one:
  **`crap-score.py <coverage file> [-x <glob>]... [source paths]`**. It takes each
  function's cyclomatic complexity and line range from
  [lizard](https://github.com/terryyin/lizard) (`pip install lizard`; covers Java,
  JavaScript/TypeScript/JSX/TSX, Python and ~25 more languages) and its coverage from the
  report your tests already write: LCOV, Cobertura XML, JaCoCo XML or coverage.py JSON,
  detected from the file. It needs Python 3 and lizard, and nothing else.
  - Coverage is **line** coverage over the function's own lines. It leaves out the first
    line (a Python `def` runs at import even when the body never does) and the lines of
    any function nested inside (a React component's handlers are scored on their own).
    crap4j used path coverage, so scores here can be a little lower on branchy one-liners.
  - A file the coverage report never mentions counts as untested.
  - Report paths are matched to source files by their trailing path, so absolute paths
    (Jest), Windows paths, and JaCoCo's package paths (`shop/Pricing.java`) all resolve.
  - It skips `node_modules`, `target`, `build`, `dist`, `coverage`, virtualenvs and
    `tbv/`. Add `-x` for anything else (test files that coverage leaves out).

### Per-stack setup
Every report file the test command writes must be gitignored. Otherwise the next gate
run sees an untracked file and refuses the dirty tree. On Windows, write `python` or
`py -3` in place of `python3`. CI runs the first three on every push, against sample
projects in `features/crap/tests/fixtures/`, through the real gate (`features/crap/tests/crap-stacks.sh`).
Each one must pass a change to tested code and fail an untested complexity-6 function
at CRAP 42.

| Stack | `gate.test` | `gate.crap` |
|---|---|---|
| Python: pytest + coverage.py *(CI)* | `python3 -m coverage run -m pytest -q && python3 -m coverage lcov -q -o coverage.lcov` | `python3 ~/.tbv/scripts/crap-score.py coverage.lcov src` |
| React: Vitest *(CI)* | `npx vitest run --coverage`, with `coverage: { provider: "v8", reporter: ["lcov"], include: ["src/**"] }` in vitest.config | `python3 ~/.tbv/scripts/crap-score.py coverage/lcov.info -x '*.test.*' src` |
| Java: Maven + JaCoCo *(CI)* | `mvn -q -B test`, with jacoco-maven-plugin's `prepare-agent` and its `report` goal bound to the `test` phase (see `features/crap/tests/fixtures/java/pom.xml`) | `python3 ~/.tbv/scripts/crap-score.py target/site/jacoco/jacoco.xml src/main/java` |
| Python: pytest-cov | `python3 -m pytest -q --cov=src --cov-report=lcov:coverage.lcov` | as above |
| React: Jest | `npx jest --coverage --coverageReporters=lcov` | `python3 ~/.tbv/scripts/crap-score.py coverage/lcov.info -x '*.test.*' src` |
| Java: Gradle + JaCoCo | `./gradlew test jacocoTestReport`, with `jacocoTestReport { reports { xml.required = true } }` | `python3 ~/.tbv/scripts/crap-score.py build/reports/jacoco/test/jacocoTestReport.xml src/main/java` |

The last three rows write the same report formats as the CI-tested rows. Their
commands are not run in CI.

The step is plain gate.sh, so it behaves the same under Claude Code, Cursor and
Copilot, including from PowerShell through Git Bash on Windows.

## Mutation
Coverage says a line ran. It doesn't say any test would notice if that line were wrong:
a test that calls the code and asserts nothing covers it fully. Mutation testing closes
that gap. The tool makes one small change at a time (`<` to `<=`, `+` to `-`, a return
value to its default) and runs the tests. A failing test **kills** the mutant; a mutant
every test **survives** is a bug the suite would ship. Two optional lines turn it on:

```markdown
- gate.mutation: rm -rf mutants && python3 -m mutmut run >/dev/null 2>&1 && python3 -m mutmut results --all true 2>/dev/null | python3 ~/.tbv/scripts/mutation-report.py -
- gate.mutation.min: 80
```

- **`gate.mutation`** is any command that prints one line per mutant:
  `<path>:<line> <killed|survived|timeout|no-coverage> <description>`, path relative to
  the repo root. `timeout` counts as killed and `no-coverage` as survived. A valid run
  that made no mutants prints `no-mutants`. Other lines are ignored; output with no such
  line at all fails the step, so a broken command can't pass on nothing. CRLF output and
  backslash paths are accepted.
- The score is killed ÷ all, over the mutants on lines the diff against `main` adds.
  The step fails under **`gate.mutation.min`** (whole percent, default 80) and lists
  every survivor on those lines either way, so the reviewer sees them on a pass too.
  80 rather than 100 leaves room for equivalent mutants, changes no test can catch; the
  slice explains each one with a test named for why. Survivors on lines the diff doesn't
  touch don't block it; the `mutation-survivors` skill plans them as their own slices.
- It runs after `test` and `crap`; after a failed `test` it reports SKIP. Before the
  command runs, the gate writes the diff's files to `.gate/mutation.files` and exports
  its path as `GATE_MUTATION_FILES`, and the base as `GATE_BASE`, so a tool that takes
  a file list or a diff mutates only what the slice changed. The full output stays in
  `.gate/mutation.log`.
- Mutation runs are slow: every mutant is a test run. Scope the command to the diff
  where the tool allows it, and clear the tool's cache first, since a cached verdict
  from before the slice's new tests is wrong (mutmut keeps one in `mutants/`).
- Any command that prints that format works. The setup ships one adapter:
  **`mutation-report.py <report>`**, or `-` for `mutmut results` on stdin. It reads, by
  detecting the file:
  - the shared [mutation-testing-report-schema](https://github.com/stryker-mutator/mutation-testing-elements)
    JSON (Stryker for JS/TS, .NET and Scala; Infection for PHP; Mull for C/C++), with
    absolute paths made relative to `projectRoot`
  - PIT's `mutations.xml` (Java, Kotlin), with each class's package and source file
    matched to a file in the repo
  - cargo-mutants' `mutants.out/outcomes.json` (Rust)
  - Gremlins' `--output` JSON (Go)
  - mutmut 3's `results --all true` (Python), with each mutant traced to the line it
    changes through mutmut's `mutants/` copy
  Compile errors, run errors, unviable, ignored and skipped mutants are dropped; no
  test could have judged them. It needs Python 3 and nothing else.

### Per-stack setup
Every report or cache the command writes must be gitignored, or the next gate run
refuses the dirty tree. CI runs the first row on every push, against a sample project
in `features/mutation/tests/fixtures/python/`, through the real gate (`features/mutation/tests/mutation-stacks.sh`):
it must fail tests that run the code without asserting, naming each survivor's line,
and pass tests that pin the boundary. The adapter's parsing of every format is tested
from fixtures (`features/mutation/tests/mutation-report.sh`); the other rows' commands are not run in CI.

| Stack | `gate.mutation` | Gitignore |
|---|---|---|
| Python: mutmut 3 *(CI)* | `rm -rf mutants && python3 -m mutmut run >/dev/null 2>&1 && python3 -m mutmut results --all true 2>/dev/null \| python3 ~/.tbv/scripts/mutation-report.py -`, with `[tool.mutmut] source_paths = ["src/"]` in pyproject.toml and pytest's `testpaths` set so it skips the copy in `mutants/` | `mutants/` |
| JS/TS: StrykerJS | `npx stryker run --reporters json && python3 ~/.tbv/scripts/mutation-report.py reports/mutation/mutation.json` | `reports/`, `.stryker-tmp/` |
| Java: Maven + PIT | `mvn -q -B test-compile org.pitest:pitest-maven:mutationCoverage -DoutputFormats=XML -DtimestampedReports=false && python3 ~/.tbv/scripts/mutation-report.py target/pit-reports/mutations.xml` | `target/` |
| Rust: cargo-mutants | `git diff "$GATE_BASE...HEAD" > .gate/diff.patch; cargo mutants --in-diff .gate/diff.patch; case $? in 0\|2\|3) python3 ~/.tbv/scripts/mutation-report.py mutants.out/outcomes.json ;; *) exit 1 ;; esac` (exit 2 and 3 mean survivors and timeouts, which the gate judges) | `mutants.out*/` |
| Go: Gremlins | `gremlins unleash --diff "$GATE_BASE" --output .gate/gremlins.json && python3 ~/.tbv/scripts/mutation-report.py .gate/gremlins.json` | |

The step is plain gate.sh, so it behaves the same under Claude Code, Cursor and
Copilot, including from PowerShell through Git Bash on Windows.

## Codebase map
`/codebase-map` (or `python3 ~/.tbv/scripts/codebase-graph.py build`) maps any
repository from its committed tree into `.gate/graph.json` and a self-contained
`.gate/graph.html`. It's regenerated on demand and never committed, so it can't drift.

- **Code lens.** Folder → file → function for every tracked text file. Links are
  parsed imports (Python, JS/TS, Go, Java/Kotlin), references (a script, config or CI
  file naming another file), and mentions (docs naming a file; shown, never a
  dependency). Complexity is measured by lizard, estimated for shell, and reported as
  not measured elsewhere. Also: churn (git log, 90 days), test reach or measured
  coverage (`--coverage`, any format crap-score.py reads), and cycles. Every highlight
  says why, with numbers ("`make_response()` has complexity 16 and the file changed 3
  times in 90 days").
- **It says what it saw.** The SEEN line splits the repo by how it was read (imports
  parsed vs references scanned; complexity measured, estimated, not measured, n/a) and
  warns when more than 30% of the code has no complexity measure. A map that can't see
  a repo says so instead of looking clean.
- **Facts, with evidence.** Stack (languages, manifests at any depth, monorepo
  signals), dependencies split runtime / dev / optional per manifest, entry points,
  environment variables (from templates, and as read in code), CI, containers,
  security and lint config, intent docs, comment TODOs (production and tests apart)
  and the most-changed files. What it can't establish is a `[TODO]`. What needs a
  person is an `[ASK USER]`: env vars read but not documented, and paths docs name
  that exist nowhere. `/init-codebase` turns these into an onboarding brief, kept in
  the conversation and never written to disk, whose questions open the first
  `/grill`.
- **Workflow lens.** Wherever a repo holds a Claude Code setup (`agents/`, `skills/`,
  `commands/`, hooks in `settings.json`, at the root or in `.claude/`), the map adds a
  lens for it: stages → agents, skills and commands → hooks → scripts → functions. For
  tbv itself, `features/protocol/workflow.json` declares the stage order (grill → plan → risk → dispatch →
  build → gate → review → audit → merge → harvest → every 5 slices, with the loops),
  and the build verifies it. A ref that doesn't exist, or an agent, skill or command
  nothing reaches, fails the build. CI runs that check on the assembled install, so the
  file can't drift from the setup.
- **Change impact.** `codebase-graph.py impact --base main` prints a CHANGE IMPACT block:
  dependents, tests in reach, docs mentioning the change, setup components touched,
  cycles, and an estimated regression risk. The reviewer's blast-radius pass starts
  from it, then greps for what the map can't see.
- **Fitness rules.** Boundaries the human settles in `/grill` go in
  `tbv/architecture.json`:

  ```json
  {"no_new_cycles": true,
   "forbid": [{"from": "src/domain/**", "to": "src/infra/**", "why": "ADR-004"}]}
  ```

  gate.sh's `arch` step reads the rules from `main` (a slice can't relax them on its
  branch) and fails only on violations the diff introduces. `forbid` covers imports
  plus script and config references; `no_new_cycles` covers import cycles, so a message
  string never fails a slice.
- **Architecture review** runs the map first; its flags seed the review's candidates,
  which are confirmed by the deletion test before they become cards.
- **Limits:**
  - Name references find literal paths and names, not string-built ones. Path aliases,
    dynamic imports and DI wiring are invisible.
  - Callers are per file, not per function.
  - Shell complexity is an estimate.
  - Large repos make large pages (Django: 5,600 files, a 24 MB HTML file, about 14 s).
  - Flags are signals for a human or reviewer to judge, not gate failures. Only
    explicit rules fail the gate.

## Feature map
`FEATURES.md` at the repo root says where each feature lives, for people and for every
agent tool. It is committed, written by hand, and checked, so it can't drift:

```markdown
## checkout - Checkout
A shopper pays for their cart and gets an order confirmation.
- code: src/checkout/
- tests: tests/checkout/
- docs: docs/checkout.md
- verify: verify/checkout.sh
- uses: cart, payments
```

- **Shape.** One `## <id> - <Name>` per feature, a one-line behaviour, then `code:`,
  `tests:`, `docs:`, `verify:` (comma-separated paths; a folder ends in `/`; `*` and
  `**` globs; a `#section` after a file is allowed) and `uses:` (other feature ids).
- **Every tracked file belongs to a feature**, except `tbv/` and `FEATURES.md`. Files
  no feature owns go in a `project` entry; code several features use, in `shared`.
- **Check.** `codebase-graph.py features [--base main]` fails on a malformed or duplicate
  entry, a path that matches nothing, a `uses` naming an unknown feature, and a file the
  change adds that no feature covers. Files that predate the change only warn, so an
  adopted repo isn't blocked. gate.sh's `features` step runs it; this repo's CI runs it
  without a base, so every file here is mapped (this repo's map is [FEATURES.md](FEATURES.md)).
- **In the loop.** /init-codebase creates the map (and drafts an existing codebase's
  features from the codebase map). The grill names the feature each piece of work
  belongs to and, on a new project, settles a folder-per-feature layout. Every slice
  carries `feature`, which check-plan.sh checks against the map. The builder updates the
  entry in the same diff (`FEATURES.md` is always inside the slice's scope), the reviewer
  checks it, harvest records each story's feature, and architecture review flags
  features spread across many folders.
- **Scoped tests.** `codebase-graph.py features --paths tests --affected [--base main]` prints the
  test paths of the features a change touches and of the features that use them;
  `gate.sh test --affected` runs them mid-loop (see `gate.test.focus`), and
  `tests/run.sh --affected [base]` does the same for this repo. The full suite still
  runs once before merge.
- **Live verification.** A feature's `verify:` script exercises it end to end through
  its real entry point (the running app, the CLI, the API): it starts what it needs,
  checks what a user would see, cleans up and exits non-zero on failure. Tests prove the
  code; a verify script proves the shipped thing works. `verify-features.sh` runs every
  feature's script, or with `--affected` those of the features a change touches and their
  dependents, printing one line per script and a `VERIFY:` verdict (logs in
  `.gate/verify/`). The reviewer runs the affected ones on every slice, the builder extends
  a feature's script when it changes what the feature does, and /create-verification-skill
  writes the first ones. A check that needs a device, a cloud account or real credentials
  is opt-in, settled in the grill. In this repo each feature's `verify.sh` installs TBV
  into a scratch home for Claude Code, Copilot and Cursor (`tests/live.sh`) and drives the
  feature the way those tools do: the guard hooks from each tool's installed config, chat
  approvals through each tool's prompt hook, and a slice from plan to landing.
  `tests/verify.sh` runs them, and CI runs them on Linux, macOS and Windows.

## No comments
No codebase built with this setup carries comments: no line comments, block comments,
docstrings or doc comments. Names, types and small functions say *what*. A *why* the
code can't say — a vendor quirk, an editor's payload format, a legal rule — goes where
it can't silently rot:
- **a test named for the constraint** (strongest: undo the constraint and it fails,
  and its name says why) — this repo's own tests are the example, e.g. "guard blocks a
  force push sent as Copilot's run_in_terminal"
- **an ADR** in `tbv/decisions/` for a decision with a load-bearing rationale
- **the commit message**, found through `git blame`

Machine-read directives aren't comments and stay: shebangs, encoding cookies, lint and
type suppressions (`# noqa`, `// eslint-disable-next-line`, `# shellcheck disable`,
`@ts-expect-error`), build tags (`//go:build`), bundler annotations (`/*#__PURE__*/`),
and SPDX/copyright lines. Write them bare — the reason goes in the commit message.

`find-comments.sh` enforces it. It knows Python, shell, Ruby, JS/TS, Go, Rust,
the C and JVM families, PHP, CSS/SCSS, SQL, Lua, Haskell, YAML/TOML/HCL, Dockerfiles,
Makefiles and HTML/XML/Vue/Svelte, and it steps over strings, template literals,
heredocs and raw strings. File types it doesn't know pass; the reviewer checks what
the gate can't parse. Two optional project.md lines:

```markdown
- gate.comments.skip: migrations/ alembic/versions/
- gate.comments.directives: ^my-tool:
```

`skip` takes path prefixes for generated code; `directives` adds a regex for a tool
directive the gate doesn't know. In an adopted codebase only added lines are checked:
existing comments stay until a slice rewrites those lines.

## Token budget
Where the protocol spends tokens, and what keeps it down:
- **Test output** — the biggest avoidable cost. Every check runs through `gate.sh`,
  which prints one line per step and a ≤ 30-line failure excerpt; full logs stay in
  `.gate/`. The full gate runs once per slice (Director), not three times.
- **Subagent cold starts** — no bookkeeping agent: the Director records gates and
  harvests the story itself; the planner reads the codebase for decomposition so the Director's long-lived context
  doesn't; agents get file paths, not pasted contents.
- **Model choice** — builder drops to the economy tier for small slices; reviewer is economy (`sonnet` in Claude Code; Cursor and Copilot agents keep the session model).
- **Always-loaded text** — the protocol is kept small (rarely-needed procedure
  lives in on-demand skills like parallel-dispatch) and is inert outside a TBV project.
- **Resume** — the SessionStart hook injects live slices, git status and leftover
  worktrees in one go; git and task-tree.json are the only resume state.

These are design estimates, not measurements. To measure, run eval E1 against two
manifest commits and compare cost and token counts.

## Context firewall
Shell output that slips past `gate.sh` (diffs, searches, logs, installs, ad-hoc test
runs) goes through the context firewall. Two hooks handle it:
- a `PreToolUse` hook wraps simple, already-allowed noisy commands in `tbv run`, so
  failing runs are compacted too
- a `PostToolUse` hook catches everything else that succeeds

Claude Code runs both. Copilot runs the `PostToolUse` one, replacing a successful
shell call's result. Cursor runs the `PreToolUse` one, rewriting a simple command; its
`postToolUse` can't replace shell output. For the rest, the generated agents and the
AGENTS.md block tell the agent to run a noisy command as
`~/.tbv/scripts/tbv run -- <command>`, which compacts it the same way. `gate.sh` output
is compact under every tool.

The full stdout/stderr is kept as an artifact in `<repo>/.tbv/`. The model gets a compact, deterministic
view instead:
- failing tests with their assertion lines
- every changed line of a diff
- search matches grouped by file
- diagnostics, with repeats collapsed

The view starts with a `[tbv] <type> | <artifact id> | …` header. Omitted parts are named
along with the flag that fetches them (`~/.tbv/scripts/tbv artifact <id> --failure 2`,
`--file`, `--lines`, `--raw`). Source code is never compressed. `gate.sh` failure
excerpts use the same compressors. The firewall fails open: if anything goes wrong, the
model sees the raw output. It needs Python 3.8+ and nothing else. Details, modes,
configuration and how to measure it: [features/context-firewall/README.md](features/context-firewall/README.md).

## Safety model
Two layers, because no pattern match over shell text can be complete (a variable, a
glob or a script file hides what a command does):

**1. guard.sh — blocks before the call runs** (PreToolUse, every tool; fails closed when
jq is missing, the payload isn't JSON, or a field has the wrong type).
- It matches both the raw command and a normalized one: quotes and backslashes stripped,
  lowercased (macOS and Windows resolve `RM` to `rm`), `/bin/rm` → `rm`, `rm.exe` → `rm`,
  a drive path like `C:\Users` or `C:/` → an absolute path, and git's global options
  (`-C dir`, `-c k=v`, `--git-dir`…) removed. So `g""it -C . reset --hard` and
  `rm -rf C:/` are caught.
- Blocked: Claude Code's settings.json Bash denies, repeated here because Cursor and Copilot never
  read that file (`git reset --hard`, `git clean -f`, force pushes, `sudo`,
  `chmod 777`, DROP/TRUNCATE), plus remote branch deletion (`--delete`, `:branch`,
  `--mirror`), `git checkout/restore .`, forced checkouts, `stash drop/clear`,
  deleting main, history rewrites (`filter-branch`/`filter-repo`) and `--no-verify`.
- Recursive `rm`, and `find -delete`/`-exec rm`, on `/`, an absolute path, `~`, `.`, `..`
  or a `$VARIABLE` are blocked, however the flags are spelled or ordered. Relative
  `rm -rf ./build` stays allowed there (settings.json still denies it under Claude Code).
- Anything that hides the real command is blocked: a pipe into a shell, `eval`, a
  command substitution run as the command, `sh -c` with a substitution, and a
  destructive git command whose arguments contain a `$variable`.
- Secret files (`.env*` except `.example/.sample/.template/.dist`, `*.pem`, `*.key`, ssh
  keys, `secrets/`) are blocked for every tool and in shell commands, including Cursor's
  `beforeReadFile`, and so are shell globs that could reach one (`.env*`, `.en?`,
  `config/.e*`; a plain `*` skips dotfiles and stays allowed). `cp .env.example .env`
  and `.gitignore` edits stay allowed.
- Subagents (identified by the hook's `agent_id`) can't Write/Edit/NotebookEdit
  task-tree.json or log.jsonl; matching is
  case-insensitive, for macOS and Windows. A subagent shell command that mentions tbv/
  at all must be plainly read-only (`cat`, `grep`, `jq`, `git diff/log/show`… with no
  redirect, substitution or `--output`), and log-event.sh is off limits.
- A builder, reviewer or auditor spawn (Agent or Task tool) whose prompt lacks any of
  the brief-contract headers (GOAL, SCOPE, ACCEPTANCE, VERIFY, FORBIDDEN, REPORT,
  STANDING, each at the start of a line) is refused, naming the missing ones.
- In a project with tbv/task-tree.json, a builder spawn needs a `SLICE: <ID>` line
  naming a slice there. When that slice's `auditor_triggers` is non-empty, the brief's
  STANDING must name the harden-diff skill; a slice without the field fails closed.
- The risk gate (see Risk gate): builder spawns and every git route that lands a
  `slice/<ID>` on main run `risk-gate.sh check`. No agent may write
  `.git/tbv/approvals.jsonl`, `tbv/risk-policy.json` or tbv-guard's snapshot
  store (`.git/tbv-guard-state/`), or run `tbv approve` (approve.sh) or
  `tbv-guard.sh`. Subagents may not run `risk-gate.sh`.
  A file tool's path is checked as given and again with `.`, `..`, doubled slashes and
  symlinks resolved; a shell word is resolved against the hook's cwd (following any
  `cd` in the command) and globs are matched per path component, so
  `.git/tb*/approvals?jsonl`, `cd .git && tee -a tbv/app*` and a
  symlink to `.git` are all refused. In a TBV project an agent may also not allocate
  a pseudo-terminal or scrub its environment (`script`, `expect`, `unbuffer`, `socat`,
  python `pty`, `pexpect`, any mention of `CLAUDECODE`, `CURSOR_AGENT`, `COPILOT_AGENT` or `TBV_AGENT`, `env -i`): those are how a
  process passes for a human at tbv approve.
- The reviewer's Chrome tools (claude-in-chrome navigate and tabs_create) may only open
  http(s) on localhost, 127.0.0.1, [::1], *.local, *.localhost or *.test; userinfo,
  numeric-IP spellings, non-ASCII hosts and whitespace or control characters are refused.
  Run claude-in-chrome in a dedicated, signed-out Chrome profile all the same.

**2. tbv-guard.sh — undoes what got through, by content, not by syntax.** Human-only
files (the approvals ledger and `tbv/risk-policy.json`) are restored after any tool
call that changed them, the Director's included. A human's edits to the risk policy
between calls are kept. The ledger is stricter: only tbv approve
moves its snapshot, so a line that turns up between calls (a background job finishing
after its tool call returned) is undone before the next call runs, and the Director is
told. A human who edits the ledger by hand runs `tbv-guard.sh --human-snapshot` in
their own terminal afterwards. It also snapshots
the main checkout's task-tree.json and log.jsonl (in `.git/`, at
session start and after each Director call that may touch them). After every subagent
tool call, and when a subagent stops, any change to those files is restored from the
snapshot and the subagent is told. A
change that turns up during a Director call that shouldn't touch tbv/ is reported to
the Director and then accepted as theirs. gate.sh adds the worktree case: a slice branch
that changes those files fails the gate before a squash-merge carries it into main.

tbv approve refuses when an agent marker is set (CLAUDECODE,
CURSOR_AGENT, COPILOT_AGENT, TBV_AGENT), when stdin/stdout
aren't a terminal, and when any ancestor process is Claude Code, the Copilot CLI or cursor-agent (checked with `ps`;
skipped where `ps -o` is unavailable, as in Git Bash).

What this still doesn't stop: code the agent writes to a file and then runs (a script or
a test can do anything the user can — including detaching from Claude Code's process
tree, allocating a pseudo-terminal, unsetting CLAUDECODE and driving tbv approve, or
rewriting tbv-guard's snapshot together with the file it guards), a path built at run
time from `$variables`, and the narrow window where a subagent's write
lands while a Director call that touches tbv/ is in flight. A human approval is
therefore as strong as the sandbox it runs in. Every approval in the ledger names the
approver's git email, so read the ledger (`risk-gate.sh audit <ID>`) before trusting a
merge you didn't watch. Commands still run as
you, so run `autonomy: full` only in a sandbox.

Also:
- reviewer/auditor have no write tools at all; the planner's Write is scoped to its
  draft by its manifest (and the hooks above)
- Checkpoints auto-commit only on `slice/*` branches (main is always green)
- gitleaks scan before every checkpoint commit
- `autonomy: full` is only legal in a sandbox; new projects start `supervised`

## Staying current
`install.sh` records what it installed in `~/.tbv/tbv.version` (the commit,
its date, the clone it came from) and a hash of every file it put in place in
`~/.tbv/tbv.manifest`. At the start of every session, in any project, the
session-start hook compares that record with reality and tells the agent to tell you,
in one line, when:

| It says | Meaning | Fix |
|---|---|---|
| `outdated` | The clone has newer commits than the install: you pulled and didn't install | `./scripts/install.sh` in the clone |
| `update available` | The remote is ahead of the clone | `~/.tbv/scripts/tbv update` |
| `modified` | An installed file was edited or deleted since the install | `./scripts/install.sh` in the clone |
| `too old for this project` | The project's `tbv/project.md` pins a newer harness (`- harness: <date> (<commit>)`) | `~/.tbv/scripts/tbv update` |

`tbv update` fast-forwards the clone and runs its `install.sh`; it refuses a clone with
uncommitted changes. Nothing updates on its own: these scripts are the guardrails, so
new code reaches them only when you run the command.

The remote is asked at most once a day, with a 5-second limit, and the answer is cached
in `~/.tbv/tbv.remote`. `TBV_OFFLINE=1` turns that question off;
the other three checks are local.

**A machine with no install** has no hook to notice it, so the project carries that
check: /init-codebase adds a SessionStart hook to the project's `.claude/settings.json`
that speaks only when `~/.tbv/scripts/harness.sh` is missing, and names the
repository to clone. That covers a teammate's laptop and a fresh cloud container. For
cloud sessions, put the clone and `./scripts/install.sh` in the environment's setup script so
the harness is there before the session starts.

Limits: the check knows nothing about a clone that was deleted or installed from a
tarball (`tbv version` says so; sessions stay quiet). Hooks this setup later drops stay
in a merged `settings.json` until you remove them.

## Tools
tbv is one install with an adapter per tool. Everything that does the work lives in
`~/.tbv`: `PROTOCOL.md`, `agents/` (the source manifests), `skills/`, `scripts/`,
`context-firewall/`, the version record. Each tool then gets only what it needs to find
those, in the format it reads:

| | Claude Code | Copilot in VS Code | Copilot CLI | Copilot cloud agent | Cursor |
|---|---|---|---|---|---|
| Protocol | `~/.claude/CLAUDE.md` | project AGENTS.md | project AGENTS.md | project AGENTS.md | project AGENTS.md |
| Agents | `~/.claude/agents/` | `~/.copilot/agents/` | `~/.copilot/agents/` | `.github/agents/` (opt-in) or the runner's `~/.copilot/agents/` | `~/.cursor/agents/` |
| Skills | `~/.claude/skills/` | `~/.copilot/skills/` | `~/.copilot/skills/` | the runner's `~/.copilot/skills/` | `~/.cursor/skills/` |
| Hooks | `~/.claude/settings.json` | `~/.copilot/hooks/tbv.json` | `~/.copilot/hooks/tbv.json` | `.github/hooks/tbv.json` | `~/.cursor/hooks.json` |
| Director | the main session | the `orchestrator` agent | the `orchestrator` agent | the `orchestrator` agent | the main session |
| Economy model tier | `sonnet` | session model | session model | session model | session model |
| Shell output compaction | hooks (automatic) | `PostToolUse` hook for successful calls, else `tbv run --` (the agents are told) | same as VS Code | same as VS Code | `preToolUse` rewrite of simple commands, else `tbv run --` |
| Blocks a subagent's tbv/ write up front | yes | no (restored after) | no (restored after) | no (restored after) | yes (Cursor sends no `agent_id`, so a subagent is known from `subagentStart` to `subagentStop`) |

Every script reads all of these tools' hook payloads; the named tests in
`features/install/tests/install.sh` pin each mapping. Hook formats change faster than this file: if a
hook doesn't fire, check the tool's current hook docs against the file install.sh wrote.

The protocol names its model tier, not a model: `economy` in `agents/*.md` and in the
builder routing rule. `generate-agents.sh claude` turns it into `sonnet`; Cursor and
Copilot agents run on the session model. guard.sh refuses a builder spawn on any
economy-tier name (`economy`, `sonnet`, `haiku`, `fast`, `mini`, `nano`, `flash`, `lite`)
for an elevated-or-higher slice.

### Claude Code
`install.sh` copies the protocol to `~/.claude/CLAUDE.md` (a differing file is backed
up first), generates `~/.claude/agents/`, copies the skills and merges hooks and
permissions into `~/.claude/settings.json`; the hooks call `~/.tbv/scripts/`. Hook and
permission syntax evolves: if a hook doesn't fire, check the Claude Code docs
(docs.claude.com) and adjust the settings.json patterns. Only here do the context
firewall's hooks rewrite and compact shell output on their own, because only Claude
Code lets a PostToolUse hook replace what the model sees.

### GitHub Copilot in VS Code
VS Code now has two session targets. **Local**, which the notes below were first
written against, is deprecated and will be removed by February 2027; the **Copilot**
harness (the runtime the Copilot CLI uses) replaces it. `~/.copilot/hooks/tbv.json` works
for both: its PascalCase event names select the snake_case, VS Code-compatible payload
in the Copilot harness, which reports Claude tool names (`Bash`, `Read`, `Edit`, `Agent`)
that guard.sh already reads. Under the Copilot harness, session-start.sh answers with
top-level `additionalContext`, and lint.sh and tbv-guard.sh report through
`additionalContext` instead of exit 2, which there only warns you, not the agent.
Settings that configure only Local: `chat.useClaudeHooks`, `chat.hookFilesLocations`,
and the orchestrator's `agents:` roster (the Copilot harness ignores it and delegates
through its `task` tool).

- Hooks → `~/.copilot/hooks/tbv.json` (PascalCase events, including `UserPromptSubmit`
  for chat approval, absolute script paths, a 60 s timeout), which both session targets
  load with no setting to flip. Leave
  `chat.useClaudeHooks` off: with it on, VS Code also runs the `~/.claude/settings.json`
  hooks and every script fires twice. The scripts read VS Code's own tool names and
  payloads: `run_in_terminal`, `send_to_terminal` and `create_and_run_task` (its
  `task.command` plus `task.args`), camelCase `filePath`, every file in
  `multi_replace_string_in_file` and `apply_patch`, and `runSubagent`'s `agentName`
  and `model` for the brief and risk checks. VS Code has no matchers, so `lint.sh` skips
  read-only tools itself and never reformats a file the agent only read.
  `session-start.sh` answers with `hookSpecificOutput` JSON (what Local reads) and
  top-level `additionalContext` (what the Copilot harness reads).
- Agents → `~/.copilot/agents/*.agent.md`, plus an `orchestrator` agent that plays the
  Director and dispatches the others as subagents (its `agents:` roster is generated
  from `agents/`). Tools are mapped to VS Code's sets (`read`, `edit`, `search`,
  `execute`, `agent`); if a generated agent is missing terminal access, check the tool
  name in the `#` tools picker and fix `map_tools` in `features/install/scripts/generate-agents.sh`.
- Skills → `~/.copilot/skills/`.
- Protocol → the project's AGENTS.md (see [AGENTS.md](#agentsmd)).

Limits under the Local target (checked against VS Code's source, not just its docs;
GitHub's hooks reference says the Copilot harness adds `PostToolUseFailure` and puts
`agent_id` in subagents' payloads, which tbv.json doesn't use yet). Local has no
`PostToolUseFailure`, so
tbv-guard.sh only restores human-only files after a tool call that succeeded (guard.sh
still refuses the commands up front). Subagents run the same hooks, but the payloads
carry no `agent_id`, so the subagent-only blocks in guard.sh can't tell a subagent's
call from the Director's; tbv-guard.sh still reports any tbv/ change the Director
didn't make. On Windows VS Code runs hook commands through Windows PowerShell, so the
hooks file calls Git Bash as `& '…\bin\bash.exe' '…/guard.sh'; exit $LASTEXITCODE`; CI
runs it exactly that way. Workspace Trust and `chat.useHooks` (on by default) must allow
hooks.

With Claude Code installed too, VS Code reads `~/.claude/agents`, `~/.claude/skills` and
`~/.claude/CLAUDE.md` as well, so agents and skills are listed twice and the protocol
loads twice in a TBV project. Turn off `chat.useClaudeMdFile` to stop paying for the
protocol twice; nothing is lost, since every TBV project carries AGENTS.md.

### GitHub Copilot CLI
The CLI reads the same `~/.copilot/` folders as VS Code: the agents, the skills and
`hooks/tbv.json`. The hooks file is written so both accept it: `version: 1`, PascalCase
event names (which make the CLI send the VS Code-shaped payload the scripts already
read), `command` and `timeout`, and on Windows a `powershell` command beside VS Code's
`windows` one. guard.sh also knows the CLI's lowercase tool names (`bash`, `view`,
`grep`, `glob`, `task`) and answers a blocked PreToolUse with
`{"permissionDecision": "deny", …}` on stdout as well as exit 2 and the reason on
stderr. Start the Director with the `orchestrator` agent.

This path is written from GitHub's hooks reference and has not been run against a live
CLI: run `git push --force` in a scratch repo once and confirm the block before you
rely on it.

### GitHub Copilot cloud agent
The cloud agent runs on a GitHub Actions runner and sees nothing in your home directory,
so what it needs is committed to the project. In the project, run:

```bash
~/.tbv/scripts/cloud-agent.sh            # add --with-agents for .github/agents/
git add .github && git commit -m "chore: set up tbv for the Copilot cloud agent"
```

It writes:
- `.github/workflows/copilot-setup-steps.yml`: the `copilot-setup-steps` job clones tbv
  at the commit you have installed and runs `TBV_TOOLS=copilot ./scripts/install.sh` on the
  runner, so gate.sh, the scripts, the agents and the skills are there before the agent
  starts.
- `.github/hooks/tbv.json`: the same scripts on the same events. On the runner each hook
  runs `~/.tbv/scripts/<script>`; if tbv is missing there (the setup step failed), every
  tool call is blocked instead of running unguarded. On a machine that already has
  `~/.copilot/hooks/tbv.json` the project hooks do nothing, so no script runs twice, and
  on a teammate's machine without tbv they do nothing either.
- with `--with-agents`, `.github/agents/*.agent.md`. Leave it out if the runner's
  `~/.copilot/agents/` is enough for you: VS Code lists agents from both places, so
  committing them shows each agent twice locally.

Both files must be on the default branch. What the cloud agent can't do: get a human
approval (tbv approve needs a person at a terminal), so a high or
critical slice, or one that needs a UI approval, waits for you. The tbv repository must
be one the runner can clone over HTTPS; for a private fork, give the workflow a token
and pass `--source`. Like the CLI path, this is written from GitHub's docs and has not
been run in a live cloud session.

### Cursor
- `~/.cursor/agents/*.md`: the agents with Cursor's `readonly` flag (Cursor ignores a
  `tools:` allowlist, so this is what keeps the reviewer and auditor from editing).
  `model: inherit` throughout.
- `~/.cursor/skills/`: the skills.
- `~/.cursor/hooks.json`: `preToolUse`, `beforeShellExecution` and `beforeReadFile` →
  guard.sh with `failClosed: true` (a crash or timeout blocks instead of allowing;
  answers with Cursor's allow/deny JSON), so file writes, deletes and `Task` spawns are
  checked as well as shell and reads. `preToolUse`, `postToolUse`, `postToolUseFailure`
  and `subagentStop` → tbv-guard.sh. `postToolUse` → lint.sh, whose errors come back
  to the agent as `additional_context`; `afterFileEdit` → lint.sh as well, for
  formatting. `stop` → checkpoint.sh, `sessionStart` → session-start.sh,
  `beforeSubmitPrompt` → approve-chat.sh (chat approval). An existing
  hooks.json of your own is never overwritten; the new one lands next to it as
  `hooks.json.new-<timestamp>`.
- Protocol → the project's AGENTS.md. Cursor has no file-based global rules.

Cursor also runs `~/.claude/settings.json` hooks while its "Include third-party Plugins,
Skills, and other configs" toggle is on (the default). Those hooks go through
`claude-hook.sh`, which stands down for a Cursor payload (it carries `cursor_version`)
when `~/.cursor/hooks.json` is tbv's, so each script runs once. Without tbv's Cursor
hooks file they run as Cursor's only guardrails.

Cursor has a reported bug where `sessionStart`'s `additional_context` never reaches the
agent. The protocol covers it: an agent with no `--- git reality check ---` section in
its context runs `~/.tbv/scripts/session-start.sh </dev/null` and resumes from that.

Not supported yet:
- **Cursor's docs moved.** cursor.com/docs now redirects to the Grok Build docs
  (docs.grok.com/build/agents-window). The Agents Window (the editor) reads everything
  above unchanged. The Terminal UI (`grok`, which replaces the old `cursor-agent` CLI)
  reads `.cursor/hooks.json` and `.claude/settings.json` hooks too, but sends camelCase
  fields (`hookEventName`, `toolName`, `toolInput`) that these scripts don't read yet,
  so guard.sh can't see what it is checking there. It also reads subagents from
  `~/.grok/agents/`, not `~/.cursor/agents/`. Until it is supported, run tbv's Cursor
  workflow in the editor. The old `cursor-agent` CLI never read `~/.cursor/agents/`.

## Windows
Every script is bash, so on Windows the setup runs in Git Bash (from
[Git for Windows](https://git-scm.com/downloads/win)) or in WSL. WSL is Linux and needs
nothing below. CI runs the whole test harness on Windows (Git Bash) and macOS
(`/bin/bash` 3.2) as well as Linux.

- **Install** from Git Bash, from a fresh clone: `.gitattributes` keeps the scripts LF,
  and an older clone checked out with Git's default CRLF line endings can't run them.
- **Your projects** can stay CRLF. gate.sh strips the `\r` that Git for Windows leaves
  on every `gate.*` line in `tbv/project.md`.
- **jq** from winget is a native `jq.exe`, which ends every output line with `\r\n`.
  `jq-text.sh` detects that once per script and strips the `\r`, so IDs,
  hashes, patch-ids and paths from jq compare equal (it keeps jq's exit status).
- **No admin rights, or winget blocked:** see
  [jq without admin rights](#jq-without-admin-rights); `install.sh` does it for you.
- **Claude Code** uses Git Bash for its Bash tool when Git for Windows is installed. Set
  the path explicitly, since hooks have been reported to fall back to cmd.exe without it.
  In `~/.claude/settings.json`:
  `"env": {"CLAUDE_CODE_GIT_BASH_PATH": "C:\\Program Files\\Git\\bin\\bash.exe"}`.
  This setup's settings.json also turns Claude Code's PowerShell tool off
  (`CLAUDE_CODE_USE_POWERSHELL_TOOL: "0"`): guard.sh reads PowerShell too, but the
  settings.json deny rules and the context firewall's rewrite match the Bash tool.
- **Copilot in VS Code** runs agent commands in PowerShell unless its chat terminal is
  set to Git Bash:
  `"chat.tools.terminal.terminalProfile.windows": {"path": "C:\\Program Files\\Git\\bin\\bash.exe"}`.
- **Cursor**'s agent runs PowerShell on Windows whatever your default terminal is (per
  Cursor's forum; its Legacy Terminal Tool setting is the reported workaround).
  Cursor also starts hook commands through PowerShell, which hands a `.sh` file to
  Windows to open and shows its "pick an app" dialog. So on Windows `install.sh` writes
  each Cursor hook as a PowerShell command that calls Git Bash, and the Claude Code hooks
  Cursor imports from `~/.claude/settings.json` start with `bash`. The context firewall
  rewrites Cursor's simple commands on Windows into PowerShell form,
  `& '<python.exe>' '<home>\.tbv\context-firewall\tbv.py' run --origin hook <command>`,
  and leaves any command with PowerShell quoting or splatting (`' " @ , % ^`) alone.
- **From PowerShell**, a script goes through Git Bash. The generated Cursor and Copilot
  agents and the AGENTS.md block tell the agents how. CI runs this form from PowerShell 7
  and Windows PowerShell 5.1:
  `& "$env:ProgramFiles\Git\bin\bash.exe" -c '~/.tbv/scripts/gate.sh test -- tests/test_notes.py'`

guard.sh reads PowerShell and cmd as well as bash, since Cursor's agent always uses
PowerShell: recursive `Remove-Item` (and its `rm`, `ri`, `del`, `rd` aliases), `rd /s`,
`del /s`, `Get-ChildItem … | Remove-Item` on a drive root, `~`, `$env:` or `%VAR%`,
`Format-Volume`, `format d:`, `Stop-Computer`, `Invoke-Expression`/`iex` and
`powershell -EncodedCommand` are refused like their bash forms. The Claude Code hooks
Cursor imports start with `bash`, which from PowerShell is WSL's bash or missing; they
fail open there and Cursor's own hooks file runs the guardrails.

### jq without admin rights
Every hook script sources `jq-text.sh`, which looks in `~/.tbv/bin` when no
jq is on `PATH`. A jq already on `PATH` always wins, so a package-manager jq takes
over as soon as you install one. `install.sh` fills that folder when jq is missing:
`fetch-jq.sh` downloads the official jq 1.8.1 release for Linux, macOS (amd64,
arm64) or Windows (amd64), refuses it unless its SHA-256 matches the one pinned in the
script and it runs, and saves it as `~/.tbv/bin/jq` (`jq.exe` on Windows). Behind a
proxy that blocks GitHub, download the matching file from
github.com/jqlang/jq/releases yourself, save it under that name, and re-run
`install.sh` so it writes the Copilot and Cursor hook files that need jq.

## AGENTS.md
Cursor and every Copilot surface read a project's `AGENTS.md`; Claude Code reads
`~/.claude/CLAUDE.md`. `/init-codebase` runs `~/.tbv/scripts/agents-md.sh`,
which writes `~/.tbv/PROTOCOL.md` into AGENTS.md between
`<!-- skeletoncrew:protocol:begin … -->` and `<!-- skeletoncrew:protocol:end -->`.
Anything else in the file is yours and is never touched. The session-start hook rewrites
the block whenever the installed protocol changes, so upgrades propagate — commit the diff.

Every CRAP rule sits where all the tools read it: gate.sh, the generated agents,
and the protocol block; a skill is named by its path under `~/.tbv/skills/` so a tool
without a skill loader can open it.

## Scripts
Installed to `~/.tbv/scripts/` (`cloud-agent.sh` and `generate-agents.sh` write into a tool's or a project's folder). Each one lives in its feature's `scripts/` folder
and its behavior is pinned by a named test in that feature's `tests/` (`FEATURES.md` says
which feature). The `*-stacks.sh` tests run real Python, React, Java and mutmut projects
through the gate and need those toolchains, so `tests/run.sh` leaves them to CI.

| Script | Usage | What it does |
|---|---|---|
| crap-score.py | `crap-score.py <coverage file> [-x <glob>]... [paths]` | Prints `<path>:<start>-<end> <score> <name>` per function for `gate.crap`: lizard complexity joined with LCOV, Cobertura, JaCoCo or coverage.py JSON line coverage. Unknown report format or missing lizard exits non-zero. |
| codebase-graph.py | `codebase-graph.py build [--rev R] [--days N] [--coverage F] [--rules F] [--out D]` · `impact (--base R \| <files>…)` · `check --rules F --base R` · `features [--base R]` · `features --paths tests\|verify [--affected] [--base R]` | Entry point for the `codemap/` package. `build` writes `graph.json` + `graph.html` (from graph-viewer.html) to `.gate/` and prints a ≤ 20-line summary with the SEEN breakdown, exiting 1 when a setup's workflow.json has errors; `impact` prints the CHANGE IMPACT block; `check` exits 1 listing each forbidden dependency or new import-cycle edge HEAD adds over the base, and backs gate.sh's `arch` step; `features --paths tests\|verify` prints every feature's test or verify paths, and with `--affected` only those of the features a change touches, committed or not, and of their dependents. Reads committed trees only (`git cat-file`), except `--paths`, which reads the working tree. Bad usage exits 2. |
| mutation-report.py | `mutation-report.py <report \| ->` | Prints `<path>:<line> <killed\|survived\|timeout\|no-coverage> <description>` per mutant for `gate.mutation`, or `no-mutants`: reads mutation-testing-report-schema JSON, PIT XML, cargo-mutants outcomes.json, Gremlins JSON, or mutmut 3 results (`-` for stdin). Unknown format exits non-zero. |
| gate.sh | `gate.sh [lint\|types\|test\|build\|a11y\|crap\|mutation\|markers\|skips\|comments\|scope\|contract\|arch ...]` or `gate.sh test -- <targets>` or `gate.sh test --affected` | Refuses a dirty tree (`GATE_ALLOW_DIRTY=1` overrides), an unknown step, or a missing `gate.test`. With `-- <targets>`, runs only those tests through `gate.test.focus` and ends `FOCUSED:`, never `GATE:`; `--affected` takes the targets from FEATURES.md for the features the change touches. Named steps, or a dirty tree under `GATE_ALLOW_DIRTY=1`, end `STEPS:`; only a full clean run ends `GATE:` (with `skipped=` for any SKIP) and writes the receipt in `.git/tbv/gate/`. Fails a diff that skips, focuses or deletes tests (`skips`). Flags a passing test step slower than `gate.test.budget`. Fails a function the diff touches whose `gate.crap` score is over `gate.crap.max`, and a diff whose added lines' mutants score under `gate.mutation.min`. Runs the gate one line per step, a ≤ 30-line failure excerpt (`GATE_EXCERPT_LINES`), full log in `.gate/<step>.log`. Exit 0 all pass, 1 otherwise. From a worktree that predates project.md, it reads the main checkout's. |
| find-comments.sh | `find-comments.sh --base <ref>` or `find-comments.sh <file>...` | Prints `path:line: text` for every comment added since `<ref>`, or in the given files. Exit 1 when it finds one, 2 on bad usage. |
| log-event.sh | `log-event.sh <ID\|-> <event> <verdict> [--sha S] [--patch-id P] [--evidence E] [--attempt N] [--score 0-100] [--hash H] [--category C]... [--signal TEXT]...` | Appends one JSON line to the main checkout's `tbv/log.jsonl`. Events include `risk`, `scope` and `rollback`. Up to 5 signals of 200 chars. Unknown events, categories or evidence rungs, or a score outside 0-100, exit 1 and list the valid ones. Prints `RETRO DUE` when a category recurs across slices. |
| contract.sh | `contract.sh lint <plan>` · `lock <ID> [--revise]` · `check [ID] [--ref REF]` | The slice contract. `lint` checks every plan slice has `{tests, budget}` or `"none: <reason>"` (check-plan.sh runs it). `lock` hashes the acceptance tests on `slice/<ID>` after confirming they fail and that nothing else changed, writes `contract.locked`, logs a `contract` event and commits. `check` (gate.sh's `contract` step, and the merge check) fails on a changed test or a diff over budget; exit 3 means the slice has no contract. |
| adopt-plan.sh | `adopt-plan.sh [ID]...` · `--discard` | The Director's plan adoption in one call: re-runs check-plan.sh on tbv/plan-draft.json, refuses a picked slice whose `depends_on` stays behind in the draft or an ID already live, appends the slices to task-tree.json, runs `risk-gate.sh assess` on each, deletes the draft and commits. `--discard` deletes a rejected draft. |
| record-gate.sh | `record-gate.sh <ID> <self_review\|automated\|reviewer\|auditor> <verdict\|'skip: <reason>'> [--gate-line LINE] [log-event.sh options]` | One gate verdict in one call: sets the slice's gate in task-tree.json, appends the log.jsonl line (sha and patch_id read from gate.sh's result line), and commits both. Refuses a verdict the gate can't give, one that contradicts the gate line, or an automated PASS with no gate.sh PASS receipt at its patch_id, before writing anything. |
| land-slice.sh | `land-slice.sh <ID> [-m MESSAGE]` | The merge in one call, from the main checkout: `risk-gate.sh check <ID> merge`, a `git merge-tree` conflict check that leaves main untouched, squash-merge, tag `<ID>-done`, gate 5 and status `done` in task-tree.json, `merge done` with the CONTROLS line in log.jsonl, a bookkeeping commit, then the branch and worktree removed. guard.sh runs the merge check on the command too, and blocks subagents from all three scripts. |
| risk-gate.sh | `risk-gate.sh lint\|table <plan>` · `score [file\|-]` · `show\|assess\|audit <ID>` · `check <ID> build\|merge` · `scope [ID]` · `pending` · `calibrate` | Scores a slice's `risk` (0-100, class, floors, controls) the same way every time. `assess` records it in log.jsonl; `check` exits 1 listing every missing control and ends `RISK: PASS\|FAIL`; at merge, a gate PASS needs gate.sh's receipt, and a `gate.ci` command must report CI green at the slice tip; `scope` backs gate.sh's step; `pending` feeds the SessionStart hook. Exit 2 (fail closed) without jq or on a malformed `tbv/risk-policy.json`. |
| approve.sh | `tbv approve [<ID> \| tbv/ui/<slug>/contract.md]` | The human's approvals. Refuses without a TTY, with an agent marker set (CLAUDECODE, CURSOR_AGENT, COPILOT_AGENT, TBV_AGENT) or under a Claude Code, Copilot CLI or cursor-agent process. With no argument it lists every pending critical authorization, merge (once the other controls pass), downgrade and unapproved UI design, skipping ones already denied; with an ID or contract it offers that item, denied or not. Shows a change brief (title, acceptance criteria, scope, hazards) and the assessment; for a merge, the full diff (paged; `d` shows it again) and the controls; for UI, the contract and the folder's files. Asks y (approve), n (reject), s/Enter (skip) or q (quit); records each decision in `.git/tbv/approvals.jsonl`, bound to the assessment hash, patch-id or folder hash. |
| approve-chat.sh | `UserPromptSubmit` hook | Chat approvals in Claude Code: answers `tbv approve`, `tbv approve <ID or contract>` and `tbv approve\|reject <ID or contract> <code>` typed by the human, blocking the message so the model never sees it. Refuses outside an interactive session (entrypoint not `cli`/`claude-vscode`, remote, or `-p`/SDK flags). The code is a fingerprint of the item (assessment hash, patch-id or folder hash), so a change after review voids it. |
| approve-lib.sh | sourced | Shared by approve.sh and approve-chat.sh: finds pending items, writes the ledger. |
| ui-approval.sh | `ui-approval.sh check\|hash <contract>` | Read-only. `check` prints `UI: APPROVED … by <email>` (exit 0) only when the latest ledger decision for that contract is an approval of the folder as it is now; otherwise `UI: NOT APPROVED` with the reason and the command to run (exit 1). Behind check-plan.sh and guard.sh. |
| guard.sh | PreToolUse hook (every tool) | Exit 2 blocks the call and feeds the reason back. Fails closed without jq or on a malformed payload. Understands Claude Code, Copilot in VS Code and the CLI (their own tool names; a PreToolUse block also prints a `permissionDecision: deny` answer; an unknown tool carrying a command is treated as a shell call) and Cursor (`beforeShellExecution` and `beforeReadFile`, answered with allow/deny JSON). See Safety model. |
| tbv-guard.sh | PreToolUse, PostToolUse, PostToolUseFailure, SubagentStop hook; `tbv-guard.sh --snapshot` | Restores task-tree.json and log.jsonl in the main checkout when a subagent changes them (exit 2 tells it why); warns the Director about unexplained changes. Snapshots live in `.git/tbv-guard-state/`. Claude Code names the subagent in each payload, Cursor from `subagentStart` to `subagentStop`; under Copilot, changes are restored after the call. |
| lint.sh | PostToolUse hook | Formats the edited file, exit 2 with lint errors. Reads Claude Code's `file_path`, Copilot's `filePath` and Cursor's top-level `file_path`; Cursor ignores the exit code, so there errors surface at the gate. |
| checkpoint.sh | Stop hook | Commits progress on `slice/*` branches only (never main, a feature branch or a detached HEAD), inside worktrees too. Scans with `gitleaks git --staged` (v8.19+) or `gitleaks protect --staged` (older) and aborts on a finding. |
| harness.sh | `harness.sh status` · `check` · `require [dir]` · `update` · `pin` · `project-hook` · `stamp <source>` (`tbv version` and `tbv update` call it) | The install's version record. `stamp` (run by install.sh) writes the commit, its date and the source clone to `~/.tbv/tbv.version` and a hash per installed file to `tbv.manifest`. `check` prints nothing when the install matches its clone, the remote (asked once a day) and the manifest, else one line per problem with the command that fixes it. `require` compares the install with a project's `harness:` pin. `pin` prints that line; `project-hook` prints the project-level hook that reports a machine with no install. `update` fast-forwards the clone and re-runs its install.sh. |
| session-start.sh | SessionStart hook | Injects live slices, slices the risk gate is holding, git status and leftover worktrees (plus a one-line migration hint while tbv/memory or tbv/handoffs exists; deletes nothing); plain text, or `{"additional_context": ...}` for Cursor. Refreshes the AGENTS.md protocol block. |
| agents-md.sh | `agents-md.sh [project-dir]` | Writes the protocol into the project's AGENTS.md between its markers; leaves everything else in the file alone. |
| cloud-agent.sh | `cloud-agent.sh [--with-agents] [--source URL] [--ref COMMIT] [project-dir]` | Writes what Copilot's cloud agent reads from a repository: `.github/workflows/copilot-setup-steps.yml` (installs tbv at the installed commit), `.github/hooks/tbv.json` and, with `--with-agents`, `.github/agents/`. Keeps a workflow or hooks file of your own and puts tbv's beside it as `.tbv-new`. Refuses a source the runner can't clone. |
| generate-agents.sh | `generate-agents.sh <claude\|copilot\|cursor> [dest]` | Emits derived agents (always overwritten, never hand-edit). Claude Code gets the manifests with the economy tier turned into `sonnet`. Copilot gets an `orchestrator` whose roster is every agent in `agents/`; it isn't called "director" because that name means the main session. |
| detect-gates.py | `detect-gates.py [--apply] [repo root]` | Prints the repo's stacks and one line per gate step: SET, READY, N/A, ASK, SLICE or TOOL, with the proposed command. `--apply` appends READY lines (and `none` for N/A) to the Gate section of tbv/project.md and the needed entries to .gitignore. It never edits an existing line, and a second run changes nothing. Exit 1 when `--apply` finds no tbv/project.md. |
| fetch-jq.sh | `fetch-jq.sh <dest-dir> [--url U --sha256 HEX]` | Downloads the official jq 1.8.1 binary for this OS into `<dest-dir>`, installs it only when its SHA-256 matches the pinned one (or the one given with `--url`) and it runs, and prints its path. Exit 1 with nothing installed otherwise. `install.sh` runs it when jq is missing. |
| validate-manifests.sh | `validate-manifests.sh` | Checks agent and skill frontmatter, and that PROTOCOL.md's Agents table matches `agents/`. |
| verify-features.sh | `verify-features.sh [--affected]` | Runs every `verify:` script in FEATURES.md, or with `--affected` those of the features the change against `GATE_BASE` (default main) touches and of their dependents. One `verify PASS\|FAIL <script> (Ns)` line each, a ≤ 30-line log tail on a failure, full logs in `.gate/verify/`, then `VERIFY: PASS\|FAIL — k of n` (exit 0 or 1), or `VERIFY: none` when no feature in scope has a script. |

## Iterating
This repo IS your dotfiles for all three tools.
Edit a feature's files under `features/<id>/`, re-run ./scripts/install.sh, re-run the evals, commit. The setup
improves as you use it. Re-running install.sh also regenerates
`~/.claude/agents/`, `~/.copilot/agents/` and `~/.cursor/agents/` from whatever's currently in `features/*/agents/` — that output is pure
derived content, never hand-edit it directly.
The protocol is inert in any directory without a `tbv/` — including this
repo — so editing the setup itself doesn't put the agent into Director mode.
Any edit to a script must keep `tests/run.sh` green — the guardrails are
the last line of defense, so they are the one place tests are non-negotiable.
This repo follows its own no-comments rule; CI runs `find-comments.sh` over every
script (test fixtures aside, since they are comment samples on purpose).

## Credits
The overall approach here — a skills-and-agents setup for Claude Code, driven
by ADRs, gates, and an autonomy dial — was learned from
[Matt Pocock's skills](https://github.com/mattpocock/skills). The general
engineering-practice skills under `skills/` (frontend-ui-engineering,
security-and-hardening, code-review-and-quality, and others not specific to
this protocol's own tbv/ workflow) are sourced from
[Addy Osmani's agent-skills](https://github.com/addyosmani/agent-skills).
Several mechanisms are learned from
[Lauren Tan's pstack](https://github.com/backnotprop/pstack): the brief
contract and refuse-to-spawn rule, SHA- and patch-id-keyed gate verdicts with
an evidence ladder, plan linting, skip-with-reason, and the throughput
checkpoint before parallel waves. Skills imported or adapted from pstack
(blast-radius, the verification skills, principles, unslop and
technical-writing) are used under MIT; each folder carries pstack's LICENSE.
Thanks to all of them for making this work public.

The codebase map's facts and onboarding brief (stack and dependency detection, env
templates against env reads, CI, container and security signals, intent vs reality, and
the `[TODO]` / `[ASK USER]` evidence discipline) take their ideas from GitHub's
[acquire-codebase-knowledge](https://github.com/github/awesome-copilot/tree/main/skills/acquire-codebase-knowledge)
skill (MIT). They were reimplemented on the map, and no code was copied.
