# Architecture

English | [中文](architecture.zh.md)

What Eutopia is, and what may cross each boundary. Every rule names the
mechanism it rests on; the argument for the rule is in [Thesis](thesis.md), and
is not repeated here.

## Scope

This document states structure: the composition model, the boundaries, and the
identity of a plugin. It fixes those down to the level of an interface, and no
finer.

Reward formulas, numeric thresholds, scoring weights and the verification
protocol are finer-grained than this document, and are not its subject.

## Composition model

Eutopia composes from **components** in a single context. The model is the one
stated in *A Programming Paradigm for Spatiotemporal Composability*
(arXiv:2608.25512): every context transformation carries an inverse the runtime
holds, and every context change is classified against a component's declared
dependencies to drive its activation.

| Axis | Rule | Mechanism |
|:--|:--|:--|
| Time | A component's effects are revertible; unloading restores the context | an owned disposer stack, unwound in reverse |
| Space | A component declares what it needs; activation follows availability | declared dependency set, resolved against the context |
| Shape | Data, configuration and code share one syntax | the reader is the validator |

Three rules follow and are not negotiable:

1. **Nothing is registered without a disposer.** A registration made outside
   the effect mechanism does not exist, because it cannot be undone.
2. **A component never imports another by name.** It declares a dependency and
   receives whatever the context provides. A direct import is a second
   composition path and is refused in review.
3. **The loader is the only way in.** A module reached by any route other than
   the loader bypasses configuration, dependency resolution and disposal.

## Boundaries

```mermaid
flowchart LR
    subgraph outside["Outside"]
        UI["ACP client"]
        Guix["Guix channel"]
        OS["Host processes"]
    end
    subgraph inside["Eutopia process"]
        L["loader"] --> K["kernel: context, effects, dispatch"]
        K --> P["components"]
    end
    UI <-->|"ACP over stdio"| P
    Guix -->|"module source"| L
    P -->|"spawn, never link"| OS
```

Four boundaries, each with one crossing rule:

| Boundary | May cross | May not cross |
|:--|:--|:--|
| Process ↔ client | ACP messages | any in-process call |
| Channel ↔ loader | module source at a pinned commit | anything resolved at run time |
| Component ↔ component | declared dependencies through the context | direct import |
| Harness ↔ host | a spawned process with an explicit policy | a linked library that reaches outside the sandbox |

The fourth is the one that matters most and is easiest to violate: **isolation
lives in the operating system, never in the language.** A Scheme predicate that
denies primitives is not a boundary; it is a filter written by the process it
constrains. Where isolation is needed, the harness spawns a process under a
policy the host enforces — it does not evaluate untrusted code in its own image.

## Plugin identity

A plugin is **a row in a policy file**, not a package.

```scheme
(plugin
  (id sandbox-policy)
  (name (eutopia sandbox))
  (inject connection tools)
  (config ((mode workspace-write))))
```

| Field | Meaning | Consequence |
|:--|:--|:--|
| `id` | stable identity, unique in the instance | another row with the same `id` replaces this one |
| `name` | a resolution key, not a path | how the source is obtained is the resolver's business |
| `inject` | required services | activation waits for them; loss of one deactivates |
| `config` | validated data | read by the same reader that reads code |

**Replacing a plugin means writing a row with the same `id`.** It does not mean
installing something. This is what makes role a property of data: the same
binary, given a file that replaces `sandbox-policy`, runs a different instance.

**A plugin is not a package.** Whether its source arrives compiled into the
binary, from a directory, or from a pinned module in a channel is decided by the
resolver and affects nothing above this section. See
[Distribution](distribution.md) for the one resolver this project supports.

## Role

An instance's role is a field in its policy file, and the kernel reads it as
data:

| Role | Observes | Improves | Reports to |
|:--|:--|:--|:--|
| orchestrator | yes | yes, after asking | the user |
| guardian | yes | no | the user, when the orchestrator is unreachable |
| executor | yes, cheaply | no | the orchestrator |

**The kernel must refuse to start without a role.** A default role is a
compiled-in branch wearing a data file's clothes, and it defeats the purpose of
putting the role in the file at all.

## What this document does not decide

The ACP surface, the resolution order of the loader, and the RSI contract each
have their own document. This one states only that the boundaries above exist
and what may cross them.
