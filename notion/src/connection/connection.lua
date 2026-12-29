-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local base = require("base")
local service = require("service")
local ctx = require("ctx")
local types = require("types")
local M = {}
M.get_status = base.get_status
M.delete = base.delete
local function run(action: string, params: types.Object?, is_write: boolean?): (types.Result?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    local deadline = ctx.get("deadline")
    return service.new().run(
        action,
        type(params) == "table" and params or {},
        id,
        is_write == true,
        type(deadline) == "string" and deadline or nil
    )
end
function M.test_connection(_args: unknown): (types.Result?, error?)
    local result, err = run(service.config.health_action, {}, false)
    if not result then return nil, err end
    if not result.success then return result end
    return {success = true}
end
function M.discover_resources(args: types.Object?): (types.Object?, error?)
    local params: types.Object = {}
    for key, value in pairs(service.config.discovery_params or {}) do params[key] = value end
    if args and args.cursor then
        local cursor_key = "start_cursor"
        params[cursor_key] = args.cursor
    end
    local action = service.config.discovery_action
    local result, err = run(action, params, false)
    if not result then return nil, err end
    if not result.success then return result :: types.Object end
    local data = (result.data or {}) :: types.Object
    local rows = (data.results or {}) :: {types.Object}
    local resources: {types.Object} = {}
    for _, row in ipairs(rows) do
        local label = row.name
        local title = row.title
        if type(label) ~= "string" and type(title) == "table" then
            local parts: {string} = {}
            for _, text in ipairs(title :: {types.Object}) do
                local content = text.plain_text
                if type(content) ~= "string" and type(text.text) == "table" then content = (text.text :: types.Object).content end
                if type(content) == "string" then parts[#parts + 1] = content end
            end
            label = table.concat(parts)
        end
        if type(label) ~= "string" or label == "" then label = tostring(row.id or "Resource") end
        resources[#resources + 1] = {type = "notion_" .. tostring(row.object or "page"), id = row.id, name = label}
    end
    return {success = true, resources = resources, next_cursor = result.next_cursor, has_more = result.has_more}
end

-- Typed kickside.notion:client contract methods (enforce actor READ/WRITE masks).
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

function M.search(args: types.Object?): (types.Result?, error?) return run("search", args, false) end
function M.get_page(args: types.Object?): (types.Result?, error?) return run("get_page", args, false) end
function M.get_page_markdown(args: types.Object?): (types.Result?, error?) return run("get_page_markdown", args, false) end
function M.query_data_source(args: types.Object?): (types.Result?, error?) return run("query_data_source", args, false) end
function M.list_block_children(args: types.Object?): (types.Result?, error?) return run("list_block_children", args, false) end
function M.create_page(args: types.Object?): (types.Result?, error?) return run("create_page", args, true) end
function M.update_page(args: types.Object?): (types.Result?, error?) return run("update_page", args, true) end
function M.update_page_markdown(args: types.Object?): (types.Result?, error?) return run("update_page_markdown", args, true) end
function M.append_block_children(args: types.Object?): (types.Result?, error?) return run("append_block_children", args, true) end
function M.create_comment(args: types.Object?): (types.Result?, error?) return run("create_comment", args, true) end

return M
