# Agent

English | [中文](agent.zh.md)

The registry that owns an instance's agents, the loop that drives one, and the two
components that contribute text to a prompt without building it.

`eutopia-agent` is a component. Its shape — the four exports, the service read by key,
state owned by the instance — is the component contract in the core repository, under
Assembly, §What a component is.

## The service

**The component publishes the key `eutopia-agent`.**

| Operation | Answers |
|:--|:--|
| `register` | Adds an agent to this load's registry |
| `lookup` | The agent with a given id, or #f |
| `list` | The ids of every registered agent |
| `remove` | Removes an agent, and reclaims its handle |
| `create` | Creates an agent from a session and a role |

**The registry belongs to the load: two deployments loading this component keep separate agents.**

## Scope

This document fixes the agent layer: what the registry owns, what the loop supplies, and
what a text contributor may and may not do. It does not fix the model's interface, which is
in [Model](model.md), and it does not define the tool call protocol, which belongs to the
component that owns it:
[Tools](https://github.com/Astra-Lab-Group/eutopia-tools/blob/master/docs/reference/registry.md).

## The interface

```scheme
;; eutopia-agent — the registry that owns instances
(agent-register (agent (id 'eunomia) (session session-id) (role 'orchestrator)))
(agent-lookup (id 'eunomia))            ;; => agent | #f
(agent-list)                            ;; => ((id ...) ...)
(agent-remove (id 'eunomia))

;; a creation is a transaction: it either yields a running agent or nothing
(agent-create (session session-id) (config ...))
;; => (created agent) | (failed reason)

;; eutopia-agent-loop — the loop itself
(agent-loop-start agent (task task-id))
(agent-loop-step agent)                 ;; => (continue) | (done conclusion)
(agent-loop-stop agent (reason 'cancelled))

;; the same three, driven to the end
(agent-loop-run agent (task task-id))   ;; => conclusion | (failed reason)

;; eutopia-system-prompt — ordered sections, assembled per call
(system-prompt-section (name 'environment) (position 10) (text "..."))
(system-prompt-assemble (agent eunomia) (task task-id))   ;; => string

;; eutopia-agent-instructions — text contributed, never assembled
(agent-instructions-load (workspace "/workspace/project")) ;; => (instruction ...)
(agent-instructions-contribute agent instructions)
```

**The registry does not drive.** `agent-create` yields an agent; `agent-loop-start` drives it.
An instance may hold several agents, which is why the registry keys by identity rather than
being a single slot.

**A creation is a transaction.** `agent-create` either returns a running agent or reports why
it produced none; it never returns a half-constructed one.

**The two text contributors contribute; the assembler assembles.** `system-prompt-assemble` is
the only operation that builds a prompt. `agent-instructions` and `eutopia-norma` add text to
the context and stop there.

## The registry and the loop

| Component | Owns |
|:--|:--|
| `eutopia-agent` | Creation and resumption as transactions, the initiator scope, reclaim on dispose |
| `eutopia-agent-loop` | The factory that creates an agent, and the loop that drives it |

**An instance may have more than one agent.** The registry addresses them by identity and
creates or resumes each as a transaction: a creation that fails part way leaves nothing
registered, and a resumption either opens the session for write and publishes the agent or
reports why it did not.

**The registry does not know how to run an agent.** It holds the factory it was given. The
loop registers that factory, and creating an agent when none is registered is an error —
`no agent factory registered` — rather than an agent that does nothing.

**The split exists because driving is one implementation of several.** A loop that reacts to
the model, a one-shot caller, an agent owned by an external process: the registry is what they
share.

## What a creation transaction covers

```mermaid
sequenceDiagram
    participant C as caller
    participant R as agent registry
    participant F as factory (loop)
    participant S as session persistence
    C->>R: create(id, options)
    R->>S: acquire the session for write
    S-->>R: handle
    R->>F: build the agent under this identity
    F-->>R: agent
    R->>R: register, then announce
    R-->>C: handle (the only holder that can reclaim it)
```

**Acquiring the session comes before building the agent.** An agent without a session has
nowhere to record what it does, so the acquisition is the first step and its failure ends
the transaction.

**Announcement comes after registration, and queued work starts after announcement.** A
listener that reacts to a new agent sees a registry that already contains it.

**The handle is the only way to reclaim.** A bare lookup returns the agent; the handle is
returned to whoever created it. Reclaiming stops the loop, drains it, unregisters the agent,
removes the session and unwinds the scope — in that order, so that a failure part way does
not leave a registered agent with no session.

## The loop

```
prompt  →  model  →  tool calls?  →  execute  →  prompt
                └─ no tool calls ─→  done
```

**The loop does not decide when to stop.** It stops when the model requests no further tool,
or when the task is cancelled. There is no step budget, no goal detector, and no notion of
having done enough.

**`agent-loop-run` drives the loop to its conclusion.** It starts the task and steps until a
step reports `done`, then returns what that step carried — the conclusion, or the failure. It
introduces no end condition the loop did not have: the model's own answer still ends it, and
a step budget does not appear because a caller asked for one call instead of many.

**The loop interprets tool calls; the model layer does not.** The model returns content
blocks, one kind of which is a tool call. Filtering them out, executing them and returning
their results is the loop's work, which is why changing a provider changes no tool.

**The loop reaches neither half directly.** A provider arrives as a procedure and tools
arrive as three procedures behind one object — admit, describe, run. This is what lets the
loop live in a repository that owns neither, and it is why a deployment can replace the
registry or the model without touching the loop:

```scheme
(agent-loop-configure! (list 'provider provider)
                       (list 'tools (tools-of admit schemas run))
                       (list 'window 1048576))

;; tools-of takes three procedures and no shared data structure
(admit   agent signal)      ;; => the declarations this step may use
(schemas admitted)          ;; => what the model is offered
(run     calls record)      ;; => the settled calls, in order
```

**`admit` is given the run's cancellation signal.** `registry.md` requires a condition to observe
it, so a cancelled preparation does not wait on work nobody will read; the loop is what knows a
run was cancelled, so the loop is what passes it. The signal is a thunk answering `#t` once
cancellation has been asked for. A deployment with no cancellation passes `#f`, and a condition
treats that as "not cancelled" rather than as an error.

### The window

**The deployment states the window once, in this configuration.** The loop hands it to the
model layer and reads it back from there rather than keeping a copy: one statement, one
default, one value in flight. The meter receives it as an argument and has no default of
its own.

### Where the provider comes from

**The loop is given the model layer's provider, not a provider of its own.** A deployment that
loads both asks the model service for the procedure it built:

```scheme
;; what an assembled instance does, once both components are active
(agent-loop-configure!
  (list 'provider ((service-ref (ctx-ref root 'eutopia-llm) 'provider)))
  (list 'window   ((service-ref (ctx-ref root 'eutopia-llm) 'window))))
```

**It is `provider`, not `call`.** `call` takes the layer's fields and dispatches; a loop needs a
procedure of one request. Handing it `call` puts the layer in the middle twice, and the request
arrives at the provider wrapped one level deeper than it expects — which loses the messages and
is reported by the endpoint as an empty conversation.

**This is the one wire the composition has to make.** The model layer publishes a call and
knows nothing of a loop; the loop needs a call and knows nothing of a provider. Connecting them
is the composition's work, and it is why a document listing one without the other assembles
components that cannot complete a task.

```scheme
(agent-loop-configure! (list 'window 1048576))
;; => the model layer resolves it; the loop reads (llm-window) when it measures
```

**The window the loop measures against is the model layer's answer.** A configured value
wins; when the configuration carries none, the model layer's own default applies, and no
other component holds one.

### Compaction

**The loop decides when to compact and which range to replace.** It reads the meter, applies
Session's retention rule, and hands `eutopia-compaction` a range it has already chosen.
Compaction executes the replacement; it does not choose it.

Three numbers come from the instance's `policy`, not from any component's `config`:

| Field | The loop's use |
|:--|:--|
| `threshold` | Compacts when the meter's fraction of the window reaches it |
| `retain` | Keeps this much of the newest surface verbatim; the rest is the range |
| `target` | Passed to `eutopia-compaction` as the summary's budget |

```scheme
(policy (threshold 0.8)
        (retain 0.16)
        (target 20000))
```

**`retain` is less than `threshold`.** A deployment that retained more than it compacts at
would free nothing, so the pair is checked when the policy is read.

**The range is every position the retention rule does not keep.** The rule is Session's: the
most recent positions are never compacted. The loop walks the surface from the newest
position, adding the meter's cost for each, and stops when the total reaches `retain`'s share
of the window. What remains is the range it hands over.

**Compaction runs before the next model call.** The meter reports the fraction; at
`threshold` the loop compacts and then calls the model with the smaller surface.

**A deployment that omits `policy` gets `threshold` 0.8, `retain` 0.16 and `target` 20000.**
The loop applies them when the policy carries no value for a field, and no other site
supplies a number for one.

### When the provider refuses for length

**A `context-too-long` failure does not end a run.** The model layer reports it as a kind;
the loop compacts the range it would have compacted anyway, records the trigger as
`overflow`, and calls again.

**The loop recovers once.** A run that exceeds the window a second time reports
`(failed context-too-long)`.

**The second call is a new call, not a repeated one.** It carries a smaller surface, which
is what distinguishes it from the model layer's own retry — that one never repeats a call
that produced output.

**A run with no model is a failure, not a finished task.** A loop that reported `done` with
nothing behind it would be indistinguishable from a task that concluded, so a missing
provider reports `(failed no-provider)` and a provider failure reports its own kind from the
closed set.

### What the record holds

| Entry | Written when |
|:--|:--|
| `task` | The run starts, before the first model call |
| `reply` | The model answers, carrying its text and the calls it requested |
| `tool-call` | Each call the reply requested, before it runs |
| `tool-result` | Each call settles, whether it ran, was refused or failed |
| `conclusion` | The model asks for no further tool |

**The record is the only transcript.** Every turn is read back from it, so a run that was
restarted reads the same conversation a run that never stopped reads. Nothing about the
conversation is kept in the loop.

**A refusal is written like any other result.** The model must see that a call did not run,
or it will ask again; a record that kept only successful results would turn a wrong tool name
into an invisible loop.

## Contributing text

Two components put text into a context and stop there:

| Component | Contributes |
|:--|:--|
| `eutopia-agent-instructions` | Working agreements found in project files |
| `eutopia-norma` | Principles, delivered in layers |

**Contributing text is not assembling a prompt.** Neither component builds the prompt, knows
what else is in it, or knows where in it the text lands. They add to the context; the
assembler reads from it.

**Instructions enter before the first request, and are refreshed when the files change.** A
working agreement discovered partway through a task applies to the next request, not
retroactively to the current one.

**`eutopia-norma` is the tool; what it delivers is a body of working principles.** The
name is the component's, not the content's — a principle is what reaches the context, and
norma is what puts it there.

**Its scope model is the one astra-norma already defines**, so a principle written for one
harness is a principle the other can deliver: a single root, path-shaped nodes, a rule
injected when its scope is one of the active scopes or an ancestor of one, and the root
always active so an empty active set yields everything beneath it.

**Active scopes come from a declaration, not from observation.** Whether an agent is
working on one repository or on a bare question cannot be derived from the working
directory — the process directory survives across tasks and is often unrelated to the
current one — nor from the files it read or wrote, nor from the shape of its tool calls.
Each signal was measured against real session records and each fails. The one place that
knowledge exists is the model's own understanding of what it is doing, so the protocol
asks it to state that understanding in a form the assembler can read:

```text
[norma-scope: all/dev/lang/rust]
[norma-scope: all/dev/lang/rust, all/dev/git]
```

**Norma never guesses.** It reads a declaration, validates it against the vocabulary, and
records it. Where no declaration is known, the vocabulary tree is injected instead — small
by construction, a scope path per line — and it disappears from injection once a
declaration exists.

**A declaration is accepted whole or refused whole.** A partial acceptance looks like
success to the model, and the rules it silently lost are the ones nobody notices missing.
A later declaration replaces the earlier one rather than merging with it: the model
restating its scopes is usually correcting itself, and a merge would leave the old value
behind with no way to remove it.

**Norma delivers those principles in layers rather than as one document.** A layer exists so
that a principle can be replaced without restating the ones it depends on — the same reason
a component is a component.

**Where a principle belongs is a question norma answers by layer, not by topic.** A layer is
a unit of replacement: change one and the others are untouched. A document that mixes two
subjects cannot be replaced without deciding what to keep, which is why norma does not
deliver one.

**A principle is not a step, and neither is a fact.** Three kinds of text reach an agent,
and each is read by a different mechanism:

| Kind | Content | When it is needed | Mechanism |
|:--|:--|:--|:--|
| A principle | What must be followed | Always, within its scope | Delivered in layers by `eutopia-norma` |
| A procedure | How to do something | Once the task is known | Loaded on demand as a skill |
| A fact | What is true | When something prompts a lookup | Retrieved, not resident |

**Putting a fact in the principle layer costs every turn's context and gains no
retrieval. Putting a principle in the knowledge layer turns it into a suggestion, because
retrieval is not guaranteed to happen.** The split runs where the reading mechanism
changes, not where the subject matter changes.

How to do something is a skill, and skills follow the community's own format rather than
norma's. What to hold to while doing it is a principle, and that is what norma delivers.
The two meet in the context and neither is assembled into the prompt by the other.

**Neither component has a say in whether its text survives compaction.** Both are inputs to
the context; what the context keeps when compacted is decided by [Session](session.md).

## The prompt assembler

`eutopia-system-prompt` assembles, and it is the only component that does:

| Input | Where it comes from |
|:--|:--|
| Ordered sections | Registered by components, in a declared order |
| Tool schemas | Derived from the tools the instance loaded |
| Variables | Supplied per request |
| Dynamic context | Read from the context at request time |

**The assembler has no fixed template.** A section is registered with an order and a scope;
the prompt is their arrangement plus whatever the model needs to know about the environment.

## What the agent layer guarantees

| Guarantee | Consequence |
|:--|:--|
| A failed creation registers nothing | There is no half-created agent to reclaim |
| Reclaim is available only through the handle | A bystander cannot tear down an agent it did not create |
| The loop stops only on the model or on cancellation | A task runs until it is finished, not until it is judged long |
| Text contributors do not assemble | Adding a source of text never requires editing the assembler |

## The run's event sink

**The loop reads the sink a run binds; it does not register one.** A deployment that wants to show
text as it arrives binds an event sink for the run, and the loop hands it what the format produced.
The loop keeps no handler of its own: given no sink it produces the reply and nothing else, which
is what makes a program that answers once and stops the ordinary case.

**The binding is per run, not per module.** Two runs in one process each see their own sink, and a
run that fails cannot leave one behind for the next. A module-level sink would make the second run
write where the first one's caller is reading.

**A sink receives an event, not a message.** What arrives is a piece of text as the model produced
it. Assembling those pieces into the reply is the format's work, so a sink that concatenates them
is rebuilding what it is handed again at the end of the turn.
