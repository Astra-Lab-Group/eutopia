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
recorded in [Design rationale](docs/explanation/design-rationale.md).

## What this project claims

Three claims, each with a condition under which it is wrong. They are stated in
full — and only there — in [Design rationale](docs/explanation/design-rationale.md):

1. The judge is unreachable at the process boundary, not by convention: it does
   not exist in the proposer's address space, filesystem or credentials.
2. Role is data, not a build: the same binary is an orchestrator, a guardian or
   an executor depending on one policy file.
3. Configuration is a program: loading an instance is evaluating it, so there is
   no parse → validate → compile → load bridge.

Claim 1 is the load-bearing one. If it fails, the project has no argument.

## Documentation

| Document | Type | Answers |
|:--|:--|:--|
| [Architecture](docs/explanation/architecture.md) | reference | what the system is, and what may cross each boundary |
| [Instance](docs/reference/instance.md) | reference | what an instance document declares and what loading does |
| [Assembly](docs/reference/assembly.md) | reference | how a document becomes running components, and how one is replaced |
| [Program](docs/reference/program.md) | reference | how a deployment turns a document into something a person runs |
| [Agent](docs/reference/agent.md) | reference | the registry, the loop, the prompt and the record it drives |
| [Model](docs/reference/model.md) | reference | the model vocabulary, providers, formats and failures |
| [Credentials](docs/reference/credentials.md) | reference | where a secret comes from, and what may read it |
| [Isolation](docs/reference/isolation.md) | reference | how the processes the harness starts are constrained |
| [Protocol](docs/reference/protocol.md) | reference | the outward interface: transport, sessions, capabilities |
| [Configuration](docs/reference/configuration.md) | reference | the deployment's configuration as a surface reads and changes it |
| [Session](docs/reference/session.md) | reference | how a task is recorded, projected and compacted |
| [Tools](https://github.com/Astra-Lab-Group/eutopia-tools/blob/master/docs/reference/registry.md) | reference | how a capability is declared, called and returned |
| [RSI](docs/reference/rsi.md) | reference | observation, thresholds, requests and the ledger |
| [Judge](docs/reference/judge.md) | reference | the judging process, its interface and its boundary |
| [Delegation](docs/reference/delegation.md) | reference | subagents, teams and long-running goals |
| [Interface](docs/reference/interface.md) | reference | the web and desktop clients and their boundary |
| [Distribution](docs/explanation/distribution.md) | reference | how a module is obtained, and why there is exactly one way |
| [Installing](docs/howto/installing.md) | how-to | obtain a running instance and verify it |
| [Developing](docs/howto/developing.md) | how-to | build, test and pin a module while iterating |
| [Design rationale](docs/explanation/design-rationale.md) | explanation | why it is built this way, and what would falsify it |
| [Naming](docs/explanation/naming.md) | explanation | why *Eutopia*, and what the name obliges |
| [Terminology](docs/appendix/terminology.md) | appendix | the vocabulary, in three languages |

## Working on it

Everything is a document until the rationale is reviewed: the harness source does
not exist yet, and `PLAN.md` states the conditions under which each milestone
stops rather than continues.

## Licence

AGPL-3.0-or-later. See [LICENSE](LICENSE).
