-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local base = require("base")
local ctx = require("ctx")
local service = require("service")
local types = require("types")

local M = {}
M.get_status = base.get_status
M.delete = base.delete

local function run(action: string, params: types.Object?, is_write: boolean?): (types.Result?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    local deadline = ctx.get("deadline")
    local result, rerr = service.new().run(
        action,
        type(params) == "table" and params or {},
        id,
        is_write == true,
        type(deadline) == "string" and deadline or nil
    )
    return result :: types.Result?, rerr
end

function M.test_connection(_args: unknown): (types.Result?, error?)
    local result, err = run("get_profile", {}, false)
    if not result then return nil, err end
    if not result.success then return result end
    return { success = true }
end

function M.discover_resources(args: types.Object?): (types.Object?, error?)
    local resources: { types.Object } = {}
    local folders_res, ferr = run("list_mail_folders", { limit = 50 }, false)
    if not folders_res then return nil, ferr end
    if not folders_res.success then return folders_res :: types.Object end
    local fdata = (folders_res.data or {}) :: { value: { { id: string?, displayName: string? } }? }
    for _, row in ipairs(fdata.value or {}) do
        if type(row.id) == "string" and row.id ~= "" then
            resources[#resources + 1] = {
                type = "outlook_folder",
                id = row.id,
                name = type(row.displayName) == "string" and row.displayName ~= "" and row.displayName or row.id,
            }
        end
    end
    local cal_res = run("list_calendars", { limit = 25 }, false)
    if cal_res and cal_res.success then
        local cdata = (cal_res.data or {}) :: { value: { { id: string?, name: string? } }? }
        for _, row in ipairs(cdata.value or {}) do
            if type(row.id) == "string" and row.id ~= "" then
                resources[#resources + 1] = {
                    type = "outlook_calendar",
                    id = row.id,
                    name = type(row.name) == "string" and row.name ~= "" and row.name or row.id,
                }
            end
        end
    end
    local drive_res = run("list_drive_items", { limit = 25 }, false)
    if drive_res and drive_res.success then
        local ddata = (drive_res.data or {}) :: { value: { { id: string?, name: string? } }? }
        for _, row in ipairs(ddata.value or {}) do
            if type(row.id) == "string" and row.id ~= "" then
                resources[#resources + 1] = {
                    type = "onedrive_item",
                    id = row.id,
                    name = type(row.name) == "string" and row.name ~= "" and row.name or row.id,
                }
            end
        end
    end
    return {
        success = true,
        resources = resources,
        next_cursor = folders_res.next_cursor,
        has_more = folders_res.has_more,
    }
end

-- Typed kickside.microsoft:client contract methods (all enforce actor READ/WRITE masks).
function M.run_read(args: types.Object?): (types.Result?, error?)
    local a = type(args) == "table" and (args :: types.Object) or {}
    if type(a.action) ~= "string" or a.action == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "action is required" })
    end
    return run(a.action :: string, type(a.params) == "table" and (a.params :: types.Object) or {}, false)
end

function M.run_write(args: types.Object?): (types.Result?, error?)
    local a = type(args) == "table" and (args :: types.Object) or {}
    if type(a.action) ~= "string" or a.action == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "action is required" })
    end
    return run(a.action :: string, type(a.params) == "table" and (a.params :: types.Object) or {}, true)
end

function M.get_profile(args: types.Object?): (types.Result?, error?) return run("get_profile", args, false) end
function M.list_mail_folders(args: types.Object?): (types.Result?, error?) return run("list_mail_folders", args, false) end
function M.list_messages(args: types.Object?): (types.Result?, error?) return run("list_messages", args, false) end
function M.get_message(args: types.Object?): (types.Result?, error?) return run("get_message", args, false) end
function M.list_calendars(args: types.Object?): (types.Result?, error?) return run("list_calendars", args, false) end
function M.list_events(args: types.Object?): (types.Result?, error?) return run("list_events", args, false) end
function M.get_event(args: types.Object?): (types.Result?, error?) return run("get_event", args, false) end
function M.list_drive_items(args: types.Object?): (types.Result?, error?) return run("list_drive_items", args, false) end
function M.search_drive(args: types.Object?): (types.Result?, error?) return run("search_drive", args, false) end
function M.get_drive_item(args: types.Object?): (types.Result?, error?) return run("get_drive_item", args, false) end
function M.send_mail(args: types.Object?): (types.Result?, error?) return run("send_mail", args, true) end
function M.create_draft(args: types.Object?): (types.Result?, error?) return run("create_draft", args, true) end
function M.move_message(args: types.Object?): (types.Result?, error?) return run("move_message", args, true) end
function M.create_event(args: types.Object?): (types.Result?, error?) return run("create_event", args, true) end
function M.update_event(args: types.Object?): (types.Result?, error?) return run("update_event", args, true) end
function M.delete_event(args: types.Object?): (types.Result?, error?) return run("delete_event", args, true) end

return M
