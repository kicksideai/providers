-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Agent and MCP tool handlers for kickside/intercom.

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
            result.error or ("Intercom API error (HTTP " .. tostring(result.status_code or "error") .. ")"),
            result
        )
    end
    return tool_result.ok(result)
end

function M.get_workspace(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_workspace(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_conversations(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_conversations(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.get_conversation(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_conversation(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.search_conversations(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.search_conversations(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_contacts(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_contacts(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.get_contact(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_contact(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_companies(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_companies(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_articles(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_articles(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_admins(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_admins(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.add_internal_note(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.add_internal_note(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.reply_conversation(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.reply_conversation(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.update_conversation_state(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.update_conversation_state(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.tag_conversation(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.tag_conversation(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.create_or_update_contact(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.create_or_update_contact(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

return M
