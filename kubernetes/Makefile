# SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
export VERSION
MODULE := kubernetes
ENCRYPTION_KEY ?= 0000000000000000000000000000000000000000000000000000000000000000
export ENCRYPTION_KEY

.PHONY: build lint typecheck test test-backend test-ui test-pg lockrefresh publish

setup: lockrefresh

verify: typecheck test-ui build lint test-backend

build: ui-install
	cd ui && npm run build

typecheck: ui-install
	cd ui && npm run type-check

test-ui: ui-install
	cd ui && npm run test

lint:
	cd test && wippy lint $(WIPPY_LINT_ARGS)

test-backend:
	@output="$$( cd test && wippy test $(WIPPY_TEST_ARGS) 2>&1 )"; status=$$?; \
	printf '%s\n' "$$output"; \
	if [ $$status -ne 0 ] || printf '%s\n' "$$output" | grep -qE 'FAILED|No tests found' || \
		! printf '%s\n' "$$output" | grep -q 'PASSED'; then exit 1; fi

test: test-backend

test-pg:
	@output="$$( cd test && wippy test --profile postgres $(WIPPY_TEST_ARGS) 2>&1 )"; status=$$?; \
	printf '%s\n' "$$output"; \
	if [ $$status -ne 0 ] || printf '%s\n' "$$output" | grep -qE 'FAILED|No tests found' || \
		! printf '%s\n' "$$output" | grep -q 'PASSED'; then exit 1; fi

lockrefresh: ui-kit-refresh
	cd test && wippy update $(WIPPY_UPDATE_ARGS)

publish:
	@echo "Releases use GitHub Release Please (.github/workflows/release.yml)." >&2
	@exit 1

include ../ui-kit.mk
