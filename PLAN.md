# Plan

English | [中文](PLAN.zh.md)

Implementation order, and the condition under which each milestone **stops**.
A milestone without a brake condition is a roadmap that can never declare
failure.

## Rules

1. **Design before code.** A milestone that would add source begins only after
   its design document is reviewed.
2. **Every milestone names its brake.** If the brake condition is met, the
   milestone is closed as failed, not extended.
3. **One change, one reviewed commit.** A change that touches both behaviour
   and the check that judges it is split into two.

## M0 — The documents

**Deliverable.** This repository: `README`, `PLAN`, `docs/architecture`,
`docs/distribution`, `docs/developing`, `docs/thesis`, `docs/naming`,
`docs/terminology`, each with a Chinese pair and a pairing record; the pairing
check runs and can fail.

**Brake.** If the thesis cannot be reviewed and agreed as written — that is, if
a claim needs a mechanism the design does not have — stop and rewrite the
thesis. Do not start M1 on an unreviewed thesis.

## M1 — The kernel

**Deliverable.** Component context, declared dependencies, revertible effects
with a disposer stack, dispatch, and a loader that reads a policy file. No
tools, no model calls, no protocols. A test that mounts a component, registers
an effect, unmounts it, and proves the effect's inverse ran.

**Brake.** If the effect model requires a construct that Guile's
`dynamic-wind` and an explicit disposer stack cannot express without a
thread-per-component or a second scheduler, stop and report. That result
invalidates claim 1 and 3 of the thesis, and is worth more than the kernel.

## M2 — The judge boundary

**Deliverable.** The judge is a separate process with its own pinned source and
its own credential scope. A test that attempts every path from the improving
process to the judge — load path, environment, writable copy, credential — and
proves each one is absent.

**Brake.** If any single path cannot be closed, the project stops here. Claim 4
is the reason the project exists; a version of it that cannot be closed is a
different project and should be described as one.

## M3 — The protocol door

**Deliverable.** An ACP server over stdio: a client can open a session, send a
prompt, receive a streamed reply, and close. Nothing else.

**Brake.** If the ACP surface requires a capability the kernel does not have,
record the missing capability and stop; do not add a compatibility shim to the
harness to satisfy the protocol.

## M4 — Tools and isolation

**Deliverable.** Shell, file and search tools executed through spawned
processes under a host-enforced policy. No evaluation of untrusted code inside
the harness image, at any point.

**Brake.** If a tool cannot be confined at the process boundary and would need
an in-language filter to be safe, it is not shipped.

## Deferred, with the condition that reopens each

| Deferred | Reopens when |
|:--|:--|
| The RSI loop itself (observation, threshold, proposal, verification) | M2 is verified and a real ledger has been written by hand at least once |
| A Windows host | Guile publishes a native build that passes the harness's concurrency and subprocess tests; the platform layer is then reopened as a design question, never extended by conditional compilation |
| macOS support | process and pseudo-terminal behaviour is verified on a real host |
| A documentation theme | content of M0–M3 is stable and reviewed |
| A second implementation (another Scheme host) | an external consumer of `spec/` exists, or the kernel needs a release cadence of its own |

## Open questions

Recorded here rather than in a design document, because they are cheap and
unsettled:

- Whether the loader resolves a plugin `name` through a channel store path only,
  or also accepts a directory during development without violating the
  single-source rule.
- Whether observation segments are written per component or per instance.
- The exact form of the policy file's role section, given that a missing role
  must be a startup failure.
