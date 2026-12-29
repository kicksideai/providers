-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Explicit validators for every kickside.grafana.settings workspace setting.
-- Called by kickside/settings before persisting admin overrides.

local M = {}

local function ok(): { valid: boolean }
    return { valid = true }
end

local function fail(msg: string): { valid: boolean, error: string }
    return { valid = false, error = msg }
end

local function trim(v: string): string
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function value_of(input: any): any
    if type(input) == "table" then
        return (input :: { [string]: any }).value
    end
    return input
end

local function validate_uid_csv(raw: any, label: string): { valid: boolean, error: string? }
    if type(raw) ~= "string" then
        return fail(label .. " must be a comma-separated string of UIDs or empty")
    end
    local cleaned = trim(raw)
    if cleaned == "" then
        return ok()
    end
    if #cleaned > 2048 then
        return fail(label .. " exceeds maximum length of 2048 characters")
    end
    local count = 0
    for part in (cleaned .. ","):gmatch("([^,]*),") do
        local uid = trim(part)
        if uid == "" then
            return fail(label .. " must not contain empty UID entries")
        end
        if #uid > 64 or not uid:match("^[A-Za-z0-9_%-]+$") then
            return fail(label .. " contains invalid UID '" .. uid .. "' (allowed: A-Z, a-z, 0-9, _, -, max 64 chars)")
        end
        count = count + 1
        if count > 100 then
            return fail(label .. " may contain at most 100 UIDs")
        end
    end
    return ok()
end

local function validate_int_range(raw: any, label: string, min_val: number, max_val: number): { valid: boolean, error: string? }
    if type(raw) ~= "string" then
        return fail(label .. " must be an integer string between " .. tostring(min_val) .. " and " .. tostring(max_val))
    end
    local s = trim(raw)
    if not s:match("^%d+$") then
        return fail(label .. " must be an integer between " .. tostring(min_val) .. " and " .. tostring(max_val))
    end
    local n = tonumber(s)
    if not n or n ~= n or n < min_val or n > max_val then
        return fail(label .. " must be between " .. tostring(min_val) .. " and " .. tostring(max_val))
    end
    return ok()
end

function M.validate_access_mode(input: any): { valid: boolean, error: string? }
    local v = value_of(input)
    if v ~= "read_only" and v ~= "read_write" then
        return fail("access_mode must be 'read_only' or 'read_write'")
    end
    return ok()
end

function M.validate_allowed_datasource_uids(input: any): { valid: boolean, error: string? }
    return validate_uid_csv(value_of(input), "allowed_datasource_uids")
end

function M.validate_allowed_folder_uids(input: any): { valid: boolean, error: string? }
    return validate_uid_csv(value_of(input), "allowed_folder_uids")
end

function M.validate_max_query_range_seconds(input: any): { valid: boolean, error: string? }
    return validate_int_range(value_of(input), "max_query_range_seconds", 60, 2592000)
end

function M.validate_max_silence_duration_seconds(input: any): { valid: boolean, error: string? }
    return validate_int_range(value_of(input), "max_silence_duration_seconds", 60, 604800)
end

function M.validate_timeout_seconds(input: any): { valid: boolean, error: string? }
    return validate_int_range(value_of(input), "timeout_seconds", 5, 120)
end

function M.validate_webhook_secret(input: any): { valid: boolean, error: string? }
    local raw = value_of(input)
    if type(raw) ~= "string" then
        return fail("webhook_secret must be a string")
    end
    if raw == "" then
        return ok()
    end
    if #raw > 512 then
        return fail("webhook_secret exceeds maximum length of 512 characters")
    end
    if raw:find("[%c%s]") then
        return fail("webhook_secret must not contain whitespace or control characters")
    end
    return ok()
end

return M
