# Distribution

English | [中文](distribution.zh.md)

How a module is obtained, and why there is exactly one way. Plugin identity is
defined in [Architecture](architecture.md); this document only answers where
the source comes from.

## Scope

This document states the fetching rule and the development loop that works
within it. It does not cover the plugin model, the protocol surface, or the
verification protocol.

## One distribution path: the Guix channel

A module reaches a running instance from a **channel**, at a pinned commit:

```scheme
(channel
  (name 'astra-guix)
  (url "<forge>/Astra-Lab-Group/astra-guix.git")
  (commit "<sha>"))
```

The channel is the lock. It names, for every module, exactly one commit, and a
change to it is a reviewable, signed, versioned act. An instance runs what the
channel says and nothing else.

**There is no second path.** No directory the loader scans for a newer copy, no
tarball unpacked beside the tree, no private registry. A second source for one module
means a fleet can run one version while believing it runs another.

This is not a preference for Guix as a tool. The Guile ecosystem has no second
package manager to choose: the one dedicated attempt never left a zero release,
and the tool that generates package definitions is a scaffold, not a manager.
Guix is the only surviving answer, which makes the decision cheap rather than
brave.

## The development loop is not a distribution path

Iterating on a module must not require editing the channel. Guix provides the
override for exactly this, and it is the only sanctioned way to run a local
tree:

```sh
# develop against a checkout
guix shell -D -f guix.scm -- guile -L src ...

# test one module at a different commit, without touching the channel
guix build --with-commit=eutopia-kernel=<sha> -f guix.scm
```

Neither command creates a second source of truth: both are evaluations of the
same definition with one input substituted, and both leave the channel
untouched.

## What the channel must contain

The channel repository defines every package in the official set. One file, or one module per
package — the channel's own choice — but a single place that names what the release contains:
a reader who wants to know what this version ships reads it in one repository rather than seven.

```scheme
;; in the channel repository
(define-public eutopia-context
  (package
    (name "eutopia-context")
    (version "0.1.0")
    (source (origin (method git-fetch)
                    (uri (git-reference (url "<forge>/Astra-Lab-Group/eutopia-context.git")
                                        (commit "<sha>")))
                    (sha256 (base32 "<hash>"))))
    (build-system guile-build-system)
    (inputs (list guile-3.0))
    (synopsis "Context management for the Eutopia harness")
    (home-page "...")))
```

**A component repository's own `guix.scm` is a development environment, not a package.** It
exists so `guix shell -D -f guix.scm -- make check` works on a checkout, and it installs no
program. The package that a deployment installs is the channel's definition, built from the
commit the channel pins.

**A plugin's package lives where its plugin lives.** The official set is defined here because
the project owns it; a component written by someone else carries its own package definition and
the channel adds a row naming it. The rule is that the release names what it ships, not that
every definition sits in one file.

| Layer | Owner | Format |
|:--|:--|:--|
| Module source | the module's own repository | any |
| Package definition | the channel repository | Guile Scheme |
| Channel membership and pins | the channel repository | Guile Scheme |

## Packages

The channel defines eight packages. Seven have a source, pinned to a commit; one has none,
because it is the set rather than a part of it.

| Package | Ships |
|:--|:--|
| `eutopia` | the product: every package below, installed together |
| `eutopia-core` | the core library the components are built from |
| `eutopia-cordis` | the composition semantics every other layer is assembled on |
| `eutopia-context` | context pressure, compaction and projection |
| `eutopia-execution` | the subprocess, the sandbox and permission |
| `eutopia-tools` | the tool registry and the tools a complete agent has |
| `eutopia-security` | delegation and the credentials the harness holds |
| `eutopia-cli` | the shell, and the `eutopia` executable |

**The names mean different things.** `eutopia` is what a user installs and `eutopia-cli` is what
runs; the core library is `eutopia-core` because the product already holds the name its README
leads with.

## What the release delivers

The channel's packages are the **library** a deployment composes from. A user who wants to run
an agent needs the next layer, and it is part of the release:

| Layer | What a user gets | Consumes |
|:--|:--|:--|
| Product | `eutopia`, one package that installs the whole harness | the package layer |
| Package | one package per component — `eutopia-core`, `eutopia-tools`, and the rest — installable and replaceable singly | the channel |
| Program | `eutopia`, an executable that loads an instance document and runs one task | the package layer |
| Instance | the user's own instance document | nothing — it is a deployment decision |

**The product is a package with no source of its own.** `eutopia` names the release: installing
it installs the shell, the tool surface, the execution layer, the credentials and the context
machinery, each at the commit this channel pins. It carries no source because it is the set
rather than a part of it, and a component's package is where a part lives. The name is the
product's, which is why the core library is `eutopia-core`.

**The program is `boot`: a document path becomes a runnable harness.** It ships in the
`eutopia-cli` package as an executable, next to the components rather than as one of them: it is
what loads a document, so no document names it.
[Program](../reference/program.md) states what it does and what it is not.

```sh
eutopia --instance ./local.scm "list the files here"
```

**Instance documents are never distributed.** They are governed as code, because they reach the
trust level of the process they start, but the release ships none: the one in the how-to is a
worked example, not a default.

**A self-contained artefact is the same pins, not a second path.** `guix pack` produces a
tarball or an image from these definitions, and a user unpacks and runs it without Guix
installed. The delivery format varies; the set of pins does not.

**This release has no platform-specific or split-frontend artefact.** There is one POSIX build
and one program. A per-platform or per-frontend arrangement is a later release's concern, and
naming it now would promise a shape that does not exist.

**A component is tagged where the channel pins it.** The name is derived — drop
`eutopia-` from the component's name and append `-v` with its version, so `eutopia-llm` at
0.2.0 is `llm-v0.2.0` — which is what makes a tag the default way to pin: it reads as a name
and resolves to a commit. The build records that commit and the tags pointing at it with the
package, so a row can be checked without trusting a claim nobody verified.

## Rules

1. **A component's version is its own; the channel pins the commit that carries it.**
   The two are checked rather than assumed equal: a row asks for a version, a tag or a
   commit, and what answers is the evidence recorded with the package when it was built.
2. **Improvement propagates by bumping a pin.** A reviewed change reaches other
   instances through a channel commit, never by copying files.
3. **A local override is an evaluation, not a modification.** If a change must
   persist, it is committed and the pin moves.
4. **Do not add a second acquisition mechanism to make development faster.**
   The override mechanisms exist for that; once a second path exists, no
   statement about which modules an instance runs can be checked.

## Platforms

The channel describes POSIX builds. Windows reaches Guile through MSYS2 rather
than through Guix, so it has nothing to consume here — the platform question
and its reopening condition are stated in
[Design rationale](design-rationale.md), not resolved by a second distribution path.
