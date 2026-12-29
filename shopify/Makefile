# SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
export VERSION
MODULE := shopify
WIPPY_BIN ?= wippy
ENCRYPTION_KEY ?= 0000000000000000000000000000000000000000000000000000000000000000
export ENCRYPTION_KEY

.PHONY: setup verify build lint typecheck test test-pg lockrefresh publish

setup: lockrefresh

verify: lint test

build:
	@echo "Native Wippy Shopify Admin REST API adapter; no host binaries or frontend build required."

lint typecheck:
	cd test && $(WIPPY_BIN) lint $(WIPPY_LINT_ARGS) --ns 'kickside.$(MODULE)' --ns 'kickside.$(MODULE).*'

test:
	@output="$$( cd test && $(WIPPY_BIN) test $(WIPPY_TEST_ARGS) 2>&1 )"; status=$$?; \
	printf '%s\n' "$$output"; \
	if [ $$status -ne 0 ] || printf '%s\n' "$$output" | grep -qE 'FAILED|No tests found' || \
		! printf '%s\n' "$$output" | grep -q 'PASSED'; then exit 1; fi

test-pg:
	@output="$$( cd test && $(WIPPY_BIN) test --profile postgres $(WIPPY_TEST_ARGS) 2>&1 )"; status=$$?; \
	printf '%s\n' "$$output"; \
	if [ $$status -ne 0 ] || printf '%s\n' "$$output" | grep -qE 'FAILED|No tests found' || \
		! printf '%s\n' "$$output" | grep -q 'PASSED'; then exit 1; fi

lockrefresh:
	cd test && $(WIPPY_BIN) update $(WIPPY_UPDATE_ARGS)

publish:
	@echo "Releases use GitHub Release Please (.github/workflows/release.yml)." >&2
	@exit 1
