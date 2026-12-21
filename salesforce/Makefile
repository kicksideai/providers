export VERSION
# kickside/salesforce - `make publish` packs and publishes the module (public).
MODULE := salesforce
WIPPY_BIN ?= wippy
ENCRYPTION_KEY ?= 0000000000000000000000000000000000000000000000000000000000000000
export ENCRYPTION_KEY

.PHONY: build lint typecheck test-ui test test-stand-in lockrefresh publish
build: ui-install
	cd ui && npm run build
typecheck: ui-install
	cd ui && npm run type-check
test-ui: ui-install
	cd ui && npm test
lint:
	cd test && wippy lint $(WIPPY_LINT_ARGS) --ns 'kickside.$(MODULE)' --ns 'kickside.$(MODULE).*'
# The harness reaches the Salesforce stand-in under the org's host names, which
# resolve to loopback where the tests run.
test:
	node ../test-support/api-fake/salesforce/serve.mjs --directory $(CURDIR)/test/.local/tls -- \
		sh -c 'cd test && exec $(WIPPY_BIN) test $(WIPPY_TEST_ARGS)'
test-stand-in:
	SALESFORCE_DOCUMENTS=$(CURDIR)/test/.local/salesforce-documents node --test ../test-support/api-fake/salesforce/standin.test.mjs
lockrefresh:
	cd test && wippy update $(WIPPY_UPDATE_ARGS)
publish:
	@echo "Releases use GitHub Release Please (.github/workflows/release.yml)." >&2
	@exit 1

include ../ui-kit.mk
