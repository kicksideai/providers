-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Settings validators for every kickside.calendly.oauth:* workspace setting.

local url_guard = require("url_guard")

local function extract_value(input: any): any
    if type(input) == "table" then
        return (input :: { [string]: any }).value
    end
    return input
end

local function validate_optional_secret(val: any, label: string, max_len: number): { valid: boolean, error?: string }
    if val == nil or val == "" then
        return { valid = true }
    end
    if type(val) ~= "string" then
        return { valid = false, error = label .. " must be a string" }
    end
    if val:find("[%c%s]") then
        return { valid = false, error = label .. " must not contain whitespace or control characters" }
    end
    if #val > max_len then
        return { valid = false, error = label .. " exceeds maximum length of " .. tostring(max_len) }
    end
    return { valid = true }
end

local function validate_client_id(input: any): { valid: boolean, error?: string }
    return validate_optional_secret(extract_value(input), "client_id", 256)
end

local function validate_client_secret(input: any): { valid: boolean, error?: string }
    return validate_optional_secret(extract_value(input), "client_secret", 512)
end

local function validate_webhook_signing_key(input: any): { valid: boolean, error?: string }
    return validate_optional_secret(extract_value(input), "webhook_signing_key", 512)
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

local function validate_default_organization_uri(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then
        return { valid = true }
    end
    local _, _, err = url_guard.validate_calendly_uri(val, "organization")
    if err then
        return { valid = false, error = tostring(err) }
    end
    return { valid = true }
end

local function validate_allowed_invitee_domains(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then
        return { valid = true }
    end
    local _, err = url_guard.validate_allowed_invitee_domains(val)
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
    validate_client_id = validate_client_id,
    validate_client_secret = validate_client_secret,
    validate_webhook_signing_key = validate_webhook_signing_key,
    validate_access_mode = validate_access_mode,
    validate_default_organization_uri = validate_default_organization_uri,
    validate_allowed_invitee_domains = validate_allowed_invitee_domains,
    validate_timeout_seconds = validate_timeout_seconds,
}
