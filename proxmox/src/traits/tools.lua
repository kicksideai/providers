-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Agent and MCP tool handlers for kickside/proxmox.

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
            result.error or ("Proxmox VE API error (HTTP " .. tostring(result.status_code or "error") .. ")"),
            result
        )
    end
    return tool_result.ok(result)
end

local function dispatch(fn: (any, any, string?) -> (any?, error?), args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = fn(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.cluster_status(args: any): (unknown, error?) return dispatch(service.get_cluster_status, args) end
function M.list_nodes(args: any): (unknown, error?) return dispatch(service.list_nodes, args) end
function M.get_node_status(args: any): (unknown, error?) return dispatch(service.get_node_status, args) end
function M.list_guests(args: any): (unknown, error?) return dispatch(service.list_guests, args) end
function M.get_guest(args: any): (unknown, error?) return dispatch(service.get_guest, args) end
function M.list_snapshots(args: any): (unknown, error?) return dispatch(service.list_snapshots, args) end
function M.list_storage(args: any): (unknown, error?) return dispatch(service.list_storage, args) end
function M.list_tasks(args: any): (unknown, error?) return dispatch(service.list_tasks, args) end
function M.get_task(args: any): (unknown, error?) return dispatch(service.get_task, args) end
function M.api_read(args: any): (unknown, error?) return dispatch(service.api_read, args) end
function M.guest_power(args: any): (unknown, error?) return dispatch(service.guest_power, args) end
function M.manage_snapshot(args: any): (unknown, error?) return dispatch(service.manage_snapshot, args) end
function M.clone_guest(args: any): (unknown, error?) return dispatch(service.clone_guest, args) end
function M.trigger_backup(args: any): (unknown, error?) return dispatch(service.trigger_backup, args) end
function M.stop_task(args: any): (unknown, error?) return dispatch(service.stop_task, args) end
function M.api_mutate(args: any): (unknown, error?) return dispatch(service.api_mutate, args) end

return M
