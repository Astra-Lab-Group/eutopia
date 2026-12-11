# Design rationale

English | [中文](design-rationale.zh.md)

Why Eutopia is built this way, and what would prove it wrong. This document is
Explanation: it carries argument and trade-offs, not rules — the rules are in
[Architecture](architecture.md).

## Scope

This document justifies three claims. Each is written so that it can fail: a
claim whose refutation condition cannot be stated is not a claim this project
makes.

It does not cover thresholds, numeric calibration, scoring formulas or the
verification protocol — those are finer-grained, and belong to the
[RSI contract](../reference/rsi.md).

## The position

Two project shapes are available to anyone rewriting a harness in a second
language, and only one of them is worth doing.

The first is an **eidolon**: a copy that reproduces the original's behaviour in
a new syntax, justified by taste. It has no argument of its own, so it can never
be wrong — and for that reason it can never be right either.

The second is a **touchstone**: the rewrite exists to settle a question the
original could not settle. That is the shape this project takes, and the
question is narrow:

> Can an agent that improves itself be arranged so that it cannot reach the part
> that judges it — making that impossibility structural rather than
> disciplinary?

The rest of this document states what the three claims must mean, and what would
show they do not hold.

## Claim 1 — the judge is unreachable, not merely protected

**Claim.** The component that decides whether an improvement really is an
improvement is unreachable from the component that proposes improvements — not
by convention, not by a check, but because it does not exist in the proposer's
process, filesystem or credentials.

**Why it matters.** This is the load-bearing claim. The boundary the literature
gives — a candidate may revise internal critics but never the final assessment —
is routinely implemented as a rule the candidate promises to respect. A rule the
candidate can violate is not a boundary; it is a request. The only version that
survives contact with an agent genuinely trying to improve itself is a physical
one.

**The specific danger.** In a language where `eval` is cheap and modules are
first-class, implementing safety as a predicate is natural: deny `system`, deny
`load`, deny this list of primitives. Such a predicate is written by the same
process it constrains, and edited by the same tool that edits everything else.
Any design in this repository that puts the judge behind a predicate has
abandoned this claim.

**Falsified if.** There is any path from the improving process to the judge's
code, configuration or scoring data — including a writable copy, a load-path
entry, an environment variable, or a credential granting write access to the
judge's repository. One path is enough; the claim is not "difficult to reach".

**Mechanism.** The judge is a separate process, running in its own namespace,
with its own source and its own credential scope. Its only channel to the
harness is observations sent one way. Filesystem permission does not constitute
this boundary: permission can be bypassed by a mount, a privilege escalation or
a misconfiguration, while unreachable address space cannot.

## Claim 2 — role is data about an instance, not a build of it

**Claim.** One binary, given one policy file, is an orchestrator, a guardian or
an executor. Every behavioural difference between those roles is a field in that
file, not a branch in the code.

**Why it matters.** A role that lives in a build cannot be audited: to know what
an instance may do, a reviewer must reconstruct which build it runs, which
options it was compiled with, and which of those options any given code path
consults. A role that lives in a file is reviewed as a file.

**The corollary that is easy to miss.** If role differences come from branches,
then removing the policy file leaves a working harness with an implied default
role. If they come from data, the harness must refuse to start without that
data. The second behaviour is the one that makes the claim true, and it is the
one that will feel inconvenient.

**Falsified if.** Two roles cannot be produced from the same binary by changing
only the policy file — that is, if some role difference has to be compiled in.
The first time an `if` on the role name appears in the kernel, the claim is
already false, whatever the file says.

## Claim 3 — configuration is a program

**Claim.** An instance's configuration is a Scheme program. Loading it is
evaluating it. There is therefore no multi-stage bridge of
"parse → validate against a schema → compile → load".

**Why it matters.** Each stage is a place where a document can be accepted and
then behave differently from what it says. A schema that is not the reader, a
compiler that changes evaluation order, a loader that resolves a name
differently from the validator — each is a gap between what the file states and
what runs.

**What the claim is not.** It is not that every value in a configuration must be
code. A tunable threshold is data. The claim is that the *format* of data and the
format of code are the same, so there is no second parser to keep in step with
the first.

**Falsified if.** The loader needs a hand-written special case to read a field
the reader itself already accepted. Concretely: if expressing any logic in a
configuration forces the system to introduce an expression mechanism independent
of the reader — with its own evaluation rules, its own validation rules, and the
need to explain that exception to an editor — then the layers have not merged
and the claim is false.

**Cost.** An instance file can execute arbitrary code. Write access to the file
is therefore execution access to the process, and "who may modify the
configuration" is a security question rather than a deployment one. The
alternative that refuses this cost is to introduce an independent expression
mechanism, and that mechanism brings back three problems: independent evaluation
rules, independent validation rules, and the need to explain the exception to an
editor. One constraint follows: an instance file carries the same trust level as
the process it starts, and its distribution is governed as code.

## Platform support is carried by backends

The mechanism that confines a process belongs to the host, so the harness carries
one backend per mechanism and names none of them in the kernel.

| Host | Backend | Enforcement |
|:--|:--|:--|
| Linux | `bwrap`, plus cgroup v2 where mounted | `full` for the classes it declares |
| macOS | `sandbox-exec` (Seatbelt) | Profile generated; enforcement not verified |
| Windows | Restricted token and a Job Object | Profile generated; enforcement not verified |

**"Profile generated" is a separate claim from "enforced", and the two are named separately.** A
generator is a function from a policy to the profile a host's mechanism reads; it can be asserted
without the host, and it is. Whether that mechanism enforces the profile can only be observed on
the host, and this release ships neither. A deployment on either platform is told at load which
half it has, so the difference is a stated fact rather than an assumption the operator makes.

**A backend declares the constraint classes it can establish.** A policy that
asks for a class no available backend declares fails to resolve, and no process
starts.

**Enforcement is a reported fact, not a promise.** A backend that governs only a
subset of what a mode promises reports `partial` together with the boundary it
cannot cross. A consumer that needs an absolute boundary rejects it rather than
assuming one.

**Selection happens while the composition loads.** A host names a chain of
candidate backends in preference order; each candidate is probed for the
capability it claims, and the first usable one serves the instance. A host with
no usable candidate fails at the first start and names what it looked for. A
second mechanism for the same host is a second backend, not a branch in the
existing one.

## Two independent conditions for a host

A host needs a Guile that runs and a backend that confines. They fail separately,
and settling one says nothing about the other:

| Host | Guile | Confinement backend | State |
|:--|:--|:--|:--|
| Linux | Native | `bwrap` | Supported |
| macOS | Available outside Guix; Guix does not target Darwin | Seatbelt | Intended, no backend yet |
| Windows | No native 64-bit build; MSYS2 `fork` is emulated | ACL restricted token | Intended, no backend yet |

**macOS: Seatbelt rests on a deprecated mechanism.** `sandbox-exec` ships today
and Apple has deprecated it. If it is removed, the backend cannot be replaced or
probed, and macOS falls to running without confinement rather than to a weaker
one.

**Windows: a native Guile build settles the language question only.** Confinement
on Windows is Job Objects and restricted tokens — a mechanism the Linux backend
does not reach. Neither condition is met by conditional compilation in the
kernel: a host that confines differently gets a different backend.
