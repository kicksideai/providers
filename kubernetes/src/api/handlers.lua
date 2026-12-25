-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Authenticated pre-save Test Connection endpoint for kickside-kubernetes-connect.

local http = require("http")
local security = require("security")
local service = require("service")

local M = {}

function M.test_connection()
    local req = http.request()
    local res = http.response()
    if not req or not res then return nil, "no http context" end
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
        local status = http.STATUS.BAD_REQUEST
        if err and errors.is(err, errors.PERMISSION_DENIED) then
            status = http.STATUS.FORBIDDEN
        elseif err and errors.is(err, errors.UNAVAILABLE) then
            status = http.STATUS.BAD_GATEWAY
        end
        res:set_status(status)
        res:write_json({ success = false, error = err and tostring(err) or "Could not reach Kubernetes cluster" })
        return
    end

    res:set_status(http.STATUS.OK)
    res:write_json(result)
end

return M
