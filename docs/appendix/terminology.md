# Terminology

English | [中文](terminology.zh.md)

The vocabulary this project uses, in three forms: the English term, the Chinese
term, and what it does **not** mean here. A word is included only when its
misuse has already caused a real disagreement.

## Scope

Terms that carry a decision. Ordinary programming vocabulary is not listed.

## Terms

| English | 中文 | Means here | Does not mean |
|:--|:--|:--|:--|
| component | 组件 | a plugin instance mounted in a context, owning an effect set | a source file, a repository, or a package |
| context | 上下文 | the repository of services a component sees | a process, a session, or a prompt window |
| effect | 副作用 / effect | a context transformation with a held inverse, undone on unload | any observable change, including one nothing can undo |
| disposer | 释放器 | the inverse of one effect | a cleanup hook that may be skipped |
| judge | 判官 | the component that scores an outcome and records a verdict | a reviewer, a linter, or a test suite it may not change |
| candidate | 候选 | a proposed change, represented as a value before it is evaluated | a diff, a patch file, or a branch |
| ledger | 台账 | the append-only record of adopted and rejected candidates | a log, a changelog, or a metrics store |
| observation | 观察 | a coarse failure signature: stage, class, subject | a transcript, a stack trace, or a session record |
| signature | 签名 | the `stage × category × subject` triple that groups failures | a cryptographic signature, or a function signature |
| role | 角色 | what an instance does: orchestrator, guardian, executor | the ipsitas that authorises it to do so |
| ipsitas | 自身性 | who a deployment is: its name, role and persona, taken together | an identity, meaning a session id or a routing key; also a persona on its own |
| tier | 层级 | how often an instance meets the user: primary, secondary, relay | the role, or the trust level of its artefacts |
| policy file | 策略文件 | the file that declares an instance's role and settings | a configuration directory, or a profile |
| resolver | 解析器 | the component that turns a plugin's `name` into loadable source | a dependency solver |
| pin | 钉版本 | the commit a channel names for a module | a version number |
| channel | channel | the file that names every module and its pinned commit | a package registry, or a distribution repository |
| design rationale | 设计理由 | this repository's falsifiable claims and their costs | a changelog, or a summary of the code |
| surface | 表面 | a view derived from the record: what the model is sent, or what a person is shown | a token stream, a wire, or a protocol |
| eidolon | 幻影 | a second-hand form of something that already works | a fork, a port, or a drop-in replacement |

## Terms this project refuses

| Rejected | Why |
|:--|:--|
| "self-modifying" | describes a mechanism that runs whether or not anyone decided it should; the project's subject is a *decided* change, so the word hides the distinction that matters |
| "agent" as a synonym for "instance" | an instance is a deployment; an agent is the thing it does work for a user as |
| "plugin manager" | the project has a loader and a resolver; neither installs anything |

## Keeping this list honest

Add a term only when a real disagreement turned on it, and record the
disagreement in one clause in the "Does not mean" column. A glossary that
grows without one is a dictionary, not a decision record.
