-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pure metadata-only Asana webhook payload normalizer.
-- Zero config, secret, or HTTP imports; attaches zero security policies.

local json = require("json")

local M = {}

local function str_or_nil(v: any): string?
    if type(v) == "string" and v ~= "" then return v end
    return nil
end

local function is_json_array(t: any): boolean
    if type(t) ~= "table" then return false end
    local count = 0
    local max_idx = 0
    for k, _ in pairs(t :: { [any]: any }) do
        if type(k) ~= "number" or k < 1 or k ~= math.floor(k) then
            return false
        end
        count = count + 1
        if k > max_idx then max_idx = k end
    end
    return max_idx == count
end

local function normalize_ref(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local gid = str_or_nil(r.gid)
    local rtype = str_or_nil(r.resource_type)
    if not gid and not rtype then return nil end
    return {
        gid = gid,
        resource_type = rtype,
        resource_subtype = str_or_nil(r.resource_subtype),
        name = str_or_nil(r.name),
    }
end

local function normalize_change(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    return {
        field = str_or_nil(r.field),
        action = str_or_nil(r.action),
        added_value = normalize_ref(r.added_value),
        removed_value = normalize_ref(r.removed_value),
        new_value = normalize_ref(r.new_value),
    }
end

function M.normalize_payload(args: any): (any?, error?)
    local raw_payload: any = args
    if type(args) == "table" and (args :: { [string]: any }).payload ~= nil then
        raw_payload = (args :: { [string]: any }).payload
    end

    local obj: { [string]: any }
    if type(raw_payload) == "string" then
        if raw_payload == "" then
            return nil, errors.new({ kind = errors.INVALID, message = "Asana webhook payload string must not be empty" })
        end
        local decoded, d_err = json.decode(raw_payload)
        if d_err or type(decoded) ~= "table" then
            return nil, errors.new({ kind = errors.INVALID, message = "Asana webhook payload must be a valid JSON object" })
        end
        obj = decoded :: { [string]: any }
    elseif type(raw_payload) == "table" then
        obj = raw_payload :: { [string]: any }
    else
        return nil, errors.new({ kind = errors.INVALID, message = "Asana webhook payload must be a JSON string or table" })
    end

    local raw_events = obj.events
    if not is_json_array(raw_events) then
        return nil, errors.new({ kind = errors.INVALID, message = "Asana webhook payload must contain an 'events' array" })
    end

    local events: { any } = {}
    for idx, entry in ipairs(raw_events :: { any }) do
        if type(entry) ~= "table" then
            return nil, errors.new({
                kind = errors.INVALID,
                message = "Asana webhook event at index " .. tostring(idx) .. " must be an object",
            })
        end
        local ev = entry :: { [string]: any }
        local action = str_or_nil(ev.action)
        local resource = normalize_ref(ev.resource)
        if not action or not resource or not resource.gid then
            return nil, errors.new({
                kind = errors.INVALID,
                message = "Asana webhook event at index " .. tostring(idx) .. " must include action and resource.gid",
            })
        end
        events[#events + 1] = {
            action = action,
            created_at = str_or_nil(ev.created_at),
            resource = resource,
            parent = normalize_ref(ev.parent),
            user = normalize_ref(ev.user),
            change = normalize_change(ev.change),
        }
    end

    return {
        success = true,
        is_heartbeat = (#events == 0),
        count = #events,
        events = events,
    }, nil
end

return M
