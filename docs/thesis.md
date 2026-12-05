# Thesis

English | [中文](thesis.zh.md)

Why Eutopia is built this way, and what would prove it wrong. This document
carries only argument: the rules it defends are stated in
[Architecture](architecture.md).

## Scope

This document justifies four claims. Each is written so that it can fail: a
claim whose falsification condition cannot be stated is not a claim it makes.

It does not cover thresholds, numeric calibration, scoring formulas or the
verification protocol — those are finer-grained, and they belong to the RSI
contract when one exists.

## The position

Two project shapes are available to anyone rewriting a harness in a second
language, and only one of them is worth doing.

The first is an **eidolon**: a copy that reproduces the original's behaviour in
a new syntax, justified by taste. It has no argument of its own, so it can
never be wrong, and for that reason it can never be right either.

The second is a **touchstone**: the rewrite exists to settle a question the
original could not settle. That is the shape this project takes, and the
question is narrow:

> If a language could evaluate a candidate, a policy and its evidence as the
> same kind of value, would self-improvement become auditable rather than
> merely possible?

The rest of this document states what "auditable" would have to mean, and what
would show that it does not hold.

## Claim 1 — one shape for candidate, policy, ledger and evidence

**Claim.** A candidate improvement, a retrigger policy, a ledger entry and the
evidence behind it can share one data shape, and one reader validates all four.

**Why it matters.** A harness that improves itself has to answer "was this
change adopted, and why" long after the fact. When those four things are four
formats — a diff, a configuration file, a record and a test report — the answer
requires four readers, and the record that ties them together is the one nobody
writes. When they share a shape, the record is the data.

**This is not a hypothesis about size.** A TypeScript harness in this fleet
already stores its ledger as S-expressions and reads it back through a
hand-written reader of roughly five hundred lines, because the format is not
native to its language. The same design in a Lisp costs one `read`. The claim
here is not that the Lisp version is smaller — it is that the reader *is* the
validator, so a record cannot be written that the validator does not
understand.

**Falsified if.** A candidate cannot be represented in the same shape as the
ledger entry that will judge it, without encoding it as an opaque string. If
the representation has to carry source text, this claim is decoration and
should be withdrawn.

## Claim 2 — role is data about an instance, not a build of it

**Claim.** One binary, given one policy file, is an orchestrator, a guardian or
an executor. Every behavioural difference between those roles is a field in
that file, not a branch in the code.

**Why it matters.** A role that lives in a build cannot be audited: to know
what an instance may do, a reviewer must reconstruct which build it runs, which
options it was compiled with, and which of those options any given code path
consults. A role that lives in a file is reviewed as a file.

**The corollary that is easy to miss.** If role differences come from
branches, then removing the policy file leaves a working harness with an
implied default role. If they come from data, the harness must refuse to start
without that data. The second behaviour is the one that makes the claim true,
and it is the one that will feel inconvenient.

**Falsified if.** Two roles cannot be produced from the same binary by
changing only the policy file — that is, if some role difference has to be
compiled in. The first time an `if` on the role name appears in the kernel, the
claim is already false, whatever the file says.

## Claim 3 — configuration and code are one layer

**Claim.** Reading a configuration file and loading a plugin are the same
operation, so the four-stage bridge a compiled-language harness needs —
parse, validate against a schema, compile, load — collapses into one step.

**Why it matters.** Each stage is a place where a document can be accepted and
then behave differently from what it says. A schema that is not the reader, a
compiler that changes evaluation order, a loader that resolves a name
differently from the validator — each is a gap between what the file states and
what runs.

**What the claim is not.** It is not that configuration should be executable
code. A tunable threshold is data. The claim is that the *format* of data and
the format of code are the same, so there is no second parser to keep in step
with the first.

**Falsified if.** A configuration value has to be interpreted by code that does
not also interpret source. Concretely: if the loader needs a hand-written
special case to read a field the reader itself accepted, the layers have not
collapsed and the claim is false.

## Claim 4 — the judge is unreachable, not merely protected

**Claim.** The component that decides whether an improvement was an
improvement is not reachable from the component that proposes improvements —
not by convention, not by a check, but because it does not exist in the
proposer's process, filesystem or credentials.

**Why it matters.** This is the load-bearing claim. The literature's boundary —
a candidate may revise internal critics but never the final assessment — is
routinely implemented as a rule that the candidate promises to respect. A rule
that the candidate can violate is not a boundary; it is a request. The only
version that survives contact with an agent that is genuinely trying to improve
itself is a physical one.

**The specific danger.** A language in which `eval` is cheap and modules are
first-class makes it natural to implement safety as a predicate: deny
`system`, deny `load`, deny this list of primitives. Such a predicate is
written by the same process it constrains, and is edited by the same tool that
edits everything else. Any design in this repository that puts the judge behind
a predicate has abandoned this claim.

**Falsified if.** There is any path from the improving process to the judge's
code, configuration or scoring data — including a writable copy, a load path
entry, an environment variable, or a credential that grants write access to the
judge's repository. One such path is enough; the claim is not "difficult to
reach".

## Platform scope, and the condition that reopens it

Eutopia targets POSIX hosts. This is a consequence of the implementation
language, stated here rather than discovered later:

- Guile has no working native 64-bit Windows build. The platform survey from
  the Scheme community does not list it, and the project's own tracker records
  that the build has not succeeded from the main branch.
- The MSYS2/Cygwin port provides Guile, but its `fork` is emulated and fails
  under the concurrent subprocess pattern an agent produces — which is the
  exact pattern a harness relies on.

**The condition that reopens this.** A Windows host enters scope when Guile
publishes a native build that passes the harness's own concurrency and
subprocess tests. When that happens, the platform layer is reopened as a
design question — not extended with conditional compilation. Conditional
compilation in the kernel is the signal that this document has been abandoned.

Similarly, macOS is expected to work but is not tested. The known gap is
process and pseudo-terminal handling, which belongs to the execution adapter,
not to the kernel.

## What this document refuses to argue

- **Kernel line count is not feasibility.** The composition kernel being small
  says nothing about the harness around it. An argument from kernel size is how
  a project with a defensible question becomes one that never ships.
- **Language purity is not a rationale.** Nothing here is justified by Scheme
  being Lisp. Where the claim rests on a mechanism, the mechanism is named;
  where a mechanism exists in both languages, no advantage is claimed.
- **Ecosystem reach is not a goal.** Eutopia will never host the plugin corpus
  of the harness it shadows. It connects to that ecosystem through protocols
  and text, which is the seam that actually exists.
