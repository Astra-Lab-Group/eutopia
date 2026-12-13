# Protocol

English | [中文](protocol.zh.md)

The harness's only outward interface: how a client connects, how one session advances,
and which capabilities are discoverable.

## Scope

This document fixes the outward interface: transport, message classes, session
lifecycle, capability discovery. It does not describe how those messages are
implemented internally, and it does not cover how a client presents them.

Authentication and authorisation are deployment concerns, not protocol.
How a gateway bridges stdio to the network belongs to the gateway component.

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

**JSON-RPC 2.0 over stdio.** One JSON message per line, UTF-8, terminated by a newline.

| Item | Value |
|:--|:--|
| Transport | Standard input and standard output |
| Encoding | JSON-RPC 2.0, one message per line |
| Direction | Bidirectional; the server may also issue requests |
| Standard error | Diagnostics, not part of the protocol |

No other transport is provided. Where network access is needed, a separate gateway
bridges stdio to the network; the protocol itself does not know the network exists.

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

A session is the lifetime of one task.

| Stage | Client does | Server does |
|:--|:--|:--|
| Open | Sends `session/new` | Allocates a session identifier, returns available capabilities |
| Advance | Sends `session/prompt` | Streams messages and tool calls |
| Cancel | Sends `session/cancel` | Stops the current task, keeps the existing record |
| Close | Sends `session/close` | Releases the session; the record stays on disk |

**One connection may carry several sessions.** Sessions share no state; cancelling one
does not affect another.

**A session identifier is allocated at open and never reused.** Reopening after a close
yields a new identifier even for the same task.

## Message classes

| Direction | Method | Purpose |
|:--|:--|:--|
| Client → server | `session/new` | Open a session |
| Client → server | `session/prompt` | Submit a task or append a message |
| Client → server | `session/cancel` | Cancel the current task |
| Client → server | `session/close` | Close the session |
| Server → client | `session/update` | Stream: text delta, tool call, tool result |
| Server → client | `session/request` | Ask the client to decide something (approval, question) |

**`session/update` is one-way.** The server pushes; the client does not reply. Several
arrive during one task, ending with the terminating marker carried by the last.

**`session/request` is a blocking round trip.** The server waits for the client's answer;
that session does not advance meanwhile. A client that never answers blocks its own
session and no other.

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

**A task error is not a protocol error.** A failed task is a completed protocol
interaction: the session stays usable and the client may append further messages.

## Versioning

The protocol carries no version number. Compatibility is guaranteed by the method set:
adding a method does not break an existing client; **changing the meaning of an existing
method is an incompatible change**, and needs a new method name rather than a redefined
one.
