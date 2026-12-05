# Model

English | [中文](model.zh.md)

The provider-neutral vocabulary a conversation is written in, and the boundary between what
this layer knows and what the agent layer interprets.

## Scope

This document fixes the model layer's interface: what a call takes, what it returns, how
streaming is expressed, and what the layer deliberately does not understand. It does not
describe any provider's wire format, and it does not define how a tool call is executed.

## One vocabulary

**A conversation is a sequence of messages, and a message is a sequence of content blocks.**
That is the whole of the vocabulary, and every provider is adapted to it.

| Block | Carries |
|:--|:--|
| Text | A run of text |
| Tool call | A name, an identifier and arguments, not yet executed |
| Tool result | The result of a call, addressed by the call's identifier |
| Reasoning | A model's intermediate reasoning, when the provider exposes it |
| Image, file | A reference to an attachment |

**The block set is extensible by mapped interfaces, not by editing a union.** A provider that
returns something the vocabulary does not have adapts it into a block or reports a failure;
it does not add a case that every consumer must handle.

## The call

```
model, messages, tools as schemas, parameters
        │
        ▼
   streamed events
        │
        ├─ text delta
        ├─ tool-call delta
        ├─ usage
        └─ finish reason
```

| Returns | Meaning |
|:--|:--|
| A stream of deltas | What the model is producing, as it produces it |
| One final message | The blocks that were produced, assembled |
| Usage | Tokens in and out, as the provider reports them |
| Finish reason | Why it stopped |

**Streaming is the interface, not an option.** A caller may consume only the final message,
and the layer still streams: a provider that supported buffering only would make every
caller wait for the last token.

**A failed call is one of a closed set of kinds** — refused, rate-limited, context too long,
transport failure — not a provider's error text. A caller that had to parse an error message
would be coupled to the provider it was trying to be independent of.

## What this layer does not know

**The model layer does not know tools exist.**

It receives tool schemas because the model needs them in the request; it returns tool call
blocks because the model produced them. It does not execute one, decide whether one is
allowed, or know what a tool is called when no call is in flight.

**That boundary is what makes a provider change invisible to a tool.** If the model layer
interpreted calls, every provider would need to agree with every tool executor.

| Question | Answer |
|:--|:--|
| Does the model layer execute a call? | No |
| Does it decide whether a call is permitted? | No |
| Does it assemble the prompt? | No — it receives messages |
| Does it record usage? | It reports; the session records |

## Providers

**A provider is a value of `config`, not a component.** Which provider, which model, which
account, what endpoint: the component reads them and adapts.

**A provider that needs a credential asks for one; it does not read the environment.** The
credential's origin is a decision for the deployment, and a provider that read an environment
variable would make the deployment's configuration invisible.

**A third party writes its own provider module in its own repository and depends on this
component.** That is a distribution, not a component, and it adds no row to the component
tables.

## Retry

**Retry lives in this layer because it is about a call, not about a task.** The loop does not
know that a call was attempted twice; it sees one call that either produced a stream or
failed with a kind.

**Only retryable kinds are retried**, and only a bounded number of times. A refused call is
not retryable; a rate-limited one is, with a delay. Retrying a refusal would turn a decision
into a delay.

**A retry never repeats a call that produced output.** Once any block has been delivered,
the call has had an effect on the conversation, and repeating it would duplicate that effect.

## What the model layer guarantees

| Guarantee | Consequence |
|:--|:--|
| One vocabulary for every provider | A tool never learns which provider ran |
| Streaming is mandatory | A slow model does not block the interface |
| Failures are a closed set of kinds | Callers branch on kinds, not on text |
| Usage is reported, never inferred | Accounting is the provider's number, not an estimate |
| A retry never duplicates output | A delivered block appears once |
