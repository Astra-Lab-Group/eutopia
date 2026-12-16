# Working agreement

Read this before changing anything in this repository. It states what must
stay true, not how to do a task.

## What this repository is

The harness core: the components that turn an instance document into a running harness, and the
program that starts it. The documents are the contract and the source implements it; where the
two disagree the document is right and the source is the bug.

A change that adds source before its contract document states the rule is rejected. A change
that edits a contract to match what the source already does is the same error in the other
direction.

## Hard rules

1. **`docs/explanation/design-rationale.md` sets the judge.** It is reviewed before any other
   document is changed. A change that would contradict a claim there requires
   editing the claim in the same change, with the refutation condition updated.
2. **Every document is bilingual, with a pairing record.** `foo.md`,
   `foo.zh.md`, `foo.i18n.yaml`. After editing either side:
   `python3 scripts/verify-pairing.py --write`, then run the check and confirm
   it reports `OK`.
3. **Isolation lives in the operating system.** No design, and no code, may put
   a security boundary behind an in-language predicate. See
   `docs/explanation/architecture.md` §Boundaries.
4. **One distribution path.** A module arrives from a pinned channel commit or
   from a Guix override evaluation. A second acquisition mechanism is refused.
5. **No claim without a refutation condition.** If a sentence states that the
   project is better at something, the sentence next to it states what would
   show it is not.
6. **No private topology in committed content.** No internal hostnames, no
   fleet domains, no credential paths. The repository becomes public by flipping
   visibility, not by rewriting.

## Document rules

- Type first: reference states *what*, explanation states *why*, how-to states
  *steps*. Never narrate a decision inside a reference document.
- Each document has a scope section stating what it fixes and at what
  granularity. State scope by granularity, never as "undecided".
- Links, never copies. Two copies of one rule is a sync bug waiting.
- Mermaid for diagrams, never ASCII art. Tables beat diagrams when the content
  enumerable.

## Commits

- Signed (`commit.gpgsign` is set repository-locally; the identity is recorded
  in `AGENTS.local.md`).
- One subject per commit. A change that touches a rule and the check that
  enforces it is two commits.
- The message states what became true, not what was edited.

## Releases

- The product version (`%eutopia-release` in the channel) is this repository's version. No
  component carries it: a component's version is its own, and the release's bundle pins the
  component versions it uses. A mismatch between the two is an error the assembly raises.
- A component is tagged with its own version, at the commit the channel pins for it. A pinned
  final version that was never tagged may be back-tagged; a version whose content has since
  moved may not be invented after the fact. The name is derived, not chosen: drop `eutopia-`
  from the component's name and append `-v` with its version — the same prefix rule that turns
  `eutopia-llm` into the module `(eutopia llm)`. A row can then ask for `llm-v0.2.0` and a
  reader reaches a commit from that string without a lookup table.
- The channel's build records, with each package, the commit it was built from and each
  component's tag as an evidence module `(eutopia evidence <component>)`. Composition checks a
  tag or commit row against it; a checkout is not a build and carries no evidence, so such a
  row against one is refused before anything starts.
- Releases are written for the product, because that is what a person installs and reads.
  Components get tags, not releases: their readers are other components. **The channel
  carries no release**: it is a channel, consumed by `guix pull` from its `master`, and a
  release page there would tie a channel of many projects to one of them. A repository that
  is not part of this project's release decides for itself.
- **A component's version moves with the change it carries.** A new capability is a minor
  version, a fix inside the same component set is a patch, and a component that has not
  reached its next complete form stays at its version. The release's bundle names the
  versions it uses; a component version never matches the release number.
- Acceptance runs before any of it: the packaged deliverable, and the end-to-end checks in
  `e2e-untracked/`. A tag on an unverified tree is a claim nobody checked.

## What not to do

- Do not add `src/` before M1 is approved in `PLAN.md`.
- Do not add a second resolver, a directory scan, or an installable package to
  make development faster. Use the Guix override.
- Do not use the size of a composition kernel as an argument for feasibility.
  It is recorded in `docs/explanation/design-rationale.md` as a reason a project of this kind
  fails.
