local redaction = require("credential_redaction")
local http_client = require("http_client")
local json = require("json")
local time = require("time")
local types = require("types")

local M = {}
M._http = http_client
M._allow_loopback_http = false

M.DEFAULT_TIMEOUT_SECONDS = 30
M.MAX_RESPONSE_BYTES = 10 * 1024 * 1024

local USER_AGENT = "kickside-gitlab-provider"
local REDACTED = "[redacted]"

local trim = require("text_trim").trim

local function is_sensitive_header(key: any): boolean
    local name = tostring(key or ""):lower():gsub("[^a-z0-9]", "")
    if name == "" then return false end
    return name:find("token", 1, true) ~= nil
        or name:find("secret", 1, true) ~= nil
        or name:find("password", 1, true) ~= nil
        or name:find("apikey", 1, true) ~= nil
        or name:find("authorization", 1, true) ~= nil
        or name:find("credential", 1, true) ~= nil
        or name:find("cookie", 1, true) ~= nil
end

local function sanitize_headers(raw_headers: any, redact: any): any
    if type(raw_headers) ~= "table" then return raw_headers end
    local out: { [string]: any } = {}
    for key, value in pairs(raw_headers) do
        if is_sensitive_header(key) then
            out[key] = REDACTED
        else
            out[key] = redact.value(value)
        end
    end
    return out
end

local function resolve_timeout(conn: types.Conn): (string?, error?)
    local seconds = M.DEFAULT_TIMEOUT_SECONDS
    if type(conn.deadline) == "string" and conn.deadline ~= "" then
        local parsed, parse_err = time.parse(time.RFC3339, conn.deadline :: string)
        if parse_err or not parsed then
            return nil, errors.new({ kind = errors.INVALID, message = "Invalid caller deadline" })
        end
        seconds = math.min(seconds, math.floor(parsed:sub(time.now()):seconds()))
        if seconds < 1 then
            return nil, errors.new({ kind = errors.TIMEOUT, message = "GitLab request deadline elapsed" })
        end
    end
    return tostring(seconds) .. "s", nil
end

local function parse_ipv4(host: string): (integer?, integer?, integer?, integer?)
    local a, b, c, d = host:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
    if not a then return nil, nil, nil, nil end
    if (#a > 1 and a:sub(1, 1) == "0")
        or (#b > 1 and b:sub(1, 1) == "0")
        or (#c > 1 and c:sub(1, 1) == "0")
        or (#d > 1 and d:sub(1, 1) == "0") then
        return nil, nil, nil, nil
    end
    local n1, n2, n3, n4 = tonumber(a), tonumber(b), tonumber(c), tonumber(d)
    if not n1 or not n2 or not n3 or not n4 then return nil, nil, nil, nil end
    if n1 > 255 or n2 > 255 or n3 > 255 or n4 > 255 then return nil, nil, nil, nil end
    return math.floor(n1), math.floor(n2), math.floor(n3), math.floor(n4)
end

local function is_obfuscated_ip(host: string): boolean
    if host:match("^%d+$") or host:match("^0x[%da-f]+$") then return true end
    local all_num = true
    local last_part = ""
    for part in host:gmatch("[^%.]+") do
        last_part = part
        if not (part:match("^%d+$") or part:match("^0x[%da-f]+$")) then
            all_num = false
        end
    end
    if all_num then return true end
    if last_part:match("^%d+$") or last_part:match("^0x[%da-f]+$") then return true end
    return false
end

local function is_blocked_ipv4(a: integer, b: integer): boolean
    if a == 0 then return true end
    if a == 10 then return true end
    if a == 100 and b >= 64 and b <= 127 then return true end
    if a == 127 then return true end
    if a == 169 and b == 254 then return true end
    if a == 172 and b >= 16 and b <= 31 then return true end
    if a == 192 and b == 168 then return true end
    if a == 192 and b == 0 then return true end
    if a == 198 and (b == 18 or b == 19) then return true end
    if a >= 224 then return true end
    return false
end

local function is_private_or_local_host(host: string): boolean
    if host:sub(-1) == "." then return true end
    if host == "localhost"
        or host:sub(-10) == ".localhost"
        or host:sub(-6) == ".local"
        or host:sub(-9) == ".internal"
        or host:sub(-5) == ".arpa"
        or host == "metadata.google.internal"
        or host == "metadata.azure.internal"
        or host == "metadata.goog"
        or host == "instance-data" then
        return true
    end
    if not host:find(".", 1, true) then return true end
    local a, b, c, d = parse_ipv4(host)
    if a and b and c and d then
        return is_blocked_ipv4(a, b)
    end
    if is_obfuscated_ip(host) then return true end
    return false
end

local function canonical_origin(raw_url: any): string?
    if type(raw_url) ~= "string" or raw_url == "" then return nil end
    local scheme, authority = (raw_url :: string):match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://([^/%?#]+)")
    if not scheme or not authority then return nil end
    local s = (scheme :: string):lower()
    local a = (authority :: string):lower()
    if s == "https" and a:sub(-4) == ":443" then a = a:sub(1, -5)
    elseif s == "http" and a:sub(-3) == ":80" then a = a:sub(1, -4) end
    return s .. "://" .. a
end

local function has_traversal(path: string): boolean
    local lowered = path:lower()
    if lowered:find("%2e", 1, true) or lowered:find("%2f", 1, true) or lowered:find("%5c", 1, true) then
        return true
    end
    if path:find("//", 1, true) or path:find("\\", 1, true) then return true end
    for seg in path:gmatch("[^/]+") do
        if seg == "." or seg == ".." then return true end
    end
    return false
end

local function encode_query(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

-- normalize_base_url turns the user-entered instance URL into the canonical
-- web root: lowercase scheme and host, no trailing slash, no trailing /api/v4.
-- A sub-path is kept because self-managed instances can live under one.
-- Requires public HTTPS (rejecting cleartext http://, userinfo, queries,
-- fragments, private/loopback/metadata SSRF hosts, and path traversal).
function M.normalize_base_url(raw: any): (string?, error?)
    if raw == nil then return types.DEFAULT_BASE_URL, nil end
    if type(raw) ~= "string" then return nil, errors.new({ kind = errors.INVALID, message = "GitLab base_url must be a string" }) end
    local value = trim(raw :: string)
    if value == "" then return types.DEFAULT_BASE_URL, nil end
    if #value > 2048 then
        return nil, errors.new({ kind = errors.INVALID, message = "GitLab base_url is too long" })
    end

    local scheme, rest = value:match("^(%a[%w+.-]*)://(.*)$")
    if not scheme or not rest then
        return nil, errors.new({ kind = errors.INVALID, message = "GitLab base_url must be an absolute https URL, got " .. value })
    end
    scheme = (scheme :: string):lower()
    if scheme ~= "https" and not (M._allow_loopback_http == true and scheme == "http") then
        return nil, errors.new({ kind = errors.INVALID, message = "GitLab base_url must use https, got " .. scheme })
    end
    if (rest :: string):find("[%c%s%?#@\\]") then
        return nil, errors.new({ kind = errors.INVALID, message = "GitLab base_url must not contain credentials, a query, a fragment, or whitespace" })
    end

    local authority, path = (rest :: string):match("^([^/]*)(.*)$")
    if (authority or ""):find("[", 1, true) or (authority or ""):find("]", 1, true) then
        return nil, errors.new({ kind = errors.INVALID, message = "GitLab base_url has an invalid host: " .. tostring(authority) })
    end
    local host, port = (authority or ""):match("^([%w%.%-]+)(:?%d*)$")
    if not host or host:find("^[%.%-]") or host:find("[%.%-]$") or host:find("%.%.") or host:find(".-", 1, true) or host:find("-.", 1, true) then
        return nil, errors.new({ kind = errors.INVALID, message = "GitLab base_url has an invalid host: " .. tostring(authority) })
    end
    if port ~= "" then
        local number = tonumber((port :: string):sub(2))
        if not number or number < 1 or number > 65535 then
            return nil, errors.new({ kind = errors.INVALID, message = "GitLab base_url has an invalid port: " .. tostring(authority) })
        end
    end
    local lower_host = (host :: string):lower()
    local is_loopback = lower_host == "127.0.0.1" or lower_host == "localhost"
    if scheme == "http" then
        if not (M._allow_loopback_http == true and is_loopback) then
            return nil, errors.new({ kind = errors.INVALID, message = "GitLab base_url must use https" })
        end
    else
        if is_private_or_local_host(lower_host) and not (M._allow_loopback_http == true and is_loopback) then
            return nil, errors.new({ kind = errors.INVALID, message = "GitLab base_url cannot target private, loopback, or metadata hosts: " .. lower_host })
        end
    end

    local base_path = ((path or ""):gsub("/+$", ""))
    if base_path:lower():sub(-#types.API_PATH) == types.API_PATH then
        base_path = (base_path:sub(1, #base_path - #types.API_PATH):gsub("/+$", ""))
    end
    if has_traversal(base_path) then
        return nil, errors.new({ kind = errors.INVALID, message = "GitLab base_url has an invalid path: " .. base_path })
    end
    return scheme .. "://" .. lower_host .. (port :: string) .. base_path, nil
end

function M.api_base(conn: types.Conn): string
    return conn.base_url .. types.API_PATH
end

function M.headers(conn: types.Conn): ({ [string]: string }?, error?)
    if conn.mode ~= types.MODE_CREDENTIAL then
        return nil, errors.new({ kind = errors.INVALID, message = "unsupported GitLab connection mode: " .. tostring(conn.mode) })
    end
    local token = conn.token
    if type(token) ~= "string" or token == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "GitLab connection is missing token" })
    end
    return {
        ["PRIVATE-TOKEN"] = token :: string,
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
        params[#params + 1] = encode_query(key) .. "=" .. encode_query(tostring((query :: { [string]: any })[key]))
    end
    return url .. "?" .. table.concat(params, "&")
end

local function error_message(body: string): string?
    local parsed: any = json.decode(body)
    if type(parsed) ~= "table" then return nil end
    local message = parsed.message or parsed.error_description or parsed.error
    if type(message) == "string" and message ~= "" then return message end
    if type(message) == "table" then
        local encoded = json.encode(message)
        if type(encoded) == "string" then return encoded end
    end
    return nil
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

M._now = function(): integer
    return time.now():unix()
end

-- retry_after_ms reads how long GitLab asks the caller to wait: the
-- Retry-After seconds on a throttled request, otherwise the time until
-- RateLimit-Reset (Unix seconds) once RateLimit-Remaining is 0.
-- https://docs.gitlab.com/administration/settings/user_and_ip_rate_limits/#response-headers
function M.retry_after_ms(headers: any): integer?
    local retry_after = header_integer(headers, "Retry-After")
    if retry_after ~= nil then return (retry_after :: integer) * 1000 end
    if header_integer(headers, "RateLimit-Remaining") ~= 0 then return nil end
    local reset = header_integer(headers, "RateLimit-Reset")
    if reset == nil then return nil end
    local wait = (reset :: integer) - M._now()
    if wait < 0 then return 0 end
    return wait * 1000
end

-- extract_error maps a failed response onto (message, status_code, error_kind).
-- GitLab answers a throttled request with 429.
function M.extract_error(response: any): (string, integer, string)
    local status_code = (response and tonumber(response.status_code) or 0) :: integer
    if status_code == 401 then return "unauthorized (check the GitLab access token)", status_code, types.ERROR_UNAUTHORIZED end
    if status_code == 403 then
        return "forbidden (the token may lack the read_api scope or access to this resource)", status_code, types.ERROR_FORBIDDEN
    end
    if status_code == 404 then return "not found", status_code, types.ERROR_NOT_FOUND end
    if status_code == 429 then return "rate limited", status_code, types.ERROR_RATE_LIMITED end

    if status_code >= 500 then
        return "GitLab server error (HTTP " .. tostring(status_code) .. ")", status_code, types.ERROR_SERVER
    end
    local body = response and response.body
    if type(body) == "string" and body ~= "" then
        local message = error_message(body :: string)
        if message then return message, status_code, types.ERROR_REQUEST_FAILED end
    end
    return "GitLab request failed (HTTP " .. tostring(status_code) .. ")", status_code, types.ERROR_REQUEST_FAILED
end

-- A GitLab answer is a Result (a failed answer carries GitLab's message, HTTP
-- status, error kind, error body and headers); a request that cannot be
-- authorized or sent is a typed error.
function M.request_json(conn: types.Conn, method: string, path: string, query: { [string]: any }?, body: any?): (types.Result?, error?)
    local request_headers, header_err = M.headers(conn)
    if not request_headers then return nil, header_err end
    local request_timeout, timeout_err = resolve_timeout(conn)
    if not request_timeout then return nil, timeout_err end

    local options: any = {
        headers = request_headers,
        timeout = request_timeout,
        max_response_body = M.MAX_RESPONSE_BYTES,
    }
    if body ~= nil then
        local encoded, encode_err = json.encode(body)
        if encode_err then return nil, encode_err end
        options.body = encoded
        request_headers["Content-Type"] = "application/json"
    end
    local redact = redaction.new(conn.token)
    local target_url = M.build_url(conn, path, query)
    local response, err = M._http.request(method, target_url, options)
    if err then return nil, redact.wrap(err, "GitLab " .. method .. " " .. path .. " request failed") end
    if not response or type(response.status_code) ~= "number" then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "GitLab request returned no response" })
    end
    local safe_headers = sanitize_headers(response.headers, redact)
    local status_code = tonumber(response.status_code) or 0
    local final_url = (response :: any).url
    if type(final_url) == "string" and final_url ~= "" then
        local expected_origin = canonical_origin(target_url)
        local actual_origin = canonical_origin(final_url)
        if not expected_origin or actual_origin ~= expected_origin then
            return ({
                success = false,
                error = "GitLab API redirected to a different origin",
                status_code = status_code,
                error_kind = types.ERROR_REQUEST_FAILED,
                headers = safe_headers,
            } :: types.Result)
        end
    end
    if status_code >= 200 and status_code < 300 then
        local data: any = nil
        if response.body and response.body ~= "" then
            local parsed, decode_err = json.decode(response.body :: string)
            if decode_err then
                return ({
                    success = false,
                    error = "GitLab returned invalid JSON: " .. redact.text(decode_err),
                    status_code = status_code,
                    error_kind = types.ERROR_INVALID_RESPONSE,
                    headers = safe_headers,
                } :: types.Result)
            end
            data = parsed
        end
        return ({ success = true, data = data, status_code = status_code, headers = safe_headers } :: types.Result)
    end
    if status_code >= 300 and status_code < 400 then
        return ({
            success = false,
            error = "GitLab API redirects are not permitted (HTTP " .. tostring(status_code) .. ")",
            status_code = status_code,
            error_kind = types.ERROR_REQUEST_FAILED,
            headers = safe_headers,
        } :: types.Result)
    end
    local message, code, kind = M.extract_error(response)
    local error_body: any = nil
    if code < 500 and type(response.body) == "string" and response.body ~= "" then
        local parsed = json.decode(response.body :: string)
        if type(parsed) == "table" then error_body = parsed end
    end
    return ({
        success = false,
        error = redact.text(message),
        status_code = code,
        error_kind = kind,
        data = redact.value(error_body),
        headers = safe_headers,
        retry_after_ms = M.retry_after_ms(response.headers) or (kind == types.ERROR_RATE_LIMITED and types.RATE_LIMIT_BACKOFF_MS or nil),
    } :: types.Result)
end

function M.get(conn: types.Conn, path: string, query: { [string]: any }?): (types.Result?, error?)
    return M.request_json(conn, "GET", path, query)
end

local function link_next_page(link: string): string?
    for part in link:gmatch("[^,]+") do
        if part:find('rel="next"', 1, true) then
            local url = part:match("<([^>]*)>")
            local page = url and url:match("[?&]page=(%d+)")
            if page then return page end
        end
    end
    return nil
end

-- next_page reads the offset-pagination next page from the X-Next-Page
-- header, falling back to the Link header's rel="next" URL. An empty
-- X-Next-Page marks the last page.
function M.next_page(headers: any): string?
    local next_header = header_value(headers, "X-Next-Page")
    if next_header ~= nil then
        local page = trim(next_header :: string)
        if page == "" then return nil end
        return page
    end
    local link = header_value(headers, "Link")
    if link then return link_next_page(link :: string) end
    return nil
end

function M.current_user(conn: types.Conn): (types.Result?, error?)
    return M.get(conn, "/user", nil)
end

-- list_projects lists the projects the token's user is a member of, ordered
-- by path, in the simple representation.
function M.list_projects(conn: types.Conn, query: { [string]: any }): (types.Result?, error?)
    local params: { [string]: any } = {
        membership = true,
        simple = true,
        order_by = "path",
        sort = "asc",
    }
    for key, value in pairs(query) do params[key] = value end
    return M.get(conn, "/projects", params)
end

return M
