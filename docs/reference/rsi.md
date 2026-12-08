# RSI contract

English | [中文](rsi.zh.md)

Observation, thresholds, requests, ledger: how an instance records its own failures,
decides that one is worth improving, and keeps the conclusion.

## Scope

This document fixes the data shapes and decision rules: observation and ledger
structure, the three gates, the four objectives. It does not define how the judge
scores — that is the [Judge contract](judge.md) — and it does not describe an
implementation.

**The four objectives presuppose a run that has not been placed.** `pass`, `tokens`,
`latency-ms` and `violations` are measured by executing the candidate against the
validation set, and every case starts an agent and calls a model. The judge holds
neither, so the run belongs to a component outside this contract, and the answer it
returns must still reach the judge without the judge gaining a way to reach it. Where
that component sits, and whether a change to a skill can be measured at all by a run
that was designed for code, is settled with the improvement layer rather than here.

## The interface

```scheme
;; eutopia-rsi — observing, gating, and recording
(rsi-observe (signature "tool:terminal") (task task-id) (outcome 'failed))
(rsi-thresholds (count 5) (growth 3) (cooldown-hours 48))
(rsi-gate (observation ...) (thresholds thresholds))   ;; => (passes) | (closed (reason 'growth))

(rsi-request (signature "tool:terminal") (evidence (task ...)))
(rsi-decide (request r) (reviewer 'policy))            ;; => (accepted) | (deferred) | (rejected)

;; the ledger is appended, and read back
(rsi-ledger-append (entry (change ...) (verdict 'adopted) (before ...) (after ...)))
(rsi-history (target "tool:terminal"))                 ;; => ((at ...) (pass ...) ...)
```

**The ledger is read, not only written.** `rsi-history` answers "how good was this artefact at
version 7" — an implementation that only appends has written an archive nobody consults.

**A request names its evidence.** A request whose evidence cannot be re-read is not a request,
it is an assertion.

**Three gates, in order: count, growth, cooldown.** A signature must fail often enough, must be
growing rather than flat, and must not have been addressed recently. Any one closing the gate
ends the decision; the reason names which.

## Observation

One failure is recorded as one observation.

| Field | Required | Meaning |
|:--|:--|:--|
| `id` | Yes | Idempotency key. Re-sending the same record does not double-count |
| `at` | Yes | UTC timestamp |
| `signature` | Yes | Failure signature, below |
| `duration-ms` | No | Wall time the failing attempt consumed |
| `session-ref` | No | Session identifier for later inspection; not the full record |
| `note` | No | Single-line summary, no newline |

### Signature

A signature is a triple:

| Part | Values |
|:--|:--|
| `stage` | `startup` / `planning` / `tool-call` / `verification` / `handoff` / `other` |
| `category` | `timeout` / `permission` / `not-found` / `assertion` / `protocol` / `resource` / `other` |
| `subject` | An identifier, e.g. `tool:terminal` or `skill:docs` |

**A signature must be coarse enough to aggregate and fine enough to separate.** Six
stages by seven categories is forty-two cells; finer hides two causes in one bucket,
coarser makes the count meaningless.

### Segments

Observations are written per hour, each segment capped by a count. A full segment is
closed and a new one opened.

**A segment is not the ledger.** It is a runtime buffer, not the source of truth; the
ledger is. Segments may be compacted, archived or discarded. The ledger may not.

## The three gates

A signature produces a request only when three conditions hold together.

| Gate | Condition | What a refusal means |
|:--|:--|:--|
| Count | Occurrences in the window reach the floor | Sporadic, not worth it |
| Growth | Ratio against the preceding window reaches the floor | **Chronic**, not new |
| Cooldown | The cooldown since the last request for this signature has elapsed | Already being handled |

**The second gate is the core of the design.** A signature never seen before has a
baseline of zero, so its growth ratio is infinite: a new problem outranks an old one.
A failure that always happens is not a regression, and fixing it may be wasted work.

Windows roll: the current window and the baseline window each span one window length.

## Request

A signature crossing the threshold produces a request.

| Field | Meaning |
|:--|:--|
| `id` | Request identifier |
| `agent` | Name of the instance filing it |
| `at` | Time |
| `pattern` | Window statistics for that signature |
| `hypothesis` | Why the sender thinks it happened; **advice, not a patch** |
| `suggestion` | What could change; **advice, not a patch** |
| `evidence` | Session references |

**A request never carries a patch.** It describes a pattern and its evidence; the change
is produced by a party that can verify it.

## Decision

The receiving party answers with a verdict.

| Verdict | Meaning |
|:--|:--|
| `accepted` | Worth changing; enters the improvement flow |
| `deferred` | This instance cannot improve; held for one that can |
| `rejected` | Not worth changing |

**A human verdict outranks policy.** Policy keeps a queue sane; it does not overrule the
operator.

Every verdict carries a machine-readable basis: `actionable` / `below-count` /
`insufficient-growth` / `no-capacity` / `human-choice`.

## Ledger

The ledger is append-only: an entry is never modified once written. A rollback is a new
entry, not a deletion.

| Field group | Contents |
|:--|:--|
| `id`, `at` | Entry identifier and time |
| `trigger` | The signature, its count, the request identifier |
| `change` | Target, kind, summary, the commit carrying the change |
| `evidence` | Validation-set identifier, before and after four objectives, sample count, set type |
| `verdict` | `adopted` / `rejected` / `reverted` |
| `reviewer` | `human` / `policy` |
| `reverted-at` | Rollback time, when there is one |

## The four objectives

A change is judged on four objectives together, all checked, all reported:

| Objective | Meaning | Default limit |
|:--|:--|:--|
| `pass` | Pass rate | Must not fall |
| `tokens` | Consumption | At most +15% |
| `latency-ms` | Latency | At most +20% |
| `violations` | Violation count | Must not rise |

**Every objective is checked before a conclusion, not stopped at the first failure.**
Failing on cost and failing on cost and latency call for different follow-up work.

**Cost objectives are summed, not averaged.** A validation set that trades one for
another has not improved.

## Reading back

The ledger must be readable, or it is an archive nobody consults.

| Query | Answers |
|:--|:--|
| All entries for one target | In time order |
| The score trajectory of one target | "How good was this component at that version" |
| Filter by verdict | Only what was rolled back |

## Who improves

An instance improves only while its role permits it.

| Role | Observes | Files requests | Improves |
|:--|:--|:--|:--|
| Executor | Yes, cheaply | Yes | No |
| Orchestrator | Yes | Yes | Yes |
| Guardian | Yes | Yes | No |

**An executor does not improve, for three reasons.**

Running a validation set is expensive: every case starts an agent and calls a model. An
executor's value is that it is cheap enough to deploy in numbers; loading it with
verification work removes that property.

Deciding whether a pattern is worth fixing needs a view an executor does not have. An
executor sees its own failures; the orchestrator sees several executors failing the same
way, which is what distinguishes a bad tool from a task that was never reasonable.

The ledger has one writer. Executors are distributed, and a ledger every executor may
append to needs concurrency control and conflict resolution in the kernel. Concentrating
improvement in the orchestrator keeps the ledger append-only in fact, not only in intent.

**A role is a field in the policy file, not a property of the installation.** There is no
separate directory whose permissions decide whether an instance may improve. An instance
has one working tree; its role says whether it writes to it.

## Where an improvement goes

An improvement takes effect in the instance that made it, and reaches other deployments
through a release, not through the improvement layer.

```mermaid
flowchart LR
    A["executor<br/>observes"] -->|"request"| B["orchestrator<br/>decides"]
    B -->|"candidate"| C["judge<br/>verdict"]
    C -->|"adopted"| D["ledger"]
    C -->|"adopted"| E["commit in the<br/>component's repository"]
    E --> F["channel pin moves"]
    F -->|"guix pull"| G["every deployment"]
```

**The ledger records why; the channel records which version.** They answer different
questions and neither replaces the other: the ledger says a change was adopted against
this evidence, and the channel says which commit every deployment now runs.

**The improvement layer does not publish.** A candidate that passes judgement becomes a
commit, and promoting that commit is a release step: a fork or a private repository, a
package definition in a channel that depends on the published one, and a pin that moves.
All three are the deployment's own act, performed by whoever operates it.

**Sharing improvements across one operator's deployments therefore needs no mechanism
beyond the two already present**: a Git repository the operator can write, and a channel
that depends on the published channel and overrides only the components it changed. Guix
loads a channel's modules after those of the channels it depends on, so an override
channel's definition of a package is the one that applies.

This arrangement closes the loop without giving the agent publishing rights: moving a channel
pin is a decision about what every deployment runs.

