# 0.4.0 acceptance

English | [中文](acceptance-0.4.0.zh.md)

What the release's acceptance conditions require, and the evidence for each.

## Scope

This document fixes one milestone's release gate: the acceptance conditions `PLAN.md` states
for 0.4.0, and the evidence that meets each, at the granularity of one condition per row.

It does not state any component's internal contract — those live in each component's own
reference document — and it does not fix design decisions.

## The block

From `PLAN.md` §0.4.0, `**Acceptance.**`:

1. A subagent is created, controlled and reclaimed, leaving no process behind after the parent
   task ends
2. A goal advances across several rounds, with each round's conclusion in the ledger
3. A background job is submitted, queried, cancelled
4. The storage layer restores state after a process restart

## Evidence

| # | Condition | Evidence |
|:--|:--|:--|
| 1 | A subagent is reclaimed with no process left behind | `make check` in `eutopia`, target `acceptance`: `test/acceptance-0.4.0.scm` registers a provider that forks a real process, starts the child, and reads the pid from the child it was given. `unload-session!` on the parent runs the handle, which calls the child's `stop`; the pid is gone afterwards. |
| 2 | A goal advances across several rounds | Same suite: a goal over one session with a round limit of three; three rounds are recorded, each conclusion and reason become `note` entries in the session, and the status is `exhausted`. |
| 3 | A job is submitted, queried, cancelled | Same suite: `jobs-submit` returns an id, `jobs-query` answers `running`, `jobs-cancel` stops the work, and `jobs-collect` answers an outcome that `job-cancelled?` recognises and `job-failed?` does not. |
| 4 | Storage restores state after a restart | Same suite: a unit is written through a domain, the backend registration is dropped, a fresh backend and domain are opened on the same directory, and the value reads back unchanged. |

The component suites carry the same conditions at contract granularity: `eutopia-delegation`
16 assertions, `eutopia-agency` 7, `eutopia-execution` 23 + 7, `eutopia-storage` 9.

**The same four conditions run assembled.** `test/acceptance-0.4.0-assembled.scm` writes one
instance document naming the components, loads it with `assembly-load`, configures the loop
with the model service the document mounted, and runs each condition against the services the
instance published. The subagent condition runs last because it stops the instance: that stop
is the effect cascade, and the child is not live afterwards.

## How each is known to be a test

Every condition was proved able to fail before its pass was trusted. The breakages, and what
they proved:

| Condition | Broken how | Result |
|:--|:--|:--|
| 1 | The handle no longer calls the child's `stop` | Red: the forked process outlives the parent |
| 2 | The exhausted branch removed from `goal-advance!` | Red: the goal stays `active` after its last round |
| 3 | `job-cancelled?` made to answer `#f` | Red: cancellation is no longer distinguishable |
| 4 | The backend writes `#f` instead of the value | Red: the restart reads back nothing |
