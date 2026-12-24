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

-- result is a refused answer of the shared provider client; its text ends with
-- Salesforce's error list.
function M.refused(result: any): error
    local detail = tostring(result.error or "")
    local vendor = detail:match('"errorCode"%s*:%s*"([A-Z_]+)"')
    local message = detail:match('"message"%s*:%s*"(.-)"%s*[,}]')
    local code = vendor and CODES[vendor]
    if result.status_code == 401 then code = "needs_reauth" end
    if code == "field_missing" then
        return M.new(code, "A field is hidden from you or was removed: " .. tostring(message or ""))
    end
    if code == "not_found" then
        return M.new(code, "Salesforce has no such record or object that you may see.")
    end
    if code then return M.new(code) end
    return M.new("refused", "Salesforce refused the request: " .. tostring(vendor or ("HTTP " .. tostring(result.status_code)))
        .. (message and (": " .. message) or ""))
end

return M
