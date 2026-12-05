# Assembly

English | [中文](assembly.zh.md)

How an instance document becomes a set of running components, and how one is replaced
while the instance runs.

## Scope

This document fixes the four components that turn a document into a running instance:
what each owns, the order in which they act, and what each may not do. It does not fix the
document's syntax, which is in [Instance](instance.md), and it does not define activation —
that belongs to `eutopia-cordis`.

## The split

| Component | Owns | Does not own |
|:--|:--|:--|
| `eutopia-loader` | Reading a document into entries, and the dependency graph they imply | Activation, unloading, lifecycle |
| `eutopia-plugin-manager` | Changing the set of entries while the instance runs | Reading source, deciding when a change applies |
| `eutopia-hmr` | Watching source and configuration, and reloading what changed | Where the change came from, or what the new entries should be |
| `eutopia-config-editor` | Reading and writing an instance document as data | Applying anything it writes |

**The loader stops at the graph.** It resolves each entry's name to a module, checks that
every declared dependency has a provider, and hands the result on. It does not decide
activation order: with the composition model, order is not a decision anyone makes — a
component activates when its dependencies are available and deactivates when one is lost.

**A loader that also activated would reimplement the kernel.** That is the reason for the
split, and it is the reason the loader has no notion of a running component at all.

## Reading a document

```mermaid
flowchart LR
    D["instance document"] --> R["resolve names<br/>to modules"]
    R --> G["build the<br/>dependency graph"]
    G --> V{"every declared<br/>dependency has<br/>a provider?"}
    V -->|no| E["construction fails<br/>before anything starts"]
    V -->|yes| H["hand the entries<br/>to the kernel"]
```

**Resolution is by name, not by path.** An instance document names a component; where its
source lives is a question for the distribution channel. A loader that read a path would
make the document depend on a directory layout.

**The whole graph is checked before any component activates.** A missing provider is a
construction failure, not a partial start. An instance either has every component it names
or it does not run, which is what makes "it loaded" mean something.

**A declared dependency is checked at the point it is read, not at run time.** The context
read is an expansion-time check against the declaring component's set: reading a key the
component did not declare is a compile error, not an undefined value discovered later.

## Changing the set

**Replacing a component means writing an entry with the same `id`.** The document is the
description of the instance, and changing what runs is changing the document.

| Change | What happens |
|:--|:--|
| A `config` field | The component is reconfigured; whether it restarts depends on the field |
| `name`, `inject`, `isolate`, `group` | The entry is rebuilt: the old component unloads, the new one activates |
| A new `id` | A new component activates; nothing else changes |
| An `id` disappears | Its component unloads, and the effect cascade reclaims what it created |

**Three levels, not two.** A configuration field that the component declares as `volatile`
is written back without a restart; any other configuration field restarts the component's
fiber; a structural change rebuilds the entry. The middle level exists because restarting a
fiber is cheap and reloading a module is not.

## Hot reload

**`eutopia-hmr` watches, and reloads; it does not decide what the new entries are.**

```
source or configuration changes
        │
        ▼
   hmr detects the change
        │
        ├─ configuration → re-read by the loader
        └─ source module → reload, then replace the entries that use it
```

**Two changes in quick succession are serialised, not interleaved.** A reload in progress
means the next one waits. Interleaving would let a component activate against a module that
is about to be replaced, which is the one state the model cannot express.

**HMR is not the plugin manager.** Both end up replacing an entry, and they reach it by
different paths: HMR from a file change it observed, the plugin manager from a request that
names the change. A deployment that never watches source has no HMR and still replaces
components.

## Editing a document

**`eutopia-config-editor` reads and writes the document; it applies nothing.** Writing is a
production of a new document, and the loader and the kernel decide what that means.

**A write is atomic and whole.** The document is a single value; a partially written one is
not a document. An edit that would produce an invalid document is refused before it is
written, so a running instance is never left with a file it cannot load.

## What the assembly layer guarantees

| Guarantee | Consequence |
|:--|:--|
| Every declared dependency resolves before anything activates | A half-loaded instance does not exist |
| Activation order is not decided by the loader | Two instances loading the same document activate independently |
| A configuration write and a structural change are distinguishable | `volatile` fields do not restart a component |
| Reloads are serialised | A component never activates against a module being replaced |
