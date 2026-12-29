local base = require("base")
local service = require("service")
local ctx = require("ctx")
local types = require("types")
local M = {}
M._base = base
M._service = service
M.get_status = base.get_status
M.delete = base.delete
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
function M.discover_resources(args: types.Object?): (types.Object?, error?)
    local params: types.Object = {}
    for key, value in pairs(M._service.config.discovery_params or {}) do params[key] = value end
    if args and args.cursor then
        local cursor_key = "after"
        params[cursor_key] = args.cursor
    end
    local action = M._service.config.discovery_action
    local result, err = run(action, params)
    if not result then return nil, err end
    if not result.success then return result :: types.Object end
    local data: types.Object = type(result.data) == "table" and (result.data :: types.Object) or {}
    local rows: {types.Object} = type(data.nodes) == "table" and (data.nodes :: {types.Object}) or {}
    local resources: {types.Object} = {}
    for _, row in ipairs(rows) do
        if type(row) == "table" then
            local label = row.name
            if type(label) ~= "string" or label == "" then label = tostring(row.id or "Resource") end
            resources[#resources + 1] = {type = "linear_team", id = row.id, name = label, selectable = true}
        end
    end
    return {success = true, resources = resources, next_cursor = result.next_cursor, has_more = result.has_more}
end
return M
