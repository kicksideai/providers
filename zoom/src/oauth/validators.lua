-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Settings validators for every declared kickside.zoom.oauth:* setting.

local url_guard = require("url_guard")

local function extract_value(input: any): any
    if type(input) == "table" then
        return (input :: { [string]: any }).value
    end
    return input
end

local function validate_client_id(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then return { valid = true } end
    local _, err = url_guard.validate_secret_setting(val, "client_id")
    if err then return { valid = false, error = tostring(err) } end
    return { valid = true }
end

local function validate_client_secret(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then return { valid = true } end
    local _, err = url_guard.validate_secret_setting(val, "client_secret")
    if err then return { valid = false, error = tostring(err) } end
    return { valid = true }
end

local function validate_webhook_secret_token(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then return { valid = true } end
    local _, err = url_guard.validate_secret_setting(val, "webhook_secret_token")
    if err then return { valid = false, error = tostring(err) } end
    return { valid = true }
end

local function validate_access_mode(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then
        return { valid = false, error = "access_mode must be 'read_only' or 'read_write'" }
    end
    local _, err = url_guard.validate_access_mode(val)
    if err then return { valid = false, error = tostring(err) } end
    return { valid = true }
end

local function validate_allowed_host_domains(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then return { valid = true } end
    local _, err = url_guard.validate_allowed_host_domains(val)
    if err then return { valid = false, error = tostring(err) } end
    return { valid = true }
end

local function validate_default_user_id(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then
        return { valid = false, error = "default_user_id must be 'me', a Zoom user ID, or an email address" }
    end
    local _, err = url_guard.validate_user_id(val, "default_user_id")
    if err then return { valid = false, error = tostring(err) } end
    return { valid = true }
end

local function validate_timeout_seconds(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then
        return { valid = false, error = "timeout_seconds must be an integer string between 5 and 120" }
    end
    local _, err = url_guard.validate_timeout_seconds(val)
    if err then return { valid = false, error = tostring(err) } end
    return { valid = true }
end

return {
    validate_client_id = validate_client_id,
    validate_client_secret = validate_client_secret,
    validate_webhook_secret_token = validate_webhook_secret_token,
    validate_access_mode = validate_access_mode,
    validate_allowed_host_domains = validate_allowed_host_domains,
    validate_default_user_id = validate_default_user_id,
    validate_timeout_seconds = validate_timeout_seconds,
}
