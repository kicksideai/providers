-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Agent/MCP tool handlers for kickside/pagerduty.

local ctx = require("ctx")
local service = require("service")
local tool_result = require("tool_result")

local M = {}

local function resolve_connection(args: any): (string?, string?)
    local bound = ctx.get("connection_id")
    local supplied = type(args) == "table" and (args :: { [string]: any }).connection_id or nil
    if type(bound) == "string" and bound ~= "" then
        if type(supplied) == "string" and supplied ~= "" and supplied ~= bound then
            return nil, "connection_id does not match the capability's bound connection"
        end
        return bound, nil
    end
    if type(supplied) == "string" and supplied ~= "" then
        return supplied, nil
    end
    return nil, "connection_id is required"
end

local function deadline_str(): string?
    local d = ctx.get("deadline")
    return type(d) == "string" and d or nil
end

local function wrap_result(result: any?, err: error?): (unknown, error?)
    if not result then
        if err and errors.is(err, errors.INVALID) then
            return tool_result.domain_error(tostring(err))
        end
        return nil, err
    end
    if result.success == false then
        return tool_result.domain_error(
            result.error or ("PagerDuty API error (HTTP " .. tostring(result.status_code or "error") .. ")"),
            result
        )
    end
    return tool_result.ok(result)
end

function M.list_incidents(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_incidents(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.get_incident(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_incident(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_incident_notes(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_incident_notes(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_oncalls(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_oncalls(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_services(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_services(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_escalation_policies(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_escalation_policies(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_schedules(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_schedules(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_users(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_users(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.trigger_incident(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.trigger_incident(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.acknowledge_incident(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.acknowledge_incident(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.resolve_incident(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return tool_result.domain_error("Explicit confirmation (confirm: true) is required to resolve a PagerDuty incident")
    end
    local res, err = service.resolve_incident(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.reassign_incident(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return tool_result.domain_error("Explicit confirmation (confirm: true) is required to reassign a PagerDuty incident")
    end
    local res, err = service.reassign_incident(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.add_incident_note(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.add_incident_note(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.create_maintenance_window(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return tool_result.domain_error("Explicit confirmation (confirm: true) is required to create a PagerDuty maintenance window")
    end
    local res, err = service.create_maintenance_window(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

return M
