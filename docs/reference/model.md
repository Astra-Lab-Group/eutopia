# Model

English | [中文](model.zh.md)

The provider-neutral vocabulary a conversation is written in, and the boundary between what
this layer knows and what the agent layer interprets.

`eutopia-llm` is the component this layer ships: the model abstraction — one conversation,
streamed, with usage accounting. Which provider, which model and which account are values it
reads, not branches it takes.

## Scope

This document fixes the model layer's interface: what a call takes, what it returns, how
streaming is expressed, and what the layer deliberately does not understand. It does not
describe any provider's wire format, and it does not define how a tool call is executed.

## The interface

```scheme
;; eutopia-llm — the provider-neutral call
(llm-call (messages messages)
          (tools tool-schemas)
          (window 200000)
          (on-event (lambda (event) ...)))
;; => (result message) | (error reason)

;; a message is content blocks, and a block set is extensible
(llm-message (role 'assistant)
             (content (list (text-block "…")
                            (tool-call-block (id "c1") (name "terminal") (arguments ...)))))

;; a message is read through these, never by taking its payload apart
(message-role message)      ;; => assistant
(message-content message)   ;; => the blocks the message carries
(block-text block)          ;; => the text, when it is a text block
(block-tool-call block)     ;; => the call, when it is a tool-call block

;; the provider is a value of the deployment, set once
(llm-configure! provider)

;; a stream event is one of: text, tool-call, usage, done
(llm-usage (prompt 1200) (completion 340))
```

**A message's shape is this layer's business.** A caller asks for its role and its blocks; it
does not read the association list that happens to hold them. That is what lets a provider
return a differently shaped message without every reader changing.

**The model layer does not know tools exist.** It returns a `tool-call-block`; interpreting it
belongs to `agent-loop`. The block is a value the loop reads, not a function this layer calls.

**A call yields a stream of events and one final message.** A caller that ignores the stream
still gets the message; a caller that renders tokens as they arrive uses the events.

**An error is one of a closed set** — refused, rate-limited, context-too-long, transport
failure — never a provider's prose passed through.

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

**Streaming is the interface, not an option.** A caller may consume only the final message;
the layer still streams.

**A failed call is one of a closed set of kinds** — refused, rate-limited, context too long,
transport failure — not a provider's error text.

## What this layer does not know

**The model layer does not know tools exist.**

It receives tool schemas because the model needs them in the request; it returns tool call
blocks because the model produced them. It does not execute one, decide whether one is
allowed, or know what a tool is called when no call is in flight.

**A provider change is invisible to a tool.**

| Question | Answer |
|:--|:--|
| Does the model layer execute a call? | No |
| Does it decide whether a call is permitted? | No |
| Does it assemble the prompt? | No — it receives messages |
| Does it record usage? | It reports; the session records |

## Providers

**A provider is a value of `config`, not a component.** Which provider, which model, which
account, what endpoint: the component reads them and adapts.

**A provider that needs a credential asks for one; it does not read the environment.**

**A third party writes its own provider module in its own repository and depends on this
component.** That is a distribution, not a component, and it adds no row to the component
tables.

## Retry

**Retry lives in this layer because it is about a call, not about a task.** The loop does not
know that a call was attempted twice; it sees one call that either produced a stream or
failed with a kind.

**Only retryable kinds are retried**, and only a bounded number of times. A refused call is
not retryable; a rate-limited one is, with a delay.

**A retry never repeats a call that produced output.** Once a block has been delivered, the
call has had an effect on the conversation.

## What the model layer guarantees

| Guarantee | Consequence |
|:--|:--|
| One vocabulary for every provider | A tool never learns which provider ran |
| Streaming is mandatory | A slow model does not block the interface |
| Failures are a closed set of kinds | Callers branch on kinds, not on text |
| Usage is reported, never inferred | Accounting is the provider's number, not an estimate |
| A retry never duplicates output | A delivered block appears once |
