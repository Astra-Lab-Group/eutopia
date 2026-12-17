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

**`boot-serve` drives the surface a document declares.** It takes the same path and answers a
procedure that serves the protocol surface the document assembled — or `#f` for a document
that assembles none, which is a one-shot deployment and whose entry is `boot`:

```scheme
(boot-serve "/etc/eutopia/agent.scm")
;; => (lambda () ...)   ; serves the surface until the input ends
;; => #f                ; this document declares no surface
```

**A document may declare more than one surface.** The protocol host, the ACP adapter and the direct
wire are core components, so a profile that keeps the core carries all three; one connection
speaks one wire, and `boot-serve` takes an optional surface name (`acp` or `direct`) to choose.
With none named it serves ACP when the document has it, the direct wire otherwise.

**The document decides the form; the launcher does not.** A profile and its patch decide
whether a deployment is a one-shot run or a surface a client drives. A flag choosing between
them would be a second place the form is stated, and the two could disagree.

**The driver binds the event sink for the connection it serves.** The protocol service carries
the notifier its connection owns; `boot-serve` binds it around the run, so what the model
produces while a prompt runs reaches the client as it arrives. The transport is the only
writer.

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

**A document that names no instance is still named.** `instance` must carry a `name`, but a
deployment started without one is given `default` — or `default-1`, `default-2` when that
directory is already taken — and the name is written back into the document, so the
deployment keeps it.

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

**It is resident only when the document declares a surface.** `boot` runs one task and exits;
`boot-serve` serves the surface the document assembled until the input ends. Which of the two
a deployment is, is its document's answer — not the program's to choose.

**It is not a frontend.** A deployment that runs no command line carries no shell, and the
program that starts it is not a frontend either: what it hands the task to is a component the
document named.

**It is not the protocol surface.** `boot-serve` drives the surface the document assembled; it
does not define the wire. A client reaches the harness through the adapter the document named,
and this module only hands the connection to it.

**It carries no default instance.** There is no document built in, in the same way there is no
default role: a path that names nothing is an error before anything starts.

## The run's event sink

**The sink is bound for the run, not passed to the procedure `boot` returns.** That procedure keeps
one argument, the task; a deployment that wants events binds a sink around the run, the same way it
binds the progress stream, and a run with no sink produces the answer alone.
