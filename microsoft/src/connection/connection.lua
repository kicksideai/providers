-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local base = require("base")
local ctx = require("ctx")
local service = require("service")
local types = require("types")

local M = {}
M.get_status = base.get_status
M.delete = base.delete

local function run(action: string, params: types.Object): (types.Result?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    local deadline = ctx.get("deadline")
    local result, rerr = service.new().run(action, params, id, false, type(deadline) == "string" and deadline or nil)
    return result :: types.Result?, rerr
end

function M.test_connection(_args: unknown): (types.Result?, error?)
    local result, err = run("get_profile", {})
    if not result then return nil, err end
    if not result.success then return result end
    return { success = true }
end

function M.discover_resources(args: types.Object?): (types.Object?, error?)
    local resources: { types.Object } = {}
    local folders_res, ferr = run("list_mail_folders", { limit = 50 })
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
    local cal_res = run("list_calendars", { limit = 25 })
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
    local drive_res = run("list_drive_items", { limit = 25 })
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

return M
