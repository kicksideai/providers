#!/bin/sh
# SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
# Every place in src that calls a registry function itself, as "file count".
# sdk/sdk.lua is the only one that calls a function the caller names: it asks the approval
# guard first. Its other calls, and those of every other file, go to this module's own
# functions. runner/run_code.lua hands the guard into the sandbox, which has a context of its
# own. A new place is added here with its reason.
# The check counts lines per file: it notices an added call, not one exchanged for another.
set -eu
cd "$(dirname -- "$0")/.."

expected=$(cat <<'LIST'
src/api/assist.lua 1
src/api/recommend_tools.lua 1
src/generator/gen_node.lua 1
src/generator/generate_code.lua 1
src/runner/run_code.lua 1
src/sdk/sdk.lua 4
src/traits/recommend_tools_tool.lua 1
src/traits/run_code_tool.lua 1
LIST
)
actual=$(grep -rE '^[^-]*funcs( :: any\))?\.(new|call|async)\(' src --include='*.lua' | cut -d: -f1 | LC_ALL=C sort | uniq -c | awk '{print $2, $1}')
if [ "$actual" != "$expected" ]; then
    echo "direct function calls differ from the declared list in code_execution/scripts/direct-calls.sh:"
    printf '%s\n' "$actual"
    exit 1
fi
