# Features

Where each TBV feature lives. Read this before searching the code. Every tracked file belongs to at least one feature; `codebase-graph.py features` checks it in CI and in the gate.

## protocol - Protocol and agents
The Director's rules and the six agents it dispatches: planner, tester, builder, reviewer, auditor and retro.
- code: PROTOCOL.md, agents/, workflow.json, skills/brief-contract/
- tests: tests/run-tests.sh
- docs: README.md#the-loop
- uses: guardrails, gate, risk-gate

## install - Install and tool adapters
One install in `~/.tbv`, with an adapter for Claude Code, GitHub Copilot and Cursor.
- code: install.sh, settings.json, scripts/generate-agents.sh, scripts/agents-md.sh, scripts/cloud-agent.sh, scripts/fetch-jq.sh, scripts/jq-text.sh, .github/workflows/bundle.yml
- tests: tests/run-tests.sh
- docs: README.md#tools, README.md#windows, docs/editor-checklist.md

## session - Session start and harness pin
Resume context at session start, and a warning when the install is outdated or too old for the project.
- code: scripts/session-start.sh, scripts/harness.sh
- tests: tests/run-tests.sh
- docs: README.md#staying-current
- uses: install

## guardrails - Guardrail hooks
Hooks that block destructive commands, keep Director-only files intact, lint edits and checkpoint work on the slice branch.
- code: scripts/guard.sh, scripts/vault-guard.sh, scripts/lint.sh, scripts/checkpoint.sh
- tests: tests/run-tests.sh
- docs: README.md#safety-model

## context-firewall - Context firewall
Compacts long command output for the agent and keeps the full output retrievable.
- code: context-firewall/, scripts/tbv
- tests: context-firewall/tests/
- docs: README.md#context-firewall

## gate - Gate
One quiet run of lint, types, tests, build and the built-in diff checks that gives a slice its verdict and receipt.
- code: scripts/gate.sh, scripts/record-gate.sh, scripts/test-workers.sh, scripts/find-comments.sh, skills/clean-diff/, skills/test-speed/
- tests: tests/run-tests.sh, tests/fixtures/comments/
- docs: README.md#gate, README.md#test-speed, README.md#no-comments

## gate-setup - Gate setup
Finds the gate commands a repo supports and proves each one.
- code: scripts/detect-gates.py, skills/configure-gates/
- tests: tests/detect-gates.sh
- uses: gate

## crap - CRAP scores
Scores the functions a diff touches by complexity and coverage.
- code: scripts/crap-score.py, skills/crap-hotspots/
- tests: tests/crap-score.sh, tests/crap-stacks.sh, tests/fixtures/crap/
- docs: README.md#crap
- uses: gate

## mutation - Mutation testing
Turns a mutation tool's report into the gate's mutant lines.
- code: scripts/mutation-report.py, skills/mutation-survivors/
- tests: tests/mutation-report.sh, tests/mutation-stacks.sh, tests/fixtures/mutation/
- docs: README.md#mutation
- uses: gate

## risk-gate - Risk gate
Scores each slice's risk and requires the controls its class needs before build and merge.
- code: scripts/risk-gate.sh, skills/risk-gate/
- tests: tests/run-tests.sh
- docs: README.md#risk-gate
- uses: approvals

## contracts - Test contracts
Locks a slice's acceptance tests before the build so a builder can't weaken them.
- code: scripts/contract.sh
- tests: tests/run-tests.sh
- docs: README.md#contract

## approvals - Human approvals
`tbv approve`, from a terminal or typed in chat, with a change brief and the full diff.
- code: scripts/approve.sh, scripts/approve-chat.sh, scripts/approve-lib.sh
- tests: tests/run-tests.sh

## ui-prototype - UI prototype gate
A UI contract and a clickable prototype a human approves before any UI slice is planned.
- code: scripts/ui-approval.sh, skills/ui-prototype/
- tests: tests/run-tests.sh
- docs: README.md#ui-prototype-gate
- uses: approvals

## planning - Grill and planning
Settles every human decision, then turns the spec into vertical slices and adopts them.
- code: skills/grill/, skills/slice-planning/, skills/user-story/, scripts/check-plan.sh, scripts/adopt-plan.sh
- tests: tests/run-tests.sh
- uses: risk-gate, ui-prototype

## landing - Landing and harvest
Merges a green slice, records its last gate and turns it into a story.
- code: scripts/land-slice.sh, skills/harvest/, skills/parallel-dispatch/
- tests: tests/run-tests.sh
- uses: risk-gate, gate

## onboarding - Project onboarding
Sets up a project's vault, gate lines and AGENTS.md.
- code: skills/init-codebase/
- uses: gate-setup, codebase-map, install

## codebase-map - Codebase map and feature map
The generated code and workflow map, change impact, architecture rules and the feature map check.
- code: scripts/codebase-graph.py, scripts/codemap/, scripts/graph-viewer.html, skills/codebase-map/, skills/blast-radius/, skills/architecture-review/
- tests: tests/codebase-graph.sh
- docs: README.md#codebase-map

## learning-loop - Learning loop
Logs every verdict and turns failures that recur across slices into proposed fixes.
- code: scripts/log-event.sh, skills/learning-loop/, evals/
- tests: tests/run-tests.sh
- docs: README.md#learning-loop

## verification - Verification skills
A project-local skill that lets the reviewer drive the real app, and its upkeep.
- code: skills/create-verification-skill/, skills/maintain-verification-skill/
- tests: tests/run-tests.sh

## enterprise-skills - Enterprise skills
Production practices a builder applies to the slices that need them.
- code: skills/resilience/, skills/observability/, skills/deploy-readiness/, skills/audit-and-privacy/

## engineering-library - Engineering library
General engineering and writing skills read on demand.
- code: skills/api-and-interface-design/, skills/code-review-and-quality/, skills/context-engineering/, skills/debugging-and-error-recovery/, skills/deprecation-and-migration/, skills/frontend-ui-engineering/, skills/git-workflow-and-versioning/, skills/harden-diff/, skills/incremental-implementation/, skills/performance-optimization/, skills/principles/, skills/security-and-hardening/, skills/shipping-and-launch/, skills/technical-writing/, skills/unslop/, scripts/validate-manifests.sh
- tests: tests/run-tests.sh

## project - Project setup
Repository files no single feature owns.
- code: README.md, LICENSE, .gitattributes, .gitignore, .github/workflows/ci.yml, docs/redesign.md
