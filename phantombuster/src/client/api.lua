local redaction = require("credential_redaction")
local capacity_http = require("capacity_http")
local http_client = require("http_client")
local json = require("json")
local types = require("types")

local M = {}
M._http = http_client :: any

local TIMEOUT = "30s"
local MAX_RESPONSE_BODY = 10 * 1024 * 1024

local function origin_of(url: any): string?
    if type(url) ~= "string" or url == "" then return nil end
    local scheme, authority = url:match("^([%a][%w%+%-%.]*)://([^/%?#]+)")
    if not scheme or not authority then return nil end
    scheme = scheme:lower()
    local hostport = (authority:match("@(.+)$") or authority):lower()
    local host, port = hostport:match("^(%[[^%]]+%]):?(%d*)$")
    if not host then
        host, port = hostport:match("^([^:]+):?(%d*)$")
    end
    if not host or host == "" then return nil end
    if (scheme == "https" and port == "443") or (scheme == "http" and port == "80") then
        port = ""
    end
    if port ~= nil and port ~= "" then
        return scheme .. "://" .. host .. ":" .. port
    end
    return scheme .. "://" .. host
end

local function check_redirect_origin(expected_url: string, response: any): error?
    local status = (response and response.status_code or 0) :: integer
    if status >= 300 and status < 400 then
        return errors.new({ kind = errors.PERMISSION_DENIED, message = "PhantomBuster API redirects are not permitted" })
    end
    if type(response) == "table" and type(response.url) == "string" and response.url ~= "" then
        local expected = origin_of(expected_url)
        local actual = origin_of(response.url)
        if not expected or not actual or actual ~= expected then
            return errors.new({ kind = errors.PERMISSION_DENIED, message = "PhantomBuster API redirected to an untrusted origin" })
        end
    end
    return nil
end

local function copy_query(query: { [string]: any }?): { [string]: any }
    local out: { [string]: any } = {}
    if type(query) == "table" then
        for k, v in pairs(query :: { [string]: any }) do
            out[k] = v
        end
    end
    return out
end

local function encode_segment(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end
M.encode_segment = encode_segment

local function build_url(path: string, query: { [string]: any }?): string
    local url = types.api_base() .. path
    if query and next(query) then
        local params: { string } = {}
        for key, value in pairs(query) do
            if value ~= nil then
                params[#params + 1] = tostring(key) .. "=" .. encode_segment(tostring(value))
            end
        end
        if #params > 0 then url = url .. "?" .. table.concat(params, "&") end
    end
    return url
end
M.build_url = build_url

local function headers(api_key: string): { [string]: string }
    return {
        ["X-Phantombuster-Key"] = api_key,
        ["Accept"] = "application/json",
        ["Content-Type"] = "application/json",
    }
end
M.headers = headers

-- extract_error(response) -> (message, status_code, body): PhantomBuster's error
-- message, the HTTP status and the decoded JSON error body (raw non-JSON bodies
-- are suppressed).
function M.extract_error(response: any): (string, integer, any)
    local status_code = (response and response.status_code or 0) :: integer
    local message = status_code > 0 and ("PhantomBuster request failed (HTTP " .. tostring(status_code) .. ")") or "request failed"
    local data: any = nil
    if response and type(response.body) == "string" and response.body ~= "" then
        local body = response.body :: string
        local parsed: any = json.decode(body)
        if type(parsed) == "table" then
            data = status_code >= 500 and nil or parsed
            local structured = parsed.error or parsed.message or parsed.errorMessage
            if structured ~= nil and tostring(structured) ~= "" then
                message = tostring(structured)
            end
        end
    end
    if status_code == 401 then return "unauthorized", status_code, data end
    if status_code == 403 then return "forbidden", status_code, data end
    if status_code == 404 then return "not found", status_code, data end
    if status_code == 429 then return "rate limited", status_code, data end
    return message, status_code, data
end

-- A PhantomBuster answer is a Result (a failed answer carries the message, HTTP
-- status and error body); a request that cannot be encoded or sent is a typed
-- error.
M.request_json = capacity_http.wrap(function(conn: types.Conn, method: string, path: string, body: any?, query: { [string]: any }?, allow_raw: boolean?): (types.Result?, error?)
    local opts: { headers: { [string]: string }, body: string?, timeout: string, max_response_body: number } = {
        headers = headers(conn.api_key),
        timeout = TIMEOUT,
        max_response_body = MAX_RESPONSE_BODY,
    }
    if body ~= nil then
        local encoded, encode_err = json.encode(body)
        if encode_err then return nil, errors.wrap(encode_err, "PhantomBuster request body is not serializable") end
        opts.body = encoded :: string
    end

    local redact = redaction.new(conn.api_key)
    local url = build_url(path, query)
    local response, err = M._http.request(method, url, opts)
    if err then return nil, redact.wrap(err, "PhantomBuster " .. method .. " " .. path .. " request failed") end

    local redirect_err = check_redirect_origin(url, response)
    if redirect_err then return nil, redirect_err end

    local status_code = (response and response.status_code or 0) :: integer
    if status_code >= 200 and status_code < 300 then
        local data: any = nil
        if response and type(response.body) == "string" and response.body ~= "" then
            local parsed, decode_err = json.decode(response.body :: string)
            if decode_err ~= nil then
                if allow_raw == true then
                    data = response.body
                else
                    return {
                        success = false,
                        error = "PhantomBuster returned malformed JSON (HTTP " .. tostring(status_code) .. ")",
                        status_code = status_code,
                    }
                end
            else
                data = parsed
            end
        end
        return { success = true, data = data, status_code = status_code }
    end

    if status_code >= 500 and status_code < 600 then
        return {
            success = false,
            error = "PhantomBuster service error (HTTP " .. tostring(status_code) .. ")",
            status_code = status_code,
        }
    end

    local message, code, error_body = M.extract_error(response)
    return { success = false, error = redact.text(message), status_code = code, data = redact.value(error_body),
        retry_after_ms = code == 429 and capacity_http.retry_after(response, 60000) or nil }
end)

function M.get(conn: types.Conn, path: string, query: { [string]: any }?, allow_raw: boolean?): (types.Result?, error?)
    return M.request_json(conn, "GET", path, nil, query, allow_raw)
end

function M.post(conn: types.Conn, path: string, body: any?): (types.Result?, error?)
    return M.request_json(conn, "POST", path, body, nil)
end

function M.test_connection(conn: types.Conn): (types.Result?, error?)
    return M.get(conn, "/api/v2/orgs/fetch", nil)
end

function M.get_org(conn: types.Conn): (types.Result?, error?)
    return M.get(conn, "/api/v2/orgs/fetch", nil)
end

function M.get_org_resources(conn: types.Conn): (types.Result?, error?)
    return M.get(conn, "/api/v2/orgs/fetch-resources", nil)
end

function M.list_running_containers(conn: types.Conn): (types.Result?, error?)
    return M.get(conn, "/api/v2/orgs/fetch-running-containers", nil)
end

function M.list_agents(conn: types.Conn): (types.Result?, error?)
    return M.get(conn, "/api/v2/agents/fetch-all", nil)
end

function M.list_deleted_agents(conn: types.Conn): (types.Result?, error?)
    return M.get(conn, "/api/v2/agents/fetch-deleted", nil)
end

function M.get_agent(conn: types.Conn, agent_id: string): (types.Result?, error?)
    return M.get(conn, "/api/v2/agents/fetch", { id = agent_id })
end

function M.get_agent_output(conn: types.Conn, agent_id: string, query: { [string]: any }?): (types.Result?, error?)
    local params = copy_query(query)
    params.id = agent_id
    return M.get(conn, "/api/v2/agents/fetch-output", params)
end

function M.list_containers(conn: types.Conn, agent_id: string): (types.Result?, error?)
    return M.get(conn, "/api/v2/containers/fetch-all", { agentId = agent_id })
end

function M.get_container(conn: types.Conn, container_id: string, query: { [string]: any }?): (types.Result?, error?)
    local params = copy_query(query)
    params.id = container_id
    return M.get(conn, "/api/v2/containers/fetch", params)
end

function M.get_container_output(conn: types.Conn, container_id: string, mode: string?): (types.Result?, error?)
    local query: { [string]: any } = { id = container_id }
    if mode and mode ~= "" then query.mode = mode end
    return M.get(conn, "/api/v2/containers/fetch-output", query, mode == "raw")
end

function M.get_result_object(conn: types.Conn, container_id: string): (types.Result?, error?)
    return M.get(conn, "/api/v2/containers/fetch-result-object", { id = container_id })
end

function M.launch_agent(conn: types.Conn, agent_id: string, argument_json: string?): (types.Result?, error?)
    local body: any = { id = agent_id }
    if type(argument_json) == "string" and argument_json ~= "" then body.argument = argument_json end
    return M.post(conn, "/api/v2/agents/launch", body)
end

function M.launch_agent_soon(conn: types.Conn, agent_id: string, minutes: number, argument_json: string?): (types.Result?, error?)
    local body: any = { id = agent_id, minutes = minutes }
    if type(argument_json) == "string" and argument_json ~= "" then body.argument = argument_json end
    return M.post(conn, "/api/v2/agents/launch-soon", body)
end

function M.stop_agent(conn: types.Conn, agent_id: string, opts: { [string]: any }?): (types.Result?, error?)
    local body: any = { id = agent_id }
    if opts then
        for _, key in ipairs({ "softAbort", "cascadeToAllSlaves", "dontLaunchSoon", "switchToManualLaunch" }) do
            local value = opts[key]
            if value ~= nil then body[key] = value end
        end
    end
    return M.post(conn, "/api/v2/agents/stop", body)
end


return M
