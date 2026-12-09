# 0.1.0 acceptance

English | [中文](acceptance-0.1.0.zh.md)

What the release's own acceptance conditions require, and what has been proven
for each one.

## Scope

This document fixes one milestone's release gate: the four acceptance conditions
`PLAN.md` states for 0.1.0, the evidence that meets each, and the gaps that do
not, at the granularity of one acceptance condition per row.

It does not state any component's internal contract — those live in each
component's own reference document — and it does not fix any design decision,
which belongs in `PLAN.md` or the design documents. It is not a general testing
guide: the method for walking an acceptance block is in the
`eutopia-release-verification` skill, and this document only records the result
of applying it to this release. It does not describe releases other than 0.1.0.


## The block, verbatim

From `PLAN.md` §0.1.0, `**Acceptance.**`:

1. One command completes a task that needs several tool calls
2. A session persists and resumes after a restart
3. Context compacts when it exceeds the window, and the task continues afterwards
4. The sandbox refuses a write outside the working directory

## Evidence

| # | Condition | Status | Evidence |
|:--|:--|:--|:--|
| 1 | One command completes a task that needs several tool calls | ✅ met | `make acceptance` — the scripted model asks for a tool, receives its result, asks twice more from what it learned, then concludes; 4 requests, 3 tool results, conclusion `(concluded "three calls, one conclusion")`. Verified as a real test by three deliberate breakages, each failing with exit 2: one tool call only, a mismatched conclusion, and a raised result threshold |
| 2 | A session persists and resumes after a restart | ✅ met | `make acceptance` — first process interrupted at the first `continue`, record stored, read from disk by a second process which finishes the task; the record holds `task` and `tool-result`, and the first process's tool result appears in the messages the second process sends. Verified by two breakages: replacing the load with a fresh empty record, and searching the messages for text that never existed — both fail with exit 2 |
| 3 | Context compacts when it exceeds the window, and the task continues afterwards | ❌ **not met — functional gap, not a test gap** | see below |
| 4 | The sandbox refuses a write outside the working directory | ✅ met | `make contract` in `eutopia-execution` — a real `sh` under `bwrap` writes `$HOME/eutopia-outside-write.txt`; `Read-only file system`, exit 1, no file created |

## Gap: acceptance 3

**What the contract says.** `eutopia-context/docs/reference/compaction.md`:
*"Deciding when to compact | The caller."* `pressure.md` gives the meter; the
caller decides. The window is a configuration value, not a constant.

**What exists.** `eutopia-context` implements both halves: `pressure` estimates
a request's cost against a surface's size and a model's window (13/13
assertions green), and `compact!` replaces a caller-chosen range of the surface
with a summary (same suite). Both are correct against their own contracts.

**What is missing.** The caller. `eutopia`'s `agent-loop.scm` carries `window`
as a value handed to the model layer (lines 74, 179, 196) and nothing else:
there is no surface measurement, no pressure reading, no `compact!` call, and
`eutopia` does not depend on `eutopia-context` at all. `session-projection`
ships in the core repository and is not used by the loop.

**Consequence.** The condition cannot be met by writing a test. A test that
passed here would be measuring something other than the loop, because the loop
does not compact. The task does not "continue afterwards" — it ends when the
window is full.

**Why it is a gap rather than a deferral.** `PLAN.md` lists `eutopia-compaction`
in 0.1.0's batch 4, and the release's stated purpose is *"a real agent task:
accept a task, call a model, run terminal commands, compact context, produce a
result."* Compaction is in the definition of the release, not an extension of it.

**Decision pending.** Either the loop gains the caller (measure the surface,
read the pressure, choose the range, compact, continue) or `PLAN.md` moves
compaction to 0.2.0 and this release's stated purpose is amended to match. The
decision is the user's; until it is made, acceptance 3 stays open.

## Also observed, not an acceptance condition

- **Acceptance 1 originally passed for the wrong reason.** The check that shipped
  drove a single tool call and a conclusion. That is the loop working, not a task
  that *needs several* tool calls — the condition would have held for a task that
  needed one. The check now drives three, and the original one was left in place
  because it tests something different and true: that a run can reach a conclusion
  at all.
- **`check-that` was not the problem it was suspected of being.** It is already a
  macro, and its failures are counted and abort the run. What made a hand-edited
  failing assertion report `passed: 8 failed: 0` was Guile's compiled `.go`
  sitting beside the source: `make acceptance` ran the stale one. The target now
  clears the cache first. A test whose failure cannot be observed is not a test,
  so the harness had to be proved to fail before any of its passes meant anything.
- `sandbox-wait` captures stdout only. The `Read-only file system` message
  reached the terminal rather than `status`'s `output`, so a refusal is visible
  to a reader of the log but not to a caller inspecting the result. Worth
  fixing; not one of the four conditions.
