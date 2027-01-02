# The automation entry point. CI calls `make check`; so does a contributor.
#
# Nothing here installs anything. The toolchain arrives from `guix shell -D -f guix.scm`.

SHELL := bash

.PHONY: check docs impl pairing contract links privacy flow invariants acceptance test site clean

# Everything a change must satisfy before it can land. `impl` runs the assertions written
# from the component contracts, which fail while a component is unimplemented: that is the
# suite doing its job, not a broken build. `acceptance` then runs the components assembled:
# the per-repository checks can each be green while the parts do not fit together, and that
# is the failure this target exists to catch.
check: docs test

# The documents: pairing, the project rules they state, links, and privacy. Green whenever
# the documents are consistent, independent of whether any component is implemented.
docs: pairing contract links privacy
test: impl acceptance

# The component contracts, as executable assertions.
impl: invariants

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

# Every assertion names the document clause it came from, so a failure points at a
# disagreement rather than at a test.
invariants:
	@if [ ! -d src/eutopia ]; then \
	  echo "no implementation at src/eutopia"; \
	  echo "the contract suite cannot run"; \
	  exit 1; \
	fi
# The same stale-`.go` rule as `acceptance`: run this source, not a compiled copy
# from before the edit. The cache lives under ~/.cache/guile, not beside the
# source, so the importer is touched rather than a file here being removed.
	touch test/invariants.scm
	guile -L src -L ../eutopia-cordis/src -L ../eutopia-cli/src -L ../eutopia-tools/src -L ../eutopia-delegation/src -L ../eutopia-agency/src -L ../eutopia-execution/src -L ../eutopia-storage/src -L ../eutopia-protocol/src -L ../eutopia-ui-server/src -L ../eutopia-security/src -L ../astra-norma/src -L ../eutopia-rsi/src -L ../eutopia-context/src -L ../eutopia-extensions/src test/invariants.scm

# The components assembled and driven: a task, a model, a tool call, a result, a conclusion,
# and the record that holds them. The model is scripted, so this runs with no key, no network
# and no cost. What it proves is that the parts fit — each repository's own suite cannot.
acceptance:
	@if [ ! -d src/eutopia ]; then \
	  echo "no implementation at src/eutopia"; \
	  echo "the assembled run cannot happen"; \
	  exit 1; \
	fi
# Guile caches compiled modules under ~/.cache/guile, not beside their source, so
# removing an in-tree `.go` clears nothing. Touching the importer is what forces
# it to be compiled again: a stale copy still reported `passed: 8 failed: 0`.
	touch test/acceptance.scm
	guile -L src -L ../eutopia-protocol/src -L ../eutopia-ui-server/src -L ../eutopia-cordis/src -L ../astra-norma/src -L ../eutopia-rsi/src -L ../eutopia-cli/src -L ../eutopia-delegation/src -L ../eutopia-agency/src -L ../eutopia-execution/src -L ../eutopia-storage/src -L ../eutopia-tools/src -L ../eutopia-context/src -L ../eutopia-extensions/src -L ../eutopia-security/src test/acceptance.scm
	@echo ""
	@echo "# The assembly path: a document alone produces a running instance."
	touch test/assembly-acceptance.scm
	guile -L src -L ../eutopia-protocol/src -L ../eutopia-ui-server/src -L ../eutopia-cordis/src -L ../astra-norma/src -L ../eutopia-rsi/src -L ../eutopia-cli/src -L ../eutopia-delegation/src -L ../eutopia-agency/src -L ../eutopia-execution/src -L ../eutopia-storage/src -L ../eutopia-tools/src -L ../eutopia-context/src -L ../eutopia-extensions/src -L ../eutopia-security/src test/assembly-acceptance.scm
	@echo ""
	@echo "# The boot path: a document's components answer a task through the shell."
	touch test/boot-acceptance.scm
	guile -L src -L ../eutopia-protocol/src -L ../eutopia-ui-server/src -L ../eutopia-cordis/src -L ../eutopia-cli/src -L ../eutopia-context/src -L ../eutopia-extensions/src -L ../eutopia-security/src -L ../eutopia-execution/src -L ../eutopia-tools/src -L ../eutopia-storage/src -L ../eutopia-delegation/src -L ../eutopia-agency/src test/boot-acceptance.scm
	@echo ""
	@echo "# The 0.4.0 acceptance: delegation, a goal across rounds, jobs, and storage after a restart."
	touch test/acceptance-0.4.0.scm
	guile -L src -L ../eutopia-protocol/src -L ../eutopia-ui-server/src -L ../eutopia-cordis/src -L ../eutopia-delegation/src -L ../eutopia-agency/src -L ../eutopia-execution/src -L ../eutopia-storage/src -L ../eutopia-context/src -L ../eutopia-extensions/src -L ../eutopia-security/src -L ../eutopia-tools/src test/acceptance-0.4.0.scm
	@echo ""
	@echo "# The same conditions through an instance document: assembled, not called directly."
	touch test/acceptance-0.4.0-assembled.scm
	guile -L src -L ../eutopia-protocol/src -L ../eutopia-ui-server/src -L ../eutopia-cordis/src -L ../eutopia-delegation/src -L ../eutopia-agency/src -L ../eutopia-execution/src -L ../eutopia-storage/src -L ../eutopia-tools/src -L ../eutopia-context/src -L ../eutopia-extensions/src -L ../eutopia-security/src test/acceptance-0.4.0-assembled.scm
	@echo ""
	@echo "# The profiles this tree ships expand to the components they claim."
	touch test/profile-acceptance.scm
	guile -L src -L ../eutopia-cordis/src -L ../eutopia-delegation/src -L ../eutopia-agency/src -L ../eutopia-execution/src -L ../eutopia-storage/src -L ../eutopia-tools/src -L ../eutopia-protocol/src -L ../eutopia-ui-server/src -L ../eutopia-security/src -L ../astra-norma/src -L ../eutopia-rsi/src -L ../eutopia-context/src -L ../eutopia-extensions/src test/profile-acceptance.scm
	@echo ""
	@echo "# The assembled harness confines a terminal command: a write inside the workspace, a write refused outside it."
	touch test/sandbox-acceptance.scm
	guile -L src -L ../eutopia-cordis/src -L ../eutopia-cli/src -L ../eutopia-tools/src -L ../eutopia-delegation/src -L ../eutopia-agency/src -L ../eutopia-execution/src -L ../eutopia-storage/src -L ../eutopia-protocol/src -L ../eutopia-ui-server/src -L ../eutopia-security/src -L ../astra-norma/src -L ../eutopia-rsi/src -L ../eutopia-context/src -L ../eutopia-extensions/src test/sandbox-acceptance.scm

	@echo ""
	@echo "# The ACP profile as a working surface: a client opens a session, streams a reply, and prompts twice."
	touch test/acp-profile.scm
	guile -L src -L ../eutopia-cordis/src -L ../eutopia-cli/src -L ../eutopia-tools/src -L ../eutopia-delegation/src -L ../eutopia-agency/src -L ../eutopia-execution/src -L ../eutopia-storage/src -L ../eutopia-protocol/src -L ../eutopia-ui-server/src -L ../eutopia-security/src -L ../astra-norma/src -L ../eutopia-rsi/src -L ../eutopia-context/src -L ../eutopia-extensions/src test/acp-profile.scm
	@echo ""
	@echo "# The direct wire as a working surface: protocol.md's own method names over a connection."
	touch test/direct-profile.scm
	guile -L src -L ../eutopia-cordis/src -L ../eutopia-cli/src -L ../eutopia-tools/src -L ../eutopia-delegation/src -L ../eutopia-agency/src -L ../eutopia-execution/src -L ../eutopia-storage/src -L ../eutopia-protocol/src -L ../eutopia-ui-server/src -L ../eutopia-security/src -L ../astra-norma/src -L ../eutopia-rsi/src -L ../eutopia-context/src -L ../eutopia-extensions/src test/direct-profile.scm
	@echo ""
	@echo "# The harness the standard profile assembles: a model drives a tool and a delegation."
	touch test/harness-acceptance.scm
	guile -L src -L ../eutopia-cordis/src -L ../eutopia-cli/src -L ../eutopia-tools/src -L ../eutopia-delegation/src -L ../eutopia-agency/src -L ../eutopia-execution/src -L ../eutopia-storage/src -L ../eutopia-protocol/src -L ../eutopia-ui-server/src -L ../eutopia-security/src -L ../astra-norma/src -L ../eutopia-rsi/src -L ../eutopia-context/src -L ../eutopia-extensions/src test/harness-acceptance.scm

# The documents as a reader gets them: a strict build, so a broken link or a missing page
# fails here rather than on the deployed site.
site:
	mkdocs build --clean --strict

# What a clean removes: the build output, never a source.
clean:
	rm -rf site
