-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Explicit validators for every kickside.pipedrive.oauth workspace setting.
-- Called by kickside/settings writer before persisting admin overrides.

local M = {}

local MAX_DEAL_VALUE_LIMIT = 1000000000
local MAX_PIPELINE_LIST_ITEMS = 100
local MAX_SAFE_INT = 9007199254740991

local function ok(): { valid: boolean }
    return { valid = true }
end

local function fail(msg: string): { valid: boolean, error: string }
    return { valid = false, error = msg }
end

local function value_of(input: any): any
    if type(input) == "table" then
        return (input :: { [string]: any }).value
    end
    return input
end

local function trim(s: string): string
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function validate_secret_token(raw: any, label: string, max_len: number, allow_colon: boolean): { valid: boolean, error: string? }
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
    if not allow_colon and raw:find(":", 1, true) then
        return fail(label .. " must not contain ':'")
    end
    return ok()
end

function M.validate_client_id(input: any): { valid: boolean, error: string? }
    return validate_secret_token(value_of(input), "Pipedrive client_id", 256, false)
end

function M.validate_client_secret(input: any): { valid: boolean, error: string? }
    return validate_secret_token(value_of(input), "Pipedrive client_secret", 512, false)
end

function M.validate_webhook_secret(input: any): { valid: boolean, error: string? }
    local v = value_of(input)
    local res = validate_secret_token(v, "Pipedrive webhook_secret", 512, true)
    if not res.valid then return res end
    if type(v) == "string" and v ~= "" then
        local colon_pos = v:find(":", 1, true)
        if colon_pos then
            local user_part = v:sub(1, colon_pos - 1)
            local pass_part = v:sub(colon_pos + 1)
            if user_part == "" or pass_part == "" then
                return fail("Pipedrive webhook_secret in user:password form must have non-empty username and password")
            end
        end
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

function M.validate_allowed_pipeline_ids(input: any): { valid: boolean, error: string? }
    local v = value_of(input)
    if type(v) ~= "string" then
        return fail("allowed_pipeline_ids must be a comma-separated list of positive integer IDs or empty")
    end
    local cleaned = trim(v)
    if cleaned == "" then
        return ok()
    end
    if cleaned:find("[%c]") then
        return fail("allowed_pipeline_ids must not contain control characters")
    end
    local count = 0
    for seg in (cleaned .. ","):gmatch("([^,]*),") do
        local item = trim(seg)
        if item == "" then
            return fail("allowed_pipeline_ids must not contain empty entries")
        end
        if not item:match("^[1-9]%d*$") then
            return fail("allowed_pipeline_ids entries must be positive integers")
        end
        local n = tonumber(item)
        if not n or n ~= math.floor(n) or n < 1 or n > MAX_SAFE_INT then
            return fail("allowed_pipeline_ids contains an out-of-range integer")
        end
        count = count + 1
        if count > MAX_PIPELINE_LIST_ITEMS then
            return fail("allowed_pipeline_ids exceeds maximum of " .. tostring(MAX_PIPELINE_LIST_ITEMS) .. " pipeline IDs")
        end
    end
    return ok()
end

function M.validate_max_deal_value(input: any): { valid: boolean, error: string? }
    local v = value_of(input)
    if type(v) ~= "string" then
        return fail("max_deal_value must be a numeric string or empty")
    end
    if v == "" then
        return ok()
    end
    if not v:match("^%d+%.?%d*$") and not v:match("^%.%d+$") then
        return fail("max_deal_value must be a positive decimal number")
    end
    local n = tonumber(v)
    if not n or n ~= n or n <= 0 or n == math.huge or n > MAX_DEAL_VALUE_LIMIT then
        return fail("max_deal_value must be greater than 0 and at most " .. tostring(MAX_DEAL_VALUE_LIMIT))
    end
    return ok()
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
