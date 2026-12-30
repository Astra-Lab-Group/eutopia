# Instance

English | [中文](instance.zh.md)

The structure of an instance document: what it declares, what each field means, and
what happens when it is loaded.

## Scope

This document fixes the syntax and semantics of an instance document. It does not
define any component's configuration shape — that belongs to the component — and it
does not describe the loader's implementation.

The shape of any component's `config` is in that component's own documentation.
How the resolver turns `name` and `version` into source is in [Distribution](../explanation/distribution.md).
Threshold values and judgement formulas are in the [RSI contract](rsi.md).

## What an instance document is

An instance document is a Scheme program describing a running harness instance: its
role, which components it assembles, what configuration each receives, and its
policy thresholds.

Loading it is evaluating it. Every constructor in the document is an ordinary Scheme
expression; there is no second evaluation rule.

```scheme
(ipsitas
  (name "sl00-executor")
  (role executor)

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

## Three things a deployment decides

**An instance document answers three questions, and they are separable: what is
assembled, who this deployment is, and how this deployment differs from the standard.**

| Layer | Where it lives | Reusable |
|:--|:--|:--|
| Component | One row in `components` | Yes |
| Bundle | A reusable group of rows | Yes |
| Profile | A reusable form of clauses | Yes |
| **Ipsitas** | The document itself | **No** |
| Patch | `(patch ...)` in this document | **No** |

**The document is the ipsitas**: its root form is `(ipsitas ...)`, and the name, role and
persona that say who this deployment is are its own fields, beside the profile and the
patch. A profile is reused by every deployment that serves the same surface; the ipsitas
belongs to one.

**A bundle is a set of rows that belong together**: a shared core, an entry surface, a
distribution's own additions. A bundle is a file, and a profile is a file that names bundles
and adds what makes a form — more components, or a server it starts. (A profile is a module
too; the form is spelled out in assembly.md §Bundles and profiles are modules.)

```scheme
;; eutopia/profile/acp.scm — reusable
(define profile
  '((bundle eutopia)     ;; the bundles this form stacks
    (serve acp)))        ;; the resident server it starts
```

```scheme
;; eunomia.scm — one deployment
(ipsitas
  (name "eunomia")
  (role orchestrator)
  (persona "...")
  (profile acp)
  (patch
    (component (id system-prompt)
      (config (personaPrefix "...")))))
```

**Ipsitas and patch live in the ipsitas document and nowhere else, because they are
facts about this deployment rather than about how components are assembled.** A profile
named `acp` is used by every deployment that serves ACP; the name `eunomia` belongs to one.

**Why `ipsitas`.** `identity` already means deciding whether two things are the same: a
session id, a routing key, the check that this is the agent as before. The layer that
answers *who this deployment is* does not ask that question, so it takes a word that does
not carry it. `ipsitas` is Latin for the quality of being itself — the thing named rather
than its sameness with anything else.

**A patch is a targeted change to the assembled rows**: a component's configuration, a row
enabled or disabled, a row added. It is not a second document A deployment points at; it
is part of what the deployment is.

## Top-level structure

| Form | Required | Meaning |
|:--|:--|:--|
| `ipsitas` | Yes | The root: this deployment itself |
| `name` | Yes | Instance name |
| `role` | Yes | `orchestrator` / `guardian` / `executor` |
| `persona` | No | The text that states who this deployment is, for its prompt |
| `components` | Yes, or `profile` | Which components to assemble; at least one |
| `profile` | Yes, or `components` | The reusable assembly this deployment starts from |
| `patch` | No | How this deployment differs from its profile |
| `policy` | No | Thresholds and other tunable parameters |
| `judge` | No | The judge process's address and credential scope; omitted means improvement is disabled |

**One file is one ipsitas.** The root form is `(ipsitas ...)` and everything a deployment
decides — who it is, what profile it starts from, what it patches, its policy — is a field
of that form. There is no `instance` sub-form: `name`, `role` and `persona` are the
ipsitas's own fields.

**A document whose root is `eutopia` or that nests an `instance` sub-form is refused.**
The loader names the root it found and what to write instead; it does not guess. A
deployment document written for the earlier shape is one edit: rename the root to
`ipsitas` and move the `instance` fields up beside the profile and the patch.

**`components` and `profile` are alternatives.** A deployment that writes its rows directly
declares no profile; one that starts from a profile writes a patch over it. Writing both is
a construction error: the two describe the same thing, and a document that says it twice can
disagree with itself.

**A missing `name`, `role` or `components` is a construction error.** The loader performs
no syntactic pre-check; the constructors fail when a required field is absent.

## `name`, `role` and `persona`

| Field | Required | Meaning |
|:--|:--|:--|
| `name` | Yes | Instance name. Used for observation records, session ownership, logging |
| `role` | Yes | `orchestrator` / `guardian` / `executor` |
| `persona` | No | The text that states who this deployment is, for its prompt |

**Loading fails when `role` is absent.** There is no default role.

**`persona` reaches the prompt.** It is the section the `system-prompt` component
assembles first, and a deployment that writes none simply has no such section; the
component's own `personaPrefix` field, when configured, is placed beside it.

`name` should be unique within a deployment. The loader does not enforce it, but two
instances sharing a `name` write to the same observation directory and produce
mutually incompatible segments.

## `components`

Each entry is one component row.

| Field | Required | Meaning |
|:--|:--|:--|
| `id` | Yes | Unique within the instance. A second row with the same `id` replaces the first |
| `name` | Yes | The component to resolve, stated as the module providing it states it |
| `version` | No | The version the module must report; a mismatch is a construction failure |
| `commit` | No | Locks a specific commit; used during development |
| `tag` | No | Requires a release tag: the readable name for a commit |
| `inject` | No | Component ids this component depends on |
| `config` | No | Configuration passed to the component; its shape is the component's own |

**At least one of `version`, `tag` and `commit` is required.** Any one of them alone is a
valid row; several means the strongest decides — `commit` over `tag` over `version` — and
loading records a warning naming what it overrode. The three are one claim at three strengths:
a version is the module's own statement, a tag binds that statement to a commit, and a commit
is the content itself.

**`tag` is the default choice.** It reads as a name and resolves to a commit, so it carries the
accuracy of a commit without asking anyone to keep a hash in mind; a version alone says which
release was wanted but not which content, and a commit alone says which content but not which
release.

**`name` is resolved, not derived.** A component's name describes what it does; the module
that provides it states which components it provides, and resolution checks the name appears
there. `eutopia-sandbox` comes from `(eutopia confinement)`, so a rule deriving one from the
other would be wrong for a documented case. The resolution rule is in
[Assembly](assembly.md).

**`version` is checked against the module, not merely recorded.** A module reports the
version it is; a row naming a different one is a construction failure. The alternative — a
field that is written and never read — makes the document state something no one verifies.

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
[Distribution](../explanation/distribution.md).
