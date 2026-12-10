# 0.1.0 acceptance

English | [中文](acceptance-0.1.0.zh.md)

What the release's acceptance conditions require, and the evidence for each.

## Scope

This document fixes one milestone's release gate: the acceptance conditions `PLAN.md` states
for 0.1.0, and the evidence that meets each, at the granularity of one condition per row.

It does not state any component's internal contract — those live in each component's own
reference document — and it does not fix design decisions, which belong in `PLAN.md` or the
design documents.

## The block

From `PLAN.md` §0.1.0, `**Acceptance.**`:

1. An instance document alone produces a running harness: its `profile` expands, its `patch`
   applies, and a task submitted through the assembled components is answered
2. A document naming a component no module provides fails before any component starts
3. One command completes a task that needs several tool calls
4. A session persists and resumes after a restart
5. Context compacts when it exceeds the window, and the task continues afterwards
6. The sandbox refuses a write outside the working directory

## Evidence

| # | Condition | Evidence |
|:--|:--|:--|
| 1 | A document alone produces a running harness | `make check` in `eutopia`, target `acceptance`: `test/assembly-acceptance.scm` composes a document naming a profile, starts it through the kernel, and reads a component from the context. 7 assertions |
| 2 | A name nothing provides fails before anything starts | Same suite: a document naming `eutopia-nothing` throws `composition-no-module`; a document writing both `profile` and `components` throws `composition-alternatives` |
| 3 | One command completes a task that needs several tool calls | `make check`, target `acceptance`: the scripted model asks for a tool, receives its result, asks twice more from what it learned, then concludes — 4 requests, 3 tool results |
| 4 | A session persists and resumes after a restart | Same suite: the first process is interrupted at the first `continue`, the record is stored, a second process reads it from disk and finishes the task |
| 5 | Context compacts, and the task continues | `make check` in `eutopia-context`: the surface exceeds the window, the loop compacts, the run reaches a conclusion, and the record keeps every message the range held |
| 6 | The sandbox refuses a write outside the working directory | `make check` in `eutopia-execution`: a real `sh` under `bwrap` writes outside the workspace; `Read-only file system`, no file created |

## How each is known to be a test

Every condition above was proved able to fail before its pass was trusted. The breakages, and
what they proved:

| Condition | Broken how | Result |
|:--|:--|:--|
| 1 | A profile listing a bundle that does not exist | Red |
| 2 | A document naming a component no module declares | Red |
| 3 | One tool call only; a mismatched conclusion; a raised result threshold | Red, three ways |
| 4 | The load replaced by a fresh empty record; a search for text that never existed | Red, two ways |
| 5 | `choose-range` returning `#f`; the summary written into the compact entry instead of its own | Red |
| 6 | The confinement assertion replaced by `#f` | Red |

## Componentisation

Every 0.1.0 component is a component in the sense `assembly.md` §What a component is states:
it exports what it provides, the version it is, and the effect body the kernel calls, and its
operations are reached through the key it publishes rather than by importing its module.

Each component's suite checks that contract. Removing `component-provides` from a module's
export list turns its check red.
