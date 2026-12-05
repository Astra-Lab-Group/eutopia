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
  (name 'eutopia)
  (url "<forge>/Astra-Lab-Group/eutopia-channel.git")
  (commit "<sha>"))
```

The channel is the lock. It names, for every module, exactly one commit, and a
change to it is a reviewable, signed, versioned act. An instance runs what the
channel says and nothing else.

**There is no second path.** No directory the loader scans for a newer copy, no
tarball unpacked beside the tree, no private registry. Each of those would be a
second source for the same module, and two sources are how a fleet ends up
running one version while believing it runs another.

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

Each module is a package definition in this repository; the channel points at
this repository. The definition names the source commit and the hash, so the
same channel file evaluated on two machines produces the same store path.

| Layer | Owner | Format |
|:--|:--|:--|
| Module source | the module's own repository | any |
| Package definition | this repository | Guile Scheme |
| Channel membership and pins | the channel repository | Guile Scheme |

## Rules

1. **A module's version is the commit the channel pins.** There is no separate
   version number to keep in step.
2. **Improvement propagates by bumping a pin.** A reviewed change reaches other
   instances through a channel commit, never by copying files.
3. **A local override is an evaluation, not a modification.** If a change must
   persist, it is committed and the pin moves.
4. **Do not add a second acquisition mechanism to make development faster.**
   The override mechanisms exist for that; once a second path exists, no
   statement about which modules an instance runs can be checked.

## Platforms

The channel describes POSIX builds. Windows has no working native Guile, so it
has nothing to consume here — the platform question and its reopening condition
are stated in [Design rationale](design-rationale.md), not resolved by a second distribution path.
