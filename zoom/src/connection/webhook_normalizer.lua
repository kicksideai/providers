-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pure metadata-only normalizer for Zoom webhook payloads (zero policies,
-- zero service import, zero secret/HTTP access). Strips sensitive fields such
-- as download_token, password, and encrypted_password.

local json = require("json")

local M = {}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function id_str(v: any): string?
    if type(v) == "number" then return string.format("%.0f", v) end
    if type(v) == "string" then
        local s = trim(v)
        return s ~= "" and s or nil
    end
    return nil
end

function M.normalize(args: any): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local parsed: { [string]: any }? = nil
    if type(a.payload) == "table" then
        parsed = a.payload :: { [string]: any }
    elseif type(a.raw_body) == "string" then
        local decoded, err = json.decode(a.raw_body)
        if err or type(decoded) ~= "table" then
            return nil, errors.new({ kind = errors.INVALID, message = "Zoom webhook raw_body is not a valid JSON object" })
        end
        parsed = decoded :: { [string]: any }
    else
        return nil, errors.new({ kind = errors.INVALID, message = "normalize_webhook_payload requires payload table or raw_body JSON string" })
    end

    local p = parsed :: { [string]: any }
    local event = type(p.event) == "string" and trim(p.event) or ""
    if event == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Zoom webhook payload is missing 'event'" })
    end

    local inner = type(p.payload) == "table" and (p.payload :: { [string]: any }) or {}
    local obj = type(inner.object) == "table" and (inner.object :: { [string]: any }) or {}

    local out: { [string]: any } = {
        success = true,
        provider = "zoom",
        event = event,
        event_ts = tonumber(p.event_ts),
        account_id = type(inner.account_id) == "string" and inner.account_id or nil,
        is_url_validation = event == "endpoint.url_validation",
    }

    if event == "endpoint.url_validation" then
        out.plain_token = type(inner.plainToken) == "string" and inner.plainToken or nil
        return out, nil
    end

    local resource: { [string]: any } = {
        id = id_str(obj.id),
        uuid = type(obj.uuid) == "string" and obj.uuid or nil,
        host_id = type(obj.host_id) == "string" and obj.host_id or nil,
        topic = type(obj.topic) == "string" and obj.topic or nil,
        type = tonumber(obj.type),
        start_time = type(obj.start_time) == "string" and obj.start_time or nil,
        end_time = type(obj.end_time) == "string" and obj.end_time or nil,
        duration = tonumber(obj.duration),
        timezone = type(obj.timezone) == "string" and obj.timezone or nil,
        recording_count = tonumber(obj.recording_count),
    }

    if type(obj.participant) == "table" then
        local pt = obj.participant :: { [string]: any }
        resource.participant = {
            user_id = type(pt.user_id) == "string" and pt.user_id or nil,
            user_name = type(pt.user_name) == "string" and pt.user_name or nil,
            email = type(pt.email) == "string" and pt.email or nil,
            join_time = type(pt.join_time) == "string" and pt.join_time or nil,
            leave_time = type(pt.leave_time) == "string" and pt.leave_time or nil,
        }
    end

    if type(obj.recording_files) == "table" then
        local rfiles: { any } = {}
        for _, rf in ipairs(obj.recording_files :: { any }) do
            if type(rf) == "table" then
                local rft = rf :: { [string]: any }
                rfiles[#rfiles + 1] = {
                    id = type(rft.id) == "string" and rft.id or nil,
                    file_type = type(rft.file_type) == "string" and rft.file_type or nil,
                    recording_type = type(rft.recording_type) == "string" and rft.recording_type or nil,
                    status = type(rft.status) == "string" and rft.status or nil,
                    file_size = tonumber(rft.file_size),
                    recording_start = type(rft.recording_start) == "string" and rft.recording_start or nil,
                    recording_end = type(rft.recording_end) == "string" and rft.recording_end or nil,
                }
            end
        end
        resource.recording_files = rfiles
    end

    out.resource = resource
    return out, nil
end

return M
