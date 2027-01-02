# Protocol

English | [中文](protocol.zh.md)

The harness's only outward interface: how a client connects, how one session advances,
and what a connection negotiates before it starts.

## Scope

This document fixes the outward interface: transport, message classes, the handshake,
session lifecycle. It does not describe how those messages are
implemented internally, and it does not cover how a client presents them.

Authentication and authorisation are deployment concerns, not protocol.
The transport is a library, not a process: the harness listens on stdio or on a socket,
and the same documents travel either way.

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

;; a message on the wire: an element named by the method, with the id as its attribute
(protocol-message (session-prompt (id "7") (session "s1") (text "…")))
```

**The host has no opinion about wire format.** It maps `(protocol, external id)` to one internal
session, and offers six operations over that mapping. An adapter translates its own protocol
into these operations and nothing more.

**Two protocol surfaces, one mapping.** ACP and A2A both reach the same host, so adding a third
protocol costs an adapter rather than a second way to drive a session.

**The mapping outlives a connection.** A session survives its client disconnecting; that is what
lets a client resume rather than restart.

## Transport

**A message is one XML document.** Its elements are the method names of this protocol:
`session-prompt`, `config-set`, `session-update`. The document has one root element, and one
complete document is one message.

**The vocabulary has one namespace**: `https://eutopia.harness/ui-protocol/v0.0.1`
(declared on the root element; a name, not an address to fetch).

| Item | Value |
|:--|:--|
| Transport | Standard streams, a Unix stream socket or a WebSocket |
| Encoding | XML, one complete document per message (SXML in Scheme), in UTF-8 |
| Direction | Bidirectional; the server may also issue requests |
| Standard error | Diagnostics, not part of the protocol |

**The wire is UTF-8.** A document carries the text as written — a message from a Chinese
reader, an emoji, an accented letter — and XML's own metacharacters are escaped rather than
breaking the document. A process whose environment names no locale must still write UTF-8:
Guile takes a port's encoding from the locale at the moment the port is opened, and a process
on `ANSI_X3.4-1968` turns every character above U+007F into `?` before anything reads it back.

**Attributes are the envelope; elements are the content.** The only attribute a message
carries is `id` — which reply answers which request — and the namespace declaration on the
root. Every parameter and every result field is a child element. A field whose name is
written `messageId` in this document is the element `message-id`: names are kebab-case.

**A nested value is elements too.** An object is child elements named by its keys; a list is
repeated elements of one name; a scalar is its text.

```xml
<session-prompt id="7" xmlns="https://eutopia.harness/ui-protocol/v0.0.1">
  <session>s1</session>
  <text>read this</text>
</session-prompt>
```

**`id` is the only attribute**, and it is what pairs a reply with its request. A reply
carries the request's `id` and a `<result>` (or an `<error>`) child; it does not repeat the
method name.

**An `id` is `<YYYYMMDD>_<16 hex>`** — the UTC date the request was made, an underscore, and
sixteen hexadecimal digits: `20261219_a3f19c2b7c4d8e9f`. It is a protocol-defined format:
the date makes it readable in a log, the random part makes it unique, and a peer that reads
an `id` off-shape refuses it rather than guessing. An `id` is unique within its connection —
two requests in flight at once do not share one. The date is UTC because the machine's clock
is UTC; a reader who wants local time converts when showing it.

**One message is one complete document**, whether it travels on standard input or over a
WebSocket. Over a WebSocket one text frame carries one document; the frame boundary is the
delivery guarantee and the document's single root is the same boundary on a stream. No
newline terminator is needed and none is sent.

**The transport is a library, not a gateway process.** Where a client reaches a harness over a
network socket, the harness listens on that socket itself; there is no separate gateway
process between them.

**On standard input the harness is a pipe's other end.** A deployment that spawns the harness
speaks this protocol over its standard streams: no port is chosen and no credential is
presented, because only the process that spawned the pipe can write to it.

**Four ways into the host.** An ACP client, an A2A client and a platform adapter are translated
into the host's operations by their adapter; an interface client (ui-server, TUI) speaks this
protocol directly and needs no adapter.

**A local GUI deployment uses one Unix stream socket connection per tab.** The
harness listens inside a private runtime directory. Each connection starts with `hello`,
uses the same XML framing as standard streams and has its own writer identity. Standard
streams remain available to a single direct client. The host owns claims across connections.

On the GUI socket, `hello` negotiates the wire, not an account. Before session or settings
operations, `access-login` takes `username` and `password` and answers a **session token**, or
an `unauthenticated` error. `config-set` requires the account's permission for the specific
component and field; `permission-denied` leaves the document unchanged.

**A login answers a token, and a later connection resumes with it.** `access-resume` takes
`token` and answers `admitted`, or an `unauthenticated` error for a token the harness no
longer honours. The decision still belongs to the connection: a connection that presented no
token is asked to log in, exactly as before. The token is what makes a reload not a logout —
a browser tab that reloads is a new connection, and without a token it would have to ask for
the password again.

**Who holds the token is the interface's.** The harness issues it and answers what it means;
how a browser keeps it across a reload — a cookie, and where that cookie's boundary is — is
the interface server's, not this document's. A token is opaque: its text names no account and
encodes no permission, and what it admits is the decision the harness recorded when it issued
it.

**A settled request is withdrawn from every original recipient.** `session-request-settled`
carries `session` and `request-id` (the recipient's original wire id). It is a notification,
not a decision or a history entry. Only a recipient can answer, and only the first answer counts.

**One writer per connection.** Replies and notifications are written on the same stream, in the
order they were produced, so a client reading a document at a time sees the updates that arrived
while a task ran and the result that ended it, in one place and in sequence. A transport that
wrote from two threads would interleave partial documents, and the client would read messages no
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
| Open | Sends `session-new` | Allocates a session identifier, attaches the connection |
| Advance | Sends `session-prompt` | Streams messages and tool calls |
| Cancel | Sends `session-cancel` | Stops the current turn, keeps the existing record |
| Close | Sends `session-close` | Releases the session; the record stays on disk |

**One connection may carry several sessions.** Sessions share no state; cancelling one
does not affect another.

**A close sets the session aside: the closed session is the archived one.** `session-close`
keeps the record on disk and marks the session `archived` in the list — the state is read off
the session's mapping row, not off whether the record still loads, because a record that is
still on disk is still loadable and a session is not un-archived by being readable.

**A session identifier is allocated at open and never reused.** Reopening after a close
yields a new identifier even for the same task.

**A session record's identifier is unique within the record, not across the harness.** A
fork or a rewind copies earlier entries with their identifiers unchanged.

## Message classes

| Direction | Method | Purpose |
|:--|:--|:--|
| Client → server | `hello` | Open a connection: state version, kind and capabilities; repeated to renegotiate |
| Server → client | `capability-refresh` | The server's capabilities have changed; answer with `hello` |
| Client → server | `access-login` | Admit an account on this connection; answers the session token — [Admission](#admission) |
| Client → server | `access-resume` | Resume an account on this connection from a live session token |
| Client → server | `session-new` | Open a session (and attach to it) |
| Client → server | `session-attach` | Subscribe to an existing session's stream |
| Client → server | `session-prompt` | Submit a task or append a message (with an input mode) |
| Client → server | `session-cancel` | Cancel the current turn |
| Client → server | `session-close` | Close the session |
| Client → server | `session-history` | One page of a session's projected history |
| Client → server | `session-trajectory` | One page of the record's own entries — the ledger, not the projection |
| Client → server | `session-list` | Session summaries |
| Client → server | `project-list` | The projects this deployment holds |
| Client → server | `project-create` | Make a project |
| Client → server | `project-move` | Put a session in a project, or in none |
| Client → server | `session-models` | The models the deployment offers |
| Client → server | `skills-catalogue` | The skills the deployment offers |
| Client → server | `mcp-servers` | The MCP servers the deployment declares |
| Client → server | `schedule-list` | The schedules the deployment declares |
| Client → server | `approval-preset` | The approval preset the deployment runs |
| Client → server | `session-select-model` | Choose the model for one session |
| Client → server | `session-pressure` | What the session's next request will carry, and the window it is measured against |
| Client → server | `session-usage` | What the session's calls cost, as the providers counted |
| Client → server | `session-queue` | What is waiting in the session's inbox |
| Client → server | `session-jobs` | The background jobs the session owns |
| Client → server | `session-fork` | Branch a session at a completed turn |
| Client → server | `session-rewind` | Fork at a completed turn and keep the branch as the current session; `text` is optional |
| Client → server | `attachment-open` | Begin an upload: media type and total size; answers an upload-id and chunk size |
| Client → server | `attachment-chunk` | One numbered chunk of an upload (index, base64 data); may be repeated, out of order, concurrent |
| Client → server | `attachment-commit` | Finish an upload: admission runs here, and a reference is answered ([Attachments](#attachments)) |
| Client → server | `attachment-status` | Which chunk indices of an upload were received (resume) |
| Client → server | `attachment-abort` | Drop an abandoned upload |
| Client → server | `attachment-get` | Read a reference's bytes, optionally an offset and a length (range read) |
| Client → server | `config-describe` | The deployment's configuration, as the settings a surface may show — [Configuration](configuration.md) |
| Client → server | `config-set` | Change one configuration field of one component — [Configuration](configuration.md) |
| Server → client | `session-update` | Stream: text delta, tool call, tool result, done |
| Server → client | `session-request` | Ask the client to decide something (approval, question) |

**The two `config-*` elements travel on this wire and their semantics are
[Configuration](configuration.md)'s.** They appear here because a message class list names
every method a connection may carry; the rule about what a configuration change means lives
in that document.

**`session-update` is one-way.** The server pushes; the client does not reply. Several
arrive during one task, ending with the terminating marker carried by the last.

**`session-request` is a blocking round trip.** The server waits for the client's answer;
that session does not advance meanwhile. A client that never answers blocks its own
session and no other.

## Updates

**Every `session-update` is a named object, not a positional list**, and carries `seq`, a
number that increases within a session. A client uses `seq` to order, to deduplicate, and to
place an `attach` boundary.

| Kind | Fields |
|:--|:--|
| `message` | `role`, `text`, `message-id`, `delta`, `seq` |
| `tool-call` | `id`, `name`, `arguments`, `seq` |
| `result` | `id`, `status` (ok, error, refused), `content`, `seq` |
| `todo` | `items`, `seq` |
| `done` | `state` (concluded, failed, cancelled), `seq` |

**A message is delta.** `delta: true` marks a piece of a message; the pieces of one message
share a `message-id`, and the last update of the turn carries the terminating `done`.

**A `todo` update carries the whole list, not a change to it.** The record keeps snapshots and
the last write wins, so there is no add, remove or reorder to send. An item is whatever the
model wrote: an item that names a `status` is shown with it, an item that names none is shown
without one, and the interface adds no status of its own.

**There is no `question` update kind.** A decision the server needs is a `session-request`,
which is a round trip, never a one-way update.

## Requests

**A `session-request` carries a `kind` (`approval` or `question`) and a payload object.** The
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

**`session-attach { session, cursor?, limit? }` subscribes a connection to a session's
stream** and answers with one page of its projected history. Attaching is not writing: any
number of connections may attach, and any of them may answer a `session-request` sent to it.

```
session-attach { session, cursor?, limit? }
  → { items, cursor, has_more, seq }
```

| Field | Meaning |
|:--|:--|
| `items` | Projected messages, each with `seq` and `kind` |
| `cursor` | Where the page's oldest entry begins; `null` when there is nothing earlier |
| `has_more` | Whether earlier items exist |
| `seq` | The boundary: every later `session-update` for this connection has a larger `seq` |

**`session-new` attaches as well.** Opening a session subscribes the connection that opened it.

**`cursor` is opaque and bound to the session and the order.** `limit` defaults to 100 and is
capped at 500; `order` is `latest` (older first, the default) or `oldest`.

**`session-attach` and `session-history` are separate.** Attach has the subscription as its
effect; history only reads a page. `session-history { session, cursor, limit?, order? }` takes
the same shape and answers the same page fields.

**A stale cursor answers `reset`.** When compaction or a rewind has changed the history a cursor
was taken against, the reply carries `reset: true` and the client reloads from the start.

**The page a user sees starts at `last_seen`.** The interface keeps `last_seen` (where the user
last read); it passes the cursor that corresponds to it to `attach`, so the visible page ends
there and the user scrolls down into the unread part. `last_seen` is the interface's state and
is never a protocol field.

**Only the recent page is fetched.** A long session is paged: earlier items are requested with
`session-history` as the user scrolls. Large payloads travel as existing references (spill,
attachment), never inline.

## Trajectory

**`session-trajectory { session, cursor?, limit?, order? }` answers the record's own entries —
the ledger, not the projection.** `session-history` answers what the conversation shows
(projected messages: message / tool-call / result / done, with compaction applied). The
trajectory answers what the record holds: every entry the session wrote, in the order it was
written, with the fields the record carries.

```
session-trajectory { session, cursor?, limit?, order? }
  → { items: [ { id, time, kind, producer, content? } ], cursor, has_more }
```

| Field | Meaning |
|:--|:--|
| `id` | The entry's identifier, as the record keeps it |
| `time` | When the entry was written (epoch seconds) |
| `kind` | The entry's kind: `task`, `input`, `reply`, `tool-call`, `tool-result`, `usage`, `todo`, `compact`, `conclusion`, `plugin:…` |
| `producer` | Who wrote it: `user`, `model`, `tool`, `provider`, `system` |
| `content` | The entry's own content, as the record holds it |

**The trajectory is the record, and the projection is a view of it.** Compaction replaces the
surface, not the history: a `compact` entry stops earlier entries entering the projection, and
they remain in the trajectory (session.md §Compaction). A surface that wants to show what was
compacted — or to audit what the session did — reads the trajectory, because the projection
has already dropped it.

**The order is the record's, oldest first by default.** `order` is `latest` (the newest page,
the default) or `oldest`; `cursor` is opaque and bound to the session and the order, and
`limit` defaults to 100 and is capped at 500. A stale cursor answers `reset: true`.

**Every entry is answered, including the ones the projection passes over.** A `usage` entry, a
`todo` snapshot and a `plugin:` entry are the record's own facts; the trajectory is where they
are read back. A surface that shows only some kinds filters what it was given.

**A trajectory is not a stream.** It is read on demand, like `session-history`; a session that
is still running answers what the record holds so far.

## Session list

**`session-list` returns summaries, one per session.**

```
session-list { limit?, cursor? }  →  { items, cursor, has_more }
```

| Field | Source | Meaning |
|:--|:--|:--|
| `id` | the mapping | The session identifier |
| `state` | the session | `blank` (no content yet), `running`, or `idle`; `archived` for a set-aside session |
| `lastActivity` | the record | The time of the most recent entry |
| `title` | derived or set | A title for the list |
| `project` | the affiliation | The project the session belongs to, or absent when it belongs to none |
| `model` | the session's selection | The model the session is using: `{ provider, model, reasoning? }`, or absent when the session has made no choice and the deployment's default is in force |

**The model in the list is the one in force for that session, not the deployment's.** A
session-level choice overrides the deployment default for that session (see Models), and the
list carries it so a surface can show which model a session is using without guessing; a
session that has made no choice carries none, and the surface falls back to the deployment's
default rather than claiming a model nothing named.

**A title starts derived, may be generated, and is pinned once the user sets it.** The default
is the first few words of the first task; a title-generating model may replace it; a title the
user set is fixed and survives that.

**`needs-input` is not a protocol state.** Whether a request is pending is a fact the interface
reads from the stream; the status dot a sidebar paints is the interface's derivation.

## Projects

**A project is an entity of its own, and a session belongs to one by a relation rather than by
carrying a name.** The alternative — a `project` field on the session record — makes the
affiliation whatever the opener happened to write, cannot describe more than the one string it
holds, and leaves a session whose project was archived with nothing to resolve against. A
project has an identity, and a session names the project it belongs to by that identity.

```
project-list                          → { items: [ { id, name, description? } ] }
project-create { name, description? }  → { id, name, description? }
project-move  { session, project? }   → ok
```

| Method | Meaning |
|:--|:--|
| `project-list` | The projects this deployment holds, in the order they were created |
| `project-create` | Makes a project and answers it. A name already taken is refused, not overwritten |
| `project-move` | Puts a session in a project; with no `project` it belongs to none |

A project row is `{ id, name, description? }` — an identity, the name a person reads, and an
optional sentence about what the affiliation is for. **A project is not a working directory**:
where a session's work happens is the session's own (isolation.md), and folding a path into a
project would make two ideas one field.

**A session belongs to at most one project, and to none by default.** None is a real
affiliation — the session is in the list, ungrouped — rather than a missing value a surface
has to guess about. `session-new` may carry a `project` to open a session already belonging to
one; a session opened without it belongs to none until something moves it.

**Moving is the caller's act, not the session's.** A surface moves a session by naming it and
the project it should belong to; nothing about the session's record changes, because the
affiliation is not in the record. A session whose project was archived still resolves to that
project: archiving a project is a fact about the project, not an erasure of the relation.

**A session naming a project that does not exist is refused.** A relation to nothing is a
mistake a caller made, and accepting it would leave a session in a group that cannot be
listed.

## Models

**`session-models` returns the models the deployment offers.** A model in that list carries its
own description (provider, window, reasoning efforts, label); the deployment's document names it.

**`session-select-model { session, provider, model, reasoning? }` sets one session's model.**
`reasoning` is optional; the deployment default is used when it is omitted. The choice is the
session's own: it is recorded with the session's mapping and applies to the session's later
turns, and it is what the session's `session-list` entry carries as `model`.

**The default model is the deployment's** (its ipsitas document), and an interface updates it
through `config-set` like any other configuration field. A session-level choice overrides it
for that session.

**A provider may be asked for its model list.** Listing models from a provider is an optional
capability an adapter implements; a deployment that names its models in its document is
authoritative, and discovery is an aid, never a requirement.

## Skills

**`skills-catalogue` returns the skills the deployment offers.** A skill in that list carries
its name and its summary — what the model reads before deciding whether to load it
([Skills](https://github.com/Astra-Lab-Group/eutopia-tools/blob/master/docs/reference/skills.md)).
The body is not in the catalogue: a body is what a loaded skill spends context on, and the
catalogue is what a surface lists.

```
skills-catalogue
  → { items: [ { name, summary } ] }
```

| Field | Meaning |
|:--|:--|
| `items` | The skills the deployment's providers offer, one entry per skill |
| `name` | How the model asks for it |
| `summary` | What the model reads before deciding |

**The catalogue is the deployment's, not a session's.** Which skills exist is a fact about
the deployment, so the method takes no session and the answer is the same for every session.
A deployment that registers no provider answers an empty list rather than an error: a
deployment with no skills is a fact, not a fault.

**A name appears once.** Resolution merges providers and a duplicate name is an error rather
than a last-wins (skills.md §A skill is a name and a body), so the catalogue a surface lists
is the catalogue the model resolves against.

## MCP servers

**`mcp-servers` returns the MCP servers the deployment declares.** A server in that list
carries the name its tools are namespaced under, its transport, where it is, and what it
offers ([mcp](https://github.com/Astra-Lab-Group/eutopia-extensions/blob/master/docs/reference/mcp.md)).

```
mcp-servers
  → { items: [ { name, transport, url?, tools?, resources?, connected } ] }
```

| Field | Meaning |
|:--|:--|
| `name` | The server's name — the namespace its tools are registered under |
| `transport` | How it is reached: `stdio` or `http` |
| `url` | Where it is, when the transport names one |
| `tools` | The tools it offers, by their own names |
| `resources` | The resource URIs it offers |
| `connected` | Whether this server is registered against the registry right now |

**Declared and connected are two different facts.** A server the deployment names but whose
connect has not run is one this deployment has not reached, not one it lacks; the surface
that shows the roster says which is which rather than folding them together. The method
answers what the deployment declared, with `connected` saying which of those are live.

**The roster is the deployment's, not a session's.** Which servers exist is a fact about the
deployment, so the method takes no session. A deployment that names no server answers an
empty list rather than an error, and nothing here invents one.

## Schedules

**`schedule-list` returns the schedules the deployment declares.** A schedule in that list
carries when it is due and the work it starts, by the names the work was given
([schedule](https://github.com/Astra-Lab-Group/eutopia-extensions/blob/master/docs/reference/schedule.md)).

```
schedule-list
  → { items: [ { kind, when, work } ] }
```

| Field | Meaning |
|:--|:--|
| `kind` | When it is due: `at` (a time), `after` (an interval since it last ran), `when` (another thing finished) |
| `when` | The time, interval, or event the kind names |
| `work` | The names of the work it starts — what the schedule knows it by |

**A schedule knows when, not what.** It carries the work's names and no procedure: the
schedule does not perform the work and holds no authority to do so (schedule.md §A schedule
starts work, it does not perform it). The roster therefore shows what a deployment declared,
not what has run.

**The roster is the deployment's, not a session's.** A schedule is a value in the composition
and exists whether or not any session is open, so the method takes no session. A deployment
that declares no schedule answers an empty list rather than an error, and nothing here
invents one.

**A schedule that is not a schedule is not carried.** An entry the deployment's config holds
that is not a schedule value is left out rather than shown as a row with holes.

## Context pressure

**`session-pressure { session }` answers what the session's next request will carry, and what
the model accepts.**

```
session-pressure { session }
  → { surface-tokens, window, fraction, next-request-estimate }
```

| Field | Meaning |
|:--|:--|
| `surface-tokens` | The size of the session's projected surface, in tokens |
| `window` | The model's context window the reading was taken against |
| `fraction` | `surface-tokens ÷ window`, recomputed on every read |
| `next-request-estimate` | What the next request is estimated to carry, corrected by usage already reported |

**The reading is computed, never stored.** It is a function of the record and the window: the
same session and the same window answer the same numbers, however often it is asked. A ratio
kept anywhere would go stale the moment either side changed, which is why one is never kept.

**A reading is taken against a window, and no window means no reading.** A deployment that
states no window, or a window that is not a positive integer, answers no reading rather than a
fraction measured against a limit that is not there.

**The reading states numbers, not urgency.** Whether a fraction of 0.71 calls for compaction is
a policy question, and the policy is the deployment's: the reading says what is, and nothing
about what to do.

**The interface shows a reading it was given and invents none.** A deployment that answers no
reading shows no context figure at all — a percentage with no source is a claim about the
deployment that nobody made. This reading is about the window alone: what the session carries
against what the model accepts. Output speed and approval mode are **not** part of it — each
would need its own source, and until one exists they are not shown. What the session has spent
is a different question with a different answer, and it has its own method below.

## Usage

**`session-usage { session }` answers what the session's calls cost, as the providers counted,
and how fast it is going.**

```
session-usage { session }
  → { prompt, completion, cache-read?, compactions, output-speed? }
```

| Field | Meaning |
|:--|:--|
| `prompt` | Prompt tokens across every call the record holds |
| `completion` | Completion tokens across every call the record holds |
| `cache-read` | Prompt tokens the providers served from their prompt cache, when any of them reported one |
| `compactions` | How many times the record has been compacted |
| `output-speed` | Output tokens per second, averaged over the calls the record holds |

**The totals are sums over the record's `usage` entries** (session.md §Record entries): each
call contributed what its provider counted, and the answer is those contributions added up.
The record is the only source — nothing here is an estimate, and nothing is inferred from the
conversation's size.

**`compactions` counts the record's `compact` entries.** A compaction is recorded as an entry
(session.md §Record entries), so counting them is counting what the record says happened —
not a counter the surface keeps, and not a number a component reported.

**`output-speed` is measured from the record's own timestamps.** Each entry carries a time
(session.md §Record entries), and each `usage` entry carries the tokens its call produced, so
the rate for one call is that call's output tokens over the time its entries span. The answer
is the mean over the calls the record holds, rounded to whole tokens per second: one call is
one sample, and a session with no completed call answers nothing rather than a zero that
looks like a measurement.

**`cache-read` is present only when a provider reported one.** A deployment whose providers
never mention a prompt cache answers `prompt` and `completion` and no `cache-read` at all,
rather than a zero: a zero would claim the providers counted zero cached tokens, which is a
different fact from their not counting them. A surface that wants a hit rate divides the two
it was given, and shows nothing when it was given only one.

**A session with no calls answers zeroes.** An empty record has no `usage` entries to sum, and
zero is the honest total of nothing — unlike a missing `cache-read`, which says the providers
were silent. `compactions` is zero for a record that has never been compacted; `output-speed`
is absent for a record with no completed call, for the same reason `cache-read` is absent:
there is nothing to measure, not a measurement of nothing.

## Queue

**`session-queue { session }` answers what is waiting in the session's inbox.**

```
session-queue { session }
  → { items: [ { mode, text } ] }
```

| Field | Meaning |
|:--|:--|
| `items` | The messages waiting, oldest first, each with the mode it was submitted under |

**The queue is the loop's state, read as it stands.** A message leaves the inbox the moment the
loop takes it, so the answer is what is waiting now — not what was ever submitted. A surface
that shows a count is showing this list's length, and an inbox that holds nothing answers an
empty list rather than a null.

**The mode travels with the text.** `queue` and `steer` are the two modes that wait; `interrupt`
never enters the inbox, because it stops the turn instead of joining the wait. A mode on the
wire is one of those two, and a caller that reads an item learns not just what is waiting but
what will happen to it when it is taken.

**A queue is per session and answers nothing for a session with no run.** The inbox belongs to
the run the session opened; a session that has never run a turn has no inbox to read, and the
answer is an empty list rather than an error — there is nothing waiting because nothing has
been submitted.

**The queue is not the record.** A message in the inbox has not reached the model and is not
written down yet (input-modes.md §What the surface shows); it appears in the record as an
`input` entry only when the loop takes it. Reading the queue therefore says something the
record cannot: what is about to happen next.

## Jobs

**`session-jobs { session }` answers the background jobs the session owns.**

```
session-jobs { session }
  → { items: [ { id, label, state, outcome? } ] }
```

| Field | Meaning |
|:--|:--|
| `items` | The jobs this session owns, newest first |
| `id` | The job's identity, as `jobs-submit` returned it |
| `label` | What a person reads when listing jobs; it names the work, not the caller |
| `state` | `running` or `finished` |
| `outcome` | Once finished: `returned`, `raised` or `cancelled`; absent while the job runs |

**The jobs are the jobs component's, read as they stand** (jobs.md §Listing). The session owns
them — the owner is a label on the registry, not an entry in the record (jobs.md §Listing) — so
this is not a projection of the record and does not appear in `session-history`. A session
that has never started a job answers an empty list rather than a null: there is nothing
running because nothing was submitted.

**Only the session's own jobs appear.** A job with no owner is listed by nobody (jobs.md
§Listing), and there is no cross-session roster on this wire: a surface showing a session's
jobs is showing what that session started, and nothing else.

**A finished job stays in the list while the registry holds it.** `state` and `outcome` are
how a surface tells them apart; filtering to running work is the surface's own choice, not a
second reading.

**This reading is not the record, and nothing is written down by it.** A job's completion is
announced in the session's stream as it happens; reading the list afterwards says what the
registry still holds.

## Approval

**`approval-preset` answers the approval preset the deployment runs.**

```
approval-preset { }
  → { preset? }
```

| Field | Meaning |
|:--|:--|
| `preset` | The preset in force: `manual`, `strict`, `smart-rules`, `smart-llm`, `smart-jev` or `yolo`. Absent when the deployment named none |

**It is a property of the deployment, not of a session and not of a request** (approval.md
§Presets: a preset is selected by configuration, and a request carries no mode of its own).
It takes no `session` because there is nothing session-shaped about it: every session in the
deployment runs under the same one, and asking per session would answer the same value each
time.

**A deployment that named no preset answers an empty object, not an error.** There is no
preset in force, and a surface shows nothing rather than a name nobody chose — the same rule
as any other figure here: a total with no source is a claim about the deployment that nobody
made. What such a deployment does run is its own `sources` chain (approval.md §The chain);
this reading answers which preset, never how the chain was built.

**A surface shows it so a reader knows what will be asked before it is asked** (approval.md
§Presets: "The surface may show which preset is in force"). It says nothing about any
particular decision: which of the six is in force does not say what any one request will be
answered with.

## Configuration

**The configuration methods — `config-describe` and `config-set` — are a separate contract,
[Configuration](configuration.md).** They travel on this protocol's wire, and this document
does not restate their semantics: a message's envelope is Protocol's, a configuration
change's meaning is Configuration's.

## Attachments

**A message carries a reference; the bytes travel in chunks on the same stream.** A file is
opened, its bytes go up as numbered chunks, and a commit answers the reference the message
then names. Nothing but a reference is ever inside a message's content.

```xml
<attachment-open id="…">
  <media-type>image/png</media-type>
  <bytes>51200</bytes>
</attachment-open>
```
```xml
<attachment-open id="…"><result>
  <upload-id>up-1</upload-id>
  <chunk-size>1048576</chunk-size>
</result></attachment-open>
```

**Chunks are numbered, may arrive in any order, may be concurrent, and may be repeated.**
`index` is the position in the sequence; sending an index twice is not an error; several
chunks may be in flight at once over one connection or over several. A chunk's `data` is
base64.

```xml
<attachment-chunk id="…">
  <upload-id>up-1</upload-id>
  <index>0</index>
  <data>iVBORw0KGgo…</data>
</attachment-chunk>
```

**A chunk's answer says it was stored, and nothing about completeness.** The commit is where
the bytes become a reference — and where admission runs (media type, size, content matches
the declared type).

```xml
<attachment-commit id="…">
  <upload-id>up-1</upload-id>
  <digest>…</digest>
</attachment-commit>
```
```xml
<attachment-commit id="…"><result>
  <id>att-…</id>
  <media-type>image/png</media-type>
  <bytes>51200</bytes>
  <digest>…</digest>
</result></attachment-commit>
```

**Resuming asks which chunks are already stored.** `attachment-status` answers the indices
received so far; a client sends the missing ones.

```xml
<attachment-status id="…"><upload-id>up-1</upload-id></attachment-status>
```

**Reading back is a range read.** `attachment-get` names a reference and, optionally, an
offset and a length; it answers that slice of the bytes. Range is the read side's own
resumption, and it is what makes a download multi-connection or resumable.

```xml
<attachment-get id="…">
  <id>att-…</id>
  <offset>0</offset>
  <length>65536</length>
</attachment-get>
```

**A message names references in `<attachments>`.** The prompt carries a list of references;
so does a result's content that hands the client a file.

```xml
<session-prompt id="…">
  <session>s1</session>
  <text>read this</text>
  <attachments>
    <item>
      <id>att-…</id>
      <media-type>image/png</media-type>
      <bytes>51200</bytes>
      <digest>…</digest>
    </item>
  </attachments>
</session-prompt>
```

**An abandoned upload is aborted, not left.** `attachment-abort` drops the staged chunks.

**The attachment itself — its admission, identity, lifetime — is
[eutopia-attachment](https://github.com/Astra-Lab-Group/eutopia-storage/blob/master/docs/attachment.md)'s
contract.** This document fixes only how the bytes cross this wire.

## Fork and rewind

**A fork copies a session's history into a new session and continues there.** No entry is
rewritten: a fork is a new record, and the source record stays intact for audit.

```
session-fork   { session, at }          → { session: <new id> }
session-rewind { session, at, text? }   → { session: <new id> }
```

**`at` is the entry id of the entry the caller acts from, and it may name any entry of the
record** — a `task`, a reply, a tool result, anything the record holds. The new record keeps
every entry before it, so acting from a reply keeps what led up to that reply and drops the
reply itself; acting from a `task` keeps what led up to that input. The restriction to `task`
was in this document rather than in the implementation, and it left a surface with no way to
say where it was acting from when a reader picked an assistant message.

**`text` is optional, and its absence is a fact rather than an empty string.** A rewind with
`text` appends the new user input; a rewind without it lands the branch in place with nothing
appended — the record stops where it stops, and the next thing that happens is whatever the
reader does next. An empty `text` is treated as no `text`: a blank line is not an input, and
a caller that wanted to append nothing says so by sending nothing.

**Only a completed turn can be forked or rewound.** A fork or a rewind mid-generation is
refused; rewinding a just-sent message means starting again from the end of the previous turn.

**A rewind is a fork whose branch becomes the current session.** The interface keeps the same
tab and the same visible position; only the session identifier behind the tab changes. A fork
is a new session, and the interface opens it as a new tab.

**The old session is archived, not deleted.** It stays readable and can be found again; the
list hides it by default. Both records carry the link between them (`rewound-from`,
`rewound-to`).

## Handshake

**The first message on a connection is `hello`, and nothing else is accepted until it is
answered.** The client sends it, the server answers with its own: each states the protocol
version it speaks, the kind of peer it is, and the capabilities it has.

```xml
<hello id="20261219_a3f19c2b7c4d8e9f" xmlns="https://eutopia.harness/ui-protocol/v0.0.1">
  <protocol>0.0.1</protocol>
  <kind>ui-server</kind>
  <capabilities>
    <item>streaming</item>
    <item>tool-calls</item>
    <item>approval</item>
    <item>questions</item>
    <item>cancel</item>
  </capabilities>
</hello>
```

**The version is the wire protocol's, and it is its own**: a semVer string
(`<major>.<minor>.<patch>`), distinct from the namespace's version — the namespace versions
the vocabulary, this versions the wire. Two peers refuse to work together only when what
they share is empty: the common minors are what they use, and an empty capability
intersection is refused.

**The capability set is the intersection of the two lists.** Each side sends what it has,
each side computes the common list — there is no negotiated-set field. It is the list both
sides act on, not merely an informative note.

| Capability | Meaning |
|:--|:--|
| `streaming` | Supports streamed text deltas |
| `tool-calls` | Issues tool calls and reports them in the stream |
| `approval` | Issues approval requests |
| `questions` | Asks the user questions |
| `cancel` | Supports cancellation |

**`kind` names the peer**: `ui-server`, `tui`, `harness`. A client sends its own; the server
sends its own in its answer.

**A `hello` also carries the program version of the build behind it**, alongside the wire
version, so a surface can tell the reader what it reached and what it runs on without asking
anything else:

```xml
<hello id="20261219_a3f19c2b7c4d8e9f" xmlns="https://eutopia.harness/ui-protocol/v0.0.1">
  <protocol>0.0.1</protocol>
  <kind>ui-server</kind>
  <versions>
    <release>0.5.0</release>
    <commit>a01e030</commit>
  </versions>
  <capabilities>…</capabilities>
</hello>
```

| Field | Meaning |
|:--|:--|
| `versions/release` | The harness release and tag the build came from |
| `versions/commit` | The commit behind it, which a build that is not the official release states so a reader can name what they are running |
| `versions/dirty` | `true` when the build came from a modified tree — the reason such a build is not tagged as a release |

**The build supplies these, and a source tree that was not built with them says nothing.** The
values are injected when a tree is packaged, never hard-coded in the source: a release and the
tag that names it are one decision, and a tree claiming a release it is not would be a claim
nobody made. A field no build supplied is absent — the surface shows that this peer did not
say, which is a different fact from a version that is empty.

**The wire version governs compatibility, not the program version.** `protocol` is what the two
peers agree on; a `versions` difference is reported to the reader and never refuses the
connection. `kind` already names which peer is speaking, so the fields describe the build
rather than repeating whose it is.

**The handshake may be repeated.** A client may send `hello` again at any time, and the new
answer replaces the previous agreement. The server sends `capability-refresh` when what it
can do has changed — a component was added or removed, a plugin was installed — and the
client answers with `hello`.

```xml
<capability-refresh/>
```

**A `hello` is what a connection starts with**, so a method sent before it is refused as a
protocol error.

## One task

```mermaid
sequenceDiagram
    participant C as Client
    participant S as Server

    C->>S: hello (version, kind, capabilities)
    S-->>C: hello
    C->>S: session-new
    S-->>C: sessionId
    C->>S: session-prompt (task)
    loop Until the task ends
        S-->>C: session-update (text delta)
        S-->>C: session-update (tool call)
        opt A decision is needed
            S->>C: session-request (approval)
            C-->>S: Answer
        end
        S-->>C: session-update (tool result)
    end
    S-->>C: session-update (end)
    C->>S: session-close
```

Every step enters the session record on the server before it is pushed. The order a
client sees matches the order of the record; a client that reconnects sees the same
content it saw before disconnecting.

## Errors

**A failed call answers with an `<error>` child of the reply.** Its `<code>` is a name from a
shared set (the gRPC status names, written kebab-case), and its `<data>` carries the specifics
that belong to that name. No numeric code is sent.

| Class | When | Code |
|:--|:--|:--|
| Protocol error | Malformed XML, or an unknown element | `invalid-argument`, `unimplemented` |
| Session error | Unknown or already-closed session identifier | `not-found` |
| Task error | A task failed through the model, a tool, or cancellation | `cancelled`, `internal`, `unavailable` |
| Ownership error | `session-not-owned`: another connection holds the turn | `aborted` |

**A task error is not a protocol error.** A failed task is a completed protocol
interaction: the session stays usable and the client may append further messages.

**A refusal names its reason inside `data`.** `session-not-owned` is the `reason` of an
`aborted` error's `data`, with the holder and since beside it: a client branches on the
reason rather than parsing a sentence, and tells its user that another window has the
session.

```xml
<error>
  <code>aborted</code>
  <message>another connection holds the turn</message>
  <data>
    <reason>session-not-owned</reason>
    <holder>conn-2</holder>
    <since>2026-12-19T12:00:00Z</since>
  </data>
</error>
```

**The code set is borrowed, not invented**: gRPC's status names, `invalid-argument`,
`not-found`, `permission-denied`, `unauthenticated`, `aborted`, `failed-precondition`,
`cancelled`, `unavailable`, `internal`, `unimplemented`, `already-exists`, `out-of-range`,
`resource-exhausted`, `deadline-exceeded`, `data-loss`, `unknown`.

## Versioning

**The wire protocol has a version, and `hello` carries it**: a semVer string, the wire's own
and not the namespace's (see [Handshake](#handshake)). Two peers use the common minors of
what they state, and refuse only when nothing is shared.

Compatibility otherwise rests on the method set: adding a method does not break an existing
client; **changing the meaning of an existing method is an incompatible change**, and needs
a new method name rather than a redefined one.
