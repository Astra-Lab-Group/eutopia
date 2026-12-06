#!/usr/bin/env python3
"""Fail when a commit reached `master` without a merge behind it.

`master`'s protection refuses a direct push, and it holds only as long as nobody deletes the
rule to make a push succeed. This script is the second lock: it reads the history and reports
a commit on `master` that no merge introduced.

    python3 scripts/verify-branch-flow.py [--base <ref>]

Two things exempt a commit. A merge introduces commits from elsewhere - what its second
parent brings that its first parent did not already have - so those arrived through that
merge. And commits that predate this rule are listed once in `.branch-flow-baseline`; the
list is not appended to, because a later direct push that added itself would be the same
bypass this check exists to prevent.

Exit status: 0 every commit on master arrived through a merge, 1 otherwise.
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


def reachable(sha: str) -> set[str]:
    return set(git("rev-list", sha).split())


def baseline() -> set[str]:
    if not BASELINE.exists():
        return set()
    return {
        line.split("#", 1)[0].strip()
        for line in BASELINE.read_text(encoding="utf-8").splitlines()
        if line.split("#", 1)[0].strip()
    }


def merged_commits(commits: list[str]) -> set[str]:
    """Commits that arrived through a merge on this branch.

    What a merge's second parent brings and its first parent did not already have. The
    subtraction is not optional: a merge whose second parent descends from the branch would
    otherwise mark the branch's own history as merged.
    """
    merged: set[str] = set()
    for sha in commits:
        ps = parents(sha)
        if len(ps) >= 2:
            merged |= reachable(ps[1]) - reachable(ps[0])
    return merged


def main(argv: list[str]) -> int:
    base = argv[argv.index("--base") + 1] if "--base" in argv else None
    rev_range = f"{base}..{BRANCH}" if base else BRANCH

    try:
        commits = git("rev-list", rev_range).split()
    except subprocess.CalledProcessError:
        print(f"cannot read {rev_range}", file=sys.stderr)
        return 2

    known = baseline()
    merged = merged_commits(commits)

    direct = []
    for sha in commits:
        if sha in known or sha in merged:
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
