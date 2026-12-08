# The automation entry point. CI calls `make check`; so does a contributor.
#
# Nothing here installs anything. The toolchain arrives from `guix shell -D -f guix.scm`,
# which is the same set on a contributor's machine and inside the CI executor image.

SHELL := /bin/bash

.PHONY: check pairing contract invariants links privacy flow

# Everything a change must satisfy before it can land.
check: pairing contract invariants links privacy flow

# The contract's assertions, against the implementation. This fails while the
# implementation is absent, and that is the state the project is in: the contract is
# settled and the code is not written. A job that skipped instead would report a passing
# build for a project with no implementation.
invariants:
	@if [ ! -f src/eutopia/permission.scm ]; then \
	  echo "no implementation at src/eutopia/permission.scm"; \
	  echo "the contract suite cannot run"; \
	  exit 1; \
	fi
	guile -L src test/invariants.scm

# Every bilingual pair was edited together.
pairing:
	python3 scripts/verify-pairing.py

# The documents hold the rules the project states about them: a named component exists in
# the tables, the counts equal their rows, every scope says what it excludes.
contract:
	python3 scripts/verify-contract.py

# Every relative markdown link resolves.
links:
	@status=0; \
	for f in $$(find docs README.md PLAN.md -name '*.md'); do \
	  dir=$$(dirname "$$f"); \
	  for link in $$(grep -oE '\]\(([A-Za-z0-9_./-]+\.md)\)' "$$f" 2>/dev/null \
	                 | sed 's/](//; s/)$$//'); do \
	    [ -f "$$dir/$$link" ] || { echo "BROKEN $$f -> $$link"; status=1; }; \
	  done; \
	done; \
	exit $$status

# Nothing reached master without a merge behind it.
flow:
	python3 scripts/verify-branch-flow.py

# No document names an internal host, a fleet domain or a credential path.
privacy:
	@! grep -rInE '(astra-lab\.org|nb\.internal|10\.[0-9]+\.[0-9]+\.[0-9]+|192\.168\.|\.kdbx|KeePass)' \
	  docs/ README.md PLAN.md AGENTS.md
