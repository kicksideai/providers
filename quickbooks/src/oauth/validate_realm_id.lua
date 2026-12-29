-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Settings validators for kickside.quickbooks.oauth:* admin settings.

local url_guard = require("url_guard")

local function extract_value(input: any): any
    if type(input) == "table" then
        return (input :: { [string]: any }).value
    end
    return input
end

local function validate(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then
        return { valid = true }
    end
    local _, err = url_guard.validate_realm_id(val)
    if err then
        return { valid = false, error = tostring(err) }
    end
    return { valid = true }
end

local function validate_environment(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then
        return { valid = false, error = "environment must be 'production' or 'sandbox'" }
    end
    local _, err = url_guard.validate_environment(val)
    if err then
        return { valid = false, error = tostring(err) }
    end
    return { valid = true }
end

local function validate_minor_version(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then
        return { valid = false, error = "minor_version must be 1-4 digits" }
    end
    local _, err = url_guard.validate_minor_version(val)
    if err then
        return { valid = false, error = tostring(err) }
    end
    return { valid = true }
end

local function validate_access_mode(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then
        return { valid = false, error = "access_mode must be 'read_only' or 'read_write'" }
    end
    local _, err = url_guard.validate_access_mode(val)
    if err then
        return { valid = false, error = tostring(err) }
    end
    return { valid = true }
end

local function validate_max_invoice_amount(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then
        return { valid = true }
    end
    local _, err = url_guard.validate_max_invoice_amount(val)
    if err then
        return { valid = false, error = tostring(err) }
    end
    return { valid = true }
end

local function validate_timeout_seconds(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then
        return { valid = false, error = "timeout_seconds must be an integer string between 5 and 120" }
    end
    local _, err = url_guard.validate_timeout_seconds(val)
    if err then
        return { valid = false, error = tostring(err) }
    end
    return { valid = true }
end

return {
    validate = validate,
    validate_environment = validate_environment,
    validate_minor_version = validate_minor_version,
    validate_access_mode = validate_access_mode,
    validate_max_invoice_amount = validate_max_invoice_amount,
    validate_timeout_seconds = validate_timeout_seconds,
}
