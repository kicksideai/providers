-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Meta WhatsApp Business Cloud API webhook signature verification (X-Hub-Signature-256
-- HMAC-SHA256), GET webhook subscribe challenge handshake, and defensive payload
-- normalization for inbound messages and delivery status updates.

local crypto = require("crypto")

local M = {}

local MAX_ENTRIES = 100
local MAX_CHANGES = 100
local MAX_EVENTS_PER_CHANGE = 250
local MAX_CHALLENGE_LEN = 512
local CONSTANT_TIME_EQ_KEY = "kickside.whatsapp.webhook.constant_time_eq.v1"

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Constant-time comparison with no early length-return leakage: hashes both
-- inputs with HMAC-SHA256 to fixed 64-byte hex digests and compares every byte.
function M.constant_time_eq(a: any, b: any): boolean
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    local ha = crypto.hmac.sha256(CONSTANT_TIME_EQ_KEY, a)
    local hb = crypto.hmac.sha256(CONSTANT_TIME_EQ_KEY, b)
    if type(ha) ~= "string" or type(hb) ~= "string" or #ha ~= 64 or #hb ~= 64 then
        return false
    end
    local diff = 0
    for i = 1, 64 do
        if string.byte(ha, i) ~= string.byte(hb, i) then
            diff = diff + 1
        end
    end
    return diff == 0
end

-- Verifies Meta's X-Hub-Signature-256 header ("sha256=<64-hex>") against raw_body
-- using HMAC-SHA256 keyed by app_secret in constant time.
function M.verify_signature(raw_body: any, header_sig: any, app_secret: any): (boolean, string?)
    if type(raw_body) ~= "string" then
        return false, "raw_body must be a string"
    end
    if type(app_secret) ~= "string" or app_secret == "" then
        return false, "app_secret is required"
    end
    if type(header_sig) ~= "string" or trim(header_sig) == "" then
        return false, "missing X-Hub-Signature-256 header"
    end
    local provided_hex = trim(header_sig):match("^sha256=([0-9a-fA-F]+)$")
    if not provided_hex or #provided_hex ~= 64 then
        return false, "invalid X-Hub-Signature-256 format (expected sha256=<64-hex>)"
    end
    local expected_hex = crypto.hmac.sha256(app_secret, raw_body)
    if type(expected_hex) ~= "string" or #expected_hex ~= 64 then
        return false, "failed to compute HMAC-SHA256 digest"
    end
    if not M.constant_time_eq(string.lower(provided_hex), string.lower(expected_hex)) then
        return false, "X-Hub-Signature-256 verification failed"
    end
    return true, nil
end

-- Verifies Meta's GET webhook handshake parameters (hub.mode, hub.verify_token,
-- hub.challenge) in constant time. Returns (challenge, nil) on success.
function M.verify_challenge(mode: any, token: any, challenge: any, expected_verify_token: any): (string?, string?)
    if type(expected_verify_token) ~= "string" or expected_verify_token == "" then
        return nil, "expected_verify_token is required"
    end
    if type(mode) ~= "string" or mode ~= "subscribe" then
        return nil, "hub.mode must be 'subscribe'"
    end
    if type(token) ~= "string" or token == "" then
        return nil, "hub.verify_token is required"
    end
    if type(challenge) ~= "string" or challenge == "" or #challenge > MAX_CHALLENGE_LEN or challenge:find("[%c]") then
        return nil, "hub.challenge must be a non-empty printable string"
    end
    if not M.constant_time_eq(token, expected_verify_token) then
        return nil, "webhook verify token mismatch"
    end
    return challenge, nil
end

local function safe_string(v: any): string?
    if type(v) == "string" and v ~= "" then
        return v
    end
    return nil
end

local function safe_table(v: any): { [string]: any }?
    if type(v) == "table" then
        return v :: { [string]: any }
    end
    return nil
end

local function normalize_message(
    raw_msg: any,
    waba_id: string?,
    phone_number_id: string?,
    display_phone_number: string?,
    contact_names: { [string]: string }
): { [string]: any }?
    local msg = safe_table(raw_msg)
    if not msg then return nil end

    local wamid = safe_string(msg.id)
    local from = safe_string(msg.from)
    -- Users with a WhatsApp username may be identified only by from_user_id.
    local from_user_id = safe_string(msg.from_user_id)
    local sender = from or from_user_id
    if not wamid or not sender then return nil end

    local msg_type = safe_string(msg.type) or "unknown"
    local text_body: string? = nil
    local caption: string? = nil
    local media_id: string? = nil
    local mime_type: string? = nil
    local filename: string? = nil

    if msg_type == "text" then
        local t = safe_table(msg.text)
        text_body = t and safe_string(t.body) or nil
    elseif msg_type == "image" or msg_type == "document" or msg_type == "audio" or msg_type == "video" or msg_type == "sticker" then
        local media = safe_table(msg[msg_type])
        if media then
            media_id = safe_string(media.id)
            mime_type = safe_string(media.mime_type)
            caption = safe_string(media.caption)
            if msg_type == "document" then
                filename = safe_string(media.filename)
            end
        end
    elseif msg_type == "button" then
        local btn = safe_table(msg.button)
        text_body = btn and (safe_string(btn.text) or safe_string(btn.payload)) or nil
    elseif msg_type == "interactive" then
        local inter = safe_table(msg.interactive)
        if inter then
            local br = safe_table(inter.button_reply)
            local lr = safe_table(inter.list_reply)
            if br then
                text_body = safe_string(br.title) or safe_string(br.id)
            elseif lr then
                text_body = safe_string(lr.title) or safe_string(lr.id)
            end
        end
    elseif msg_type == "reaction" then
        local react = safe_table(msg.reaction)
        text_body = react and safe_string(react.emoji) or nil
    end

    local msg_ctx = safe_table(msg.context)
    local reply_to = msg_ctx and safe_string(msg_ctx.id) or nil

    return {
        event_type = "message",
        wamid = wamid,
        from = from,
        from_user_id = from_user_id,
        contact_name = contact_names[sender],
        waba_id = waba_id,
        phone_number_id = phone_number_id,
        display_phone_number = display_phone_number,
        timestamp = safe_string(msg.timestamp) or (type(msg.timestamp) == "number" and tostring(math.floor(msg.timestamp)) or nil),
        type = msg_type,
        text = text_body,
        caption = caption,
        media_id = media_id,
        mime_type = mime_type,
        filename = filename,
        reply_to_wamid = reply_to,
    }
end

local function normalize_status(
    raw_st: any,
    waba_id: string?,
    phone_number_id: string?
): { [string]: any }?
    local st = safe_table(raw_st)
    if not st then return nil end

    local wamid = safe_string(st.id)
    local status = safe_string(st.status)
    if not wamid or not status then return nil end

    local conv = safe_table(st.conversation)
    local pricing = safe_table(st.pricing)
    local norm_errors: { { [string]: any } }? = nil
    if type(st.errors) == "table" then
        local list: { { [string]: any } } = {}
        local raw_errs = st.errors :: { any }
        for i = 1, math.min(#raw_errs, 20) do
            local e = safe_table(raw_errs[i])
            if e then
                local ed = safe_table(e.error_data)
                list[#list + 1] = {
                    code = type(e.code) == "number" and math.floor(e.code) or safe_string(e.code),
                    title = safe_string(e.title),
                    message = safe_string(e.message) or (ed and safe_string(ed.details) or nil),
                }
            end
        end
        if #list > 0 then
            norm_errors = list
        end
    end

    return {
        event_type = "status",
        wamid = wamid,
        recipient_id = safe_string(st.recipient_id),
        waba_id = waba_id,
        phone_number_id = phone_number_id,
        status = string.lower(status),
        timestamp = safe_string(st.timestamp) or (type(st.timestamp) == "number" and tostring(math.floor(st.timestamp)) or nil),
        conversation_id = conv and safe_string(conv.id) or nil,
        pricing_category = pricing and safe_string(pricing.category) or nil,
        errors = norm_errors,
    }
end

-- Defensively normalizes a WhatsApp Cloud API webhook payload into clean
-- inbound message events and delivery status updates (sent/delivered/read/failed).
function M.normalize_webhook_payload(payload: any): { [string]: any }
    local root = safe_table(payload)
    if not root then
        return { success = false, error = "WhatsApp webhook payload must be a JSON object" }
    end
    if root.object ~= "whatsapp_business_account" then
        return { success = false, error = "Unsupported webhook object (expected 'whatsapp_business_account')" }
    end

    local messages: { { [string]: any } } = {}
    local statuses: { { [string]: any } } = {}

    local entries = type(root.entry) == "table" and (root.entry :: { any }) or {}
    for ei = 1, math.min(#entries, MAX_ENTRIES) do
        local entry = safe_table(entries[ei])
        if entry then
            local waba_id = safe_string(entry.id)
            local changes = type(entry.changes) == "table" and (entry.changes :: { any }) or {}
            for ci = 1, math.min(#changes, MAX_CHANGES) do
                local change = safe_table(changes[ci])
                if change and change.field == "messages" then
                    local val = safe_table(change.value)
                    if val then
                        local meta = safe_table(val.metadata)
                        local phone_number_id = meta and safe_string(meta.phone_number_id) or nil
                        local display_phone = meta and safe_string(meta.display_phone_number) or nil

                        local contact_names: { [string]: string } = {}
                        if type(val.contacts) == "table" then
                            local contacts = val.contacts :: { any }
                            for ki = 1, math.min(#contacts, MAX_EVENTS_PER_CHANGE) do
                                local c = safe_table(contacts[ki])
                                if c then
                                    local wa_id = safe_string(c.wa_id)
                                    local user_id = safe_string(c.user_id)
                                    local prof = safe_table(c.profile)
                                    local cname = prof and safe_string(prof.name) or nil
                                    if wa_id and cname then
                                        contact_names[wa_id] = cname
                                    end
                                    if user_id and cname then
                                        contact_names[user_id] = cname
                                    end
                                end
                            end
                        end

                        if type(val.messages) == "table" then
                            local raw_msgs = val.messages :: { any }
                            for mi = 1, math.min(#raw_msgs, MAX_EVENTS_PER_CHANGE) do
                                local norm = normalize_message(raw_msgs[mi], waba_id, phone_number_id, display_phone, contact_names)
                                if norm then
                                    messages[#messages + 1] = norm
                                end
                            end
                        end

                        if type(val.statuses) == "table" then
                            local raw_sts = val.statuses :: { any }
                            for si = 1, math.min(#raw_sts, MAX_EVENTS_PER_CHANGE) do
                                local norm = normalize_status(raw_sts[si], waba_id, phone_number_id)
                                if norm then
                                    statuses[#statuses + 1] = norm
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    return {
        success = true,
        object = "whatsapp_business_account",
        messages = messages,
        statuses = statuses,
        messages_count = #messages,
        statuses_count = #statuses,
    }
end

return M
