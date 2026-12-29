# SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
# kickside/browser-sessions: browsers with saved sign-ins for people, agents and workflows. Release Please publishes releases.
SHELL := bash
.SHELLFLAGS := -o pipefail -ec
MODULE := browser-sessions
export WIPPY ?= wippy
# More arguments for each test run, such as --set vars.pg_database=name.
WIPPY_TEST_ARGS ?=
SUITES := browsers store notice history guard api access docs
SQLITE := WIPPY="$(WIPPY)" bash test/run.sh
PG := $(SQLITE) --profile postgres -o app:gateway:addr=:19342 $(WIPPY_TEST_ARGS)
CHROMIUM := $(SQLITE) --profile chromium -o app:gateway:addr=:19343 $(WIPPY_TEST_ARGS)

.PHONY: help build lint check test test-pg verify test-other-store test-pack test-restart test-bucket test-kill test-chromium lockrefresh publish
help:
	@echo "build             the shared page components, then check, test and build the page"
	@echo "lint              check the types"
	@echo "check             the rules of a KickSide module"
	@echo "test              the suites on SQLite"
	@echo "test-pg           the suites on PostgreSQL (database kickside_test_browser_sessions on localhost:5433)"
	@echo "verify            everything without Docker and PostgreSQL"
	@echo "test-pack         the module as a release has it: only the packed files"
	@echo "test-other-store  an app that names its own session store"
	@echo "test-restart      PostgreSQL: save a session, then start the app with the same key, another key and no key"
	@echo "test-bucket       Docker: the pictures of the history in an S3 bucket"
	@echo "test-kill         Docker, PostgreSQL, Node.js: kill the app while a page is open, and start it again"
	@echo "test-chromium     Docker, PostgreSQL, Node.js: the page, the steps for workflows and a sign-in in real Chromium"
	@echo "lockrefresh       move the locks of the harness and of the page to the newest releases"

build: ui-install
	npm --prefix ui run type-check
	npm --prefix ui test
	npm --prefix ui run build
lint:
	cd test && "$(WIPPY)" lint $(WIPPY_LINT_ARGS)
check:
	node scripts/check-module.mjs
test: check
	$(SQLITE) $(WIPPY_TEST_ARGS) $(SUITES)
test-pg:
	$(PG) $(SUITES)
# The built page must be the one in git.
verify: lint build
	git diff --exit-code --stat -- static
	$(MAKE) test test-other-store test-pack
test-other-store:
	$(SQLITE) --profile other_store -o app:gateway:addr=:19344 named_binding
test-pack:
	bash test/pack.sh
test-restart:
	$(PG) restart_write
	$(PG) restart_read
	$(PG) -o app:env_storage:file_path=./.wippy/key-b.env other_key
	$(PG) -o kickside.browser_sessions.persist:encryption_key:default=NONE no_key
test-bucket:
	bash test/bucket.sh
test-kill:
	bash test/kill.sh $(WIPPY_TEST_ARGS)
test-chromium:
	node test/site.mjs & site=$$!; trap "kill $$site" EXIT; \
	  for suite in chromium_screen chromium_blocks chromium_sign_in chromium_again; do $(CHROMIUM) $$suite; done; \
	  $(CHROMIUM) -o wippy.browser:close_after_idle:default=10s chromium_idle
lockrefresh: ui-kit-refresh
	cd test && "$(WIPPY)" update $(WIPPY_UPDATE_ARGS)
publish:
	@echo "Releases use GitHub Release Please (.github/workflows/release.yml)." >&2
	@exit 1

include ../ui-kit.mk
