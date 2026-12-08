# Subprocess

Starting a program with its arguments, and owning what happens to it afterwards. The
component starts the process; everything about interpreting the command belongs to whoever
asked for it.

## Scope

This document fixes the subprocess component: the shape of a start, what the component owns
for the process's lifetime, what a result reports, and what it deliberately does not
decide. It does not fix which programs may run — that is `eutopia-permission`'s decision,
made before this component is called — nor the constraints a process runs under, which is
[sandbox](isolation.md)'s, nor how a shell command is built, which belongs to
`eutopia-tool-terminal`.

## A start carries a program and its arguments

```scheme
(start program arguments) → handle
```

| Part | Meaning |
|:--|:--|
| `program` | The executable to run |
| `arguments` | The arguments to run it with, in order |
| `handle` | The running process, owned by this component |

**It does not interpret a command string.** Shell syntax, quoting, pipelines and
redirection belong to whoever asked for the process: a caller that wants a shell builds a
command line for one, and a caller that wants a program passes a program.

**Argument defaults belong to the caller.** The component supplies none; a program's own
defaults are the program's.

**A start that cannot begin reports why and begins nothing.** An executable that does not
exist, or one this user may not run, is an error the caller receives — not a process that
starts and immediately fails.

## The component owns the process's lifetime

```scheme
(handle) → result
(release handle) → void
```

Once started, the process belongs to this component until it ends or the component releases
it.

**A process the component started is the component's to stop.** Releasing it ends the
process; there is no half-detached state in which a process runs with nothing responsible
for it.

**A process that outlives its caller is still owned.** Ownership does not transfer because
the caller went away.

**Reading the result waits for the process to end.** A handle that has not finished yields
nothing yet; it does not yield a partial result that would be mistaken for the whole.

## What a result reports

| Field | Meaning |
|:--|:--|
| `status` | How the process ended: exited, or killed by a signal |
| `code` | The exit code, when it exited |
| `signal` | The signal, when it was killed |
| `stdout`, `stderr` | What the process wrote, bounded by the caller's limit |

**How a process ended is a fact, not a verdict.** A non-zero exit is a result the caller
reads; it is not an error the component raises. The distinction matters because a caller
may be waiting for a command that is *expected* to fail.

**A caller's limit is respected.** Output beyond the caller's bound is dropped, not
buffered without end; the result says it was truncated.

## Preconditions and postconditions

| Precondition | Postcondition |
|:--|:--|
| `program` is an executable the caller may run | A process exists, and `handle` refers to it |
| `program` is not executable, or not permitted | An error is returned, and no process exists |
| The caller releases a handle | The process ends, and no half-detached process remains |
| The caller reads a handle whose process has ended | `status`, `code`/`signal` and output are reported |
| The caller reads a handle whose process is still running | Nothing yet: the read waits |
| The caller's output limit is exceeded | The output is truncated, and the result says so |

**Nothing about interpreting the command happens here.** The component starts the program
the caller named with the arguments the caller supplied, and reports what happened; whether
that was what the caller meant is the caller's question.

## What this component does not decide

It does not decide whether the operation may start. That is `eutopia-permission`'s
decision, made before this component is called.

It does not decide what the process may reach. Once a process exists, the constraints it
runs under are the sandbox's — see [Isolation](isolation.md).

It does not decide what the output means. Reading a program's output, and deciding whether
it succeeded, belongs to the caller that asked for the process.

**It does not interpret a command.** A command's meaning is the caller's; the component's
is only to start the program the caller named.

## Composition

`subprocess` is named in the composition alongside the programs a deployment runs, so a
deployment that starts nothing — one whose model talks but never acts — carries no process
component.

## The obligation it carries

The layer this belongs to is necessary: a complete agent acts in the world beyond its own
process. `subprocess` ships with the harness, and it has no "disabled" configuration — a
deployment that starts nothing starts nothing, rather than switching the component off.
