-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Narrow-scope test probe executing real capacity_http.wrap under ONLY
-- kickside.pipedrive.security:component_oauth_read + app:narrow_db_only (NO app:user wildcard).

local capacity_http = require("capacity_http")

local function run(args: any): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local wrapped = capacity_http.wrap(function(c: any)
        if a.simulate_429 == true then
            return {
                success = false,
                status_code = 429,
                error_kind = "rate_limited",
                retry_after_ms = tonumber(a.retry_after_ms) or 5000,
                error = "Pipedrive rate limit exceeded",
            }, nil
        end
        return { success = true, status_code = 200, echoed = c.component_id }, nil
    end)
    return wrapped({ component_id = a.component_id })
end

return { run = run }
