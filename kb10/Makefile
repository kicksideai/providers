export VERSION
# kickside/kb10 — `make publish` packs and publishes the module (public).
MODULE := kb10
ENCRYPTION_KEY ?= 0000000000000000000000000000000000000000000000000000000000000000
export ENCRYPTION_KEY
PYTHON ?= python3
WIPPY_BIN ?= wippy

.PHONY: build build-yrs-wasm dev publish lint test test-upgrade
build: ui-install
	cd ui && npm run build
build-yrs-wasm:
	cd build-inputs/yrs-wasm && cargo test --release && RUSTFLAGS="-C target-feature=+simd128" cargo build --release --target wasm32-wasip2
	mkdir -p src/engine/live/assets
	cp build-inputs/yrs-wasm/target/wasm32-wasip2/release/kb10_yrs_wasm.wasm src/engine/live/assets/kb10_yrs_wasm.wasm
dev: ui-install
	cd ui && npm run dev
lint:
	cd test && wippy lint $(WIPPY_LINT_ARGS) --ns 'kickside.$(subst -,_,$(MODULE))' --ns 'kickside.$(subst -,_,$(MODULE)).*' --ns app --ns 'app.*'
test:
	cd test && wippy test $(WIPPY_TEST_ARGS)
test-upgrade:
	WIPPY_BIN="$(WIPPY_BIN)" bash test/upgrade/run.sh $(DB)
publish:
	@echo "Releases use GitHub Release Please (.github/workflows/release.yml)." >&2
	@exit 1

.PHONY: typecheck-ui
typecheck-ui: ui-install
	cd ui && ./node_modules/.bin/vue-tsc --noEmit

.PHONY: test-ui
test-ui: ui-install
	cd ui && npm run test -- $(UI_TEST_ARGS)

.PHONY: lockrefresh lockrefresh-test
lockrefresh: ui-kit-refresh
	$(MAKE) lockrefresh-test
lockrefresh-test:
	cd test && wippy update $(WIPPY_UPDATE_ARGS)

include ../ui-kit.mk
