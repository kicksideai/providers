#!/usr/bin/env bash
# SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
# Runs `wippy test` with the given arguments. It fails also when no test ran.
set -euo pipefail
cd "$(dirname "$0")"
log=$(mktemp); trap 'rm -f "$log"' EXIT
"${WIPPY:-wippy}" test "$@" 2>&1 | tee "$log"
plain=$(LC_ALL=C sed -E 's/\x1B\[[0-?]*[ -/]*[@-~]//g' "$log")
! grep -qE '^[[:space:]]*FAILED([[:space:]]|$)|No tests found' <<<"$plain"
grep -qE '^[[:space:]]*PASSED([[:space:]]|$)' <<<"$plain"
