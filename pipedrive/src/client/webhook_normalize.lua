-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pure zero-policy Pipedrive Webhooks v2 JSON payload normalizer with
-- recursive secret key-name and token-pattern scrubbing.
-- Imports zero connection, secret, config, or HTTP libraries.

local json = require("json")

local M = {}

local MAX_SCRUB_DEPTH = 32

local SENSITIVE_KEY_EXACT: { [string]: boolean } = {
    token = true,
    access_token = true,
    refresh_token = true,
    id_token = true,
    api_token = true,
    api_key = true,
    apikey = true,
    secret = true,
    client_secret = true,
    webhook_secret = true,
    signing_secret = true,
    password = true,
    passwd = true,
    pwd = true,
    http_auth_password = true,
    authorization = true,
    auth_header = true,
    cookie = true,
    set_cookie = true,
    private_key = true,
    session_id = true,
    credential = true,
    credentials = true,
    bearer = true,
    ["x-api-token"] = true,
    ["x-pipedrive-webhook-secret"] = true,
    ["x-webhook-secret"] = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

local function opt_str(v: any): string?
    if type(v) == "number" then
        return tostring(v)
    end
    if type(v) ~= "string" then return nil end
    local s = trim(v)
    return s ~= "" and s or nil
end

local function is_sensitive_key(k: string): boolean
    local lowered = k:lower()
    if SENSITIVE_KEY_EXACT[lowered] then
        return true
    end
    if lowered:find("secret", 1, true)
        or lowered:find("password", 1, true)
        or lowered:find("passwd", 1, true)
        or lowered:find("api_key", 1, true)
        or lowered:find("apikey", 1, true)
        or lowered:find("api_token", 1, true)
        or lowered:find("access_token", 1, true)
        or lowered:find("refresh_token", 1, true)
        or lowered:find("private_key", 1, true)
        or lowered:find("authorization", 1, true) then
        return true
    end
    return false
end

local function scrub_string(s: string): string
    local out = s
    out = out:gsub("[Bb][Ee][Aa][Rr][Ee][Rr]%s+[^%s\"';,%)%]}]+", "Bearer [REDACTED]")
    out = out:gsub("[Bb][Aa][Ss][Ii][Cc]%s+[A-Za-z0-9%+/=]+", "Basic [REDACTED]")
    out = out:gsub("eyJ[A-Za-z0-9_%-]+%.[A-Za-z0-9_%-]+%.[A-Za-z0-9_%-]+", "[REDACTED_JWT]")
    out = out:gsub("([Aa][Pp][Ii]_[Tt][Oo][Kk][Ee][Nn]=)[^&%s\"';,%)%]}]+", "%1[REDACTED]")
    out = out:gsub("([Xx]%-[Aa][Pp][Ii]%-[Tt][Oo][Kk][Ee][Nn]%s*:%s*)[^%s\"';,%)%]}]+", "%1[REDACTED]")
    return out
end

local function scrub_value(val: any, depth: number): any
    if depth > MAX_SCRUB_DEPTH then
        return "[TRUNCATED]"
    end
    local vt = type(val)
    if vt == "string" then
        return scrub_string(val :: string)
    end
    if vt ~= "table" then
        return val
    end
    local out: { [any]: any } = {}
    for k, v in pairs(val :: { [any]: any }) do
        if type(k) == "string" and is_sensitive_key(k) then
            out[k] = "[REDACTED]"
        else
            out[k] = scrub_value(v, depth + 1)
        end
    end
    return out
end

function M.normalize_payload(args: any): ({ [string]: any }?, error?)
    local raw_payload: any = args
    if type(args) == "table" and (args :: { [string]: any }).payload ~= nil then
        raw_payload = (args :: { [string]: any }).payload
    end

    local body: { [string]: any }
    if type(raw_payload) == "string" then
        local cleaned = trim(raw_payload)
        if cleaned == "" then
            return nil, invalid("Webhook payload must not be empty")
        end
        local decoded, d_err = json.decode(cleaned)
        if d_err or type(decoded) ~= "table" then
            return nil, invalid("Webhook payload must be valid JSON")
        end
        body = decoded :: { [string]: any }
    elseif type(raw_payload) == "table" then
        body = raw_payload :: { [string]: any }
    else
        return nil, invalid("Webhook payload must be a JSON string or object")
    end

    local meta = type(body.meta) == "table" and (body.meta :: { [string]: any }) or nil
    if not meta then
        return nil, invalid("Pipedrive Webhooks v2 payload is missing meta object")
    end

    local action = opt_str(meta.action)
    local entity = opt_str(meta.entity)
    if not action or not entity then
        return nil, invalid("Pipedrive Webhooks v2 meta must include action and entity")
    end
    action = action:lower()
    entity = entity:lower()

    local entity_id = opt_str(meta.entity_id)
    if not entity_id and type(body.data) == "table" and (body.data :: { [string]: any }).id ~= nil then
        entity_id = opt_str((body.data :: { [string]: any }).id)
    end
    if not entity_id and type(body.previous) == "table" and (body.previous :: { [string]: any }).id ~= nil then
        entity_id = opt_str((body.previous :: { [string]: any }).id)
    end

    local changed_fields: { string } = {}
    if type(body.previous) == "table" then
        for k, _ in pairs(body.previous :: { [string]: any }) do
            if type(k) == "string" then
                changed_fields[#changed_fields + 1] = k
            end
        end
        table.sort(changed_fields)
    end

    local safe_data = type(body.data) == "table" and scrub_value(body.data, 0) or nil
    local safe_previous = type(body.previous) == "table" and scrub_value(body.previous, 0) or nil

    return {
        success = true,
        provider = "pipedrive",
        version = opt_str(meta.version) or "2.0",
        event_type = action .. "." .. entity,
        action = action,
        entity = entity,
        entity_id = entity_id,
        company_id = opt_str(meta.company_id),
        user_id = opt_str(meta.user_id),
        timestamp = opt_str(meta.timestamp),
        attempt = tonumber(meta.attempt) or 1,
        correlation_id = opt_str(meta.correlation_id),
        changed_fields = changed_fields,
        data = safe_data,
        previous = safe_previous,
    }, nil
end

return M
