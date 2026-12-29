-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Agent and MCP tool handlers for kickside/zendesk.

local ctx = require("ctx")
local service = require("service")
local tool_result = require("tool_result")

local M = {}

local function resolve_connection(args: any): (string?, string?)
    if args ~= nil and type(args) ~= "table" then
        return nil, "Arguments must be an object"
    end
    local bound = ctx.get("connection_id")
    local supplied = type(args) == "table" and (args :: { [string]: any }).connection_id or nil
    if supplied ~= nil and type(supplied) ~= "string" then
        return nil, "connection_id must be a string"
    end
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
            result.error or ("Zendesk API error (HTTP " .. tostring(result.status_code or "error") .. ")"),
            result
        )
    end
    return tool_result.ok(result)
end

function M.get_me(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_me(conn_id, deadline_str())
    return wrap_result(res, err)
end

function M.list_tickets(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_tickets(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.get_ticket(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_ticket(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_ticket_comments(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_ticket_comments(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.search_tickets(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.search_tickets(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_users(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_users(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_organizations(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_organizations(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_groups(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_groups(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_help_center_articles(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_help_center_articles(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.get_ticket_metrics(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_ticket_metrics(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.create_ticket(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.create_ticket(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.add_internal_note(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.add_internal_note(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.update_ticket(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.update_ticket(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.post_public_reply(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    if type(args) ~= "table" or (args :: { [string]: any }).confirm ~= true then
        return tool_result.domain_error("Explicit confirmation (confirm: true) is required to send a public customer reply")
    end
    local res, err = service.post_public_reply(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

return M
