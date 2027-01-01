.PHONY: test mutate rules-vectors check-rules check-money check-policy check-companion test-ct test-size test-size90 check plan foundation

# Money rules and addon unit tests: oracle vectors, spec scenarios, and the acceptance contract.
test:
	@luajit tests/run.lua
	@ADDON_DIR=SellThat luajit tests/acceptance/test_contract.lua

# Every mutant of Rules.lua must fail the tests.
mutate:
	@python3 tools/mutate_rules.py

# Regenerate the oracle vectors after a spec change (then update Rules.lua).
rules-vectors:
	@python3 tools/oracle.py

check-rules:
	@sh tools/check-rules.sh

check-money:
	@sh tools/check-money.sh

# OPA / Conftest Rego guardrail unit tests and repository evaluation (policy/*.rego).
check-policy:
	@sh tools/check-policy.sh

# Rust companion app unit tests with compiler warnings denied (docs/guardrails.md G7.4).
check-companion:
	@RUSTFLAGS="-D warnings" cargo test --locked --manifest-path companion/Cargo.toml

# Release packaging: the archive check, release channels and workflow rules (no packager needed).
.PHONY: package-check package
package-check:
	@PYTHONDONTWRITEBYTECODE=1 python3 tools/test_package.py

# Build and verify the ZIP in .release/ without uploading. PACKAGER=<pinned BigWigs release.sh>; bash 4.3 or newer.
BASH_BIN ?= bash
package:
	@$(BASH_BIN) tools/package.sh "$(PACKAGER)"

# CT=<path to ct.py> if ct is not installed.
CT ?= ct

# Addon: unit tests run with `make test`; whole-addon tests (tests/ct) and the scan performance gate (tests/perf) in CheckThat's fake client, both clients.
test-ct:
	@$(CT) test SellThat --tests tests/ct
	@$(CT) test SellThat --tests tests/perf

# Optional CheckThat browser checks. Keep recordings and local game art private.
.PHONY: visual visual-plan visual-market
visual:
	@$(CT) test SellThat --tests tests/visual --render build/visual-auction $(VISUAL_ARGS)

# Use only trusted local addon code. No installed addon or saved variables are written.
visual-market:
	@node tests/market/replay.cjs "$(CT)" "$(CLIENT)" "$(ADDONS)" $(VISUAL_ARGS)

# check-plan reads tests from inside the addon. Never ship the test fixtures.
visual-plan:
	@set -eu; mkdir -p build; stage=$$(mktemp -d build/visual-plan.XXXXXX); \
	echo "Visual review in $$stage/review.json"; \
	cp -R SellThat "$$stage/"; mkdir "$$stage/SellThat/tests"; \
	cp tests/visual/test_windows.lua tests/visual/scenarios.json tests/visual/faults.json "$$stage/SellThat/tests/"; \
	$(CT) check-plan "$$stage/SellThat" plans/sellthat.visual.yaml --ui-source --visual \
	  --build-dir "$$stage" --out "$$stage/review.json" $(VISUAL_ARGS)

# Saved-variables size gates (docs/guardrails.md G1.7, G1.10). SellThat/ must pass both.
test-size:
	@$(CT) test SellThat --tests tests/size

test-size90:
	@$(CT) test SellThat --tests tests/size90

check:
	@for toc in SellThat/SellThat_*.toc; do sh tools/check-toc.sh "$$toc" || exit 1; done
	@sh tools/check-tocs-match.sh
	@sh tools/check-version.sh
	@sh tools/check-rules.sh
	@sh tools/check-money.sh
	@python3 tools/gen_vendor_data.py --check
	@python3 tools/gen_tool_data.py --check
	@sh tools/check-policy.sh
	@wc -l tests/test_*.lua tests/*/test_*.lua | awk '$$2 != "total" && $$1 > 600 { print "warning: " $$2 " has " $$1 " lines. Split it by behavior (limit 600)." }'

# No game or player input. Run the compiled plan only for live server checks.
foundation: test check test-ct plan

plan:
	@mkdir -p build
	@$(CT) validate plans/sellthat.foundation.yaml --strict --addon-src SellThat
	@$(CT) compile plans/sellthat.foundation.yaml -o build/sellthat.ct
	@$(CT) decode build/sellthat.ct | python3 tools/check_foundation.py
	@$(CT) replay-flow plans/sellthat.foundation.yaml --hooks plans/sellthat.hooks.lua
	@$(CT) lines plans/sellthat.foundation.yaml --addon-src SellThat --strict
	@$(CT) offline plans/sellthat.foundation.yaml --addons . --client both
	@$(CT) validate plans/sellthat.probes.yaml --strict --addon-src SellThat
	@$(CT) compile plans/sellthat.probes.yaml -o build/sellthat.probes.ct
	@$(CT) replay-flow plans/sellthat.probes.yaml --hooks plans/sellthat.hooks.lua
	@$(CT) lines plans/sellthat.probes.yaml --addon-src SellThat --strict

.PHONY: test-fast ci integration test-full
test-fast:
	@case "$$FOCUS" in ""|*[!A-Za-z0-9_]*) echo "Use a test name, e.g. FOCUS=layout"; exit 2;; esac
	@test -f "tests/test_$$FOCUS.lua" || { echo "Choose one file, e.g. make test-fast FOCUS=layout"; exit 2; }
	@luajit "tests/test_$$FOCUS.lua"

ci: test check
	@set -eu; stage=$$(mktemp -d); trap 'rm -rf "$$stage"' EXIT; \
	cp -R SellThat "$$stage/"; \
	$(CT) test "$$stage/SellThat" --tests tests/ct --client both --name "the addon loads, logs in and registers its entries"

integration: test-ct plan

# Checks that the builders never saw. Run once at completion, not in the fast loop. A lost case fails too.
.PHONY: test-holdout
test-holdout:
	@out=$$(ADDON_DIR=SellThat luajit tests/acceptance/test_holdout.lua) || { echo "$$out"; exit 1; }; echo "$$out"; \
	test "$$out" = "holdout 19/19" || { echo "Expected 19 holdout cases"; exit 1; }

test-full: test check integration mutate check-companion
test-full: test-holdout

include tools/verification.mk
