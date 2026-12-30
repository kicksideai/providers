-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Authenticated in-place credential/config update for an existing Kubernetes connection.

local http = require("http")
local logger = require("logger")
local security = require("security")
local component = require("component")
local service = require("service")

local log = logger:named("kubernetes.api.update_connection")
local M = {}
M._security = security
M._component = component
M._service = service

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
        log:error("kubernetes update_connection probe failed", { status = status, error = tostring(err) })
        res:set_status(status)
        res:write_json({ success = false, error = fallback })
        return
    end
    res:set_status(status)
    res:write_json({ success = false, error = err and tostring(err) or fallback })
end

function M.handle_update_connection(req: any, res: any)
    res:set_content_type(http.CONTENT.JSON)

    if not M._security.actor() then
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

    local _, access_err = M._component.validate_access(component_id, M._component.ACCESS.WRITE)
    if access_err then
        res:set_status(http.STATUS.NOT_FOUND)
        res:write_json({ success = false, error = "Kubernetes connection not found or inaccessible" })
        return
    end

    local cmp_svc, svc_err = M._component.get_service()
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

    local probe, p_err = M._service.test_raw_config(priv)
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
        log:error("kubernetes connection update failed", {
            component_id = component_id,
            error = tostring(u_err or (upd and upd.error) or "update failed"),
        })
        res:set_status(http.STATUS.INTERNAL_ERROR)
        res:write_json({ success = false, error = "Could not update connection" })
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

function M.update_connection()
    local req = http.request()
    local res = http.response()
    if not req or not res then
        return nil, errors.new({ kind = errors.INTERNAL, retryable = false, message = "no http context" })
    end
    return M.handle_update_connection(req, res)
end

return M
