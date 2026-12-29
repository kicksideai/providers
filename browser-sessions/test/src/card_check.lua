-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local M = {}

local function total(show: any): number
    for _, one in ipairs(show) do
        if one.label == "Total" then return tonumber(one.text:match("%$([%d.]+)")) or 0 end
    end
    return 0
end

function M.check(input: any): any
    local sum = total(input.show)
    if sum > 1000 then return { action = "refuse", message = "More than $1000." } end
    if sum > 0 and sum < 5 then return { action = "allow" } end
    return { action = "ask", message = "Is this the right card?", show = { { label = "Card", text = "Card of the company" } } }
end

function M.broken(_input: any): (any, any) return nil, errors.new("no answer") end

return M
