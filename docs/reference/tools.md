# Tools

English | [中文](tools.zh.md)

The capabilities the agent may call: how a tool is declared, how a call happens, and how
a result returns to the session.

## Scope

This document fixes declaration and invocation. It does not define what each tool does —
that is each tool component's own documentation — and it does not describe how a sandbox
constrains a process, which is in [Isolation](isolation.md).

Each tool's parameter set is in its own component documentation.
A skill's directory layout and naming belong to the skill component.

## The interface

```scheme
;; eutopia-tools — the registry, and the call protocol
(tools-register (name 'terminal) (schema schema) (execute (lambda (call) ...)))
;; => disposer
(tools-visible (agent eunomia) (step step-id))     ;; => (schema ...)
(tools-call (name 'terminal) (arguments ...) (step step-id))
;; => (result content) | (result error) | (denied reason)

;; a call batch: prepare in order, dispatch may overlap
(tools-call-batch (calls (call ...)))
;; => ((call-id result) ...)
```

**Registration returns a disposer.** A tool exists while its disposer has not been called, and
registering a name twice is an error rather than a replacement.

**The visible set and the callable set are the same set.** `tools-visible` returns what the
prompt will show; `tools-call` refuses a name that was not in it. A prompt that shows a tool
the registry would refuse is the failure this prevents.

**A refusal and a failure are different results.** `(denied reason)` comes from the policy;
`(result error)` comes from the tool having run and failed. A model that cannot tell them apart
retries the wrong one.

## What a tool is

A tool is a named capability with a parameter set and a description. The agent sees those
descriptions through the model and may request one.

**A tool orchestrates a capability; it does not implement one.** A terminal tool does not
reimplement `rg`; it starts `rg`. A file-search tool does not walk the tree itself; it
calls a syscall or a dedicated binary.

A tool's reliability is a property of what it calls, not of the harness's complexity.

## Declaration

A tool has three parts:

| Part | Content |
|:--|:--|
| Name | The identifier the model uses to select it |
| Description | A natural-language statement the model uses to decide when to use it |
| Parameters | Each parameter's name, type, and whether it is required |

**The description is part of the prompt, not a comment.** A description written wrongly
makes the model use the tool in the wrong situation, or fail to use it in the right one.

## Invocation

```mermaid
sequenceDiagram
    participant A as Agent
    participant R as Tool registry
    participant P as Permission
    participant T as Tool

    A->>R: Call by name with arguments
    R->>R: Validate arguments
    alt Arguments invalid
        R-->>A: Error, nothing executed
    else Arguments valid
        R->>P: Request execution
        P->>P: Decide against the policy
        alt Not permitted
            P-->>A: Refusal, no process created
        else Permitted
            P->>T: Execute
            T-->>P: Result
            P-->>A: Result
        end
    end
```

**Argument validation precedes the permission decision.** A call with invalid arguments
never reaches the permission layer; a call the policy refuses never creates a process.

## Results

Every call returns one of these. Which set a call belongs to depends on the kind of tool,
and the kinds do not mix.

| Kind of tool | Results |
|:--|:--|
| Ordinary | The output; an execution failure with its exit code and error output; a permission refusal; an execution timeout with whatever output was produced |
| Question | An answer; a skip; a wait; a failure when no one can answer |
| Approval | Allowed; rejected; cancelled; unavailable |

**A failure is an ordinary result.** The model sees a failed call as it sees a successful
one, and continues from it. Turning a failure into a session error converts a recoverable
task into a failed session.

### Question results

| Result | Shape | What it means |
|:--|:--|:--|
| Answer | One entry per question, with what was selected | The user answered |
| Skip | An entry with nothing selected and no custom text | The user did not answer this question: continue without it, do not ask again, and do not read it as permission |
| Wait | The call is still answerable, carrying the id of the call and the original questions | No answer arrived before the deadline; independent work continues and the user may still answer |
| Failure | An error | No one is there to answer |

**A skip is not permission and a wait is not a skip.** The two are easy to confuse because
both leave the question unanswered, and they lead to opposite follow-ups: a skipped question
is done with, a waited one is not.

**A wait is a result, not a missing one.** It enters the record like any other result, and
the later answer arrives as another call that names the call it answers. Nothing in the
record is left open, so a session never has to be resumed into a state it forgot to write.

### Two kinds of timeout

| Timeout | Produced by | Outcome |
|:--|:--|:--|
| Execution | The tool ran too long | Final; the call ends with whatever output it had |
| Wait | A question got no answer before its deadline | Not final; the call ends waiting, and the question stays answerable |

**They are not the same event.** An execution timeout ends a call that produced nothing
further; a wait ends a call whose answer may still arrive. Reporting both as "timed out"
would tell the model that a still-answerable question is closed.

## Truncation

Output beyond the limit is truncated and the truncation marked.

| Item | Rule |
|:--|:--|
| Limit | By character count, declared per tool |
| Method | Head and tail kept, the middle elided |
| Mark | The truncation point states how much was elided |

**Full output does not enter the session.** Where full output is needed, the tool writes
it to a file and gives the path at the truncation point.

## Built-in tools

| Tool | Capability | Constraint |
|:--|:--|:--|
| Terminal | Runs one command | Runs inside a sandbox |
| File read | Reads a file | Bounded by the filesystem policy |
| File write | Writes or modifies a file | Bounded by the filesystem policy |
| Search | Searches file contents by pattern | Runs inside a sandbox |
| Web fetch | Retrieves the content of a URL | Requires a network policy |
| Web search | Returns results for a query | Requires a network policy |
| Skill | Loads a skill description on demand | Read-only |

## Skills

A skill is a description of a reusable procedure. A skill is not code and is not
executed; it is loaded into the prompt.

| Item | Rule |
|:--|:--|
| Source | A directory on the filesystem |
| Loading | On demand, at the model's request or by prompt injection |
| Lifetime | The current session |

**A skill does not change the tool set.** It changes what the model knows, not what the
model can do.
