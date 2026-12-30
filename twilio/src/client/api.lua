-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Twilio REST (/2010-04-01/) and Verify v2 (/v2/) HTTP transport client
-- enforcing strict HTTPS:443 origin & path pinning, HTTP Basic Auth (API Key
-- SID + Secret or Account SID + Auth Token), application/x-www-form-urlencoded
-- POST bodies, bounded timeout honoring deadline, 10 MiB max_response_body,
-- capacity_http.wrap with pcall-guarded retry_after, fail-closed response.url
-- same-origin parity & 3xx refusal, fail-closed malformed 2xx JSON, complete
-- 5xx body suppression, and strict secret/Basic/OTP redaction.

local http_client = require("http_client")
local json = require("json")
local time = require("time")
local base64 = require("base64")
local url_guard = require("url_guard")
local capacity_http = require("capacity_http")

local M = {}
M._http = http_client
M._capacity = nil :: any

M.MAX_RESPONSE_BYTES = 10 * 1024 * 1024
M.DEFAULT_TIMEOUT_SECONDS = 30
M.MIN_TIMEOUT_SECONDS = 5
M.MAX_TIMEOUT_SECONDS = 120
M.DEFAULT_RATE_LIMIT_MS = 1000
M.MAX_RETRY_AFTER_MS = 86400000

type SendSpec = {
    endpoint: string, -- "api" | "verify"
    method: string,
    path: string,
    query_pairs?: { { string } },
    form_fields?: { { string } },
    raw_relative_uri?: string,
    deadline?: string,
    extra_secrets?: { string },
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function clamp_timeout_seconds(v: any): number
    local n = tonumber(v)
    if not n or n ~= n then return M.DEFAULT_TIMEOUT_SECONDS end
    if n < M.MIN_TIMEOUT_SECONDS then return M.MIN_TIMEOUT_SECONDS end
    if n > M.MAX_TIMEOUT_SECONDS then return M.MAX_TIMEOUT_SECONDS end
    return math.floor(n)
end

local function resolve_timeout(conn: any, deadline: string?): string?
    local configured = clamp_timeout_seconds(type(conn) == "table" and conn.timeout_seconds or nil)
    local eff_deadline = deadline
    if (type(eff_deadline) ~= "string" or eff_deadline == "") and type(conn) == "table" and type(conn.deadline) == "string" then
        eff_deadline = conn.deadline
    end
    if type(eff_deadline) ~= "string" or eff_deadline == "" then
        return tostring(configured) .. "s"
    end
    local parsed, err = time.parse(time.RFC3339NANO, eff_deadline)
    if err or not parsed then
        parsed, err = time.parse(time.RFC3339, eff_deadline)
    end
    if err or not parsed then
        return tostring(configured) .. "s"
    end
    local rem = parsed:sub(time.now()):seconds()
    if rem <= 0 then return nil end
    local bounded = math.max(1, math.min(configured, math.floor(rem)))
    return tostring(bounded) .. "s"
end

local function header_ci(headers: any, target: string): string?
    if type(headers) ~= "table" then return nil end
    local want = string.lower(target)
    for k, v in pairs(headers :: { [string]: any }) do
        if type(k) == "string" and string.lower(k) == want then
            if type(v) == "string" then return v end
            if type(v) == "table" and type((v :: { any })[1]) == "string" then
                return (v :: { string })[1]
            end
        end
    end
    return nil
end

function M.parse_retry_after_ms(headers: any): number?
    local ra = header_ci(headers, "retry-after")
    if not ra or ra == "" then return nil end
    local ok, delay = pcall(capacity_http.retry_after, {
        headers = { ["Retry-After"] = ra },
    }, M.DEFAULT_RATE_LIMIT_MS)
    if ok and type(delay) == "number" and delay == delay and delay >= 0 and delay < math.huge then
        if delay > M.MAX_RETRY_AFTER_MS then
            return M.MAX_RETRY_AFTER_MS
        end
        return math.floor(delay)
    end
    return M.DEFAULT_RATE_LIMIT_MS
end

local function encode_pairs(pairs_list: { { string } }?): string
    if type(pairs_list) ~= "table" or #pairs_list == 0 then return "" end
    local parts: { string } = {}
    for _, kv in ipairs(pairs_list) do
        local k = kv[1]
        local v = kv[2]
        if type(k) == "string" and k ~= "" and type(v) == "string" then
            parts[#parts + 1] = url_guard.encode_component(k) .. "=" .. url_guard.encode_component(v)
        end
    end
    return table.concat(parts, "&")
end

local function origin_key(url: string): string?
    local scheme, authority = url:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://([^/%?#]+)")
    if not scheme or not authority then return nil end
    local s = string.lower(scheme)
    local a = string.lower(authority)
    local host: string
    local port: string?
    if a:sub(1, 1) == "[" then
        local h, p = a:match("^(%[[^%]]+%]):?(%d*)$")
        if not h then return nil end
        host = h
        port = p ~= "" and p or nil
    else
        local h, p = a:match("^([^:]+):(%d+)$")
        if h then
            host = h
            port = p
        else
            host = a
            port = nil
        end
    end
    local eff_port = port or (s == "https" and "443" or (s == "http" and "80" or ""))
    return s .. "://" .. host .. ":" .. eff_port
end

local function build_auth_header(conn: any): (string?, { string }, error?)
    if type(conn) ~= "table" then
        return nil, {}, errors.new({ kind = errors.INVALID, message = "Twilio connection context is required" })
    end
    local secrets: { string } = {}
    local user = ""
    local pass = ""

    local api_key_sid = type(conn.api_key_sid) == "string" and trim(conn.api_key_sid) or ""
    local api_key_secret = type(conn.api_key_secret) == "string" and trim(conn.api_key_secret) or ""
    local auth_token = type(conn.auth_token) == "string" and trim(conn.auth_token) or ""
    local account_sid = type(conn.account_sid) == "string" and trim(conn.account_sid) or ""

    if auth_token ~= "" then secrets[#secrets + 1] = auth_token end
    if api_key_secret ~= "" then secrets[#secrets + 1] = api_key_secret end

    if api_key_sid ~= "" then
        if api_key_secret == "" then
            return nil, secrets, errors.new({ kind = errors.INVALID, message = "Twilio api_key_secret is required when api_key_sid is set" })
        end
        user = api_key_sid
        pass = api_key_secret
    elseif auth_token ~= "" then
        if account_sid == "" then
            return nil, secrets, errors.new({ kind = errors.INVALID, message = "Twilio account_sid is required" })
        end
        user = account_sid
        pass = auth_token
    else
        return nil, secrets, errors.new({ kind = errors.INVALID, message = "Twilio connection requires auth_token or api_key_sid + api_key_secret" })
    end

    local b64 = base64.encode(user .. ":" .. pass)
    if type(b64) ~= "string" or b64 == "" then
        return nil, secrets, errors.new({ kind = errors.INTERNAL, message = "Failed to encode Twilio Basic Auth credentials" })
    end
    secrets[#secrets + 1] = b64
    return "Basic " .. b64, secrets, nil
end

local function execute_raw_request(conn: any, spec: SendSpec): (any?, error?)
    local is_verify = spec.endpoint == "verify"
    local origin: string?
    local o_err: error?
    if is_verify then
        origin, o_err = url_guard.resolve_verify_origin()
    else
        origin, o_err = url_guard.resolve_api_origin()
    end
    if not origin then return nil, o_err end

    local safe_url: string?
    local u_err: error?
    if type(spec.raw_relative_uri) == "string" and spec.raw_relative_uri ~= "" then
        local full = (origin :: string):gsub("/+$", "") .. (spec.raw_relative_uri :: string)
        if is_verify then
            safe_url, u_err = url_guard.validate_verify_url(full)
        else
            safe_url, u_err = url_guard.validate_api_url(full)
        end
    else
        local qs = encode_pairs(spec.query_pairs)
        if is_verify then
            safe_url, u_err = url_guard.build_verify_url(origin :: string, spec.path, qs ~= "" and qs or nil)
        else
            safe_url, u_err = url_guard.build_api_url(origin :: string, spec.path, qs ~= "" and qs or nil)
        end
    end
    if not safe_url then return nil, u_err end

    local auth_header, secrets, a_err = build_auth_header(conn)
    if not auth_header then return nil, a_err end
    if type(spec.extra_secrets) == "table" then
        for _, s in ipairs(spec.extra_secrets :: { string }) do
            if type(s) == "string" and s ~= "" then
                secrets[#secrets + 1] = s
            end
        end
    end

    local timeout = resolve_timeout(conn, spec.deadline)
    if not timeout then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Twilio request deadline elapsed", retryable = true })
    end

    local headers: { [string]: string } = {
        ["Authorization"] = auth_header :: string,
        ["Accept"] = "application/json",
        ["User-Agent"] = "kickside-twilio-provider",
    }

    local opts: { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string } = {
        headers = headers,
        timeout = timeout,
        max_response_body = M.MAX_RESPONSE_BYTES,
    }
    if spec.form_fields ~= nil then
        opts.body = encode_pairs(spec.form_fields)
        headers["Content-Type"] = "application/x-www-form-urlencoded"
    end

    -- A failed write may have reached Twilio, so only reads are retryable.
    local read = spec.method == "GET"

    local reply, req_err = M._http.request(spec.method, safe_url :: string, opts)
    if req_err then
        if errors.is(req_err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Twilio request blocked by outbound security policy" })
        end
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            message = "Twilio transport failed: " .. url_guard.redact(tostring(req_err), secrets),
            retryable = read,
        })
    end
    if not reply then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Twilio returned no response", retryable = read })
    end

    local final_url = type(reply.url) == "string" and trim(reply.url) or ""
    if final_url == "" then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Response URL missing; refusing unverified redirect target",
        })
    end
    local expected_origin = origin_key(safe_url :: string)
    local final_origin = origin_key(final_url)
    if not expected_origin or not final_origin or final_origin ~= expected_origin then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Twilio request redirected to a different origin",
        })
    end

    local status = tonumber(reply.status_code) or 0
    if status >= 300 and status < 400 then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Twilio API redirect responses (HTTP " .. tostring(status) .. ") are not followed",
        })
    end

    local raw = type(reply.body) == "string" and (reply.body :: string) or ""

    if status >= 500 then
        local err_msg, safe_details = url_guard.redact_5xx_error(status)
        return {
            success = false,
            status_code = status,
            error = err_msg,
            details = safe_details,
            retryable = read,
        }, nil
    end

    if status >= 200 and status < 300 then
        local trimmed_raw = trim(raw)
        if trimmed_raw == "" or trimmed_raw:sub(1, 1) ~= "{" then
            return {
                success = false,
                status_code = status,
                error_kind = "invalid_response",
                error = "Twilio API returned empty or non-object JSON response (HTTP " .. tostring(status) .. ")",
                retryable = read,
            }, nil
        end
        local decoded, d_err = json.decode(trimmed_raw)
        if d_err or type(decoded) ~= "table" then
            return {
                success = false,
                status_code = status,
                error_kind = "invalid_response",
                error = "Twilio API returned malformed JSON response (HTTP " .. tostring(status) .. ")",
                retryable = read,
            }, nil
        end
        return {
            success = true,
            status_code = status,
            data = decoded,
        }, nil
    end

    local parsed: any = nil
    if raw ~= "" then
        local decoded, d_err = json.decode(raw)
        if not d_err then parsed = decoded end
    end

    local safe_raw = url_guard.redact(raw, secrets)
    local err_msg = "Twilio API error (HTTP " .. tostring(status) .. ")"
    local provider_code: string? = nil
    if type(parsed) == "table" then
        local pt = parsed :: { [string]: any }
        if pt.code ~= nil then
            provider_code = tostring(pt.code)
        end
        local detail = pt.message or pt.detail or (type(pt.error) == "string" and pt.error or nil)
        if type(detail) == "string" and detail ~= "" then
            err_msg = err_msg .. ": " .. url_guard.redact(detail, secrets)
        end
        if provider_code and provider_code ~= "" then
            err_msg = err_msg .. " (code " .. provider_code .. ")"
        end
    elseif safe_raw ~= "" then
        err_msg = err_msg .. ": " .. safe_raw:sub(1, 200)
    end

    local out: { [string]: any } = {
        success = false,
        status_code = status,
        error = err_msg,
        details = safe_raw:sub(1, 300),
        provider_code = provider_code,
        retryable = status == 429,
    }
    if status == 429 then
        out.error_kind = "rate_limited"
        out.retry_after_ms = M.parse_retry_after_ms(reply.headers) or M.DEFAULT_RATE_LIMIT_MS
    end
    return out, nil
end

local wrapped_execute = capacity_http.wrap(execute_raw_request, function(conn: any): (string?, error?)
    if type(conn) == "table" then
        local cid = conn.component_id or conn.connection_id
        if type(cid) == "string" and cid ~= "" then
            return cid, nil
        end
    end
    return nil, nil
end)

local function send_request(conn: any, spec: SendSpec): (any?, error?)
    if M._capacity ~= nil then
        local comp_id: string? = nil
        if type(conn) == "table" then
            local cid = conn.component_id or conn.connection_id
            if type(cid) == "string" and cid ~= "" then comp_id = cid end
        end
        return M._capacity.invoke(comp_id, function()
            return execute_raw_request(conn, spec)
        end)
    end
    return wrapped_execute(conn, spec)
end

-- ─── Twilio REST API (/2010-04-01/) ────────────────────────────────────

function M.get_account(conn: any, deadline: string?): (any?, error?)
    local acct, err = url_guard.validate_account_sid(type(conn) == "table" and conn.account_sid or nil)
    if not acct then return nil, err end
    return send_request(conn, {
        endpoint = "api",
        method = "GET",
        path = "/2010-04-01/Accounts/" .. (acct :: string) .. ".json",
        deadline = deadline,
    })
end

function M.list_messages(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local acct, err = url_guard.validate_account_sid(type(conn) == "table" and conn.account_sid or nil)
    if not acct then return nil, err end
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    if type(o.next_page_uri) == "string" and trim(o.next_page_uri) ~= "" then
        local pinned, p_err = url_guard.validate_next_page_uri(o.next_page_uri, acct :: string, "Messages")
        if not pinned then return nil, p_err end
        return send_request(conn, {
            endpoint = "api",
            method = "GET",
            path = "/2010-04-01/Accounts/" .. (acct :: string) .. "/Messages.json",
            raw_relative_uri = pinned,
            deadline = deadline,
        })
    end
    local q: { { string } } = {}
    if type(o.to) == "string" and o.to ~= "" then q[#q + 1] = { "To", o.to } end
    if type(o.from) == "string" and o.from ~= "" then q[#q + 1] = { "From", o.from } end
    -- In Twilio REST API, the HTTP '=' separator supplies the '=' in DateSent>= and DateSent<=,
    -- so the query parameter keys are strictly "DateSent>" and "DateSent<".
    if type(o.date_sent_gte) == "string" and o.date_sent_gte ~= "" then q[#q + 1] = { "DateSent>", o.date_sent_gte } end
    if type(o.date_sent_before) == "string" and o.date_sent_before ~= "" then q[#q + 1] = { "DateSent<", o.date_sent_before } end
    if type(o.page_size) == "number" and o.page_size >= 1 then
        q[#q + 1] = { "PageSize", tostring(math.floor(o.page_size)) }
    end
    return send_request(conn, {
        endpoint = "api",
        method = "GET",
        path = "/2010-04-01/Accounts/" .. (acct :: string) .. "/Messages.json",
        query_pairs = q,
        deadline = deadline,
    })
end

function M.get_message(conn: any, message_sid: string, deadline: string?): (any?, error?)
    local acct, err = url_guard.validate_account_sid(type(conn) == "table" and conn.account_sid or nil)
    if not acct then return nil, err end
    local msid, m_err = url_guard.validate_message_sid(message_sid)
    if not msid then return nil, m_err end
    return send_request(conn, {
        endpoint = "api",
        method = "GET",
        path = "/2010-04-01/Accounts/" .. (acct :: string) .. "/Messages/" .. (msid :: string) .. ".json",
        deadline = deadline,
    })
end

function M.send_sms(conn: any, payload: { [string]: any }, deadline: string?): (any?, error?)
    local acct, err = url_guard.validate_account_sid(type(conn) == "table" and conn.account_sid or nil)
    if not acct then return nil, err end
    local form: { { string } } = {
        { "To", tostring(payload.to) },
        { "Body", tostring(payload.body) },
    }
    if type(payload.from) == "string" and payload.from ~= "" then
        form[#form + 1] = { "From", payload.from }
    elseif type(payload.messaging_service_sid) == "string" and payload.messaging_service_sid ~= "" then
        form[#form + 1] = { "MessagingServiceSid", payload.messaging_service_sid }
    end
    if type(payload.status_callback) == "string" and payload.status_callback ~= "" then
        form[#form + 1] = { "StatusCallback", payload.status_callback }
    end
    return send_request(conn, {
        endpoint = "api",
        method = "POST",
        path = "/2010-04-01/Accounts/" .. (acct :: string) .. "/Messages.json",
        form_fields = form,
        deadline = deadline,
    })
end

function M.list_calls(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local acct, err = url_guard.validate_account_sid(type(conn) == "table" and conn.account_sid or nil)
    if not acct then return nil, err end
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    if type(o.next_page_uri) == "string" and trim(o.next_page_uri) ~= "" then
        local pinned, p_err = url_guard.validate_next_page_uri(o.next_page_uri, acct :: string, "Calls")
        if not pinned then return nil, p_err end
        return send_request(conn, {
            endpoint = "api",
            method = "GET",
            path = "/2010-04-01/Accounts/" .. (acct :: string) .. "/Calls.json",
            raw_relative_uri = pinned,
            deadline = deadline,
        })
    end
    local q: { { string } } = {}
    if type(o.to) == "string" and o.to ~= "" then q[#q + 1] = { "To", o.to } end
    if type(o.from) == "string" and o.from ~= "" then q[#q + 1] = { "From", o.from } end
    if type(o.status) == "string" and o.status ~= "" then q[#q + 1] = { "Status", o.status } end
    -- In Twilio REST API, the HTTP '=' separator supplies the '=' in StartTime>= and StartTime<=,
    -- so the query parameter keys are strictly "StartTime>" and "StartTime<".
    if type(o.start_time_gte) == "string" and o.start_time_gte ~= "" then q[#q + 1] = { "StartTime>", o.start_time_gte } end
    if type(o.start_time_before) == "string" and o.start_time_before ~= "" then q[#q + 1] = { "StartTime<", o.start_time_before } end
    if type(o.page_size) == "number" and o.page_size >= 1 then
        q[#q + 1] = { "PageSize", tostring(math.floor(o.page_size)) }
    end
    return send_request(conn, {
        endpoint = "api",
        method = "GET",
        path = "/2010-04-01/Accounts/" .. (acct :: string) .. "/Calls.json",
        query_pairs = q,
        deadline = deadline,
    })
end

function M.get_call(conn: any, call_sid: string, deadline: string?): (any?, error?)
    local acct, err = url_guard.validate_account_sid(type(conn) == "table" and conn.account_sid or nil)
    if not acct then return nil, err end
    local csid, c_err = url_guard.validate_call_sid(call_sid)
    if not csid then return nil, c_err end
    return send_request(conn, {
        endpoint = "api",
        method = "GET",
        path = "/2010-04-01/Accounts/" .. (acct :: string) .. "/Calls/" .. (csid :: string) .. ".json",
        deadline = deadline,
    })
end

function M.update_call_status(conn: any, call_sid: string, status: string, deadline: string?): (any?, error?)
    local acct, err = url_guard.validate_account_sid(type(conn) == "table" and conn.account_sid or nil)
    if not acct then return nil, err end
    local csid, c_err = url_guard.validate_call_sid(call_sid)
    if not csid then return nil, c_err end
    return send_request(conn, {
        endpoint = "api",
        method = "POST",
        path = "/2010-04-01/Accounts/" .. (acct :: string) .. "/Calls/" .. (csid :: string) .. ".json",
        form_fields = {
            { "Status", status },
        },
        deadline = deadline,
    })
end

function M.list_phone_numbers(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local acct, err = url_guard.validate_account_sid(type(conn) == "table" and conn.account_sid or nil)
    if not acct then return nil, err end
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    if type(o.next_page_uri) == "string" and trim(o.next_page_uri) ~= "" then
        local pinned, p_err = url_guard.validate_next_page_uri(o.next_page_uri, acct :: string, "IncomingPhoneNumbers")
        if not pinned then return nil, p_err end
        return send_request(conn, {
            endpoint = "api",
            method = "GET",
            path = "/2010-04-01/Accounts/" .. (acct :: string) .. "/IncomingPhoneNumbers.json",
            raw_relative_uri = pinned,
            deadline = deadline,
        })
    end
    local q: { { string } } = {}
    if type(o.phone_number) == "string" and o.phone_number ~= "" then q[#q + 1] = { "PhoneNumber", o.phone_number } end
    if type(o.friendly_name) == "string" and o.friendly_name ~= "" then q[#q + 1] = { "FriendlyName", o.friendly_name } end
    if type(o.page_size) == "number" and o.page_size >= 1 then
        q[#q + 1] = { "PageSize", tostring(math.floor(o.page_size)) }
    end
    return send_request(conn, {
        endpoint = "api",
        method = "GET",
        path = "/2010-04-01/Accounts/" .. (acct :: string) .. "/IncomingPhoneNumbers.json",
        query_pairs = q,
        deadline = deadline,
    })
end

-- ─── Twilio Verify v2 API (/v2/) ───────────────────────────────────────

function M.list_verify_services(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    if type(o.next_page_url) == "string" and trim(o.next_page_url) ~= "" then
        local pinned, p_err = url_guard.validate_verify_next_page_url(o.next_page_url)
        if not pinned then return nil, p_err end
        return send_request(conn, {
            endpoint = "verify",
            method = "GET",
            path = "/v2/Services",
            raw_relative_uri = pinned,
            deadline = deadline,
        })
    end
    local q: { { string } } = {}
    if type(o.page_size) == "number" and o.page_size >= 1 then
        q[#q + 1] = { "PageSize", tostring(math.floor(o.page_size)) }
    end
    return send_request(conn, {
        endpoint = "verify",
        method = "GET",
        path = "/v2/Services",
        query_pairs = q,
        deadline = deadline,
    })
end

function M.start_verification(conn: any, verify_service_sid: string, payload: { [string]: any }, deadline: string?): (any?, error?)
    local vsid, v_err = url_guard.validate_verify_service_sid(verify_service_sid)
    if not vsid then return nil, v_err end
    local form: { { string } } = {
        { "To", tostring(payload.to) },
        { "Channel", tostring(payload.channel) },
    }
    if type(payload.locale) == "string" and payload.locale ~= "" then
        form[#form + 1] = { "Locale", payload.locale }
    end
    return send_request(conn, {
        endpoint = "verify",
        method = "POST",
        path = "/v2/Services/" .. (vsid :: string) .. "/Verifications",
        form_fields = form,
        deadline = deadline,
    })
end

function M.check_verification(conn: any, verify_service_sid: string, payload: { [string]: any }, deadline: string?): (any?, error?)
    local vsid, v_err = url_guard.validate_verify_service_sid(verify_service_sid)
    if not vsid then return nil, v_err end
    local code = tostring(payload.code or "")
    return send_request(conn, {
        endpoint = "verify",
        method = "POST",
        path = "/v2/Services/" .. (vsid :: string) .. "/VerificationCheck",
        form_fields = {
            { "To", tostring(payload.to) },
            { "Code", code },
        },
        deadline = deadline,
        extra_secrets = code ~= "" and { code } or nil,
    })
end

return M
