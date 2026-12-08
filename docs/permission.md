# Permission

Whether one operation may start. The decision is made before the process exists, so a
refused operation produces nothing at all.

## Scope

This document fixes the permission component: the shape of a decision, the shape of the
policy it is made against, and the conditions under which each is reached. It does not fix
the policy's content — that is a value the composition carries — nor how a human is asked,
which is `eutopia-approval`'s. It does not cover what a started process may reach, which is
`sandbox`'s, and it does not cover who may reach this instance, which is `access`'s.

## The decision happens before the start

An operation is permitted or refused before any of it runs. A refused operation produces no
process, no file, no network connection.

**The alternative is a process that starts and is then told no.** That process has already
inherited an environment, opened descriptors, and perhaps written something. Deciding
first means none of that happens.

## What a decision is made of

```scheme
(permission operation policy) → decision
```

| Part | Meaning |
|:--|:--|
| `operation` | What the caller asked to do, with the arguments it supplied |
| `policy` | The rules that decide, carried by the composition |
| `decision` | Whether the operation may start, and on what basis |

**An operation is a value, not a side effect.** It describes the action — the tool, the
arguments, the session it belongs to — without performing any part of it. Two operations
are equal when they describe the same action, so a decision can be recorded against the
operation rather than against an attempt.

**The policy is a value of configuration.** Which operations are permitted, and under what
conditions, is carried by the composition; this component reads it and applies it. It does
not invent a rule, and it cannot be talked out of one.

## The decision

```scheme
decision = (permitted basis) | (refused basis)
```

| Field | Meaning |
|:--|:--|
| `permitted` | The operation may start |
| `refused` | The operation may not start, and nothing has begun |
| `basis` | The rule that decided, named so a caller learns what the policy objects to |

**A refusal names its basis.** A caller that is told only "no" learns nothing about how to
come back with something the policy accepts; a caller told which rule refused learns what
the policy is.

**The decision is recorded, not inferred.** The same operation under the same policy
decides the same way; a refusal is not a prompt for a retry, and no sequence of attempts
persuades the component.

## Preconditions and postconditions

| Precondition | Postcondition |
|:--|:--|
| `operation` describes an action that has not begun | The decision is returned, and nothing about the operation has happened |
| `policy` is the composition's current policy | The decision is made against that policy and no other |
| The operation is permitted by `policy` | The decision is `(permitted, basis)`, and the caller may proceed |
| The operation is not permitted by `policy` | The decision is `(refused, basis)`, and no process, file or connection exists |
| The caller proceeds after a refusal | The same operation under the same policy refuses again |

**Nothing about the operation happens as a side effect of deciding.** Reading the policy,
matching the operation against it and constructing the decision leave the world as it was.

## What this component does not do

It does not decide what a human is asked. Whether an approval is needed, and of whom, is
`eutopia-approval`'s question; this component answers whether the operation may start.

It does not constrain a process that has started. Once an operation is permitted and a
process exists, what it may reach is `sandbox`'s.

It does not decide who may reach this instance. That is `access`'s question, asked before
any operation of this kind exists.

It does not decide what a model may propose. The model's freedom to ask is the agent
layer's; this component's freedom to refuse is its own.

## Composition

`permission` is named in the composition alongside the operations it gates, so a deployment
that starts nothing — one whose model talks but never acts — carries no gate.

## The obligation it carries

The layer this belongs to is necessary: a complete agent acts in a world it does not own.
`permission` ships with the harness, and it has no "disabled" configuration — a deployment
that permits nothing names no operations, rather than switching the component off.
