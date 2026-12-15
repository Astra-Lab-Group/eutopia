# Delegation

English | [中文](delegation.zh.md)

How a task is divided among several agents: what a subagent is, how it is created and
reclaimed, and how a team cooperates.

## Scope

This document fixes the boundary and lifecycle of delegation. It does not describe a
subagent's internal agent logic — that is the same as the main agent's — and it does not
describe how parallel scheduling is implemented.

How parallel scheduling is implemented belongs to the agent-layer component.
The size limit of a team is determined by the resource policy.

## The interface

```scheme
;; eutopia-subagent — a registry of providers, and the call that starts a child
(make-subagent-registry (identity (name "eunomia") (role orchestrator)))
(register-provider! registry (name 'spawn) (start (lambda (parent-session task tools) ...)))
(start-subagent! registry 'spawn "Read the migration and report what is missing"
  #:session session #:tools '(read_file grep))
;; => the child; (subagent-await child) => (subagent-result (id ...) (status ...) (answer ...))

;; eutopia-constellation — which instances exist, and their roles
(constellation-register (name "eunomia") (role 'orchestrator) (endpoint "…"))
(constellation-lookup (name "eunomia"))    ;; => (endpoint ...) | #f
(constellation-list)
```

**A provider is a value of `config`, not a component.** `spawn` and `fork` implement the same
contract; which one a deployment uses is a configuration field. The difference they express is
how much of the parent a child inherits, not what kind of thing a child is.

**A start returns a child, or reports why it produced none.** It does not return a
half-created child; a child whose creation failed leaves nothing to reclaim.

**The constellation records; it does not grant.** A role is a description of what an instance
does, not a permission it holds. What it may do is decided by its own configuration.

## What a subagent is

**A subagent is a tool.** It is an agent instance that a parent creates, runs against a
subtask, and reads the answer from — the way it runs any other tool.

| Item | Meaning |
|:--|:--|
| Context | Independent; shares no message history with the parent |
| Tool set | Chosen by the parent at creation; a subset of the parent's |
| Session | Its own record, referencing the parent session |
| Ipsitas | The parent's; the parent picks what it may do, not what it is |
| Lifetime | Ends when the subtask finishes or the parent is unloaded |

**A subagent is not a thread.** It has its own session record, its own tool-call history
and its own context window. The parent sees the result it returns, and the session it
returns to carries the path an auditor follows back.

**A tool set narrows, it does not describe.** What a subagent may do is a property of the
call that created it: a subset of the parent's tools, the material passed with the task,
and nothing else. The deployment's ipsitas — name, role, persona — stays the parent's,
and the record of the work stays in the subagent's own session.

## Two implementations

| Implementation | Meaning | Cost |
|:--|:--|:--|
| In-process | An independent context inside the same harness process | Weak isolation; one crash affects all |
| Separate process | A new harness process | Start-up cost; results cross a process boundary |

**Both present the same interface to the parent.** The parent does not know which it got.

## Creation

A parent creates a subagent through one tool call:

| Argument | Meaning |
|:--|:--|
| Task | The subtask statement |
| Tool set | The tools it may use |
| Context | Material to pass to it |

**The tool set may only narrow.** A subagent's available tools must be a subset of the
parent's. This bounds what a child can do by what its parent could.

## Reclamation

**Reclamation happens by effect cascade, not by the parent acting.**

A subagent is an effect on its parent component. When the parent unloads, its accumulator
is applied and the subagent is terminated. That is a consequence, not a separate rule.

```mermaid
sequenceDiagram
    participant P as Parent component
    participant C as eutopia-cordis
    participant S as Subagent

    P->>C: Create subagent (one effect)
    C->>S: Start
    S-->>P: Result
    Note over P: Subtask complete
    P->>C: Revert that effect
    C->>S: Terminate
```

**If reclamation requires the parent to issue a termination call, the reduction has
failed.** That means the composition model does not hold across process boundaries: an
effect's inverse does not accomplish what it promises. This is the brake condition for
0.4.0.

## Teams

Several subagents may form a team sharing one task list.

| Role | Responsibility |
|:--|:--|
| Coordinator | Assigns subtasks, gathers results |
| Member | Claims and completes a subtask |

**Team members do not communicate directly.** They cooperate through the shared task list:
a member claims an item and marks it complete, and the coordinator decides the next step.
One member's failure does not block the others.

## Long tasks

A goal spanning several rounds is advanced by a goal driver:

| Item | Rule |
|:--|:--|
| One round | One complete advance: a model call and tool execution |
| Conclusion | Each round records a conclusion and its reason |
| Termination | The goal is met, is cancelled, or reaches the round limit |

**Each round's conclusion enters the ledger.** A goal spanning many rounds has a readable
history rather than an unlabelled sequence of model calls.
