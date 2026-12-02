# Features

Where each TBV feature lives. Read this before searching the code. Each feature is one folder, `features/<id>/`, holding its `scripts/`, `skills/`, `agents/` and `tests/`; `assemble.sh` gathers them into the flat `~/.tbv` layout the tools load. Every tracked file belongs to a feature; `codebase-graph.py features` checks it in CI and in the gate.

## protocol - Protocol and agents
The Director's rules and the six agents it dispatches: planner, tester, builder, reviewer, auditor and retro.
- code: features/protocol/
- docs: README.md#the-loop
- uses: guardrails, gate, risk-gate

## install - Install and tool adapters
One install in `~/.tbv`, with an adapter for Claude Code, GitHub Copilot and Cursor.
- code: features/install/, install.sh, assemble.sh
- tests: features/install/tests/
- docs: README.md#tools, README.md#windows, features/install/editor-checklist.md

## session - Session start and harness pin
Resume context at session start, and a warning when the install is outdated or too old for the project.
- code: features/session/
- tests: features/session/tests/
- docs: README.md#staying-current
- uses: install

## guardrails - Guardrail hooks
Hooks that block destructive commands, keep Director-only files intact, lint edits and checkpoint work on the slice branch.
- code: features/guardrails/
- tests: features/guardrails/tests/
- docs: README.md#safety-model

## context-firewall - Context firewall
Compacts long command output for the agent and keeps the full output retrievable.
- code: features/context-firewall/
- tests: features/context-firewall/tests/
- docs: README.md#context-firewall

## gate - Gate
One quiet run of lint, types, tests, build and the built-in diff checks that gives a slice its verdict and receipt.
- code: features/gate/
- tests: features/gate/tests/
- docs: README.md#gate, README.md#test-speed, README.md#no-comments

## gate-setup - Gate setup
Finds the gate commands a repo supports and proves each one.
- code: features/gate-setup/
- tests: features/gate-setup/tests/
- uses: gate

## crap - CRAP scores
Scores the functions a diff touches by complexity and coverage.
- code: features/crap/
- tests: features/crap/tests/
- docs: README.md#crap
- uses: gate

## mutation - Mutation testing
Turns a mutation tool's report into the gate's mutant lines.
- code: features/mutation/
- tests: features/mutation/tests/
- docs: README.md#mutation
- uses: gate

## risk-gate - Risk gate
Scores each slice's risk and requires the controls its class needs before build and merge.
- code: features/risk-gate/
- tests: features/risk-gate/tests/
- docs: README.md#risk-gate
- uses: approvals

## contracts - Test contracts
Locks a slice's acceptance tests before the build so a builder can't weaken them.
- code: features/contracts/
- tests: features/contracts/tests/
- docs: README.md#contract

## approvals - Human approvals
`tbv approve`, from a terminal or typed in chat, with a change brief and the full diff.
- code: features/approvals/
- tests: features/risk-gate/tests/, features/install/tests/

## ui-prototype - UI prototype gate
A UI contract and a clickable prototype a human approves before any UI slice is planned.
- code: features/ui-prototype/
- tests: features/ui-prototype/tests/
- docs: README.md#ui-prototype-gate
- uses: approvals

## planning - Grill and planning
Settles every human decision, then turns the spec into vertical slices and adopts them.
- code: features/planning/
- tests: features/planning/tests/
- uses: risk-gate, ui-prototype

## landing - Landing and harvest
Merges a green slice, records its last gate and turns it into a story.
- code: features/landing/
- tests: features/landing/tests/
- uses: risk-gate, gate

## onboarding - Project onboarding
Sets up a project's vault, gate lines and AGENTS.md.
- code: features/onboarding/
- uses: gate-setup, codebase-map, install

## codebase-map - Codebase map and feature map
The generated code and workflow map, change impact, architecture rules and the feature map check.
- code: features/codebase-map/
- tests: features/codebase-map/tests/
- docs: README.md#codebase-map

## learning-loop - Learning loop
Logs every verdict and turns failures that recur across slices into proposed fixes.
- code: features/learning-loop/
- tests: features/learning-loop/tests/
- docs: README.md#learning-loop

## verification - Verification skills
A project-local skill that lets the reviewer drive the real app, and its upkeep.
- code: features/verification/
- tests: features/verification/tests/

## enterprise-skills - Enterprise skills
Production practices a builder applies to the slices that need them.
- code: features/enterprise-skills/

## engineering-library - Engineering library
General engineering and writing skills read on demand.
- code: features/engineering-library/
- tests: features/engineering-library/tests/

## project - Project setup
Repository files no single feature owns.
- code: README.md, LICENSE, .gitattributes, .gitignore, .github/, docs/redesign.md, tests/
- tests: tests/run.sh
