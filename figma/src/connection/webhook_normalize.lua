-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pure metadata-only Figma Webhooks v2 payload normalizer.
-- Zero policies, zero service import, zero secret access, zero outbound HTTP.
-- Always strips `passcode` completely and redacts any embedded token strings.

local json = require("json")
local url_guard = require("url_guard")

local M = {}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function safe_str(v: any, secrets: { string }): string?
    if type(v) ~= "string" then return nil end
    local s = trim(v)
    if s == "" then return nil end
    return url_guard.redact(s, secrets)
end

local function safe_id(v: any, secrets: { string }): string?
    local s = url_guard.id_to_string(v)
    if not s then return nil end
    return url_guard.redact(s, secrets)
end

local function safe_user(raw: any, secrets: { string }): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local id = safe_id(r.id, secrets)
    local handle = safe_str(r.handle, secrets)
    if not id and not handle then return nil end
    return {
        id = id,
        handle = handle,
    }
end

function M.normalize_webhook_payload(input: any): (any?, error?)
    local raw_payload: any = input
    if type(input) == "table" and (input :: { [string]: any }).payload ~= nil then
        raw_payload = (input :: { [string]: any }).payload
    end

    local obj: { [string]: any }? = nil
    if type(raw_payload) == "string" then
        local decoded, err = json.decode(raw_payload)
        if err or type(decoded) ~= "table" then
            return {
                success = false,
                error = "Figma webhook payload must be a valid JSON object",
            }, nil
        end
        obj = decoded :: { [string]: any }
    elseif type(raw_payload) == "table" then
        obj = raw_payload :: { [string]: any }
    else
        return {
            success = false,
            error = "Figma webhook payload must be a JSON string or object",
        }, nil
    end

    local p = obj :: { [string]: any }
    local secrets: { string } = {}
    local passcode_present = false
    if type(p.passcode) == "string" and trim(p.passcode) ~= "" then
        passcode_present = true
        secrets[#secrets + 1] = p.passcode
    end

    local event_type = safe_str(p.event_type, secrets)
    if not event_type then
        return {
            success = false,
            error = "Figma webhook payload is missing required event_type",
        }, nil
    end

    local event: { [string]: any } = {
        provider = "figma",
        event_type = event_type,
        webhook_id = safe_id(p.webhook_id, secrets),
        event_id = safe_id(p.event_id, secrets),
        timestamp = safe_str(p.timestamp, secrets),
        file_key = safe_str(p.file_key, secrets),
        file_name = safe_str(p.file_name, secrets),
        label = safe_str(p.label, secrets),
        description = safe_str(p.description, secrets),
        comment_id = safe_id(p.comment_id, secrets),
        parent_id = safe_id(p.parent_id, secrets),
        version_id = safe_id(p.version_id, secrets),
        triggered_by = safe_user(p.triggered_by, secrets),
        retries = type(p.retries) == "number" and math.floor(p.retries) or nil,
        passcode_present = passcode_present,
    }

    if type(p.comment) == "table" then
        local fragments: { string } = {}
        for _, frag in ipairs(p.comment :: { any }) do
            if type(frag) == "table" and type((frag :: { [string]: any }).text) == "string" then
                fragments[#fragments + 1] = url_guard.redact((frag :: { [string]: any }).text, secrets)
            end
        end
        if #fragments > 0 then
            event.comment_text = table.concat(fragments, "")
        end
    end

    return {
        success = true,
        event = event,
    }, nil
end

return M
