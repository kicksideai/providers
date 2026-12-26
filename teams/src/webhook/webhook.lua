-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Microsoft Teams Bot Framework Activity webhook verification, normalization,
-- mention stripping, tenant allowlisting, and bounded activity deduplication.

local json = require("json")
local base64 = require("base64")
local time = require("time")
local contract = require("contract")
local url_guard = require("url_guard")

local M = {}

local ALLOWED_ISSUERS: { [string]: boolean } = {
    ["https://api.botframework.com"] = true,
    ["https://sts.windows.net/d6d49420-f39b-4df7-a1dc-d59a935871db/"] = true,
    ["https://login.microsoftonline.com/d6d49420-f39b-4df7-a1dc-d59a935871db/v2.0"] = true,
    ["https://sts.windows.net/f8cdef31-a31e-4b4a-93e4-5f571e91255a/"] = true,
    ["https://login.microsoftonline.com/f8cdef31-a31e-4b4a-93e4-5f571e91255a/v2.0"] = true,
}

local MAX_SEEN_ACTIVITIES = 1024
local seen_map: { [string]: boolean } = {}
local seen_ring: { string } = {}
local seen_idx = 0

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Constant-time byte comparison to prevent timing side-channels on shared secrets.
function M.constant_time_eq(a: string, b: string): boolean
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    if #a ~= #b then return false end
    local diff = 0
    for i = 1, #a do
        local x = string.byte(a, i)
        local y = string.byte(b, i)
        if x ~= y then diff = 1 end
    end
    return diff == 0
end

local function decode_base64url(seg: string): string?
    local s = seg:gsub("%-", "+"):gsub("_", "/")
    local pad = #s % 4
    if pad == 2 then s = s .. "==" elseif pad == 3 then s = s .. "=" elseif pad == 1 then return nil end
    local out, err = base64.decode(s)
    if err or type(out) ~= "string" then return nil end
    return out
end

-- Parses and validates a Bot Framework Bearer JWT's claims (iss, aud, exp, nbf,
-- serviceurl). Does not replace gateway JWKS cryptographic verification in
-- untrusted public ingress setups; pair with webhook_secret or JWKS proxy.
function M.validate_bearer_claims(auth_header: any, expected_app_id: string?, now_unix: number?): (any?, error?)
    if type(auth_header) ~= "string" then
        return nil, errors.new({ kind = errors.UNAUTHENTICATED, message = "Missing Authorization header" })
    end
    local token = auth_header:match("^[Bb][Ee][Aa][Rr][Ee][Rr]%s+([%w%-%_%.]+)$")
    if not token then
        return nil, errors.new({ kind = errors.UNAUTHENTICATED, message = "Invalid Bearer Authorization header" })
    end
    local p1, p2, p3 = token:match("^([^%.]+)%.([^%.]+)%.([^%.]+)$")
    if not p1 or not p2 or not p3 or p3 == "" then
        return nil, errors.new({ kind = errors.UNAUTHENTICATED, message = "Malformed JWT structure" })
    end
    local raw_payload = decode_base64url(p2 :: string)
    if not raw_payload then
        return nil, errors.new({ kind = errors.UNAUTHENTICATED, message = "Invalid JWT payload encoding" })
    end
    local decoded, dec_err = json.decode(raw_payload)
    if dec_err or type(decoded) ~= "table" then
        return nil, errors.new({ kind = errors.UNAUTHENTICATED, message = "Invalid JWT payload JSON" })
    end
    local claims = decoded :: { [string]: any }
    local iss = trim(claims.iss)
    if not ALLOWED_ISSUERS[iss] then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Untrusted Bot Framework JWT issuer" })
    end
    local now = now_unix or time.now():unix()
    local exp = tonumber(claims.exp)
    if not exp or exp <= now then
        return nil, errors.new({ kind = errors.UNAUTHENTICATED, message = "Bot Framework JWT is expired" })
    end
    local nbf = tonumber(claims.nbf)
    if nbf and nbf > now + 300 then
        return nil, errors.new({ kind = errors.UNAUTHENTICATED, message = "Bot Framework JWT is not yet valid" })
    end
    if type(expected_app_id) == "string" and expected_app_id ~= "" then
        local aud = trim(claims.aud)
        if aud ~= expected_app_id then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Bot Framework JWT audience mismatch" })
        end
    end
    if type(claims.serviceurl) == "string" and claims.serviceurl ~= "" then
        local _, s_err = url_guard.validate_service_url(claims.serviceurl)
        if s_err then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Untrusted serviceurl claim in JWT" })
        end
    end
    return claims, nil
end

function M.strip_mentions(text: string, recipient_id: string?, entities: any?): string
    local out = text
    if type(entities) == "table" then
        for _, ent in ipairs(entities :: { any }) do
            if type(ent) == "table" then
                local e = ent :: { [string]: any }
                if e.type == "mention" then
                    local mentioned = type(e.mentioned) == "table" and (e.mentioned :: { [string]: any }).id or nil
                    local mention_text = type(e.text) == "string" and (e.text :: string) or nil
                    if mention_text and mention_text ~= "" and (not recipient_id or recipient_id == "" or mentioned == recipient_id) then
                        local esc = mention_text:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
                        out = out:gsub(esc, "")
                    end
                end
            end
        end
    end
    out = out:gsub("<at>.-</at>", "")
    return trim(out)
end

function M.reset_dedup()
    seen_map = {}
    seen_ring = {}
    seen_idx = 0
end

local function mark_seen(activity_id: string): boolean
    if activity_id == "" then return false end
    if seen_map[activity_id] then return true end
    seen_idx = (seen_idx % MAX_SEEN_ACTIVITIES) + 1
    local old = seen_ring[seen_idx]
    if old then seen_map[old] = nil end
    seen_ring[seen_idx] = activity_id
    seen_map[activity_id] = true
    return false
end

local function tenant_allowed(tenant_id: string, allowed_csv: string?): boolean
    local csv = trim(allowed_csv)
    if csv == "" then return true end
    if tenant_id == "" then return false end
    local want = tenant_id:lower()
    for part in csv:gmatch("[^,]+") do
        if trim(part):lower() == want then return true end
    end
    return false
end

-- Normalizes an inbound Bot Framework Activity into KickSide's neutral DM or
-- channel message envelope. Returns (envelope, is_dm, err).
function M.normalize_activity(activity: any, opts: { component_id?: string, allowed_tenants?: string, dedup?: boolean }?): (any?, boolean, error?)
    if type(activity) ~= "table" then
        return nil, false, errors.new({ kind = errors.INVALID, message = "Teams activity object is required" })
    end
    local act = activity :: { [string]: any }
    local options = opts or {}
    local act_type = trim(act.type):lower()
    if act_type ~= "message" then
        return { ignored = true, reason = "non_message:" .. act_type }, false, nil
    end

    local act_id = trim(act.id)
    if options.dedup ~= false and act_id ~= "" and mark_seen(act_id) then
        return { ignored = true, reason = "duplicate_activity" }, false, nil
    end

    local from = type(act.from) == "table" and (act.from :: { [string]: any }) or {}
    local recipient = type(act.recipient) == "table" and (act.recipient :: { [string]: any }) or {}
    local from_id = trim(from.id)
    local rec_id = trim(recipient.id)
    if from_id ~= "" and rec_id ~= "" and from_id == rec_id then
        return { ignored = true, reason = "bot_self" }, false, nil
    end

    local conv = type(act.conversation) == "table" and (act.conversation :: { [string]: any }) or {}
    local conv_id = trim(conv.id)
    if conv_id == "" then
        return nil, false, errors.new({ kind = errors.INVALID, message = "Teams activity conversation.id is required" })
    end

    local svc_url, s_err = url_guard.validate_service_url(act.serviceUrl)
    if not svc_url then return nil, false, s_err end

    local ch_data = type(act.channelData) == "table" and (act.channelData :: { [string]: any }) or {}
    local tenant_tbl = type(ch_data.tenant) == "table" and (ch_data.tenant :: { [string]: any }) or {}
    local tenant_id = trim(tenant_tbl.id ~= nil and tenant_tbl.id or conv.tenantId)
    if not tenant_allowed(tenant_id, options.allowed_tenants) then
        return nil, false, errors.new({ kind = errors.PERMISSION_DENIED, message = "Teams tenant is not in allowed_tenants" })
    end

    local raw_text = type(act.text) == "string" and (act.text :: string) or ""
    local clean_text = M.strip_mentions(raw_text, rec_id, act.entities)
    if clean_text == "" then
        return { ignored = true, reason = "empty_text" }, false, nil
    end

    local is_dm = trim(conv.conversationType):lower() == "personal" or (conv.isGroup == false and trim(conv.conversationType) == "")
    local reply_to = trim(act.replyToId)
    return {
        provider = "teams",
        reply_component_id = trim(options.component_id),
        reply_resource_id = conv_id,
        channel_id = conv_id,
        service_url = svc_url,
        tenant_id = tenant_id,
        external_user_id = from_id ~= "" and from_id or "unknown",
        external_display_name = trim(from.name) ~= "" and trim(from.name) or from_id,
        external_message_id = act_id,
        thread_ts = reply_to ~= "" and reply_to or nil,
        text = clean_text,
    }, is_dm, nil
end

local function dispatch_inbound(envelope: any, is_dm: boolean): (boolean, string?)
    local target = is_dm and "kickside.dm:receive" or "kickside.channel:receive"
    local def, get_err = contract.get(target)
    if get_err or not def then return false, nil end
    local inst, open_err = def:open()
    if open_err or not inst then return false, nil end
    local _, call_err = inst:receive(envelope)
    if call_err then return false, tostring(call_err) end
    return true, nil
end

-- Public HTTP handler: POST /teams/webhook
function M.handle_http()
    local http = require("http")
    local logger = require("logger")
    local req = http.request()
    local res = http.response()
    if not req or not res then
        return nil, errors.new({ kind = errors.INTERNAL, retryable = false, message = "no http context" })
    end
    res:set_content_type(http.CONTENT.JSON)

    local auth_hdr = req:header("Authorization")
    local _, auth_err = M.validate_bearer_claims(auth_hdr, nil, nil)
    if auth_err then
        local status = errors.is(auth_err, errors.PERMISSION_DENIED) and http.STATUS.FORBIDDEN or http.STATUS.UNAUTHORIZED
        res:set_status(status)
        res:write_json({ success = false, error = tostring(auth_err) })
        return
    end

    local body, b_err = req:body_json()
    if b_err or type(body) ~= "table" then
        res:set_status(http.STATUS.BAD_REQUEST)
        res:write_json({ success = false, error = "Invalid Teams activity JSON body" })
        return
    end

    local envelope, is_dm, n_err = M.normalize_activity(body, { dedup = true })
    if n_err then
        local status = errors.is(n_err, errors.PERMISSION_DENIED) and http.STATUS.FORBIDDEN or http.STATUS.BAD_REQUEST
        res:set_status(status)
        res:write_json({ success = false, error = tostring(n_err) })
        return
    end
    if envelope and envelope.ignored then
        res:set_status(http.STATUS.OK)
        res:write_json({ success = true, accepted = false, reason = envelope.reason })
        return
    end

    local dispatched, d_err = dispatch_inbound(envelope, is_dm)
    if d_err then
        logger:named("teams.webhook"):error("failed to route Teams activity", { error = tostring(d_err) })
        res:set_status(http.STATUS.BAD_GATEWAY)
        res:write_json({ success = false, error = "Failed to route Teams activity" })
        return
    end
    res:set_status(http.STATUS.OK)
    res:write_json({ success = true, accepted = true, dispatched = dispatched, is_dm = is_dm })
end

return M
