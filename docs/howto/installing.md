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

**Linux is the only platform this release can install on.** macOS and Windows have no
confinement backend yet, and the per-platform matrix is in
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

The smallest running instance:

```scheme
(eutopia
  (instance (name "local") (role executor))
  (components
    (component (id subprocess)
               (name eutopia-subprocess)
               (version "0.1.0"))
    (component (id sandbox)
               (name eutopia-sandbox)
               (version "0.1.0"))
    (component (id terminal)
               (name eutopia-tool-terminal)
               (version "0.1.0")
               (inject sandbox subprocess))
    (component (id llm)
               (name eutopia-llm)
               (version "0.1.0")
               (config ((format chat-completion)
                        (auth api-key)
                        (endpoint "https://api.deepseek.com/v1")
                        (model "deepseek-chat")
                        (credential "deepseek/api-key")
                        (window 128000))))))
```

**A provider is a `config` entry, not a component.** `format` is the request and the reply;
`auth` is where the credential comes from. [Model](../reference/model.md) states both, and
which vendors each covers.

Structure is in [Instance](../reference/instance.md). **`role` is mandatory.** Loading fails without it;
there is no default role.

## Run

```sh
eutopia --instance ./local.scm "list the files in this directory"
```

One task, one run, one output. 0.1.0 has no resident mode.

## Verify

Three checks, all required:

| Check | Expected |
|:--|:--|
| Version | `eutopia --version` prints a version |
| Sandbox | A task that tries to write outside the working directory is refused |
| Session | A second task can see the first task's record |

**The sandbox check is not optional.** An installation whose sandbox is not in force looks
entirely normal until it needs to prevent something.

## Common failures

| Symptom | Cause | Fix |
|:--|:--|:--|
| `eutopia` is missing after `guix pull` | The channel was not read | Confirm it appears in `guix describe` |
| Loading fails, reporting a missing `role` | The instance document has no role field | Add `(role …)`; do not expect a default |
| Every tool call is refused | The sandbox policy is too narrow | Check the policy declared in the instance document |
| A session cannot be recovered | The last record entry is incomplete | Discard that entry; this is the normal result of an interrupted write |
