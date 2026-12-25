-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Authenticated pre-save Test Connection and in-place Reconnect endpoints for
-- kickside-kubernetes-connect.

local http = require("http")
local security = require("security")
local service = require("service")

local M = {}

local function write_error(res: any, err: error?, fallback: string)
    local status = http.STATUS.BAD_REQUEST
    if err and errors.is(err, errors.PERMISSION_DENIED) then
        status = http.STATUS.FORBIDDEN
    elseif err and errors.is(err, errors.NOT_FOUND) then
        status = http.STATUS.NOT_FOUND
    elseif err and errors.is(err, errors.UNAVAILABLE) then
        status = http.STATUS.BAD_GATEWAY
    end
    res:set_status(status)
    res:write_json({ success = false, error = err and tostring(err) or fallback })
end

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
        write_error(res, err, "Could not reach Kubernetes cluster")
        return
    end

    res:set_status(http.STATUS.OK)
    res:write_json(result)
end

function M.update_connection()
    local req = http.request()
    local res = http.response()
    if not req or not res then return nil, "no http context" end
    res:set_content_type(http.CONTENT.JSON)

    if not security.actor() then
        res:set_status(http.STATUS.UNAUTHORIZED)
        res:write_json({ success = false, error = "Authentication required" })
        return
    end

    local component_id = req:param("id")
    if type(component_id) ~= "string" or component_id == "" then
        res:set_status(http.STATUS.BAD_REQUEST)
        res:write_json({ success = false, error = "Connection id is required" })
        return
    end

    local body, b_err = req:body_json()
    if b_err or type(body) ~= "table" then
        res:set_status(http.STATUS.BAD_REQUEST)
        res:write_json({ success = false, error = "Invalid JSON request body" })
        return
    end

    local component = require("component")
    local _, access_err = component.validate_access(component_id, component.ACCESS.WRITE)
    if access_err then
        res:set_status(http.STATUS.NOT_FOUND)
        res:write_json({ success = false, error = "Kubernetes connection not found or inaccessible" })
        return
    end

    local cmp_svc, svc_err = component.get_service()
    if svc_err or not cmp_svc then
        res:set_status(http.STATUS.INTERNAL_ERROR)
        res:write_json({ success = false, error = "Component service unavailable" })
        return
    end

    local current = cmp_svc:get({ component_id = component_id })
    local current_impl = type(current) == "table" and type((current :: { [string]: any }).component) == "table"
        and ((current :: { [string]: any }).component :: { [string]: any }).impl_id or nil
    if current_impl ~= "kickside.kubernetes.connection:connection" then
        res:set_status(http.STATUS.NOT_FOUND)
        res:write_json({ success = false, error = "Kubernetes connection not found or inaccessible" })
        return
    end

    local priv = (body :: { [string]: any }).private_context
    if type(priv) ~= "table" then
        res:set_status(http.STATUS.BAD_REQUEST)
        res:write_json({ success = false, error = "private_context is required" })
        return
    end

    local probe, p_err = service.test_raw_config(priv)
    if p_err or not probe then
        write_error(res, p_err, "Could not verify new Kubernetes credentials")
        return
    end

    local commands: { any } = {
        { type = "SET_CONTEXT", payload = { private_context = priv } },
    }
    local name = (body :: { [string]: any }).name
    if type(name) == "string" and name ~= "" then
        commands[#commands + 1] = { type = "SET_META", payload = { fields = { title = name } } }
    end

    local upd, u_err = cmp_svc:update({
        component_id = component_id,
        commands = commands,
    })
    if u_err or not upd or upd.success == false then
        res:set_status(http.STATUS.INTERNAL_ERROR)
        res:write_json({ success = false, error = tostring(u_err or (upd and upd.error) or "Could not update connection") })
        return
    end

    res:set_status(http.STATUS.OK)
    res:write_json({
        success = true,
        component_id = component_id,
        version = probe.version,
        namespace_count = probe.namespace_count,
        sample_namespaces = probe.sample_namespaces,
    })
end

return M
