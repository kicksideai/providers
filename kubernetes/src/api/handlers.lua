-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Authenticated pre-save Test Connection endpoint for kickside-kubernetes-connect.

local http = require("http")
local logger = require("logger")
local security = require("security")
local service = require("service")

local log = logger:named("kubernetes.api.test_connection")
local M = {}

local function write_error(res: any, err: error?, fallback: string)
    local status = http.STATUS.BAD_REQUEST
    if err and errors.is(err, errors.PERMISSION_DENIED) then
        status = http.STATUS.FORBIDDEN
    elseif err and errors.is(err, errors.NOT_FOUND) then
        status = http.STATUS.NOT_FOUND
    elseif err and errors.is(err, errors.UNAVAILABLE) then
        status = http.STATUS.BAD_GATEWAY
    elseif err and (errors.is(err, errors.INTERNAL) or errors.is(err, errors.UNKNOWN)) then
        status = http.STATUS.INTERNAL_ERROR
    end
    if status >= 500 then
        log:error("kubernetes test_connection failed", { status = status, error = tostring(err) })
        res:set_status(status)
        res:write_json({ success = false, error = fallback })
        return
    end
    res:set_status(status)
    res:write_json({ success = false, error = err and tostring(err) or fallback })
end

function M.test_connection()
    local req = http.request()
    local res = http.response()
    if not req or not res then
        return nil, errors.new({ kind = errors.INTERNAL, retryable = false, message = "no http context" })
    end
    res:set_content_type(http.CONTENT.JSON)

    if not security.actor() then
        res:set_status(http.STATUS.UNAUTHORIZED)
        res:write_json({ success = false, error = "Authentication required" })
        return
    end

    local body, b_err = req:body_json()
    if b_err or type(body) ~= "table" then
        res:set_status(http.STATUS.BAD_REQUEST)
        res:write_json({ success = false, error = "Invalid JSON request body" })
        return
    end

    local result, err = service.test_raw_config(body)
    if err or not result then
        write_error(res, err, "Could not reach Kubernetes cluster")
        return
    end

    res:set_status(http.STATUS.OK)
    res:write_json(result)
end

return M
