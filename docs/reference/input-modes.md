# Input modes

English | [中文](input-modes.zh.md)

How a message is treated according to whether a turn is running: what the writer may choose,
what the loop does with each choice, and what the record keeps.

## Scope

This document fixes the three modes a message may carry, the conditions under which each is
available, and the inbox that holds them. It does not fix who may send — that is
[ownership](session.md), which answers a different question — and it does not fix how a model
consumes the message once it is on the surface.

`agent-loop` is the component whose behaviour this describes; the inbox lives in it.

## Whether a turn is running decides what is available

**The modes exist only while a turn is running.** `steer` and `interrupt` both presuppose a
turn to steer and a turn to interrupt; `queue` presupposes a turn to follow. With no turn
running there is nothing to steer, nothing to interrupt and nothing to follow, so **no mode is
available at all** and a message is sent the ordinary way: it starts a turn of its own.

**With a turn running, three behaviours are available.** What a writer picks depends on which
of the three they want:

| Mode | What the loop does with it |
|:--|:--|
| `steer` | Sent after the current step ends, guiding the step that follows |
| `interrupt` | Stops the running turn at once, then the message is sent |
| `queue` | Sent after the current turn ends, then after the next, and so on until all are sent |

**The mode is chosen at send time, and it is chosen for the state the writer is in.** A
surface offers `steer`, `interrupt` and `queue` only while a turn runs; when no turn runs it
offers a plain send. A surface that offers a mode the state does not support is offering a
message the loop will refuse.

**A mode the loop does not know is refused, not silently queued.** A caller that names a mode
this loop does not implement gets an error, because a message that was meant to steer the
running turn and instead waited for a later one has been delivered to the wrong turn.

## The three behaviours, in order

**`steer` is sent after the current step ends.** The loop takes it at the next step boundary
and writes it as an `input` entry, so the projection hands it to the model: a message that was
not written down would be one the next call cannot see.

**`interrupt` stops the running turn at once.** The interrupt itself is not a message: it does
not queue, and stopping cancels the turn rather than emptying the queue — what was queued
before is still queued. The interrupting message is carried as the message that follows the
stop: it waits in the inbox, and the turn that was stopped sends it when it reports `done`; a
turn that had already ended leaves it for the next start.

**`queue` is sent after the current turn ends, then after each turn that follows.** The loop
takes one queued message when a turn reports `done`, starts a turn for it, and keeps walking —
so three messages queued while a turn ran become three turns in order, not one.

## The inbox

**An inbox belongs to the agent, not to one run.** It holds messages in arrival order, and a
message that was not taken by the turn it was submitted for is still there when the next turn
starts. Each entry is a mode paired with its text.

**A message left in the inbox when the run ends is sent when the run is next started.** The
loop does not discard it and does not hold it for some later, unrelated turn: a `steer` that
missed its step boundary and a `queue` that missed its turn are both still owed their send, and
the next start pays that debt in arrival order before anything new. What was meant to guide a
turn still guides a turn — the earliest one available after the miss.

**The inbox is drained in arrival order, one message at a time.** A `steer` is taken at the
next step boundary, a `queue` at the next turn end, and each one taken may start a turn of its
own. A writer who left four messages and then started nothing gets four turns, in the order the
messages arrived.

## What the surface shows

**The queue is the loop's state, and it is not a protocol field.** A surface that wants to show
what is waiting asks for it; a surface that cannot asks for it to be added. Nothing here
invents a count: an inbox that holds three messages is three, and an inbox that holds none
holds none.

**A message in the inbox is not yet on the surface.** A `steer` is recorded when the loop takes
it, not when it is submitted, so a message waiting in the inbox is waiting — it has not reached
the model, and the record says so by not having it.
