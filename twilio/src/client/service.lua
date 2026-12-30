-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped Twilio service enforcing caller actor, component READ/WRITE
-- ACLs, strict NOT_FOUND hiding, Account SID + Auth Token or API Key SID + Secret
-- validation, server-side read_only refusal, E.164 recipient prefix allowlists,
-- strict SID/E.164/status/body/callback validation, fail-closed non-string input
-- rejection, confirm=true guardrails, OTP redaction, secret-isolated
-- verify_webhook_signature, full multi-page paginated resource discovery without
-- silent 403/404 swallowing, and fail-closed shape checks.

local security = require("security")
local time = require("time")
local component = require("component")
local url_guard = require("url_guard")
local api = require("api")
local webhook_verify = require("webhook_verify")

local M = {}
M._component = component
M._api = api

local DEFAULT_TIMEOUT_SECONDS = 30
local DEFAULT_PAGE_SIZE = 50
local MAX_PAGE_SIZE = 100
local MAX_SMS_BODY_LENGTH = 1600
local MAX_DISCOVERY_PAGES = 20

local VALID_CALL_STATUS_FILTERS: { [string]: boolean } = {
    queued = true,
    ringing = true,
    ["in-progress"] = true,
    canceled = true,
    completed = true,
    failed = true,
    busy = true,
    ["no-answer"] = true,
}

local VALID_CANCEL_CALL_STATUSES: { [string]: boolean } = {
    canceled = true,
    completed = true,
}

local VALID_VERIFY_CHANNELS: { [string]: boolean } = {
    sms = true,
    call = true,
    email = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

-- Fail-closed optional string extractor: nil -> "", non-string -> errors.INVALID.
local function opt_string(raw: any, label: string): (string?, error?)
    if raw == nil then return "", nil end
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a string")
    end
    return trim(raw), nil
end

local function clamp_number(v: any, default_val: number, min_val: number, max_val: number): number
    local n = tonumber(v)
    if not n or n ~= n then return default_val end
    if n < min_val then return min_val end
    if n > max_val then return max_val end
    return math.floor(n)
end

local function is_json_array(v: any): boolean
    if type(v) ~= "table" then return false end
    local t = v :: { [any]: any }
    local count = 0
    for k, _ in pairs(t) do
        if type(k) ~= "number" or k < 1 or math.floor(k) ~= k then
            return false
        end
        count = count + 1
    end
    return count == #t
end

local function invalid_shape(status: any, expected: string): { [string]: any }
    return {
        success = false,
        status_code = tonumber(status) or 200,
        error_kind = "invalid_response",
        error = "Twilio API returned unexpected response shape (expected " .. expected .. ")",
        retryable = true,
    }
end

-- An unreadable success answer to a write leaves the write possibly applied.
local function unconfirmed_write(status: any, expected: string): { [string]: any }
    local res = invalid_shape(status, expected)
    res.retryable = false
    return res
end

-- Accepts YYYY-MM-DD or RFC3339 timestamps for Twilio DateSent/StartTime filters,
-- normalizing to YYYY-MM-DD (Twilio's REST API filter format).
local function normalize_date_filter(raw: any, label: string): (string?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a YYYY-MM-DD date or RFC3339 timestamp string")
    end
    local s = trim(raw)
    if s == "" then return nil, nil end
    if s:match("^%d%d%d%d%-%d%d%-%d%d$") then
        local parsed, err = time.parse("2006-01-02", s)
        if err or not parsed then
            return nil, invalid(label .. " is not a valid calendar date")
        end
        return s, nil
    end
    local parsed, err = time.parse(time.RFC3339NANO, s)
    if err or not parsed then
        parsed, err = time.parse(time.RFC3339, s)
    end
    if err or not parsed then
        return nil, invalid(label .. " must be a valid YYYY-MM-DD date or RFC3339 timestamp")
    end
    return parsed:utc():format("2006-01-02"), nil
end

local function load_connection(connection_id: any, write: boolean): (any?, error?)
    if not security.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Twilio requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or connection_id == "" then
        return nil, invalid("Twilio connection_id is required")
    end
    local cmp = M._component
    local required = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, err = cmp.get_runtime_context(connection_id, required)
    if err then
        if errors.is(err, errors.NOT_FOUND) or errors.is(err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "Twilio connection not found or inaccessible" })
        end
        return nil, err
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Twilio connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }

    local account_sid, acct_err = url_guard.validate_account_sid(cfg.account_sid)
    if not account_sid then return nil, acct_err end

    local auth_token, at_err = opt_string(cfg.auth_token, "auth_token")
    if not auth_token then return nil, at_err end
    local api_key_sid, sk_raw_err = opt_string(cfg.api_key_sid, "api_key_sid")
    if not api_key_sid then return nil, sk_raw_err end
    local api_key_secret, sks_err = opt_string(cfg.api_key_secret, "api_key_secret")
    if not api_key_secret then return nil, sks_err end

    local auth_method = ""
    if (api_key_sid :: string) ~= "" then
        local valid_sk, sk_err = url_guard.validate_api_key_sid(api_key_sid)
        if not valid_sk then return nil, sk_err end
        if (api_key_secret :: string) == "" then
            return nil, invalid("Twilio api_key_secret is required when api_key_sid is provided")
        end
        api_key_sid = valid_sk :: string
        auth_method = "api_key"
    else
        if (api_key_secret :: string) ~= "" then
            return nil, invalid("Twilio api_key_sid is required when api_key_secret is provided")
        end
        if (auth_token :: string) == "" then
            return nil, invalid("Twilio connection requires auth_token or api_key_sid + api_key_secret")
        end
        auth_method = "auth_token"
    end

    local from_raw, fr_err = opt_string(cfg.from_number, "from_number")
    if not from_raw then return nil, fr_err end
    local from_number = ""
    if (from_raw :: string) ~= "" then
        local valid_from, f_err = url_guard.validate_e164(from_raw, "from_number")
        if not valid_from then return nil, f_err end
        from_number = valid_from :: string
    end

    local mg_raw, mgr_err = opt_string(cfg.messaging_service_sid, "messaging_service_sid")
    if not mg_raw then return nil, mgr_err end
    local messaging_service_sid = ""
    if (mg_raw :: string) ~= "" then
        local valid_mg, mg_err = url_guard.validate_messaging_service_sid(mg_raw)
        if not valid_mg then return nil, mg_err end
        messaging_service_sid = valid_mg :: string
    end

    local va_raw, var_err = opt_string(cfg.verify_service_sid, "verify_service_sid")
    if not va_raw then return nil, var_err end
    local verify_service_sid = ""
    if (va_raw :: string) ~= "" then
        local valid_va, va_err = url_guard.validate_verify_service_sid(va_raw)
        if not valid_va then return nil, va_err end
        verify_service_sid = valid_va :: string
    end

    local mode_raw, mode_err = opt_string(cfg.access_mode, "access_mode")
    if not mode_raw then return nil, mode_err end
    if (mode_raw :: string) ~= "" and mode_raw ~= "read_only" and mode_raw ~= "read_write" then
        return nil, invalid("access_mode must be 'read_only' or 'read_write'")
    end
    local access_mode = mode_raw == "read_write" and "read_write" or "read_only"
    if write and access_mode ~= "read_write" then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Twilio connection is configured in read-only mode" })
    end

    local prefixes, p_err = url_guard.parse_recipient_allowlist(cfg.allowed_recipient_prefixes)
    if p_err then return nil, p_err end

    return {
        component_id = connection_id,
        connection_id = connection_id,
        account_sid = account_sid,
        auth_token = auth_token,
        api_key_sid = api_key_sid,
        api_key_secret = api_key_secret,
        auth_method = auth_method,
        from_number = from_number,
        messaging_service_sid = messaging_service_sid,
        verify_service_sid = verify_service_sid,
        access_mode = access_mode,
        allowed_recipient_prefixes = prefixes,
        has_recipient_allowlist = #prefixes > 0,
        timeout_seconds = clamp_number(cfg.timeout_seconds, DEFAULT_TIMEOUT_SECONDS, 5, 120),
    }, nil
end

-- Validates connection credentials, access_mode, and resolved origins before
-- item-level work (used by writable SMS sink so broken connection/endpoint
-- config or missing default sender fails with invalid_config scope="connection"
-- instead of poisoning individual items).
function M.validate_connection(connection_id: any, write: boolean): ({ has_default_sender: boolean }?, error?)
    local conn, err = load_connection(connection_id, write)
    if not conn then return nil, err end
    local api_origin, a_err = url_guard.resolve_api_origin()
    if not api_origin then return nil, a_err end
    local verify_origin, v_err = url_guard.resolve_verify_origin()
    if not verify_origin then return nil, v_err end
    return {
        has_default_sender = (conn.from_number ~= "" or conn.messaging_service_sid ~= ""),
    }, nil
end

local function require_recipient_allowed(conn: any, recipient: string, is_email: boolean): error?
    if not conn.has_recipient_allowlist then return nil end
    if is_email then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Email recipient is not permitted while E.164 allowed_recipient_prefixes is configured on this Twilio connection",
            details = { reason = "recipient_not_allowed" },
        })
    end
    if not url_guard.recipient_matches_allowlist(recipient, conn.allowed_recipient_prefixes) then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Recipient '" .. recipient .. "' does not match connection allowed_recipient_prefixes",
            details = { reason = "recipient_not_allowed" },
        })
    end
    return nil
end

local function project_account(raw: { [string]: any }): { [string]: any }
    return {
        sid = tostring(raw.sid or ""),
        friendly_name = type(raw.friendly_name) == "string" and raw.friendly_name or nil,
        status = type(raw.status) == "string" and raw.status or nil,
        type = type(raw.type) == "string" and raw.type or nil,
        owner_account_sid = type(raw.owner_account_sid) == "string" and raw.owner_account_sid or nil,
        date_created = type(raw.date_created) == "string" and raw.date_created or nil,
        date_updated = type(raw.date_updated) == "string" and raw.date_updated or nil,
    }
end

local function project_message(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local sid = trim(r.sid)
    if sid == "" then return nil end
    return {
        sid = sid,
        account_sid = type(r.account_sid) == "string" and r.account_sid or nil,
        to = type(r.to) == "string" and r.to or nil,
        from = type(r.from) == "string" and r.from or nil,
        messaging_service_sid = type(r.messaging_service_sid) == "string" and r.messaging_service_sid or nil,
        body = type(r.body) == "string" and r.body or nil,
        status = type(r.status) == "string" and r.status or nil,
        direction = type(r.direction) == "string" and r.direction or nil,
        num_segments = type(r.num_segments) == "string" and r.num_segments or (type(r.num_segments) == "number" and tostring(r.num_segments) or nil),
        num_media = type(r.num_media) == "string" and r.num_media or (type(r.num_media) == "number" and tostring(r.num_media) or nil),
        price = type(r.price) == "string" and r.price or nil,
        price_unit = type(r.price_unit) == "string" and r.price_unit or nil,
        error_code = tonumber(r.error_code),
        error_message = type(r.error_message) == "string" and r.error_message or nil,
        date_created = type(r.date_created) == "string" and r.date_created or nil,
        date_updated = type(r.date_updated) == "string" and r.date_updated or nil,
        date_sent = type(r.date_sent) == "string" and r.date_sent or nil,
    }
end

local function project_call(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local sid = trim(r.sid)
    if sid == "" then return nil end
    return {
        sid = sid,
        account_sid = type(r.account_sid) == "string" and r.account_sid or nil,
        parent_call_sid = type(r.parent_call_sid) == "string" and r.parent_call_sid or nil,
        to = type(r.to) == "string" and r.to or nil,
        from = type(r.from) == "string" and r.from or nil,
        status = type(r.status) == "string" and r.status or nil,
        direction = type(r.direction) == "string" and r.direction or nil,
        duration = type(r.duration) == "string" and r.duration or (type(r.duration) == "number" and tostring(r.duration) or nil),
        price = type(r.price) == "string" and r.price or nil,
        price_unit = type(r.price_unit) == "string" and r.price_unit or nil,
        answered_by = type(r.answered_by) == "string" and r.answered_by or nil,
        start_time = type(r.start_time) == "string" and r.start_time or nil,
        end_time = type(r.end_time) == "string" and r.end_time or nil,
        date_created = type(r.date_created) == "string" and r.date_created or nil,
        date_updated = type(r.date_updated) == "string" and r.date_updated or nil,
    }
end

local function project_phone_number(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local sid = trim(r.sid)
    if sid == "" then return nil end
    local caps = type(r.capabilities) == "table" and (r.capabilities :: { [string]: any }) or {}
    return {
        sid = sid,
        phone_number = type(r.phone_number) == "string" and r.phone_number or nil,
        friendly_name = type(r.friendly_name) == "string" and r.friendly_name or nil,
        status = type(r.status) == "string" and r.status or nil,
        capabilities = {
            sms = caps.sms == true or caps.SMS == true,
            mms = caps.mms == true or caps.MMS == true,
            voice = caps.voice == true or caps.Voice == true,
        },
        date_created = type(r.date_created) == "string" and r.date_created or nil,
        date_updated = type(r.date_updated) == "string" and r.date_updated or nil,
    }
end

local function project_verify_service(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local sid = trim(r.sid)
    if sid == "" then return nil end
    return {
        sid = sid,
        friendly_name = type(r.friendly_name) == "string" and r.friendly_name or nil,
        code_length = tonumber(r.code_length),
        lookup_enabled = r.lookup_enabled == true,
        psd2_enabled = r.psd2_enabled == true,
        skip_sms_to_landlines = r.skip_sms_to_landlines == true,
        date_created = type(r.date_created) == "string" and r.date_created or nil,
        date_updated = type(r.date_updated) == "string" and r.date_updated or nil,
    }
end

local function parse_response_next_page_uri(data: { [string]: any }, account_sid: string, resource_name: string, status: any): (string?, { [string]: any }?)
    local raw_next = data.next_page_uri
    if raw_next == nil then return nil, nil end
    if type(raw_next) ~= "string" then
        return nil, invalid_shape(status, "string or null next_page_uri")
    end
    local trimmed = trim(raw_next)
    if trimmed == "" then return nil, nil end
    local valid_next, n_err = url_guard.validate_next_page_uri(trimmed, account_sid, resource_name)
    if not valid_next then
        return nil, invalid_shape(status, "valid pinned Twilio " .. resource_name .. " next_page_uri (" .. tostring(n_err) .. ")")
    end
    return valid_next, nil
end

local function parse_verify_next_page_url(data: { [string]: any }, status: any): (string?, { [string]: any }?)
    local meta = data.meta
    if meta == nil then return nil, nil end
    if type(meta) ~= "table" then
        return nil, invalid_shape(status, "object meta on Verify services response")
    end
    local raw_next = (meta :: { [string]: any }).next_page_url
    if raw_next == nil then return nil, nil end
    if type(raw_next) ~= "string" then
        return nil, invalid_shape(status, "string or null meta.next_page_url")
    end
    local trimmed = trim(raw_next)
    if trimmed == "" then return nil, nil end
    local valid_next, n_err = url_guard.validate_verify_next_page_url(trimmed)
    if not valid_next then
        return nil, invalid_shape(status, "valid pinned Twilio Verify meta.next_page_url (" .. tostring(n_err) .. ")")
    end
    return valid_next, nil
end

-- Validates Account SID + credentials against GET /2010-04-01/Accounts/{AccountSid}.json.
function M.test_connection(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    -- Standard API keys cannot read /Accounts, so a key is probed on Messages.
    if conn.auth_method == "api_key" then
        local listed, l_err = M._api.list_messages(conn, { page_size = 1 }, deadline)
        if not listed then return nil, l_err end
        if not listed.success then
            return { success = false, error = tostring(listed.error or "Twilio test_connection failed") }, nil
        end
        local page = type(listed.data) == "table" and (listed.data :: { [string]: any }) or nil
        if not page or not is_json_array(page.messages) then
            return { success = false, error = "Twilio API returned unexpected response shape for message list check" }, nil
        end
        return {
            success = true,
            details = {
                account_sid = conn.account_sid,
                auth_method = conn.auth_method,
                access_mode = conn.access_mode,
            },
        }, nil
    end
    local res, r_err = M._api.get_account(conn, deadline)
    if not res then return nil, r_err end
    if not res.success then
        return {
            success = false,
            error = tostring(res.error or "Twilio test_connection failed"),
        }, nil
    end
    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or nil
    if not data or type(data.sid) ~= "string" then
        return {
            success = false,
            error = "Twilio API returned unexpected response shape for account check",
        }, nil
    end
    if data.sid ~= conn.account_sid then
        return {
            success = false,
            error = "Twilio account SID returned by API does not match configured account_sid",
        }, nil
    end
    local acct_status = string.lower(tostring(data.status or ""))
    if acct_status == "closed" then
        return {
            success = false,
            error = "Twilio account is closed",
        }, nil
    end
    return {
        success = true,
        details = {
            account_sid = data.sid,
            friendly_name = type(data.friendly_name) == "string" and data.friendly_name or nil,
            status = type(data.status) == "string" and data.status or nil,
            type = type(data.type) == "string" and data.type or nil,
            auth_method = conn.auth_method,
            access_mode = conn.access_mode,
        },
    }, nil
end

local function normalize_discovery_type(raw: string): string?
    local t = string.lower(raw)
    if t == "twilio_phone_number" or t == "phone_number" or t == "phone_numbers" then
        return "twilio_phone_number"
    elseif t == "twilio_verify_service" or t == "verify_service" or t == "verify_services" then
        return "twilio_verify_service"
    end
    return nil
end

local function parse_discovery_cursor(raw: string): number?
    local n_str = raw:match("^o=(%d+)$")
    if not n_str then return nil end
    local n = tonumber(n_str)
    if not n or n < 0 or n ~= math.floor(n) then return nil end
    return n
end

local function resource_matches_query(row: { [string]: any }, q_lower: string): boolean
    if q_lower == "" then return true end
    if string.lower(tostring(row.id or "")):find(q_lower, 1, true) ~= nil then return true end
    if string.lower(tostring(row.name or "")):find(q_lower, 1, true) ~= nil then return true end
    if type(row.key) == "string" and string.lower(row.key):find(q_lower, 1, true) ~= nil then return true end
    return false
end

-- Strictly conforms to kickside.connection:connection.discover_resources
-- ({ success, resources?, next_cursor?, error? }). Follows Twilio pagination
-- across Incoming Phone Numbers and Verify v2 Services without truncating at
-- 100 items or swallowing partial 403/404 errors.
function M.discover_resources(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local filter_type_raw, ft_err = opt_string(a.type, "type")
    if not filter_type_raw then return nil, ft_err end
    local want_numbers = true
    local want_verify = true
    if (filter_type_raw :: string) ~= "" then
        local canonical = normalize_discovery_type(filter_type_raw :: string)
        if not canonical then
            return { success = true, resources = {} }, nil
        end
        want_numbers = canonical == "twilio_phone_number"
        want_verify = canonical == "twilio_verify_service"
    end

    local q_raw, q_err = opt_string(a.q, "q")
    if not q_raw then return nil, q_err end
    local q_lower = string.lower(q_raw :: string)

    local limit = clamp_number(a.limit, 100, 1, 1000)
    local offset = 0
    local cursor_str, cur_err = opt_string(a.cursor, "cursor")
    if not cursor_str then return nil, cur_err end
    if (cursor_str :: string) ~= "" then
        local parsed_off = parse_discovery_cursor(cursor_str :: string)
        if not parsed_off then
            return { success = false, error = "Invalid Twilio discovery cursor" }, nil
        end
        offset = parsed_off :: number
    end

    local all_items: { { [string]: any } } = {}

    if want_numbers then
        local nums: { { [string]: any } } = {}
        local seen_pn: { [string]: boolean } = {}
        local seen_uris: { [string]: boolean } = {}
        local next_uri: string? = nil
        for _ = 1, MAX_DISCOVERY_PAGES do
            local call_opts: { [string]: any } = next_uri and { next_page_uri = next_uri } or { page_size = MAX_PAGE_SIZE }
            local res, r_err = M._api.list_phone_numbers(conn, call_opts, deadline)
            if not res then return nil, r_err end
            if not res.success then
                return {
                    success = false,
                    error = tostring(res.error or "Failed to discover Twilio Incoming Phone Numbers"),
                }, nil
            end
            local data = type(res.data) == "table" and (res.data :: { [string]: any }) or nil
            if not data or not is_json_array(data.incoming_phone_numbers) then
                return {
                    success = false,
                    error = "Twilio API returned unexpected response shape while discovering phone numbers",
                }, nil
            end
            for _, raw_n in ipairs(data.incoming_phone_numbers :: { any }) do
                local n = project_phone_number(raw_n)
                if n and not seen_pn[tostring(n.sid)] then
                    seen_pn[tostring(n.sid)] = true
                    nums[#nums + 1] = n
                end
            end
            local parsed_next, next_shape_err = parse_response_next_page_uri(data, conn.account_sid, "IncomingPhoneNumbers", res.status_code)
            if next_shape_err then
                return { success = false, error = tostring(next_shape_err.error) }, nil
            end
            if not parsed_next or seen_uris[parsed_next :: string] then
                break
            end
            seen_uris[parsed_next :: string] = true
            next_uri = parsed_next
        end
        table.sort(nums, function(x, y) return tostring(x.sid) < tostring(y.sid) end)
        for _, n in ipairs(nums) do
            local caps = type(n.capabilities) == "table" and (n.capabilities :: { [string]: any }) or {}
            local cap_list: { string } = { "read" }
            if conn.access_mode == "read_write" and caps.sms == true then
                cap_list[#cap_list + 1] = "write"
                cap_list[#cap_list + 1] = "sink"
            end
            local row: { [string]: any } = {
                type = "twilio_phone_number",
                id = tostring(n.sid),
                key = tostring(n.phone_number or n.sid),
                name = tostring(n.friendly_name or n.phone_number or n.sid),
                selectable = true,
                capabilities = cap_list,
                metadata = {
                    phone_number = n.phone_number,
                    sms = caps.sms == true,
                    mms = caps.mms == true,
                    voice = caps.voice == true,
                },
            }
            if resource_matches_query(row, q_lower) then
                all_items[#all_items + 1] = row
            end
        end
    end

    if want_verify then
        local svcs: { { [string]: any } } = {}
        local seen_va: { [string]: boolean } = {}
        local seen_urls: { [string]: boolean } = {}
        local next_url: string? = nil
        for _ = 1, MAX_DISCOVERY_PAGES do
            local call_opts: { [string]: any } = next_url and { next_page_url = next_url } or { page_size = MAX_PAGE_SIZE }
            local res, r_err = M._api.list_verify_services(conn, call_opts, deadline)
            if not res then return nil, r_err end
            if not res.success then
                return {
                    success = false,
                    error = tostring(res.error or "Failed to discover Twilio Verify services"),
                }, nil
            end
            local data = type(res.data) == "table" and (res.data :: { [string]: any }) or nil
            if not data or not is_json_array(data.services) then
                return {
                    success = false,
                    error = "Twilio API returned unexpected response shape while discovering Verify services",
                }, nil
            end
            for _, raw_s in ipairs(data.services :: { any }) do
                local s = project_verify_service(raw_s)
                if s and not seen_va[tostring(s.sid)] then
                    seen_va[tostring(s.sid)] = true
                    svcs[#svcs + 1] = s
                end
            end
            local parsed_next, next_shape_err = parse_verify_next_page_url(data, res.status_code)
            if next_shape_err then
                return { success = false, error = tostring(next_shape_err.error) }, nil
            end
            if not parsed_next or seen_urls[parsed_next :: string] then
                break
            end
            seen_urls[parsed_next :: string] = true
            next_url = parsed_next
        end
        table.sort(svcs, function(x, y) return tostring(x.sid) < tostring(y.sid) end)
        for _, s in ipairs(svcs) do
            local row: { [string]: any } = {
                type = "twilio_verify_service",
                id = tostring(s.sid),
                key = tostring(s.sid),
                name = tostring(s.friendly_name or s.sid),
                selectable = true,
                capabilities = conn.access_mode == "read_write" and { "read", "write" } or { "read" },
                metadata = {
                    code_length = s.code_length,
                    lookup_enabled = s.lookup_enabled == true,
                },
            }
            if resource_matches_query(row, q_lower) then
                all_items[#all_items + 1] = row
            end
        end
    end

    local page: { any } = {}
    local start_idx = offset + 1
    local end_idx = math.min(#all_items, offset + limit)
    for i = start_idx, end_idx do
        page[#page + 1] = all_items[i]
    end

    local out: { [string]: any } = {
        success = true,
        resources = page,
    }
    if end_idx < #all_items then
        out.next_cursor = "o=" .. tostring(end_idx)
    end
    return out, nil
end

-- ─── Read operations (ACCESS.READ) ──────────────────────────────────────

function M.get_account(connection_id: any, _args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local res, r_err = M._api.get_account(conn, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if type(res.data) ~= "table" or type((res.data :: { [string]: any }).sid) ~= "string" then
        return invalid_shape(res.status_code, "Twilio account object"), nil
    end
    return {
        success = true,
        account = project_account(res.data :: { [string]: any }),
    }, nil
end

function M.list_messages(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local query_opts: { [string]: any } = {}
    local next_uri, nu_err = opt_string(a.next_page_uri, "next_page_uri")
    if not next_uri then return nil, nu_err end
    if (next_uri :: string) ~= "" then
        local pinned, p_err = url_guard.validate_next_page_uri(next_uri, conn.account_sid, "Messages")
        if not pinned then return nil, p_err end
        query_opts.next_page_uri = pinned
    else
        local to_raw, to_s_err = opt_string(a.to, "to")
        if not to_raw then return nil, to_s_err end
        if (to_raw :: string) ~= "" then
            local valid_to, t_err = url_guard.validate_e164(to_raw, "to")
            if not valid_to then return nil, t_err end
            query_opts.to = valid_to
        end
        local from_raw, fr_s_err = opt_string(a.from, "from")
        if not from_raw then return nil, fr_s_err end
        if (from_raw :: string) ~= "" then
            local valid_from, f_err = url_guard.validate_e164(from_raw, "from")
            if not valid_from then return nil, f_err end
            query_opts.from = valid_from
        end
        local ds_after, da_err = normalize_date_filter(a.date_sent_after, "date_sent_after")
        if da_err then return nil, da_err end
        if ds_after then query_opts.date_sent_gte = ds_after end

        local ds_before, db_err = normalize_date_filter(a.date_sent_before, "date_sent_before")
        if db_err then return nil, db_err end
        if ds_before then query_opts.date_sent_before = ds_before end

        query_opts.page_size = clamp_number(a.page_size, DEFAULT_PAGE_SIZE, 1, MAX_PAGE_SIZE)
    end

    local res, r_err = M._api.list_messages(conn, query_opts, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or nil
    if not data or not is_json_array(data.messages) then
        return invalid_shape(res.status_code, "Twilio messages response object"), nil
    end

    local messages: { any } = {}
    for _, raw_m in ipairs(data.messages :: { any }) do
        local m = project_message(raw_m)
        if m then messages[#messages + 1] = m end
    end

    local next_page_uri, next_shape_err = parse_response_next_page_uri(data, conn.account_sid, "Messages", res.status_code)
    if next_shape_err then
        return next_shape_err, nil
    end

    return {
        success = true,
        account_sid = conn.account_sid,
        messages = messages,
        count = #messages,
        next_page_uri = next_page_uri,
    }, nil
end

function M.get_message(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local msid, m_err = url_guard.validate_message_sid(a.message_sid)
    if not msid then return nil, m_err end

    local res, r_err = M._api.get_message(conn, msid :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local projected = project_message(res.data)
    if not projected then
        return invalid_shape(res.status_code, "Twilio message object"), nil
    end
    return {
        success = true,
        account_sid = conn.account_sid,
        message = projected,
    }, nil
end

function M.list_calls(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local query_opts: { [string]: any } = {}
    local next_uri, nu_err = opt_string(a.next_page_uri, "next_page_uri")
    if not next_uri then return nil, nu_err end
    if (next_uri :: string) ~= "" then
        local pinned, p_err = url_guard.validate_next_page_uri(next_uri, conn.account_sid, "Calls")
        if not pinned then return nil, p_err end
        query_opts.next_page_uri = pinned
    else
        local to_raw, to_s_err = opt_string(a.to, "to")
        if not to_raw then return nil, to_s_err end
        if (to_raw :: string) ~= "" then
            local valid_to, t_err = url_guard.validate_e164(to_raw, "to")
            if not valid_to then return nil, t_err end
            query_opts.to = valid_to
        end
        local from_raw, fr_s_err = opt_string(a.from, "from")
        if not from_raw then return nil, fr_s_err end
        if (from_raw :: string) ~= "" then
            local valid_from, f_err = url_guard.validate_e164(from_raw, "from")
            if not valid_from then return nil, f_err end
            query_opts.from = valid_from
        end
        local status_raw, st_s_err = opt_string(a.status, "status")
        if not status_raw then return nil, st_s_err end
        if (status_raw :: string) ~= "" then
            local st = string.lower(status_raw :: string)
            if not VALID_CALL_STATUS_FILTERS[st] then
                return nil, invalid("status must be one of: queued, ringing, in-progress, canceled, completed, failed, busy, no-answer")
            end
            query_opts.status = st
        end
        local st_after, sa_err = normalize_date_filter(a.start_time_after, "start_time_after")
        if sa_err then return nil, sa_err end
        if st_after then query_opts.start_time_gte = st_after end

        local st_before, sb_err = normalize_date_filter(a.start_time_before, "start_time_before")
        if sb_err then return nil, sb_err end
        if st_before then query_opts.start_time_before = st_before end

        query_opts.page_size = clamp_number(a.page_size, DEFAULT_PAGE_SIZE, 1, MAX_PAGE_SIZE)
    end

    local res, r_err = M._api.list_calls(conn, query_opts, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or nil
    if not data or not is_json_array(data.calls) then
        return invalid_shape(res.status_code, "Twilio calls response object"), nil
    end

    local calls: { any } = {}
    for _, raw_c in ipairs(data.calls :: { any }) do
        local c = project_call(raw_c)
        if c then calls[#calls + 1] = c end
    end

    local next_page_uri, next_shape_err = parse_response_next_page_uri(data, conn.account_sid, "Calls", res.status_code)
    if next_shape_err then
        return next_shape_err, nil
    end

    return {
        success = true,
        account_sid = conn.account_sid,
        calls = calls,
        count = #calls,
        next_page_uri = next_page_uri,
    }, nil
end

function M.get_call(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local csid, c_err = url_guard.validate_call_sid(a.call_sid)
    if not csid then return nil, c_err end

    local res, r_err = M._api.get_call(conn, csid :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local projected = project_call(res.data)
    if not projected then
        return invalid_shape(res.status_code, "Twilio call object"), nil
    end
    return {
        success = true,
        account_sid = conn.account_sid,
        call = projected,
    }, nil
end

function M.list_phone_numbers(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local query_opts: { [string]: any } = {}
    local next_uri, nu_err = opt_string(a.next_page_uri, "next_page_uri")
    if not next_uri then return nil, nu_err end
    if (next_uri :: string) ~= "" then
        local pinned, p_err = url_guard.validate_next_page_uri(next_uri, conn.account_sid, "IncomingPhoneNumbers")
        if not pinned then return nil, p_err end
        query_opts.next_page_uri = pinned
    else
        query_opts.page_size = clamp_number(a.page_size, DEFAULT_PAGE_SIZE, 1, MAX_PAGE_SIZE)
        local pn_raw, pn_s_err = opt_string(a.phone_number, "phone_number")
        if not pn_raw then return nil, pn_s_err end
        if (pn_raw :: string) ~= "" then
            local valid_pn, p_err = url_guard.validate_e164(pn_raw, "phone_number")
            if not valid_pn then return nil, p_err end
            query_opts.phone_number = valid_pn
        end
        local fn_raw, fn_s_err = opt_string(a.friendly_name, "friendly_name")
        if not fn_raw then return nil, fn_s_err end
        if (fn_raw :: string) ~= "" then
            if #(fn_raw :: string) > 128 then
                return nil, invalid("friendly_name must be a string up to 128 characters")
            end
            query_opts.friendly_name = fn_raw
        end
    end

    local res, r_err = M._api.list_phone_numbers(conn, query_opts, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or nil
    if not data or not is_json_array(data.incoming_phone_numbers) then
        return invalid_shape(res.status_code, "Twilio incoming_phone_numbers response object"), nil
    end

    local phone_numbers: { any } = {}
    for _, raw_n in ipairs(data.incoming_phone_numbers :: { any }) do
        local n = project_phone_number(raw_n)
        if n then phone_numbers[#phone_numbers + 1] = n end
    end

    local next_page_uri, next_shape_err = parse_response_next_page_uri(data, conn.account_sid, "IncomingPhoneNumbers", res.status_code)
    if next_shape_err then
        return next_shape_err, nil
    end

    return {
        success = true,
        account_sid = conn.account_sid,
        phone_numbers = phone_numbers,
        count = #phone_numbers,
        next_page_uri = next_page_uri,
    }, nil
end

function M.list_verify_services(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local query_opts: { [string]: any } = {}
    local next_url, nu_err = opt_string(a.next_page_url, "next_page_url")
    if not next_url then return nil, nu_err end
    if (next_url :: string) ~= "" then
        local pinned, p_err = url_guard.validate_verify_next_page_url(next_url)
        if not pinned then return nil, p_err end
        query_opts.next_page_url = pinned
    else
        query_opts.page_size = clamp_number(a.page_size, DEFAULT_PAGE_SIZE, 1, MAX_PAGE_SIZE)
    end

    local res, r_err = M._api.list_verify_services(conn, query_opts, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or nil
    if not data or not is_json_array(data.services) then
        return invalid_shape(res.status_code, "Twilio Verify services response object"), nil
    end

    local services: { any } = {}
    for _, raw_s in ipairs(data.services :: { any }) do
        local s = project_verify_service(raw_s)
        if s then services[#services + 1] = s end
    end

    local next_page_url, next_shape_err = parse_verify_next_page_url(data, res.status_code)
    if next_shape_err then
        return next_shape_err, nil
    end

    return {
        success = true,
        services = services,
        count = #services,
        next_page_url = next_page_url,
    }, nil
end

-- Secret-isolated constant-time X-Twilio-Signature HMAC-SHA1 verification using
-- the connection's Account Auth Token without ever returning the raw secret.
function M.verify_webhook_signature(connection_id: any, args: any): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    if type(conn.auth_token) ~= "string" or conn.auth_token == "" then
        return nil, invalid("Twilio connection has no auth_token configured; Twilio signs webhooks with the Account Auth Token, not an API Key Secret")
    end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if type(a.url) ~= "string" or trim(a.url) == "" then
        return nil, invalid("url string is required")
    end
    local params = a.params
    if params ~= nil and type(params) ~= "table" then
        return nil, invalid("params must be a table when provided")
    end
    local sig = a.signature
    if sig == nil then sig = a.x_twilio_signature end
    if sig == nil then
        return { success = true, valid = false, algorithm = "hmac-sha1" }, nil
    end
    if type(sig) ~= "string" then
        return nil, invalid("signature must be a string")
    end
    if trim(sig) == "" then
        return { success = true, valid = false, algorithm = "hmac-sha1" }, nil
    end
    local valid, v_err = webhook_verify.verify_signature(a.url, params, sig, conn.auth_token)
    if v_err then return nil, v_err end
    return {
        success = true,
        valid = valid,
        algorithm = "hmac-sha1",
    }, nil
end

-- ─── Write operations (ACCESS.WRITE + read_write + confirm=true) ───────

function M.send_sms(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to send SMS via Twilio")
    end

    local to_num, to_err = url_guard.validate_e164(a.to, "to")
    if not to_num then return nil, to_err end

    local allow_err = require_recipient_allowed(conn, to_num :: string, false)
    if allow_err then return nil, allow_err end

    if type(a.body) ~= "string" then
        return nil, invalid("body must be a non-empty string")
    end
    local body_str = a.body :: string
    if trim(body_str) == "" then
        return nil, invalid("body must not be empty")
    end
    local body_chars = utf8.len(body_str)
    if not body_chars then
        return nil, invalid("body must be valid UTF-8")
    end
    if body_chars > MAX_SMS_BODY_LENGTH then
        return nil, invalid("body exceeds maximum length of " .. tostring(MAX_SMS_BODY_LENGTH) .. " characters")
    end

    local arg_from, fr_s_err = opt_string(a.from, "from")
    if not arg_from then return nil, fr_s_err end
    local arg_mg, mg_s_err = opt_string(a.messaging_service_sid, "messaging_service_sid")
    if not arg_mg then return nil, mg_s_err end
    if (arg_from :: string) ~= "" and (arg_mg :: string) ~= "" then
        return nil, invalid("Specify either from or messaging_service_sid, not both")
    end

    local eff_from = ""
    local eff_mg = ""
    if (arg_from :: string) ~= "" then
        local vf, f_err = url_guard.validate_e164(arg_from, "from")
        if not vf then return nil, f_err end
        eff_from = vf :: string
    elseif (arg_mg :: string) ~= "" then
        local vmg, mg_err = url_guard.validate_messaging_service_sid(arg_mg)
        if not vmg then return nil, mg_err end
        eff_mg = vmg :: string
    elseif conn.from_number ~= "" then
        eff_from = conn.from_number
    elseif conn.messaging_service_sid ~= "" then
        eff_mg = conn.messaging_service_sid
    else
        return nil, invalid("A sender from number (E.164) or messaging_service_sid (MG...) is required on the request or connection")
    end

    local cb_raw, cb_s_err = opt_string(a.status_callback, "status_callback")
    if not cb_raw then return nil, cb_s_err end
    local status_callback: string? = nil
    if (cb_raw :: string) ~= "" then
        local valid_cb, cb_err = url_guard.validate_public_https_url(cb_raw, "status_callback")
        if not valid_cb then return nil, cb_err end
        status_callback = valid_cb
    end

    local res, r_err = M._api.send_sms(conn, {
        to = to_num,
        body = body_str,
        from = eff_from ~= "" and eff_from or nil,
        messaging_service_sid = eff_mg ~= "" and eff_mg or nil,
        status_callback = status_callback,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    local projected = project_message(res.data)
    if not projected then
        return unconfirmed_write(res.status_code, "Twilio sent message object"), nil
    end
    return {
        success = true,
        account_sid = conn.account_sid,
        message = projected,
    }, nil
end

function M.start_verification(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to start a Twilio verification")
    end

    local chan_raw, ch_s_err = opt_string(a.channel, "channel")
    if not chan_raw then return nil, ch_s_err end
    local channel = string.lower(chan_raw :: string)
    if not VALID_VERIFY_CHANNELS[channel] then
        return nil, invalid("channel must be one of: sms, call, email")
    end

    local is_email = channel == "email"
    local recipient: string?
    local rec_err: error?
    if is_email then
        recipient, rec_err = url_guard.validate_email(a.to, "to")
    else
        recipient, rec_err = url_guard.validate_e164(a.to, "to")
    end
    if not recipient then return nil, rec_err end

    local allow_err = require_recipient_allowed(conn, recipient :: string, is_email)
    if allow_err then return nil, allow_err end

    local vsid_arg, va_s_err = opt_string(a.verify_service_sid, "verify_service_sid")
    if not vsid_arg then return nil, va_s_err end
    local vsid_raw = (vsid_arg :: string) ~= "" and (vsid_arg :: string) or conn.verify_service_sid
    if vsid_raw == "" then
        return nil, invalid("verify_service_sid (VA...) is required on the request or connection")
    end
    local vsid, v_err = url_guard.validate_verify_service_sid(vsid_raw)
    if not vsid then return nil, v_err end

    local locale, l_err = url_guard.validate_locale(a.locale)
    if l_err then return nil, l_err end

    local res, r_err = M._api.start_verification(conn, vsid :: string, {
        to = recipient,
        channel = channel,
        locale = locale,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or nil
    if not data or trim(data.sid) == "" then
        return unconfirmed_write(res.status_code, "Twilio Verify verification object"), nil
    end
    return {
        success = true,
        verification = {
            sid = tostring(data.sid),
            service_sid = tostring(data.service_sid or vsid),
            to = tostring(data.to or recipient),
            channel = tostring(data.channel or channel),
            status = tostring(data.status or "pending"),
            valid = data.valid == true,
            date_created = type(data.date_created) == "string" and data.date_created or nil,
            date_updated = type(data.date_updated) == "string" and data.date_updated or nil,
        },
    }, nil
end

function M.check_verification(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to check a Twilio verification code")
    end

    if type(a.to) ~= "string" then
        return nil, invalid("to must be an E.164 phone number or email address string")
    end
    local raw_to = trim(a.to)
    local is_email = raw_to:find("@", 1, true) ~= nil
    local recipient: string?
    local rec_err: error?
    if is_email then
        recipient, rec_err = url_guard.validate_email(raw_to, "to")
    else
        recipient, rec_err = url_guard.validate_e164(raw_to, "to")
    end
    if not recipient then return nil, rec_err end

    local allow_err = require_recipient_allowed(conn, recipient :: string, is_email)
    if allow_err then return nil, allow_err end

    if type(a.code) ~= "string" then
        return nil, invalid("code must be a 4 to 10 character verification code string")
    end
    local code = trim(a.code)
    if #code < 4 or #code > 10 or not code:match("^[A-Za-z0-9]+$") then
        return nil, invalid("code must be 4 to 10 alphanumeric characters")
    end

    local vsid_arg, va_s_err = opt_string(a.verify_service_sid, "verify_service_sid")
    if not vsid_arg then return nil, va_s_err end
    local vsid_raw = (vsid_arg :: string) ~= "" and (vsid_arg :: string) or conn.verify_service_sid
    if vsid_raw == "" then
        return nil, invalid("verify_service_sid (VA...) is required on the request or connection")
    end
    local vsid, v_err = url_guard.validate_verify_service_sid(vsid_raw)
    if not vsid then return nil, v_err end

    local res, r_err = M._api.check_verification(conn, vsid :: string, {
        to = recipient,
        code = code,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or nil
    if not data or trim(data.status) == "" then
        return unconfirmed_write(res.status_code, "Twilio Verify verification check object"), nil
    end
    return {
        success = true,
        verification_check = {
            sid = type(data.sid) == "string" and data.sid or nil,
            service_sid = tostring(data.service_sid or vsid),
            to = tostring(data.to or recipient),
            channel = type(data.channel) == "string" and data.channel or nil,
            status = tostring(data.status),
            valid = data.valid == true,
            date_created = type(data.date_created) == "string" and data.date_created or nil,
            date_updated = type(data.date_updated) == "string" and data.date_updated or nil,
        },
    }, nil
end

function M.cancel_call(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to cancel or complete a Twilio call")
    end

    local csid, c_err = url_guard.validate_call_sid(a.call_sid)
    if not csid then return nil, c_err end

    local status_raw, st_s_err = opt_string(a.status, "status")
    if not status_raw then return nil, st_s_err end
    local status = "canceled"
    if (status_raw :: string) ~= "" then
        local st = string.lower(status_raw :: string)
        if not VALID_CANCEL_CALL_STATUSES[st] then
            return nil, invalid("status must be 'canceled' or 'completed'")
        end
        status = st
    end

    local res, r_err = M._api.update_call_status(conn, csid :: string, status, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    local projected = project_call(res.data)
    if not projected then
        return unconfirmed_write(res.status_code, "Twilio updated call object"), nil
    end
    return {
        success = true,
        call = projected,
    }, nil
end

return M
