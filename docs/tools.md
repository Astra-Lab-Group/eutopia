# Tools

English | [中文](tools.zh.md)

The capabilities the agent may call: how a tool is declared, how a call happens, and how
a result returns to the session.

## Scope

This document fixes declaration and invocation. It does not define what each tool does —
that is each tool component's own documentation — and it does not describe how a sandbox
constrains a process, which is in [Isolation](isolation.md).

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

| Situation | Returned to the model |
|:--|:--|
| Success | The tool's output, possibly truncated |
| Command failed (non-zero exit) | The exit code and standard error |
| Permission refused | A statement naming the class of refusal |
| Timed out | A timeout statement and whatever output was produced |

**A failure is an ordinary result.** The model sees a failed call as it sees a successful
one, and continues from it. Turning a failure into a session error converts a recoverable
task into a failed session.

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

## What this document does not decide

- Each tool's parameter set: in its own component documentation.
- The concrete truncation limit: settled with the first implementation.
- A skill's directory layout and naming: belongs to the skill component.
