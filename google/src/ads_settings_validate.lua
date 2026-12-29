-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Settings validators for Google Ads workspace guardrails in kickside.google.

local ads_gaql = require("ads_gaql")

local function extract_value(input: any): any
    if type(input) == "table" then
        return (input :: { [string]: any }).value
    end
    return input
end

local function ads_access_mode(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then
        return { valid = false, error = "ads_access_mode must be 'read_only' or 'read_write'" }
    end
    local _, err = ads_gaql.validate_access_mode(val)
    if err then return { valid = false, error = tostring(err) } end
    return { valid = true }
end

local function ads_default_customer_id(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then return { valid = true } end
    local _, err = ads_gaql.validate_customer_id(val, "ads_default_customer_id")
    if err then return { valid = false, error = tostring(err) } end
    return { valid = true }
end

local function ads_login_customer_id(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then return { valid = true } end
    local _, err = ads_gaql.validate_customer_id(val, "ads_login_customer_id")
    if err then return { valid = false, error = tostring(err) } end
    return { valid = true }
end

local function ads_allowed_customer_ids(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then return { valid = true } end
    local _, _, err = ads_gaql.validate_allowed_customer_ids(val)
    if err then return { valid = false, error = tostring(err) } end
    return { valid = true }
end

local function ads_max_daily_budget_micros(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then return { valid = true } end
    local _, err = ads_gaql.validate_max_daily_budget_micros(val)
    if err then return { valid = false, error = tostring(err) } end
    return { valid = true }
end

local function ads_timeout_seconds(input: any): { valid: boolean, error?: string }
    local val = extract_value(input)
    if val == nil or val == "" then
        return { valid = false, error = "ads_timeout_seconds must be an integer between 5 and 120" }
    end
    local _, err = ads_gaql.validate_timeout_seconds(val)
    if err then return { valid = false, error = tostring(err) } end
    return { valid = true }
end

return {
    ads_access_mode = ads_access_mode,
    ads_default_customer_id = ads_default_customer_id,
    ads_login_customer_id = ads_login_customer_id,
    ads_allowed_customer_ids = ads_allowed_customer_ids,
    ads_max_daily_budget_micros = ads_max_daily_budget_micros,
    ads_timeout_seconds = ads_timeout_seconds,
}
