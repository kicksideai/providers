-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Domain-scoped read-only Microsoft 365 tool handlers (Mail, Calendar, OneDrive).
-- Each handler enforces its own strict action allowlist BEFORE resolving credentials.
local ctx = require("ctx")
local service = require("service")
local tool_result = require("tool_result")

local MAIL_ACTIONS: { [string]: boolean } = {
    get_profile = true,
    list_mail_folders = true,
    list_messages = true,
    search_messages = true,
    get_message = true,
    list_attachments = true,
}

local CALENDAR_ACTIONS: { [string]: boolean } = {
    get_profile = true,
    list_calendars = true,
    list_events = true,
    get_event = true,
}

local FILES_ACTIONS: { [string]: boolean } = {
    get_profile = true,
    list_drive_items = true,
    search_drive = true,
    get_drive_item = true,
}

local function dispatch(allowed: { [string]: boolean }, domain_name: string, args: { action: string, params: { [string]: unknown } }): (unknown, error?)
    if type(args) ~= "table" or type(args.action) ~= "string" then
        return tool_result.domain_error("action is required")
    end
    if type(args.params) ~= "table" then
        return tool_result.domain_error("params object is required")
    end
    for key in pairs(args) do
        if key ~= "action" and key ~= "params" then
            return tool_result.domain_error("Unexpected argument: " .. tostring(key))
        end
    end
    if not allowed[args.action] then
        return tool_result.domain_error("action '" .. args.action .. "' is not permitted for Microsoft 365 " .. domain_name .. " Reader")
    end
    local selected, deadline = ctx.get("connection_id"), ctx.get("deadline")
    local result, err = service.new().run(
        args.action,
        args.params,
        type(selected) == "string" and selected or nil,
        false,
        type(deadline) == "string" and deadline or nil
    )
    if not result then
        if errors.is(err, errors.INVALID) then return tool_result.domain_error(tostring(err)) end
        return nil, err
    end
    if not result.success then return tool_result.domain_error(result.error, result) end
    return tool_result.ok(result)
end

local M = {}

function M.mail_handler(args: { action: string, params: { [string]: unknown } }): (unknown, error?)
    return dispatch(MAIL_ACTIONS, "Mail", args)
end

function M.calendar_handler(args: { action: string, params: { [string]: unknown } }): (unknown, error?)
    return dispatch(CALENDAR_ACTIONS, "Calendar", args)
end

function M.files_handler(args: { action: string, params: { [string]: unknown } }): (unknown, error?)
    return dispatch(FILES_ACTIONS, "OneDrive", args)
end

return M
