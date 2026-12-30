-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Zendesk Support & Help Center REST API v2 HTTP client.
-- Enforces strict HTTPS:443 *.zendesk.com/api/v2/... origin allowlist,
-- {email}/token Basic Auth, redirect rejection & fail-closed reply.url origin
-- verification, structural 2xx JSON & shape validation, bounded response bodies,
-- configurable timeouts, and Basic Auth + 5xx body redaction.

local http_client = require("http_client")
local json = require("json")
local base64 = require("base64")
local time = require("time")
local url_guard = require("url_guard")

local M = {}
M._http = http_client

M.MAX_RESPONSE_BYTES = 4 * 1024 * 1024
M.DEFAULT_TIMEOUT_SECONDS = 15
M.MIN_TIMEOUT_SECONDS = 5
M.MAX_TIMEOUT_SECONDS = 120

local INT64_KEY = "__zendesk_int64__"
local EMPTY_ARRAY_KEY = "__zendesk_empty_array__"

-- Wraps a validated positive numeric ID string so encode_json_body emits it as
-- an exact unquoted 64-bit JSON integer literal without IEEE-754 float64 loss.
function M.int64(id_str: string): { [string]: string }
    return { [INT64_KEY] = id_str }
end

-- Marks an explicit empty JSON array so encode_json_body emits "[]" instead of "{}".
function M.empty_array(): { [string]: boolean }
    return { [EMPTY_ARRAY_KEY] = true }
end

local function is_int64_box(v: any): string?
    if type(v) ~= "table" then return nil end
    local raw = (v :: { [any]: any })[INT64_KEY]
    if type(raw) == "string" and raw:match("^[1-9][0-9]*$") then
        local count = 0
        for _ in pairs(v :: { [any]: any }) do count = count + 1 end
        if count == 1 then return raw end
    end
    return nil
end

local function is_empty_array_box(v: any): boolean
    if type(v) ~= "table" then return false end
    if (v :: { [any]: any })[EMPTY_ARRAY_KEY] ~= true then return false end
    local count = 0
    for _ in pairs(v :: { [any]: any }) do count = count + 1 end
    return count == 1
end

local function encode_json_value(v: any): (string?, error?)
    local t = type(v)
    if v == nil then return "null", nil end
    if t == "string" or t == "number" or t == "boolean" then
        local enc, err = json.encode(v)
        if err then return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode Zendesk JSON scalar" }) end
        return enc :: string, nil
    end
    if t ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "Unsupported JSON value type: " .. t })
    end
    local int64_lit = is_int64_box(v)
    if int64_lit then
        return int64_lit, nil
    end
    if is_empty_array_box(v) then
        return "[]", nil
    end

    local tbl = v :: { [any]: any }
    local n = #tbl
    local total = 0
    local all_seq = true
    for k, _ in pairs(tbl) do
        total = total + 1
        if type(k) ~= "number" or k < 1 or k > n or k ~= math.floor(k) then
            all_seq = false
        end
    end
    if total == 0 then
        return "{}", nil
    end
    if all_seq and total == n then
        local items: { string } = {}
        for i = 1, n do
            local enc, err = encode_json_value(tbl[i])
            if not enc then return nil, err end
            items[i] = enc :: string
        end
        return "[" .. table.concat(items, ",") .. "]", nil
    end

    local keys: { string } = {}
    for k, _ in pairs(tbl) do
        if type(k) ~= "string" then
            return nil, errors.new({ kind = errors.INVALID, message = "JSON object keys must be strings" })
        end
        keys[#keys + 1] = k
    end
    table.sort(keys)
    local fields: { string } = {}
    for _, k in ipairs(keys) do
        local key_enc, kerr = json.encode(k)
        if kerr then return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode JSON key" }) end
        local val_enc, verr = encode_json_value(tbl[k])
        if not val_enc then return nil, verr end
        fields[#fields + 1] = (key_enc :: string) .. ":" .. (val_enc :: string)
    end
    return "{" .. table.concat(fields, ",") .. "}", nil
end

function M.encode_json_body(body: any): (string?, error?)
    return encode_json_value(body)
end

type ShapeSpec = {
    allow_empty_2xx: boolean?,
    array_key: string?,
    object_key: string?,
    object_fields: { string }?,
}

local function clamp_timeout_seconds(v: any): number
    local n = tonumber(v)
    if not n or n ~= n or n >= math.huge then return M.DEFAULT_TIMEOUT_SECONDS end
    if n < M.MIN_TIMEOUT_SECONDS then return M.MIN_TIMEOUT_SECONDS end
    if n > M.MAX_TIMEOUT_SECONDS then return M.MAX_TIMEOUT_SECONDS end
    return math.floor(n)
end

local function resolve_timeout(conn: any, deadline: string?): string?
    local configured = clamp_timeout_seconds(type(conn) == "table" and conn.timeout_seconds or nil)
    if type(deadline) ~= "string" or deadline == "" then
        return tostring(configured) .. "s"
    end
    local parsed, err = time.parse(time.RFC3339NANO, deadline)
    if err or not parsed then
        parsed, err = time.parse(time.RFC3339, deadline)
    end
    if err or not parsed then
        return tostring(configured) .. "s"
    end
    local rem = parsed:sub(time.now()):seconds()
    if rem <= 0 then return nil end
    local bounded = math.max(1, math.min(configured, math.floor(rem)))
    return tostring(bounded) .. "s"
end

local function header_value(headers: any, wanted: string): string?
    if type(headers) ~= "table" then return nil end
    local target = wanted:lower()
    for k, v in pairs(headers :: { [string]: any }) do
        if type(k) == "string" and k:lower() == target then
            if type(v) == "table" then
                return tostring((v :: { any })[1] or "")
            end
            return tostring(v)
        end
    end
    return nil
end

local function parse_retry_after_ms(headers: any): number?
    local raw = header_value(headers, "retry-after")
    if not raw or raw == "" then return nil end
    local seconds = tonumber(raw)
    if seconds and seconds == seconds and seconds >= 0 and seconds < math.huge then
        return math.floor(math.min(seconds, 86400) * 1000)
    end
    return nil
end

local function build_auth(conn: any): (string?, { string }?, error?)
    if type(conn) ~= "table" then
        return nil, nil, errors.new({ kind = errors.INVALID, message = "Zendesk connection context is invalid" })
    end
    local email, e_err = url_guard.validate_email(conn.email)
    if not email then return nil, nil, e_err end
    local token = type(conn.api_token) == "string" and conn.api_token or ""
    if token == "" or token:find("%c") then
        return nil, nil, errors.new({ kind = errors.INVALID, message = "Zendesk connection is missing a valid API token" })
    end
    local raw_cred = (email :: string) .. "/token:" .. token
    local encoded = base64.encode(raw_cred)
    if type(encoded) ~= "string" or encoded == "" then
        return nil, nil, errors.new({ kind = errors.INVALID, message = "Failed to encode Zendesk Basic Auth credential" })
    end
    return "Basic " .. encoded, { token, raw_cred, encoded }, nil
end

local function query_string(params: { [string]: string? }?): string
    if type(params) ~= "table" then return "" end
    local parts: { string } = {}
    for k, v in pairs(params :: { [string]: string? }) do
        if type(v) == "string" and v ~= "" then
            parts[#parts + 1] = url_guard.encode_component(k) .. "=" .. url_guard.encode_component(v)
        end
    end
    table.sort(parts)
    return table.concat(parts, "&")
end

local function is_pure_array_table(val: any): boolean
    if type(val) ~= "table" then return false end
    local t = val :: { [any]: any }
    local count = 0
    for k, _ in pairs(t) do
        if type(k) ~= "number" or k < 1 or k ~= math.floor(k) then
            return false
        end
        count = count + 1
    end
    return count == #t
end

local function has_string_key(val: any): boolean
    if type(val) ~= "table" then return false end
    for k, _ in pairs(val :: { [any]: any }) do
        if type(k) == "string" then return true end
    end
    return false
end

local function has_any_field(val: { [string]: any }, fields: { string }?): boolean
    if type(fields) ~= "table" or #fields == 0 then
        return has_string_key(val)
    end
    for _, f in ipairs(fields) do
        if val[f] ~= nil then return true end
    end
    return false
end

local function invalid_response(status: number, message: string): { [string]: any }
    return {
        success = false,
        status_code = status,
        error_code = "invalid_response",
        retryable = true,
        error = message,
    }
end

-- Purely structural 2xx JSON validation (zero raw-string regexes that could
-- false-positive on user-supplied ticket descriptions or comments).
local function validate_2xx_shape(status: number, raw: string, parsed: any, expect: ShapeSpec?): { [string]: any }?
    local allow_empty = expect ~= nil and expect.allow_empty_2xx == true
    local trimmed = raw:gsub("^%s+", ""):gsub("%s+$", "")
    if trimmed == "" then
        if allow_empty then return nil end
        return invalid_response(status, "Zendesk API returned an empty response body (HTTP " .. tostring(status) .. ")")
    end
    if type(parsed) ~= "table" then
        return invalid_response(status, "Zendesk API returned a non-object JSON payload (HTTP " .. tostring(status) .. ")")
    end
    if trimmed:sub(1, 1) ~= "{" then
        return invalid_response(status, "Zendesk API returned a non-object top-level JSON value (HTTP " .. tostring(status) .. ")")
    end
    if not expect then return nil end

    local pt = parsed :: { [string]: any }
    if type(expect.array_key) == "string" then
        local key = expect.array_key :: string
        local val = pt[key]
        if not is_pure_array_table(val) then
            return invalid_response(status, "Zendesk API response is missing expected array field '" .. key .. "'")
        end
        for _, row in ipairs(val :: { any }) do
            if type(row) ~= "table" or (has_string_key(row) == false and #(row :: { any }) > 0) then
                return invalid_response(status, "Zendesk API array field '" .. key .. "' contains non-object entries")
            end
        end
    end
    if type(expect.object_key) == "string" then
        local key = expect.object_key :: string
        local val = pt[key]
        if type(val) ~= "table" then
            return invalid_response(status, "Zendesk API response is missing expected object field '" .. key .. "'")
        end
        local tbl = val :: { [any]: any }
        if #tbl > 0 and is_pure_array_table(tbl) then
            return invalid_response(status, "Zendesk API field '" .. key .. "' must be a JSON object")
        end
        if not has_any_field(val :: { [string]: any }, expect.object_fields) then
            return invalid_response(status, "Zendesk API object field '" .. key .. "' is missing required structural fields")
        end
    end
    return nil
end

local function verify_final_url(reply: any, expected_url: string, subdomain: string): error?
    local final_url = type(reply) == "table" and (reply :: { [string]: any }).url or nil
    if type(final_url) ~= "string" or final_url:gsub("^%s+", ""):gsub("%s+$", "") == "" then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Zendesk response missing final URL (fail-closed redirect check)",
        })
    end
    local safe_final, f_err = url_guard.validate_url(final_url, subdomain)
    if not safe_final then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Zendesk response redirected to disallowed URL: " .. tostring(f_err),
        })
    end
    local expected_origin = url_guard.origin_key(expected_url)
    local actual_origin = url_guard.origin_key(safe_final)
    if not expected_origin or not actual_origin or actual_origin ~= expected_origin then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Zendesk response redirected across origins",
        })
    end
    return nil
end

local function send_request(
    conn: any,
    method: string,
    path: string,
    params: { [string]: string? }?,
    body: any?,
    deadline: string?,
    expect: ShapeSpec?
): (any?, error?)
    local subdomain = type(conn) == "table" and type(conn.subdomain) == "string" and (conn.subdomain :: string) or ""
    local qs = query_string(params)
    local safe_url, u_err = url_guard.build_api_url(subdomain, path, qs ~= "" and qs or nil)
    if not safe_url then return nil, u_err end

    local auth_header, secrets, a_err = build_auth(conn)
    if not auth_header then return nil, a_err end

    local timeout = resolve_timeout(conn, deadline)
    if not timeout then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Zendesk request deadline elapsed", retryable = true })
    end

    local headers: { [string]: string } = {
        ["Authorization"] = auth_header :: string,
        ["Accept"] = "application/json",
        ["User-Agent"] = "kickside-zendesk-provider",
    }
    local opts: { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string } = {
        headers = headers,
        timeout = timeout,
        max_response_body = M.MAX_RESPONSE_BYTES,
    }
    if body ~= nil then
        local enc, enc_err = M.encode_json_body(body)
        if enc_err or not enc then
            return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode Zendesk request JSON" })
        end
        opts.body = enc
        headers["Content-Type"] = "application/json"
    end

    local reply, req_err = M._http.request(method, safe_url :: string, opts)
    if req_err then
        if errors.is(req_err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Zendesk request blocked by outbound security policy" })
        end
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            message = "Zendesk transport failed: " .. url_guard.redact(tostring(req_err), secrets),
        })
    end
    if not reply then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Zendesk returned no response" })
    end

    local status = tonumber(reply.status_code) or 0
    if status >= 300 and status < 400 then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Zendesk API redirects (HTTP " .. tostring(status) .. ") are not permitted",
        })
    end

    local final_err = verify_final_url(reply, safe_url :: string, subdomain)
    if final_err then
        return nil, final_err
    end

    local raw = type(reply.body) == "string" and (reply.body :: string) or ""

    -- Redact upstream 5xx bodies completely to avoid leaking infrastructure internals or credentials.
    if status >= 500 then
        return {
            success = false,
            status_code = status,
            error = "Zendesk API server error (HTTP " .. tostring(status) .. ")",
            details = "[REDACTED]",
        }, nil
    end

    local safe_raw = url_guard.redact(raw, secrets)
    local parsed: any = nil
    local decode_err: any = nil
    if raw:gsub("^%s+", ""):gsub("%s+$", "") ~= "" then
        local decoded, d_err = json.decode(raw)
        if d_err then
            decode_err = d_err
        else
            parsed = decoded
        end
    end

    if status >= 200 and status < 300 then
        local shape_fail: { [string]: any }?
        if decode_err then
            shape_fail = invalid_response(status, "Zendesk API returned malformed JSON (HTTP " .. tostring(status) .. ")")
        else
            shape_fail = validate_2xx_shape(status, raw, parsed, expect)
        end
        if shape_fail then
            -- A write answered with 2xx may be applied, so only reads are retryable.
            shape_fail.retryable = method == "GET"
            return shape_fail, nil
        end
        return { success = true, status_code = status, data = parsed }, nil
    end

    local err_msg = "Zendesk API error (HTTP " .. tostring(status) .. ")"
    if type(parsed) == "table" then
        local pt = parsed :: { [string]: any }
        local detail: any = pt.description or pt.message
        if detail == nil and type(pt.error) == "string" then
            detail = pt.error
        elseif detail == nil and type(pt.error) == "table" then
            local et = pt.error :: { [string]: any }
            detail = et.message or et.title
        end
        if type(detail) == "string" and detail ~= "" then
            err_msg = err_msg .. ": " .. url_guard.redact(detail, secrets)
        end
    elseif safe_raw ~= "" then
        err_msg = err_msg .. ": " .. safe_raw:sub(1, 240)
    end

    local result: { [string]: any } = {
        success = false,
        status_code = status,
        error = err_msg,
        details = safe_raw:sub(1, 400),
    }
    if status == 429 then
        result.retry_after_ms = parse_retry_after_ms(reply.headers) or 1000
    end
    return result, nil
end

local function clamp_page_size(v: any, default_size: number, max_size: number): string
    local n = tonumber(v)
    if not n or n ~= n or n >= math.huge then return tostring(default_size) end
    local i = math.floor(n)
    if i < 1 then i = 1 end
    if i > max_size then i = max_size end
    return tostring(i)
end

function M.get_me(conn: any, deadline: string?): (any?, error?)
    return send_request(conn, "GET", "/api/v2/users/me.json", nil, nil, deadline, {
        object_key = "user",
        object_fields = { "id", "email" },
    })
end

function M.list_tickets(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local params: { [string]: string? } = {
        ["page[size]"] = clamp_page_size(o.per_page or o.limit, 50, 100),
    }
    if type(o.cursor) == "string" and o.cursor ~= "" then
        params["page[after]"] = o.cursor
    end
    if type(o.sort) == "string" and o.sort ~= "" then
        params["sort"] = o.sort
    end
    return send_request(conn, "GET", "/api/v2/tickets.json", params, nil, deadline, { array_key = "tickets" })
end

-- Zendesk Incremental Ticket Export (cursor-based): true O(delta) sync with
-- start_time on initial poll, persistent after_cursor across polls, and native
-- status="deleted" tombstones.
function M.incremental_tickets(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local params: { [string]: string? } = {}
    if type(o.cursor) == "string" and o.cursor ~= "" then
        params["cursor"] = o.cursor
    else
        local st = tonumber(o.start_time)
        if not st or st ~= st or st < 0 or st >= math.huge then st = 0 end
        params["start_time"] = tostring(math.floor(st))
    end
    if o.per_page ~= nil or o.limit ~= nil then
        params["per_page"] = clamp_page_size(o.per_page or o.limit, 50, 1000)
    end
    return send_request(conn, "GET", "/api/v2/incremental/tickets/cursor.json", params, nil, deadline, { array_key = "tickets" })
end

function M.get_ticket(conn: any, ticket_id: any, deadline: string?): (any?, error?)
    local id, err = url_guard.validate_numeric_id(ticket_id, "ticket_id")
    if not id then return nil, err end
    return send_request(conn, "GET", "/api/v2/tickets/" .. (id :: string) .. ".json", nil, nil, deadline, {
        object_key = "ticket",
        object_fields = { "id" },
    })
end

function M.list_ticket_comments(conn: any, ticket_id: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local id, err = url_guard.validate_numeric_id(ticket_id, "ticket_id")
    if not id then return nil, err end
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local params: { [string]: string? } = {
        ["page[size]"] = clamp_page_size(o.per_page or o.limit, 50, 100),
    }
    if type(o.cursor) == "string" and o.cursor ~= "" then
        params["page[after]"] = o.cursor
    end
    if o.sort_order == "asc" then
        params["sort"] = "created_at"
    elseif o.sort_order == "desc" then
        params["sort"] = "-created_at"
    end
    return send_request(conn, "GET", "/api/v2/tickets/" .. (id :: string) .. "/comments.json", params, nil, deadline, { array_key = "comments" })
end

function M.search_tickets(conn: any, query: string, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local full_query = query
    if not full_query:lower():find("type:ticket", 1, true) then
        full_query = "type:ticket " .. full_query
    end
    local params: { [string]: string? } = {
        query = full_query,
        per_page = clamp_page_size(o.per_page or o.limit, 50, 100),
    }
    if o.page ~= nil then
        local p = math.floor(tonumber(o.page) or 1)
        if p >= 1 then params.page = tostring(p) end
    end
    if type(o.sort_by) == "string" and o.sort_by ~= "" then
        params.sort_by = o.sort_by
    end
    if o.sort_order == "asc" or o.sort_order == "desc" then
        params.sort_order = o.sort_order
    end
    return send_request(conn, "GET", "/api/v2/search.json", params, nil, deadline, { array_key = "results" })
end

function M.list_users(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local params: { [string]: string? } = {
        ["page[size]"] = clamp_page_size(o.per_page or o.limit, 50, 100),
    }
    if type(o.cursor) == "string" and o.cursor ~= "" then
        params["page[after]"] = o.cursor
    end
    if type(o.role) == "string" and o.role ~= "" then
        params["role"] = o.role
    end
    return send_request(conn, "GET", "/api/v2/users.json", params, nil, deadline, { array_key = "users" })
end

function M.list_organizations(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local params: { [string]: string? } = {
        ["page[size]"] = clamp_page_size(o.per_page or o.limit, 50, 100),
    }
    if type(o.cursor) == "string" and o.cursor ~= "" then
        params["page[after]"] = o.cursor
    end
    return send_request(conn, "GET", "/api/v2/organizations.json", params, nil, deadline, { array_key = "organizations" })
end

function M.list_groups(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local params: { [string]: string? } = {
        ["page[size]"] = clamp_page_size(o.per_page or o.limit, 50, 100),
    }
    if type(o.cursor) == "string" and o.cursor ~= "" then
        params["page[after]"] = o.cursor
    end
    return send_request(conn, "GET", "/api/v2/groups.json", params, nil, deadline, { array_key = "groups" })
end

function M.list_views(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local params: { [string]: string? } = {
        ["page[size]"] = clamp_page_size(o.per_page or o.limit, 50, 100),
    }
    if type(o.cursor) == "string" and o.cursor ~= "" then
        params["page[after]"] = o.cursor
    end
    return send_request(conn, "GET", "/api/v2/views.json", params, nil, deadline, { array_key = "views" })
end

local function url_decode(s: string): string
    return (s:gsub("%%(%x%x)", function(hex: string): string
        local n = tonumber(hex, 16)
        return n and string.char(n) or ""
    end))
end

-- Extracts Zendesk Help Center cursor-based pagination state from either
-- { meta = { has_more, after_cursor } } or { page = { has_more }, links = { next } }.
function M.extract_hc_cursor(data: any): (boolean, string?)
    if type(data) ~= "table" then return false, nil end
    local dt = data :: { [string]: any }
    local meta = type(dt.meta) == "table" and (dt.meta :: { [string]: any }) or nil
    local pg = type(dt.page) == "table" and (dt.page :: { [string]: any }) or nil
    local links = type(dt.links) == "table" and (dt.links :: { [string]: any }) or nil

    local has_more = (meta ~= nil and meta.has_more == true)
        or (pg ~= nil and pg.has_more == true)

    local after_cur: string? = nil
    if meta and type(meta.after_cursor) == "string" then
        local c = (meta.after_cursor :: string):gsub("^%s+", ""):gsub("%s+$", "")
        if c ~= "" then after_cur = c end
    end
    if not after_cur and links and type(links.next) == "string" then
        local next_url = (links.next :: string):gsub("^%s+", ""):gsub("%s+$", "")
        if next_url ~= "" then
            local raw_after = next_url:match("[?&]page%[after%]=([^&#]+)")
                or next_url:match("[?&]page%%5[Bb]after%%5[Dd]=([^&#]+)")
            if raw_after and raw_after ~= "" then
                local decoded = url_decode(raw_after):gsub("^%s+", ""):gsub("%s+$", "")
                if decoded ~= "" then
                    after_cur = decoded
                end
            end
        end
    end
    return has_more, after_cur
end

-- Lists Zendesk Help Center articles via /api/v2/help_center[/<locale>]/articles.json.
-- Defaults to Zendesk Cursor-Based Pagination (page[size] / page[after]), which
-- supports all locales without offset limits; accepts explicit offset page only
-- when requested by legacy callers.
function M.list_help_center_articles(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local locale, l_err = url_guard.validate_locale(o.locale)
    if l_err then return nil, l_err end
    local path = locale and ("/api/v2/help_center/" .. (locale :: string) .. "/articles.json") or "/api/v2/help_center/articles.json"
    local params: { [string]: string? } = {}
    if o.page ~= nil and (type(o.cursor) ~= "string" or o.cursor == "") then
        params.per_page = clamp_page_size(o.per_page or o.limit, 50, 100)
        local p = math.floor(tonumber(o.page) or 1)
        if p >= 1 then params.page = tostring(p) end
    else
        params["page[size]"] = clamp_page_size(o.per_page or o.limit, 50, 100)
        if type(o.cursor) == "string" and o.cursor ~= "" then
            params["page[after]"] = o.cursor
        end
    end
    if type(o.sort_by) == "string" and o.sort_by ~= "" then
        params.sort_by = o.sort_by
    end
    if o.sort_order == "asc" or o.sort_order == "desc" then
        params.sort_order = o.sort_order
    end
    return send_request(conn, "GET", path, params, nil, deadline, { array_key = "articles" })
end

function M.get_ticket_metrics(conn: any, ticket_id: any, deadline: string?): (any?, error?)
    local id, err = url_guard.validate_numeric_id(ticket_id, "ticket_id")
    if not id then return nil, err end
    return send_request(conn, "GET", "/api/v2/tickets/" .. (id :: string) .. "/metrics.json", nil, nil, deadline, {
        object_key = "ticket_metric",
        object_fields = { "id", "ticket_id" },
    })
end

function M.create_ticket(conn: any, ticket_payload: { [string]: any }, deadline: string?): (any?, error?)
    return send_request(conn, "POST", "/api/v2/tickets.json", nil, { ticket = ticket_payload }, deadline, {
        object_key = "ticket",
        object_fields = { "id" },
    })
end

function M.update_ticket(conn: any, ticket_id: any, ticket_payload: { [string]: any }, deadline: string?): (any?, error?)
    local id, err = url_guard.validate_numeric_id(ticket_id, "ticket_id")
    if not id then return nil, err end
    return send_request(conn, "PUT", "/api/v2/tickets/" .. (id :: string) .. ".json", nil, { ticket = ticket_payload }, deadline, {
        object_key = "ticket",
        object_fields = { "id" },
    })
end

return M
