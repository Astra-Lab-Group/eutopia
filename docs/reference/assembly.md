# Assembly

English | [中文](assembly.zh.md)

How an instance document becomes a set of running components, and how one is replaced
while the instance runs.

## Scope

This document fixes the components that turn a document into a running instance: what each
owns, the order in which they act, and what each may not do. It does not fix the document's
syntax, which is in [Instance](instance.md), and it does not define activation — that
belongs to `eutopia-cordis`.

## The split

Turning a document into running components takes four stages, and the boundary between them
is **whether anything has happened yet**: three produce data, the fourth starts processes.

| Stage | Component | Owns | Does not own |
|:--|:--|:--|:--|
| Read | `eutopia-loader` | A path becomes a document value | Interpreting what the document means |
| Compose | `eutopia-composition` | Bundles and profiles expand, patches apply, names and versions resolve to modules | Loading a module, activating anything |
| Check | `eutopia-composition` | The whole graph resolves, or the instance does not exist | Which dependency order activation takes |
| Assemble | `eutopia-assembly` | Resolved rows become running components through `eutopia-cordis` | Deciding what is in the rows |
| Change | `eutopia-plugin-manager` | Changing the set of entries while the instance runs | Reading source, deciding when a change applies |
| Watch | `eutopia-hmr` | Watching source and configuration, and reloading what changed | Where the change came from, or what the new entries should be |
| Edit | `eutopia-config-manager` | Reading and writing an instance document as data | Applying anything it writes |

**`eutopia-composition` is pure and `eutopia-assembly` is not.** Composition takes a
document value and returns rows; it opens no module and starts nothing, so a document can be
composed to find out what it would assemble without assembling it. Assembly is the first
stage that causes anything: it loads what composition resolved and hands each row to the
kernel.

**The loader stops at the document, composition stops at rows, assembly stops at the
kernel.** No stage reaches past the next: the loader does not know what a bundle is,
composition does not know what a context is, and assembly does not know what a profile is.

**The kernel is `eutopia-cordis`.** Assembly calls it; nothing in this document defines
activation, and a component that could activate without the kernel would be a second
lifecycle authority.

## The interface

```scheme
;; eutopia-loader — a path becomes a document value
(loader-read (path "/etc/eutopia/instance.scm"))     ;; => (document ...) | error

;; eutopia-composition — a document becomes rows, without loading anything
(composition-compose document)                        ;; => (rows ...) | error
;; applying it again yields the same rows, and no module has been opened

;; eutopia-assembly — rows become a running instance
(assembly-start (rows ...))                           ;; => (instance ...) | error
(assembly-stop instance)                              ;; => stopped

;; the three stages in one call, for a caller that has only a path
(assembly-load (path "/etc/eutopia/instance.scm"))    ;; => (instance ...) | error
```

**`composition-compose` has no side effects and needs no lifecycle.** It is a function from
a document to rows, which is what lets the same document be inspected, diffed and validated
without an instance existing.

**`assembly-start` takes rows and returns an instance handle.** It does not re-read the
document, so what runs is what composition produced — a change between composing and
starting is not silently picked up.

**`assembly-load` reads the document once, composes it and starts it.** A caller that has
only a path reaches a running instance in one call, and the three stages are not re-run
against a later version of the file. A path with no document is an error, and nothing
starts.

**The plugin manager changes entries, not processes.** Removing an entry causes the kernel to
unload the component, which is an effect of the change rather than an action the manager
performs.

## Reading a document

```mermaid
flowchart LR
    D["instance document"] --> X["expand bundles<br/>and profiles"]
    X --> P["apply the patch"]
    P --> R["resolve names<br/>and versions to modules"]
    R --> G["build the<br/>dependency graph"]
    G --> V{"every declared<br/>dependency has<br/>a provider?"}
    V -->|no| E["construction fails<br/>before anything starts"]
    V -->|yes| A["assemble through<br/>the kernel"]
```

**Every stage completes before the next begins.** A document that fails to compose never
reaches assembly, so a partially expanded profile cannot produce a partial instance.

**The whole graph is checked before any component activates.** A missing provider is a
construction failure, not a partial start. An instance either has every component it names
or it does not run, which is what makes "it loaded" mean something.

**A declared dependency is checked at the point it is read, not at run time.** The context
read is an expansion-time check against the declaring component's set: reading a key the
component did not declare is a compile error, not an undefined value discovered later.

## Composition

Composition is one function with four steps, and each step is a rewrite of the same value:
rows in, rows out.

| Step | Input | Output |
|:--|:--|:--|
| Expand | A document naming a `profile`, or naming `components` directly | The rows the profile's bundles contain, in the order the bundles are listed |
| Apply | Those rows, and the document's `patch` | The rows with the patch applied |
| Resolve | Rows naming components | Rows naming a module and a version |
| Check | Resolved rows | The same rows, or a construction failure |

**Bundles stack in the order they are named.** A later bundle's row with an `id` already
present replaces the earlier one, because replacement is keyed by `id` and a bundle is
written by someone who expects to be able to override what it builds on. The last writer
wins, and the order is the document's, not the filesystem's.

**A patch applies after every bundle.** A patch is the deployment's own final word: it is
applied once to the fully expanded set, so a patch field wins over the same field from any
bundle or profile step. Applying a patch per bundle would make its effect depend on which
bundle it landed beside.

**`components` and `profile` are alternatives, and composition is where that is enforced.**
A document writing both describes the same thing twice and can disagree with itself, so it
is a construction error rather than one of the two silently winning.

**A profile is loaded by name, the same way a component is.** A profile that cannot be found
is a construction failure, and there is no empty profile to fall back to.

### Bundles and profiles are modules

**A bundle is a module that exports its rows; a profile is a module that exports one value,
`profile`: a form of clauses.**

```scheme
;; (eutopia bundle eutopia) — the one core bundle
(define-module (eutopia bundle eutopia) #:export (bundle-rows))
(define bundle-rows
  '((component (id llm) (name eutopia-llm) (version "0.1.0") ...)
    (component (id terminal) (name eutopia-tool-terminal) ...)))

;; (eutopia profile acp) — a reusable assembly
(define-module (eutopia profile acp) #:export (profile))
(define profile
  '((bundle eutopia)       ;; the bundles the form stacks, in order
    (component ...)         ;; a row this form adds or replaces by id, with config
    (serve acp)))           ;; a resident server this form starts
```

**A profile's form is layered.** A clause is a list whose head names what it does: `(bundle
NAME)` stacks a bundle's rows, `(component ...)` adds a row or replaces one by id (the same
merge rule a deployment's patch uses), `(serve NAME)` starts a resident server. Later clauses
win where ids or server names collide, so a profile stands on the bundles it names the way a
deployment stands on its profile.

**Why a module rather than a separate file format.** `instance.md` states one evaluation rule
for the whole document; a bundle in another syntax would be a second rule for the same kind
of value. A module also carries its own identity: Guile resolves a module name to exactly one
location, which is the property that makes a component name mean one thing, and a bundle
needs the same property for the same reason.

**A bundle and a component are resolved by the same rule.** Both are named, both are looked
up in the load path, and both fail on ambiguity rather than taking whichever came first.
There is no separate search path for composition data.

**A profile names bundles, and a bundle names rows.** One direction only: a bundle never
names a profile, so the expansion is a tree with a known depth rather than a graph that can
contain a cycle.

### One core bundle, and the profiles built on it

**Every core component — everything a release ships up to 0.7.0 — lives in one bundle,
`(eutopia bundle eutopia)`.** A profile does not re-list components; it names that bundle
and adds what makes a form.

| Profile | What it is for |
|:--|:--|
| `standard` | The bare form: the core bundle and no resident server |
| `acp` | A deployment an orchestrating agent drives: the core bundle, and `(serve acp)` |
| `web` | A deployment an interface drives: the core bundle, and `(serve web)` |
| `headless` | One task over the command line: the core bundle and no server |

**A profile that does not cut a component out of the core bundle carries the whole
protocol surface.** ACP, A2A and access are core components, so `standard`, `acp`, `web`
and `headless` all have them.

**`serve` names a resident server the deployment starts.** A profile's `(serve NAME)`
clause says which — `acp`, `direct` or `web` — and a deployment's own `(serve NAME)` clause
adds to or replaces its profile's. `boot-serve` reads the declaration: a document with no
serve clause is one-shot, and its entry is `boot`.

**`(serve web)` names the interface's wire, not the interface server.** A `web` deployment
is one a GUI drives: the harness serves **protocol-direct** on its standard input and
output, and the interface server — a separate process, the GUI's adapter — spawns the
harness and speaks that wire (interface.md §The process model). The document names the
surface; which process holds the interface server is not the document's to say.

**Removing a component from an inherited bundle is not an operation yet.** A profile lists
bundles and a patch replaces a row by id; there is no "drop this row" step, and none is
required until something needs it.

## Resolution

**Resolution is by name, not by path.** An instance document names a component; where its
source lives is a question for the distribution channel.

**A component names the module that provides it, and the module confirms it.** An instance
document names a component; Guile resolves modules by name, so the name has to reach a
module. The module states the components it provides, and composition checks that the name
it was given appears in that statement.

```scheme
;; every module that provides components exports what it provides
(define (component-provides) '(eutopia-token-meter))
(define (component-version) "0.1.0")
```

**Why the module states it rather than the name implying it.** `eutopia-sandbox` is provided
by `(eutopia confinement)`, and `eutopia-tool-fs` by `(eutopia tool-files)`: a component's
name describes what it does, and a module's name describes where the code lives. Deriving one
from the other makes the naming convention a hidden requirement, and a component whose name
and module disagree would fail with no statement of which was wrong.

**The distribution says where the code lives.** A module whose name does not follow the
naming rule — `(eutopia confinement)` providing `eutopia-sandbox` — is named by the
distribution that ships it: an installed package records the module in the evidence its build
wrote, and a development tree names it in its distribution module, `(eutopia distribution)`'s
`component-modules`. Resolution reads that statement before it tries the rule, and the module
still confirms that it provides the name. The rule is a convenience for the majority, not a
requirement; the statement is data, so the answer does not depend on which modules happened to
be loaded first.

**A module provides one component, or several.** Two components in one module cannot be
replaced independently; splitting them is the change to make when they must be.

**Resolution fails on ambiguity, not on order.** Guile searches the load path in order and
takes the first match, so two directories holding the same module name yield whichever came
first, silently. Composition counts the candidates and refuses when there is more than one:
an instance either names a component that resolves once or it does not run. This is the one
thing Guix gives a package definition and a bare load path does not — a name that means one
thing.

**A version is the module's own statement.** A row naming a version is checked against what
the module reports, and a mismatch is a construction failure. The version exists to be
checked; a field that is written and never read is a comment.

**A `commit` wins over a `tag`, which wins over a `version`, and each step says so.** All
three are inputs to the same resolution: a version is the module's own statement, a tag binds
that statement to a commit, and a commit is the content. A row carrying more than one is a
warning that names what it overrode, because the deployment asked for two different things.

**A tag resolves by the same prefix rule a module name does.** `llm-v0.2.0` is the component
`eutopia-llm` at version `0.2.0`: drop `eutopia-`, append `-v` and the version. A row that
writes a tag and a row that writes a version ask for the same thing in two registers, and a
reader moves between them without a lookup table.

**The installed side answers with evidence, not with a claim.** A version compares against what
the module declares; a tag or a commit compares against evidence recorded with the package when
it was built — the commit it came from, and the tags that point at it. A component installed
without that evidence cannot satisfy a `tag` or `commit` row, and the failure names the missing
part rather than passing on something nobody checked.

**The evidence is a module named after the component.** The build writes `(eutopia evidence
<component>)`: `component-evidence` names the module that provides the component, the commit the
package was built from, and the tags that pointed at it then. A tree that was never built as a
package has no such module, and the failure says that part is missing.

**A tag that has moved since the build is a mismatch, and the row says so.** Tags can be
re-pointed, which is how a corrected commit gets a name without waiting for a release; the
evidence keeps that freedom honest, because the build still answers with the commit it was
built from. The result is stale rather than silently wrong: the row asks for what the tag names
now, the package answers with what it was, and the difference is the reason to rebuild.

**A row that cannot be satisfied is a structured requirement, raised before anything starts.**
Resolution asks a provider for what the row names; a provider that cannot supply it answers
with what was asked for and from where, and the instance does not exist. Providers are a
distribution concern the way a module path is: the channel provider supplies released pins, a
local directory supplies what a developer is editing, and composition does not know which one
answered.

**Composition asks its providers in order and takes the first answer.** The channel provider is
asked first and answers from evidence; the directory provider is asked next and answers from the
load path, offering no evidence. A row neither supplies is refused with, for each provider, the
provider's name, the component it was asked for and the pin it was asked to satisfy.

## What a component is

Every component in this harness has the same shape. A component's own document names the key
it publishes and what its service carries, and states how it follows the shape below.

**A component module exports three things, and optionally a fourth.**

| Export | What it is |
|:--|:--|
| `component-provides` | The component names this module provides, as a list of symbols |
| `component-version` | The version this module is, as a string |
| `<name>-effect-body` | The procedure the kernel calls as `(body instance-ctx config)` |
| `component-config` | Optional: what this component's configuration fields are — a field's kind and, for a choice, the values it admits ([Configuration](configuration.md)) |

**The fourth is a declaration for a settings surface, not a dependency.** A component that
declares no `component-config` answers nothing about its fields, and a surface draws them as
text rather than guessing.

**A service is read with one procedure, shared by every consumer.** `service-ref` lives in
`(eutopia service)`; a component does not export a reader of its own, and a module that did
would give a consumer two names for one operation.

**An operation is reached by asking the service for it, not by calling the module.**

```scheme
;; a consumer
((service-ref (ctx-ref ctx 'eutopia-token-meter) 'pressure) session)

;; not this: it holds the implementation, not the binding
(pressure session)
```

**Why the module's procedures are not the interface.** A consumer that imports the module
holds the implementation, so replacing the component means changing every consumer. A
consumer that reads the key holds a binding, so a different module can serve the same key
while the consumer keeps running. That is the whole reason a component is replaceable, and
it is lost the moment a second way to reach the component exists.

**A service is a keyed set of procedures.** A consumer asks for an operation by name, and an
operation the service does not carry is an error at the call site — not a `#f` the caller
discovers later.

**The key names the component, not an operation.** A component publishes one key. What a
consumer may call is decided by that key's value, and the component's own document states it.

**State belongs to the instance.** A module-level variable is one value shared by every load,
so a component holding one cannot exist twice. The effect body creates the state and the
service closes over it; two loads are then two states, and unloading one leaves the other
untouched.

**The shape binds the component, not its internals.** A module may keep whatever internal
procedures it likes; what it may not do is export one as a way to call the component. The
test: a consumer can work without the module being loaded by name. If it can, the component
has a second interface.

**Types a service passes through stay exported.** A record, an entry, a reading — a value
whose operations travel through a service is still a value the consumer holds, and reading a
field of it is not calling the component. `session-open` builds a record the service then
appends to; `entry-kind-of` reads a field of one. What stays unexported is the operation that
*does* the component's work: a consumer reaches it through the service or not at all.

**The distinction is whether the procedure acts on the instance.** A constructor makes a
value the caller owns; an accessor reads a field of it; a per-instance operation reads or
changes what the component holds, and that one belongs behind the key.

## Policy

**Composition attaches the instance's `policy` to every row it resolves.** The policy is
instance-level, so each component receives it beside its own `config` rather than merged
into it.

```scheme
(composition-compose document)
;; => every row carries its own (config ...) and the instance's (policy ...)
```

**A component reads the policy fields its own contract names.** The policy arrives whole;
which fields belong to a component is decided by the document that defines them.

**`config` and `policy` stay apart.** `config` is a component's own shape, stated by the
deployment for that component; `policy` is what the deployment decides about how the instance
behaves. The same components with a different `policy` are a different instance.

## Configuration reaches the component

**The effect body applies its row's `config`.** A row's `config` is that component's own
setting, and the body is where it lands. A component whose body ignores it has a field the
document can state and nothing reads — the same defect as a version written and never checked.

**A component that declares `inject` reads those services from the context.** The kernel makes
a provider's service readable to its consumers; the consumer's body is what reads it.

```scheme
;; inside an effect body, for a row that injects `tools`
(service-ref (ctx-ref ctx 'eutopia-tools) 'run)
```

**A dependency is read from the context, not passed in.** A component that takes a dependency
as a parameter, or imports the module, has bypassed `inject`: the instance document no longer
decides whether that dependency is present.

**The two are separate, and a component does not treat one as the other.** `config` is what
the deployment states about this component; an injected service is what another component
provides. A component that reads a dependency out of its own `config` has made the document
state something the composition already decides.

## Changing the set

**Replacing a component means writing an entry with the same `id`.** The document is the
description of the instance, and changing what runs is changing the document.

| Change | What happens |
|:--|:--|
| A `config` field | The component is reconfigured; whether it restarts depends on the field |
| A `policy` field | The components that read it are reconfigured, as a `config` field is |
| `name`, `inject`, `isolate`, `group` | The entry is rebuilt: the old component unloads, the new one activates |
| A new `id` | A new component activates; nothing else changes |
| An `id` disappears | Its component unloads, and the effect cascade reclaims what it created |

**Three levels, not two.** A configuration field that the component declares as `volatile`
is written back without a restart; any other configuration field restarts the component's
fiber; a structural change rebuilds the entry. The middle level exists because restarting a
fiber is cheap and reloading a module is not.

**A `policy` field changes as a `config` field does.** It reaches the components that read it
and whether they restart is decided the same way; it differs in where it is stated, not in
what a change to it does.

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
means the next one waits.

**HMR is not the plugin manager.** Both end up replacing an entry, and they reach it by
different paths: HMR from a file change it observed, the plugin manager from a request that
names the change. A deployment that never watches source has no HMR and still replaces
components.

## Editing a document

**`eutopia-config-manager` reads and writes the document; it applies nothing.** Writing is a
production of a new document, and the loader and the kernel decide what that means.

**It is the one place runtime configuration is read or written.** A component is configured
by the value the assembly hands it; a reader that needs the document as it stands
(the protocol's `config/describe`, a settings surface, a component that answers its field)
asks the manager, and nobody opens the document itself.

**A write is atomic and whole.** The document is a single value; a partially written one is
not a document. An edit producing an invalid document is refused before it is written.

## What the assembly layer guarantees

| Guarantee | Consequence |
|:--|:--|
| Every declared dependency resolves before anything activates | A half-loaded instance does not exist |
| Composition has no side effects | A document can be inspected without an instance existing |
| A name resolves to exactly one module or to none | No component silently takes a second candidate's place |
| A stated version is checked against the module | A version field cannot be written and ignored |
| Bundles stack in the document's order | A bundle's override does not depend on the filesystem |
| A patch applies once, after every bundle | The same patch has the same effect wherever it sits |
| The instance's policy reaches every component | No component reaches back into the document |
| Activation order is not decided by the loader | Two instances loading the same document activate independently |
| A configuration write and a structural change are distinguishable | `volatile` fields do not restart a component |
| Reloads are serialised | A component never activates against a module being replaced |
