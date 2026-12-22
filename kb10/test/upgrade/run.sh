#!/usr/bin/env bash
# SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
# run.sh [sqlite|postgres|all] [state|all]
set -euo pipefail

harness=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
wippy=${WIPPY_BIN:-wippy}
registry=${WIPPY_REGISTRY:-https://hub.wippy.ai}
table=$harness/upgrade/states.tsv
current=0.2.72
engine=${1:-sqlite}
state=${2:-$current}
companions=(component contract core execution jobs knowledge models security settings uploads users)

if [[ $engine == all || $state == all ]]; then
    engines=("$engine")
    [[ $engine == all ]] && engines=(sqlite postgres)
    states=("$state")
    [[ $state == all ]] && mapfile -t states < <(awk '!/^#/ && NF { print $1 }' "$table")
    results=() failures=0
    for each_engine in "${engines[@]}"; do
        for each_state in "${states[@]}"; do
            if bash "${BASH_SOURCE[0]}" "$each_engine" "$each_state"; then verdict=PASS; else verdict=FAIL; failures=1; fi
            results+=("RESULT state=$each_state engine=$each_engine $verdict")
        done
    done
    printf '%s\n' "${results[@]}"
    exit "$failures"
fi

read -r -a row < <(awk -v state="$state" '!/^#/ && $1 == state' "$table") || true
if [[ ${#row[@]} -eq 0 ]]; then echo "Unknown state $state; see $table" >&2; exit 2; fi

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
case "$engine" in
    sqlite) backend+=(--set 'override.app:db:file=./kb10.sqlite') ;;
    postgres)
        export PGHOST=${PGHOST:-127.0.0.1} PGPORT=${PGPORT:-5433}
        export PGUSER=${PGUSER:-kickside} PGPASSWORD=${PGPASSWORD:-kickside}
        name="kb10_upgrade_${stage##*.}"
        createdb -- "$name"
        database=$name
        # The recipe asks whether an update changes stored vectors or similarities, and only an exact search answers that.
        psql -q -d "$name" -c "ALTER DATABASE \"$name\" SET enable_indexscan = off"
        backend+=(--profile postgres --set "vars.pg_host=$PGHOST" --set "vars.pg_port=$PGPORT"
            --set "vars.pg_username=$PGUSER" --set "vars.pg_password=$PGPASSWORD" --set "vars.pg_database=$database"
            --set "override.app:kb10_rollback_db:database=$database")
        ;;
    *) echo 'Usage: run.sh [sqlite|postgres|all] [state|all]' >&2; exit 2 ;;
esac

# Keep the normal harness and companion sources, but isolate the lock and data.
cp "$harness/wippy.lock" .
if [[ -d $harness/.wippy/vendor ]]; then cp -a "$harness/.wippy/vendor" .wippy/; fi
config=(--config "$harness/.wippy.yaml")
seed_source=$harness
seed_replacements=()
if [[ $state != "$current" && $state != "0.2.66" ]]; then
    # An installation of an older release loads the host resources of the harness
    # with the companions of its day, without the suites of the current sources.
    seed_source=$stage/seed
    pins="kickside/kb10=$state"
    for index in "${!companions[@]}"; do
        pins+=" kickside/${companions[index]}=${row[index + 1]}"
        seed_replacements+=(--set "workspace.replacements.kickside/${companions[index]}=")
    done
    "$harness/upgrade/seed_source.sh" "$harness" "$seed_source" "$pins"
    cp "$harness/wippy.lock" verify.lock
elif [[ $state == "0.2.66" ]]; then
    seed_source=$stage/seed
    "$harness/upgrade/seed_source.sh" "$harness" "$seed_source" "kickside/kb10=0.2.66"
    cp "$harness/wippy.lock" verify.lock
fi
"$wippy" update "${config[@]}" --src-dir "$seed_source" --profile published-upgrade-seed \
    "${seed_replacements[@]}" --registry "$registry"

for phase in seed verify; do
    replacements=()
    if [[ $phase == seed ]]; then
        replacements=("${seed_replacements[@]}")
    elif [[ $state != "$current" ]]; then
        cp verify.lock wippy.lock
        "$wippy" update "${config[@]}" --src-dir "$harness" --registry "$registry"
    fi
    "$wippy" test "${config[@]}" "${backend[@]}" --profile "published-upgrade-$phase" "${replacements[@]}" \
        --set override.kickside.core.jobs.service:worker.service:lifecycle.auto_start=true \
        --set "override.app.kb10_upgrade:seed:meta.state=$state" \
        --set "override.app.kb10_upgrade:verify:meta.state=$state" \
        --set 'override.app:gateway:addr=127.0.0.1:0' --set 'override.app.fixtures:gateway:addr=127.0.0.1:0' \
        -- "app.kb10_upgrade:$phase" 2>&1 | tee "$phase.log"
    LC_ALL=C sed -E 's/\x1B\[[0-?]*[ -/]*[@-~]//g' "$phase.log" | tr '\r' '\n' | awk '
        /No tests found|No tests match/ { empty = 1 }
        /^[[:space:]]*FAILED([[:space:]]|$)/ { failed = 1 }
        /^[[:space:]]*PASSED([[:space:]]|$)/ { passed = 1 }
        END { exit(empty || failed || !passed) }
    '
    if [[ $phase == verify ]]; then
        "$wippy" test "${config[@]}" "${backend[@]}" --profile "published-upgrade-verify" \
            --set override.app:kb10_upgrade_edits_verify:meta.type=test \
            --set 'override.app:gateway:addr=127.0.0.1:0' --set 'override.app.fixtures:gateway:addr=127.0.0.1:0' \
            -- "app:kb10_upgrade_edits_verify" 2>&1 | tee "verify-edits.log"
        LC_ALL=C sed -E 's/\x1B\[[0-?]*[ -/]*[@-~]//g' "verify-edits.log" | tr '\r' '\n' | awk '
            /No tests found|No tests match/ { empty = 1 }
            /^[[:space:]]*FAILED([[:space:]]|$)/ { failed = 1 }
            /^[[:space:]]*PASSED([[:space:]]|$)/ { passed = 1 }
            END { exit(empty || failed || !passed) }
        '
    fi
done
