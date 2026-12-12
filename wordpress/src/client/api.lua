-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local http_client = require("http_client")
local env = require("env")
local json = require("json")
local base64 = require("base64")
local types = require("types")

local M = {}
M._http = http_client

local USER_AGENT = "kickside-wordpress-provider"

local trim = require("text_trim").trim

local function encode_query(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

local function is_loopback(host: string): boolean
    return host == "localhost" or host == "127.0.0.1" or host == "[::1]" or host:sub(-10) == ".localhost"
end

-- Plain http to a loopback host exists only for local development and the live
-- tests. It is off unless the server operator sets
-- KICKSIDE_WORDPRESS_ALLOW_LOOPBACK_HTTP to "1" or "true"; nothing a user puts
-- in a connection can turn it on. Unit tests may set M.allow_loopback_http.
M.allow_loopback_http = nil

local function loopback_http_allowed(): boolean
    if M.allow_loopback_http ~= nil then return M.allow_loopback_http == true end
    local value = env.get("KICKSIDE_WORDPRESS_ALLOW_LOOPBACK_HTTP")
    return value == "1" or value == "true"
end

-- normalize_site_url turns the user-entered site address into the canonical
-- site root: lowercase scheme and host, no trailing slash, no pasted
-- /wp-json or /wp-json/wp/v2. A sub-path is kept for sites installed under
-- one. WordPress accepts application passwords only over HTTPS, so plain http
-- is refused, except for a loopback development host when the operator has
-- turned that on (see loopback_http_allowed).
function M.normalize_site_url(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, errors.new({ kind = errors.INVALID, message = "WordPress site_url is required" })
    end
    local value = trim(raw :: string)
    if value == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "WordPress site_url is required" })
    end

    local scheme, rest = value:match("^(%a[%w+.-]*)://(.*)$")
    if not scheme or not rest then
        return nil, errors.new({ kind = errors.INVALID, message = "WordPress site_url must be an absolute https URL, got " .. value })
    end
    scheme = (scheme :: string):lower()
    if scheme ~= "http" and scheme ~= "https" then
        return nil, errors.new({ kind = errors.INVALID, message = "WordPress site_url must use https, got " .. scheme })
    end
    if (rest :: string):find("[%s%?#@\\]") then
        return nil, errors.new({ kind = errors.INVALID, message = "WordPress site_url must not contain credentials, a query, a fragment, or whitespace" })
    end

    local authority, path = (rest :: string):match("^([^/]*)(.*)$")
    local host, port = (authority or ""):match("^([%w%.%-]+)(:?%d*)$")
    if not host or host:find("^[%.%-]") or host:find("[%.%-]$") or host:find("%.%.") then
        return nil, errors.new({ kind = errors.INVALID, message = "WordPress site_url has an invalid host: " .. tostring(authority) })
    end
    host = (host :: string):lower()
    if port ~= "" then
        local number = tonumber((port :: string):sub(2))
        if not number or number < 1 or number > 65535 then
            return nil, errors.new({ kind = errors.INVALID, message = "WordPress site_url has an invalid port: " .. tostring(authority) })
        end
    end
    if scheme == "http" and not (is_loopback(host :: string) and loopback_http_allowed()) then
        return nil, errors.new({ kind = errors.INVALID, message = "WordPress site_url must use https; application passwords are sent with every request" })
    end

    local site_path = ((path or ""):gsub("/+$", ""))
    local lowered = site_path:lower()
    if lowered:sub(-#types.API_PATH) == types.API_PATH then
        site_path = site_path:sub(1, #site_path - #types.API_PATH)
    elseif lowered:sub(-8) == "/wp-json" then
        site_path = site_path:sub(1, #site_path - 8)
    end
    site_path = (site_path:gsub("/+$", ""))
    if site_path:find("//", 1, true) then
        return nil, errors.new({ kind = errors.INVALID, message = "WordPress site_url has an invalid path: " .. site_path })
    end
    return scheme .. "://" .. (host :: string) .. (port :: string) .. site_path, nil
end

function M.api_base(conn: types.Conn): string
    return conn.site_url .. types.API_PATH
end

-- headers builds HTTP Basic authentication from the WordPress username and an
-- application password (Users -> Profile -> Application Passwords). WordPress
-- accepts the password with or without the spaces it displays.
function M.headers(conn: types.Conn): ({ [string]: string }?, error?)
    if conn.mode ~= types.MODE_CREDENTIAL then
        return nil, errors.new({ kind = errors.INVALID, message = "unsupported WordPress connection mode: " .. tostring(conn.mode) })
    end
    local username, password = conn.username, conn.application_password
    if type(username) ~= "string" or username == "" or type(password) ~= "string" or password == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "WordPress connection is missing its username or application password" })
    end
    return {
        ["Authorization"] = "Basic " .. (base64.encode((username :: string) .. ":" .. (password :: string)) :: string),
        ["Accept"] = "application/json",
        ["User-Agent"] = USER_AGENT,
    }, nil
end

function M.build_url(conn: types.Conn, path: string, query: { [string]: any }?): string
    local url = M.api_base(conn) .. path
    if not query then return url end
    local keys: { string } = {}
    for key, value in pairs(query :: { [string]: any }) do
        if value ~= nil then keys[#keys + 1] = tostring(key) end
    end
    if #keys == 0 then return url end
    table.sort(keys)
    local params: { string } = {}
    for _, key in ipairs(keys) do
        params[#params + 1] = key .. "=" .. encode_query(tostring((query :: { [string]: any })[key]))
    end
    return url .. "?" .. table.concat(params, "&")
end

-- header_value reads one response header case-insensitively; a repeated
-- header is joined with ", ".
local function header_value(headers: any, name: string): string?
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

local function header_integer(headers: any, name: string): integer?
    local value = header_value(headers, name)
    if value == nil then return nil end
    local number = tonumber(trim(value :: string))
    if number == nil or number < 0 or number ~= math.floor(number) then return nil end
    return math.floor(number) :: integer
end

-- WordPress answers a failed REST call with {code, message, data: {status}}.
local function error_message(body: string): string?
    local parsed: any = json.decode(body)
    if type(parsed) ~= "table" then return nil end
    local message = parsed.message
    if type(message) == "string" and message ~= "" then
        if type(parsed.code) == "string" and parsed.code ~= "" then return message .. " (" .. parsed.code .. ")" end
        return message
    end
    return nil
end

-- extract_error maps a failed response onto (message, status_code, error_kind).
function M.extract_error(response: any): (string, integer, string)
    local status_code = (response and tonumber(response.status_code) or 0) :: integer
    local body = response and response.body
    local detail = type(body) == "string" and body ~= "" and error_message(body :: string) or nil
    if status_code == 401 then
        return "unauthorized (check the WordPress username and application password)" .. (detail and (": " .. detail) or ""), status_code, types.ERROR_UNAUTHORIZED
    end
    if status_code == 403 then
        if not detail then
            return "forbidden by the site or its firewall (HTTP 403 without a WordPress error body)", status_code, types.ERROR_FORBIDDEN
        end
        return "forbidden (the WordPress user lacks permission for this action): " .. detail, status_code, types.ERROR_FORBIDDEN
    end
    if status_code == 404 then return "not found" .. (detail and (": " .. detail) or ""), status_code, types.ERROR_NOT_FOUND end
    if status_code == 429 then return "rate limited", status_code, types.ERROR_RATE_LIMITED end

    local kind = status_code >= 500 and types.ERROR_SERVER or types.ERROR_REQUEST_FAILED
    if detail then return detail, status_code, kind end
    return "WordPress request failed (HTTP " .. tostring(status_code) .. ")", status_code, kind
end

-- A WordPress answer is a Result (a failed answer carries WordPress's message,
-- HTTP status, error kind, error body and headers); a request that cannot be
-- authorized or sent is a typed error. A 2xx body that is not JSON is almost
-- always a firewall or caching page standing in front of the REST API.
function M.request_json(conn: types.Conn, method: string, path: string, query: { [string]: any }?, body: any?): (types.Result?, error?)
    local request_headers, header_err = M.headers(conn)
    if not request_headers then return nil, header_err end

    local options: any = { headers = request_headers }
    if body ~= nil then
        local encoded, encode_err = json.encode(body)
        if encode_err then return nil, encode_err end
        options.body = encoded
        request_headers["Content-Type"] = "application/json"
    end
    local response, err = M._http.request(method, M.build_url(conn, path, query), options)
    if err then return nil, errors.wrap(err, "WordPress " .. method .. " " .. path .. " request failed") end
    if not response then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "WordPress request returned no response" })
    end
    local status_code = tonumber(response.status_code) or 0
    if status_code >= 200 and status_code < 300 then
        local data: any = nil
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
    local message, code, kind = M.extract_error(response)
    local error_body: any = nil
    if type(response.body) == "string" and response.body ~= "" then
        local parsed = json.decode(response.body :: string)
        error_body = type(parsed) == "table" and parsed or nil
    end
    local retry_after = header_integer(response.headers, "Retry-After")
    return ({
        success = false,
        error = message,
        status_code = code,
        error_kind = kind,
        data = error_body,
        headers = response.headers,
        retry_after_ms = retry_after and retry_after * 1000 or (kind == types.ERROR_RATE_LIMITED and types.RATE_LIMIT_BACKOFF_MS or nil),
    } :: types.Result)
end

function M.get(conn: types.Conn, path: string, query: { [string]: any }?): (types.Result?, error?)
    return M.request_json(conn, "GET", path, query)
end

-- next_page reads WordPress pagination: X-WP-TotalPages names the last page,
-- so the next page exists while the current one is below it.
function M.next_page(headers: any, page: integer): string?
    local total_pages = header_integer(headers, "X-WP-TotalPages")
    if total_pages == nil or page >= (total_pages :: integer) then return nil end
    return tostring(page + 1)
end

function M.current_user(conn: types.Conn): (types.Result?, error?)
    return M.get(conn, "/users/me", { context = "edit", _fields = "id,name,slug,roles" })
end

function M.list_post_types(conn: types.Conn): (types.Result?, error?)
    return M.get(conn, "/types", nil)
end

return M
