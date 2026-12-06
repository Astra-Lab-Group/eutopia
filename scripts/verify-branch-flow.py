#!/usr/bin/env python3
"""Fail when a commit reached `master` without a merge behind it.

`master`'s protection refuses a direct push, and it holds only as long as nobody deletes the
rule to make a push succeed. This script is the second lock: it reads the history and reports
a commit on `master` that no merge introduced.

    python3 scripts/verify-branch-flow.py [--base <ref>]

A merge is recognised by having two or more parents. Commits that predate this rule are
listed in `.branch-flow-baseline`, one per line; the list is written once and is not appended
to, so a later direct push cannot hide by adding itself.

Exit status: 0 every non-baseline commit on master arrived through a merge, 1 otherwise.
"""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BASELINE = ROOT / ".branch-flow-baseline"
BRANCH = "master"


def git(*args: str) -> str:
    return subprocess.run(
        ["git", *args], cwd=ROOT, capture_output=True, text=True, check=True
    ).stdout


def parents(sha: str) -> list[str]:
    return git("rev-list", "--parents", "-n", "1", sha).strip().split()[1:]


def baseline() -> set[str]:
    if not BASELINE.exists():
        return set()
    return {
        line.split("#", 1)[0].strip()
        for line in BASELINE.read_text(encoding="utf-8").splitlines()
        if line.split("#", 1)[0].strip()
    }


def main(argv: list[str]) -> int:
    base = argv[argv.index("--base") + 1] if "--base" in argv else None
    rev_range = f"{base}..{BRANCH}" if base else BRANCH

    try:
        commits = git("rev-list", rev_range).split()
    except subprocess.CalledProcessError:
        print(f"cannot read {rev_range}", file=sys.stderr)
        return 2

    known = baseline()
    direct = []
    for sha in commits:
        if sha in known:
            continue
        if len(parents(sha)) < 2:
            direct.append((sha[:10], git("log", "-1", "--format=%s", sha).strip()))

    if direct:
        print(f"{len(direct)} commit(s) reached {BRANCH} without a merge:")
        for sha, subject in direct:
            print(f"  {sha}  {subject}")
        print(
            "\nWork belongs on a feature branch, merged into development, and brought to\n"
            f"{BRANCH} by a pull request. A commit that predates this rule may be listed in\n"
            f"{BASELINE.name}; the list is not appended to."
        )
        return 1

    print(f"every commit on {BRANCH} arrived through a merge")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
