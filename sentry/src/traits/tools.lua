-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Agent/MCP tool handlers for kickside/sentry.

local ctx = require("ctx")
local service = require("service")
local tool_result = require("tool_result")

local M = {}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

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
        return tool_result.domain_error(result.error or ("Sentry API error (HTTP " .. tostring(result.status_code or "error") .. ")"), result)
    end
    return tool_result.ok(result)
end

function M.get_organization(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_organization(conn_id, deadline_str())
    return wrap_result(res, err)
end

function M.list_projects(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_projects(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_issues(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_issues(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.get_issue(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_issue(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.get_latest_event(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_latest_event(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_releases(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_releases(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.get_release_health(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_release_health(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_alert_rules(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_alert_rules(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.assign_issue(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.assign_issue(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.add_issue_comment(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.add_issue_comment(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.update_issue_status(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local st = trim(a.status):lower()
    if (st == "resolved" or st == "ignored") and a.confirm ~= true then
        return tool_result.domain_error("Explicit confirmation (confirm: true) is required to resolve or ignore a Sentry issue")
    end
    local res, err = service.update_issue_status(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.create_deploy(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.create_deploy(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

return M
