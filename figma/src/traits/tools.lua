-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Agent/MCP tool handlers for kickside/figma.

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
            result.error or ("Figma API error (HTTP " .. tostring(result.status_code or "error") .. ")"),
            result
        )
    end
    return tool_result.ok(result)
end

-- ─── Read-only tools ────────────────────────────────────────────────────

function M.get_me(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_me(conn_id, deadline_str())
    return wrap_result(res, err)
end

function M.list_team_projects(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_team_projects(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_project_files(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_project_files(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.get_file(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_file(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.get_file_nodes(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_file_nodes(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.get_file_metadata(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_file_metadata(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_file_comments(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_file_comments(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_file_versions(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_file_versions(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_team_components(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_team_components(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.get_file_images(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_file_images(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

-- ─── Approval-gated write tools ─────────────────────────────────────────

function M.post_comment(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return tool_result.domain_error("Explicit confirmation (confirm: true) is required to post a Figma comment")
    end
    local res, err = service.post_comment(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.delete_comment(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return tool_result.domain_error("Explicit confirmation (confirm: true) is required to delete a Figma comment")
    end
    local res, err = service.delete_comment(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.add_comment_reaction(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return tool_result.domain_error("Explicit confirmation (confirm: true) is required to add a Figma comment reaction")
    end
    local res, err = service.add_comment_reaction(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

return M
