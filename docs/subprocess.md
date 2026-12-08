# Subprocess

Starting a program with its arguments, and owning what happens to it afterwards. The
component starts the process; everything about interpreting the command belongs to whoever
asked for it.

## Scope

This document fixes the subprocess component: what a start carries, what the component owns
for the process's lifetime, and what it deliberately does not decide. It does not fix which
programs may run — that is `eutopia-permission`'s decision — nor the constraints a process
runs under, which is [Isolation](isolation.md)'s.

## A start carries a program and its arguments

The component is given an executable and the arguments to run it with, and it starts that
program.

**It does not interpret a command string.** Shell syntax, quoting, pipelines and
redirection belong to whoever asked for the process: a caller that wants a shell builds a
command line for one, and a caller that wants a program passes a program.

**Argument defaults belong to the caller.** The component supplies none; a program's own
defaults are the program's.

## The component owns the process's lifetime

Once started, the process belongs to this component until it ends or the component releases
it.

**A process the component started is the component's to stop.** Releasing it ends the
process; there is no half-detached state in which a process runs with nothing responsible
for it.

**A process that outlives its caller is still owned.** Ownership does not transfer because
the caller went away.

## What the component does not decide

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
