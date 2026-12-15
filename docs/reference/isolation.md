# Isolation

English | [中文](isolation.zh.md)

How the harness constrains the processes it starts, and why isolation is not done in
the language.

## Scope

This document fixes the process-boundary level: where a constraint is enforced, which
classes of constraint exist, and what happens when one is violated. It does not define
a policy's syntax — that is a component's configuration — and it does not cover the
judge process's isolation, which is in the [Judge contract](judge.md).

The full policy syntax belongs to the component that needs it.
The sandbox's concrete command belongs to the execution-layer component.
The judge process's isolation is in the [Judge contract](judge.md).

## The interface

```scheme
;; the constraints are declared, resolved once, and enforced by the host
(isolation-policy (session session-id) (workspace "/workspace/project"))
;; => (filesystem (root …) (read-only …) (writable …))
;;    (network none)
;;    (process isolated)
;;    (resources ((memory . "2GiB")))

;; enforcement is the execution layer's, and its shape is there:
;;   eutopia-sandbox establishes, eutopia-permission decides
```

**Isolation is not a language feature.** No predicate in Scheme is a boundary: a value checked
by a function is still in the same address space as the code that checked it. Every constraint
here is established by the operating system before a process's first instruction.

**One resolution, several enforcers.** A file tool, a terminal and a program-to-tool executor
all read the same resolved policy; if each derived "outside the workspace" they would eventually
disagree.

**A failure to confine prevents the start.** "Could not be confined" and "ran anyway" are never
the same outcome.

## Principle

**Isolation lives in the operating system, never in the language.**

A Scheme predicate can deny `system`, deny `load`, deny a list of primitives. Such a
predicate has three properties that prevent it from being a boundary:

1. It is written by the process it constrains
2. It is edited by the same tool that edits everything else
3. It constrains call paths, not capabilities

The third is decisive. A process that cannot call `system` still holds the file
descriptors it inherited at start, its environment, and its working directory. A
predicate cannot constrain those.

**Any code that needs isolation runs in a process the host constrains, not in the
harness's own image.**

## Four classes of constraint

| Class | Constrains | Enforced by |
|:--|:--|:--|
| Filesystem | Paths that may be read and written | Mount namespace |
| Network | Whether a connection may be made, and to where | Network namespace |
| Process | Other visible processes; whether children may be created | PID namespace |
| Resources | CPU, memory, process count | cgroup |

The four are independent. One tool may need only the filesystem constraint; another
needs all four.

## Policy

A policy is a declaration of what each class takes.

| Dimension | Values |
|:--|:--|
| Filesystem | `read-only` / `workspace-write` / `danger-full-access` |
| Network | `none` / `host` |
| Process | `isolated` / `shared` |
| Resources | A set of limits |

**The default is `workspace-write` + `host` + `isolated`.** A deployment that wants no network
declares `none` in its instance document; a deployment that wants no writable path declares
`read-only`.

**A policy is part of the instance document**, not a constant in code: the same tool
can receive a different policy in a development instance and a production one.

## The decision precedes the start

```mermaid
sequenceDiagram
    participant T as Tool
    participant P as Permission
    participant S as Sandbox
    participant K as Host kernel

    T->>P: Request an operation
    P->>P: Decide against the policy
    alt Refused
        P-->>T: Refusal, no process created
    else Permitted
        P->>S: Start with the policy
        S->>K: Establish namespaces and cgroup
        K-->>S: Process handle
        S-->>T: A usable process
    end
```

**A refused operation creates no process.** The refusal happens before creation, not
after an already-started process has inherited part of the environment.

## When a constraint is violated

| Situation | Result |
|:--|:--|
| A tool requests a path outside the policy | Refused, no process created |
| A running process attempts to cross the boundary | The host refuses the syscall; the process receives an error |
| A process exceeds a resource limit | The host terminates it; the harness receives the exit status |

The third is the policy working, not a harness failure. The agent sees a failed tool
call, indistinguishable from a command that failed on its own.

## Platform differences

**A backend declares the classes it can establish, and the declaration is what a policy is
checked against.** The matrix is per class, because "the host has a sandbox" is not a fact a
policy can be written against.

| Host | Mechanism | Filesystem | Resource limits | Network policy | Socket masking | State |
|:--|:--|:--|:--|:--|:--|:--|
| Linux | `bwrap` | yes | no — a cgroup backend is a later task | `none`, `host` | yes | enforced |
| macOS | `sandbox-exec` (Seatbelt) | yes | no | `none`, `host` | yes | profile generated; enforcement not verified |
| Windows | restricted token and a Job Object | yes | memory and pids | none | no | profile generated; the helper it targets is not shipped |

**A policy asking for a resource limit on Linux is refused, not accepted and ignored.** This
release's backend establishes filesystem, network and process isolation; it applies no cgroup, so
the class is not declared and a policy that asks for it fails to resolve. The class is a later
task, not a quiet gap.

**The Windows generator targets a helper this release does not ship.** It produces the argument
vector such a helper reads — the Job Object ceilings, the read-only flag — and that is as far as
the claim goes: a deployment needs that helper from elsewhere, and enforcement is unverified.

**"Profile generated" is a claim of one part and not the other.** The generator is a function of
the policy, and the assertions check the profile it produces — the Seatbelt rules, the helper's
arguments. Whether the operating system enforces that profile is not verified, because this
release has no host of either kind to verify it on. A deployment on those platforms is told so at
load rather than discovering it from a task that wrote where it should not have.

**A request that names a class the backend does not declare fails to resolve, naming both.** A
policy asking for a memory limit on macOS does not silently get an unbounded process: the
mismatch is reported when the policy is resolved, before any process exists.

**A host with no backend runs without confinement.** The harness starts, and tool processes are
constrained only by filesystem permission. This is never a mode of a backend that exists: a policy
asking for a class no backend declares fails to resolve, and no process starts. The selection rule
is in [Design rationale](../explanation/design-rationale.md).
