# Session

English | [中文](session.zh.md)

How a task's entire behaviour is recorded, how the record is projected, and how context
is compacted when it exceeds the window.

## Scope

This document fixes the record-and-projection level: the structure of a session record,
how state derives from it, and the semantics of compaction. It does not fix the byte
format of storage, and it does not describe how a model consumes messages.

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

## Record entries

| Kind | Content |
|:--|:--|
| `task` | A task submitted by the user |
| `reply` | A model reply, possibly carrying tool calls |
| `tool-call` | One tool call and its arguments |
| `tool-result` | That call's result or error |
| `note` | A system-injected statement (environment facts, reminders) |
| `conclusion` | The task's final answer |
| `compact` | A compaction: the summary, and the record range it covers |

Each entry carries an identifier, a time, a kind and its content.

**An entry is never modified once written.** Compaction does not delete entries; it
appends a `compact` entry naming the range it replaced and what with.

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

## Compaction

When context exceeds the window, earlier records are replaced by a summary.

| Item | Rule |
|:--|:--|
| Trigger | The projection exceeds the window threshold |
| Result | A `compact` entry is appended, naming the replaced range and the summary |
| Retained | The most recent range is never compacted |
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
