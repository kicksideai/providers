-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data DataError classification for Grafana pullable sources
-- and writable annotation sink.

local capacity_http = require("capacity_http")

local M = {}

type DataError = {
    code: string,
    message: string,
    retriable: boolean,
    scope: string,
    auth_expired: boolean?,
    retry_after_ms: number?,
}

type Envelope = {
    success: boolean,
    error: DataError,
    retry_after_ms: number?,
}

function M.failure(code: string, message: string, retriable: boolean, scope: string, retry_after_ms: number?): Envelope
    local err_obj: DataError = {
        code = code,
        message = tostring(message),
        retriable = retriable,
        scope = scope,
    }
    if code == "auth_expired" then
        err_obj.auth_expired = true
    end
    local env: Envelope = {
        success = false,
        error = err_obj,
    }
    if retry_after_ms ~= nil then
        err_obj.retry_after_ms = retry_after_ms
        env.retry_after_ms = retry_after_ms
    end
    return env
end

function M.invalid_config(message: string): Envelope
    return M.failure("invalid_config", message, false, "flow")
end

function M.invalid_request(message: string): Envelope
    return M.failure("invalid_request", message, false, "item")
end

-- Returns true when a typed error is a capacity-scoped RATE_LIMITED error
-- produced by capacity_http so callers can pass it straight through as a typed
-- RPC error for engine capacity pacing.
function M.is_capacity_rate_limit(err: error?): boolean
    if not err then return false end
    if not errors.is(err, errors.RATE_LIMITED) then return false end
    local ok, details = pcall(function()
        return (err :: any):details()
    end)
    return ok and type(details) == "table" and (details :: { [string]: any }).scope == "capacity"
end

function M.from_result(res: any, context: string, not_found_scope: string?): Envelope
    local r = type(res) == "table" and (res :: { [string]: any }) or {}
    local status = tonumber(r.status_code) or 0
    local msg = context .. ": " .. tostring(r.error or "request failed")
    if r.error_kind == "rate_limited" or status == 429 then
        local wait = tonumber(r.retry_after_ms) or 1000
        return capacity_http.carry(M.failure("rate_limited", msg, true, "provider", wait), res)
    end
    if status == 401 then
        return capacity_http.carry(M.failure("auth_expired", msg, false, "connection"), res)
    end
    if status == 403 then
        return capacity_http.carry(M.failure("permission_denied", msg, false, "connection"), res)
    end
    if status == 404 then
        return capacity_http.carry(M.failure("not_found", msg, false, not_found_scope or "flow"), res)
    end
    if status == 409 then
        return capacity_http.carry(M.failure("conflict", msg, false, "item"), res)
    end
    if status == 400 or status == 422 or (status >= 400 and status < 500) then
        return capacity_http.carry(M.failure("invalid_request", msg, false, "item"), res)
    end
    -- Post-2xx ambiguous/malformed mutation responses AND 5xx/transport failures map
    -- to retriable provider_unavailable so at_most_once transitions to UNCERTAIN with
    -- zero automatic retry.
    if r.post_2xx_ambiguous == true or r.error_kind == "invalid_response" or status >= 500 or status == 0 then
        return capacity_http.carry(M.failure("provider_unavailable", msg, true, "provider"), res)
    end
    return capacity_http.carry(M.failure("provider_error", msg, false, "provider"), res)
end

return M
