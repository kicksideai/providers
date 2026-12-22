#!/usr/bin/env bash
# SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
# seed_source.sh <harness> <target> "<module=version ...>"
# Writes the source tree a released version installs into: the harness host
# resources and dependencies with every listed module pinned.
set -euo pipefail

harness=$1 target=$2 pins=$3
mkdir -p "$target"
for directory in env models fixtures upgrade; do
    mkdir "$target/$directory"
    for file in "$harness/$directory"/*; do ln -s "$file" "$target/$directory/"; done
done
ln -s "$harness"/analysis_*.lua "$harness/key_owner_http.lua" "$target/"

# Executable harness entries link against the current sources; only the listed
# ones serve the seed.
host_entries() {
    awk -v keep="$1" '
        function flush() {
            if (block != "" && (!executable || index(" " keep " ", " " name " "))) printf "%s", block
            block = ""; executable = 0; name = ""
        }
        /^  - name:/ { flush(); name = $3; listed = 1 }
        !listed { print; next }
        /^    kind: (function|library|process)\.lua/ { executable = 1 }
        { block = block $0 "\n" }
        END { flush() }
    ' "$2"
}

host_entries "" "$harness/_index.yaml" | awk -v pins="$pins" -v quote="'" '
    BEGIN { count = split(pins, list, " "); for (i = 1; i <= count; i++) { split(list[i], pair, "="); version[pair[1]] = pair[2] } }
    function flush() {
        if (component in version) { sub(/\n    version: [^\n]*/, "\n    version: " quote version[component] quote, block); used[component] = 1 }
        printf "%s", block; block = ""; component = ""
    }
    /^  - name:/ { flush() }
    $1 == "component:" { component = $2 }
    { block = block $0 "\n" }
    END {
        flush()
        for (module in version) if (!(module in used)) {
            name = module; sub(/.*\//, "", name)
            printf "\n  - name: seed.%s\n    kind: ns.dependency\n    component: %s\n    version: %s%s%s\n", name, module, quote, version[module], quote
        }
    }
' > "$target/_index.yaml"
host_entries "embed generate structured_output" "$harness/analysis_entrypoints.yaml" > "$target/analysis_entrypoints.yaml"
host_entries "key_owner_http" "$harness/key_owner.yaml" > "$target/key_owner.yaml"
host_entries "" "$harness/migration_rollback.yaml" > "$target/migration_rollback.yaml"
