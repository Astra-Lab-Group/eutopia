# Architecture

English | [中文](architecture.zh.md)

What Eutopia is made of, what each part is responsible for, and what may cross
the boundaries between them.

## Scope

This document fixes the component-and-boundary level: which components exist,
their responsibilities, the direction of dependency between them, and the rules
that govern crossing a boundary. It states no component's internal contract —
those live in the components' own repositories — and it does not state which
components each release contains; that is in
[Plan](https://github.com/Astra-Lab-Group/eutopia/blob/master/PLAN.md).

## What Eutopia is

Eutopia is an agent harness: it accepts a task, drives a language model, executes
tools, maintains a session, and observes itself while running.

It is made of components. Each component is an independently releasable unit, and
they are assembled through the composition semantics that `eutopia-cordis`
provides. Those semantics are not repeated here: what a context is, how an effect
is reverted, how a dependency resolves, how a component activates and unloads,
all belong to that component's contract.

## Layers

Eutopia has four layers. Each is a distribution unit: a layer can gain components without
the layers above it changing.

| Layer | Contains | Corresponds to |
|:--|:--|:--|
| L1 Kernel | `eutopia-cordis` | the composition semantics every other layer is assembled on |
| L2 Harness | protocol, agent, tools, session, model, execution | a harness that can run one task |
| L3 Extension | improvement, federation, memory, approvals, policy | capability added on top of a running harness |
| L4 Shell | command line, ACP app, SDK app, web, desktop | the process a user starts |

**The dependency direction is downward and never back**: L4 uses L3, L3 uses L2, L2 uses
L1. A component in L2 never references a component in L3; if it needs one, it declares a
dependency and the instance document decides whether that dependency is present.

```mermaid
flowchart TD
    subgraph l4["L4 Shell"]
        CLI["Command line"]
        ACPAPP["ACP app"]
        SDKAPP["SDK app"]
        WEB["Web / desktop"]
    end

    subgraph l3["L3 Extension"]
        IMP["Improvement: rsi, norma"]
        FED["Federation: a2a, constellation"]
        POL["Policy: approval, access"]
    end

    subgraph l2["L2 Harness"]
        PROTO["Protocol"]
        AGENT["Agent"]
        TOOLS["Tools"]
        SESSION["Session"]
        MODEL["Model"]
        EXEC["Execution"]
    end

    subgraph l1["L1 Kernel"]
        CORDIS["eutopia-cordis"]
    end

    subgraph out["Outside the process"]
        JUDGE["Judge process"]
        OS["Host kernel"]
    end

    CLI --> PROTO
    ACPAPP --> PROTO
    SDKAPP --> PROTO
    WEB --> PROTO
    IMP --> AGENT
    IMP --> SESSION
    FED --> PROTO
    POL --> EXEC
    PROTO --> AGENT
    AGENT --> TOOLS
    AGENT --> SESSION
    AGENT --> MODEL
    TOOLS --> EXEC
    EXEC --> OS
    AGENT -.->|"observations, send only"| JUDGE
```

Six layers, with dependency flowing downward and never back:

| Layer | Responsibility | Does not know |
|:--|:--|:--|
| Protocol | Translates an external request into what the agent layer understands | How the agent thinks |
| Agent | Advances one task from prompt to result | How a tool is implemented |
| Tools | A set of named capabilities the agent may call | How a session is persisted |
| Session | Persistence and recovery of tasks and messages | What a model is |
| Model | Conversation with a language-model provider | What a tool is |
| Execution | Starts and constrains host processes | Why it was called |

**Reverse dependency is forbidden**: the model layer does not reference the tool
layer, and the tool layer does not reference the agent layer. A component that
needs another layer's capability obtains it through a declared dependency, never
through a direct reference.

## Boundaries

Four boundaries, each with one rule for crossing it.

### Client ↔ harness

**May cross**: protocol messages.
**May not cross**: any in-process call.

Clients do not run inside the harness process. They communicate through the
protocol layer, which is the only interface exposed outward.

### Harness ↔ host

**May cross**: a process started under an explicit policy.
**May not cross**: a linked library that can reach outside the sandbox.

**Isolation lives in the operating system, never in the language.** A Scheme
predicate that denies a set of primitives is not a boundary; it is a filter
written by the process it constrains. Where isolation is needed, the harness
starts a process under a policy the host enforces — it does not evaluate
untrusted code inside its own image.

### Harness ↔ judge

**May cross**: observations, sent one way.
**May not cross**: any read or write in either direction.

The judge is a separate process with its own source and its own credential scope.
It is not in the harness's address space, does not share its file descriptors,
and does not appear in its process list. This is the load-bearing boundary of the
project; see the first claim in [Design rationale](design-rationale.md).

### Component ↔ component

**May cross**: a declared dependency passed through a context.
**May not cross**: a direct reference to another component's modules.

A component sees only what it has declared in its context, and what it declared
can be checked before the instance is loaded.

## Components

### Kernel and assembly

| Component | Responsibility |
|:--|:--|
| `eutopia-cordis` | Composition semantics: context, effects, dependencies, lifecycle |
| `eutopia-composition` | Turns an instance document into rows: expands bundles, applies the patch, resolves names to modules |
| `eutopia-assembly` | Hands resolved rows to the kernel and returns a running instance |
| `eutopia-loader` | Reads an instance document into a set of loaded components |
| `eutopia-plugin-manager` | Inspects and replaces components at runtime |
| `eutopia-hmr` | Reloads a changed component without restarting the instance |
| `eutopia-config-manager` | Reads and writes the instance document while running |

**An instance document is a program.** Loading it is evaluating it. There is
therefore no pair of errors called "configuration validation failed" and "load
failed" — there is one failure, construction, and it happens before any component
starts.

### Agent layer

| Component | Responsibility |
|:--|:--|
| `eutopia-agent` | The agent registry: creation and resumption as transactions, and who owns what |
| `eutopia-agent-loop` | Registers the factory that creates an agent, and drives it: prompt → model → tool → prompt |
| `eutopia-system-prompt` | Assembles the prompt from ordered sections, tool schemas and variables |
| `eutopia-agent-instructions` | Finds working agreements in project files and adds them to the context |

**An instance may have more than one agent.** `eutopia-agent` owns their common lifecycle —
`create` and `resume` as transactions, the initiator scope, reclaim on dispose — and does
not know how to run one. `eutopia-agent-loop` supplies that: it registers a factory, and
creating an agent with no factory registered is an error rather than an empty agent.

**A component that contributes text contributes input, not assembly.** `eutopia-agent-instructions`
does not build a prompt; it finds instructions and puts them in the context, and the assembler
reads them there. The same holds for `eutopia-norma`.

**The main loop does not decide when to stop.** It stops when the model requests
no further tool, or when the task is cancelled.

### Model layer

| Component | Responsibility |
|:--|:--|
| `eutopia-llm` | Model abstraction: one conversation, streamed, with usage accounting |

**A provider is a value of `config`, not a component.** Which provider, which model, which
account: the component reads them and adapts. A third party writes its own provider module
in its own repository and depends on `eutopia-llm`; that is a distribution, not a component,
and it adds no row.

**The model layer does not know tools exist.** It receives a set of messages and
returns a message. Tool-call semantics are interpreted by the agent layer, so
changing a provider does not change a tool.

### Session layer

| Component | Responsibility |
|:--|:--|
| `eutopia-session` | Record of sessions and messages |
| `eutopia-session-persistence` | Persisting that record |
| `eutopia-session-projection` | Reconstructing current state from the record |
| `eutopia-compaction` | Compressing context when it exceeds the window |
| `eutopia-token-meter` | Measures what a context costs and whether it must compact |
| `eutopia-session-query` | Queries many sessions by content and time |
| `eutopia-goal` | A goal that advances across rounds, recorded in the session |

**The record is appended; state is projected.** A session does not store "current
state", only what happened. The state at any moment is projected from the record,
which makes compaction, recovery and rewind the same operation.

### Tool layer

| Component | Responsibility |
|:--|:--|
| `eutopia-tools` | Tool registry and call protocol |
| `eutopia-tool-terminal` | Runs terminal commands; which shell it starts is a setting |
| `eutopia-tool-fs` | Reads and writes files |
| `eutopia-tool-search` | Searches file contents |
| `eutopia-tool-web` | Fetches and searches the web |
| `eutopia-skill` | Loads skills — the community's own format — and injects them on demand |
| `eutopia-tool-ask-user` | Asks the user a question mid-task |
| `eutopia-tool-todo` | Tracks a todo list across a task |
| `eutopia-tool-subagent` | Offers delegation to a model: start a subordinate agent and read its result |
| `eutopia-tool-credential` | Finds a credential for a model: an agent asks this rather than searching its memory |

**A tool orchestrates a capability; it does not implement one.** A terminal tool
does not reimplement `rg`; it starts `rg`.

**The tool is what the model calls; the component behind it is what runs the child.**
`eutopia-tool-subagent` declares the call and returns the result; starting, seeding and
reclaiming a child belong to `eutopia-subagent` in the
`eutopia-delegation` repository. The split is the same
one every other tool has: the declaration here, the capability there.

### Execution layer

| Component | Responsibility |
|:--|:--|
| `eutopia-subprocess` | Starts a program with its arguments, and owns its lifetime |
| `eutopia-sandbox` | Establishes the constraints a process runs under |
| `eutopia-permission` | Decides whether one operation is permitted, before it starts |
| `eutopia-approval` | Asks a human before an operation with consequences |
| `eutopia-jobs` | Background work: submit, query, cancel, collect |

**The permission decision happens before the start.** A refused operation produces no
process, rather than a process that inherits part of an environment and is then told no.

**`subprocess` starts a program; it does not interpret a command.** Shell syntax, argument
defaults, deadlines, protocol framing and terminal readiness belong to whoever asked for the
process.

**The policy is resolved in one place and enforced in several.** A file tool, a terminal and
a program-to-tool executor each enforce the filesystem, network and resource constraints in
their own dialect; all three read the same resolved answer, so they cannot disagree about
what "outside the workspace" means.

**`subprocess` and `sandbox` are separate because a program can be started without being
confined.** A deployment that trusts its model completely still starts processes; one that does
not needs the constraints.

### Improvement layer

| Component | Responsibility | Where it lives |
|:--|:--|:--|
| `eutopia-rsi` | Observation, thresholds, requests, ledger, and the judge executable | `eutopia-rsi` |
| `eutopia-norma` | Delivers working principles to the context, in layers | `eutopia-agency` |

**`eutopia-rsi` ships two executables**: the agent-side component and the judge. They
share a repository because they share the ledger's data shapes; they do not share an
address space, because the judge must be unreachable from the process that proposes a
change. [Judge](../reference/judge.md) states the boundary.

**The improvement layer modifies no component.** It produces a candidate and its
evidence and hands them to the judge; the change reaches the running system by a commit
and a channel pin, never by the improvement layer writing to a working tree it does not
own.

### Protocol

| Component | Responsibility |
|:--|:--|
| `eutopia-protocol-host` | Maps an external identifier to a session, and the six operations that control one |
| `eutopia-protocol-acp` | The ACP surface, over stdio and over a socket |
| `eutopia-protocol-a2a` | The A2A surface: a server other agents call, and a bridge out |
| `eutopia-protocol-direct` | The harness's own wire, served: the protocol an interface client speaks directly |

**Every protocol is a thin adapter over the host.** The host owns the durable
`(protocol, externalId) → session` mapping and the session control plane; a protocol
component translates its own wire format into those operations and nothing more. Adding a
protocol adds an adapter, never a second way to drive a session.

### Delegation

| Component | Responsibility |
|:--|:--|
| `eutopia-subagent` | Creates, controls and reclaims a subordinate agent; `provider` selects how the child is started |
| `eutopia-constellation` | Registry of instances and their roles |

**A provider is a value of `config`, not a component.** `spawn` starts a child with no parent
context; `fork` seeds it with the parent's completed turns; `acp` hands it to an external
process. All three implement one interface and register under a name.

**Shared task state belongs to `eutopia-subagent`.** A task's dependencies and its owner are
recorded where the subagent tree is recorded.

**A subagent is reclaimed by the effect cascade of unloading its parent**, not by the
parent calling a shutdown method. If reclaiming needs an explicit call, the composition
model does not hold across a process boundary.

### Storage

| Component | Responsibility |
|:--|:--|
| `eutopia-storage` | Named storage domains and the backends that serve them |
| `eutopia-spill` | Spills an oversized value out of the context and keeps a handle |
| `eutopia-attachment` | Stores an attachment and resolves it back |
| `eutopia-workspace` | Named working areas a session is bound to |

### Capability

**This layer is necessary, not optional.** Its components are the capability a complete agent
has.

**What is genuinely optional is not here at all.** An extension the ecosystem supplies arrives
as a plugin, published by whoever wrote it and installed by whoever wants it — never shipped
with the harness.

| Component | Responsibility |
|:--|:--|
| `eutopia-ptc` | Programmatic tool calling: tools invoked from code |
| `eutopia-workflow` | A multi-step workflow a task can run |
| `eutopia-mcp` | MCP clients, servers and resources |
| `eutopia-command` | Named commands a session can invoke |
| `eutopia-telemetry` | Traces and metrics for a running instance |
| `eutopia-lsp` | A language server, offered to the model as a tool |
| `eutopia-schedule` | Work that starts at a time rather than on request |

### Security

| Component | Responsibility |
|:--|:--|
| `eutopia-access` | Decides whether a peer may reach this instance, and under which account |
| `eutopia-keyring` | Holds the harness's own credentials, which no other component may read |

**Two components, two directions.** Access governs who comes in; the keyring holds what
the harness carries out. Neither is a policy about what an agent may do — that is
permission and approval, in the execution layer.

**`access` is the whole admission system, not a filter in front of one.** A reference
implementation withholds a method from peers and bolts a plugin in front of it to admit
callers by locality and a bearer key; that plugin reads the request's claimed origin, and a
version of it once admitted every remote caller that sent a loopback `Host` header. The
account store, the login page, the rate limiter and the locality rule belong to one
component because they are one decision: may this caller in. Patching a rule in front of
another component's gate makes the gate's own rule unreachable, which is how the header
came to be trusted.

**Locality comes from the peer address, never from a header.** A caller writes its own
headers; it does not write the address it connected from.

**What fills `access` is settled in structure and open in rule**: the rule is a value of
`config`, so a deployment admits by account, by locality, by key, or by any combination,
without a component being replaced. What is not settled is which rules a deployment wants,
and that is a configuration question rather than an architectural one.

#### Credentials have three domains, and one component serves each role

A credential store is not one pool. Three roles touch it, and they do not touch the same
part of it:

| Domain | Who writes | Who reads | Holds |
|:--|:--|:--|:--|
| Harness | the harness | the harness, alone | OAuth grants, upstream API keys |
| Agent | agents | agents and the user | machine entries, agent identities, capability ranges |
| User | the user | agents, read-only on the standard fields | website and application accounts |

**`keyring` serves the harness domain and nothing else.** Its values are what the harness
uses to reach a provider — a grant obtained through a conversation with a person, a key a
deployment supplied — and no component that runs on behalf of a model may read them. The
seam is deliberately narrow: resolve a reference, describe it without exposing it, write
it, forget it.

**`tool-credential` serves the agent domain, and works in the user domain.** An agent that
needs a credential asks this component rather than searching its memory or guessing; the
component finds it, and reports what it found. It may append to an entry in the user domain
— a token for an account the user already holds belongs on that account's entry, not on a
second one — but the standard fields of a user-domain entry are the user's to write.

**The domains are paths, not databases.** A deployment may keep them in one store or in
three; the component declares which paths it serves, and the store enforces what each path
allows. What is recommended is separation: a harness credential that is synced to every
machine that holds the store is a credential every one of those machines can read, so the
harness domain belongs in a store that does not sync. A deployment that puts all three in
one store gets a warning at load rather than a refusal, because the choice is the
deployment's to make.

**A store declares what it can do, and a component declares what it needs.** The two are
checked against each other when the composition loads: a component that needs to append and
a store that cannot append fails with both named, rather than failing later at the moment
of the write. The declaration is per domain, because the same store may be writable in one
domain and read-only in another.

**What fills the keyring is settled in structure and open in implementation.** Which store
a deployment uses — a password manager, an encrypted file, an encrypted directory, the
system keyring — is a value of `config`. A third party writes its own store in its own
repository and depends on `eutopia-keyring`; that is a distribution, not a component, and
it adds no row.

## L4 — Shell

| Component | Responsibility |
|:--|:--|
| `eutopia-cli` | One task, one run, one output |
| `eutopia-ui-server` | Turns protocol messages into interface state, and pushes streaming updates |
| `eutopia-webui` | The interface itself: what the user sees and what the user does |
| `eutopia-desktop` | A window carrying the client |

**A shell contains no harness logic.** It translates, forwards and renders; a feature that
needs the harness's internal state means the protocol is missing a capability.

## Component and repository

A component is a row in the component tables. A repository holds one or more components
that change, release and retire together.

| Count | Value |
|:--|--:|
| Components | 59 |
| Repositories | 16 |

**Every repository, and the components it holds.** A repository exports one package per
component it holds, so a component is installed, versioned and replaced on its own; the
repository is only where its source lives.

| Repository | Components |
|:--|:--|
| `eutopia` | loader, composition, assembly, plugin-manager, hmr, config-manager, agent, agent-loop, system-prompt, agent-instructions, session, session-persistence, session-projection, session-query, llm |
| `eutopia-cordis` | cordis |
| `eutopia-tools` | tools, tool-terminal, tool-fs, tool-search, tool-web, tool-todo, tool-ask-user, tool-subagent, tool-credential, skill |
| `eutopia-execution` | subprocess, sandbox, permission, approval, jobs |
| `eutopia-context` | compaction, token-meter |
| `eutopia-delegation` | subagent, constellation |
| `eutopia-storage` | storage, spill, attachment, workspace |
| `eutopia-protocol` | protocol-host, protocol-acp, protocol-a2a, protocol-direct |
| `eutopia-extensions` | ptc, workflow, mcp, lsp, schedule, command, telemetry |
| `eutopia-security` | access, keyring |
| `eutopia-rsi` | rsi |
| `eutopia-agency` | goal |
| `astra-norma` | norma |
| `eutopia-cli` | cli |
| `eutopia-ui-server` | ui-server |
| `eutopia-webui` | webui |
| `eutopia-desktop` | desktop |

**`astra-norma` is shared.** Its core serves every host, so the component is listed here to
give it one home; the repository is not one of the sixteen.

**What the core repository is for.** `eutopia` holds the components that connect and drive
the others: assembly, the loop that composes them into one task, the session record they
write into, and the model interface they call. Its documents state their contracts at that
level. Every other component is a capability that arrives at the core through a boundary
the core defines, and its own contract belongs in the repository that ships it.

**A component is one package.** Two packages in one repository carry their own versions and
their own source commit, so sharing a repository never makes two components share a
release.

**A choice that only makes sense inside one component is a field of that component's
`config`, not a component.** Two build variants of one tool, a policy a component applies,
a field a component reads, the tool face of a component that already exists: each is a row
only if it can be installed on its own. When it cannot, it disappears from the tables and
the component that owns it says so.

**A repository is not always one component.** Components that change and release together
share a repository, because a change to one of them is a change to the release of all: the
loader with the plugin manager and hot reload, the session record with its persistence,
its projection and its queries, a storage domain with the spill policy that empties into it.

**The rule is lifecycle, not topic.** Two components in the same layer do not share a
repository because they are neighbours, and a component with its own program does not
share one because it is small: `eutopia-rsi` ships an executable and retires on its own
schedule, so the judge stays separate from the agent-side component in the same repository.

## Component identity

A component is one row in an instance document:

```scheme
(component
  (id sandbox)
  (name eutopia-sandbox)
  (inject terminal subprocess)
  (version "0.1.0"))
```

| Field | Meaning |
|:--|:--|
| `id` | Stable identity, unique within the instance. A second row with the same `id` replaces this one |
| `name` | A resolution key, not a path |
| `inject` | The services it depends on. Activation waits for them; losing one deactivates it |
| `version` | Resolves to a tag; a commit may be written instead during development |
| `config` | The component's own settings. A choice that only makes sense inside one component is a field here, never a row of its own |

**Replacing a component means writing a row with the same `id`.** It does not mean
installing something.

**A component is not a package.** Where its source comes from is decided by the
resolver and affects nothing above this section. The one acquisition path this
project supports is in [Distribution](distribution.md).

## Role

An instance's role is a field in its policy file, and the kernel reads it as data:

| Role | Observes | Improves | Reports to |
|:--|:--|:--|:--|
| Orchestrator | Yes | Yes, after asking | The user |
| Guardian | Yes | No | The user, when the orchestrator is unreachable |
| Executor | Yes, cheaply | No | The orchestrator |

**The kernel must refuse to start without a role.** A default role is a
compiled-in branch wearing a data file's clothes.

## Lifecycle of one task

```mermaid
sequenceDiagram
    participant C as Client
    participant P as Protocol
    participant A as Agent
    participant M as Model
    participant T as Tools
    participant S as Session

    C->>P: Task
    P->>A: Session begins
    A->>S: Record the task
    loop until no further tool is requested
        A->>M: Message set
        M-->>A: Reply (possibly with a tool call)
        A->>S: Record the reply
        A->>T: Call the tool
        T-->>A: Result
        A->>S: Record the result
    end
    A->>S: Record the conclusion
    A-->>P: Final answer
    P-->>C: Streamed output
```

Every step enters the session record before the next step begins. The record is
not a log written afterwards; it is what the next step is driven from. The state
projected from the record is the context the agent sees.
