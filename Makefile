# The automation entry point. CI calls `make check`; so does a contributor.
#
# Nothing here installs anything. The toolchain arrives from `guix shell -D -f guix.scm`,
# which is the same set on a contributor's machine and inside the CI executor image.

SHELL := /bin/bash

.PHONY: check pairing contract links privacy

# Everything a change must satisfy before it can land.
check: pairing contract links privacy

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

# No document names an internal host, a fleet domain or a credential path.
privacy:
	@! grep -rInE '(astra-lab\.org|nb\.internal|10\.[0-9]+\.[0-9]+\.[0-9]+|192\.168\.|\.kdbx|KeePass)' \
	  docs/ README.md PLAN.md AGENTS.md
