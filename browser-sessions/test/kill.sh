#!/bin/bash
# SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
# Kills the app while a page of it is open, and starts it again: the run of the page must get its end.
set -eu
cd "$(dirname "$0")"
log=$(mktemp); trap 'rm -f "$log"; kill "$site" 2>/dev/null || true' EXIT
node site.mjs > "$log" & site=$!
"${WIPPY:-wippy}" test --profile chromium -o app:gateway:addr=:19343 "$@" chromium_kill_open > /dev/null 2>&1 & app=$!
for _ in $(seq 1 600); do grep -q 'kill me' "$log" && break; kill -0 "$app" || exit 1; sleep 0.5; done
kill -KILL "$app"; wait "$app" || true
"${WIPPY:-wippy}" test --profile chromium -o app:gateway:addr=:19343 "$@" chromium_kill_after
