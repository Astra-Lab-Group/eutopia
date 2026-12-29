# Plan

English | [中文](PLAN.zh.md)

The release lifecycle: what each release contains, what it proves, and the
condition under which it stops.

This document is live. A published version number is never changed, so what is
recorded here is what a release **declares**, not what it eventually achieved.

## Scope

This document fixes the release-to-component mapping: which components each
release contains and what its acceptance condition is. It states no component's
implementation — that is each component's own documentation.

## Version convention

Versions follow semantic versioning, each segment independent: `0.1.11` is legal
and the patch number does not carry into the minor.

| Segment | Meaning |
|:--|:--|
| Minor | The component set grows. Each added capability increments it |
| Patch | Fixes and improvements within one set. No new component, no change to an existing component's contract |

**Constraint**: a minor version's component list must differ from the previous
minor. If the list is unchanged and the minor was incremented, the change was a
fix and belongs in the patch number.

**There is no `1.0.0`.** Semantic versioning's `1.0.0` promises interface
stability, and this project makes no such promise in the foreseeable term. The
release line stays at `0.x`, for the same reason each component stays at `0.x`.

## Release and component

A release declares which components it assembles and at what version:

```scheme
(eutopia
  (release (version "0.3.0"))
  (components
    (component (name eutopia-cordis) (version "0.4.1"))
    (component (name eutopia-rsi)    (version "0.1.0"))
    ...))
```

A version resolves to a tag; a commit may be written instead during development.
Writing neither is an error; there is no default.

**A component's version and a release's version are two things.** `Eutopia 0.3.0`
may contain `eutopia-cordis 0.4.1` — components iterate independently, and a
release is one known-compatible set of them.

## Layers and repository count

Four layers, each a distribution unit. A component is a row in a table; a repository holds
the components that change and release together. `Architecture` holds both and the rule
that derives one from the other.

| Layer | Components |
|:--|--:|
| L1 Kernel | 1 |
| L2 Harness | 45 |
| L3 Extension | 4 |
| L4 Shell | 4 |
| **Total** | **54** |

**Repositories do not line up with layers, and are not meant to.** A repository holds the
components that are developed against one another — the harness core, the tools, the
security boundary, the protocol surfaces, the extensions — and a single repository may
supply components in more than one layer. Fourteen repositories in total; the mapping is in [Architecture](docs/explanation/architecture.md).

**What is not a repository.** A model provider is a module inside `eutopia-llm`, not a
repository: it has no independent lifecycle and no consumer that would install it alone.
A shell's startup code is part of the shell, not a separate component.

## Acceptance

Each release has two gates, both required:

1. **It runs**: every component the release declares loads, and the release
   completes the tasks it declares typical.
2. **The invariants hold**: the six invariants of `eutopia-cordis` pass in that
   release's integration tests.

A release ships because those two hold, not because its components are written.

## Repository build order

**A repository is built once, completely: initialisation, and documentation covering every
component it holds.** There is no half-built repository, so the order below is serial and a
repository starts only when everything it builds against exists.

The order follows the build-time dependency between repositories. A component reaches
another through `inject`, which is resolved when an instance loads — that is a run-time
dependency and it does not order construction. What orders construction is a contract: a
repository's documentation cannot state its components' contracts without the contracts of
the components they are written against.

| # | Repository | Builds against | Components |
|--:|:--|:--|--:|
| 1 | `eutopia-cordis` | — | 1 |
| 2 | `eutopia` | cordis | 13 |
| 3 | `eutopia-execution` | cordis | 6 |
| 4 | `eutopia-storage` | cordis | 4 |
| 5 | `eutopia-tools` | cordis, execution | 8 |
| 6 | `eutopia-context` | eutopia | 2 |
| 7 | `eutopia-delegation` | eutopia, execution | 4 |
| 8 | `eutopia-protocol` | eutopia | 4 |
| 9 | `eutopia-agency` | eutopia | 1 |
| 10 | `eutopia-rsi` | eutopia | 1 |
| 11 | `eutopia-cli` | eutopia | 1 |
| 12 | `eutopia-security` | protocol | 2 |
| 13 | `eutopia-extensions` | eutopia, tools, execution, delegation | 7 |
| 14 | `eutopia-ui-server` | protocol | 1 |
| 15 | `eutopia-desktop` | ui-server | 1 |


`eutopia-cordis` is already built and is not rebuilt here; it is the first row because
everything below it is written against it.

## Work in progress

**This section is the queue, and it is kept here so that the order survives a change of
context.** A row moves to the table under its batch when it lands; the ones at the top are
the next actions.

### `eutopia` — the core repository

The thirteen components of the core, their contracts written in `docs/reference/`. Every
assertion in `test/invariants.scm` passes; `make check` is green.

| # | Component | State |
|--:|:--|:--|
| 1 | `session` | built |
| 2 | `session-projection` | built |
| 3 | `llm` | built |
| 4 | `tools` | built |
| 5 | `session-persistence` | built |
| 6 | `session-query` | built (direct comparison; no approximate backend yet) |
| 7 | `loader` | built |
| 8 | `plugin-manager` | built |
| 9 | `agent` | built |
| 10 | `agent-loop` | built |
| 11 | `system-prompt` | built |
| 12 | `agent-instructions` | built |
| 13 | `hmr` | built |
| 14 | `config-manager` | built |

`hmr` and `config-manager` are in the core's contract but not in 0.1.0's component list; they are
built with this repository rather than left for a later release, because a repository is built
once and completely.

**What 0.1.0 verified, and what it only generated.** The distinction is recorded rather than
implied: `chat-completion` answered a task against a live endpoint; the other three formats were
checked against their documented shapes and a stub endpoint; tool calls and `auto` were asserted
offline. The sandbox is enforced on Linux and, for macOS and Windows, the profile generator is
asserted while enforcement is not — this release has no host of either kind to observe it on.
[Installing](docs/howto/installing.md) states the same list for the person deploying it.

### Documentation language, across every repository

**Five repositories carry their Chinese inline, in a `## 中文` section of the same file; three
carry it as a translated file beside the original with a recorded pairing.** The standard is
the second: `foo.md` + `foo.zh.md` + `foo.i18n.yaml`, checked by `verify-pairing.py`, which is
what `eutopia`, `eutopia-cordis` and `eutopia-execution` use.

**The choice covers the README as well as the documents.** One repository, one rule: a reader
who has learned where the Chinese lives in the README should not meet a second convention in the
reference documents. GNU and most large projects settle this by carrying one English README and
no second language at all, so there is no upstream convention to inherit; Gitea does carry
`README.zh-cn.md`, and its three READMEs had drifted to 187 and 200 lines with nothing
reporting it. The pairing check is what makes the split safe, and it is the reason the split is
allowed here.

Every README and every document moves to the paired form. This is mechanical but it touches
twenty documents and five READMEs across five repositories, plus their `mkdocs.yml` navigation,
so it is its own piece of work rather than a side effect of building a component.

| # | Repository | Documents | README | State |
|--:|:--|--:|:--|:--|
| 1 | `eutopia-storage` | 5 | yes | converted |
| 2 | `eutopia-tools` | 10 | yes | pending |
| 3 | `eutopia-context` | 3 | yes | pending |
| 4 | `eutopia-delegation` | 2 | yes | pending |
| 5 | `eutopia-protocol` | 4 | yes | pending |

Each repository's `verify-bilingual.py` becomes `verify-pairing.py` with the same interface as
the three that already use it, so `make check` is the same command everywhere.

### A combined Scheme check tool

**Two tools answer two different questions, and both are needed.** `guild compile -W3` checks
that a file compiles and reports unbound names, wrong argument counts and macro order; Gradus's
`scripts/check-syntax.scm` reads every form and reports the first that cannot be read. Measured
on the same file, the reader accepts a file with an unbound name and a wrong argument count —
the compiler is the semantic half, the reader the syntactic one.

**They should be one command.** A contributor asked to run two tools in the right order will run
one of them. A combined tool reads first, compiles second, and reports both in one report.

This is an independent project, not a file in this repository: it needs a name, a release line
and its own documentation, and it serves every Scheme repository here rather than this one.
Recorded rather than started.

**The community tools are style checkers, and the semantic half is already Guile's.** Measured
on one file with an unbound name and a wrong argument count: `sift lint` reports 0 warnings and
0 errors, while `guild compile -W3` reports both. `scm-checker` is a style linter, `skint` is an
interpreter, and Guix's 210 Guile packages contain no Scheme linter at all. So the semantic
check is `guild compile -W3` (already the `make compile` gate) and nothing here needs writing.

**What remains is `sift`, and it is now a fork with a fix rather than a dependency.** Its rules
are 111 style checks the project does well; its compiler integration existed but only the
language server used it. The fork adds `--compiler` to `lint` and `ci`, and the patch is at
`https://github.com/jjba23/sift/pull/36`.

**It is packaged in `capsa`, not `astra-guix`.** Capsa is the channel that publishes this
project's own tools — `gradus` is already there, with a launcher whose store paths are baked in —
while `astra-guix` carries the infrastructure the fleet runs on. A tool a contributor installs
to check their own work belongs with the first. Packaging the *fork* rather than the upstream
package is deliberate: upstream is one author, five weeks old, and `sift` is not in Guix, so a
package of it would pin a commit we do not control.

| # | Work | State |
|--:|:--|:--|
| 1 | `--compiler` on `lint` and `ci` | done, in the fork; PR open |
| 2 | A `capsa` package from the fork, after `capsa/packages/gradus.scm` | next |
| 3 | Use it as a suggestion, not a gate: `guild compile` is the gate | decided |

### `astra-guix` — the vector backend

The organisation's Guix channel carries the vector library that `session-query` uses above a few
thousand entries.

| # | Work | Why |
|--:|:--|:--|
| 1 | A `usearch-c` package: build with `-DUSEARCH_BUILD_LIB_C=ON`, install `libusearch_c.so` and `c/usearch.h` | Guix's `usearch` installs headers only, so nothing can link it from another language |
| 2 | Send the same change upstream | A package that cannot be used from C is incomplete for every C caller, not just this one |

`session-query` does not depend on this work: it compares directly, and that is the right answer
below a few thousand entries.

### `eutopia` — the vector binding, after `astra-guix`

| # | Work |
|--:|:--|
| 1 | Bind `usearch_init`, `usearch_add`, `usearch_search`, `usearch_size`, `usearch_free` through `(system foreign)` |
| 2 | Fill `usearch_init_options_t` in the order the header declares, and verify it by round-trip rather than by reading |
| 3 | Keep the direct-comparison path: an index is an optimisation, and the contract says so |

### Repository order, resumed

| # | Repository | Components | Note |
|--:|:--|--:|:--|
| 3 | `eutopia-execution` | 5 | built: subprocess, sandbox, permission, approval, jobs |
| 4 | `eutopia-storage` | 4 | built: storage, spill, attachment, workspace |
| 5 | `eutopia-tools` | 9 | built: registry, the tool rows and skill |
| 6 | `eutopia-context` | 2 | built: token-meter and compaction |
| 7 | `eutopia-delegation` | 2 | built: subagent and constellation |
| 8 | `eutopia-protocol` | 3 | built: protocol-host, protocol-acp, protocol-a2a |
| 9 | `eutopia-agency` | 1 | built: goal |
| 10 | `eutopia-rsi` | 1 | built: rsi |
| 11 | `eutopia-cli` | 1 | built: one task, one run, one output |
| 12 | `eutopia-security` | 2 | built: access and keyring |
| 13 | `eutopia-extensions` | 7 | next: the capability layer |
| 14 | `eutopia-ui-server` | 1 | |
| 15 | `eutopia-desktop` | 1 | |

## 0.1.0 — smallest running system

**What it proves.** The kernel can drive a real agent task: accept a task, call a
model, run terminal commands, compact context, produce a result.

**Entry point.** Command line. One task, one run, one output. The protocol layer
is not in this release.

**Components.**

`eutopia-cordis`, `eutopia-loader`, `eutopia-composition`, `eutopia-assembly`,
`eutopia-plugin-manager`, `eutopia-agent`,
`eutopia-agent-loop`, `eutopia-system-prompt`, `eutopia-llm`, `eutopia-session`,
`eutopia-session-persistence`, `eutopia-session-projection`, `eutopia-compaction`,
`eutopia-token-meter`, `eutopia-tools`, `eutopia-tool-terminal`, `eutopia-subprocess`,
`eutopia-sandbox`, `eutopia-permission`, `eutopia-keyring`,
`eutopia-tool-credential`, `eutopia-session-query`, `eutopia-cli`.

**All twenty components of this release are built**, each with assertions written from its own
document, and `make check` — documents, compiler, suite — is green in every repository that
ships one.

**Build order within this release.** The release chooses the set; dependencies order it.
Four batches, each buildable once the batch before it exists:

| Batch | Components | Count |
|:--|:--|--:|
| 1 | `eutopia-cordis` | 1 |
| 2 | agent, keyring, llm, loader, permission, session, subprocess, tool-credential, tools | 9 |
| 3 | agent-loop, plugin-manager, sandbox, session-persistence, session-projection, system-prompt, token-meter | 7 |
| 4 | cli, compaction, tool-terminal | 3 |

**All four batches are built**, each with assertions written from its own document.

**Components inside a batch are independent and can be built in any order.** A component
appears in the batch after the last component it depends on.

**Scale.** The corresponding part of the reference implementation is about 41,000
lines. The Scheme implementation's size is calibrated after the first components
land; that number is not a commitment.

**Acceptance.**

- An instance document alone produces a running harness: its `profile` expands, its `patch`
  applies, and a task submitted through the assembled components is answered
- A document naming a component no module provides fails before any component starts
- One command completes a task that needs several tool calls
- A session persists and resumes after a restart
- Context compacts when it exceeds the window, and the task continues afterwards
- The sandbox refuses a write outside the working directory
- A provider reaches a model and the reply returns through the loop

**The last condition is verified by hand, against a real model, with a credential.** The
other six run from `make check` with no network and no key; this one cannot, because a
credential is not something a suite should hold. An automated run left to attempt it would
report its own inability as a result, so it is a manual gate. What was run, and what it
answered, is recorded in [acceptance](docs/acceptance-0.1.0.md).

**Brake.** If the terminal tool cannot be confined at the process boundary and
would need an in-language filter to be safe, this release does not ship — that
would mean the isolation principle was abandoned in the first release.

## 0.2.0 — the basis of self-improvement

**What it proves.** The agent can observe its own failures, decide by threshold
whether an improvement is warranted, judge a change against a pre-registered
validation set, and record the verdict.

**Components.** `eutopia-rsi`, `eutopia-norma`.

`eutopia-norma` is built in `astra-norma`, beside the scope core it uses: the harness names
the component, and the channel ships it with the official set.

**Acceptance.**

- A failure is recorded as an observation with an idempotency key
- A signature crossing the threshold produces a request, and does not repeat
  within the cooldown
- The validation set is pinned by hash at proposal time, and a later edit is
  detected
- The four objectives (pass rate, tokens, latency, violations) are judged
  together, and a failure lists every breach
- The ledger reads back and answers "how good was this component at that version"
- A principle that names a scope the vocabulary does not have is refused, and the check
  exits non-zero
- A session that declares its scopes receives the principles for them and the root's, and
  no others; the root's text comes first and does not change when the declaration does

**Brake.** If the judge process can be reached from the improving process by any
path — load path, environment variable, writable copy, credential — the project
stops here. This is the reason the project exists and not a requirement that can
be deferred.

Each path is asserted where it can be observed. Load path, environment variable
and credential are properties of a running instance and are asserted in
process; a writable copy is a property of the reachable filesystem and is
asserted under the Linux backend, the only backend that is enforced rather than
generated.

## 0.3.0 — complete tools and the protocol door

**What it proves.** An external client can attach; the tool set covers everyday
engineering work.

**Components.** `eutopia-tool-fs`, `eutopia-tool-search`, `eutopia-tool-web`,
`eutopia-skill`, `eutopia-tool-todo`, `eutopia-approval`, `eutopia-tool-ask-user`,
the protocol layer: `eutopia-protocol-host`, `eutopia-protocol-acp`,
`eutopia-protocol-a2a`, `eutopia-access`, `eutopia-constellation`.

`eutopia-llm` is changed in this milestone, and the change is a defect: its contract states
that a call yields a stream of events and one final message, and the implementation assembles
the provider's deltas and returns the message alone. Opening the protocol door is what exposed
it. The component's own version moves to 0.2.0; the harness version does not follow it.

**Acceptance.**

- An ACP client opens a session, sends a prompt, receives a streamed reply,
  closes
- Skills load from the filesystem and are injected on demand
- Web fetch and search work
- The protocol layer requires no capability the kernel lacks

**Brake.** If the ACP surface requires a capability the kernel does not have,
record the missing capability and stop. Do not add a compatibility shim to the
harness to satisfy the protocol.

**Recorded.** The model layer assembles the provider's deltas and returns one
message, so `session/update` cannot carry a text delta without fabricating one.
The gap is closed by the `eutopia-llm` change above — a component meeting its
own contract — and not by an adapter.

**Order.** Each line is done when the line of Acceptance it serves holds; the
component suites in `eutopia-protocol` are the definition of done for 2–7.

1. `eutopia-llm` publishes each delta as it reads it. Done: the component is
   0.2.0, the bundle names that version, and the harness release is unchanged.
2. `protocol-host` — the durable mapping keyed by `(protocol, external id)` and
   kept outside the upstream session schema, the eight operations, and the
   adapter registry that mounts two adapters at once and selects by name. The
   host holds no wire format.
3. `protocol-acp` — JSON-RPC over stdio onto those operations: open, prompt,
   streamed reply, close.
4. `skill` — load from the filesystem, inject on demand.
5. `protocol-a2a`, `constellation`.
6. The bundle that declares the host, the adapter, the access row and the
   surface, and refuses to assemble without the access row.

`tool-web` and `tool-search` are implemented; what they need is assembly and a
test, so they take a step's worth of work rather than a component's.

## 0.4.0 — delegation and long tasks

**What it proves.** A task can be delegated to subagents; a goal spanning several
sessions can keep advancing.

**Components.** `eutopia-subagent`, `eutopia-goal`,
`eutopia-jobs`, `eutopia-storage`, `eutopia-spill`, `eutopia-attachment`,
`eutopia-workspace`.

**Acceptance.**

- A subagent is created, controlled and reclaimed, leaving no process behind
  after the parent task ends
- A goal advances across several rounds, with each round's conclusion in the
  ledger
- A background job is submitted, queried, cancelled
- The storage layer restores state after a process restart

**Brake.** If reclaiming a subagent requires the parent to intervene actively — if
it cannot be done by the effect cascade of unloading the parent component — the
composition model does not hold across process boundaries. Stop and report.

**Delivered.** The four conditions hold in `acceptance-0.4.0.scm`, proved able to fail
before their pass was trusted. The release also ships what makes them usable beyond the
component boundary: the sandbox's three filesystem modes carried on the session, the
approval decision chain, the confined terminal, the meter and compactor measuring a
content value, and ACP `session/request`. The `standard` profile carries 34 rows and
assembles; the terminal it builds refuses a write outside the workspace by the kernel.
Evidence is in [acceptance](docs/acceptance-0.4.0.md).

## 0.5.0 — aligned with the reference implementation

**Delivered.** The seven extension components (`eutopia-ptc`, `eutopia-workflow`,
`eutopia-mcp`, `eutopia-lsp`, `eutopia-schedule`, `eutopia-command`, `eutopia-telemetry`)
are built and asserted in `eutopia-extensions`, and `eutopia-hmr` / `eutopia-config-manager`
take the component shape. The second gate — the ACP profile as a working surface — holds:
`(profile acp)` assembles, an ACP client opens a session, sends a prompt, receives a
streamed reply and closes; a connection serves more than one session and the same session
answers a second prompt; the surface (host, adapter, access row, tools) comes from the
profile. Deployment data lives under the instance's name in the platform data directory
(`(eutopia home)`; `EUTOPIA_HOME` / `EUTOPIA_AGENTS_HOME` override), session records are
stored and resumed across processes, and the protocol host's mapping is a file under the
same home.



**What it proves.** The component set covers the reference implementation's full
capability, excluding the interface.

**Components.** `eutopia-ptc`, `eutopia-workflow`, `eutopia-mcp`, `eutopia-telemetry`,
`eutopia-command`, `eutopia-hmr`, `eutopia-config-manager`.

**The execution layer is a backend set, and 0.1.0 already ships three.** `eutopia-sandbox`
selects a backend by probing for its mechanism and checks a policy against the classes that
backend declares.

**A backend is a module, not a component.** A component is what an instance document names, and no
document names `bwrap`: the sandbox component picks the mechanism, and the document says only what
the policy is. Making the macOS and Windows backends components would create components that
nothing can name. The cost is that a Linux deployment carries code it cannot run; that is cheaper
than a category that exists in the component tables and nowhere in a document.

**What 0.1.0 does not carry.** A cgroup backend, so Linux refuses a policy that asks for a memory
or pid limit instead of accepting it and applying nothing. The helper the Windows generator
targets, which a deployment must supply. And enforcement on either non-Linux host, which this
release has no way to observe — it asserts the profile each generator produces and says so. See
[Design rationale](docs/explanation/design-rationale.md) and
[Isolation](docs/reference/isolation.md).

**Additional model providers are modules inside `eutopia-llm`**, not components: a
provider has no independent lifecycle. **Which shell the terminal tool starts is a
setting**, not a component either; a host that provides no POSIX shell is a platform this
release does not target, not a gap in the tool set.

**Acceptance.** Every entry in the reference implementation's base configuration
has an `eutopia-*` counterpart, or a reason recorded under "not migrated".

**Acceptance: the ACP profile is a working surface.** The release also ships the profile a
deployment reaches over ACP as something that assembles and serves, not only as rows that
compose. A component set equal to the reference implementation's is one claim; a profile
something can connect to and drive is another:

- An ACP client connects to an instance built from `(profile acp)`, opens a session, sends a
  prompt, receives a streamed reply and closes — through `assembly-load` of an instance document,
  with no code outside the product.
- A connection serves more than one task: it stays open, a session persists, a second prompt is
  answered on the same connection.
- The ACP surface is the product's: the host, the adapter, the access row and the tool surface
  come from the profile, and the deployment supplies only its own facts (name, role, model,
  credentials, policy).

**What the product does not choose.** Credentials, endpoint and model are the deployment's
configuration — no distribution picks them.

**Not this release.** Fleet orchestration, multi-host topology, a supervisor that keeps an
instance running after a crash, and the web/desktop interfaces (0.6.0 and 0.7.0).

**Brake.** If an entry cannot be expressed in Scheme without introducing a new
mechanism — that is, if it depends on a feature of the reference
implementation's host language — record it under "not migrated" with its
consequence, rather than inventing a mechanism that exists only for it.

**Brake: if the ACP surface cannot be assembled from the profile without a component outside
it, stop and report** — that would mean the profile is not the deployment's starting point,
which is the claim this gate rests on.

## 0.6.0 — web interface

**What it proves.** A browser client can use every capability.

**Components.** `eutopia-ui-server`, `eutopia-webui`.

**Delivered.** A browser drives the harness through the interface server, which is a process
of its own: it spawns the harness as its child and speaks the protocol over a pipe, so the page
and the harness never share memory. Seventeen scenarios run through a real Chromium — a task, a
cancel, a refused write, two approvals over identical history, two tabs answering one request,
two tabs cancelling one turn, an attach while a turn runs, a disconnect on either end, an answer
after the request settled, a network loss and recovery, the build's version facts, the context
pressure reading, the usage totals, what is queued, a fork and a rewind, and an attachment
uploaded in chunks then cancelled. The protocol carries every operation the interface performs;
no feature reads the harness's state. Evidence is in
[acceptance](docs/acceptance-0.6.0.md).

**Acceptance.** Every typical task from 0.1.0 through 0.5.0 can be done in a
browser, and the interface process is not the harness process.

**Brake.** If an interface feature can only be implemented by reading the
harness's internal state, the protocol layer is missing a capability. Add the
protocol, not a back door.

**Design (decided before implementation).**

- One bundle holds every core component; the profiles are `standard`, `acp`,
  `web` (core + the interface server) and `headless`.
- The transport is a library: the harness listens on stdio or a socket itself.
- A browser tab is one protocol connection; a session has one writer at a time.
- The protocol gains: `session/attach`, structured `session/update` with `seq`,
  `session/request` shapes with three outcomes, `session/history`,
  `session/list`, `session/models`, `session/select-model`, `session/fork`,
  `session/rewind`.
- The interface server is Guile's `(web server)` with SSE push and POST methods,
  speaking JSON; the WebUI is TypeScript + React + Vite; the shell (0.7.0) is
  Electron or Tauri.
- **The window has a top bar, two side rails and a centre.** The top bar carries,
  left to right: the left-rail toggle, the tab strip of open sessions (the centre
  takes the remaining width, so it spans the conversation's own width while either
  rail is open), the auxiliary controls, and the right-rail toggle. The left rail
  is: a fixed group of management entries at the top (components, MCP, skills,
  scheduled jobs), the session list in the middle grouped by project and workspace
  with a state dot per row, and settings at the foot. A collapsed rail keeps a
  narrow icon strip rather than vanishing.
- **A session has views, and the view is a registry entry.** The conversation is
  one view; a trajectory ledger and an audit view are others, contributed rather
  than hard-coded, and the view tab bar is hidden while fewer than two views are
  available. A session page's tabs are a slot, not a fixed list.
- **Around the composer is a stack of slots.** Above it: queued messages, running
  background jobs, running subagents, the todo list, the goal. Below it: a status
  bar with the session's live facts — subagent and executor counts and states,
  context used and its window, cache hit rate, output token rate, approval mode.
  The composer itself carries attachments on the left and reasoning effort, model
  choice, the interrupt/steer/queue choice, and send/interrupt on the right.
- **The right rail is a track for an edge-anchored panel** (files, terminal,
  preview, a subagent's conversation), contributed through slots, and it yields
  space before the centre does.
- **Version and connection facts are visible on the main surface**, not buried in
  settings: the harness version, the interface server version, the shell version
  and the WebUI build. The WebUI build is shown only on hosts that have one (a
  browser, a shell); the shell and harness versions are shown wherever a shell
  exists. Compatibility is judged on harness against client, never on the server.
- **Management pages are keyed pages of `main`**, declared through slots like
  every other surface: components (the deployment's configuration, already
  `config/describe`), MCP, skills, scheduled jobs. Pages may be declared before
  the harness capability they manage exists; a page with nothing behind it says so
  rather than inventing state.

**Order of work (structure first, then fill it in).** 0.6.0 delivers every item
above. Three batches:

1. **Structure, plus whatever the data already supports**: the top bar (left-rail
   toggle, tab strip, auxiliary controls, right-rail toggle), the left rail's three
   parts (management entries, session list grouped by project with a state dot,
   settings), the session's view tab bar, the composer's control group
   (attachments, reasoning effort, model, interrupt/steer/queue, send/interrupt),
   the right rail's skeleton, both slot columns above and below the composer with
   their structure and placeholders, and the status bar's structure. Management
   pages and the trajectory/audit views start as page skeletons, marked plainly
   where nothing stands behind them.
2. **Protocol, for the data structure needs**: `hello` carries the build's program
   version (release, commit, dirty) injected by the build; `session/list` gains
   project/workspace and `needs-input`; `session/update` gains activity kinds (job,
   subagent, todo, goal); session metrics (context used and window, cache hit rate,
   output rate, approval mode); the visibility of queued messages. Each one takes the
   road: documents, then assertions, then implementation, then a destructive check.
   **What the code actually carries, checked before writing the documents**: the
   build's version is build-supplied and absent when nothing supplied it; `needs-input`
   is explicitly *not* a protocol state (protocol.md §Session list makes it the
   interface's derivation), so that item is a correction to this list, not a field to
   add; a session record has no project or workspace, so grouping by one is a design
   decision rather than a field to carry; `eutopia-jobs` has the service and no wire,
   `todo` is an entry the projection must name, and `goal` and `subagent` exist as
   components; of the four metrics only two have a source. The token meter's pressure
   reading (surface tokens, window, fraction, next-request estimate) is computed and now
   travels on the wire. Cache hit rate has a source as well — the provider reports it as
   usage — and the chain that carries it is now wired end to end: the provider's `usage`
   event is written into the record as a `usage` entry, `session-usage` sums those entries,
   and the status bar shows the rate as the two numbers divided. Output rate and compaction
   count have sources too, and now travel with the same reading: `session-usage` also answers
   `compactions` (the record's `compact` entries counted) and `output-speed` (each call's
   completion tokens over the time its entries span, averaged over the calls; absent when
   there is no completed call to measure, rather than a zero). Approval mode was never a
   missing source — it was a concept not yet built: `approval.md §Presets` now names the
   presets (`manual`, `strict`, `smart-rules`, `smart-llm`, `smart-jev`, `yolo`), a
   deployment selects one by configuration, and the `smart` presets differ by who is asked
   rather than by how many are asked; `strict` restricts its rules source to refusing or
   escalating, and the chain enforces that rather than merely recording it. `todo` is an entry the
   projection names, and the tool that writes it lives in `eutopia-tools` —
   `append-snapshot!` appends the whole list as one entry, and the projection reads it back
   as the newest snapshot; the two were verified against each other directly, so this item
   is a correction to an earlier reading rather than a gap. The agent loop's inbox carries
   the queue: `session-queue` reads it, so a surface shows what is waiting instead of
   reaching into the loop. The input modes themselves were also settled — a mode exists only
   while a turn is running, an inbox belongs to the agent rather than to one run, and a
   message left when a run ends is sent when the run is next started
   (input-modes.md).
   **The activity kinds in this list are also a correction, and only one of them stands.**
   `goal` is not an activity kind: a goal's rounds are recorded as `note` entries, and
   `goal.md` states why — the session's vocabulary is not extended for state a component owns.
   `job` is not written into the session record at all, and `subagent` seeds entries rather
   than writing its own kind. Only `todo` is an entry kind of its own, and it already
   projects. So this item reduces to `todo`, which is done, plus a question for the three:
   whether a surface should learn about a job, a subagent or a goal at all, and if so,
   whether that belongs on the session's wire or on the capability's own.
   **That question is now answered, and `job` is out of it.** A component whose state it owns
   records that state under its own namespace — `plugin:` followed by slash-separated
   lowercase segments — which the record keeps and the projection passes over
   (session.md §Entries a component owns). `goal` writes `plugin:goals/status` and `subagent`
   writes `plugin:subagents/live` and `plugin:subagents/reclaimed`, each into the session the
   contract already names as owning it. `job` does not: `jobs.md` states that a job has
   neither a session nor a record, and that recording what the work did is `eutopia-session`'s
   business — so a job's state belongs to the jobs component alone, and a surface that wants
   it asks the jobs component rather than the session. **That is now wired**: a job carries an
   optional `session` owner — a label on the registry, not an entry in the record (jobs.md
   §Listing) — `jobs-list` answers the jobs one session owns, newest first, and
   `session-jobs` carries that roster on the wire. A job with no owner is listed by nobody: a
   session's list is what it started, and a list that showed work the session did not start
   could not be trusted to show what it did. The interface reads it through `conversation.status`
   and draws no line for a session that owns no job.
3. **Management surfaces and views filled in**: the components page takes
   `config/describe` (it shows the roster and does not edit — editing is the settings
   page's, which takes `config/set`); the trajectory ledger and audit view are
   projected from the records; MCP, skills and scheduled jobs attach once the
   harness has the capability behind them.

**A brake for this section.** A page skeleton never shows a number or a state the
protocol did not give, for the sake of looking complete; when nothing stands behind
it, the page says so. Structure first is not state first.

**Defects in delivered components, fixed as they are found rather than batched.** Two
places carried a contract with no working producer behind it, each of which passed its
assertions because those checked the shape and not the use: `eutopia-telemetry` exports
`metric` and `event` without defining them (while defining `metric-construct` without
exporting it); and no component in any repository ever emits a telemetry record. These
belong to 0.5.0's delivery, not to this release's work.

**The third, that `astra-guix` does not package the component, was not true.** The package
carries all seven capability-layer components — its own description names them, and its
pinned commit ships `src/eutopia/telemetry.scm` — so the component was always in the
package and the row here was stale. It is kept out rather than rewritten as a defect, for
the reason the count is kept: a claim in this table is checked against the package, and
one that would be false is worse than none.

**And the same defect is fixed rather than braked around, in 0.6.0.** A component that
shipped with a contract and no working producer is not a reason to hide the feature in the
interface; it is a defect in that component, and 0.6.0 finishes it. Each item is a fix to
the component's own delivery, placed here because it is what makes the interface's
management pages true rather than empty:

| Component | What was missing | Where it is fixed |
|:--|:--|:--|
| `eutopia-telemetry` | `metric`/`event` exported but not defined, `metric-construct` defined but not exported, `fields` read the dotted form wrong, no emitter | the component, then the deployment that measures a turn |
| approval sources | `rules`, `llm`, `jev` are named by the presets but have no deciding source behind them | `eutopia-execution` |
| skills | `skills-catalogue` answers a deployment's provider; the harness had no provider wired | `eutopia` (the provider that reads a skills directory) |
| `eutopia-mcp` | the config's `servers` was declared and never read; a one-element server list read back as a bare row | the component, then `mcp-servers` and its page |
| `eutopia-schedule` | the config's `schedules` was declared and never read: schedule.md says a deployment names its schedules where it names its tools, and nothing could ask what it named | the component, then `schedule-list` and its page |

**A runner is the shape of that fix, not a new scope.** What the interface shows has to be
answered by something that actually runs: a provider that answers a catalogue, a source that
decides an approval, an emitter that writes a telemetry record. Building the runner is what
"the component is delivered" means, so it is a defect fix on 0.5.0's delivery, scheduled
where the surface that reads it is filled in (batch 3 and after), not an addition to
0.1.0–0.6.0's scope. **The brake is on inventing state, never on finishing a component**: a
page says nothing when nothing answered it, and the answer is to make the thing answer, not
to leave the page empty.

**Message actions, settings and page switching — what the investigation found.**

- The protocol already names every message action the interface needs: a fork branches at
  a completed turn (`session/fork`), and a rewind forks and appends the new input
  (`session/rewind`). Editing a message and resending is a rewind with the edited text;
  regenerating is a rewind with the same text; branching is a fork. Copy and quoting are
  the interface's own and carry no protocol concept.
- Two protocol gaps stood between that set and a complete surface, and both are closed:
  `at` named a `task` entry, so a fork or a rewind from an assistant message had no way to
  say where it acts from — it may now name any entry of the record, and naming one the
  record does not hold is refused rather than answered with a copy of everything; and
  `session/rewind` required `text`, so there was no rewind that lands in place without
  sending anything — `text` is optional now, and an absent or blank one appends nothing.
- A settings page is navigated (sections, sub-pages, addressable section, horizontal strip
  on a narrow viewport), and a field is saved explicitly: one `config/set`, then a re-read
  of `config/describe`. It never shows "applied" — a change is written, and when the
  deployment reloads is the deployment's.
- Saving is staged and per section, the way DSH's settings form does it: edits are drafts
  until one Save writes them, an invalid draft blocks the save rather than being dropped, a
  failed save keeps the drafts, and leaving the page discards them. The per-field Save
  button the current shell has is replaced by one Save per section.
- Page switching has rules the current shell breaks: selecting a session must leave a
  management page; what is displayed must be bound to the session it was loaded for, so an
  in-flight attach shows no transcript rather than the previous one; a view belongs to a
  session and a tab is a session plus its view; closing a tab is `session/close` and leaves
  the record on disk; archived sessions are reachable through a control that shows them.
- An unanswered approval or question stays visible while it is pending — anchored to the
  conversation's edge — rather than only where it arrived in the stream.

**A second brake.** None of the above may be built by reading harness state; each item is
either the interface's own state, a protocol method that already exists, or a protocol
change listed in batch 2.

## 0.7.0 — desktop interface

**What it proves.** A desktop application can use every capability and shares its
interface code with the browser.

**Components.** `eutopia-desktop`.

**Acceptance.** The desktop and web builds expose the same feature set, and only
the shell code differs.

## Not migrated

Parts of the reference implementation this project does not migrate. Each states
its reason and its consequence.

| Item | Reason | Consequence |
|:--|:--|:--|
| Property-read syntax | Dependency reads are checked at expansion, so no run-time interception is needed | Dependency reads are written as a macro form |
| Value-comparison change detection | Change is decided by provider identity, so values need not be compared | In-place mutation of a shared object does not notify dependents |
| Exact recovery | The model guarantees observational equivalence only | An unload may leave residue that cannot be observed |

## Open questions

Recorded here rather than in a design document, because they are cheap and
unsettled:

- Which sandbox mechanism the terminal tool uses on macOS; Seatbelt is intended, and
  `sandbox-exec` is deprecated with no verified replacement.
- Whether a Guile native Windows build becomes usable; the confinement backend is
  independent of that answer.
- The session persistence format: one record per line, or a whole S-expression
  document.
- Whether observation segments are written per component or per instance.
- Whether the 0.1.0 terminal tool needs a pseudo-terminal; where one is needed,
  setting it up is a sequence of system calls.
- Whether a session record carries a project or a workspace, so `session/list` can
  group by one. The record has no such field today and the projection's `project` is a
  pure fold from a record to messages, not an affiliation — so grouping by project is a
  design decision rather than a field to add. The alternatives are a field on the record
  (written by whoever opens the session, which means a caller must decide it), a value
  read from the deployment document (one project per instance, which makes grouping
  pointless within an instance), or no grouping at all.
- **A fourth alternative, and the one to look at first: a project is an entity of its own,
  not a field on the session.** Hermes keeps `projects` (id, slug, name, description,
  primary_path, board_slug, archived) beside `project_folders` (project_id, path, label,
  is_primary), so a project names one primary working directory and *also* aggregates the
  other directories its work spans — the session then belongs to a project by id rather
  than carrying a string. `description` is where the intent of the affiliation is written,
  which is what a file like `IDEA.md` would say. Grouping by project follows from the
  relation instead of being a field the opener happens to set, and a session whose project
  was archived still resolves. The cost is a second thing to manage: a project must be
  created before a session can belong to it, which means a caller needs a way to say which
  one — either an explicit choice at session creation or a default.
