-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Agent/MCP tool handlers for kickside/whatsapp.

local ctx = require("ctx")
local service = require("service")
local tool_result = require("tool_result")

local M = {}

local function resolve_connection(args: any): (string?, string?)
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
            result.error or ("WhatsApp Cloud API error (HTTP " .. tostring(result.status_code or "error") .. ")"),
            result
        )
    end
    return tool_result.ok(result)
end

function M.get_phone_profile(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_phone_profile(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_phone_numbers(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_phone_numbers(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.list_templates(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.list_templates(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.get_template(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_template(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.get_media_metadata(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = service.get_media_metadata(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.send_text(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return tool_result.domain_error("Explicit confirmation (confirm: true) is required to send a WhatsApp text message")
    end
    local res, err = service.send_text(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.send_template(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return tool_result.domain_error("Explicit confirmation (confirm: true) is required to send a WhatsApp template message")
    end
    local res, err = service.send_template(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.send_media(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return tool_result.domain_error("Explicit confirmation (confirm: true) is required to send a WhatsApp media message")
    end
    local res, err = service.send_media(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.mark_read(args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return tool_result.domain_error("Explicit confirmation (confirm: true) is required to mark a WhatsApp message as read")
    end
    local res, err = service.mark_read(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

return M
