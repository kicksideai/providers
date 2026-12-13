-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local canonical = require("canonical")

local M = {}

function M.of(row: {[string]: unknown}, fields: string): string?
    local selected = {}
    for name in fields:gmatch("[^,]+") do
        selected[name] = row[name]
    end
    return (canonical.hash(selected))
end

return M
