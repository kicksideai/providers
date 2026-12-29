-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Explicit validators for every kickside.asana.oauth workspace setting.
-- Called by kickside/settings writer before persisting admin overrides.

local M = {}

local GID_PATTERN = "^[0-9]+$"
local MAX_GID_LEN = 64
local MAX_ALLOWLIST_ENTRIES = 200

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

local function validate_secret_token(raw: any, label: string, max_len: number): { valid: boolean, error: string? }
    if type(raw) ~= "string" then
        return fail(label .. " must be a string")
    end
    if raw == "" then
        return ok()
    end
    if #raw > max_len then
        return fail(label .. " exceeds maximum length of " .. tostring(max_len) .. " characters")
    end
    if raw:find("[%c%s]") then
        return fail(label .. " must not contain whitespace or control characters")
    end
    return ok()
end

local function validate_gid_list(raw: any, label: string): { valid: boolean, error: string? }
    if type(raw) ~= "string" then
        return fail(label .. " must be a comma-separated string of numeric Asana GIDs or empty")
    end
    local cleaned = trim(raw)
    if cleaned == "" then
        return ok()
    end
    if #cleaned > 4096 then
        return fail(label .. " exceeds maximum length of 4096 characters")
    end
    local count = 0
    for part in (cleaned .. ","):gmatch("([^,]*),") do
        local gid = trim(part)
        if gid == "" or #gid > MAX_GID_LEN or not gid:match(GID_PATTERN) then
            return fail(label .. " must contain only non-empty numeric Asana GIDs separated by commas")
        end
        count = count + 1
        if count > MAX_ALLOWLIST_ENTRIES then
            return fail(label .. " exceeds maximum of " .. tostring(MAX_ALLOWLIST_ENTRIES) .. " entries")
        end
    end
    return ok()
end

function M.validate_client_id(input: any): { valid: boolean, error: string? }
    return validate_secret_token(value_of(input), "Asana client_id", 256)
end

function M.validate_client_secret(input: any): { valid: boolean, error: string? }
    return validate_secret_token(value_of(input), "Asana client_secret", 512)
end

function M.validate_webhook_secret(input: any): { valid: boolean, error: string? }
    return validate_secret_token(value_of(input), "Asana webhook_secret", 512)
end

function M.validate_access_mode(input: any): { valid: boolean, error: string? }
    local v = value_of(input)
    if v ~= "read_only" and v ~= "read_write" then
        return fail("access_mode must be 'read_only' or 'read_write'")
    end
    return ok()
end

function M.validate_default_workspace_gid(input: any): { valid: boolean, error: string? }
    local v = value_of(input)
    if type(v) ~= "string" then
        return fail("default_workspace_gid must be a numeric Asana GID string or empty")
    end
    local cleaned = trim(v)
    if cleaned == "" then
        return ok()
    end
    if #cleaned > MAX_GID_LEN or not cleaned:match(GID_PATTERN) then
        return fail("default_workspace_gid must be a numeric Asana GID")
    end
    return ok()
end

function M.validate_allowed_workspace_gids(input: any): { valid: boolean, error: string? }
    return validate_gid_list(value_of(input), "allowed_workspace_gids")
end

function M.validate_allowed_project_gids(input: any): { valid: boolean, error: string? }
    return validate_gid_list(value_of(input), "allowed_project_gids")
end

function M.validate_timeout_seconds(input: any): { valid: boolean, error: string? }
    local v = value_of(input)
    if type(v) ~= "string" then
        return fail("timeout_seconds must be an integer string between 5 and 120")
    end
    if not v:match("^%d+$") then
        return fail("timeout_seconds must be an integer between 5 and 120")
    end
    local n = tonumber(v)
    if not n or n ~= n or n < 5 or n > 120 then
        return fail("timeout_seconds must be an integer between 5 and 120")
    end
    return ok()
end

return M
