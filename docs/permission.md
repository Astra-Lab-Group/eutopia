# Permission

Whether one operation may start. The decision is made before the process exists, so a
refused operation produces nothing at all.

## Scope

This document fixes the permission component: what a decision covers, when it is made, and
what a refusal means. It does not fix the policy that decides — the policy is a value the
composition carries — and it does not fix how a human is asked, which is
`eutopia-approval`'s. It does not cover sandboxing, which is [Isolation](isolation.md)'s.

## The decision happens before the start

An operation is permitted or refused before any of it runs. A refused operation produces no
process, no file, no network connection.

**The alternative is a process that starts and is then told no.** That process has already
inherited an environment, opened descriptors, and perhaps written something. Deciding
first means none of that happens.

## What a decision covers

A decision is about one operation: the thing the caller asked to do, with the arguments it
supplied.

**The decision is made against the policy the composition carries.** Which operations are
permitted, and under what conditions, is a value of configuration — not a rule this
component invents, and not a rule it can be talked out of.

**The decision is recorded.** A refusal says which operation was refused and on what
basis, so a caller learns what the policy object to rather than only that it did.

## What a refusal is not

A refusal is not an error in the operation. The operation never began.

**A refusal is not a permission the caller may retry its way around.** The same operation
under the same policy refuses again; there is no sequence of attempts that persuades the
component.

## What this component does not do

It does not decide what a human is asked. Whether an approval is needed, and of whom, is
`eutopia-approval`'s question; this component answers whether the operation may start.

It does not constrain a process that has started. Once an operation is permitted and a
process exists, what it may reach is the sandbox's — see [Isolation](isolation.md).

It does not decide what a model may propose. The model's freedom to ask is the agent
layer's; this component's freedom to refuse is its own.

## Composition

`permission` is named in the composition alongside the operations it gates, so a deployment
that starts nothing — one whose model talks but never acts — carries no gate.

## The obligation it carries

The layer this belongs to is necessary: a complete agent acts in a world it does not own.
`permission` ships with the harness, and it has no "disabled" configuration — a deployment
that permits nothing names no operations, rather than switching the component off.
