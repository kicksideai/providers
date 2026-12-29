#!/bin/bash
# SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
# Packs this module and runs suites in an app that has only the packed files. It needs `make lockrefresh`.
set -euo pipefail
cd "$(dirname "$0")"; work=$PWD/.wippy/pack; rm -rf "$work"; mkdir -p "$work/app/.wippy/vendor"
cp -r src wippy.yaml wippy.lock .wippy.yaml "$work/app/"
cp -r .wippy/vendor/. "$work/app/.wippy/vendor/"
sed -i '/^  replacements:/,/^vars:/{/^  replacements:/d;/^    /d}; /^workspace:/d' "$work/app/.wippy.yaml"
source=..
module=$(sed -n 's/^organization: *//p' $source/wippy.yaml)/$(sed -n 's/^module: *//p' $source/wippy.yaml)
# The files that a release carries are named in the manifest of the module.
embed=$(sed -n '/^embed:/,/^[a-z]/s/^  - *//p' $source/wippy.yaml | paste -sd,)
file="$work/$(basename $module).wapp"
"${WIPPY:-wippy}" pack --module "$module" --embed "$embed" "$file" > "$work/pack.log" 2>&1 || { tail -5 "$work/pack.log"; exit 1; }
version=$(grep -A1 "name: $module\$" wippy.lock | sed -n 's/.*version: *//p')
mkdir -p "$work/app/.wippy/vendor/$(dirname $module)"
cp "$file" "$work/app/.wippy/vendor/$module-$version.wapp"
sed -i "\\#name: $module\$#{n;s#\$#\n      hash: $(sha256sum "$file" | cut -d' ' -f1)#}" "$work/app/wippy.lock"
echo "$module $version: $(du -k "$file" | cut -f1) KB"
cd "$work/app"
for suite in docs api history; do
  "${WIPPY:-wippy}" test -o app:gateway:addr=:19346 "$suite" > "$work/$suite.log" 2>&1 || true
  grep -aq PASSED "$work/$suite.log" && ! grep -aqE "FAILED|No tests found" "$work/$suite.log" || { echo "FAIL: $suite with the packed modules, see $work/$suite.log"; exit 1; }
done
echo "PASS: the packed modules work"
