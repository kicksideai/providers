local base = require("base")
local service = require("service")
local ctx = require("ctx")
local types = require("types")
local M = {}
M.get_status = base.get_status
M.delete = base.delete
local function run(action: string, params: types.Object): (types.Result?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    local deadline = ctx.get("deadline")
    return service.new().run(action, params, id, false, type(deadline) == "string" and deadline or nil)
end
function M.test_connection(_args: unknown): (types.Result?, error?)
    local result, err = run(service.config.health_action, {})
    if not result then return nil, err end
    if not result.success then return result end
    return {success = true}
end
function M.discover_resources(args: types.Object?): (types.Object?, error?)
    local params: types.Object = {}
    for key, value in pairs(service.config.discovery_params or {}) do params[key] = value end
    local parent_id: string? = nil
    if args and args.parent_id ~= nil and args.parent_id ~= "" then
        if type(args.parent_id) ~= "string" or (args.parent_id :: string):find("%c") ~= nil then
            return nil, errors.new({kind = errors.INVALID, message = "parent_id must be a valid Dropbox folder path or id"})
        end
        local pid = args.parent_id :: string
        if pid == "/" then
            params.path = ""
        elseif pid:sub(1, 1) ~= "/" and pid:sub(1, 3) ~= "id:" and pid:sub(1, 3) ~= "ns:" then
            return nil, errors.new({kind = errors.INVALID, message = "parent_id must start with '/', 'id:', or 'ns:'"})
        else
            parent_id = pid
            params.path = pid
        end
    end
    local action = service.config.discovery_action
    if args and args.cursor then action = "continue_list_folder"; params = {cursor = args.cursor} end
    local result, err = run(action, params)
    if not result then return nil, err end
    if not result.success then return result :: types.Object end
    local data = (result.data or {}) :: types.Object
    local rows = (data.entries or {}) :: {types.Object}
    local resources: {types.Object} = {}
    for _, row in ipairs(rows) do
        local label = row.name
        if type(label) ~= "string" or label == "" then label = tostring(row.id or "Resource") end
        local tag = tostring(row[".tag"] or "file")
        resources[#resources + 1] = {
            type = "dropbox_" .. tag,
            id = row.id,
            name = label,
            parent_id = parent_id,
            selectable = true,
            drillable = tag == "folder",
        }
    end
    return {success = true, resources = resources, next_cursor = result.next_cursor, has_more = result.has_more}
end
return M
