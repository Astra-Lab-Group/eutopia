#!/usr/bin/env python3
"""Check the documents against the rules the project states about them.

These are contract tests, not style checks. Each assertion is a clause from
`docs/explanation/architecture.md`, `AGENTS.md`, or a document's own scope section, turned into
something that either holds or does not. A failure means a document has drifted from a
rule the project committed to, which is the failure this suite exists to catch.

    python3 scripts/verify-contract.py

Exit status: 0 all hold, 1 at least one does not.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

failures: list[str] = []
passes = 0


def check(name: str, ok: bool, detail: str = "") -> None:
    global passes
    if ok:
        passes += 1
        print(f"ok   {name}")
    else:
        failures.append(name)
        print(f"FAIL {name}" + (f"\n     {detail}" if detail else ""))


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def en_docs() -> list[Path]:
    return sorted(p for p in (ROOT / "docs").rglob("*.md") if not p.name.endswith(".zh.md"))


# ---------------------------------------------------------------------------
# The component tables are the single place a component is named.
#
# architecture.md §Scope: "This document fixes the component-and-boundary level: which
# components exist ..." — so every document that names a component must name one the
# tables contain.
# ---------------------------------------------------------------------------

def component_tables() -> tuple[set[str], dict[str, list[str]]]:
    text = read(ROOT / "docs/explanation/architecture.md")
    seg = text[text.index("## Components"):text.index("## Component and repository")]
    components = set(re.findall(r"^\| `(eutopia-[a-z0-9-]+)` \|", seg, re.M))

    idx = text.index("| Repository | Components |")
    rseg = text[idx:text.index("**What the core repository is for.**")]
    repos: dict[str, list[str]] = {}
    for line in rseg.splitlines():
        m = re.match(r"\| `([a-z0-9][a-z0-9-]*)` \| (.+) \|$", line)
        if m and m.group(1) != "Repository":
            repos[m.group(1)] = [x.strip() for x in m.group(2).split(",") if x.strip()]
    return components, repos


COMPONENTS, REPOS = component_tables()
REPO_NAMES = set(REPOS)


# The package vocabulary is declared where the package layer is: distribution.md §Packages.
# A package name is neither a component nor a repository — `eutopia` is the product and
# `eutopia-core` is the library — so a document that names one names it from that table.
def package_names() -> set[str]:
    text = read(ROOT / "docs/explanation/distribution.md")
    seg = text[text.index("## Packages"):text.index("## What the release delivers")]
    return set(re.findall(r"^\| `(eutopia(?:-[a-z0-9]+)*)` \|", seg, re.M))


PACKAGES = package_names()


def test_every_repository_component_exists() -> None:
    named = {f"eutopia-{c}" for cs in REPOS.values() for c in cs}
    unknown = sorted(named - COMPONENTS)
    check("every component in a repository table has a row in the component tables",
          not unknown, f"no row for: {', '.join(unknown)}")


def test_every_component_has_a_repository() -> None:
    named = {f"eutopia-{c}" for cs in REPOS.values() for c in cs}
    unowned = sorted(COMPONENTS - named)
    check("every component belongs to exactly one repository",
          not unowned, f"unowned: {', '.join(unowned)}")


def test_no_component_in_two_repositories() -> None:
    seen: dict[str, str] = {}
    doubled: list[str] = []
    for repo, cs in REPOS.items():
        for c in cs:
            full = f"eutopia-{c}"
            if full in seen:
                doubled.append(f"{full} in {seen[full]} and {repo}")
            seen[full] = repo
    check("no component is listed under two repositories", not doubled, "; ".join(doubled))


# A rejected name appears in a sentence that says the project is *not* called it, and such
# a sentence may list several: "not `a`, `b` or `c`". The marker is found first, then every
# code span up to the end of that sentence.
#
# A marker inside a table row reaches only that row. A table header cell such as
# "Does not own" carries a marker with no name of its own, and the names it would
# otherwise swallow belong to the rows beneath it — `assembly.md` names
# `eutopia-composition` and `eutopia-assembly` as components, and a marker in the header
# must not make them look rejected.
REJECTION_MARKER = re.compile(r"(not|never|called|rejected)", re.I)
CODE_SPAN = re.compile(r"`(eutopia-[a-z0-9-]+)`")


def rejected_names(text: str) -> set[str]:
    names: set[str] = set()
    for marker in REJECTION_MARKER.finditer(text):
        line_start = text.rfind("\n", 0, marker.start()) + 1
        line_end = text.find("\n", marker.end())
        if text.startswith("|", line_start):
            # Inside a table row: the sentence is the row. `|` and a cell's own prose
            # end there, so the row's own names are still taken.
            end = line_end if line_end != -1 else len(text)
        else:
            end = text.find(".", marker.end())
            if end == -1:
                end = min(len(text), marker.end() + 240)
        names.update(CODE_SPAN.findall(text[marker.end():end]))
    return names


def test_a_rejected_name_does_not_cross_a_table_row() -> None:
    """A marker in a table row reaches only that row.

    `rejected_names` exists for `naming.md`, which says the project is *not* called
    `eutopia-scheme`, `astra-eutopia` or `eutopia-harness`, and for the acceptance table,
    which names `eutopia-nothing` as the name nothing provides. Both are sentences, and
    both are honoured.

    What it must not do is swallow a *table*. `assembly.md` opens a table with the header
    "Does not own"; that cell carries a marker with no name of its own, and the names it
    would otherwise collect belong to the rows beneath it — `eutopia-composition` and
    `eutopia-assembly` are components, and a marker in the header must not make them look
    rejected. A document that names them while the tables do not must fail.
    """
    header_row = "| Stage | Component | Owns | Does not own |\n"
    component_row = "| Compose | `eutopia-composition` | Bundles expand |\n"
    prose = "The repository is called `eutopia`, not `eutopia-scheme`.\n"
    acceptance = "| 2 | A name nothing provides fails | a document naming `eutopia-nothing` |\n"

    check("a marker in a table header rejects no name of the rows beneath it",
          rejected_names(header_row + component_row) == set(),
          f"got {sorted(rejected_names(header_row + component_row))}")
    check("a sentence that rejects a name still rejects it",
          "eutopia-scheme" in rejected_names(prose),
          "the naming.md sentence no longer rejects its names")
    check("a table row that names a rejected name still rejects it",
          "eutopia-nothing" in rejected_names(acceptance),
          "the acceptance table no longer rejects eutopia-nothing")


def test_documents_name_only_known_components() -> None:
    """A document may name a component only if the tables define it.

    Naming.md discusses names the project rejected; a rejected name is not a component and
    is excluded by the sentence it appears in, not by a whitelist.
    """
    unknown: dict[str, list[str]] = {}
    for doc in en_docs():
        text = read(doc)
        rejected = rejected_names(text)
        named = set(re.findall(r"`(eutopia-[a-z0-9-]+)`", text))
        bad = sorted(named - COMPONENTS - REPO_NAMES - PACKAGES - rejected)
        if bad:
            unknown[doc.name] = bad
    check("no document names a component the tables do not define",
          not unknown,
          "; ".join(f"{k}: {', '.join(v)}" for k, v in unknown.items()))


# ---------------------------------------------------------------------------
# Counts are derived, not restated.
#
# PLAN.md: "the mapping is in Architecture" — so the plan must not carry a number it
# cannot trace to the tables.
# ---------------------------------------------------------------------------

def test_counts_match_tables() -> None:
    arch = read(ROOT / "docs/explanation/architecture.md")
    m = re.search(r"\|\s*Components\s*\|\s*(\d+)\s*\|", arch)
    declared_components = int(m.group(1)) if m else -1
    m = re.search(r"\|\s*Repositories\s*\|\s*(\d+)\s*\|", arch)
    declared_repos = int(m.group(1)) if m else -1

    # The count is of this project's repositories. A shared repository — one whose
    # core serves more than one harness — appears in the table so its component has
    # a home, but it is not one of ours and the number does not include it.
    owned = [name for name in REPOS if name.startswith("eutopia")]

    check("the component count equals the number of rows",
          declared_components == len(COMPONENTS),
          f"declared {declared_components}, rows {len(COMPONENTS)}")
    check("the repository count equals the number of repository rows",
          declared_repos == len(owned),
          f"declared {declared_repos}, owned {len(owned)}")


# ---------------------------------------------------------------------------
# Every document has a scope section stating what it fixes.
#
# AGENTS.md §Document rules: "Each document has a scope section stating what it fixes
# and at what granularity."
# ---------------------------------------------------------------------------

def test_each_document_has_scope() -> None:
    missing = [d.name for d in en_docs() if not re.search(r"^## (Scope|范围)$", read(d), re.M)]
    check("every document states its scope", not missing, ", ".join(missing))


def test_scope_states_granularity() -> None:
    # A scope that only says "this document explains X" states a topic, not a boundary.
    vague = []
    for doc in en_docs():
        text = read(doc)
        m = re.search(r"^## Scope\n\n(.*?)(?=\n## )", text, re.S | re.M)
        if not m:
            continue
        body = m.group(1)
        excludes = re.search(
            r"\b(It|They|This document|This)\s+(does not|do not)\b"
            r"|\bare not (discussed|covered|described|listed)\b"
            r"|\bis not (discussed|covered|described|listed)\b",
            body, re.I)
        if not excludes:
            vague.append(doc.name)
    check("every scope section states what the document does not cover",
          not vague, ", ".join(vague))


# ---------------------------------------------------------------------------
# Isolation lives in the operating system.
#
# AGENTS.md hard rule 3: "No design, and no code, may put a security boundary behind an
# in-language predicate."
# ---------------------------------------------------------------------------

IN_LANGUAGE_PREDICATE = re.compile(
    r"(filter|sanitiz|allowlist|denylist|blacklist|whitelist|regex|pattern[- ]match)"
    r"[^.\n]{0,60}(secure|safety|safe|sandbox|isolat|protect)",
    re.I,
)


def test_no_in_language_security_boundary() -> None:
    offenders = []
    for doc in en_docs():
        for m in IN_LANGUAGE_PREDICATE.finditer(read(doc)):
            line = read(doc)[:m.start()].count("\n") + 1
            offenders.append(f"{doc.name}:{line}")
    check("no document places a security boundary behind an in-language predicate",
          not offenders, ", ".join(offenders))


# ---------------------------------------------------------------------------
# One distribution path.
#
# AGENTS.md hard rule 4: "A module arrives from a pinned channel commit or from a Guix
# override evaluation. A second acquisition mechanism is refused."
# ---------------------------------------------------------------------------

def test_one_distribution_path() -> None:
    text = read(ROOT / "docs/explanation/distribution.md")
    check("distribution names the channel as the acquisition path",
          "channel" in text.lower())
    # A second mechanism would be named as an alternative: "or you can install via ...".
    second = re.search(r"\b(or|alternatively)\b[^.\n]{0,40}\b(install|obtain|download|fetch)\b",
                       text, re.I)
    check("distribution names no second acquisition mechanism",
          second is None, second.group(0) if second else "")


# ---------------------------------------------------------------------------
# No private topology in committed content.
#
# AGENTS.md hard rule 6.
# ---------------------------------------------------------------------------

PRIVATE = re.compile(r"(astra-lab\.org|nb\.internal|10\.\d+\.\d+\.\d+|192\.168\.|\.kdbx|KeePass)")


def test_no_private_topology() -> None:
    offenders = []
    for path in list(en_docs()) + [ROOT / "README.md", ROOT / "PLAN.md", ROOT / "AGENTS.md"]:
        if not path.exists():
            continue
        for i, line in enumerate(read(path).splitlines(), 1):
            if PRIVATE.search(line):
                offenders.append(f"{path.name}:{i}")
    check("committed content names no internal host or credential path",
          not offenders, ", ".join(offenders))


# ---------------------------------------------------------------------------
# Every relative markdown link resolves.
# ---------------------------------------------------------------------------

def test_links_resolve() -> None:
    broken = []
    for path in list(en_docs()) + [ROOT / "README.md", ROOT / "PLAN.md"]:
        if not path.exists():
            continue
        for m in re.finditer(r"\]\(([A-Za-z0-9_./-]+\.md)\)", read(path)):
            target = (path.parent / m.group(1)).resolve()
            if not target.exists():
                broken.append(f"{path.name} -> {m.group(1)}")
    check("every relative markdown link resolves", not broken, ", ".join(broken))


# ---------------------------------------------------------------------------
# The research agenda: every release declares what it proves and when it stops.
#
# PLAN.md §Acceptance and the per-release sections.
# ---------------------------------------------------------------------------

def test_every_release_declares_its_gates() -> None:
    plan = read(ROOT / "PLAN.md")
    releases = re.findall(r"^## (0\.\d+\.\d+) — ", plan, re.M)
    missing = []
    for i, version in enumerate(releases):
        start = plan.index(f"## {version} — ")
        end = plan.index("## ", start + 4) if "## " in plan[start + 4:] else len(plan)
        body = plan[start:end]
        if "**What it proves.**" not in body:
            missing.append(f"{version}: no 'What it proves'")
        if "**Acceptance.**" not in body:
            missing.append(f"{version}: no 'Acceptance'")
    check("every release states what it proves and its acceptance condition",
          not missing, "; ".join(missing))


def test_no_release_declares_a_one_point_oh() -> None:
    # PLAN.md §Version convention: "There is no 1.0.0."
    plan = read(ROOT / "PLAN.md")
    check("the release line stays below 1.0.0",
          re.search(r"^## 1\.0\.0", plan, re.M) is None)


# ---------------------------------------------------------------------------

def test_every_component_has_a_document() -> None:
    """Every component the tables name has a document that names it.

    The architecture table lists a component in one sentence. A component whose name
    appears only there has no contract: nothing states what it may and may not do, and
    the assertions that would hold an implementation to it have nothing to be written
    from. The table is where a component is *declared*; a document is where it is
    *described*, and the two are different jobs.
    """
    texts = {doc.name: read(doc) for doc in en_docs()}
    missing = []
    for component in sorted(COMPONENTS):
        if not any(component in text for text in texts.values()):
            missing.append(component)
    check("every component has a document that names it", not missing, ", ".join(missing))


def main() -> int:
    tests = [v for k, v in sorted(globals().items()) if k.startswith("test_")]
    for t in tests:
        t()
    print(f"\npassed: {passes}  failed: {len(failures)}")
    if failures:
        print("\nfailures:")
        for f in failures:
            print(f"  {f}")
    return 0 if not failures else 1


if __name__ == "__main__":
    sys.exit(main())
