-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- QuickBooks Online Accounting API v3 HTTP transport client enforcing strict
-- HTTPS:443 Intuit origin & path pinning, canonical kickside/oauth persisted
-- token retrieval and single-retry 401 refresh via get_access_token({
-- rejected_access_token = ... }) (ZERO unpersisted in-memory token refresh),
-- bounded 30s timeout honoring deadline, 10 MiB max_response_body, fail-closed
-- response.url same-origin parity and 3xx redirect refusal, fail-closed
-- malformed 2xx JSON validation, complete 5xx body suppression, capacity_http
-- integration with pcall-guarded Retry-After, and strict secret redaction.

local http_client = require("http_client")
local json = require("json")
local time = require("time")
local url_guard = require("url_guard")
local qbo_query = require("qbo_query")
local capacity_http = require("capacity_http")

local M = {}
M._http = http_client
M._capacity = capacity_http.new()

M.MAX_RESPONSE_BYTES = 10 * 1024 * 1024
M.DEFAULT_TIMEOUT_SECONDS = 30
M.MIN_TIMEOUT_SECONDS = 5
M.MAX_TIMEOUT_SECONDS = 120
M.DEFAULT_RATE_LIMIT_MS = 1000
M.MAX_RETRY_AFTER_MS = 86400000

local ENTITY_PATH_MAP: { [string]: string } = {
    Customer = "customer",
    Invoice = "invoice",
    Bill = "bill",
    Payment = "payment",
    Account = "account",
    Item = "item",
    Vendor = "vendor",
}

type RequestOpts = {
    content_type?: string,
    extra_headers?: { [string]: string },
    unrepeatable?: boolean,
}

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
    local parsed, err = time.parse(time.RFC3339, eff_deadline)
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

local function query_string(pairs_list: { { string } }?): string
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

local function verify_reply_origin_and_redirect(reply: any, expected_url: string): error?
    local final_url = type(reply.url) == "string" and (reply.url:gsub("^%s+", ""):gsub("%s+$", "")) or ""
    if final_url == "" then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "QuickBooks API response URL missing; refusing unverified redirect target",
        })
    end
    local expected_origin = origin_key(expected_url)
    local final_origin = origin_key(final_url)
    if not expected_origin or not final_origin or final_origin ~= expected_origin then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "QuickBooks API request redirected to a different origin",
        })
    end
    local status = tonumber(reply.status_code) or 0
    if status >= 300 and status < 400 then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "QuickBooks API redirect responses (HTTP " .. tostring(status) .. ") are not followed",
        })
    end
    return nil
end

local function safe_token(v: any): string?
    if type(v) ~= "string" or v == "" or v:find("[%c%s]") then
        return nil
    end
    return v
end

-- Resolves an access token from either kickside.oauth:oauth_connection_contract
-- (supporting persisted refresh/rotation via rejected_access_token) or a
-- manual access-token connection.
local function acquire_token(conn: any, rejected: string?, secrets: { string }): (string?, string?, error?)
    if type(conn) ~= "table" then
        return nil, nil, errors.new({ kind = errors.INVALID, message = "QuickBooks connection handle is required" })
    end
    if conn.oauth ~= nil then
        local req = rejected and { rejected_access_token = rejected } or {}
        local res, err = conn.oauth:get_access_token(req)
        if err then
            return nil, "QuickBooks OAuth token retrieval failed: " .. url_guard.redact(tostring(err), secrets), nil
        end
        if type(res) ~= "table" then
            return nil, "QuickBooks OAuth connection returned an invalid token payload; reconnect QuickBooks", nil
        end
        local rt = res :: { [string]: any }
        if rt.success ~= true or rt.is_expired == true then
            local reason = type(rt.error) == "string" and rt.error ~= "" and url_guard.redact(rt.error, secrets) or "token expired or revoked"
            return nil, "QuickBooks OAuth authorization required (" .. reason .. ")", nil
        end
        local tok = safe_token(rt.access_token)
        if not tok then
            return nil, "QuickBooks OAuth connection returned an empty or malformed access_token", nil
        end
        secrets[#secrets + 1] = tok
        return tok, nil, nil
    end
    if rejected ~= nil then
        return nil, nil, nil
    end
    local tok = safe_token(conn.access_token)
    if not tok then
        return nil, nil, errors.new({ kind = errors.INVALID, message = "QuickBooks connection is missing a valid access_token" })
    end
    secrets[#secrets + 1] = tok
    return tok, nil, nil
end

local function parse_qbo_fault(parsed: any, secrets: { string }): (string?, string?)
    if type(parsed) ~= "table" then return nil, nil end
    local pt = parsed :: { [string]: any }
    local fault = type(pt.Fault) == "table" and (pt.Fault :: { [string]: any }) or (type(pt.fault) == "table" and (pt.fault :: { [string]: any }) or nil)
    if fault then
        local errs = type(fault.Error) == "table" and (fault.Error :: { any }) or (type(fault.error) == "table" and (fault.error :: { any }) or nil)
        if errs and type(errs[1]) == "table" then
            local e1 = errs[1] :: { [string]: any }
            local pcode = type(e1.code) == "string" and e1.code or nil
            local m = type(e1.Message) == "string" and e1.Message or (type(e1.message) == "string" and e1.message or "")
            local d = type(e1.Detail) == "string" and e1.Detail or (type(e1.detail) == "string" and e1.detail or "")
            local combined = m
            if d ~= "" and d ~= m then
                combined = combined ~= "" and (combined .. " - " .. d) or d
            end
            if combined ~= "" then
                return url_guard.redact(combined, secrets), pcode
            end
            return nil, pcode
        end
    end
    local detail = pt.error_description or pt.message or (type(pt.error) == "string" and pt.error or nil)
    if type(detail) == "string" and detail ~= "" then
        return url_guard.redact(detail, secrets), nil
    end
    return nil, nil
end

local function send_request(
    conn: any,
    method: string,
    sub_path: string,
    query_pairs: { { string } }?,
    body: any?,
    deadline: string?,
    req_opts: RequestOpts?
): (any?, error?)
    local realm_id, r_err = url_guard.validate_realm_id(type(conn) == "table" and conn.realm_id or nil)
    if not realm_id then return nil, r_err end
    local environment, e_err = url_guard.validate_environment(type(conn) == "table" and conn.environment or nil)
    if not environment then return nil, e_err end
    local minor_version, m_err = url_guard.validate_minor_version(type(conn) == "table" and conn.minor_version or nil)
    if not minor_version then return nil, m_err end

    local origin, o_err = url_guard.resolve_api_origin(environment)
    if not origin then return nil, o_err end

    local q: { { string } } = {}
    if type(query_pairs) == "table" then
        for _, kv in ipairs(query_pairs) do
            q[#q + 1] = kv
        end
    end
    q[#q + 1] = { "minorversion", minor_version :: string }

    local safe_url, u_err = url_guard.build_api_url(origin :: string, realm_id :: string, sub_path, query_string(q), environment)
    if not safe_url then return nil, u_err end

    local timeout = resolve_timeout(conn, deadline)
    if not timeout then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "QuickBooks request deadline elapsed", retryable = true })
    end

    local secrets: { string } = {}
    local ro = req_opts or {}
    -- An unrepeatable write is not retryable once the request is sent: it may have been applied.
    local retry_safe = ro.unrepeatable ~= true

    local encoded_body: string? = nil
    if body ~= nil then
        if type(body) == "string" then
            encoded_body = body :: string
        else
            local enc, enc_err = json.encode(body)
            if enc_err or type(enc) ~= "string" then
                return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode QuickBooks request JSON body" })
            end
            encoded_body = enc
        end
    end

    local function build_opts(token: string): { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string }
        local headers: { [string]: string } = {
            ["Authorization"] = "Bearer " .. token,
            ["Accept"] = "application/json",
            ["User-Agent"] = "kickside-quickbooks-provider",
        }
        if type(ro.content_type) == "string" and ro.content_type ~= "" then
            headers["Content-Type"] = ro.content_type
        elseif encoded_body ~= nil then
            headers["Content-Type"] = "application/json"
        end
        if type(ro.extra_headers) == "table" then
            for k, v in pairs(ro.extra_headers :: { [string]: string }) do
                headers[k] = v
            end
        end
        local opts: { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string } = {
            headers = headers,
            timeout = timeout :: string,
            max_response_body = M.MAX_RESPONSE_BYTES,
        }
        if encoded_body ~= nil then
            opts.body = encoded_body
        end
        return opts
    end

    local comp_id: string? = nil
    if type(conn) == "table" then
        local raw_cid = conn.component_id or conn.connection_id
        if type(raw_cid) == "string" and raw_cid ~= "" then
            comp_id = raw_cid
        end
    end

    local function dispatch_once(token: string): (any?, error?)
        local reply, req_err = M._http.request(method, safe_url :: string, build_opts(token))
        if req_err then
            if errors.is(req_err, errors.PERMISSION_DENIED) then
                return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "QuickBooks request blocked by outbound security policy" })
            end
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                message = "QuickBooks transport failed: " .. url_guard.redact(tostring(req_err), secrets),
                retryable = retry_safe,
            })
        end
        if not reply then
            return nil, errors.new({ kind = errors.UNAVAILABLE, message = "QuickBooks returned no response", retryable = retry_safe })
        end
        local sec_err = verify_reply_origin_and_redirect(reply, safe_url :: string)
        if sec_err then return nil, sec_err end
        return reply, nil
    end

    local function execute_http(): (any?, error?)
        local token, auth_fail_msg, tok_err = acquire_token(conn, nil, secrets)
        if tok_err then return nil, tok_err end
        if not token then
            return {
                success = false,
                status_code = 401,
                error_kind = "needs_reauth",
                error = auth_fail_msg or "QuickBooks OAuth authorization required",
                retryable = false,
            }, nil
        end

        local reply, d_err = dispatch_once(token :: string)
        if not reply then return nil, d_err end

        local status = tonumber(reply.status_code) or 0
        -- Canonical single-retry refresh through kickside.oauth:oauth_connection_contract:
        -- persists rotated refresh tokens and updates needs_reauth atomically inside kickside/oauth.
        if status == 401 and conn.oauth ~= nil then
            local refreshed, refresh_msg, refresh_err = acquire_token(conn, token, secrets)
            if refresh_err then return nil, refresh_err end
            if not refreshed then
                return {
                    success = false,
                    status_code = 401,
                    error_kind = "needs_reauth",
                    error = refresh_msg or "QuickBooks OAuth token refresh failed; reconnect QuickBooks",
                    retryable = false,
                }, nil
            end
            reply, d_err = dispatch_once(refreshed :: string)
            if not reply then return nil, d_err end
            status = tonumber(reply.status_code) or 0
        end

        local raw = type(reply.body) == "string" and (reply.body :: string) or ""

        if status >= 500 then
            local err_msg, safe_details = url_guard.redact_5xx_error(status)
            return {
                success = false,
                status_code = status,
                error = err_msg,
                details = safe_details,
                retryable = retry_safe,
            }, nil
        end

        if status >= 200 and status < 300 then
            local trimmed = (raw:gsub("^%s+", ""):gsub("%s+$", ""))
            if trimmed == "" then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "QuickBooks API returned an empty response body (HTTP " .. tostring(status) .. ")",
                    retryable = retry_safe,
                }, nil
            end
            if trimmed:sub(1, 1) ~= "{" then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "QuickBooks API returned non-object JSON response (HTTP " .. tostring(status) .. ")",
                    retryable = retry_safe,
                }, nil
            end
            local decoded, dec_err = json.decode(trimmed)
            if dec_err or type(decoded) ~= "table" then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "QuickBooks API returned malformed JSON response (HTTP " .. tostring(status) .. ")",
                    retryable = retry_safe,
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
            local decoded, dec_err = json.decode(raw)
            if not dec_err then parsed = decoded end
        end
        local safe_raw = url_guard.redact(raw, secrets)
        local detail_msg, provider_code = parse_qbo_fault(parsed, secrets)
        local err_msg = "QuickBooks API error (HTTP " .. tostring(status) .. ")"
        if detail_msg and detail_msg ~= "" then
            err_msg = err_msg .. ": " .. detail_msg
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

    return M._capacity.invoke(comp_id, execute_http)
end

function M.get_company_info(conn: any, deadline: string?): (any?, error?)
    local rid, r_err = url_guard.validate_realm_id(type(conn) == "table" and conn.realm_id or nil)
    if not rid then return nil, r_err end
    return send_request(conn, "GET", "companyinfo/" .. (rid :: string), nil, nil, deadline)
end

function M.query(conn: any, spec: any, deadline: string?): (any?, error?)
    local stmt, q_err = qbo_query.build(spec)
    if not stmt then return nil, q_err end
    return send_request(conn, "GET", "query", { { "query", stmt :: string } }, nil, deadline)
end

function M.get_entity(conn: any, entity: string, entity_id: any, deadline: string?): (any?, error?)
    local seg = ENTITY_PATH_MAP[entity]
    if not seg then
        return nil, errors.new({ kind = errors.INVALID, message = "Unsupported QuickBooks entity: " .. tostring(entity) })
    end
    local id, id_err = url_guard.validate_qbo_id(entity_id, string.lower(entity) .. "_id")
    if not id then return nil, id_err end
    return send_request(conn, "GET", seg .. "/" .. (id :: string), nil, nil, deadline)
end

function M.create_entity(conn: any, entity: string, payload: { [string]: any }, deadline: string?): (any?, error?)
    local seg = ENTITY_PATH_MAP[entity]
    if not seg then
        return nil, errors.new({ kind = errors.INVALID, message = "Unsupported QuickBooks entity: " .. tostring(entity) })
    end
    -- A repeated POST books a second invoice or payment.
    local unrepeatable = entity == "Invoice" or entity == "Payment"
    return send_request(conn, "POST", seg, nil, payload, deadline, { unrepeatable = unrepeatable })
end

function M.update_entity(conn: any, entity: string, payload: { [string]: any }, deadline: string?): (any?, error?)
    local seg = ENTITY_PATH_MAP[entity]
    if not seg then
        return nil, errors.new({ kind = errors.INVALID, message = "Unsupported QuickBooks entity: " .. tostring(entity) })
    end
    return send_request(conn, "POST", seg, nil, payload, deadline)
end

function M.send_invoice(conn: any, invoice_id: any, send_to: string?, deadline: string?): (any?, error?)
    local id, id_err = url_guard.validate_qbo_id(invoice_id, "invoice_id")
    if not id then return nil, id_err end
    local q: { { string } } = {}
    if type(send_to) == "string" and send_to ~= "" then
        local valid_email, e_err = url_guard.validate_email(send_to, "send_to")
        if not valid_email then return nil, e_err end
        q[#q + 1] = { "sendTo", valid_email :: string }
    end
    return send_request(conn, "POST", "invoice/" .. (id :: string) .. "/send", q, "", deadline, {
        content_type = "application/octet-stream",
    })
end

function M.void_invoice(conn: any, invoice_id: any, sync_token: any, deadline: string?): (any?, error?)
    local id, id_err = url_guard.validate_qbo_id(invoice_id, "invoice_id")
    if not id then return nil, id_err end
    local st, st_err = url_guard.validate_sync_token(sync_token)
    if not st then return nil, st_err end
    return send_request(conn, "POST", "invoice", { { "operation", "void" } }, {
        Id = id :: string,
        SyncToken = st :: string,
    }, deadline)
end

function M.get_report(conn: any, report_name: any, params: { { string } }?, deadline: string?): (any?, error?)
    local rname, r_err = url_guard.validate_report_name(report_name)
    if not rname then return nil, r_err end
    return send_request(conn, "GET", "reports/" .. (rname :: string), params, nil, deadline)
end

return M
