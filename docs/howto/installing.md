# Installing

English | [中文](installing.zh.md)

How to obtain a running Eutopia instance, and how to verify it is working.

## Scope

This is a how-to. It assumes a POSIX host with a working Guix. It does not explain why
there is only one acquisition path — that is in [Distribution](../explanation/distribution.md).

Deploying to several machines is an operations concern, not this document. Installing and
placing the judge is in [Judge](../reference/judge.md). Installing an interface is a separate
client.

## Prerequisites

| Item | Requirement |
|:--|:--|
| Host | POSIX; Linux is the verified platform |
| Guix | A working installation that can run `guix pull` |
| Guile | 3.0 or newer, provided by Guix |

**Linux is the only platform this release can install on.** macOS and Windows have a
confinement backend that generates its profile, but this release has not verified that either
operating system enforces it, and the per-platform matrix is in
[Design rationale](../explanation/design-rationale.md).

## Add the channel

Add the Eutopia channel to `~/.config/guix/channels.scm`, alongside the defaults:

```scheme
(cons (channel
        (name 'astra-guix)
        (url "https://github.com/Astra-Lab-Group/astra-guix.git")
        (branch "master"))
      %default-channels)
```

Pull once:

```sh
guix pull
guix describe          # astra-guix must appear with a commit
```

`guix describe` is the check, not the pull: a channel written in the file but absent from
the output was not read.

## Write an instance document

The smallest instance that answers a task. It names five components: the record, the registry,
the loop, the model, and the shell.

```scheme
(eutopia
  (instance (name "local") (role executor))
  (components
    (component (id session) (name eutopia-session)    (version "0.1.0"))
    (component (id agent)   (name eutopia-agent)      (version "0.1.0"))
    (component (id loop)    (name eutopia-agent-loop) (version "0.1.0"))
    (component (id cli)     (name eutopia-cli)        (version "0.1.0"))
    (component (id llm)     (name eutopia-llm)        (version "0.1.0")
               (config ((format chat-completion)
                        (endpoint "https://api.deepseek.com/v1")
                        (model "deepseek-chat")
                        (credential "deepseek/api-key")
                        (window 128000))))))
```

**A provider is a `config` entry, not a component.** `format` is the request and the reply;
the credential is a reference this layer resolves. [Model](../reference/model.md) states both,
and which vendors each covers.

**A component the document names arrives from the channel.** `eutopia-session` is a component in
the `eutopia` package, not a package of its own: the package layer is the substitution boundary,
and a document names components rather than packages.

Structure is in [Instance](../reference/instance.md). **`role` is mandatory.** Loading fails without it;
there is no default role.

**A task with a tool needs the tools too.** The five above answer in one model call; a task that
uses a tool also names `eutopia-tool-terminal` with `eutopia-sandbox` and `eutopia-subprocess`
behind it, as the [confinement how-to](../reference/isolation.md) describes.

## Run

```sh
eutopia --instance ./local.scm "list the files in this directory"
```

One task, one run, one output. 0.1.0 has no resident mode, and the shell holds no state between
runs: a second invocation is a new process reading the same document, not a continuation.

## Verify

Two checks, both real in this release:

| Check | Expected |
|:--|:--|
| The channel is read | `guix describe` lists `astra-guix` with a commit |
| The harness runs | The command answers the task and exits zero |

**A document naming a component no package provides fails before anything starts.** That is the
check worth running on a new deployment: rename a component in the document, confirm the run
reports the missing name rather than producing an answer.

**The sandbox check needs a task that tries it.** An installation whose confinement is not in
force looks entirely normal until it needs to prevent something; the check is a task that writes
outside the working directory and is refused. It is a property of the deployment, so it is
verified on the deployment rather than by the installer.

## What this release has not verified

The distinction matters more than the list: a shape checked against the contract and a shape
checked against a live endpoint are different claims.

| Claim | Basis |
|:--|:--|
| `chat-completion` answers a task | a live endpoint, one turn of text |
| `responses`, `anthropic`, `google` | **simulation only** — request builder and reply reader checked against the documented shape, against a stub endpoint. No real vendor endpoint was called |
| Tool calls, end to end | the loop and the wire mapping are asserted offline; no live endpoint has run a tool-using task |
| `auto` detection | a stub endpoint that speaks one format and refuses the others — no vendor was probed |

**The keyring's file store is not encrypted.** Its boundary is the operating system account: mode
`0600` in a `0700` directory. A deployment that needs the secret protected from an account with
root, or from the disk itself, needs a backend this release does not ship.

## Common failures

| Symptom | Cause | Fix |
|:--|:--|:--|
| `eutopia` is missing after `guix pull` | The channel was not read | Confirm it appears in `guix describe` |
| Loading fails, reporting a missing `role` | The instance document has no role field | Add `(role …)`; do not expect a default |
| Every tool call is refused | The sandbox policy is too narrow | Check the policy declared in the instance document |
| A session cannot be recovered | The last record entry is incomplete | Discard that entry; this is the normal result of an interrupted write |
