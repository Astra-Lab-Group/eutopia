# RSI contract

English | [中文](rsi.zh.md)

Observation, thresholds, requests, ledger: how an instance records its own failures,
decides that one is worth improving, and keeps the conclusion.

## Scope

This document fixes the data shapes and decision rules: observation and ledger
structure, the three gates, the four objectives. It does not define how the judge
scores — that is the [Judge contract](judge.md) — and it does not describe an
implementation.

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

## What this document does not decide

- How the judge computes the four objectives: in the [Judge contract](judge.md).
- The content of a validation set: each project declares its own; this document fixes
  only that it is hashed at proposal time.
- The observation segment format: belongs to the session component.
