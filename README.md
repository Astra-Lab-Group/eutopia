# Eutopia

English | [中文](README.zh.md)

> An eidolon of Astra Harness — a shadow, a phantom, a utopia in Guile Scheme.
> But a touchstone's whole purpose is to put a shadow to the test.

Eutopia is an experimental agent harness written from first principles in
Guile Scheme. It is not a DeepSeek Harness distribution, not a fork of
Astra Harness, and not a rewrite of either: it shares protocols and data
formats with them, never code.

The name is the `eu-` half of More's *Utopia* — the promise, not the excuse.
`ou-topos` says "no such place"; `eu-topos` says "a better one, and it can be
tested". A claim in this project without a refutation condition is not part of
it.

**Scope: POSIX hosts.** Windows and macOS are not in the current delivery
scope; the reasons and the conditions that would reopen the question are
recorded in [Thesis](docs/thesis.md).

## What this project claims

Four claims, each with a condition under which it is wrong. They are stated in
full — and only there — in [Thesis](docs/thesis.md):

1. A candidate, a policy, a ledger entry and its evidence are structurally
   identical, so one reader validates all four.
2. Role is data, not a build: the same binary is an orchestrator, a guardian or
   an executor depending on one policy file.
3. Configuration and code are one layer, so the parse → validate → compile →
   load bridge disappears.
4. The judge is unreachable at the process and filesystem boundary, not by
   convention.

Claim 4 is the load-bearing one. If it fails, the project has no argument.

## Documentation

| Document | Type | Answers |
|:--|:--|:--|
| [Architecture](docs/architecture.md) | reference | what the system is, and what may cross each boundary |
| [Distribution](docs/distribution.md) | reference | how a module is obtained, and why there is exactly one way |
| [Developing](docs/developing.md) | how-to | build, test and pin a module while iterating |
| [Thesis](docs/thesis.md) | explanation | why it is built this way, and what would falsify it |
| [Naming](docs/naming.md) | explanation | why *Eutopia*, and what the name obliges |
| [Terminology](docs/terminology.md) | appendix | the vocabulary, in three languages |

## Working on it

Everything is a document until the thesis is reviewed: the harness source does
not exist yet, and `PLAN.md` states the conditions under which each milestone
stops rather than continues.

## Licence

AGPL-3.0-or-later. See [LICENSE](LICENSE).
