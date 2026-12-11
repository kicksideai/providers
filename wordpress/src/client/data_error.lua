-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local api = require("api")
local types = require("types")
local writable = require("writable")

local M = {}

function M.from_error(err: error): types.WriteResult
    local details = err:details() or {}
    local code, scope = "provider_error", "provider"
    if errors.is(err, errors.RATE_LIMITED) then
        code, scope = "rate_limited", "capacity"
    elseif errors.is(err, errors.PERMISSION_DENIED) then
        code, scope = details.status_code == 401 and "auth_expired" or "permission_denied", "connection"
    elseif errors.is(err, errors.NOT_FOUND) then
        code, scope = "not_found", "item"
    elseif errors.is(err, errors.INVALID) then
        code, scope = "invalid_request", "item"
    elseif errors.is(err, errors.CONFLICT) then
        code, scope = "conflict", "item"
    elseif errors.is(err, errors.UNAVAILABLE) then
        code = "provider_unavailable"
    end
    if details.code == "idempotency_conflict" or details.code == "effect_pending" or details.code == "dependency_missing" then
        code = details.code
    end
    local failure = writable.fail(err:message(), code, err:retryable(), scope)
    failure.retry_after_ms = details.retry_after_ms
    failure.error.retry_after_ms = details.retry_after_ms
    failure.error.provider_code = details.provider_code
    return failure
end

function M.response(response: types.Result?, err: error?): types.WriteResult
    return M.from_error(err or (response and api.response_error(response))
        or errors.new({kind = errors.UNAVAILABLE, message = "WordPress did not respond"}))
end

return M
