-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Describe, search, list and record reads. Salesforce applies the person's
-- sharing and field permissions; only described fields are asked for.
local soql = require("soql")
local failure = require("failure")

local M = {}

local PAGE = 25
local MAX_PAGE = 100
local MAX_OFFSET = 2000
local SEARCH_LIMIT = 20

-- Standard fields shown when the caller names none.
local DEFAULT_FIELDS: { [string]: { string } } = {
    Account = { "Name", "Website", "Phone", "Industry", "Type", "BillingCity", "BillingCountry", "NumberOfEmployees",
        "AnnualRevenue", "OwnerId", "CreatedDate", "LastModifiedDate" },
    Contact = { "FirstName", "LastName", "Email", "Phone", "MobilePhone", "Title", "Department", "AccountId",
        "OwnerId", "MailingCity", "MailingCountry", "CreatedDate", "LastModifiedDate" },
    Lead = { "FirstName", "LastName", "Company", "Email", "Phone", "Title", "Status", "LeadSource", "OwnerId",
        "CreatedDate", "LastModifiedDate" },
    Opportunity = { "Name", "Amount", "StageName", "Probability", "CloseDate", "IsClosed", "IsWon", "Type",
        "AccountId", "OwnerId", "CreatedDate", "LastModifiedDate" },
}

local function invalid(message: string): (nil, error)
    return nil, errors.new({ kind = errors.INVALID, message = message, details = { code = "invalid" } })
end

local function object_name(value: any): string?
    return type(value) == "string" and value:match("^%a[%w_]*$") or nil
end

local function describe(s: any, object: any): (any?, error?)
    if not object_name(object) then return invalid("Name an object, such as Account or Contact") end
    local data, err = s.data("/sobjects/" .. object .. "/describe")
    if not data then return nil, err end
    local by_name: { [string]: any } = {}
    for _, field in ipairs(data.fields) do by_name[field.name:lower()] = field end
    data.by_name = by_name
    return data, nil
end

local function visible_objects(s: any): (any?, error?)
    local data, err = s.data("/sobjects/")
    if not data then return nil, err end
    local by_name: { [string]: any } = {}
    for _, object in ipairs(data.sobjects) do
        if object.queryable then by_name[object.name] = object end
    end
    return by_name, nil
end

local function known(described: any, value: any): (any?, error?)
    local field = type(value) == "string" and described.by_name[value:lower()]
    if not field then
        return nil, failure.new("field_missing", "No field " .. tostring(value) .. " on " .. described.name
            .. " that you may see")
    end
    return field, nil
end

-- Drops the REST bookkeeping and keeps names of related records.
local function record(row: any): { [string]: any }
    local out: { [string]: any } = {}
    for key, value in pairs(row) do
        if key ~= "attributes" then
            out[key] = type(value) == "table" and value.attributes and record(value) or value
        end
    end
    return out
end

-- Owner and related names, for relationships whose target the person may see.
local function relations(described: any, visible: any, fields: { string }): { string }
    local out: { string } = {}
    for _, field_name in ipairs(fields) do
        local field = described.by_name[field_name:lower()]
        if field and field.type == "reference" and field.relationshipName then
            for _, target in ipairs(field.referenceTo or {}) do
                if visible[target] and (target == "User" or target == "Account" or target == "Contact") then
                    out[#out + 1] = field.relationshipName .. ".Name"
                    break
                end
            end
        end
    end
    return out
end

local function valid_next_records_url(url: any): string?
    if type(url) ~= "string" or url == "" then return nil end
    if url:find("[%c%s#\\]") or url:find("://", 1, true) or url:sub(1, 2) == "//" or url:find("@", 1, true) or url:find("..", 1, true) then
        return nil
    end
    if not url:match("^/services/data/v%d+%.%d+/query/[%w%-%._~%%]+$") then
        return nil
    end
    return url
end

-- Runs a query and follows the next-page link until `count` rows are read.
local function rows(s: any, text: string, count: integer): ({ any }?, error?)
    local page, err = s.data("/query/?q=" .. (text:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end)))
    local out: { any } = {}
    while page do
        for _, row in ipairs(page.records) do out[#out + 1] = record(row) end
        if page.done or #out >= count then return out, nil end
        local next_url = valid_next_records_url(page.nextRecordsUrl)
        if not next_url then
            return nil, failure.new("invalid", "Salesforce returned an invalid nextRecordsUrl")
        end
        page, err = s.get(next_url)
    end
    return nil, err
end

local function offset_of(cursor: any): integer?
    if cursor == nil or cursor == "" then return 0 end
    local offset = tonumber(cursor)
    if not offset or offset < 0 or offset ~= math.floor(offset) or offset > MAX_OFFSET then return nil end
    return math.floor(offset)
end

function M.describe(s: any, args: any): (any?, error?)
    if args.object == nil or args.object == "" then
        local objects, err = visible_objects(s)
        if not objects then return nil, err end
        local out: { any } = {}
        for name, object in pairs(objects) do
            out[#out + 1] = { name = name, label = object.label, custom = object.custom }
        end
        table.sort(out, function(a, b) return a.name < b.name end)
        return { objects = out }, nil
    end
    local described, err = describe(s, args.object)
    if not described then return nil, err end
    local fields: { any } = {}
    for _, field in ipairs(described.fields) do
        local values: { string }? = nil
        for _, item in ipairs(field.picklistValues or {}) do
            if item.active then
                values = values or {}
                values[#values + 1] = item.value
            end
        end
        fields[#fields + 1] = {
            name = field.name, label = field.label, type = field.type, custom = field.custom or nil,
            filterable = field.filterable, sortable = field.sortable, values = values,
            references = field.type == "reference" and field.referenceTo or nil,
            may_be_out_of_date = field.calculated or nil,
        }
    end
    return { object = described.name, label = described.label, fields = fields }, nil
end

local OPERATORS_WITH_LIST: { [string]: boolean } = { ["in"] = true }

function M.list(s: any, args: any): (any?, error?)
    local described, err = describe(s, args.object)
    if not described then return nil, err end

    local fields: { string } = { "Id" }
    local seen_fields: { [string]: boolean } = { id = true }
    local function add_field(name: string)
        local key = name:lower()
        if not seen_fields[key] then
            seen_fields[key] = true
            fields[#fields + 1] = name
        end
    end
    local asked = args.fields
    if type(asked) == "table" and #asked > 0 then
        for _, value in ipairs(asked) do
            local field, field_err = known(described, value)
            if not field then return nil, field_err end
            add_field(field.name)
        end
    else
        for _, value in ipairs(DEFAULT_FIELDS[described.name] or { "Name" }) do
            local field = described.by_name[value:lower()]
            if field then add_field(field.name) end
        end
    end

    local conditions: { any } = {}
    for _, filter in ipairs(args.filters or {}) do
        local field, field_err = known(described, filter.field)
        if not field then return nil, field_err end
        local operator = filter.operator
        local value = filter.value
        conditions[#conditions + 1] = { field = field, operator = operator, value = value,
            values = OPERATORS_WITH_LIST[operator] and filter.values or nil }
    end

    local order: { any } = {}
    if args.order_by ~= nil and args.order_by ~= "" then
        local field, field_err = known(described, args.order_by)
        if not field then return nil, field_err end
        order[#order + 1] = { field = field, descending = args.descending == true }
    end
    if not order[1] or order[1].field.name ~= "Id" then
        order[#order + 1] = { field = described.by_name.id, descending = false }
    end

    local limit = math.floor(math.max(1, math.min(MAX_PAGE, tonumber(args.limit) or PAGE))) :: integer
    local offset = offset_of(args.cursor)
    if not offset then return invalid("Narrow the list with a filter: it pages through " .. MAX_OFFSET .. " records") end

    local visible, visible_err = visible_objects(s)
    if not visible then return nil, visible_err end
    for _, relation in ipairs(relations(described, visible, fields)) do add_field(relation) end

    local text, build_err = soql.build({ object = described.name, fields = fields,
        where = #conditions > 0 and { all = conditions } or nil, order = order, limit = offset + limit + 1 })
    if not text then return nil, build_err end
    local found, read_err = rows(s, text, offset + limit + 1)
    if not found then return nil, read_err end

    local records: { any } = {}
    for index = offset + 1, math.min(#found, offset + limit) do records[#records + 1] = found[index] end
    local more = #found > offset + limit
    return { object = described.name, records = records, has_more = more,
        next_cursor = more and offset + limit <= MAX_OFFSET and tostring(offset + limit) or nil }, nil
end

local SEARCHED = { "Contact", "Lead", "Account" }

-- Conditions on the fields of one object that hold what the person typed; the
-- second result names typed values the object has no visible field for.
local function matches(described: any, args: any): ({ any }, { string })
    local all: { any } = {}
    local missing: { string } = {}
    local function either(term: string, pairs_: { any })
        local any_of: { any } = {}
        for _, pair in ipairs(pairs_) do
            local field = described.by_name[pair[1]]
            if field and field.filterable then
                any_of[#any_of + 1] = { field = field, operator = "contains", value = pair[2] }
            end
        end
        if #any_of == 0 then missing[#missing + 1] = term else all[#all + 1] = { any = any_of } end
    end
    if args.name then either("name", { { "name", args.name } }) end
    if args.email then either("email", { { "email", args.email } }) end
    if args.phone then either("phone", { { "phone", args.phone }, { "mobilephone", args.phone } }) end
    if args.domain then
        if described.name == "Account" then
            either("domain", { { "website", args.domain } })
        else
            either("domain", { { "email", "@" .. args.domain } })
        end
    end
    return all, missing
end

function M.search(s: any, args: any): (any?, error?)
    if not (args.name or args.email or args.phone or args.domain) then
        return invalid("Give a name, e-mail, phone or domain to search for")
    end
    local visible, visible_err = visible_objects(s)
    if not visible then return nil, visible_err end
    local objects: { string } = SEARCHED
    if args.object then
        if not object_name(args.object) then return invalid("Unknown object") end
        objects = { args.object }
    end

    local results: { any } = {}
    local skipped: { any } = {}
    for _, object in ipairs(objects) do
        if not visible[object] then
            skipped[#skipped + 1] = { object = object, reason = "not visible to you" }
        else
            local described, err = describe(s, object)
            if not described then return nil, err end
            local conditions, missing = matches(described, args)
            if #missing > 0 then
                skipped[#skipped + 1] = { object = object,
                    reason = "no field you may see holds the " .. table.concat(missing, " and ") }
            else
                local fields: { string } = { "Id" }
                local seen_fields: { [string]: boolean } = { id = true }
                local function add_field(name: string)
                    local key = name:lower()
                    if not seen_fields[key] then
                        seen_fields[key] = true
                        fields[#fields + 1] = name
                    end
                end
                for _, value in ipairs(DEFAULT_FIELDS[object] or { "Name" }) do
                    local field = described.by_name[value:lower()]
                    if field then add_field(field.name) end
                end
                for _, relation in ipairs(relations(described, visible, fields)) do add_field(relation) end
                local text, build_err = soql.build({ object = described.name, fields = fields, where = { all = conditions },
                    order = { { field = described.by_name.id, descending = false } }, limit = SEARCH_LIMIT + 1 })
                if not text then return nil, build_err end
                local found, read_err = rows(s, text, SEARCH_LIMIT + 1)
                if not found then return nil, read_err end
                local more = #found > SEARCH_LIMIT
                if more then table.remove(found) end
                results[#results + 1] = { object = described.name, records = found, has_more = more }
            end
        end
    end
    return { results = results, not_searched = #skipped > 0 and skipped or nil }, nil
end

function M.get(s: any, args: any): (any?, error?)
    local id = args.id
    if type(id) ~= "string" or not id:match("^%w+$") or (#id ~= 15 and #id ~= 18) then
        return invalid("A record id has 15 or 18 letters and digits")
    end
    local described, err = describe(s, args.object)
    if not described then return nil, err end
    local data, read_err = s.data("/sobjects/" .. described.name .. "/" .. id)
    if not data then return nil, read_err end
    local row = record(data)

    local visible, visible_err = visible_objects(s)
    if not visible then return nil, visible_err end
    local held: { string } = {}
    for _, field in ipairs(described.fields) do
        if field.type == "reference" and row[field.name] ~= nil then held[#held + 1] = field.name end
    end
    local names = relations(described, visible, held)
    if #names > 0 then
        local text, build_err = soql.build({ object = described.name, fields = names,
            where = { all = { { field = described.by_name.id, operator = "equals", value = id } } } })
        if not text then return nil, build_err end
        local found, query_err = rows(s, text, 1)
        if not found then return nil, query_err end
        for key, value in pairs(found[1] or {}) do row[key] = value end
    end
    return { object = described.name, record = row }, nil
end

return M
