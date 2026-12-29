-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Agent/MCP tool handlers for kickside/twilio.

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
            result.error or ("Twilio API error (HTTP " .. tostring(result.status_code or "error") .. ")"),
            result
        )
    end
    return tool_result.ok(result)
end

function M.get_account(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_account(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_messages(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_messages(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.get_message(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_message(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_calls(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_calls(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.get_call(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_call(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_phone_numbers(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_phone_numbers(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_verify_services(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_verify_services(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.send_sms(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return tool_result.domain_error("Explicit confirmation (confirm: true) is required to send SMS via Twilio")
    end
    local res, err = service.send_sms(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.start_verification(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return tool_result.domain_error("Explicit confirmation (confirm: true) is required to start a Twilio verification")
    end
    local res, err = service.start_verification(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.check_verification(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return tool_result.domain_error("Explicit confirmation (confirm: true) is required to check a Twilio verification code")
    end
    local res, err = service.check_verification(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.cancel_call(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return tool_result.domain_error("Explicit confirmation (confirm: true) is required to cancel or complete a Twilio call")
    end
    local res, err = service.cancel_call(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

return M
