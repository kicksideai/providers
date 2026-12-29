local redaction = require("credential_redaction")
local native_http = require("http_client")
local json = require("json")
local protocol = require("protocol")
local M = {}
local http: any = native_http

M.REQUEST_TIMEOUT = "30s"
M.CLOSE_TIMEOUT = "10s"
M.MAX_RESPONSE_BODY = 10 * 1024 * 1024
M.MAX_CLOSE_RESPONSE_BODY = 65536

function M._set_http_client_for_test(value: any) http = value or native_http end
local trim = require("text_trim").trim

local function parse_ipv4(host: string): (integer?, integer?, integer?, integer?)
    local a, b, c, d = host:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
    if not a or not b or not c or not d then return nil, nil, nil, nil end
    for _, seg in ipairs({ a, b, c, d }) do
        if #seg > 1 and seg:sub(1, 1) == "0" then return nil, nil, nil, nil end
    end
    local n1, n2, n3, n4 = tonumber(a), tonumber(b), tonumber(c), tonumber(d)
    if not n1 or not n2 or not n3 or not n4 then return nil, nil, nil, nil end
    if n1 > 255 or n2 > 255 or n3 > 255 or n4 > 255 then return nil, nil, nil, nil end
    return math.floor(n1), math.floor(n2), math.floor(n3), math.floor(n4)
end

local function is_obfuscated_ip(host: string): boolean
    if host:match("^%d+$") or host:match("^0x[%da-f]+$") then return true end
    local all_num = true
    for part in host:gmatch("[^%.]+") do
        if not (part:match("^%d+$") or part:match("^0x[%da-f]+$")) then
            all_num = false
            break
        end
    end
    return all_num
end

local function is_blocked_non_loopback_ipv4(a: integer, b: integer): boolean
    if a == 0 then return true end
    if a == 10 then return true end
    if a == 100 and b >= 64 and b <= 127 then return true end
    if a == 169 and b == 254 then return true end
    if a == 172 and b >= 16 and b <= 31 then return true end
    if a == 192 and b == 168 then return true end
    if a == 192 and b == 0 then return true end
    if a == 198 and (b == 18 or b == 19) then return true end
    if a >= 224 then return true end
    return false
end

local function parse_url_origin(url: any): (string?, string?, string?)
    if type(url) ~= "string" or url == "" or #url > 2048 or url:find("[%c%s#@\\]") then
        return nil, nil, nil
    end
    local scheme, authority = url:match("^([Hh][Tt][Tt][Pp][Ss]?)://([^/?]+)")
    if not scheme or not authority or authority == "" then return nil, nil, nil end
    if authority:sub(1, 1) == "[" then return nil, nil, nil end
    local raw_host, port_str = authority:match("^([^:]+):(%d+)$")
    local host: string
    if port_str then
        local port = tonumber(port_str)
        if not port or port < 1 or port > 65535 then return nil, nil, nil end
        host = (raw_host :: string):lower()
    elseif authority:find(":", 1, true) then
        return nil, nil, nil
    else
        host = authority:lower()
    end
    if host == "" or #host > 253 or not host:match("^[a-z0-9][a-z0-9%.%-]*$") or host:find("..", 1, true) or host:match("[%.%-]$") then
        return nil, nil, nil
    end
    local lower_scheme = scheme:lower()
    local port_suffix = ""
    if port_str then
        local port = tonumber(port_str)
        if not ((lower_scheme == "https" and port == 443) or (lower_scheme == "http" and port == 80)) then
            port_suffix = ":" .. tostring(math.floor(port :: number))
        end
    end
    return lower_scheme .. "://" .. host .. port_suffix, lower_scheme, host
end

local function is_allowed_endpoint_url(url: string): boolean
    local origin, scheme, host = parse_url_origin(url)
    if not origin or not scheme or not host then return false end
    if host == "metadata.google.internal"
        or host == "metadata.azure.internal"
        or host == "metadata.goog"
        or host == "instance-data"
        or host:sub(-9) == ".internal"
        or host:sub(-6) == ".local"
        or host:sub(-5) == ".arpa" then
        return false
    end
    local a, b, c, d = parse_ipv4(host)
    if a and b and c and d then
        if a ~= 127 and is_blocked_non_loopback_ipv4(a, b) then return false end
    elseif is_obfuscated_ip(host) then
        return false
    end
    if scheme == "https" then return true end
    -- Loopback HTTP is permitted by URL shape validation for local development,
    -- but requires explicit host/test overrides when deny_plain_http and
    -- deny_private_egress policies are attached in production.
    return host == "localhost" or host == "127.0.0.1"
end

function M.validate_config(raw: any): (any?, error?)
    if type(raw) ~= "table" then return nil, errors.new({ kind = errors.INVALID, message = "MCP configuration is missing" }) end
    local url = trim(raw.endpoint_url)
    if url == "" then return nil, errors.new({ kind = errors.INVALID, message = "endpoint_url is required" }) end
    if not url:match("^[Hh][Tt][Tt][Pp][Ss]?://") then return nil, errors.new({ kind = errors.INVALID, message = "endpoint_url must use http or https" }) end
    local auth_type = trim(raw.auth_type)
    if auth_type == "" then auth_type = trim(raw.bearer_token) ~= "" and "bearer" or "none" end
    if auth_type ~= "none" and auth_type ~= "bearer" and auth_type ~= "header" then return nil, errors.new({ kind = errors.INVALID, message = "auth_type must be none, bearer, or header" }) end
    if not is_allowed_endpoint_url(url) then
        return nil, errors.new({ kind = errors.INVALID, message = "MCP endpoints must use public HTTPS (or loopback HTTP for local development) without credentials, fragments, or control characters" })
    end
    local bearer = trim(raw.bearer_token)
    local header_name, header_value = trim(raw.header_name), trim(raw.header_value)
    if auth_type == "bearer" and bearer == "" then return nil, errors.new({ kind = errors.INVALID, message = "bearer_token is required for Bearer authentication" }) end
    if auth_type == "header" then
        if header_name == "" or header_value == "" then return nil, errors.new({ kind = errors.INVALID, message = "header_name and header_value are required for API key authentication" }) end
        if not header_name:match("^[%w%-]+$") then return nil, errors.new({ kind = errors.INVALID, message = "header_name contains invalid characters" }) end
        local blocked = {
            host = true,
            connection = true,
            ["content-length"] = true,
            ["transfer-encoding"] = true,
            authorization = true,
            cookie = true,
            ["proxy-authorization"] = true,
        }
        local lower = header_name:lower()
        if blocked[lower] or lower:match("^mcp%-") then return nil, errors.new({ kind = errors.INVALID, message = "header_name is reserved and cannot be overridden" }) end
    end
    return {
        endpoint_url = url, auth_type = auth_type, bearer_token = auth_type == "bearer" and bearer or "",
        header_name = auth_type == "header" and header_name or "", header_value = auth_type == "header" and header_value or "",
        protocol_version = trim(raw.protocol_version) ~= "" and trim(raw.protocol_version) or protocol.DEFAULT_VERSION,
    }, nil
end

local function response_header(headers: any, wanted: string): string?
    if type(headers) ~= "table" then return nil end
    for k, v in pairs(headers) do if tostring(k):lower() == wanted:lower() and type(v) == "string" then return v end end
    return nil
end

local function request_headers(s: any): { [string]: string }
    local h: { [string]: string } = { ["Accept"] = "application/json, text/event-stream", ["Content-Type"] = "application/json", ["MCP-Protocol-Version"] = tostring(s.protocol_version) }
    if s.bearer_token ~= "" then h["Authorization"] = "Bearer " .. s.bearer_token end
    if s.auth_type == "header" and s.header_name ~= "" then h[s.header_name] = s.header_value end
    if s.session_id ~= "" then h["Mcp-Session-Id"] = s.session_id end
    return h
end

local function post(s: any, payload: any, allow_empty: boolean?): (any?, error?, integer)
    local body, enc_err = json.encode(payload)
    if enc_err then return nil, errors.wrap(enc_err, "MCP request is not serializable"), 0 end
    local endpoint = tostring(s.endpoint_url)
    local expected_origin = parse_url_origin(endpoint)
    if not expected_origin or not is_allowed_endpoint_url(endpoint) then
        return nil, errors.new({ kind = errors.INVALID, message = "MCP endpoint URL is invalid" }), 0
    end
    local redact = redaction.url(endpoint, s.bearer_token, s.header_value, s.session_id)
    local resp, err = http.request("POST", endpoint, {
        headers = request_headers(s),
        body = body,
        timeout = M.REQUEST_TIMEOUT,
        max_response_body = M.MAX_RESPONSE_BODY,
    })
    if err then return nil, redact.wrap(err, "MCP request failed"), 0 end
    if not resp then return nil, errors.new({ kind = errors.UNAVAILABLE, message = "MCP request returned no response" }), 0 end
    local status: integer = math.floor(tonumber(resp.status_code) or 0)
    local final_url = resp.url
    local final_origin = parse_url_origin(final_url)
    if type(final_url) ~= "string" or final_url == "" or not final_origin or final_origin ~= expected_origin or not is_allowed_endpoint_url(final_url) then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "MCP endpoint redirected to an untrusted origin or omitted response URL",
            details = { status_code = status },
        }), status
    end
    if status >= 300 and status < 400 then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "MCP endpoint redirects are not permitted",
            details = { status_code = status },
        }), status
    end
    if status < 200 or status >= 300 then
        if status >= 500 then
            return nil, errors.new({ kind = errors.UNAVAILABLE, message = "MCP HTTP " .. tostring(status), details = { status_code = status } }), status
        end
        local detail = redact.body(resp.body)
        local message = "MCP HTTP " .. tostring(status) .. (detail ~= "" and (": " .. detail) or "")
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = message, details = { status_code = status } }), status
    end
    local assigned_session = response_header(resp.headers, "mcp-session-id")
    if assigned_session and assigned_session ~= "" then s.session_id = assigned_session end
    if allow_empty and (not resp.body or resp.body == "") then return {}, nil, status end
    local decoded, dec_err = protocol.decode_body(resp.body)
    if dec_err then return nil, redact.failure(dec_err), status end
    if type(decoded) == "table" and (decoded.error or (type(decoded.result) == "table" and decoded.result.isError == true)) then
        -- Leave IDs, flags, and RPC codes intact while redacting their diagnostics.
        decoded.error = redact.value(decoded.error)
        decoded.result = redact.value(decoded.result)
    end
    return decoded, nil, status
end

local function initialize(s: any): error?
    local resp, err = post(s, protocol.request(1, "initialize", { protocolVersion = s.protocol_version, capabilities = {}, clientInfo = protocol.CLIENT_INFO }))
    if err then return err end
    local result, unwrap_err = protocol.unwrap(resp, 1)
    if unwrap_err then return errors.wrap(unwrap_err, "initialize") end
    s.protocol_version = tostring(result.protocolVersion or s.protocol_version)
    s.initialized = true
    local _, notify_err = post(s, protocol.notification("notifications/initialized", {}), true)
    return notify_err
end

function M.new(raw: any): (any?, error?)
    local config, err = M.validate_config(raw)
    if err or not config then return nil, err end
    config.session_id, config.initialized, config.next_id = "", false, 2
    local init_err = initialize(config)
    if init_err then return nil, init_err end
    return config, nil
end

local function operation(s: any, method: string, params: any): (any?, error?)
    local id: number = tonumber(s.next_id) or 2; s.next_id = id + 1
    local resp, err, status = post(s, protocol.request(id, method, params))
    if status == 404 and s.session_id ~= "" then
        s.session_id, s.initialized, s.next_id = "", false, 2
        local init_err = initialize(s)
        if init_err then return nil, init_err end
        id = tonumber(s.next_id) or 2; s.next_id = id + 1
        resp, err = post(s, protocol.request(id, method, params))
    end
    if err then return nil, err end
    return protocol.unwrap(resp, id)
end

function M.list_tools(s: any, cursor: string?): (any?, error?)
    local result, err = operation(s, "tools/list", cursor and {cursor = cursor} or {})
    if err then return nil, err end
    if type(result.tools) ~= "table" then return nil, errors.new({kind = errors.UNAVAILABLE, message = "tools/list returned no tools"}) end
    local next_cursor = type(result.nextCursor) == "string" and result.nextCursor ~= "" and result.nextCursor or nil
    if next_cursor and next_cursor == cursor then
        return nil, errors.new({kind = errors.UNAVAILABLE, message = "MCP tools/list returned a repeated cursor"})
    end
    return {tools = result.tools, next_cursor = next_cursor}, nil
end

function M.call_tool(s: any, name: any, args: any): (any?, error?)
    if type(name) ~= "string" or name == "" then return nil, errors.new({ kind = errors.INVALID, message = "tool name is required" }) end
    if type(args) ~= "table" then return nil, errors.new({ kind = errors.INVALID, message = "tool arguments must be an object" }) end
    if next(args) == nil then args = table.create(0, 1) end
    local result, err = operation(s, "tools/call", { name = name, arguments = args })
    if err then return nil, err end
    if result.isError == true then
        local messages: { string } = {}
        for _, block in ipairs(type(result.content) == "table" and result.content or {}) do
            if type(block) == "table" and block.type == "text" and type(block.text) == "string" and block.text ~= "" then
                messages[#messages + 1] = block.text
            end
        end
        local outcome: { [string]: any } = {}
        for key, value in pairs(result) do outcome[key] = value end
        outcome.success = false
        outcome.error = #messages > 0 and table.concat(messages, "\n") or "remote MCP tool returned an error"
        return outcome, nil
    end
    return result, nil
end

function M.close(s: any)
    if not s or s.session_id == "" then return end
    local endpoint = tostring(s.endpoint_url)
    if is_allowed_endpoint_url(endpoint) then
        http.request("DELETE", endpoint, {
            headers = request_headers(s),
            timeout = M.CLOSE_TIMEOUT,
            max_response_body = M.MAX_CLOSE_RESPONSE_BODY,
        })
    end
    s.session_id = ""
end
return M
