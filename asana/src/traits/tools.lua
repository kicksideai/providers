-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Agent and MCP tool handlers for kickside/asana.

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
            result.error or ("Asana API error (HTTP " .. tostring(result.status_code or "error") .. ")"),
            result
        )
    end
    return tool_result.ok(result)
end

function M.get_me(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_me(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_workspaces(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_workspaces(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_projects(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_projects(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.get_project(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_project(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_sections(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_sections(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_tasks(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_tasks(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.search_tasks(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.search_tasks(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.get_task(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_task(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_task_stories(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_task_stories(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_users(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_users(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_tags(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_tags(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.create_task(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.create_task(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.update_task(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.update_task(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.add_comment(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.add_comment(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.add_task_to_project_section(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.add_task_to_project_section(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

return M
