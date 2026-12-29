-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Narrow-scope test probe executing real capacity_http.wrap under ONLY
-- kickside.calendly.security:component_oauth_read + app:db_only (ZERO app:user!).

local capacity_http = require("capacity_http")

local function run_probe(input: any): (any?, error?)
    local a = type(input) == "table" and (input :: { [string]: any }) or {}
    if a.mode == "rate_limit_429" then
        local inner_hits = 0
        local wrapped_429 = capacity_http.wrap(function(_conn: any)
            inner_hits = inner_hits + 1
            return {
                success = false,
                status_code = 429,
                error_kind = "rate_limited",
                retry_after_ms = tonumber(a.retry_after_ms) or 5000,
                error = "Calendly rate limit exceeded",
            }, nil
        end)
        local r1, e1 = wrapped_429({ component_id = a.component_id })
        local r2, e2 = wrapped_429({ component_id = a.component_id })
        local e2_det = e2 and e2:details() or nil
        return {
            r1 = r1,
            e1 = e1 and tostring(e1) or nil,
            r2 = r2,
            e2_is_rate_limited = e2 ~= nil and errors.is(e2, errors.RATE_LIMITED),
            e2_scope = type(e2_det) == "table" and (e2_det :: { [string]: any }).scope or nil,
            inner_hits = inner_hits,
        }, nil
    end

    local wrapped = capacity_http.wrap(function(conn: any)
        return { success = true, component_id = conn.component_id }, nil
    end)
    return wrapped({ component_id = a.component_id })
end

return { run_probe = run_probe }
