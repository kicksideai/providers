-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local capacity_http = require("capacity_http")

local function probe(input: any): (any?, error?)
    local wrapped = capacity_http.wrap(function(_conn: any)
        if type(input) == "table" and input.simulate_429 == true then
            return {
                success = false,
                status_code = 429,
                error_kind = "rate_limited",
                retry_after_ms = tonumber(input.retry_after_ms) or 5000,
                error = "Figma API error (HTTP 429): Rate limit exceeded",
            }, nil
        end
        return { success = true, status_code = 200, data = { ok = true } }, nil
    end)
    return wrapped({ component_id = input.component_id })
end

return { probe = probe }
