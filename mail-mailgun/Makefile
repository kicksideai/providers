# SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
WIPPY ?= wippy
VERSION ?= $(shell node -p "require('../.release-please-manifest.json')['mail-mailgun'] || '0.1.0'")
COMPONENTS_DIR ?= ../../components
SHELL := bash
.SHELLFLAGS := -o pipefail -ec
ENCRYPTION_KEY ?= 0000000000000000000000000000000000000000000000000000000000000000
export ENCRYPTION_KEY

.PHONY: setup lockrefresh check structure postgres-up postgres-down release-check lint check-dependencies check-docs test test-pg test-defaults verify publish
setup lockrefresh:
	cd test && $(WIPPY) update

lint:
	cd test && $(WIPPY) lint --ns 'kickside.mail.mailgun' --ns 'kickside.mail.mailgun.*' $(WIPPY_ARGS)

test-pg: WIPPY_PROFILE = --profile postgres
test-defaults: WIPPY_PROFILE = --profile defaults

test test-pg test-defaults:
	WIPPY="$(WIPPY)" WIPPY_TEST_LOG=.wippy/$@.log ./test/run.sh $(WIPPY_PROFILE) $(WIPPY_ARGS)

check: check-dependencies check-docs

structure:
	python3 -B "$(COMPONENTS_DIR)/scripts/check_structure.py" . --peer "$(COMPONENTS_DIR)/mail"

check-dependencies:
	bash ../scripts/verify_provider_dependencies.sh

check-docs:
	python3 -B ../test-support/check-mail-driver-docs.py . "$(COMPONENTS_DIR)/mail"

verify: setup
	$(MAKE) lint check test test-defaults

postgres-up:
	docker compose -f compose.test.yaml up -d --wait

postgres-down:
	docker compose -f compose.test.yaml down -v

release-check: verify
	$(WIPPY) auth status
	mkdir -p test/.wippy/pack
	TMPDIR="$(CURDIR)/test/.wippy/pack" $(WIPPY) publish --config . --version "$(VERSION)" --dry-run --create --module-visibility public --module-type plugin

publish:
	@echo "Releases use GitHub Release Please (.github/workflows/release.yml)." >&2
	@exit 1
