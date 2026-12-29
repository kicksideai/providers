-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Agent/MCP tool handlers for kickside/calendly.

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
            result.error or ("Calendly API error (HTTP " .. tostring(result.status_code or "error") .. ")"),
            result
        )
    end
    return tool_result.ok(result)
end

-- ─── Read-only tools ────────────────────────────────────────────────────

function M.get_current_user(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_current_user(conn_id, deadline_str())
    return wrap_result(res, err)
end

function M.list_event_types(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_event_types(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.get_event_type(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_event_type(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_scheduled_events(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_scheduled_events(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.get_scheduled_event(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_scheduled_event(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_event_invitees(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_event_invitees(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_available_times(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_available_times(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_organization_memberships(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_organization_memberships(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

-- ─── Approval-gated write tools ─────────────────────────────────────────

function M.create_scheduling_link(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return tool_result.domain_error("Explicit confirmation (confirm: true) is required to create a Calendly scheduling link")
    end
    local res, err = service.create_scheduling_link(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.cancel_event(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return tool_result.domain_error("Explicit confirmation (confirm: true) is required to cancel a Calendly scheduled event")
    end
    local res, err = service.cancel_event(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.mark_invitee_no_show(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return tool_result.domain_error("Explicit confirmation (confirm: true) is required to mark a Calendly invitee as no-show")
    end
    local res, err = service.mark_invitee_no_show(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

return M
