-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Microsoft Teams Bot Framework Activity webhook cryptographic JWT/JWKS
-- verification, per-connection audience/secret/tenant enforcement, mention
-- stripping, normalization, and bounded activity deduplication.

local time = require("time")
local contract = require("contract")
local url_guard = require("url_guard")
local jwk = require("jwk")
local component = require("component")

local M = {}
M._jwk = jwk
M._component = component
M._contract = contract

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

local function match_audience(aud: string, expected: any): (boolean, any?)
    if aud == "" then return false, nil end
    if type(expected) == "string" then
        return expected ~= "" and aud == expected, nil
    end
    if type(expected) == "table" then
        local map = expected :: { [string]: any }
        local entry = map[aud]
        if entry == nil then
            entry = map[aud:lower()]
        end
        if entry ~= nil then return true, entry end
    end
    return false, nil
end

local function unauthenticated(msg: string): error
    return errors.new({ kind = errors.INVALID, details = { code = "unauthenticated" }, message = msg })
end

-- Verifies a Bot Framework Bearer JWT cryptographically against Microsoft's
-- JWKS (RS256/ES256) and validates iss, aud (mandatory), exp, nbf, and serviceurl.
-- expected_app_id may be a non-empty app_id string or a map { [app_id] = conn }.
function M.verify_bearer_token(
    auth_header: any,
    expected_app_id: any,
    opts: { jwks_uri?: string, now_unix?: number }?
): (any?, any?, error?)
    if type(auth_header) ~= "string" then
        return nil, nil, unauthenticated("Missing Authorization header")
    end
    local token = auth_header:match("^[Bb][Ee][Aa][Rr][Ee][Rr]%s+([%w%-%_%.]+)$")
    if not token then
        return nil, nil, unauthenticated("Invalid Bearer Authorization header")
    end
    local options = opts or {}
    local now = options.now_unix or time.now():unix()
    local jwks_uri = (type(options.jwks_uri) == "string" and options.jwks_uri ~= "")
        and options.jwks_uri
        or url_guard.jwks_url()

    local verified, v_err = M._jwk.verify_jwt(token, jwks_uri, now)
    if v_err or type(verified) ~= "table" then
        return nil, nil, v_err or unauthenticated("Invalid Bot Framework JWT signature")
    end

    local claims = verified :: { [string]: any }
    local iss = trim(claims.iss)
    if not ALLOWED_ISSUERS[iss] then
        return nil, nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Untrusted Bot Framework JWT issuer" })
    end
    local exp = tonumber(claims.exp)
    if not exp or exp <= now then
        return nil, nil, unauthenticated("Bot Framework JWT is expired")
    end
    local nbf = tonumber(claims.nbf)
    if nbf and nbf > now + 300 then
        return nil, nil, unauthenticated("Bot Framework JWT is not yet valid")
    end

    local aud = trim(claims.aud)
    local aud_ok, matched = match_audience(aud, expected_app_id)
    if not aud_ok then
        return nil, nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Bot Framework JWT audience mismatch" })
    end

    if type(claims.serviceurl) == "string" and claims.serviceurl ~= "" then
        local _, s_err = url_guard.validate_service_url(claims.serviceurl)
        if s_err then
            return nil, nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Untrusted serviceurl claim in JWT" })
        end
    end
    if type(matched) == "table" and (matched :: { [string]: any }).duplicate == true then
        return nil, nil, errors.new({
            kind = errors.CONFLICT,
            details = { status_code = 409, code = "duplicate_app_id" },
            message = "Duplicate Microsoft Teams bot connection for app_id",
        })
    end
    return claims, matched, nil
end

-- Alias preserving backward compatibility while requiring full cryptographic
-- signature verification and mandatory audience enforcement.
function M.validate_bearer_claims(auth_header: any, expected_app_id: any, now_unix: number?, jwks_uri: string?): (any?, error?)
    local claims, _, err = M.verify_bearer_token(auth_header, expected_app_id, {
        now_unix = now_unix,
        jwks_uri = jwks_uri,
    })
    return claims, err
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

local function is_seen(activity_id: string): boolean
    return activity_id ~= "" and seen_map[activity_id] == true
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

M.is_seen = is_seen
M.mark_seen = mark_seen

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
function M.normalize_activity(
    activity: any,
    opts: { component_id?: string, allowed_tenants?: string, expected_service_url?: string, dedup?: boolean }?
): (any?, boolean, error?)
    if type(activity) ~= "table" then
        return nil, false, errors.new({ kind = errors.INVALID, message = "Teams activity object is required" })
    end
    local act = activity :: { [string]: any }
    local options = opts or {}
    local act_type = trim(act.type):lower()
    if act_type ~= "message" then
        return { ignored = true, reason = "non_message:" .. act_type }, false, nil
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

    if type(options.expected_service_url) == "string" and trim(options.expected_service_url) ~= "" then
        local claim_svc, cs_err = url_guard.validate_service_url(options.expected_service_url)
        if cs_err or not claim_svc or svc_url ~= claim_svc then
            return nil, false, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Teams activity serviceUrl does not match JWT serviceurl claim",
            })
        end
    end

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

    local act_id = trim(act.id)
    if options.dedup ~= false and act_id ~= "" and mark_seen(act_id) then
        return { ignored = true, reason = "duplicate_activity" }, false, nil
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

local CONNECTIONS_PAGE_SIZE = 100

local function load_connections_by_app_id(): ({ [string]: any }?, error?)
    local by_app_id: { [string]: any } = {}
    local after_id: string? = nil
    while true do
        local filter: { [string]: any } = {
            meta = { class = "connection", provider = "teams" },
            include = { private_context = true },
            order_by = { field = "component_id", direction = "ASC" },
            limit = CONNECTIONS_PAGE_SIZE,
        }
        if after_id and after_id ~= "" then
            filter.after_component_id = after_id
        end
        local rows, err = M._component.list_runtime_context(filter)
        if err then return nil, err end
        if type(rows) ~= "table" or #rows == 0 then break end
        local list = rows :: { any }
        local next_after: string? = nil
        for _, row in ipairs(list) do
            if type(row) == "table" then
                local rt = row :: { [string]: any }
                local comp_id = trim(rt.component_id)
                if comp_id ~= "" then
                    next_after = comp_id
                end
                local pctx = type(rt.private_context) == "table" and (rt.private_context :: { [string]: any }) or {}
                local app_id = trim(pctx.app_id)
                if app_id ~= "" then
                    local key = app_id:lower()
                    local existing = by_app_id[key]
                    if existing == nil then
                        by_app_id[key] = {
                            component_id = comp_id,
                            app_id = app_id,
                            webhook_secret = trim(pctx.webhook_secret),
                            allowed_tenants = trim(pctx.allowed_tenants),
                        }
                    elseif existing.duplicate == true or existing.component_id ~= comp_id then
                        by_app_id[key] = {
                            app_id = app_id,
                            duplicate = true,
                        }
                    end
                end
            end
        end
        if #list < CONNECTIONS_PAGE_SIZE or not next_after or next_after == after_id then
            break
        end
        after_id = next_after
    end
    return by_app_id, nil
end

M.load_connections_by_app_id = load_connections_by_app_id

local function dispatch_inbound(envelope: any, is_dm: boolean): (boolean, string?)
    local target = is_dm and "kickside.dm:receive" or "kickside.channel:receive"
    local def, get_err = M._contract.get(target)
    if get_err or not def then return false, tostring(get_err or ("inbound contract unavailable: " .. target)) end
    local inst, open_err = def:open()
    if open_err or not inst then return false, tostring(open_err or ("inbound contract open failed: " .. target)) end
    local _, call_err = inst:receive(envelope)
    if call_err then return false, tostring(call_err) end
    return true, nil
end

-- Public HTTP handler: POST /teams/webhook
function M.handle_http_request(req: any, res: any)
    local http = require("http")
    local logger = require("logger")
    local log = logger:named("teams.webhook")
    res:set_content_type(http.CONTENT.JSON)

    local auth_hdr = req:header("Authorization")
    local by_app_id, list_err = load_connections_by_app_id()
    if list_err or not by_app_id then
        log:error("failed to load Teams connections", { error = tostring(list_err) })
        res:set_status(http.STATUS.SERVICE_UNAVAILABLE)
        res:write_json({ success = false, error = "Teams webhook unavailable" })
        return
    end
    if next(by_app_id) == nil then
        res:set_status(http.STATUS.UNAUTHORIZED)
        res:write_json({ success = false, error = "Unauthorized" })
        return
    end

    local claims, matched_conn, auth_err = M.verify_bearer_token(auth_hdr, by_app_id, nil)
    if auth_err or type(matched_conn) ~= "table" then
        local status = http.STATUS.UNAUTHORIZED
        local public_msg = "Unauthorized"
        if auth_err and errors.is(auth_err, errors.CONFLICT) then
            status = http.STATUS.CONFLICT
            public_msg = "Conflict"
        elseif auth_err and errors.is(auth_err, errors.PERMISSION_DENIED) then
            status = http.STATUS.FORBIDDEN
            public_msg = "Forbidden"
        elseif auth_err and errors.is(auth_err, errors.UNAVAILABLE) then
            status = http.STATUS.SERVICE_UNAVAILABLE
            public_msg = "Teams webhook unavailable"
        end
        log:warn("Teams webhook auth rejected", { status = status, error = tostring(auth_err or "unauthorized") })
        res:set_status(status)
        res:write_json({ success = false, error = public_msg })
        return
    end

    local conn = matched_conn :: { [string]: any }
    if type(conn.webhook_secret) == "string" and conn.webhook_secret ~= "" then
        local provided_secret = req:header("X-Teams-Webhook-Secret") or ""
        if not M.constant_time_eq(provided_secret, conn.webhook_secret :: string) then
            res:set_status(http.STATUS.UNAUTHORIZED)
            res:write_json({ success = false, error = "Unauthorized" })
            return
        end
    end

    local body, b_err = req:body_json()
    if b_err or type(body) ~= "table" then
        res:set_status(http.STATUS.BAD_REQUEST)
        res:write_json({ success = false, error = "Invalid Teams activity JSON body" })
        return
    end

    local claim_service_url = type(claims) == "table" and type((claims :: any).serviceurl) == "string"
        and ((claims :: any).serviceurl :: string) or nil
    local envelope, is_dm, n_err = M.normalize_activity(body, {
        component_id = type(conn.component_id) == "string" and conn.component_id or nil,
        allowed_tenants = type(conn.allowed_tenants) == "string" and conn.allowed_tenants or nil,
        expected_service_url = claim_service_url,
        dedup = false,
    })
    if n_err then
        local forbidden = errors.is(n_err, errors.PERMISSION_DENIED)
        local status = forbidden and http.STATUS.FORBIDDEN or http.STATUS.BAD_REQUEST
        log:warn("Teams webhook activity rejected", { status = status, error = tostring(n_err) })
        res:set_status(status)
        res:write_json({ success = false, error = forbidden and "Forbidden" or "Invalid Teams activity" })
        return
    end
    if envelope and envelope.ignored then
        res:set_status(http.STATUS.OK)
        res:write_json({ success = true, accepted = false, reason = envelope.reason })
        return
    end

    local act_id = type(envelope) == "table" and trim((envelope :: any).external_message_id) or ""
    if act_id ~= "" and is_seen(act_id) then
        res:set_status(http.STATUS.OK)
        res:write_json({ success = true, accepted = false, reason = "duplicate_activity" })
        return
    end

    local dispatched, d_err = dispatch_inbound(envelope, is_dm)
    if not dispatched or d_err then
        log:error("failed to route Teams activity", { error = tostring(d_err or "dispatch failed") })
        res:set_status(http.STATUS.BAD_GATEWAY)
        res:write_json({ success = false, error = "Failed to route Teams activity" })
        return
    end
    if act_id ~= "" then mark_seen(act_id) end
    res:set_status(http.STATUS.OK)
    res:write_json({ success = true, accepted = true, dispatched = dispatched, is_dm = is_dm })
end

-- Public HTTP handler: POST /teams/webhook
function M.handle_http()
    local http = require("http")
    local req = http.request()
    local res = http.response()
    if not req or not res then
        return nil, errors.new({ kind = errors.INTERNAL, retryable = false, message = "no http context" })
    end
    return M.handle_http_request(req, res)
end

return M
