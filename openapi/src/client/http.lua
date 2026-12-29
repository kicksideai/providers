-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Bounded, redirect-safe, secret-redacting HTTPS executor for OpenAPI calls.

local http_client = require("http_client")
local json = require("json")
local base64 = require("base64")
local time = require("time")
local url_guard = require("url_guard")

local M = {}
M._http = http_client

M.MAX_RESPONSE_BYTES = 1024 * 1024
M.MAX_SPEC_BYTES = 2 * 1024 * 1024
M.MAX_REDIRECTS = 3
M.DEFAULT_TIMEOUT = "30s"

local FORBIDDEN_CUSTOM_HEADERS: { [string]: boolean } = {
    host = true,
    ["content-length"] = true,
    ["transfer-encoding"] = true,
    connection = true,
    cookie = true,
    authorization = true,
    ["proxy-authorization"] = true,
}

local function add_secret_variants(list: { string }, seen: { [string]: boolean }, value: string)
    local function push(v: any)
        if type(v) == "string" and #v >= 4 and not seen[v] then
            seen[v] = true
            list[#list + 1] = v
        end
    end
    push(value)
    push(url_guard.encode_component(value))
    local encoded, enc_err = json.encode(value)
    if not enc_err and type(encoded) == "string" and #encoded >= 2 then
        push(encoded:sub(2, -2))
    end
end

local function redact(text: string, secrets: { string }): string
    local out = text
    for _, s in ipairs(secrets) do
        if type(s) == "string" and #s >= 4 then
            local escaped = s:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
            out = out:gsub(escaped, "[REDACTED]")
        end
    end
    return out
end

local function collect_secrets(auth: { [string]: any }): { string }
    local list: { string } = {}
    local seen: { [string]: boolean } = {}
    if type(auth.secret) == "string" and auth.secret ~= "" then
        add_secret_variants(list, seen, auth.secret :: string)
        if auth.mode == "basic" and type(auth.username) == "string" then
            local enc = base64.encode((auth.username :: string) .. ":" .. (auth.secret :: string))
            if type(enc) == "string" and enc ~= "" then
                add_secret_variants(list, seen, enc)
            end
        end
    end
    table.sort(list, function(a: string, b: string): boolean return #a > #b end)
    return list
end

local function build_auth(auth: { [string]: any }, headers: { [string]: string }, query: { [string]: any }): error?
    local mode = tostring(auth.mode or "none")
    if mode == "none" then
        return nil
    elseif mode == "bearer" then
        if type(auth.secret) ~= "string" or auth.secret == "" or (auth.secret :: string):find("%c") then
            return errors.new({ kind = errors.INVALID, message = "Bearer connection is missing a valid token" })
        end
        headers["Authorization"] = "Bearer " .. (auth.secret :: string)
        return nil
    elseif mode == "api_key_header" then
        local name = tostring(auth.api_key_name or "")
        if name == "" or name:find("[%c%s:]") or FORBIDDEN_CUSTOM_HEADERS[name:lower()] then
            return errors.new({ kind = errors.INVALID, message = "Invalid api_key header name" })
        end
        if type(auth.secret) ~= "string" or auth.secret == "" or (auth.secret :: string):find("%c") then
            return errors.new({ kind = errors.INVALID, message = "API key header connection is missing a valid secret" })
        end
        headers[name] = auth.secret :: string
        return nil
    elseif mode == "api_key_query" then
        local name = tostring(auth.api_key_name or "")
        if name == "" or name:find("[%c%s=&?]") then
            return errors.new({ kind = errors.INVALID, message = "Invalid api_key query parameter name" })
        end
        if type(auth.secret) ~= "string" or auth.secret == "" or (auth.secret :: string):find("%c") then
            return errors.new({ kind = errors.INVALID, message = "API key query connection is missing a valid secret" })
        end
        query[name] = auth.secret :: string
        return nil
    elseif mode == "basic" then
        local user = tostring(auth.username or "")
        if user == "" or user:find("[:%c]") then
            return errors.new({ kind = errors.INVALID, message = "Basic auth connection is missing a valid username" })
        end
        if type(auth.secret) ~= "string" or auth.secret == "" or (auth.secret :: string):find("%c") then
            return errors.new({ kind = errors.INVALID, message = "Basic auth connection is missing a valid password" })
        end
        headers["Authorization"] = "Basic " .. (base64.encode(user .. ":" .. (auth.secret :: string)) :: string)
        return nil
    end
    return errors.new({ kind = errors.INVALID, message = "Unsupported OpenAPI auth_mode: " .. mode })
end

local function header_value(headers: any, target: string): string?
    if type(headers) ~= "table" then return nil end
    local want = target:lower()
    for k, v in pairs(headers :: { [string]: any }) do
        if type(k) == "string" and k:lower() == want then
            if type(v) == "table" then
                return type((v :: { any })[1]) == "string" and (v :: { any })[1] or nil
            end
            return type(v) == "string" and v or nil
        end
    end
    return nil
end

local function resolve_timeout(deadline: string?): string?
    if type(deadline) ~= "string" or deadline == "" then return M.DEFAULT_TIMEOUT end
    local parsed, err = time.parse(time.RFC3339, deadline)
    if err or not parsed then return M.DEFAULT_TIMEOUT end
    local rem = parsed:sub(time.now()):seconds()
    if rem <= 0 then return nil end
    return tostring(math.max(1, math.min(30, math.floor(rem)))) .. "s"
end

function M.merge_custom_headers(target: { [string]: string }, custom: any, owns_auth: boolean, auth_header_name: string?): error?
    if custom == nil then return nil end
    if type(custom) ~= "table" then
        return errors.new({ kind = errors.INVALID, message = "headers must be an object" })
    end
    local blocked_auth_header: string? = nil
    if type(auth_header_name) == "string" and auth_header_name ~= "" then
        blocked_auth_header = auth_header_name:lower()
    end
    for k, v in pairs(custom :: { [string]: any }) do
        if type(k) ~= "string" or k == "" or k:find("[%c%s:]") then
            return errors.new({ kind = errors.INVALID, message = "Invalid request header name" })
        end
        local lk = k:lower()
        if FORBIDDEN_CUSTOM_HEADERS[lk]
            or (owns_auth and lk == "authorization")
            or (blocked_auth_header ~= nil and lk == blocked_auth_header) then
            return errors.new({ kind = errors.INVALID, message = "Header override not permitted: " .. k })
        end
        local sv = tostring(v)
        if sv:find("%c") then
            return errors.new({ kind = errors.INVALID, message = "Header value contains control characters" })
        end
        target[k] = sv
    end
    return nil
end

function M.execute(params: {
    base: { origin: string, host: string, path: string, full: string },
    method: string,
    rel_path: string,
    query: { [string]: any }?,
    headers: any?,
    body: any?,
    auth: { [string]: any },
    deadline: string?,
    max_bytes: integer?,
}): (any?, error?)
    local auth = params.auth or { mode = "none" }
    local secrets = collect_secrets(auth)
    local req_headers: { [string]: string } = {
        ["Accept"] = "application/json, text/plain;q=0.9, */*;q=0.5",
        ["User-Agent"] = "kickside-openapi-provider",
    }
    local owns_auth = auth.mode ~= "none" and auth.mode ~= nil
    local auth_header_name: string? = nil
    if auth.mode == "api_key_header" and type(auth.api_key_name) == "string" and auth.api_key_name ~= "" then
        auth_header_name = auth.api_key_name :: string
    end
    local h_err = M.merge_custom_headers(req_headers, params.headers, owns_auth, auth_header_name)
    if h_err then return nil, h_err end

    local req_query: { [string]: any } = {}
    if type(params.query) == "table" then
        for k, v in pairs(params.query :: { [string]: any }) do req_query[k] = v end
    end
    local auth_err = build_auth(auth, req_headers, req_query)
    if auth_err then return nil, auth_err end

    local url, url_err = url_guard.build_request_url(params.base, params.rel_path, req_query)
    if not url then return nil, url_err end

    local timeout = resolve_timeout(params.deadline)
    if not timeout then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "OpenAPI request deadline elapsed", retryable = true })
    end

    local max_bytes: number = tonumber(params.max_bytes) or M.MAX_RESPONSE_BYTES
    local opts: { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string } = {
        headers = req_headers,
        timeout = timeout,
        max_response_body = max_bytes + 1,
    }
    if params.body ~= nil then
        local encoded, enc_err = json.encode(params.body)
        if enc_err then
            return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode JSON request body" })
        end
        opts.body = encoded
        if not req_headers["Content-Type"] and not req_headers["content-type"] then
            req_headers["Content-Type"] = "application/json"
        end
    end

    local current_url = url :: string
    local method = params.method:upper()
    local response: any = nil

    for hop = 0, M.MAX_REDIRECTS do
        local reply, req_err = M._http.request(method, current_url, opts)
        if req_err then
            if errors.is(req_err, errors.PERMISSION_DENIED) then
                return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "OpenAPI request blocked by outbound security policy" })
            end
            return nil, errors.new({ kind = errors.UNAVAILABLE, message = "OpenAPI transport failed: " .. redact(tostring(req_err), secrets) })
        end
        if not reply then
            return nil, errors.new({ kind = errors.UNAVAILABLE, message = "OpenAPI request returned no response" })
        end
        local final_url = reply.url
        if type(final_url) ~= "string" or final_url == "" then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "OpenAPI response omitted final URL; refusing unverified redirect target" })
        end
        local parsed_final, final_err = url_guard.parse_https_url(final_url, true)
        if not parsed_final or parsed_final.origin ~= params.base.origin then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "OpenAPI request redirected to an untrusted origin" })
        end
        response = reply
        local code = tonumber(reply.status_code) or 0
        if code == 301 or code == 302 or code == 303 or code == 307 or code == 308 then
            if hop >= M.MAX_REDIRECTS then
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "OpenAPI request exceeded maximum redirects" })
            end
            local loc = header_value(reply.headers, "Location")
            local next_url, redir_err = url_guard.validate_redirect(params.base.origin, current_url, loc or "")
            if not next_url then return nil, redir_err end
            current_url = next_url
            if code == 303 and method ~= "GET" and method ~= "HEAD" then
                method = "GET"
                opts.body = nil
            end
        else
            break
        end
    end

    local status_code = tonumber(response.status_code) or 0
    if status_code >= 500 then
        return {
            success = false,
            status_code = status_code,
            error = "Upstream API returned server error (HTTP " .. tostring(status_code) .. ")",
        }, nil
    end
    local raw_body = type(response.body) == "string" and (response.body :: string) or ""
    local truncated = false
    if #raw_body > max_bytes then
        raw_body = raw_body:sub(1, max_bytes)
        truncated = true
    end
    local safe_body = redact(raw_body, secrets)
    local content_type = header_value(response.headers, "Content-Type") or ""
    local parsed_data: any = nil
    if not truncated and safe_body ~= "" and content_type:lower():find("json", 1, true) then
        local decoded, dec_err = json.decode(safe_body)
        if not dec_err then parsed_data = decoded end
    end

    return {
        success = status_code >= 200 and status_code < 300,
        status_code = status_code,
        content_type = content_type ~= "" and content_type or nil,
        data = parsed_data,
        body = parsed_data == nil and safe_body or nil,
        truncated = truncated or nil,
    }, nil
end

local function parse_query_string(raw: string?): { [string]: any }?
    if type(raw) ~= "string" or raw == "" then return nil end
    local out: { [string]: any } = {}
    for pair in (raw :: string):gmatch("[^&]+") do
        local k, v = pair:match("^([^=]+)=(.*)$")
        if k then
            out[k] = v
        elseif pair ~= "" then
            out[pair] = ""
        end
    end
    return out
end

function M.fetch_spec(spec_url: string, auth: { [string]: any }, deadline: string?, pinned_origin: string?): (string?, error?)
    local parsed, err = url_guard.parse_https_url(spec_url, true)
    if not parsed then return nil, err end
    -- Never forward API credentials to a spec_url on a different origin (or when
    -- pinned_origin is omitted). Only same-origin spec fetches receive conn.auth.
    local effective_auth: { [string]: any } = { mode = "none" }
    if type(pinned_origin) == "string" and pinned_origin ~= "" and parsed.origin == pinned_origin then
        effective_auth = auth or { mode = "none" }
    end
    local res, req_err = M.execute({
        base = { origin = parsed.origin, host = parsed.host, path = "", full = parsed.origin },
        method = "GET",
        rel_path = parsed.path == "" and "/" or parsed.path,
        query = parse_query_string(parsed.query),
        auth = effective_auth,
        deadline = deadline,
        max_bytes = M.MAX_SPEC_BYTES,
    })
    if not res then return nil, req_err end
    if not res.success then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Failed to fetch OpenAPI spec (HTTP " .. tostring(res.status_code) .. ")" })
    end
    if res.truncated then
        return nil, errors.new({ kind = errors.INVALID, message = "OpenAPI spec exceeds maximum allowed size (2 MiB)" })
    end
    if res.data ~= nil then
        local enc, enc_err = json.encode(res.data)
        if enc_err then return nil, errors.new({ kind = errors.INVALID, message = "Failed to re-encode OpenAPI spec JSON" }) end
        return enc, nil
    end
    return tostring(res.body or ""), nil
end

return M
