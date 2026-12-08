# Credentials

Finding a secret value when one is needed, without the value ever living in configuration.

**This was one component; it is now two.** The split follows what a credential is for: the
harness needs credentials to reach a provider, and an agent needs credentials to reach a
system. Those are different readers, different writers, and different consequences if
either is wrong.

| Component | Repository | Serves |
|:--|:--|:--|
| `eutopia-keyring` | [Security](https://github.com/Astra-Lab-Group/eutopia-security) | The harness domain, read by the harness alone |
| `eutopia-tool-credential` | [Tools](https://github.com/Astra-Lab-Group/eutopia-tools) | The agent domain, and the user domain's appendable fields |

## Scope

This document fixes what a credential *is* and which domain it belongs to — the subject
both components share. It does not fix the keyring's interface, which is
[`eutopia-keyring`](https://github.com/Astra-Lab-Group/eutopia-security)'s contract, nor the
tool's, which is `eutopia-tool-credential`'s. It does not fix how a credential is obtained
through a conversation with a person — that is a distribution's flow.

## The interface

```scheme
;; eutopia-tool-credential — what a model may look up
(credential-find (description "the fleet SSH key"))
;; => ((entry-id "…") (domain agent) (fields ...))
(credential-read (entry-id "…") (field 'private-key))   ;; => value | error
(credential-list (domain 'agent))                        ;; => (entry ...)
(credential-write (entry-id "…") (field 'pat) (value ...))
;; => written | (refused reason)

;; eutopia-keyring — the harness's own, which no model-facing component reads
(keyring-resolve (ref "deepseek/api-key"))   ;; => (value revision) | error
(keyring-describe (ref "deepseek/api-key"))  ;; => ((present . #t) (revision . 7))
```

**The two are separate components with separate stores.** A model reaching a keyring value is
what the split exists to prevent: the keyring's references are the harness's own credentials —
an OAuth grant, an upstream key — and no component running on behalf of a model reads them.

**Describing never exposes a value.** `credential-describe` and `keyring-describe` answer
whether a credential exists and which revision it is at, which is what a caller needs to report
a problem without putting the secret in a log.

**Writing appends to the entry that already holds the identity.** A PAT for a GitHub user whose
entry exists belongs in that entry's attributes, not in a second entry beside it.

## A reference names a credential; it is not the value

Configuration carries a name — an environment-variable-shaped identifier — and the value
behind it is read when it is used.

**A rotated value reaches the next operation.** The reference is resolved per operation,
not cached across them, so a credential changed in the store is picked up without a restart
and without an edit to configuration.

**An empty value counts as absent.** A blank is not a configured secret; reporting it as
one would make a missing credential look like a present one.

## Describing never exposes

A reference can be described — whether it is configured, where the value comes from,
whether it can be written — and none of that is the value.

**A configuration surface that shows a value has already lost.** The point of a reference
is that the value stays where it is.

## Three domains

A credential store is not one pool:

| Domain | Who writes | Who reads | Holds |
|:--|:--|:--|:--|
| Harness | the harness | the harness, alone | OAuth grants, upstream API keys |
| Agent | agents | agents and the user | machine entries, agent identities |
| User | the user | agents, on the fields the user does not write | website and application accounts |

**The domains are paths, not stores.** A deployment may keep them in one store or in three;
a component declares which paths it serves, and a store declares what it can do in each.

**What is recommended is separation.** A harness credential synced to every machine that
holds the store is a credential every one of those machines can read.

## Why the split

A credential the harness holds is what the harness uses to reach a provider — a grant
obtained through a conversation with a person, or a key a deployment supplied. **No
component running on behalf of a model reads it.** A credential an agent looks up is what
the agent uses to reach a system, and it asks for it rather than searching its memory.

**Mixing them makes one mistake into two.** A model that could read a harness grant could
use it as its own; a harness that stored its grants beside an agent's would have no way to
keep them apart. The split makes each domain's rules local to the component that serves it.

## What neither component does

**Neither obtains a credential through a conversation with a person.** A flow that signs a
human in belongs to the distribution that knows that protocol; what the flow leaves behind
is a value one of these components stores.

**Neither decides what a credential unlocks.** A credential authenticates; what it
authorises is the receiving system's question.

## The obligation it carries

The layer these belong to is necessary: a complete agent reaches systems that require it to
prove who it is, and a harness reaches providers that require it to do the same. Both
components ship with the harness, and neither has a "disabled" configuration — a deployment
that supplies every credential in configuration looks up none and stores none, rather than
switching a component off.
