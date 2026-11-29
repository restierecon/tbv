# Separate Before Serializing Shared State

When two actors (threads, processes, agents, request handlers, parallel slices) write the same mutable state, first ask whether they actually need the *same* state. Usually they don't: each one needs its own copy, its own key, its own file. Give them that, and the race is gone, along with the lock. Coordinate only the state that is truly shared, and then let exactly one writer own it.

**Why:** A lock, a mutex, or a retry loop serializes contention; it doesn't remove it. Every serialized write is a place to deadlock, a queue that slows under load, and a bug that shows up only under concurrency, where tests rarely look. Splitting the state makes the problem disappear instead of managing it.

**The pattern:**
- Per-actor state: per-worker temp dirs, per-request objects, per-test databases or ports, per-slice branches and worktrees
- Partition by key: each actor owns a disjoint slice of the data (sharding, one file per id) instead of all of them editing one blob
- Append, don't update: actors write separate entries (an append-only log, one row per event), and one reader folds them into a view
- Single writer, enforced in structure: when the state is truly shared, one actor owns writes and the rest send it messages. The ownership lives in code (a guard, a permission, a single module that exports the mutator), not in a comment asking callers to behave

**The test:**
1. List every actor that writes this state. If the list has one entry, stop: there's no problem.
2. For each pair, do they need to see each other's writes? If not, split the state.
3. For what remains, who is the one writer, and what stops anyone else writing? If the answer is "convention," it isn't enforced.

**In this setup:** parallel slices get their own branch and worktree for exactly this reason. `vault/task-tree.json` and `vault/log.jsonl` are shared, so only the Director writes them, and `vault-guard.sh` enforces that rather than trusting the agents.
