# Session

English | [中文](session.zh.md)

How a task's entire behaviour is recorded, how the record is projected, and how context
is compacted when it exceeds the window.

## Scope

This document fixes the record-and-projection level: the structure of a session record,
how state derives from it, and the semantics of compaction. It does not fix the byte
format of storage, and it does not describe how a model consumes messages.

`eutopia-session` is a component. Its shape — the four exports, the service read by key,
state owned by the instance — is the component contract in the core repository, under
Assembly, §What a component is.

## The service

**The session publishes the key `eutopia-session`.**

| Operation | Answers |
|:--|:--|
| `open` | A new record, in memory, before anything is persisted |
| `append` | The entry, written to the record |
| `entries` | The record's entries in time order |
| `entry` | A new entry, with its identifier and time assigned once |
| `record-id` | The record's identifier |
| `record-entries` | The record's entries |

**The record is a value the caller holds.** `open` returns it, `append` mutates it, and the
accessors read fields of it. The record carries no instance state: two loads of this
component serve the same operations because the operations hold nothing.

## The record is appended

**A session does not store "current state", only what happened.**

Every interaction appends one record: the task, the model's reply, a tool call, a tool
result, the conclusion. The state at any moment is projected from the record.

Compaction, recovery and rewind are therefore one operation: each derives a context from
the record, differing only in which range of records it selects.

## The record and the surface

**Two sequences, and the difference is what compaction acts on.**

| | What it is | How it changes |
|:--|:--|:--|
| Record | Every entry ever written, in order | Append only |
| Surface | The messages the model is sent, in order | Append, or replace a range |

**A surface is projected from the record, and every surface entry names the record entry it
came from.** An entry written by the model is on the surface; an entry written for the record
alone — a bookkeeping marker — is not.

**The surface is where a range can be replaced.** That is the one difference from the record:
a `compact` entry appends a summary and, in the same act, covers a range of surface positions.
The record keeps every message that range held; the surface no longer shows them.

| Operation | Effect on the record | Effect on the surface |
|:--|:--|:--|
| Append a task, reply or result | One entry | One entry appended |
| Compact a range | A `compact` entry, plus the summary as an entry | The summary replaces the range's positions |

**Replacement is by position, not by content.** A later entry that cited an earlier one still
cites it; what changed is which positions the surface shows.

**A compacted surface is still a projection.** Replaying the record through the same
compaction rule reproduces the same surface, which is what makes a compacted session
replayable.

## The interface

```scheme
;; eutopia-session — the record, and appending to it
(session-open (id "task-7") (producer 'user))       ;; => record handle
(session-append record entry)                        ;; => entry-id
(session-entries record (since entry-id))            ;; => list of entries

;; an entry is a value: kind, time, content, and what produced it
(session-entry (kind 'tool-call)
               (content '((tool . "terminal") (arguments . (("ls")))))
               (producer 'model))
;; => entry

;; eutopia-session-persistence — durability, and nothing about meaning
(session-store record (path "/var/lib/eutopia/sessions/task-7.sexp"))
(session-load (path "/var/lib/eutopia/sessions/task-7.sexp"))  ;; => record | error

;; eutopia-session-projection — a pure fold
(session-project record
                 (window 200000)
                 (task "task-7"))
;; => (messages ...) — the surface, each entry naming the record entry it came from

;; eutopia-session-query — many sessions, not the live one
(session-query (filter (lambda (entry) ...))
               (across (path "/var/lib/eutopia/sessions")))
;; => matching entries with their session ids
```

**A record handle is not a file.** `session-open` gives an in-memory record; writing it is
`session-store`, and reading one back is `session-load`. The two are separate so that a
record can exist before it is persisted, which is what makes an in-flight task recordable.

**`session-project` is pure.** Its result depends only on the record and the arguments;
calling it twice on the same record yields the same messages. Compaction, recovery and
rewind are three uses of it.

**`session-query` reads stored records, not the live session.** Its unit is many sessions.

### Two kinds of question

A structural query names what it wants: a time range, a kind, a task, a path a tool touched, a
substring in the content. It answers by reading records.

```scheme
(session-query (across (path "/var/lib/eutopia/sessions"))
               (where (kind tool-result)
                      (since 1770000000)
                      (content-matches "k8s manifest")))
;; => ((session "task-7") (entry "e42") …)
```

A semantic query gives text and asks for entries that mean the same thing.

```scheme
(session-query (across (path "/var/lib/eutopia/sessions"))
               (semantic "the deploy failed on the manifest")
               (limit 10))
;; => (((session "task-7") (entry "e42") (score 0.83)) …)
```

**A semantic query has two halves, and only one of them is search.** The text becomes a vector
through `llm`'s embedding call; the vectors are then compared. Embedding costs a request, and
the comparison costs arithmetic.

**An entry's vector names the model that produced it.** Vectors from two models are not
comparable, so an index built with one model is wrong for another. The record keeps the text;
the vector is derived.

### The index is a derived view

**A vector index is built from records, and it can be dropped.** A session whose index is
missing still answers structural queries; rebuilding the index reads the records again.
Losing the index costs time and never history.

**Scoring a few thousand entries needs no index at all.** Comparing a query vector against
ten thousand 768-dimension vectors takes about 0.6 s, which is the same order as the embedding
call that produced the query. Below that size, direct scoring is the simpler and faster answer.

**Above that size, an index backend links a C library; it does not start a service.** The
organisation's Guix channel carries a backend that answers this description: a header-only C++
library, Apache-2.0, whose index files can be read without loading them into memory. A
deployment that needs a different one writes it against the same contract.

**The default backend is `usearch`.** It is HNSW, its index files are memory-mapped, and its
C ABI is stable. A deployment that prefers another library — for its algorithm, its
quantisation, or its licence — substitutes it without changing the query contract.

## Record entries

| Kind | Content |
|:--|:--|
| `task` | A task submitted by the user |
| `input` | A message that joined a running turn (steer) rather than starting one |
| `reply` | A model reply, possibly carrying tool calls |
| `tool-call` | One tool call and its arguments |
| `tool-result` | That call's result or error |
| `todo` | A snapshot of the model's task list, replaced whole by the next one |
| `note` | A system-injected statement (environment facts, reminders) |
| `usage` | What the provider counted for the call it follows: tokens in, tokens out, and the cache read when the provider reported one |
| `conclusion` | The task's final answer |
| `compact` | A compaction: the summary, and the surface positions it replaces |
| `plugin:`* | State a component owns — recorded under its own namespace, never projected |

\* Not a kind of its own: `plugin:` names a namespace of kinds, each written by the component
that owns the state and read back by it alone. See [Entries a component owns](#entries-a-component-owns).

**A `todo` entry carries the whole list, and the newest one is the list.** There is no partial
update to replay: a fold over the snapshots ends at the last one, which is what makes a list
that survives a restart the same list the model last wrote.

**A `usage` entry records a provider's count and is never inferred.** It follows the call it
belongs to, carries `prompt` and `completion` always, and carries `cache-read` only when the
provider reported one — a provider that says nothing about its cache writes no `cache-read`,
because a zero and a silent provider are different facts. The entry is bookkeeping rather than
conversation: like a `note` it is written for the record, and it is not sent to a model as a
message. What a surface shows of it is a fold over every `usage` entry — the totals a reader
cares about are the sums, not any one call's numbers — so a caller reading the record gets the
same totals whether it reads one entry or all of them.

**A `tool-result` entry names the call it answers.** Its content carries the call's identifier,
the tool's name, and the text the surface reported:

```scheme
((id . "call-1") (name . echo) (text . "the tool said hello"))
```

**Without the identifier the result cannot be attached to its request.** A provider that receives
a result with no call to hang it on refuses the conversation, which is why the pair is recorded
rather than the text alone.

Each entry carries an identifier, a time, a kind and its content.

**An entry is never modified once written.** Compaction does not delete entries; it
appends a `compact` entry naming the positions it replaced and what with.

**A compact entry names a range of surface positions as a start and an end.** Both are
inclusive, both count from the beginning of the surface, and the first position is 1.
The summary that takes their place is written as its own entry, so it appears in the
projection where the positions were.

```scheme
(session-entry (kind 'summary) (content "…") (producer 'model))
(session-entry (kind 'compact)
               (content (list (cons 'shadowed (cons 2 17)))))
;; => surface positions 2 through 17 are replaced by the summary entry
```

A position is a count of surface entries, not a record identifier. The record keeps the
entries that the range held; only the surface stops showing them.

## Entries a component owns

**A component whose state belongs to it, not to the session, records it under its own
namespace rather than extending the session's vocabulary.** A background job, a running
subagent and a goal are each owned by the component that runs them; naming them as session
kinds would make the session's vocabulary answer for state it does not hold.

**Such an entry is named `plugin:` followed by slash-separated lowercase segments** — for
example `plugin:jobs/running`, `plugin:subagents/active`, `plugin:goals/round`. The namespace
is closed: a name that does not follow the grammar is refused at write time rather than being
accepted as a kind the projection would then have to guess at.

**An entry under `plugin:` is recorded and not projected.** It is written to the record like
any other entry — it survives a restart, and fork and resume carry it — but the projection
passes over it, so it never reaches the model's surface. A reader that does not recognise the
name keeps the entry and skips it: the record is a log, and a log that a later reader cannot
interpret still holds what was written.

**The component that wrote it is the one that reads it back.** The record keeps the entry; the
component that owns the state interprets its content. Nothing else may, because nothing else
knows what the payload means.

**A component that loses its state does not damage the record.** The entry is the component's
to interpret, and a format migration may drop it: the rest of the log reads the same either
way. What the session owns — its messages, its tool calls, its conclusions — is what the
session's vocabulary names.

## Projection

Deriving "the context the model sees" from the record is a pure function:

```
project(records, options) → messages
```

| Input | Effect |
|:--|:--|
| Record set | Every entry, in time order |
| Model context window | Determines the compaction threshold |
| Current task identifier | Excludes other tasks' entries |

**Projection is pure.** The same records and the same options yield the same messages.
This is what lets compaction, recovery and rewind share one implementation.

**A reply carries the tool calls it requested.** A reply's content holds its text and its
calls, and the projection sends that as one assistant message with each call attached to
it. A `tool-call` entry is the record of a single call, not a message of its own: a
provider that received the call as a separate message would have no assistant turn to
attach it to.

**The projection applies each `compact` entry in the order the entries were written.**
A compact entry's positions refer to the surface as it stood when the entry was written,
so a later compaction sees what an earlier one left. The positions it names are dropped
and the summary takes their place; every other entry keeps the position it had.

Replaying the record reproduces the same messages, which is what makes a compacted
session replayable.

## Compaction

When context exceeds the window, earlier entries are replaced by a summary.

| Item | Rule |
|:--|:--|
| Trigger | The projection exceeds the window threshold |
| Result | A `compact` entry is appended, naming the positions it replaces and the summary |
| Retained | The most recent positions are never compacted |
| Idempotent | The same compaction is not applied twice |

**Compaction changes the projection, not the history.** Compacted records remain; they
stop entering the projection. An operation needing the full history — an audit, a rewind —
reads every record, not the projection.

**The task continues after a compaction.** A compaction is not the end of a task; it
happens mid-task and later rounds continue from the compacted projection.

## State

Session state is a short summary of the projection, for display and for recovery:

| Field | Meaning |
|:--|:--|
| Task count | How many tasks this session has accepted |
| Message count | How many entries the current projection contains |
| Compaction count | How many compactions have occurred |
| Last activity | The time of the most recent entry |

**State is not the truth.** It is a summary of the projection and can be recomputed from
the record at any time.

## Storage

**A record is one S-expression document per task**, at
`<state root>/sessions/<task-id>.scm`. The state root is the deployment's home
([Program](program.md) §Where a deployment's data lives); how the home is named is the
program's business, not this component's.

```scheme
(record
  (schema 1)
  (task "task-7")
  (entries
    (entry (id "e1") (time 1770000000) (kind task) (producer user) (content "…"))
    (entry (id "e2") (time 1770000004) (kind tool-call) (producer model) (content …))))
```

**The document head does not repeat the collection's name.** A head of `entries` with a field
of `(entries …)` makes a one-record document read as a field whose value is a list, so a store
with one record loads as empty.

**Writes append.** An entry is written by appending its text to the file. A task's record grows
to ten megabytes over a long task, and an append costs the same at the end as at the start.

**Recovery reads from the watermark.** The projection keeps how far it has folded; recovery
reads the entries after it and continues the fold. A restart costs the entries written since
the last watermark, not the whole record.

**A resumed task continues the conversation, it does not restart it.** The record is the only
transcript: an agent that starts on a record it did not create reads the task, the replies and
the tool results before it sends its first message to the model. Nothing the conversation needs
lives in the process, so a task interrupted at any point can be picked up by a process that
never saw its beginning — and produces the same next message it would have produced had it
never stopped.

**An interrupted turn is a turn that did not happen.** An entry that was being written when
the process stopped is discarded on load; the record keeps only whole entries. The task then
resumes from the last completed turn, which may repeat a model call — a repeated call is a
cost, and a half-written entry folded into the conversation would be a wrong answer.

## Privacy

**A record holds what a task did**: paths, command lines, file contents a tool read, and the
model's reasoning. Treat it as the task's private history.

**The baseline is file permissions.** The state root is `0700` and every record `0600`, owned
by the account the harness runs as. This is what keeps one user on a host out of another's
sessions, and it costs nothing.

**A record can hold a secret without meaning to.** A tool that reads `.env`, a command line
carrying a token, a credential echoed in an error — all of them land in the record as text.
The rule that follows is the one in [Credentials](credentials.md): a credential reaches a tool
through an explicit environment, and no component writes a resolved value into a record. What
the record holds is what the tool printed, which is why a tool's own output discipline
matters as much as this component's.

**Encryption at the volume covers a stolen disk.** A deployment whose threat is a disk leaving
the building puts the state root on an encrypted volume (LUKS, or the NAS volume the fleet
already encrypts). This costs nothing per write, because the filesystem does the work.

**File-level encryption does not fit a record, and the reason is arithmetic.** An encrypted
file cannot be appended to: a block cipher authenticates the whole stream, so one new entry
means decrypting everything, appending in memory, and writing it all back. On a ten-megabyte
record that is about 0.45 s per entry, against 0.1 ms unencrypted — and two concurrent writers
overwrite each other, because both rewrite the whole file.

| Threat | Answer | Cost |
|:--|:--|:--|
| Another user on the host | `0700` / `0600` | none |
| A disk that leaves the building | Encrypted volume | none at write time |
| A backup that lands somewhere unencrypted | Encrypt the backup | none at write time |
| A reader with root on a running host | Encrypted record | 0.45 s per entry, no concurrent writes |

**A deployment in the last row uses an encrypted persistence backend**, in place of the default
one. The component's contract does not change: it still reads and writes a record, and the
backend decides how those bytes reach the disk.

## Recovery

After a process restart, a session recovers from its on-disk record.

| Situation | Behaviour |
|:--|:--|
| Complete record | Projection yields the same message set as before the restart |
| One incomplete entry (partial write) | That entry is discarded; the rest is projected |
| Record unreadable | The session cannot be recovered; an error is returned and no empty session is created |

**An incomplete entry is discarded rather than failing the whole session.** Writes go
through a temporary file and a rename, so an incomplete entry can only be the last one.

## Relation to observations

The session record and RSI observations are two datasets; neither replaces the other.

| Data | Purpose | Lifetime |
|:--|:--|:--|
| Session record | The full history of one task | As long as the task |
| Observation | Coarse failure signature | Per-hour segments, may be archived |

**An observation references a session; a session does not reference an observation.** An
observation carries a session identifier for later inspection, and a session does not know
which of its failures were recorded as observations.

## The four components

| Component | Owns | Does not own |
|:--|:--|:--|
| `eutopia-session` | The record's structure, and appending to it | Where it is stored |
| `eutopia-session-persistence` | Reading and writing a record durably | What the entries mean |
| `eutopia-session-projection` | Deriving current state by folding the record | Storing anything |
| `eutopia-session-query` | Reading across many sessions: filters, traces, full text | The current session's state |

**Recording and projecting are separate so that a fold can be wrong and be fixed.** A
projection is a pure fold over entries; correcting one is re-running it over the same record,
with no migration of stored data.

**A projection stores nothing.** It keeps a watermark — how far it has folded — and the fold
itself is rerunnable.

**Query reads history, not the current session.** It answers questions across sessions —
which tasks touched a file, what a component's pass rate was last week — and it reads the
persisted record and its projection, not the live one. That is why it is its own component:
its unit is many sessions, while the other three act on one.

## What compaction preserves

**Compaction derives a context from the record; it never edits the record.** A compacted
context is a selection plus a summary, and both are recorded as entries. The record keeps
every message, so an operation that compacted can be revisited with a different selection.

**A summary is an entry like any other.** It has a producer — the model — and is subject to
the same projection as everything else.
