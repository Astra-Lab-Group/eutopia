# Interface

English | [中文](interface.zh.md)

The web and desktop clients: what they are, how they talk to the harness, and where
their boundary lies.

## Scope

This document fixes the interface's position and contract: where it sits, what it uses
to communicate, and which capabilities belong to it. It does not describe how an
interface is implemented, and it does not cover visual design.

The interface's visual design is in the interface project's own documentation.
What the desktop shell is built with is not fixed here; this document fixes only what it must not do.

## The interface

```scheme
;; eutopia-ui-server — the protocol messages the interface consumes
(ui-sessions)                              ;; => ((id title state) ...)
(ui-attach (session id) (on-event (lambda (event) ...)))   ;; => subscription
(ui-prompt (session id) (text "…"))
(ui-answer (question id) (selection ...))

;; an event is one of: message, tool-call, result, done
;; a question is a session/request, not an event — it is answered and settles the turn
;; the interface renders what arrives; it infers nothing about what has not arrived
```

**The interface speaks protocol, in both directions.** It reads the same messages a command-line
client reads and sends the same ones; that is what keeps it a client rather than a second
harness.

**Nothing is inferred outside the stream.** An indicator that says "thinking" when no event says
so is the interface inventing a state, and a user reading it is reading something false.

**A capability gap is a protocol gap.** If the interface needs something the protocol does not
carry, the answer is to add a method — not to read the harness's state directly.

## An interface is a client

**An interface is not inside the harness process.** It is a separate process that
connects through the [protocol](protocol.md), on equal footing with a command-line
client or a third-party ACP client.

An interface cannot bypass the protocol.

## The process model

**Three things, and they are different layers.** A deployment is one logical agent: an
instance document's components assembled into one harness. A session is one conversation
with it. The interface is what a person looks at.

| Layer | What it is | Where it runs | How many |
|:--|:--|:--|:--|
| **Deployment** | One instance document: the components, the role, the policy | **One harness process**, resident | One |
| **Session** | One conversation: a record and the agent over it | Inside the harness | Many at once |
| **Interface server** | The GUI's adapter: a client of the harness, a server to the browser | **Its own process**, resident | One per deployment |

**The harness process is the resident thing.** The launcher starts it, the document's
`(serve NAME)` clause says which protocol surface it exposes (`acp`, `direct` or `web`),
and it stays up serving until its input ends. It is the logical agent: one instance, one
home directory, one set of components.

**A session is one practical instance of that agent.** `session-new` opens one: the
harness makes a record and an agent over it (`eutopia-agent`'s registry `create`), and
every prompt is a turn on that agent. A deployment may hold many sessions at once —
"an instance may have more than one agent" — and each is a conversation with its own
history, model choice and workspace confinement. A session is closed and the harness
keeps the record; a later process resumes it by its identifier.

**The interface server is a separate process, and it is a client of the harness.** It
speaks protocol-direct to the harness the same way an ACP client speaks protocol-acp or
another agent speaks protocol-a2a, and it speaks a browser's own protocol (HTTP, SSE) to
the tab that is looking at it.

**Each way into the host has its adapter inside the harness; the caller is outside.**
Protocol-acp, protocol-a2a and protocol-direct are components of the harness — the
protocol surfaces a `(serve …)` clause names — and each has its client outside the
process: an ACP client for protocol-acp, another agent for protocol-a2a, the interface
server for protocol-direct. The interface server is the protocol-direct *client* (the
command-line client and a TUI are others), not an adapter and not a second protocol
surface. A GUI (the browser, a native shell, a desktop wrapper) is a client of the
interface server and never speaks to the harness directly.

**Which one the interface is not.** The interface server is not a component loaded into
the harness process. `(profile web)` names two different things: the harness's protocol
surface (the `(serve web)` clause — the harness serves protocol-direct) and the interface
server as the GUI's adapter. The harness does not import the interface server's code and
the interface server does not reach into the harness's state; the one thing between them
is the protocol.

```
  launcher  ──►  harness process (deployment: one logical agent)   [resident]
                     ▲  protocol-acp      ▲ protocol-a2a    ▲ protocol-direct
                     │                   │                 │
               ACP client            A2A client      interface server process  [resident]
              (an IDE)             (another agent)    (the GUI's adapter)
                                                             ▲
                                                             │  HTTP + SSE
                                                             ▼
                                                browser tab / native shell / desktop
```

## Two form factors

| Form | Host | Communication |
|:--|:--|:--|
| Web | A browser | Server-side rendering plus a real-time channel |
| Desktop | A native shell carrying a WebView | The same server |

**Both share the interface code.** The desktop build differs only in its shell: a host
providing a window and local file access, not a second interface implementation.

## The server

The interface server is a separate process that:

| Does | Does not |
|:--|:--|
| Turns protocol messages into interface state | Read the harness's internal state |
| Holds one or more sessions with the harness | Decide anything on the harness's behalf |
| Pushes streaming updates to the browser | Cache data — it becomes a second source of truth |
| Keeps its own interface state: tabs, where the user last read, an unread count | Store harness state — that is the harness's |

**The server decides nothing for the user.** An approval, a cancellation, a session
switch — each originates from the user, passes through the server, and reaches the
harness.

## One task in the interface

```mermaid
sequenceDiagram
    participant U as User
    participant W as Interface server
    participant H as Harness

    U->>W: Enter a task
    W->>H: session/prompt
    loop Until the task ends
        H-->>W: session/update
        W-->>U: Render the delta
        opt A decision is needed
            H-->>W: session/request
            W-->>U: Present the options
            U->>W: Choose
            W->>H: Answer
        end
    end
    H-->>W: End update
    W-->>U: Done
```

**The interface infers no state beyond the stream.** It displays what the harness pushes;
a "thinking" indicator the interface invents is not part of the protocol.

**What the interface derives from the stream is a projection, not an invention.** A status dot —
working, needs-input, unread — is computed from what arrived; a state nothing said is a guess.

**Each browser tab is a connection of its own.** A second tab on the same session is a second
client: the session's ownership rules apply between them, and the tab that holds the turn is the
one the walker sees named in a refusal.

## Capability gaps

An interface that needs a capability the protocol lacks has two routes:

| Route | Method |
|:--|:--|
| Correct | Add a method to the protocol |
| Forbidden | Let the interface read the harness's internal state |

**The second is the brake condition for 0.6.0.** A feature that can only be built through
a back door means the protocol is missing a capability. Add the protocol, not the back
door.

## The desktop shell

A shell does three things:

| Does | Statement |
|:--|:--|
| Provides a window | Carries the WebView |
| Points at an address | The local server's URL |
| Forwards window events | Close, minimise, file drop |

**A shell holds no business logic.** It does not parse the protocol, hold a session, or
know what a tool call is. Replacing the shell — a different WebView, a different language,
a plain launcher — does not affect the interface code.
