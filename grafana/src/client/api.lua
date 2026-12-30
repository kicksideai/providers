-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Hardened Grafana HTTP API v11/v12 transport wrapped with capacity_http
-- pacing, Retry-After handling, 10 MiB body cap, deadline clamping, strict
-- HTTPS:443 origin pinning, 3xx refusal, fail-closed reply.url origin+path
-- parity, 5xx body suppression, glsa_/glc_/Bearer/JWT secret redaction, and
-- non-retryable post-2xx mutation failures.

local http_client = require("http_client")
local json = require("json")
local time = require("time")
local url_guard = require("url_guard")
local capacity_http = require("capacity_http")

local M = {}
M._http = http_client

M.MAX_RESPONSE_BYTES = 10 * 1024 * 1024 -- 10 MiB
M.MAX_RETRY_AFTER_MS = 300000

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function resolve_timeout(conn: any, deadline: string?): (string?, error?)
    local raw_timeout = type(conn) == "table" and conn.timeout_seconds or nil
    local configured, t_err = url_guard.validate_timeout_seconds(raw_timeout, url_guard.DEFAULT_TIMEOUT_SECONDS)
    if not configured then return nil, t_err end
    if type(deadline) ~= "string" or deadline == "" then
        return tostring(configured) .. "s", nil
    end
    local parsed, err = time.parse(time.RFC3339, deadline)
    if err or not parsed then
        return tostring(configured) .. "s", nil
    end
    local rem = parsed:sub(time.now()):seconds()
    if rem <= 0 then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Grafana request deadline elapsed", retryable = true })
    end
    local bounded = math.max(1, math.min(configured :: number, math.floor(rem)))
    return tostring(bounded) .. "s", nil
end

-- Encodes scalar or array-valued query parameters deterministically.
local function query_string(params: { [string]: any }?): string
    if type(params) ~= "table" then return "" end
    local keys: { string } = {}
    for k, _ in pairs(params :: { [string]: any }) do
        if type(k) == "string" and k ~= "" then
            keys[#keys + 1] = k
        end
    end
    table.sort(keys)
    local parts: { string } = {}
    for _, k in ipairs(keys) do
        local v = (params :: { [string]: any })[k]
        local ek = url_guard.encode_component(k)
        if type(v) == "string" and v ~= "" then
            parts[#parts + 1] = ek .. "=" .. url_guard.encode_component(v)
        elseif type(v) == "boolean" then
            parts[#parts + 1] = ek .. "=" .. (v and "true" or "false")
        elseif type(v) == "number" and v == v then
            parts[#parts + 1] = ek .. "=" .. url_guard.encode_component(tostring(v))
        elseif type(v) == "table" then
            for _, elem in ipairs(v :: { any }) do
                if type(elem) == "string" and elem ~= "" then
                    parts[#parts + 1] = ek .. "=" .. url_guard.encode_component(elem)
                end
            end
        end
    end
    return table.concat(parts, "&")
end

local function collect_secrets(conn: any, extra_secrets: { string }?): { string }
    local out: { string } = {}
    if type(conn) == "table" then
        if type(conn.service_account_token) == "string" and conn.service_account_token ~= "" then
            out[#out + 1] = conn.service_account_token
        end
        if type(conn.webhook_secret) == "string" and conn.webhook_secret ~= "" then
            out[#out + 1] = conn.webhook_secret
        end
    end
    if type(extra_secrets) == "table" then
        for _, s in ipairs(extra_secrets) do
            if type(s) == "string" and s ~= "" then
                out[#out + 1] = s
            end
        end
    end
    return out
end

local function header_value(headers: any, target: string): string?
    if type(headers) ~= "table" then return nil end
    local want = target:lower()
    for k, v in pairs(headers :: { [string]: any }) do
        if type(k) == "string" and k:lower() == want then
            if type(v) == "string" then return v end
            if type(v) == "table" and type((v :: { any })[1]) == "string" then
                return (v :: { any })[1] :: string
            end
        end
    end
    return nil
end

function M.parse_retry_after_ms(headers: any): number
    local retry_after = header_value(headers, "retry-after")
    if retry_after then
        local trimmed = trim(retry_after)
        local sec = tonumber(trimmed)
        if sec and sec == sec and sec >= 0 and sec < math.huge then
            return math.max(1000, math.min(M.MAX_RETRY_AFTER_MS, math.ceil(sec * 1000)))
        end
        local ok, ms = pcall(capacity_http.retry_after, { headers = { ["Retry-After"] = trimmed } }, 1000)
        if ok and type(ms) == "number" and ms >= 0 then
            return math.max(1000, math.min(M.MAX_RETRY_AFTER_MS, math.floor(ms)))
        end
    end
    return 1000
end

local function raw_request(
    conn: any,
    method: string,
    path: string,
    params: { [string]: any }?,
    body: any?,
    deadline: string?,
    extra_secrets: { string }?,
    allow_empty_2xx: boolean?,
    is_mutation: boolean?
): (any?, error?)
    local base_url = type(conn) == "table" and type(conn.base_url) == "string" and conn.base_url or ""
    local qs = query_string(params)
    local safe_url, u_err = url_guard.build_url(base_url, path, qs ~= "" and qs or nil)
    if not safe_url then return nil, u_err end

    local token = type(conn) == "table" and type(conn.service_account_token) == "string" and conn.service_account_token or ""
    if token == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Grafana connection is missing service_account_token" })
    end

    local timeout, t_err = resolve_timeout(conn, deadline)
    if not timeout then return nil, t_err end

    local secrets = collect_secrets(conn, extra_secrets)
    local headers: { [string]: string } = {
        ["Authorization"] = "Bearer " .. token,
        ["Accept"] = "application/json",
        ["User-Agent"] = "kickside-grafana-provider",
    }
    if type(conn) == "table" and type(conn.org_id) == "string" and conn.org_id ~= "" then
        headers["X-Grafana-Org-Id"] = conn.org_id
    end

    local opts: { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string } = {
        headers = headers,
        timeout = timeout :: string,
        max_response_body = M.MAX_RESPONSE_BYTES,
    }
    if body ~= nil then
        local enc, enc_err = json.encode(body)
        if enc_err then
            return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode Grafana request JSON" })
        end
        opts.body = enc
        headers["Content-Type"] = "application/json"
    end

    local reply, req_err = M._http.request(method, safe_url :: string, opts)
    if req_err then
        if errors.is(req_err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Grafana request blocked by outbound security policy" })
        end
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            message = "Grafana transport failed: " .. url_guard.redact(tostring(req_err), secrets),
            retryable = is_mutation ~= true,
        })
    end
    if not reply then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            message = "Grafana returned no response",
            retryable = is_mutation ~= true,
        })
    end

    local status = math.floor(tonumber(reply.status_code) or 0)
    -- Refuse all 3xx redirects so Service Account Tokens never cross origins or paths.
    if status >= 300 and status < 400 then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Grafana API redirects are not permitted" })
    end
    -- Fail closed if final response URL is missing/empty or violates origin+path parity.
    local final_url = type(reply.url) == "string" and trim(reply.url) or ""
    if final_url == "" then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Grafana API response URL missing; refusing unverified redirect target",
        })
    end
    if not url_guard.same_origin_and_path(safe_url, final_url) then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Grafana API response URL origin or path mismatch",
        })
    end

    local raw = type(reply.body) == "string" and (reply.body :: string) or ""
    if #raw > M.MAX_RESPONSE_BYTES then
        local ambiguous = is_mutation == true and status >= 200 and status < 300
        return {
            success = false,
            status_code = status,
            error_code = "response_too_large",
            error_kind = "invalid_response",
            error = "Grafana response body exceeds 10 MiB limit",
            retryable = is_mutation ~= true,
            post_2xx_ambiguous = ambiguous,
        }, nil
    end

    -- Complete 5xx body suppression: never echo upstream 5xx bodies or traces.
    if status >= 500 then
        return {
            success = false,
            status_code = status,
            error_kind = "server_error",
            error = "Grafana API server error (HTTP " .. tostring(status) .. ")",
            details = "[5xx response body redacted]",
            retryable = is_mutation ~= true,
        }, nil
    end

    local parsed: any = nil
    local decode_err: any = nil
    if raw ~= "" then
        local decoded, d_err = json.decode(raw)
        if d_err then
            decode_err = d_err
        else
            parsed = decoded
        end
    end

    if status >= 200 and status < 300 then
        if allow_empty_2xx == true and trim(raw) == "" then
            return { success = true, status_code = status, data = nil }, nil
        end
        if decode_err or trim(raw) == "" or type(parsed) ~= "table" then
            local msg = trim(raw) == ""
                and "Grafana returned empty response body"
                or "Grafana returned malformed JSON response"
            local ambiguous = is_mutation == true
            return {
                success = false,
                status_code = status,
                error_code = "invalid_response",
                error_kind = "invalid_response",
                error = msg,
                message = msg,
                -- Post-2xx mutation failures are non-retryable for direct callers
                -- to prevent duplicate annotations or silences; sink maps
                -- post_2xx_ambiguous to UNCERTAIN via at_most_once.
                retryable = not ambiguous,
                post_2xx_ambiguous = ambiguous,
            }, nil
        end
        return { success = true, status_code = status, data = parsed }, nil
    end

    local safe_raw = url_guard.redact(raw, secrets)
    local err_msg = "Grafana API error (HTTP " .. tostring(status) .. ")"
    local err_code: string? = nil
    if type(parsed) == "table" then
        local pt = parsed :: { [string]: any }
        if type(pt.messageId) == "string" and pt.messageId ~= "" then
            err_code = pt.messageId
        elseif type(pt.errorType) == "string" and pt.errorType ~= "" then
            err_code = pt.errorType
        end
        if type(pt.message) == "string" and pt.message ~= "" then
            err_msg = err_msg .. ": " .. url_guard.redact(pt.message, secrets)
        elseif type(pt.error) == "string" and pt.error ~= "" then
            err_msg = err_msg .. ": " .. url_guard.redact(pt.error, secrets)
        end
    elseif safe_raw ~= "" then
        err_msg = err_msg .. ": " .. safe_raw:sub(1, 240)
    end

    local retry_after_ms: number? = nil
    if status == 429 then
        retry_after_ms = M.parse_retry_after_ms(reply.headers)
    end
    local error_kind = "request_failed"
    if status == 401 then
        error_kind = "unauthorized"
    elseif status == 403 then
        error_kind = "forbidden"
    elseif status == 404 then
        error_kind = "not_found"
    elseif status == 409 then
        error_kind = "conflict"
    elseif status == 422 then
        error_kind = "unprocessable"
    elseif status == 429 then
        error_kind = "rate_limited"
    end

    return {
        success = false,
        status_code = status,
        error_code = err_code,
        error_kind = error_kind,
        error = err_msg,
        details = safe_raw:sub(1, 400),
        retryable = status == 429,
        retry_after_ms = retry_after_ms,
    }, nil
end

local send_request = capacity_http.wrap(raw_request, function(conn: any): (string?, error?)
    if type(conn) == "table" and type(conn.component_id) == "string" and conn.component_id ~= "" then
        return conn.component_id, nil
    end
    return nil, nil
end)

M.request = send_request

function M.get_org(conn: any, deadline: string?): (any?, error?)
    return send_request(conn, "GET", "/api/org", nil, nil, deadline, nil, false, false)
end

function M.search(conn: any, params: { [string]: any }?, deadline: string?): (any?, error?)
    return send_request(conn, "GET", "/api/search", params, nil, deadline, nil, false, false)
end

function M.get_dashboard_by_uid(conn: any, uid: string, deadline: string?): (any?, error?)
    local safe_uid, err = url_guard.validate_uid(uid, "dashboard uid")
    if not safe_uid then return nil, err end
    return send_request(conn, "GET", "/api/dashboards/uid/" .. url_guard.encode_component(safe_uid :: string), nil, nil, deadline, nil, false, false)
end

function M.list_datasources(conn: any, deadline: string?): (any?, error?)
    return send_request(conn, "GET", "/api/datasources", nil, nil, deadline, nil, false, false)
end

function M.get_datasource_by_uid(conn: any, uid: string, deadline: string?): (any?, error?)
    local safe_uid, err = url_guard.validate_uid(uid, "datasource uid")
    if not safe_uid then return nil, err end
    return send_request(conn, "GET", "/api/datasources/uid/" .. url_guard.encode_component(safe_uid :: string), nil, nil, deadline, nil, false, false)
end

function M.query_datasource(conn: any, payload: { [string]: any }, deadline: string?): (any?, error?)
    return send_request(conn, "POST", "/api/ds/query", nil, payload, deadline, nil, false, false)
end

function M.list_alerts(conn: any, params: { [string]: any }?, deadline: string?): (any?, error?)
    return send_request(conn, "GET", "/api/alertmanager/grafana/api/v2/alerts", params, nil, deadline, nil, false, false)
end

function M.list_alert_rules(conn: any, deadline: string?): (any?, error?)
    return send_request(conn, "GET", "/api/prometheus/grafana/api/v1/rules", nil, nil, deadline, nil, false, false)
end

function M.list_annotations(conn: any, params: { [string]: any }?, deadline: string?): (any?, error?)
    return send_request(conn, "GET", "/api/annotations", params, nil, deadline, nil, false, false)
end

function M.create_annotation(conn: any, payload: { [string]: any }, deadline: string?): (any?, error?)
    return send_request(conn, "POST", "/api/annotations", nil, payload, deadline, nil, false, true)
end

function M.list_silences(conn: any, params: { [string]: any }?, deadline: string?): (any?, error?)
    return send_request(conn, "GET", "/api/alertmanager/grafana/api/v2/silences", params, nil, deadline, nil, false, false)
end

function M.create_silence(conn: any, payload: { [string]: any }, deadline: string?): (any?, error?)
    return send_request(conn, "POST", "/api/alertmanager/grafana/api/v2/silences", nil, payload, deadline, nil, false, true)
end

function M.expire_silence(conn: any, silence_id: string, deadline: string?): (any?, error?)
    local safe_id, err = url_guard.validate_id(silence_id, "silence_id")
    if not safe_id then return nil, err end
    return send_request(
        conn,
        "DELETE",
        "/api/alertmanager/grafana/api/v2/silence/" .. url_guard.encode_component(safe_id :: string),
        nil,
        nil,
        deadline,
        nil,
        true,
        true
    )
end

return M
