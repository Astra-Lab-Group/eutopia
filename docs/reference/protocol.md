# Protocol

English | [中文](protocol.zh.md)

The harness's only outward interface: how a client connects, how one session advances,
and which capabilities are discoverable.

## Scope

This document fixes the outward interface: transport, message classes, session
lifecycle, capability discovery. It does not describe how those messages are
implemented internally, and it does not cover how a client presents them.

Authentication and authorisation are deployment concerns, not protocol.
The transport is a library, not a process: the harness listens on stdio or on a socket,
and the same lines travel either way.

## The interface

```scheme
;; eutopia-protocol-host — the mapping, and the six operations
(protocol-session (protocol 'acp) (external "…"))      ;; => internal session-id | #f
(protocol-ensure-session (protocol 'acp) (external "…") (options ...))
;; => (session id) | (created id)
(protocol-prompt (session id) (content ...))
(protocol-cancel (session id))
(protocol-close (session id))
(protocol-list (protocol 'acp))
(protocol-delete (session id))

;; a message on the wire: method, id, and a typed payload
(protocol-message (method "session/prompt") (id "7") (params ...))
```

**The host has no opinion about wire format.** It maps `(protocol, external id)` to one internal
session, and offers six operations over that mapping. An adapter translates its own protocol
into these operations and nothing more.

**Two protocol surfaces, one mapping.** ACP and A2A both reach the same host, so adding a third
protocol costs an adapter rather than a second way to drive a session.

**The mapping outlives a connection.** A session survives its client disconnecting; that is what
lets a client resume rather than restart.

## Transport

**JSON-RPC 2.0, one message per line.** UTF-8, terminated by a newline, over stdio or a socket.

| Item | Value |
|:--|:--|
| Transport | Standard input and output, or a stream socket |
| Encoding | JSON-RPC 2.0, one message per line |
| Direction | Bidirectional; the server may also issue requests |
| Standard error | Diagnostics, not part of the protocol |

**The transport is a library, not a gateway process.** Where a client reaches a harness over a
network socket, the harness listens on that socket itself; the bytes on the wire are the same
lines stdio carries. There is no separate gateway process between them.

**Four ways into the host.** An ACP client, an A2A client and a platform adapter are translated
into the host's operations by their adapter; an interface client (ui-server, TUI) speaks this
protocol directly and needs no adapter.

**One writer per connection.** Replies and notifications are written on the same stream, in the
order they were produced, so a client reading a line at a time sees the updates that arrived
while a task ran and the result that ended it, in one place and in sequence. A transport that
wrote from two threads would interleave partial lines, and the client would read messages no
side sent.

**A connection serves while it pushes.** The server does not stop reading so that it can push.
An update is written when it is produced; a method is answered when its work finishes, which may
be after several updates. A client that sent a prompt therefore receives updates and then the
reply without asking again, and a client that sends a second prompt while the first is running
has it answered in its turn.

## Session

A session is the record of one conversation; a task is one turn within it.

| Stage | Client does | Server does |
|:--|:--|:--|
| Open | Sends `session/new` | Allocates a session identifier, returns available capabilities, attaches the connection |
| Advance | Sends `session/prompt` | Streams messages and tool calls |
| Cancel | Sends `session/cancel` | Stops the current turn, keeps the existing record |
| Close | Sends `session/close` | Releases the session; the record stays on disk |

**One connection may carry several sessions.** Sessions share no state; cancelling one
does not affect another.

**A session identifier is allocated at open and never reused.** Reopening after a close
yields a new identifier even for the same task.

**A session record's identifier is unique within the record, not across the harness.** A
fork or a rewind copies earlier entries with their identifiers unchanged.

## Message classes

| Direction | Method | Purpose |
|:--|:--|:--|
| Client → server | `session/new` | Open a session (and attach to it) |
| Client → server | `session/attach` | Subscribe to an existing session's stream |
| Client → server | `session/prompt` | Submit a task or append a message (with an input mode) |
| Client → server | `session/cancel` | Cancel the current turn |
| Client → server | `session/close` | Close the session |
| Client → server | `session/history` | One page of a session's projected history |
| Client → server | `session/list` | Session summaries |
| Client → server | `session/models` | The models the deployment offers |
| Client → server | `session/select-model` | Choose the model for one session |
| Client → server | `session/fork` | Branch a session at a completed turn |
| Client → server | `session/rewind` | Fork at a completed turn and keep the branch as the current session |
| Client → server | `config/describe` | The deployment's configuration, as the settings a surface may show |
| Client → server | `config/set` | Change one configuration field of one component |
| Server → client | `session/update` | Stream: text delta, tool call, tool result, done |
| Server → client | `session/request` | Ask the client to decide something (approval, question) |

**`session/update` is one-way.** The server pushes; the client does not reply. Several
arrive during one task, ending with the terminating marker carried by the last.

**`session/request` is a blocking round trip.** The server waits for the client's answer;
that session does not advance meanwhile. A client that never answers blocks its own
session and no other.

## Updates

**Every `session/update` is a named object, not a positional list**, and carries `seq`, a
number that increases within a session. A client uses `seq` to order, to deduplicate, and to
place an `attach` boundary.

| Kind | Fields |
|:--|:--|
| `message` | `role`, `text`, `messageId`, `delta`, `seq` |
| `tool-call` | `id`, `name`, `arguments`, `seq` |
| `result` | `id`, `status` (ok, error, refused), `content`, `seq` |
| `done` | `state` (concluded, failed, cancelled), `seq` |

**A message is delta.** `delta: true` marks a piece of a message; the pieces of one message
share a `messageId`, and the last update of the turn carries the terminating `done`.

**There is no `question` update kind.** A decision the server needs is a `session/request`,
which is a round trip, never a one-way update.

## Requests

**A `session/request` carries a `kind` (`approval` or `question`) and a payload object.** The
payload is a nested object, not an escaped string.

**An approval names the operation, the consequence, and the options.**

```scheme
(approval-request
  (operation 'run-command)
  (consequence "Delete 412 files under /workspace/project/build")
  (options '(allow-once allow-always refuse)))
```

**A question may carry several questions at once, each answered in turn.** A question offers
its options and, as its last row, a free-text answer the user types; the UI places the
"cannot answer" and "refuse" buttons below the options.

| Outcome | Whose | Meaning |
|:--|:--|:--|
| no answer | the system | Timeout or no answerer — nobody acted; not anyone's decision |
| `cannot-answer` | the user | "I cannot judge this" — the question should be improved (context, smaller steps, options) |
| `refuse` | the user | "This should not be asked / cannot proceed this way" — the model stops asking |

**`cannot-answer` is a standard option on a question.** An approval does not need it: a
missing approval is a refusal (`eutopia-approval`'s rule).

## Attach and history

**`session/attach { session, cursor?, limit? }` subscribes a connection to a session's
stream** and answers with one page of its projected history. Attaching is not writing: any
number of connections may attach, and any of them may answer a `session/request` sent to it.

```
session/attach { session, cursor?, limit? }
  → { items, cursor, has_more, seq }
```

| Field | Meaning |
|:--|:--|
| `items` | Projected messages, each with `seq` and `kind` |
| `cursor` | Where the page's oldest entry begins; `null` when there is nothing earlier |
| `has_more` | Whether earlier items exist |
| `seq` | The boundary: every later `session/update` for this connection has a larger `seq` |

**`session/new` attaches as well.** Opening a session subscribes the connection that opened it.

**`cursor` is opaque and bound to the session and the order.** `limit` defaults to 100 and is
capped at 500; `order` is `latest` (older first, the default) or `oldest`.

**`session/attach` and `session/history` are separate.** Attach has the subscription as its
effect; history only reads a page. `session/history { session, cursor, limit?, order? }` takes
the same shape and answers the same page fields.

**A stale cursor answers `reset`.** When compaction or a rewind has changed the history a cursor
was taken against, the reply carries `reset: true` and the client reloads from the start.

**The page a user sees starts at `last_seen`.** The interface keeps `last_seen` (where the user
last read); it passes the cursor that corresponds to it to `attach`, so the visible page ends
there and the user scrolls down into the unread part. `last_seen` is the interface's state and
is never a protocol field.

**Only the recent page is fetched.** A long session is paged: earlier items are requested with
`session/history` as the user scrolls. Large payloads travel as existing references (spill,
attachment), never inline.

## Session list

**`session/list` returns summaries, one per session.**

```
session/list { limit?, cursor? }  →  { items, cursor, has_more }
```

| Field | Source | Meaning |
|:--|:--|:--|
| `id` | the mapping | The session identifier |
| `state` | the session | `blank` (no content yet), `running`, or `idle`; `archived` for a set-aside session |
| `lastActivity` | the record | The time of the most recent entry |
| `title` | derived or set | A title for the list |

**A title starts derived, may be generated, and is pinned once the user sets it.** The default
is the first few words of the first task; a title-generating model may replace it; a title the
user set is fixed and survives that.

**`needs-input` is not a protocol state.** Whether a request is pending is a fact the interface
reads from the stream; the status dot a sidebar paints is the interface's derivation.

## Models

**`session/models` returns the models the deployment offers.** A model in that list carries its
own description (provider, window, reasoning efforts, label); the deployment's document names it.

**`session/select-model { session, provider, model, reasoning? }` sets one session's model.**
`reasoning` is optional; the deployment default is used when it is omitted.

**The default model is the deployment's** (its ipsitas document), and an interface updates it
through `config/set` like any other configuration field. A session-level choice overrides it
for that session.

**A provider may be asked for its model list.** Listing models from a provider is an optional
capability an adapter implements; a deployment that names its models in its document is
authoritative, and discovery is an aid, never a requirement.

## Configuration

**`config/describe` answers the deployment's configuration, one entry per component.** Each
entry names a component id and the configuration that component is running with.

```
config/describe  →  { components: [ { id, config } ] }
```

**`config/set { component, field, value }` changes one field of one component's configuration
and answers the field's new value.** A write is atomic and whole: what is written is a complete
document, and a value the deployment refuses is refused rather than half-written.

**A field names one entry of that component's configuration,** never the whole document: a
settings surface edits what a component is configured by, not the instance document's shape.

**A secret is described, never disclosed.** A field that names a credential answers that a
credential is set, not its value.

**A change is written, not applied on the spot.** Who reloads, and when, is the deployment's;
the protocol says what the configuration now reads.

## Fork and rewind

**A fork copies a session's history into a new session and continues there.** No entry is
rewritten: a fork is a new record, and the source record stays intact for audit.

```
session/fork   { session, at }          → { session: <new id> }
session/rewind { session, at, text }    → { session: <new id> }
```

**`at` is the entry id of the user input being acted on** (a `task` entry). The new record
keeps every entry before it; a rewind then appends the new user input (`text`), and a fork
appends nothing.

**Only a completed turn can be forked or rewound.** A fork or a rewind mid-generation is
refused; rewinding a just-sent message means starting again from the end of the previous turn.

**A rewind is a fork whose branch becomes the current session.** The interface keeps the same
tab and the same visible position; only the session identifier behind the tab changes. A fork
is a new session, and the interface opens it as a new tab.

**The old session is archived, not deleted.** It stays readable and can be found again; the
list hides it by default. Both records carry the link between them (`rewound-from`,
`rewound-to`).

## Capability discovery

The `session/new` response carries the server's capability set:

| Capability | Meaning |
|:--|:--|
| `streaming` | Supports streamed text deltas |
| `tool-calls` | Issues tool calls and reports them in the stream |
| `approval` | Issues approval requests |
| `questions` | Asks the user questions |
| `cancel` | Supports cancellation |

**The client declares nothing.** A client that cannot render tool calls still receives
them; it ignores updates it does not recognise rather than failing the session.

**The server does not change behaviour based on client capability.** The set is
informative, not negotiated.

## One task

```mermaid
sequenceDiagram
    participant C as Client
    participant S as Server

    C->>S: session/new
    S-->>C: sessionId + capability set
    C->>S: session/prompt (task)
    loop Until the task ends
        S-->>C: session/update (text delta)
        S-->>C: session/update (tool call)
        opt A decision is needed
            S->>C: session/request (approval)
            C-->>S: Answer
        end
        S-->>C: session/update (tool result)
    end
    S-->>C: session/update (end)
    C->>S: session/close
```

Every step enters the session record on the server before it is pushed. The order a
client sees matches the order of the record; a client that reconnects sees the same
content it saw before disconnecting.

## Errors

| Class | When |
|:--|:--|
| Protocol error | Malformed JSON-RPC, or an unknown method |
| Session error | Unknown or already-closed session identifier |
| Task error | A task failed through the model, a tool, or cancellation |
| Ownership error | `session-not-owned`: another connection holds the turn |

**A task error is not a protocol error.** A failed task is a completed protocol
interaction: the session stays usable and the client may append further messages.

**An ownership error names who holds the turn and since when.** A client branches on it
rather than parsing a sentence, and tells its user that another window has the session.

## Versioning

The protocol carries no version number. Compatibility is guaranteed by the method set:
adding a method does not break an existing client; **changing the meaning of an existing
method is an incompatible change**, and needs a new method name rather than a redefined
one.
