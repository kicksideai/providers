-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Settings validators for kickside.figma.oauth:* settings.

local url_guard = require("url_guard")

local function extract_value(input: any): any
    if type(input) == "table" then
        return (input :: { [string]: any }).value
    end
    return input
end

local function validate_secret_setting(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then
        return { valid = true }
    end
    if type(val) ~= "string" then
        return { valid = false, error = "secret setting must be a string" }
    end
    if val:find("[%c]") then
        return { valid = false, error = "secret setting must not contain control characters" }
    end
    if #val > 512 then
        return { valid = false, error = "secret setting exceeds maximum length of 512" }
    end
    return { valid = true }
end

local function validate_webhook_passcode(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then
        return { valid = true }
    end
    local _, err = url_guard.validate_webhook_passcode(val)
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

local function validate_default_team_id(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then
        return { valid = true }
    end
    local _, err = url_guard.validate_team_id(val)
    if err then
        return { valid = false, error = tostring(err) }
    end
    return { valid = true }
end

local function validate_allowed_file_keys(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then
        return { valid = true }
    end
    local _, err = url_guard.validate_allowed_file_keys(val)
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
    validate_secret_setting = validate_secret_setting,
    validate_webhook_passcode = validate_webhook_passcode,
    validate_access_mode = validate_access_mode,
    validate_default_team_id = validate_default_team_id,
    validate_allowed_file_keys = validate_allowed_file_keys,
    validate_timeout_seconds = validate_timeout_seconds,
}
