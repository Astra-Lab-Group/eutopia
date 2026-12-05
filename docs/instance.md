# Instance

English | [中文](instance.zh.md)

The structure of an instance document: what it declares, what each field means, and
what happens when it is loaded.

## Scope

This document fixes the syntax and semantics of an instance document. It does not
define any component's configuration shape — that belongs to the component — and it
does not describe the loader's implementation.

## What an instance document is

An instance document is a Scheme program describing a running harness instance: its
role, which components it assembles, what configuration each receives, and its
policy thresholds.

Loading it is evaluating it. Every constructor in the document is an ordinary Scheme
expression; there is no second evaluation rule.

```scheme
(eutopia
  (instance
    (name "sl00-executor")
    (role executor))

  (components
    (component
      (id llm)
      (name eutopia-llm-deepseek)
      (version "0.1.0")
      (config ((endpoint "https://api.example.com") (model "chat-1"))))
    (component
      (id terminal)
      (name eutopia-tool-terminal)
      (version "0.1.0")
      (inject sandbox subprocess)))

  (policy
    (thresholds
      (min-count 5)
      (min-growth 3)
      (cooldown-hours 48)
      (window-hours 168))))
```

## Top-level structure

| Form | Required | Meaning |
|:--|:--|:--|
| `instance` | Yes | The instance's identity and role |
| `components` | Yes | Which components to assemble; at least one |
| `policy` | No | Thresholds and other tunable parameters |
| `judge` | No | The judge process's address and credential scope; omitted means improvement is disabled |

**A missing `instance` or `components` is a construction error.** The loader performs
no syntactic pre-check; the constructors fail when a required field is absent.

## `instance`

| Field | Required | Meaning |
|:--|:--|:--|
| `name` | Yes | Instance name. Used for observation records, session ownership, logging |
| `role` | Yes | `orchestrator` / `guardian` / `executor` |

**Loading fails when `role` is absent.** There is no default role.

`name` should be unique within a deployment. The loader does not enforce it, but two
instances sharing a `name` write to the same observation directory and produce
mutually incompatible segments.

## `components`

Each entry is one component row.

| Field | Required | Meaning |
|:--|:--|:--|
| `id` | Yes | Unique within the instance. A second row with the same `id` replaces the first |
| `name` | Yes | Resolution key, resolved to loadable source |
| `version` | No | Semantic version, resolved to a tag |
| `commit` | No | Locks a specific commit; used during development |
| `inject` | No | Service names this component depends on |
| `config` | No | Configuration passed to the component; its shape is the component's own |

**At least one of `version` and `commit` is required.** Neither is a construction
error; both means `commit` wins and loading records a warning.

**`id` decides replacement.** An instance's component set is keyed by `id`; a later row
with the same `id` replaces the earlier one rather than accumulating.

## `policy`

| Field | Meaning |
|:--|:--|
| `thresholds` | The three gates that trigger an improvement request, and the observation window |
| Other | Defined by whichever component consumes it |

Threshold semantics are in the [RSI contract](rsi.md). This document fixes only their
position in the instance document: a section under `policy`, not any component's
`config`.

Thresholds are a property of the instance, not of a component. The same component set
with different thresholds is two different instances.

## `judge`

| Field | Required | Meaning |
|:--|:--|:--|
| `command` | Yes | Command line that starts the judge process |
| `scope` | Yes | Paths the judge may see; the harness holds these read-only |

**Omitting the section disables the improvement layer.** An instance without a `judge`
section cannot file improvement requests; if `eutopia-rsi` is also assembled, loading
fails. Two contradicting declarations surface at load time rather than at the first
improvement.

## What happens on load

```mermaid
sequenceDiagram
    participant L as Loader
    participant D as Instance document
    participant C as eutopia-cordis
    participant P as Component

    L->>D: Read and evaluate
    D-->>L: An instance record
    L->>L: Check required fields
    L->>C: Establish the root context
    loop Each component row, in dependency order
        L->>C: Provide a context
        C->>P: Load and run the effect body
        P-->>C: The services this component provides
    end
    C-->>L: All components active or waiting
```

**Evaluation precedes loading.** Any construction failure in the document — missing
field, wrong type, an endpoint that is not a valid URL — happens before the first
component loads.

**Order is not the written order.** Loading order follows dependency satisfaction; a
component activates when its declared dependencies appear. Written order affects only
the replacement relation between rows sharing an `id`.

## Development and production

| Scenario | How to write it |
|:--|:--|
| Pinning a released version | `(version "0.1.0")` |
| Working against a local tree | `(commit "abc1234")` |
| Two instances differing only in thresholds | The same `components`, a different `policy` |

A development override does not create a second acquisition path. `(commit ...)` is
another input to the same resolver, not an entry beside it. See
[Distribution](distribution.md).

## What this document does not decide

- The shape of any component's `config`: in that component's own documentation.
- How the resolver turns `name` and `version` into source: in [Distribution](distribution.md).
- Threshold values and judgement formulas: in the [RSI contract](rsi.md).
