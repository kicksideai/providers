-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local http_client = require("http_client")
local time = require("time")
local json = require("json")
local base64 = require("base64")
local capacity_http = require("capacity_http")
local ctx = require("ctx")
local output = require("output")
local types = require("types")
local writable = require("writable")

local M = {}
M._http = http_client
M._capacity = capacity_http.new()

local USER_AGENT = "kickside-wordpress-provider"

local trim = require("text_trim").trim

local function encode_query(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

local function invalid_url(): error
    return errors.new({ kind = errors.INVALID, message = "WordPress site_url must be an HTTPS site root without credentials, query, fragment or traversal" })
end

function M.normalize_site_url(raw: unknown): (string?, error?)
    if type(raw) ~= "string" or #raw > 2048 then return nil, invalid_url() end
    local value = trim(raw)
    local scheme, rest = value:match("^(%a+)://(.+)$")
    if scheme == nil or scheme:lower() ~= "https" or rest:find("[%c%s%?#@\\%%]") then
        return nil, invalid_url()
    end

    local authority, path = rest:match("^([^/]+)(.*)$")
    if authority == nil then return nil, invalid_url() end
    local host, port = authority:match("^([%w%.%-]+):(%d+)$")
    host = (host or authority):lower()
    if not host:match("^[a-z0-9][a-z0-9.%-]*$") or host:find("..", 1, true)
        or host:match("[.%-]$") or host:find(".-", 1, true) or host:find("-.", 1, true) then
        return nil, invalid_url()
    end
    local port_number = port and tonumber(port) or 443
    if port_number < 1 or port_number > 65535 then return nil, invalid_url() end

    if path:find("//", 1, true) or path:find("[^/a-zA-Z0-9_~%.%-]") then return nil, invalid_url() end
    for segment in path:gmatch("[^/]+") do
        if segment == "." or segment == ".." then return nil, invalid_url() end
    end
    path = path:gsub("/$", "")
    local lowered = path:lower()
    if lowered:sub(-#types.API_PATH) == types.API_PATH then
        path = path:sub(1, #path - #types.API_PATH)
    elseif lowered:sub(-#types.WC_API_PATH) == types.WC_API_PATH then
        path = path:sub(1, #path - #types.WC_API_PATH)
    elseif lowered:sub(-8) == "/wp-json" then
        path = path:sub(1, #path - 8)
    end
    return "https://" .. host .. (port_number == 443 and "" or ":" .. tostring(port_number)) .. path, nil
end

function M.link(conn: types.Conn, value: unknown): string?
    if type(value) ~= "string" or #value > 2048 or value:find("[%c%s@\\]") then return nil end
    if output.url_contains_secret(conn, value) then return nil end
    if value == conn.site_url then return value end
    local prefix = conn.site_url .. "/"
    if value:sub(1, #prefix) ~= prefix then return nil end
    local path = (value:sub(#prefix + 1):match("^[^?#]*") or ""):lower()
    if path:find("%2e", 1, true) or path:find("%2f", 1, true) or path:find("%5c", 1, true) then return nil end
    for segment in path:gmatch("[^/]+") do
        if segment == "." or segment == ".." then return nil end
    end
    return value
end

function M.api_base(conn: types.Conn): string
    return conn.site_url .. types.API_PATH
end

function M.wc_api_base(conn: types.Conn): string
    return conn.site_url .. types.WC_API_PATH
end

-- headers builds HTTP Basic authentication. WordPress wp/v2 calls always use
-- the WordPress username and application password. WooCommerce wc/v3 calls
-- (use_wc_auth = true) prefer optional scoped consumer key/secret when both are
-- configured, falling back to the shared WordPress application password.
function M.headers(conn: types.Conn, use_wc_auth: boolean?): ({ [string]: string }?, error?)
    if conn.mode ~= types.MODE_CREDENTIAL then
        return nil, errors.new({ kind = errors.INVALID, message = "unsupported WordPress connection mode: " .. tostring(conn.mode) })
    end
    local username: unknown = conn.username
    local password: unknown = conn.application_password
    if use_wc_auth == true
        and type(conn.wc_consumer_key) == "string" and conn.wc_consumer_key ~= ""
        and type(conn.wc_consumer_secret) == "string" and conn.wc_consumer_secret ~= "" then
        username = conn.wc_consumer_key
        password = conn.wc_consumer_secret
    end
    if type(username) ~= "string" or username == "" or (username :: string):find("[:%c]")
        or type(password) ~= "string" or password == "" or (password :: string):find("%c") then
        return nil, errors.new({ kind = errors.INVALID, message = "WordPress connection has an invalid username or application password" })
    end
    return {
        ["Authorization"] = "Basic " .. (base64.encode((username :: string) .. ":" .. (password :: string)) :: string),
        ["Accept"] = "application/json",
        ["User-Agent"] = USER_AGENT,
    }, nil
end

local function append_query(base_url: string, path: string, query: types.Query?): string
    local url = base_url .. path
    if not query then return url end
    local keys: { string } = {}
    for key, value in pairs(query :: types.Query) do
        if value ~= nil then keys[#keys + 1] = tostring(key) end
    end
    if #keys == 0 then return url end
    table.sort(keys)
    local params: { string } = {}
    for _, key in ipairs(keys) do
        params[#params + 1] = key .. "=" .. encode_query(tostring((query :: types.Query)[key]))
    end
    return url .. "?" .. table.concat(params, "&")
end

function M.build_url(conn: types.Conn, path: string, query: types.Query?): string
    return append_query(M.api_base(conn), path, query)
end

function M.build_wc_url(conn: types.Conn, path: string, query: types.Query?): string
    return append_query(M.wc_api_base(conn), path, query)
end

-- header_value reads one response header case-insensitively; a repeated
-- header is joined with ", ".
local function header_value(headers: types.Headers?, name: string): string?
    if type(headers) ~= "table" then return nil end
    local wanted = name:lower()
    for key, value in pairs(headers) do
        if type(key) == "string" and key:lower() == wanted then
            if type(value) == "table" then return table.concat(value :: { string }, ", ") end
            if type(value) == "string" then return value :: string end
            return nil
        end
    end
    return nil
end

M.header_value = header_value

local function header_integer(headers: types.Headers?, name: string): integer?
    local value = header_value(headers, name)
    if value == nil then return nil end
    local number = tonumber(trim(value :: string))
    if number == nil or number < 0 or number ~= math.floor(number) then return nil end
    return math.floor(number) :: integer
end

M.header_integer = header_integer

local function budget(deadline: string?): number?
    if deadline == nil then return 10000 end
    if type(deadline) ~= "string" then return nil end
    local ending = time.parse(time.RFC3339, deadline)
    if not ending then return nil end
    return math.floor((ending:unix_nano() - time.now():unix_nano()) / 1000000)
end

local function timeout(deadline: string?): string?
    local explicit, ambient = budget(deadline), budget(ctx.get("deadline"))
    if not explicit or not ambient then return nil end
    local millis = math.min(10000, explicit, ambient)
    if millis < 1 then return nil end
    return tostring(millis) .. "ms"
end

local HTTP_ERRORS = {
    [401] = {kind = errors.PERMISSION_DENIED, tag = types.ERROR_UNAUTHORIZED, message = "WordPress rejected the application password"},
    [403] = {kind = errors.PERMISSION_DENIED, tag = types.ERROR_FORBIDDEN, message = "WordPress or its firewall denied the requested action"},
    [404] = {kind = errors.NOT_FOUND, tag = types.ERROR_NOT_FOUND, message = "WordPress resource was not found"},
    [408] = {kind = errors.UNAVAILABLE},
    [409] = {kind = errors.CONFLICT},
    [429] = {kind = errors.RATE_LIMITED, tag = types.ERROR_RATE_LIMITED, message = "WordPress rate limited the request"},
}

local AUTH_ERROR_CODES: {[string]: boolean} = {
    rest_not_logged_in = true,
    invalid_username = true,
    incorrect_password = true,
    application_passwords_disabled = true,
}

function M.extract_error(response: types.HttpResponse?): (string, integer, string)
    local status = math.tointeger(tonumber(response and response.status_code)) or 0
    local info = HTTP_ERRORS[status] or {}
    return info.message or ("WordPress request failed (HTTP " .. tostring(status) .. ")"), status,
        info.tag or (status >= 500 and types.ERROR_SERVER or types.ERROR_REQUEST_FAILED)
end

local function retry_after(response: types.HttpResponse): integer
    return capacity_http.retry_after({
        headers = {["Retry-After"] = M.header_value(response.headers, "Retry-After")},
    }, types.RATE_LIMIT_BACKOFF_MS)
end

local function send(conn: types.Conn, method: string, url: string, body: unknown?, deadline: string?, upload: types.Upload?, use_wc_auth: boolean?): (types.Result?, error?)
    local request_timeout = timeout(deadline)
    if not request_timeout then
        return nil, errors.new({kind = errors.UNAVAILABLE, message = "WordPress request deadline elapsed", retryable = true,
            details = {code = "wordpress_deadline_elapsed"}})
    end
    if output.url_contains_secret(conn, url) then
        return nil, errors.new({kind = errors.INVALID, message = "WordPress request URL contains credential material"})
    end
    local request_headers, header_err = M.headers(conn, use_wc_auth)
    if not request_headers then return nil, header_err end

    local options: types.RequestOptions = { headers = request_headers, timeout = request_timeout, max_response_body = 4 * 1024 * 1024 }
    if upload ~= nil then
        options.body = upload.bytes
        request_headers["Content-Type"] = upload.mime
        request_headers["Content-Disposition"] = 'attachment; filename="' .. upload.filename .. '"'
    elseif body ~= nil then
        local encoded, encode_err = json.encode(body)
        if encode_err or output.contains_secret(conn, encoded) then
            return nil, errors.new({kind = errors.INVALID, message = "Invalid WordPress request body"})
        end
        options.body = encoded
        request_headers["Content-Type"] = "application/json"
    end
    local reply, err = M._http.request(method, url, options)
    local response = reply :: types.HttpResponse?
    if err then
        return nil, output.redactor(conn).wrap(err, "WordPress transport failed")
    end
    if not response then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "WordPress request returned no response" })
    end
    local status_code = tonumber(response.status_code) or 0
    if status_code >= 200 and status_code < 300 then
        local data: unknown = nil
        if response.body and response.body ~= "" then
            local parsed, decode_err = json.decode(response.body :: string)
            if decode_err then
                return ({
                    success = false,
                    error = "WordPress returned a non-JSON answer (HTTP " .. tostring(status_code) .. "); a firewall, cache or login page may be answering instead of the REST API",
                    status_code = status_code,
                    error_kind = types.ERROR_INVALID_RESPONSE,
                    headers = response.headers,
                } :: types.Result)
            end
            data = parsed
        end
        return ({ success = true, data = data, status_code = status_code, headers = response.headers } :: types.Result)
    end
    local message, status, kind = M.extract_error(response)
    local parsed = type(response.body) == "string" and json.decode(response.body) or nil
    local upstream_code = type(parsed) == "table" and type(parsed.code) == "string" and parsed.code or nil
    local known_code = upstream_code == "rest_post_invalid_page_number" or upstream_code == "rest_invalid_param"
        or upstream_code == "rest_trash_not_supported" or upstream_code == "rest_already_trashed"
        or upstream_code == "rest_no_route"
        or upstream_code == "woocommerce_rest_cannot_view" or upstream_code == "woocommerce_rest_cannot_create"
        or upstream_code == "woocommerce_rest_cannot_edit" or upstream_code == "woocommerce_rest_invalid_id"
        or upstream_code == "woocommerce_rest_product_invalid_id" or upstream_code == "woocommerce_rest_shop_order_invalid_id"
        or upstream_code == "woocommerce_rest_coupon_code_already_exists"
        or (status == 401 and upstream_code ~= nil and AUTH_ERROR_CODES[upstream_code])
    return ({
        success = false,
        error = message,
        status_code = status,
        error_kind = kind,
        upstream_code = known_code and upstream_code or nil,
        retry_after_ms = status == 429 and retry_after(response) or nil,
    } :: types.Result)
end

function M.response_error(response: types.Result): error
    local status = response.status_code or 0
    local message = response.error or "WordPress returned an invalid response"
    local info = HTTP_ERRORS[status]
    local kind = info and info.kind or ((status >= 500 or status < 300) and errors.UNAVAILABLE or errors.INVALID)
    if kind == errors.RATE_LIMITED then
        return capacity_http.rate_limit(message, response.retry_after_ms or types.RATE_LIMIT_BACKOFF_MS)
    end
    if response.upstream_code == "rest_already_trashed" or response.upstream_code == "woocommerce_rest_coupon_code_already_exists" then
        kind = errors.CONFLICT
    end
    if response.upstream_code == "rest_trash_not_supported" then
        kind, message = errors.INVALID, "Trash is disabled for this WordPress resource"
    end
    return errors.new({kind = kind, message = message, retryable = kind == errors.UNAVAILABLE,
        details = {status_code = status, provider_code = response.upstream_code}})
end

local FAILURE_CODES = {
    [errors.RATE_LIMITED] = {"rate_limited", "capacity"},
    [errors.PERMISSION_DENIED] = {"permission_denied", "connection"},
    [errors.NOT_FOUND] = {"not_found", "item"},
    [errors.INVALID] = {"invalid_request", "item"},
    [errors.CONFLICT] = {"conflict", "item"},
    [errors.UNAVAILABLE] = {"provider_unavailable", "provider"},
}

function M.failure(response: types.Result?, err: error?): types.WriteResult
    local cause = err or (response and M.response_error(response))
        or errors.new({kind = errors.UNAVAILABLE, message = "WordPress did not respond"})
    local details = cause:details() or {}
    local mapping = FAILURE_CODES[cause:kind()] or {"provider_error", "provider"}
    local code = details.status_code == 401 and "auth_expired" or mapping[1]
    local failure = writable.fail(cause:message(), code, cause:retryable(), mapping[2], details)
    failure.retry_after_ms = details.retry_after_ms
    failure.error.retry_after_ms = details.retry_after_ms
    failure.error.provider_code = details.provider_code
    return failure
end

local function authorized_send(conn: types.Conn, method: string, url: string, body: unknown?, deadline: string?, upload: types.Upload?, use_wc_auth: boolean?): (types.Result?, error?)
    return M._capacity.invoke(conn.component_id, function()
        return send(conn, method, url, body, deadline, upload, use_wc_auth)
    end)
end

function M.request_json(conn: types.Conn, method: string, path: string, query: types.Query?, body: unknown?, deadline: string?): (types.Result?, error?)
    return authorized_send(conn, method, M.build_url(conn, path, query), body, deadline)
end

function M.request_wc_json(conn: types.Conn, method: string, path: string, query: types.Query?, body: unknown?, deadline: string?): (types.Result?, error?)
    return authorized_send(conn, method, M.build_wc_url(conn, path, query), body, deadline, nil, true)
end

function M.discover_namespaces(conn: types.Conn, deadline: string?): ({string}?, error?)
    local url = append_query(conn.site_url, "/wp-json/", { _fields = "namespaces" })
    local response, err = authorized_send(conn, "GET", url, nil, deadline)
    if not response or err then return nil, err end
    if not response.success then
        local status = response.status_code
        if status == 401 or status == 403 or status == 404 then return {}, nil end
        return nil, M.response_error(response)
    end
    if type(response.data) ~= "table" then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "WordPress returned an invalid REST index response" })
    end
    local raw = (response.data :: { [string]: unknown }).namespaces
    if raw == nil then return {}, nil end
    if type(raw) ~= "table" then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "WordPress returned an invalid namespaces list" })
    end
    local namespaces: {string} = {}
    for _, ns in ipairs(raw :: { unknown }) do
        if type(ns) == "string" and #ns <= 100 then
            namespaces[#namespaces + 1] = ns :: string
        end
    end
    return namespaces, nil
end

function M.site_health(conn: types.Conn, deadline: string?): (types.Result?, error?)
    return authorized_send(conn, "GET", conn.site_url .. "/wp-json/wp-site-health/v1/tests/background-updates", nil, deadline)
end

function M.upload(conn: types.Conn, upload: types.Upload, deadline: string?): (types.Result?, error?)
    return authorized_send(conn, "POST", M.build_url(conn, "/media", {_fields = "id,title,status,link,source_url,modified_gmt"}), nil, deadline, upload)
end

function M.download(url: unknown, max_bytes: integer, deadline: string?): (types.Download?, error?)
    if type(url) ~= "string" or #url > 2048 or url:find("[%c%s@\\?#]") then
        return nil, errors.new({kind = errors.INVALID, message = "WordPress media URL must be a public HTTPS file URL"})
    end
    local origin = url:match("^(https://[^/]+)/.+$")
    if not origin or not M.normalize_site_url(origin) then
        return nil, errors.new({kind = errors.INVALID, message = "WordPress media URL must be a public HTTPS file URL"})
    end
    local request_timeout = timeout(deadline)
    if not request_timeout then return nil, errors.new({kind = errors.UNAVAILABLE, message = "WordPress download deadline elapsed"}) end
    local reply, failure = M._http.request("GET", url, {headers = {}, timeout = request_timeout, max_response_body = max_bytes})
    local response = reply :: types.HttpResponse?
    local message = "Could not download WordPress media from the specified URL"
    if failure and errors.is(failure, errors.PERMISSION_DENIED) then
        return nil, errors.new({kind = errors.PERMISSION_DENIED, message = "WordPress media URL denied by outbound policy"})
    end
    if response and response.status_code ~= 200 then
        return nil, M.response_error({success = false, status_code = response.status_code, error = message,
            retry_after_ms = response.status_code == 429 and retry_after(response) or nil})
    end
    if failure or not response or type(response.body) ~= "string" then
        return nil, errors.new({kind = errors.UNAVAILABLE, message = message})
    end
    local mime = header_value(response.headers, "Content-Type")
    local clean_mime = type(mime) == "string" and (mime :: string):match("^%s*([^;%s]+)") or nil
    return {content = response.body, content_type = clean_mime and (clean_mime :: string):lower() or nil}
end

function M.get(conn: types.Conn, path: string, query: types.Query?): (types.Result?, error?)
    return M.request_json(conn, "GET", path, query)
end

-- next_page reads WordPress pagination: X-WP-TotalPages names the last page,
-- so the next page exists while the current one is below it.
function M.next_page(headers: types.Headers?, page: integer): string?
    local total_pages = header_integer(headers, "X-WP-TotalPages")
    if total_pages == nil or page >= (total_pages :: integer) then return nil end
    return tostring(page + 1)
end

function M.current_user(conn: types.Conn, deadline: string?): (types.Result?, error?)
    return M.request_json(conn, "GET", "/users/me", {context = "view", _fields = "id,name,slug"}, nil, deadline)
end

function M.list_post_types(conn: types.Conn): (types.Result?, error?)
    return M.get(conn, "/types", nil)
end

return M
