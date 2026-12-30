-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- RunPod REST API v2 client (https://api.runpod.io/v2) with GraphQL fallback
-- (https://api.runpod.io/graphql) for GPU catalog metadata and pricing.
-- Requests go to the configured kickside.runpod:endpoint_api origin, with bounded
-- responses, configurable timeouts, and API key redaction.

local http_client = require("http_client")
local json = require("json")
local time = require("time")
local endpoints = require("endpoints")

local M = {}
M._http = http_client
M._endpoints = endpoints

M.API_ORIGIN = "https://api.runpod.io"

M.MAX_RESPONSE_BYTES = 1024 * 1024
M.DEFAULT_TIMEOUT_SECONDS = 30
M.MIN_TIMEOUT_SECONDS = 5
M.MAX_TIMEOUT_SECONDS = 120

local GPU_TYPES_QUERY = [[
query GpuTypesQuery {
  gpuTypes {
    id
    displayName
    memoryInGb
    securePrice
    communityPrice
    lowestPrice {
      minimumBidPrice
      uninterruptablePrice
    }
  }
}
]]

local ENDPOINTS_ENTRY = "kickside.runpod:endpoints"

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

function M.api_origin(): string
    local configured = trim(M._endpoints.get(ENDPOINTS_ENTRY, "api")):gsub("/+$", "")
    if configured ~= "" then return configured end
    return M.API_ORIGIN
end

-- Strict resource ID validation: ^[A-Za-z0-9_-]{1,64}$
function M.validate_id(raw: any, label: string): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 64 then
        return nil, invalid(label .. " must be between 1 and 64 characters")
    end
    if not v:match("^[A-Za-z0-9_%-]+$") then
        return nil, invalid(label .. " contains disallowed characters (allowed: A-Z, a-z, 0-9, _, -)")
    end
    return v, nil
end

function M.validate_datacenter_id(raw: any): (string?, error?)
    local v = trim(raw)
    if v == "" then return nil, nil end
    if #v > 32 or not v:match("^[A-Za-z0-9_%-]+$") then
        return nil, invalid("Invalid RunPod datacenter ID")
    end
    return v, nil
end

function M.encode_component(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

-- Defensively redacts the caller's exact API key, any rpa_* token, and any
-- Bearer credential header value before returning errors or details.
function M.redact(text: any, secrets: { string }?): string
    local out = tostring(text or "")
    if type(secrets) == "table" then
        for _, s in ipairs(secrets) do
            if type(s) == "string" and #s >= 4 then
                local esc = s:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
                out = out:gsub(esc, "[REDACTED]")
            end
        end
    end
    out = out:gsub("[Bb][Ee][Aa][Rr][Ee][Rr][ \t]+[^%s\"';,%)%]}]+", "Bearer [REDACTED]")
    out = out:gsub("([Aa][Uu][Tt][Hh][Oo][Rr][Ii][Zz][Aa][Tt][Ii][Oo][Nn][ \t]*:[ \t]*)([^%s\"';,%)%]}]+[ \t]+[^%s\"';,%)%]}]+)", "%1[REDACTED]")
    out = out:gsub("([Aa][Uu][Tt][Hh][Oo][Rr][Ii][Zz][Aa][Tt][Ii][Oo][Nn][ \t]*:[ \t]*)([^%s\"';,%)%]}]+)", "%1[REDACTED]")
    out = out:gsub("rpa_[A-Za-z0-9_%-]+", "[REDACTED]")
    return out
end

local function clamp_timeout_seconds(v: any): number
    local n = tonumber(v)
    if not n or n ~= n or n == math.huge or n == -math.huge then return M.DEFAULT_TIMEOUT_SECONDS end
    if n < M.MIN_TIMEOUT_SECONDS then return M.MIN_TIMEOUT_SECONDS end
    if n > M.MAX_TIMEOUT_SECONDS then return M.MAX_TIMEOUT_SECONDS end
    return math.floor(n)
end

local function resolve_timeout(conn: any, deadline: string?): string?
    local configured = clamp_timeout_seconds(type(conn) == "table" and conn.timeout_seconds or nil)
    if type(deadline) ~= "string" or deadline == "" then
        return tostring(configured) .. "s"
    end
    local parsed, err = time.parse(time.RFC3339, deadline)
    if err or not parsed then
        return tostring(configured) .. "s"
    end
    local rem = parsed:sub(time.now()):seconds()
    if rem <= 0 then return nil end
    local bounded = math.max(1, math.min(configured, math.floor(rem)))
    return tostring(bounded) .. "s"
end

local function send_request(conn: any, method: string, url: string, body: any?, deadline: string?): (any?, error?)
    local api_key = type(conn) == "table" and type(conn.api_key) == "string" and conn.api_key or ""
    if api_key == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "RunPod connection is missing an API key" })
    end

    local timeout = resolve_timeout(conn, deadline)
    if not timeout then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "RunPod request deadline elapsed", retryable = true })
    end

    local secrets: { string } = { api_key }
    local headers: { [string]: string } = {
        ["Authorization"] = "Bearer " .. api_key,
        ["Accept"] = "application/json",
        ["User-Agent"] = "kickside-runpod-provider",
    }
    local opts: { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string } = {
        headers = headers,
        timeout = timeout,
        max_response_body = M.MAX_RESPONSE_BYTES,
    }
    if body ~= nil then
        local enc, enc_err = json.encode(body)
        if enc_err then
            return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode RunPod request JSON" })
        end
        opts.body = enc
        headers["Content-Type"] = "application/json"
    end

    local reply, req_err = M._http.request(method, url, opts)
    if req_err then
        if errors.is(req_err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "RunPod request blocked by outbound security policy" })
        end
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            message = "RunPod transport failed: " .. M.redact(tostring(req_err), secrets),
        })
    end
    if not reply then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "RunPod returned no response" })
    end

    local status = tonumber(reply.status_code) or 0
    local raw = type(reply.body) == "string" and (reply.body :: string) or ""

    local parsed: any = nil
    local decode_err: any = nil
    if raw ~= "" then
        local decoded, d_err = json.decode(raw)
        if not d_err then
            parsed = decoded
        else
            decode_err = d_err
        end
    end

    if status >= 200 and status < 300 then
        if raw ~= "" and decode_err ~= nil then
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                message = "RunPod API returned malformed JSON (HTTP " .. tostring(status) .. ")",
            })
        end
        return { success = true, status_code = status, data = parsed }, nil
    end

    local err_msg = "RunPod API error (HTTP " .. tostring(status) .. ")"
    -- Never forward raw 5xx or non-JSON upstream bodies to callers; on 4xx JSON
    -- errors, forward only the redacted structured message.
    if status >= 400 and status < 500 and type(parsed) == "table" then
        local pt = parsed :: { [string]: any }
        local detail = pt.error or pt.message or pt.detail
        if type(detail) == "string" and detail ~= "" then
            err_msg = err_msg .. ": " .. M.redact(detail, secrets):sub(1, 240)
        end
    end

    return {
        success = false,
        status_code = status,
        error = err_msg,
    }, nil
end

local function query_string(params: { [string]: string? }): string
    local parts: { string } = {}
    for k, v in pairs(params) do
        if type(v) == "string" and v ~= "" then
            parts[#parts + 1] = M.encode_component(k) .. "=" .. M.encode_component(v)
        end
    end
    table.sort(parts)
    return table.concat(parts, "&")
end

local function rest_url(path: string): string
    return M.api_origin() .. "/v2" .. path
end

function M.rest_get(conn: any, path: string, params: { [string]: string? }?, deadline: string?): (any?, error?)
    local qs = params and query_string(params) or ""
    local url = rest_url(path)
    if qs ~= "" then url = url .. "?" .. qs end
    return send_request(conn, "GET", url, nil, deadline)
end

function M.rest_post(conn: any, path: string, body: any?, deadline: string?): (any?, error?)
    return send_request(conn, "POST", rest_url(path), body, deadline)
end

function M.rest_delete(conn: any, path: string, deadline: string?): (any?, error?)
    return send_request(conn, "DELETE", rest_url(path), nil, deadline)
end

function M.list_pods(conn: any, cursor: string?, deadline: string?): (any?, error?)
    return M.rest_get(conn, "/pods", cursor and { cursor = cursor } or nil, deadline)
end

function M.get_pod(conn: any, pod_id: string, deadline: string?): (any?, error?)
    local id, err = M.validate_id(pod_id, "pod_id")
    if not id then return nil, err end
    return M.rest_get(conn, "/pods/" .. (id :: string), nil, deadline)
end

function M.create_pod(conn: any, payload: { [string]: any }, deadline: string?): (any?, error?)
    return M.rest_post(conn, "/pods", payload, deadline)
end

function M.start_pod(conn: any, pod_id: string, deadline: string?): (any?, error?)
    local id, err = M.validate_id(pod_id, "pod_id")
    if not id then return nil, err end
    return M.rest_post(conn, "/pods/" .. (id :: string) .. "/action", { action = "start" }, deadline)
end

function M.stop_pod(conn: any, pod_id: string, deadline: string?): (any?, error?)
    local id, err = M.validate_id(pod_id, "pod_id")
    if not id then return nil, err end
    return M.rest_post(conn, "/pods/" .. (id :: string) .. "/action", { action = "stop" }, deadline)
end

function M.terminate_pod(conn: any, pod_id: string, deadline: string?): (any?, error?)
    local id, err = M.validate_id(pod_id, "pod_id")
    if not id then return nil, err end
    return M.rest_delete(conn, "/pods/" .. (id :: string), deadline)
end

function M.list_endpoints(conn: any, cursor: string?, deadline: string?): (any?, error?)
    return M.rest_get(conn, "/serverless", cursor and { cursor = cursor } or nil, deadline)
end

function M.list_templates(conn: any, cursor: string?, deadline: string?): (any?, error?)
    return M.rest_get(conn, "/templates", cursor and { cursor = cursor } or nil, deadline)
end

function M.list_network_volumes(conn: any, cursor: string?, deadline: string?): (any?, error?)
    return M.rest_get(conn, "/network-volumes", cursor and { cursor = cursor } or nil, deadline)
end

-- Queries RunPod REST v2 /catalog/gpus and falls back to /graphql on the same
-- api.runpod.io origin when v2 catalog returns 404/501 or omits gpus.
-- RunPod accepts count, product and cloud only together with include=AVAILABILITY.
function M.list_gpu_types(conn: any, count: number?, include_availability: boolean?, deadline: string?): (any?, error?)
    local params: { [string]: string? } = {}
    if include_availability ~= false then
        params.include = "AVAILABILITY"
        params.product = "POD"
        params.cloud = conn.default_cloud_type
        if type(count) == "number" and count == count and count >= 1 and count < math.huge then
            params.count = tostring(math.floor(count))
        end
    end
    local res, r_err = M.rest_get(conn, "/catalog/gpus", params, deadline)
    if res and res.success then
        local data = res.data
        local has_rows = type(data) == "table" and (type(data.gpus) == "table" or #data > 0)
        if has_rows then
            return res, nil
        end
    end
    if r_err then
        return nil, r_err
    end
    if res and res.status_code ~= 404 and res.status_code ~= 501 and not res.success then
        return res, nil
    end

    local gql, g_err = send_request(conn, "POST", M.api_origin() .. "/graphql", { query = GPU_TYPES_QUERY }, deadline)
    if not gql then return nil, g_err end
    if not gql.success then return gql, nil end
    local data = type(gql.data) == "table" and (gql.data :: { [string]: any }) or {}
    if type(data.errors) == "table" and #data.errors > 0 then
        local first = data.errors[1]
        local msg = type(first) == "table" and tostring(first.message or "GraphQL error") or "GraphQL error"
        local api_key = type(conn) == "table" and type(conn.api_key) == "string" and conn.api_key or ""
        return { success = false, status_code = 502, error = "RunPod GraphQL error: " .. M.redact(msg, { api_key }) }, nil
    end
    local inner = type(data.data) == "table" and (data.data :: { [string]: any }) or {}
    return {
        success = true,
        status_code = gql.status_code,
        data = { gpus = type(inner.gpuTypes) == "table" and inner.gpuTypes or {} },
        source = "graphql",
    }, nil
end

return M
