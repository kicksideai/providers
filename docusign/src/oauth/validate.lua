-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Declarative kickside.settings:definition validate_func validators for
-- kickside.docusign.oauth workspace settings.

local M = {}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function ok_result(): { valid: boolean }
    return { valid = true }
end

local function fail_result(msg: string): { valid: boolean, error: string }
    return { valid = false, error = msg }
end

local function valid_domain(raw: string): boolean
    local d = trim(raw):lower()
    if #d < 3 or #d > 253 then return false end
    if d:find("[%c%s@/\\:?#%*]") then return false end
    if d:sub(1, 1) == "." or d:sub(-1, -1) == "." or d:find("..", 1, true) then
        return false
    end
    local labels = 0
    for label in d:gmatch("[^.]+") do
        labels = labels + 1
        if #label < 1 or #label > 63 then return false end
        if not label:match("^[a-z0-9][a-z0-9%-]*[a-z0-9]$") and not label:match("^[a-z0-9]$") then
            return false
        end
    end
    return labels >= 2
end

local function validate_client_id_field(args: any, field: string): { valid: boolean, error: string? }
    local val = type(args) == "table" and (args :: { [string]: any }).value or nil
    if type(val) ~= "string" then
        return fail_result(field .. " must be a string")
    end
    if val == "" then return ok_result() end
    if trim(val) ~= val or val:find("[%c%s]") or #val > 256 then
        return fail_result(field .. " must be a non-empty printable string (max 256 chars, no whitespace)")
    end
    return ok_result()
end

local function validate_client_secret_field(args: any, field: string): { valid: boolean, error: string? }
    local val = type(args) == "table" and (args :: { [string]: any }).value or nil
    if type(val) ~= "string" then
        return fail_result(field .. " must be a string")
    end
    if val == "" then return ok_result() end
    if trim(val) ~= val or val:find("[%c%s]") or #val > 512 then
        return fail_result(field .. " must be a non-empty printable string (max 512 chars, no whitespace)")
    end
    return ok_result()
end

local function validate_account_id_field(args: any, field: string): { valid: boolean, error: string? }
    local val = type(args) == "table" and (args :: { [string]: any }).value or nil
    if type(val) ~= "string" then
        return fail_result(field .. " must be a string")
    end
    if val == "" then return ok_result() end
    if trim(val) ~= val or #val > 128 or not val:match("^[A-Za-z0-9][A-Za-z0-9_%-]*$") then
        return fail_result(field .. " must be a valid DocuSign account identifier")
    end
    return ok_result()
end

function M.client_id(args: any): { valid: boolean, error: string? }
    return validate_client_id_field(args, "client_id")
end

function M.client_secret(args: any): { valid: boolean, error: string? }
    return validate_client_secret_field(args, "client_secret")
end

function M.demo_client_id(args: any): { valid: boolean, error: string? }
    return validate_client_id_field(args, "demo_client_id")
end

function M.demo_client_secret(args: any): { valid: boolean, error: string? }
    return validate_client_secret_field(args, "demo_client_secret")
end

function M.default_account_id(args: any): { valid: boolean, error: string? }
    return validate_account_id_field(args, "default_account_id")
end

function M.demo_default_account_id(args: any): { valid: boolean, error: string? }
    return validate_account_id_field(args, "demo_default_account_id")
end

function M.access_mode(args: any): { valid: boolean, error: string? }
    local val = type(args) == "table" and (args :: { [string]: any }).value or nil
    if val ~= "read_only" and val ~= "read_write" then
        return fail_result("access_mode must be 'read_only' or 'read_write'")
    end
    return ok_result()
end

function M.allowed_recipient_domains(args: any): { valid: boolean, error: string? }
    local val = type(args) == "table" and (args :: { [string]: any }).value or nil
    if type(val) ~= "string" then
        return fail_result("allowed_recipient_domains must be a string")
    end
    local cleaned = trim(val)
    if cleaned == "" then return ok_result() end
    if #cleaned > 2048 or cleaned:find("[%c]") then
        return fail_result("allowed_recipient_domains is too long or contains control characters")
    end
    local count = 0
    for part in (cleaned .. ","):gmatch("([^,]*),") do
        local item = trim(part)
        if item == "" then
            return fail_result("allowed_recipient_domains must not contain empty entries")
        end
        if not valid_domain(item) then
            return fail_result("allowed_recipient_domains contains invalid domain: " .. item)
        end
        count = count + 1
    end
    if count == 0 then
        return fail_result("allowed_recipient_domains must contain at least one valid domain when non-empty")
    end
    return ok_result()
end

function M.timeout_seconds(args: any): { valid: boolean, error: string? }
    local val = type(args) == "table" and (args :: { [string]: any }).value or nil
    local n = tonumber(val)
    if type(n) ~= "number" or n ~= n or n ~= math.floor(n) or n < 5 or n > 120 then
        return fail_result("timeout_seconds must be an integer between 5 and 120")
    end
    return ok_result()
end

function M.connect_hmac_key(args: any): { valid: boolean, error: string? }
    local val = type(args) == "table" and (args :: { [string]: any }).value or nil
    if type(val) ~= "string" then
        return fail_result("connect_hmac_key must be a string")
    end
    if val == "" then return ok_result() end
    if trim(val) ~= val or val:find("[%c]") or #val > 512 then
        return fail_result("connect_hmac_key must be a non-empty printable secret (max 512 chars, no control characters)")
    end
    return ok_result()
end

return M
