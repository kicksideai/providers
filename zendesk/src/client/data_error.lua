-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Canonical kickside.data DataError envelope helpers for Zendesk automation sources and sink.

local M = {}

type Envelope = {
    success: boolean,
    error: {
        code: string,
        message: string,
        retriable: boolean,
        scope: string,
        retry_after_ms: number?,
        auth_expired: boolean?,
    },
}

function M.failure(code: string, message: string, retriable: boolean, scope: string, retry_after_ms: number?): Envelope
    local err_obj: {
        code: string,
        message: string,
        retriable: boolean,
        scope: string,
        retry_after_ms: number?,
        auth_expired: boolean?,
    } = {
        code = code,
        message = tostring(message),
        retriable = retriable,
        scope = scope,
    }
    if code == "auth_expired" then
        err_obj.auth_expired = true
    end
    if retry_after_ms ~= nil then
        err_obj.retry_after_ms = math.max(0, math.floor(retry_after_ms))
    end
    return {
        success = false,
        error = err_obj,
    }
end

function M.connection(message: string): Envelope
    return M.failure("auth_expired", message, false, "connection")
end

function M.invalid_config(message: string): Envelope
    return M.failure("invalid_config", message, false, "flow")
end

function M.invalid_request(message: string): Envelope
    return M.failure("invalid_request", message, false, "item")
end

function M.from_result(res: any, context: string, not_found_scope: string?): Envelope
    local r = type(res) == "table" and (res :: { [string]: any }) or {}
    local status = tonumber(r.status_code) or 0
    local message = context .. ": " .. tostring(r.error or "request failed")
    if r.error_code == "invalid_response" then
        return M.failure("provider_error", message, true, "provider")
    end
    if status == 429 then
        return M.failure("rate_limited", message, true, "provider", tonumber(r.retry_after_ms) or 1000)
    end
    if status == 401 then
        return M.failure("auth_expired", message, false, "connection")
    end
    if status == 403 then
        return M.failure("permission_denied", message, false, "flow")
    end
    if status == 404 then
        return M.failure("not_found", message, false, not_found_scope or "flow")
    end
    if status == 409 then
        return M.failure("conflict", message, false, "item")
    end
    if status == 422 or status == 400 then
        return M.failure("invalid_request", message, false, "item")
    end
    if status >= 500 or status == 0 then
        return M.failure("provider_unavailable", message, true, "provider")
    end
    return M.failure("provider_error", message, true, "provider")
end

return M
