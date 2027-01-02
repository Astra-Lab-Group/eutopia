# Model

English | [中文](model.zh.md)

The provider-neutral vocabulary a conversation is written in, and the boundary between what
this layer knows and what the agent layer interprets.

`eutopia-llm` is the component this layer ships: the model abstraction — one conversation,
streamed, with usage accounting. Which provider, which model and which account are values it
reads, not branches it takes.

`eutopia-llm` is a component. Its shape — the four exports, the service read by key,
state owned by the instance — is the component contract in the core repository, under
Assembly, §What a component is.

## The service

**The component publishes the key `eutopia-llm`.**

| Operation | Answers |
|:--|:--|
| `call` | Sends a request and returns the reply, or a failure |
| `window` | The window this call travels with |
| `models` | The models the deployment offers (its configuration's `models` entry) |
| `configure!` | States the provider and configuration for this load |

**The provider and configuration belong to the load: a second deployment configuring its own provider does not reconfigure the first.**

## Scope

This document fixes the model layer's interface: what a call takes, what it returns, how
streaming is expressed, and what the layer deliberately does not understand. It does not
describe any provider's wire format, and it does not define how a tool call is executed.

## The interface

```scheme
;; eutopia-llm — the provider-neutral call
(llm-call (messages messages)
          (tools tool-schemas)
          (on-event (lambda (event) ...)))
;; => (result message) | (error reason)

;; the window travels with the request, resolved from this layer's configuration;
;; a caller does not restate it (see Providers)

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
(llm-usage (event usage) (prompt 1200) (completion 340) (cache-read 900))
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

**A usage event carries what the provider counted, and nothing the provider did not.**
`prompt` and `completion` are always there. `cache-read` is the count of prompt tokens the
provider served from its prompt cache; a provider that does not report one answers no
`cache-read` at all rather than a zero, because a zero and "the provider does not say" are
different facts and only one of them is a number the caller may use.

**Streaming is the interface, not an option.** A caller may consume only the final message;
the layer still streams.

**A tool's parameters cross the wire as JSON Schema.** The harness declares a tool's
`parameters` in its own schema language — `(object (command string))`, what the `object`
form builds — and the wire carries JSON Schema. The declaration is converted at the boundary
(`parameter-schema`): an `object` becomes `{"type": "object", "properties": {...}}`, a field's
declared type becomes its JSON Schema type name (`string`, `integer`, `number`, `boolean`,
`list` → `array`), and every one of the four formats' tool builders passes through it. Sending
the declaration's list unchanged puts `["object", [["command", ["string"]]]]` on the wire,
which no model can read: it invents placeholder arguments and every call is refused.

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

**A provider is an entry in `config`, not a component.** It names a **format** and an
**authentication**, and the values those two need: endpoint, model, window, and a reference to
a credential.

```scheme
(llm-configure!
  (list (cons 'format 'chat-completion)
        (cons 'auth 'api-key)
        (cons 'endpoint "https://api.deepseek.com/v1")
        (cons 'model "deepseek-chat")
        (cons 'credential "deepseek/api-key")
        (cons 'window 128000)))
```

**The format is the request and the reply: which path, which body, which shape comes back.**
Four are built in, because four are in use. The entry's values travel with the request —
endpoint, model and the resolved credential — because which path to send to is part of what the
format fixes.

| Format | Path | What it fixes |
|:--|:--|:--|
| `chat-completion` | `/chat/completions` | Messages with roles; tools as a flat list |
| `responses` | `/responses` | Items and conversation state — a different primitive, not a rename |
| `anthropic` | `/messages` | Content blocks; a version header on every request |
| `google` | `:generateContent` | Contents and parts; a key header of its own |

**Authentication is where the credential comes from and where it is placed.** `auth` names the
form; the placement follows the format unless the entry names one, because vendors that speak one
format disagree about the header.

| Auth | Credential from | Placement |
|:--|:--|:--|
| `api-key` | the entry's `credential`, resolved before the provider is built | `Authorization: Bearer` by default; `(auth-header "x-api-key")` or `(auth-query "key")` when the vendor differs |
| `oauth` | a token the harness holds and hands over | the same slot as an `api-key`: a bearer token unless the entry names another |

**The two forms differ in who obtains the value, not in how it travels.** An `api-key` is read
from a credential reference; an `oauth` grant is refreshed by the harness, which hands this layer
a token. Neither path is taken here: what arrives is a value, and this layer places it.

**A provider that needs a credential asks for one; it does not read the environment.**

**A credential is a value, or a reference whose text names its source.** `env:NAME` is read from
the environment, `keyring:ref` from the harness keyring, and a value with neither prefix is used
as it stands.

**The layer resolves a reference through a resolver the harness installs, and it resolves per
request.** What it holds is a procedure, not a store: a credential rotated in the store reaches
the next call, and this layer never reads the environment or the keyring itself. A reference with
no resolver installed is an error that names it, not a value.

**A provider added while the harness runs resolves the same way.** The resolver belongs to the
layer rather than to the document, so a deployment that configures a provider later — a person
adding one at a terminal, and using it for the next call — reaches the same stores without being
wired a second time.

**Two vendors that speak the same format differ in endpoint, model and credential.** Those are
values, and adding one is an edit to a document rather than a new module.

**A format is registered, not hard-coded.** This layer holds a table of formats, and a module
in another repository adds one:

```scheme
(llm-register-format! 'chat-completion implementation)   ;; request -> reply
```

**The built-in four arrive through the same call.** A third-party format is not a special case,
and cannot be less than a built-in one.

**The modules that supply formats are named in the entry, and loading them is this layer's work.**
An instance document is read, not run, so it cannot load a module for itself; a registry nothing
fills is a registry of nothing.

```scheme
(list (cons 'formats-module '((eutopia llm formats)))
      (cons 'format 'chat-completion)
      ...)
```

**An entry that names none gets the built-in module**, which is what lets a document ask for
`chat-completion` without saying where it lives. Naming one replaces the default; naming several
adds to it, so a deployment can mix a built-in format with one of its own.

**A named module that cannot be found is an error before anything runs**, and it names the module
— the same way a component no module provides is reported.

**A format whose shape is not built in is written by whoever needs it**, in its own repository,
against this component's contract. That is a distribution, not a component, and it adds no row
to the component tables.

### Streaming and the reply

**A format says whether the endpoint streams, and the entry decides.** `chat-completion` returns
an event stream unless the entry asks otherwise, so a provider that reads a whole response as
one document is reading the wrong thing: the endpoint answered `200`, the body is `text/event-stream`,
and no key of a completion is at its top level.

**`(stream no)` asks for one document.** It is what a deployment sets when it reads the reply
itself or when its endpoint only answers whole; the format then sends the request without a
stream and reads one object.

**`(stream yes)` is the default, because it is what the endpoint does.** The format reads the
stream to the end and assembles the reply from its deltas — text pieces joined, tool calls
collected by index — so the loop receives one message either way. **The loop registers no event
handler**: it is given the reply and nothing else, which is what the interface above allows a
caller to do. The surface that wants to show text as it arrives asks this layer for a call's
events, and receives them as the format produces them.

**A call returns two values: the reply and the events.** The reply is the message the loop
receives; the events are what the format produced on its way there, in the order it produced
them, and a caller that asked for a whole document gets none. A caller that wants only the reply
binds only the reply, which is what the loop does.

**A field the format has no value for is omitted, not sent as a value that is not one.** An
endpoint that receives `tools` at all expects an array, so a request with no tools leaves the
field out; sending `false` is refused, and so is an empty object where an array is expected.
The same holds for any field whose absence is the honest answer.

**A stream that never ends is a transport failure, not a hang.** The read is bounded by the
entry's `timeout`, and an endpoint that stops sending without ending the stream is reported
rather than waited on.

**A format that speaks over the network needs a JSON reader and an HTTP client, and this
repository does not carry them.** `chat-completion`, `responses`, `anthropic` and `google` live
in their own module, `(eutopia llm formats)`, so a deployment that registers only a format of
its own — a scripted one in a test, a local model behind a socket — installs neither.

**The module is part of this component's distribution, not a second component.** It has no
independent lifecycle: it registers its formats into the table when it is loaded, and nothing
reaches it by a service key.

```scheme
(use-modules (eutopia llm formats))   ;; registers the four
```

### What the built-in formats cost

**A format that speaks over the network needs a JSON reader and an HTTP client, and this
repository does not carry them.** `chat-completion`, `responses`, `anthropic` and `google` live
in their own module, `(eutopia llm formats)`, so a deployment that registers only a format of
its own — a scripted one in a test, a local model behind a socket — installs neither.

**The module is part of this component's distribution, not a second component.** It has no
independent lifecycle: it registers its formats into the table when it is loaded, and nothing
reaches it by a service key.

```scheme
(use-modules (eutopia llm formats))   ;; registers the four
```

### Finding which format an endpoint speaks

**`(format auto)` is a statement, not a default.** The document says it, and this layer
resolves it when the provider is activated: each built-in format is tried against the endpoint
with the model the entry names, and the format that serves it is held for the life of the load.

**Resolution is reported.** A run whose format was inferred says so, the way an enforcement
level reports `partial`. `(llm-resolved-formats)` answers what was resolved for this load — the
format held for each endpoint — so a surface can say it rather than the layer asserting it
somewhere nobody reads.

**An entry may narrow which formats are tried.** A deployment that knows its endpoint speaks a
subset names them in `formats`, and only those are probed; an entry that names none has every
registered format tried. Narrowing is a saving, not a correctness claim.

**A probe's result is held for the load, not per model.** Several entries on one endpoint cost
one probe per format, so a provider with a thousand models does not cost a thousand probes.

**Ambiguity is a failure, not a tie-break.** If more than one format serves the named model,
this layer reports which ones did and does not pick one. If none does, it reports what each
format said.

**Nothing is stored.** The next load probes again, and a format that changes under the endpoint
is not silently adopted.

### The window of a model

### The models a deployment offers

**A deployment names its models in `config`, and the layer hands the list through.** Each
entry carries its own description — id, provider, window, and optional reasoning efforts and
label — as the document wrote it:

```scheme
(config ((format chat-completion) (endpoint "…") (model "chat-1") (window 128000)
         (models (((id "chat-1") (provider "main") (window 128000))
                  ((id "chat-2") (provider "main") (window 128000))))))
```

**A deployment that names no models offers none.** This layer does not invent a list, and a
provider is not asked for one: `llm-models` answers the configuration's `models` entry, or the
empty list. A surface that wants to offer a choice reads that list.

**The window arrives with the configuration, and this layer holds the only default.** It is
a property of the model, so the deployment states it once for the model in use; when the
configuration does not state one, this layer's own applies. No other component has a default
that could disagree with it.

**The configuration names the model and the window it accepts, together.** A window without
the model it belongs to is a number with no referent, so the two are stated as one value
and one model.

```scheme
(llm-configure! provider config)   ;; config carries the model and its window
(llm-window)                       ;; => the configured model's window, or this layer's default
(llm-call (messages messages) ...) ;; the window travels with the request
```

**One component holds the default and one statement overrides it.** A window written in a
second place would be a second source of truth, and the two would disagree the moment
either changed.

**The window is a positive integer.** Zero, a negative and a non-integer window are reported
when the configuration is read, not when a call is made.

### An overflow is a kind

**A provider adapter maps the provider's own context-overflow error to `context-too-long`.**
The provider's wording, its status code and its request identifier stay with the adapter;
only the kind crosses the boundary.

**An error the adapter does not recognise is `transport`.** A caller branches on kinds it
chose, never on a provider's prose.

## Retry

**Retry lives in this layer because it is about a call, not about a task.** The loop does not
know that a call was attempted twice; it sees one call that either produced a stream or
failed with a kind.

| Kind | Retried |
|:--|:--|
| `refused` | No — the provider answered, and asking again changes nothing |
| `rate-limited` | Yes, after a delay |
| `context-too-long` | No — the request is unchanged; making it smaller is the caller's work |
| `transport` | Yes, after a delay |

**A call is attempted at most three times.** The bound is this layer's, not a
deployment's: it is what makes "a failed call" a finite answer.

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
