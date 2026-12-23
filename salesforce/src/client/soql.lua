-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Every query the module sends is built here, in these forms only:
--   SELECT fields with one level of parent FROM one object
--   WHERE = != < <= > >= LIKE IN joined by AND or OR in brackets
--   ORDER BY fields ASC or DESC; LIMIT
-- Object and field names come from describe; values are written by field type.
local M = {}

local function invalid(message: string): (nil, error)
    return nil, errors.new({ kind = errors.INVALID, message = message })
end

local ESCAPES: { [string]: string } = {
    ["\\"] = "\\\\", ["'"] = "\\'", ["\""] = "\\\"", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t",
    ["\b"] = "\\b", ["\f"] = "\\f",
}

local function escape(value: string): string
    return (value:gsub("[\\'\"\n\r\t\b\f]", ESCAPES))
end

local function name(value: any): string?
    return type(value) == "string" and value:match("^[%a_][%w_]*$") or nil
end

local TEXT: { [string]: boolean } = {
    id = true, reference = true, string = true, email = true, phone = true, url = true, picklist = true,
    multipicklist = true, combobox = true, textarea = true, encryptedstring = true,
}
local NUMBER: { [string]: boolean } = { int = true, double = true, currency = true, percent = true }

local function literal(kind: string, value: any): (string?, error?)
    if value == nil then return "null", nil end
    if TEXT[kind] then
        if type(value) ~= "string" then return invalid("This field takes text") end
        return "'" .. escape(value) .. "'", nil
    end
    if NUMBER[kind] then
        local number = tonumber(value)
        if not number or number ~= number or math.abs(number) > 1e18 then return invalid("This field takes a number") end
        if number == math.floor(number) then return string.format("%d", math.floor(number)), nil end
        return (string.format("%.10f", number):gsub("0+$", "")), nil
    end
    if kind == "boolean" then
        if value == true or value == "true" then return "true", nil end
        if value == false or value == "false" then return "false", nil end
        return invalid("This field takes true or false")
    end
    local text = type(value) == "string" and value or ""
    if kind == "date" then
        if not text:match("^%d%d%d%d%-%d%d%-%d%d$") then return invalid("This field takes a date, YYYY-MM-DD") end
        return text, nil
    end
    if kind == "datetime" then
        local rest = text:match("^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%d(.*)$")
        if rest then rest = rest:gsub("^%.%d+", "") end
        if rest ~= "Z" and not (rest and rest:match("^[+-]%d%d:%d%d$")) then
            return invalid("This field takes a time such as 2026-01-31T09:00:00Z")
        end
        return text, nil
    end
    return invalid("Fields of type " .. kind .. " cannot be filtered")
end

local COMPARE: { [string]: string } = {
    equals = "=", not_equals = "!=", less_than = "<", at_most = "<=", greater_than = ">", at_least = ">=",
}

local function condition(node: any): (string?, error?)
    local joiner = node.all and " AND " or node.any and " OR "
    if joiner then
        local parts: { string } = {}
        for _, child in ipairs(node.all or node.any) do
            local text, err = condition(child)
            if not text then return nil, err end
            parts[#parts + 1] = (child.all or child.any) and "(" .. text .. ")" or text
        end
        if #parts == 0 then return invalid("A filter group needs a condition") end
        return table.concat(parts, joiner), nil
    end

    local field = node.field
    if not field or not name(field.name) then return invalid("Unknown field") end
    if not field.filterable then return invalid(field.name .. " cannot be filtered") end
    local operator = node.operator
    if operator == "contains" or operator == "starts_with" then
        if not TEXT[field.type] or field.type == "id" or field.type == "reference" or type(node.value) ~= "string" then
            return invalid(operator .. " needs a text field and text")
        end
        local pattern = escape(node.value):gsub("[%%_]", "\\%0")
        return field.name .. " LIKE '" .. (operator == "contains" and "%" or "") .. pattern .. "%'", nil
    end
    if operator == "in" then
        if type(node.values) ~= "table" or #node.values == 0 or #node.values > 100 then
            return invalid("in takes 1 to 100 values")
        end
        local parts: { string } = {}
        for _, value in ipairs(node.values) do
            local text, err = literal(field.type, value)
            if not text then return nil, err end
            parts[#parts + 1] = text
        end
        return field.name .. " IN (" .. table.concat(parts, ", ") .. ")", nil
    end
    local symbol = COMPARE[operator]
    if not symbol then return invalid("Unknown operator " .. tostring(operator)) end
    if node.value == nil and operator ~= "equals" and operator ~= "not_equals" then
        return invalid(operator .. " needs a value")
    end
    local text, err = literal(field.type, node.value)
    if not text then return nil, err end
    return field.name .. " " .. symbol .. " " .. text, nil
end

-- query: { object, fields = {"Name", "Owner.Name"}, where?, order = {{field, descending}}, limit }
function M.build(query: any): (string?, error?)
    if not name(query.object) then return invalid("Unknown object") end
    local fields: { string } = {}
    for _, field in ipairs(query.fields) do
        local parent, child = tostring(field):match("^([%w_]+)%.([%w_]+)$")
        if not (name(field) or (name(parent) and name(child))) then return invalid("Unknown field " .. tostring(field)) end
        fields[#fields + 1] = field
    end
    if #fields == 0 then return invalid("No field to read") end
    local text = "SELECT " .. table.concat(fields, ", ") .. " FROM " .. query.object
    if query.where then
        local where, err = condition(query.where)
        if not where then return nil, err end
        text = text .. " WHERE " .. where
    end
    local order: { string } = {}
    for _, item in ipairs(query.order or {}) do
        if not name(item.field.name) or not item.field.sortable then return invalid("Cannot order by this field") end
        order[#order + 1] = item.field.name .. (item.descending and " DESC" or " ASC")
    end
    if #order > 0 then text = text .. " ORDER BY " .. table.concat(order, ", ") end
    if query.limit then text = text .. " LIMIT " .. string.format("%d", query.limit) end
    return text, nil
end

return M
