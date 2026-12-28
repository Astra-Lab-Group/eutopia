# eutopia

## Scope

What this repository holds and where a reader starts. It fixes the shape of the front page
and names the entry points; it does not state any component's contract — each component's
contract is its own document under [Reference](reference/assembly.md) — and it does not
describe a deployment, which is [distribution](explanation/distribution.md).

The harness itself: the kernel every other part of Eutopia is assembled on, and the
components that run a session — an agent and the loop that drives it, the prompt it is
given, the model it calls, and the record each turn is written into.

**Start with the architecture.** [Architecture](explanation/architecture.md) says which
components exist, what each one owns and where one stops; nothing in this repository is
written without it.

- [Reference](reference/assembly.md) — the contract of a component: what it guarantees, and
  what it refuses. [Program](reference/program.md) and [session](reference/session.md) are
  where a reader usually starts.
- [Explanation](explanation/architecture.md) — why the design is the way it is, from
  [naming](explanation/naming.md) to [distribution](explanation/distribution.md).
- [How-to](howto/installing.md) — installing, developing and operating a deployment.
- [Appendix](appendix/terminology.md) — the words this project uses, and what it refuses to
  call them.

**This repository is the product.** `eutopia-core` is the library its components are built
from, and `eutopia-cli` is what runs; the channel that installs either is described in
[distribution](explanation/distribution.md).
