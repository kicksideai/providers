#!/usr/bin/env bash
# SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
set -euo pipefail

harness=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
wippy=${WIPPY_BIN:-wippy}
registry=${WIPPY_REGISTRY:-https://hub.wippy.ai}
mkdir -p "$harness/.wippy"
stage=$(mktemp -d "$harness/.wippy/upgrade.XXXXXXXX")
database=
cleanup() {
    local status=$?
    if [[ -n $database ]]; then dropdb -- "$database" || status=1; fi
    rm -rf -- "$stage"
    exit "$status"
}
trap cleanup EXIT
cd "$stage"
mkdir -p .wippy
ln -s "$harness/fixtures" fixtures
export TMPDIR="$stage" WIPPY_TEST_REQUIRE_CASES=1

backend=()
case "${1:-sqlite}" in
    sqlite) backend+=(--set 'override.app:db:file=./kb10.sqlite') ;;
    postgres)
        export PGHOST=${PGHOST:-127.0.0.1} PGPORT=${PGPORT:-5433}
        export PGUSER=${PGUSER:-kickside} PGPASSWORD=${PGPASSWORD:-kickside}
        name="kb10_upgrade_${stage##*.}"
        createdb -- "$name"
        database=$name
        backend+=(--profile postgres --set "vars.pg_host=$PGHOST" --set "vars.pg_port=$PGPORT"
            --set "vars.pg_username=$PGUSER" --set "vars.pg_password=$PGPASSWORD" --set "vars.pg_database=$database"
            --set "override.app:kb10_rollback_db:database=$database")
        ;;
    *) echo 'Usage: run.sh [sqlite|postgres]' >&2; exit 2 ;;
esac

# Keep the normal harness and companion sources, but isolate the lock and data.
cp "$harness/wippy.lock" .
if [[ -d $harness/.wippy/vendor ]]; then cp -a "$harness/.wippy/vendor" .wippy/; fi
config=(--config "$harness/.wippy.yaml")
"$wippy" update "${config[@]}" --src-dir "$harness" --profile published-upgrade-seed --registry "$registry"

for phase in seed verify; do
    "$wippy" test "${config[@]}" "${backend[@]}" --profile "published-upgrade-$phase" \
        --set override.kickside.core.jobs.service:worker.service:lifecycle.auto_start=true \
        --set 'override.app:gateway:addr=127.0.0.1:0' --set 'override.app.fixtures:gateway:addr=127.0.0.1:0' \
        -- "app.kb10_upgrade:$phase" 2>&1 | tee "$phase.log"
    LC_ALL=C sed -E 's/\x1B\[[0-?]*[ -/]*[@-~]//g' "$phase.log" | tr '\r' '\n' | awk '
        /No tests found|No tests match/ { empty = 1 }
        /^[[:space:]]*FAILED([[:space:]]|$)/ { failed = 1 }
        /^[[:space:]]*PASSED([[:space:]]|$)/ { passed = 1 }
        END { exit(empty || failed || !passed) }
    '
done
