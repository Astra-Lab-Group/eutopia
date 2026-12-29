# 0.6.0 acceptance

English | [中文](acceptance-0.6.0.zh.md)

What the release's acceptance conditions require, and the evidence for each.

## Scope

This document fixes one milestone's release gate: the acceptance conditions `PLAN.md` states
for 0.6.0, and the evidence that meets each, at the granularity of one condition per row.

It does not state any component's internal contract — those live in each component's own
reference document — and it does not fix design decisions, which belong in `PLAN.md` or the
design documents.

## The block

From `PLAN.md` §0.6.0, `**Acceptance.**`:

1. Every typical task from 0.1.0 through 0.5.0 can be done in a browser
2. The interface process is not the harness process

And the brake, which is a condition of its own:

3. No interface feature is implemented by reading the harness's internal state

## Evidence

| # | Condition | Evidence |
|:--|:--|:--|
| 1 | Every typical task can be done in a browser | `make browser-check` in `eutopia-webui`: twenty-two scenarios driven through a real Chromium over its private debugging pipe, with only the page talking to the adapter — a task answered, a cancel, a refused write, two approvals over identical history, a caller whose group grants no field opening the settings surface and writing none of it, two tabs answering one request, two tabs cancelling one turn, a tab attaching while a turn runs, a tab disconnecting, a recipient disconnecting, an answer arriving after the request settled, a network loss and recovery, the build's version facts, the context pressure reading, the usage totals, what is queued, a fork and a rewind, an attachment uploaded in chunks and then cancelled, a reload that keeps the session rather than asking for the password again, a model chosen with its reasoning effort surviving a reload, an input mode offered only while a turn runs with the reader's choice read back off the page's own request, the approval preset the deployment runs drawn from `approval-preset`, and a collapsed left rail that keeps an icon column rather than disappearing |
| 2 | The interface process is not the harness process | Same target: `(web-adapter-main ...)` is started as one process and spawns the harness as its child, speaking the protocol to it over the child's standard streams; the harness is the process the deployment document runs. `eutopia-ui-server` invariants hold the same claim at contract granularity: the adapter's connection is a port pair, and the state it serves is built from that pair, not from the harness's memory |
| 3 | No feature reads the harness's internal state | The web wire carries every operation the interface performs: `session-list`, `session-attach`, `session-new`, `session-prompt`, `session-cancel`, `session-close`, `session-history`, `session-trajectory`, `session-fork`, `session-rewind`, `session-models`, `session-select-model`, `session-pressure`, `session-usage`, `session-queue`, `session-jobs`, `project-list`, `project-create`, `project-move`, `skills-catalogue`, `mcp-servers`, `schedule-list`, `config-describe`, `config-set`, `access-login`, `access-resume`, and the six `attachment-*` methods (`open`, `chunk`, `commit`, `get`, `status`, `abort`). `protocol.md` §Client → server lists them; the interface calls no other path (a pending request's answer is a reply document carrying its id, not a method — §Transport) |

The component suites carry the same conditions at contract granularity: `eutopia-protocol`
86 assertions, `eutopia-ui-server` 30, `eutopia-webui` 163 unit tests, `eutopia-tools` 80,
`eutopia-execution` 49 + 5, `eutopia-storage` 13, `eutopia-security` 30, `eutopia-extensions`
9 + 37, and `eutopia` 16 + 110 + 19 + 13 + 16.

**The interface is asserted as a surface, not only as rows.** `make check` in `eutopia-webui`
runs three gates over the same build: the documents hold their stated rules (14 assertions),
`DESIGN.md` lints with zero errors, and the renderer builds from the frozen lock file. A
contract sentence, an assertion and an implementation are three separate changes, and each
gate is a different one of them.

## How each is known to be a test

Every condition was proved able to fail before its pass was trusted. The breakages, and what
they proved:

| Condition | Broken how | Result |
|:--|:--|:--|
| 1 | The gate's environment left out `guile-json-4` | Red: the adapter never started (`no code for module (json)`), and every scenario reported the harness as dead |
| 1 | `document-value` read repeated `<item>` children as one object | Red: `config-describe` answered `models` as an object, and the settings surface showed one model where the deployment declared a list |
| 2 | The adapter spoke to the harness through its own state instead of the port pair it was given | Red: the ui-server invariant that builds its state from that port pair fails |
| 3 | A config field that is a list was written as a proper list | Red: `wire` could not tell the list from a dotted pair, stripped the wrapper, and the page read a single `<item>` where the method answered an array |

**A test written after the code only restates the code.** Two of the breakages above passed
their isolated tests while the product was wrong, because the test built a data shape with one
layer more than the real path produced. Reading the two ends of the wire — `describe-config`
and `wire-object` — was what found the cause; the red run followed and confirmed it.

## What this release does not claim

- The sandbox's resolution is read by the permission component and by the tool registry, not by
  every call site in the interface: a browser cannot ask the harness to widen a policy, and the
  interface has no operation that would.
- The desktop shell (0.7.0) is not part of this release. `interface.md` §The desktop shell
  states what a shell does; `eutopia-desktop` is not built here.
