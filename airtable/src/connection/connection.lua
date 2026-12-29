local base = require("base")
local service = require("service")
local ctx = require("ctx")
local types = require("types")
local M = {}
M.get_status = base.get_status
M.delete = base.delete
M._base = base
M._service = service

local function run(action: string, params: types.Object): (types.Result?, error?)
    local id, err = M._base.component_id()
    if not id then return nil, err end
    local deadline = ctx.get("deadline")
    return M._service.new().run(action, params, id, false, type(deadline) == "string" and deadline or nil)
end

function M.test_connection(_args: unknown): (types.Result?, error?)
    local result, err = run(M._service.config.health_action, {})
    if not result then return nil, err end
    if not result.success then return result end
    return {success = true}
end

local function label_of(row: types.Object): string
    local label = row.name
    if type(label) == "string" and label ~= "" then return label end
    return tostring(row.id or "Resource")
end

function M.discover_resources(args: types.Object?): (types.Object?, error?)
    local a = type(args) == "table" and (args :: types.Object) or {}
    local parent_id = type(a.parent_id) == "string" and a.parent_id ~= "" and (a.parent_id :: string)
        or (type(a.base_id) == "string" and a.base_id ~= "" and (a.base_id :: string) or nil)
    if parent_id then
        local result, err = run("list_tables", { base_id = parent_id })
        if not result then return nil, err end
        if not result.success then return result :: types.Object end
        local data = type(result.data) == "table" and (result.data :: types.Object) or {}
        local rows = type(data.tables) == "table" and (data.tables :: {types.Object}) or {}
        local resources: {types.Object} = {}
        for _, row in ipairs(rows) do
            if type(row) == "table" then
                resources[#resources + 1] = {
                    type = "airtable_table",
                    id = row.id,
                    name = label_of(row),
                    parent_id = parent_id,
                    selectable = true,
                    drillable = false,
                }
            end
        end
        return {success = true, resources = resources, has_more = false}
    end

    local params: types.Object = {}
    for key, value in pairs(M._service.config.discovery_params or {}) do params[key] = value end
    if type(a.cursor) == "string" and a.cursor ~= "" then
        params["offset"] = a.cursor
    end
    local action = M._service.config.discovery_action
    local result, err = run(action, params)
    if not result then return nil, err end
    if not result.success then return result :: types.Object end
    local data = type(result.data) == "table" and (result.data :: types.Object) or {}
    local rows = type(data.bases) == "table" and (data.bases :: {types.Object}) or {}
    local resources: {types.Object} = {}
    for _, row in ipairs(rows) do
        if type(row) == "table" then
            resources[#resources + 1] = {
                type = "airtable_base",
                id = row.id,
                name = label_of(row),
                selectable = true,
                drillable = true,
            }
        end
    end
    local has_more = result.has_more == true or (type(result.next_cursor) == "string" and result.next_cursor ~= "")
    return {success = true, resources = resources, next_cursor = result.next_cursor, has_more = has_more}
end
return M
