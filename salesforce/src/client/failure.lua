-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- What a person reads when Salesforce or the connection refuses.
local M = {}

local TEXTS: { [string]: string } = {
    no_connection = "Choose a Salesforce connection for this capability.",
    not_shared = "This Salesforce connection is not shared with you.",
    needs_reauth = "Salesforce ended this connection. Connect again.",
    api_disabled = "This Salesforce user has no API access. It needs Enterprise, Performance, Unlimited or Developer Edition (Professional with the API add-on) and the permission API Enabled.",
    rate_limited = "Salesforce's daily calls are used up. Try again later.",
}

local CODES: { [string]: string } = {
    REQUEST_LIMIT_EXCEEDED = "rate_limited",
    API_DISABLED_FOR_ORG = "api_disabled",
    API_CURRENTLY_DISABLED = "api_disabled",
    INVALID_SESSION_ID = "needs_reauth",
    INVALID_FIELD = "field_missing",
    NOT_FOUND = "not_found",
    INVALID_TYPE = "not_found",
    ENTITY_IS_DELETED = "not_found",
}

function M.new(code: string, message: string?): error
    return errors.new({ kind = errors.INVALID, message = message or TEXTS[code] or code, details = { code = code } })
end

local function extract_vendor_error(result: any): (string?, string?)
    if type(result) ~= "table" then return nil, nil end
    local data = result.data
    if type(data) == "table" then
        local first = (type(data[1]) == "table" and data[1]) or data
        if type(first) == "table" then
            local ec = type(first.errorCode) == "string" and first.errorCode or nil
            local msg = type(first.message) == "string" and first.message or nil
            if ec then return ec, msg end
        end
    end
    local detail = tostring(result.error or "")
    local vendor = detail:match('"errorCode"%s*:%s*"([A-Z0-9_]+)"')
    local message = detail:match('"message"%s*:%s*"(.-)"%s*[,}]')
    return vendor, message
end

-- result is a refused answer of the shared provider client. It may carry
-- Salesforce's redacted error JSON inside result.error/result.data, or only the
-- HTTP status and Retry-After when the transport stripped the raw body.
function M.refused(result: any): error
    local status = type(result) == "table" and tonumber(result.status_code) or 0
    local vendor, message = extract_vendor_error(result)
    local code = vendor and CODES[vendor] or nil
    if status == 401 then
        code = "needs_reauth"
    elseif code == nil then
        if status >= 500 and status < 600 then
            return errors.new({
                kind = errors.UNAVAILABLE,
                retryable = true,
                message = "Salesforce is temporarily unavailable (HTTP " .. tostring(status) .. "). Try again later.",
                details = { code = "unavailable" },
            })
        elseif status == 429 or (type(result) == "table" and (result.error_kind == "rate_limited" or result.retry_after_ms ~= nil)) then
            code = "rate_limited"
        elseif status == 404 and vendor == nil then
            code = "not_found"
        elseif status == 403 and vendor == nil then
            return M.new("forbidden", "Salesforce rejected the request (HTTP 403): API access or permission denied.")
        end
    end
    if code == "field_missing" then
        return M.new(code, "A field is hidden from you or was removed: " .. tostring(message or ""))
    end
    if code == "not_found" then
        return M.new(code, "Salesforce has no such record or object that you may see.")
    end
    if code then return M.new(code) end
    return M.new("refused", "Salesforce refused the request: " .. tostring(vendor or ("HTTP " .. tostring(status)))
        .. (message and (": " .. message) or ""))
end

return M
