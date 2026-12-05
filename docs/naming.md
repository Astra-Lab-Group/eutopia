# Naming

English | [中文](naming.zh.md)

Why *Eutopia*, and what the name obliges. The claims the name serves are in
[Design rationale](design-rationale.md); this document is about the word.

## Scope

The name of the project, the names it rejected, and the obligation each
candidate would have carried. Component names are governed by
[Architecture](architecture.md) and are not discussed here.

## The two halves of utopia

Thomas More coined *Utopia* in 1516 as a pun that has never fully come apart:

| Half | Greek | Means | What it gives a project |
|:--|:--|:--|:--|
| `ou-topos` | οὐ + τόπος | no place | an excuse: this was never going to exist |
| `eu-topos` | εὐ + τόπος | good place | a promise: this should be better, and can be shown to be |

**Only the second half can be falsified.** A project that names itself after "no
such place" has pre-explained its own failure; a project that names itself after
"a better place" owes evidence. Eutopia takes the second half deliberately, and
leaves the first half visible in the README as a subtitle so that the tension is
never hidden.

## The name it carries underneath

`Eutopia` states the obligation. The subtitle states the humility:

> *an eidolon of Astra Harness — a kallipolis that knows it is ou-topos*

`εἴδωλον` is a shade, a phantom, the image of a thing rather than the thing.
Applied to this project it is a warning, not a boast: everything here is a
second-hand form of something that already works. The word is deliberately kept
**out of the repository name, package prefix and skill name**, because a name
that apologises daily eventually licenses itself to stop trying.

## What was rejected, and why

| Candidate | Meaning | Why not |
|:--|:--|:--|
| Arkhē (ἀρχή) | first principle; also rule | the self-description of both the Hurd and Plan 9. It draws no line between a first-principles project that ships and one that does not. |
| Eidolon (εἴδωλον) | image, phantom | the semantic fit is exact and the risk is real: a permanent, always-on excuse. Kept as a subtitle instead. |
| Basanos (βάσανος) | touchstone | names verification, which is the right subject — but it names the *method*, not the *ambition*, and the ambition is what this project is being built for. |
| Kallipolis (καλλίπολις) | the beautiful city | the sharpest allusion available, and the most dangerous: Plato's city is authoritarian, and its guardians forbid changing the founding law. Used as a section title below, not as a name. |
| Politeia (πολιτεία) | constitution, citizenship | accurate and unobjectionable; it names the artifact without naming the wager. |
| Atlantis (Ἀτλαντίς) | the ideal city that sank | self-mockery at a level that reads as a prophecy. |
| Elenchus (ἔλεγχος) | Socratic refutation | names the verification method precisely, and nothing else about the project. |

The recurring reason is the same in every row: a name that describes **what the
project is** was available in every case; a name that describes **what the
project owes** was not.

## Kallipolis, and why the guardians' law cannot be edited

Plato's *Republic* builds an ideal city whose guardians are forbidden to change
the founding law. The analogy is exact and it is uncomfortable, so it is worth
stating precisely what is taken from it and what is not.

**Taken:** a system that can rewrite the rule that judges it has no rule. The
founding law is not the one the guardians enforce; it is the one that defines
what enforcing means. Eutopia's fourth claim — the judge is unreachable, not
merely protected — is that law.

**Not taken:** the rest of the city. Plato's kallipolis is hierarchical,
deceives its own inhabitants for their good, and assigns station at birth.
None of that is a model for an agent harness, and the allusion is not a
recommendation of it.

The narrower point stands on its own: **a constitution that its own officers may
amend is not a constitution.** The name is used once, as a section title, and
then dropped.

## What the name obliges

1. **A claim without a refutation condition is not made here.** The `eu-` half
   promises an improvement; an improvement has a test.
2. **The apology stays at subtitle level.** If the project starts explaining
   itself as "only an experiment", the name has been lost.
3. **The repository is called `eutopia`, not `eutopia-scheme`,
   `astra-eutopia` or `eutopia-harness`.** A qualifier in the name would tie it
   to the thing it is being measured against.

## Components and repositories

**A component name and a repository name are both `eutopia-<word>`, and they are not the
same namespace.** A component is what an instance document names; a repository is where
source lives. Three repositories are named for a group rather than for one of their
components:

| Repository | Holds |
|:--|:--|
| `eutopia-protocol` | `eutopia-protocol-host`, `eutopia-protocol-acp`, `eutopia-protocol-a2a`, `eutopia-acp-app` |
| `eutopia-extensions` | `eutopia-ptc`, `eutopia-workflow`, `eutopia-mcp`, `eutopia-lsp`, `eutopia-schedule`, `eutopia-command`, `eutopia-telemetry`, `eutopia-norma` |
| `eutopia-execution` | `eutopia-subprocess`, `eutopia-sandbox`, `eutopia-permission`, `eutopia-credentials`, `eutopia-approval` |

**A repository that holds one component takes that component's name.** A repository that
holds several takes a plural or a group word, so that no component is ever mistaken for
the repository it lives in: `eutopia-extensions` is a repository and `eutopia-mcp` is a
component, and writing the first where the second is meant is a visible error rather than
a silent one.

**A component name is never shortened to fit a repository.** `eutopia-tool-terminal` stays
what it is inside `eutopia-tools`; the package name is the identity an instance document
writes.
