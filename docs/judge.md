# Judge

English | [中文](judge.zh.md)

The process that decides whether a change really is a change: how it is started, what
it accepts, what it returns, and why the proposer cannot reach it.

## Scope

This document fixes the judge process's interface and boundary. It does not define how
the four objectives are computed — that is the judge's implementation — and it does not
restate the ledger rules in the [RSI contract](rsi.md).

## Why it is a process

**The judge is not in the harness's address space.**

A rule the proposer promises to respect is not a boundary; a check the proposer can edit
is not a boundary either. The boundary that holds against an agent genuinely trying to
improve itself is one the proposer cannot reach.

The judge is therefore a separate process with four properties:

| Property | Meaning |
|:--|:--|
| Own source | Its code is not on a path the harness can load |
| Own credentials | The credentials it holds at run time differ from the harness's |
| Own namespace | It does not appear in the harness's process list and shares no file descriptors |
| One-way channel | The harness can send observations and read nothing back |

## Isolation

The judge runs in a constrained process:

| Constraint | Value |
|:--|:--|
| Filesystem | Only its own source and a read-only validation set |
| Network | None |
| Process | Separate namespace |
| Input | Standard input |
| Output | Standard output |

**The harness has no write permission on the judge's source directory.** The judge's
source is installed by the deployer and the harness runs as a different user.

**A writable copy breaks the boundary equally.** If the harness can write a copy of the
judge's source and execute that, the boundary is gone even while the original directory
stays read-only.

## Interface

The judge reads one request from standard input and writes one answer to standard
output.

```scheme
;; Request
(evaluate
  (candidate <S-expression>)
  (family (pinned (sha256 "…") <validation set>))
  (before (pass 0.80) (tokens 12000) (latency-ms 4500) (violations 0))
  (after  (pass 0.90) (tokens 13500) (latency-ms 4400) (violations 0)))

;; Answer: adopted
(verdict adopted)

;; Answer: rejected
(verdict rejected
  (breaches ((tokens 13500 12000 0.15))))
```

**A candidate is an S-expression tree, not a string.** An interface that can only carry
text leaves the judge unable to check the candidate's structure, only its bytes.

## Pinning the validation set

The request carries the validation set together with a hash.

| Field | Meaning |
|:--|:--|
| `sha256` | Digest of the validation-set document at proposal time |
| Validation set | The document itself |

**The judge checks the hash against the set it holds.** A mismatch is refused as
`family-modified`.

**The validation set is frozen at proposal time.** An improver cannot change the judge's
scoring logic; changing what counts as passing has the same effect, so that definition is
pinned too.

## Answers

| Answer | What follows |
|:--|:--|
| `adopted` | The change is adopted and recorded in the ledger |
| `rejected` | The change is refused, with every breach listed |
| Input cannot be parsed | The judge exits without an answer |

**Exiting is an answer.** An unparseable request does not default to adoption; the
harness sees a non-zero exit, records the request as failed, and keeps the observation.

## One judgement end to end

```mermaid
sequenceDiagram
    participant R as eutopia-rsi
    participant J as Judge process
    participant L as Ledger

    R->>R: Candidate produced, validation set pinned
    R->>J: evaluate request (stdin)
    J->>J: Check the validation-set hash
    alt Hash mismatch
        J-->>R: rejected (family-modified)
    else Hash matches
        J->>J: Compute the four objectives
        J-->>R: adopted, or rejected with breaches
    end
    R->>L: Append one entry per the answer
```

The harness side writes the ledger and nothing else. What the judge returns is what the
ledger records.

## What this document does not decide

- How the four objectives are computed and where their thresholds come from: in the
  [RSI contract](rsi.md).
- How the judge is deployed — which user, which machine: a deployment concern.
- The candidate's representation: produced by the improvement layer; this document
  requires only that it is an S-expression tree.
