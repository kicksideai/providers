-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Agent/MCP tool handlers for kickside/cloudflare.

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
        return tool_result.domain_error(result.error or ("Cloudflare API error (HTTP " .. tostring(result.status_code or "error") .. ")"), result)
    end
    return tool_result.ok(result)
end

local function dispatch(fn: (any, any, string?) -> (any?, error?), args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = fn(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.verify_token(args: any): (unknown, error?) return dispatch(service.verify_token, args) end
function M.list_accounts(args: any): (unknown, error?) return dispatch(service.list_accounts, args) end
function M.get_account(args: any): (unknown, error?) return dispatch(service.get_account, args) end
function M.list_r2_buckets(args: any): (unknown, error?) return dispatch(service.list_r2_buckets, args) end
function M.get_r2_bucket(args: any): (unknown, error?) return dispatch(service.get_r2_bucket, args) end
function M.create_r2_bucket(args: any): (unknown, error?) return dispatch(service.create_r2_bucket, args) end
function M.delete_r2_bucket(args: any): (unknown, error?) return dispatch(service.delete_r2_bucket, args) end
function M.get_r2_bucket_cors(args: any): (unknown, error?) return dispatch(service.get_r2_bucket_cors, args) end
function M.put_r2_bucket_cors(args: any): (unknown, error?) return dispatch(service.put_r2_bucket_cors, args) end
function M.delete_r2_bucket_cors(args: any): (unknown, error?) return dispatch(service.delete_r2_bucket_cors, args) end
function M.get_r2_bucket_lifecycle(args: any): (unknown, error?) return dispatch(service.get_r2_bucket_lifecycle, args) end
function M.put_r2_bucket_lifecycle(args: any): (unknown, error?) return dispatch(service.put_r2_bucket_lifecycle, args) end
function M.delete_r2_bucket_lifecycle(args: any): (unknown, error?) return dispatch(service.delete_r2_bucket_lifecycle, args) end
function M.get_r2_bucket_domains(args: any): (unknown, error?) return dispatch(service.get_r2_bucket_domains, args) end
function M.list_zones(args: any): (unknown, error?) return dispatch(service.list_zones, args) end
function M.get_zone(args: any): (unknown, error?) return dispatch(service.get_zone, args) end
function M.list_dns_records(args: any): (unknown, error?) return dispatch(service.list_dns_records, args) end
function M.get_dns_record(args: any): (unknown, error?) return dispatch(service.get_dns_record, args) end
function M.create_dns_record(args: any): (unknown, error?) return dispatch(service.create_dns_record, args) end
function M.update_dns_record(args: any): (unknown, error?) return dispatch(service.update_dns_record, args) end
function M.delete_dns_record(args: any): (unknown, error?) return dispatch(service.delete_dns_record, args) end
function M.purge_cache(args: any): (unknown, error?) return dispatch(service.purge_cache, args) end
function M.list_workers(args: any): (unknown, error?) return dispatch(service.list_workers, args) end
function M.list_kv_namespaces(args: any): (unknown, error?) return dispatch(service.list_kv_namespaces, args) end
function M.list_tunnels(args: any): (unknown, error?) return dispatch(service.list_tunnels, args) end

return M
