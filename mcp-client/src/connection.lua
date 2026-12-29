local base = require("base")
local broker = require("broker")
local catalog = require("catalog")
local M = {}

function M.get_status(args: any): (any?, error?) return base.get_status(args) end

function M.test_connection(_args: any): (any?, error?)
    local component_id, err = base.component_id()
    if not component_id then return nil, err end
    local count = 0
    local list_err = catalog.each_page(function(cursor: string?): (any?, error?)
        return broker.request(component_id, "list_tools", {cursor = cursor})
    end, function(page)
        count = count + #page.tools
    end)
    if list_err then return nil, list_err end
    return {success = true, details = {tool_count = count}}
end

function M.discover_resources(args: any): (any?, error?)
    local page, err = M.list_tools(args)
    if err then return nil, err end
    local resources = {}
    for _, tool in ipairs(page.tools) do
        resources[#resources + 1] = {type = "mcp_tool", id = tool.name, name = tool.name,
            selectable = true, drillable = false}
    end
    return {success = true, resources = resources, next_cursor = page.next_cursor}
end

function M.list_tools(args: any): (any?, error?)
    args = type(args) == "table" and args or {}
    if args.cursor ~= nil and (type(args.cursor) ~= "string" or args.cursor == "") then
        return nil, errors.new({kind = errors.INVALID, message = "cursor must be a nonempty provider token"})
    end
    local fields: { string } = {}
    if args.fields ~= nil then
        if type(args.fields) ~= "table" then
            return nil, errors.new({kind = errors.INVALID, message = "fields must be an array of strings"})
        end
        local raw_fields = args.fields :: { [any]: any }
        local count = #raw_fields
        for i = 1, count do
            local field = raw_fields[i]
            if type(field) ~= "string" or field == "" then
                return nil, errors.new({kind = errors.INVALID, message = "fields must contain only non-empty strings"})
            end
            fields[i] = field
        end
        for k in pairs(raw_fields) do
            if type(k) ~= "number" or k < 1 or k > count or math.floor(k) ~= k then
                return nil, errors.new({kind = errors.INVALID, message = "fields must be an array of strings"})
            end
        end
    end
    local component_id, err = base.component_id()
    if not component_id then return nil, err end
    local page, list_err = broker.request(component_id, "list_tools", {cursor = args.cursor})
    if list_err then return nil, list_err end
    local rows = {}
    for _, tool in ipairs(page.tools) do
        local row: any = {name = tool.name, title = tool.title}
        for _, field in ipairs(fields) do
            if field == "*" then
                for key, value in pairs(tool) do row[key] = value end
            else row[field] = tool[field] end
        end
        rows[#rows + 1] = row
    end
    return {tools = rows, next_cursor = page.next_cursor}
end

function M.call_tool(args: any): (any?, error?)
    args = type(args) == "table" and args or {}
    local component_id, err = base.component_id()
    if not component_id then return nil, err end
    return broker.request(component_id, "call_tool", { name = args.name, arguments = args.arguments or {} })
end

function M.delete(_args: any): (any?, error?) return base.delete() end
return M
