# Program

English | [中文](program.zh.md)

How a deployment turns an instance document into something a person runs.

## Scope

This document fixes the program layer: what exists between a document on disk and a task being
answered. It does not define the document's syntax — that is [Instance](instance.md) — and it
does not define assembly, which is in [Assembly](assembly.md). It states one program and what
it is not.

## The program is not a component

**A component is loaded by an instance document; the program loads the document.** That is the
whole distinction, and it is why the program belongs to the package layer rather than to a
service key: nothing reaches it through `ctx-ref`, and no document names it.

| | Component | Program |
|:--|:--|:--|
| Named by | the instance document | the person running it |
| Reached through | a service key | the shell |
| Lives in | its own module, published by a package | the core package, as an executable |
| Exists when | the document asks for it | something has to be run |

**`boot` is the program's entry, and it is a procedure, not a component.** It takes a document
path and returns a procedure of one task:

```scheme
(boot "/etc/eutopia/instance.scm")
;; => (lambda (task) ...) ; answers with the loop's conclusion
```

**The four things it does are the whole program.** Each belongs to a layer that already exists;
`boot` does not add a fifth.

1. **Read and assemble** — `assembly-load`, which is composition's work and the kernel's.
2. **Take the services the document provided** — the model layer's `call`, the loop's
   `configure!` and `run`, the registry's `create`, the session's `open`.
3. **Wire them** — the model service's call becomes the loop's provider, because the model
   layer knows nothing of a loop and the loop knows nothing of a provider.
4. **Answer one task** — start the loop, drive it to its conclusion, return the answer.

**It adds no component and reads no configuration of its own.** Everything it needs came from
the document; a value it invented would be a second place a deployment is configured.

## Sessions: more than one task over one program

**`boot-sessions` is the entry a long-running harness behind a protocol surface uses.** It
takes the same document path and returns a source of sessions instead of one task:

```scheme
(boot-sessions "/etc/eutopia/instance.scm")
;; => ((open . ...) (prompt . ...) (live? . ...) (close . ...))
```

**A session is a record and an agent over it.** `open` makes one; `prompt` runs a turn on it
and answers with the loop's conclusion; a second prompt continues the same conversation,
because the record is the same. `close` ends it.

**The source is provided on the root context as `sessions`.** A component whose
effect body is a client of sessions — the protocol host — reads it by key and does not import
this module; that is how a deployment reaches the harness over a protocol without the
protocol knowing the harness.

**`boot` and `boot-sessions` do the same four things up to wiring.** A document assembled once
serves either.

## Where a deployment's data lives

**One deployment is one instance, and the instance's name is the directory.** A deployment's
data — session records, the protocol host's mapping — lives under a home that this module's
`(eutopia home)` resolves:

| Platform | Home |
|:--|:--|
| Linux, macOS, BSD | `$XDG_DATA_HOME/eutopia/<name>` (default `~/.local/share/eutopia/<name>`) |
| Windows | `%LOCALAPPDATA%\eutopia\<name>` |

Two environment variables override the default, on every platform: `EUTOPIA_HOME` is the
whole deployment directory (the `<name>` level replaced), and `EUTOPIA_AGENTS_HOME` is the
shared agents directory (default `~/.agents`).

**The deployment's name is required and has no default.** `instance` must carry a `name` —
the deployment's ipsitas — and a document that names none is refused at composition, before
anything is assembled. A program that invented a name would be configuring the deployment
from a second place, and two deployments given the same invented name would write to one
home.

## What it reports

**A document that cannot produce a running harness fails before a task starts.** A component no
module provides, a format nobody registered, a loop whose model cannot be reached: each is
reported at boot, because a deployment that learns this from an empty answer has learned it too
late to tell an empty answer from a refused task.

**A failure is reported as the kind the layer named.** The loop's closed set is not translated
into prose: `refused`, `rate-limited`, `context-too-long`, `transport` reach the caller as
themselves, so a wrapper can branch rather than parse.

**The answer is what the model produced.** The program does not reformat it, does not add a
header, and does not wrap it. Whether it was the right answer is not the program's to judge.

## What it is not

**It is not a resident process.** It runs one task and exits. A later release may hold a
long-running harness behind a protocol surface; this one does not, and a program that stays
resident would be that release's work rather than a variation on this one.

**It is not a frontend.** A deployment that runs no command line carries no shell, and the
program that starts it is not a frontend either: what it hands the task to is a component the
document named.

**It is not the protocol surface.** Nothing reaches this program over a socket; a client that
does is a later release's entry, and it will not be this one renamed.

**It carries no default instance.** There is no document built in, in the same way there is no
default role: a path that names nothing is an error before anything starts.

## The run's event sink

**The sink is bound for the run, not passed to the procedure `boot` returns.** That procedure keeps
one argument, the task; a deployment that wants events binds a sink around the run, the same way it
binds the progress stream, and a run with no sink produces the answer alone.
