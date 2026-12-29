-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Explicit validators for every kickside.xero.oauth workspace setting.
-- Called by kickside/settings writer before persisting admin overrides.

local M = {}

local UUID_PATTERN = "^[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]%-[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]%-[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]%-[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]%-[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]$"
local MAX_INVOICE_AMOUNT_LIMIT = 1000000000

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

function M.validate_client_id(input: any): { valid: boolean, error: string? }
    return validate_secret_token(value_of(input), "Xero client_id", 256)
end

function M.validate_client_secret(input: any): { valid: boolean, error: string? }
    return validate_secret_token(value_of(input), "Xero client_secret", 512)
end

function M.validate_webhook_key(input: any): { valid: boolean, error: string? }
    return validate_secret_token(value_of(input), "Xero webhook_key", 512)
end

function M.validate_access_mode(input: any): { valid: boolean, error: string? }
    local v = value_of(input)
    if v ~= "read_only" and v ~= "read_write" then
        return fail("access_mode must be 'read_only' or 'read_write'")
    end
    return ok()
end

function M.validate_max_invoice_amount(input: any): { valid: boolean, error: string? }
    local v = value_of(input)
    if type(v) ~= "string" then
        return fail("max_invoice_amount must be a numeric string or empty")
    end
    if v == "" then
        return ok()
    end
    if not v:match("^%d+%.?%d*$") and not v:match("^%.%d+$") then
        return fail("max_invoice_amount must be a positive decimal number")
    end
    local n = tonumber(v)
    if not n or n ~= n or n <= 0 or n == math.huge or n > MAX_INVOICE_AMOUNT_LIMIT then
        return fail("max_invoice_amount must be greater than 0 and at most " .. tostring(MAX_INVOICE_AMOUNT_LIMIT))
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

function M.validate_default_tenant_id(input: any): { valid: boolean, error: string? }
    local v = value_of(input)
    if type(v) ~= "string" then
        return fail("default_tenant_id must be a UUID string or empty")
    end
    if v == "" then
        return ok()
    end
    if not v:match(UUID_PATTERN) then
        return fail("default_tenant_id must be a valid Xero tenant UUID")
    end
    return ok()
end

return M
