local ctx = require("ctx")
local transport = require("transport")
local output = require("output")
local tool_result = require("tool_result")

local DEFAULT_LIMIT = 25
local MAX_LIMIT = 100
local MAX_FILTERS = 6
local MAX_GET_PROPERTIES_URL_BYTES = 1500
local BATCH_PROPERTY_CHUNK = 100

type JsonValue = nil | boolean | number | string | { JsonValue } | { [string]: JsonValue }
type Query = { [string]: string | number }
type Property = { [string]: JsonValue }
type PropertyData = { results: { Property }? }
type ObjectRow = { properties: { [string]: JsonValue }? }
type ObjectPage = { results: { ObjectRow }? }
type Owner = { [string]: JsonValue }
type OwnerPage = { results: { Owner }? }
type Pipeline = { [string]: JsonValue }
type PipelinePage = { results: { Pipeline }?, next_after: string? }

type SearchFilter = {
    property: string?,
    operator: string?,
    value: string?,
    high_value: string?,
    values: { string }?,
}
type SearchSort = { property: string?, direction: string? }

type Args = {
    action: string,
    object_type: string?,
    object_id: string?,
    property_name: string?,
    query: string?,
    properties: { string }?,
    limit: number?,
    after: string?,
    filters: { SearchFilter }?,
    sort: SearchSort?,
}

-- HubSpot CRM search operators, grouped by the value fields each one needs.
local SINGLE_VALUE_OPERATORS = {
    EQ = true, NEQ = true, LT = true, LTE = true, GT = true, GTE = true,
    CONTAINS_TOKEN = true, NOT_CONTAINS_TOKEN = true,
}
local LIST_OPERATORS = { IN = true, NOT_IN = true }
local PRESENCE_OPERATORS = { HAS_PROPERTY = true, NOT_HAS_PROPERTY = true }
local OPERATOR_NAMES = "EQ, NEQ, LT, LTE, GT, GTE, BETWEEN, IN, NOT_IN, HAS_PROPERTY, NOT_HAS_PROPERTY, CONTAINS_TOKEN, NOT_CONTAINS_TOKEN"
local SORT_DIRECTIONS = { ASCENDING = true, DESCENDING = true }

local SUMMARY_PROPERTIES = {
    contacts = {"firstname", "lastname", "email", "hubspot_owner_id"},
    companies = {"name", "domain", "hubspot_owner_id"},
    deals = {"dealname", "dealstage", "amount", "closedate", "hubspot_owner_id"},
    tasks = {"hs_task_subject", "hs_task_status", "hs_timestamp", "hubspot_owner_id"},
    meetings = {"hs_meeting_title", "hs_timestamp", "hs_meeting_start_time", "hs_meeting_end_time", "hubspot_owner_id"},
    notes = {"hs_timestamp", "hubspot_owner_id"},
    emails = {"hs_email_subject", "hs_timestamp", "hubspot_owner_id"},
    calls = {"hs_call_title", "hs_call_status", "hs_timestamp", "hubspot_owner_id"},
}

-- The connection pinned on the trait when present; otherwise the transport auto-selects the
-- single HubSpot connection in scope.
local function connection_id(): string?
    local configured = ctx.get("connection_id")
    if type(configured) == "string" and configured ~= "" then return configured end
    return nil
end

local function clamp_limit(args: Args): number
    local n = tonumber(args.limit)
    if not n or n ~= n or n == math.huge or n == -math.huge then
        return DEFAULT_LIMIT
    end
    if n < 1 then n = 1 end
    if n > MAX_LIMIT then n = MAX_LIMIT end
    return math.floor(n)
end

local function parse_offset(raw: unknown): number
    local n = tonumber(raw)
    if not n or n ~= n or n == math.huge or n == -math.huge or n < 0 then
        return 0
    end
    return math.floor(n)
end

local function prop_list(args: Args): { string }?
    if type(args.properties) == "table" and #(args.properties :: { string }) > 0 then
        local out: { string } = {}
        for _, item in ipairs(args.properties :: { unknown }) do
            if type(item) == "string" and item ~= "" then out[#out + 1] = item end
        end
        if #out > 0 then return out end
    end
    return nil
end

local function props_csv(args: Args): string?
    local list = prop_list(args)
    if list then return table.concat(list, ",") end
    return nil
end

-- Reads one record across chunked POST /batch/read calls when the requested
-- property list would risk HTTP 414 URI Too Long on GET /objects/{type}/{id}.
local function batch_get_object(conn: unknown, ot: string, object_id: string, names: { string }): (unknown?, error?)
    local merged: { [string]: JsonValue }? = nil
    local merged_props: { [string]: JsonValue } = {}
    for start_idx = 1, #names, BATCH_PROPERTY_CHUNK do
        local chunk: { string } = {}
        for idx = start_idx, math.min(#names, start_idx + BATCH_PROPERTY_CHUNK - 1) do
            chunk[#chunk + 1] = names[idx]
        end
        local res, req_err = transport.batch_read_objects(conn, ot, { object_id }, chunk)
        if not res then return nil, req_err end
        if not res.success then return res, nil end
        local data = type(res.data) == "table" and (res.data :: { results: unknown? }) or {}
        local results = type(data.results) == "table" and (data.results :: { { [string]: JsonValue } }) or {}
        local row = results[1]
        if type(row) ~= "table" then
            if not merged then
                return { success = false, error = "not found", status_code = 404 }, nil
            end
        else
            if not merged then
                merged = {}
                for k, v in pairs(row) do
                    if k ~= "properties" then (merged :: { [string]: JsonValue })[k] = v end
                end
            end
            if type(row.properties) == "table" then
                for k, v in pairs(row.properties :: { [string]: JsonValue }) do
                    merged_props[k] = v
                end
            end
        end
    end
    if not merged then
        return { success = false, error = "not found", status_code = 404 }, nil
    end
    (merged :: { [string]: JsonValue }).properties = merged_props
    return { success = true, status_code = 200, data = merged }, nil
end

local function present(value: unknown): boolean
    return value ~= nil and tostring(value) ~= ""
end

-- Maps the tool's filters to one HubSpot AND filter group.
local function build_filter_groups(filters: unknown): (JsonValue?, string?)
    if filters == nil then return nil, nil end
    if type(filters) ~= "table" then return nil, "filters must be an array of filter objects" end
    local list = filters :: { SearchFilter }
    if #list == 0 then return nil, nil end
    if #list > MAX_FILTERS then return nil, "filters accepts at most " .. MAX_FILTERS .. " entries" end
    local out: { JsonValue } = {}
    for index, filter in ipairs(list) do
        local label = "filters[" .. index .. "]"
        if type(filter) ~= "table" then return nil, label .. " must be an object" end
        if type(filter.property) ~= "string" or filter.property == "" then
            return nil, label .. ".property is required"
        end
        local operator = filter.operator
        if type(operator) ~= "string" or not (SINGLE_VALUE_OPERATORS[operator] or LIST_OPERATORS[operator]
            or PRESENCE_OPERATORS[operator] or operator == "BETWEEN") then
            return nil, label .. ".operator must be one of: " .. OPERATOR_NAMES
        end
        local row: { [string]: JsonValue } = { propertyName = filter.property, operator = operator }
        if SINGLE_VALUE_OPERATORS[operator] then
            if not present(filter.value) then return nil, label .. ".value is required for " .. operator end
            row.value = tostring(filter.value)
        elseif operator == "BETWEEN" then
            if not present(filter.value) or not present(filter.high_value) then
                return nil, label .. ".value and high_value are required for BETWEEN"
            end
            row.value = tostring(filter.value)
            row.highValue = tostring(filter.high_value)
        elseif LIST_OPERATORS[operator] then
            if type(filter.values) ~= "table" or #(filter.values :: { string }) == 0 then
                return nil, label .. ".values must be a non-empty array for " .. operator
            end
            local values: { JsonValue } = {}
            for _, item in ipairs(filter.values :: { string }) do values[#values + 1] = tostring(item) end
            row.values = values
        end
        out[#out + 1] = row
    end
    return { { filters = out } }, nil
end

local function build_sorts(sort: unknown): (JsonValue?, string?)
    if sort == nil then return nil, nil end
    if type(sort) ~= "table" then return nil, "sort must be an object with property and direction" end
    local spec = sort :: SearchSort
    if type(spec.property) ~= "string" or spec.property == "" then return nil, "sort.property is required" end
    local direction = spec.direction
    if direction == nil or direction == "" then direction = "DESCENDING" end
    if type(direction) ~= "string" or not SORT_DIRECTIONS[direction] then
        return nil, "sort.direction must be ASCENDING or DESCENDING"
    end
    return { { propertyName = spec.property, direction = direction } }, nil
end

local function require_type(args: Args): (string?, string?)
    if not transport.is_object_type(args.object_type) then
        return nil, "object_type must be one of: contacts, companies, deals, tasks, meetings, notes, emails, calls"
    end
    return args.object_type :: string, nil
end

local function handler(args: Args): (unknown, error?)
    local conn, err = transport.connect(connection_id())
    if not conn then return nil, err end

    local action = args.action
    local result, request_err

    if action == "list_objects" then
        local ot, terr = require_type(args)
        if not ot then return tool_result.domain_error(terr) end
        local q: Query = { limit = clamp_limit(args) }
        if args.after and args.after ~= "" then q.after = args.after end
        local p = props_csv(args)
        q.properties = p or table.concat(SUMMARY_PROPERTIES[ot], ",")
        result, request_err = transport.list_objects(conn, ot, q)
    elseif action == "get_object" then
        local ot, terr = require_type(args)
        if not ot then return tool_result.domain_error(terr) end
        if not args.object_id or args.object_id == "" then return tool_result.domain_error("object_id required for get_object") end
        local names = prop_list(args)
        if not names then
            local definitions, definitions_err = transport.list_properties(conn, ot)
            if not definitions then return nil, definitions_err end
            if not definitions.success then return tool_result.domain_error(definitions.error, definitions) end
            local def_data = type(definitions.data) == "table" and (definitions.data :: PropertyData) or ({} :: PropertyData)
            names = {}
            for _, property in ipairs(def_data.results or {}) do
                if type(property.name) == "string" and property.name ~= "" then
                    names[#names + 1] = property.name :: string
                end
            end
        end
        local csv = table.concat(names :: { string }, ",")
        if #csv > MAX_GET_PROPERTIES_URL_BYTES then
            result, request_err = batch_get_object(conn, ot, args.object_id, names :: { string })
        else
            local q: Query = {}
            if csv ~= "" then q.properties = csv end
            result, request_err = transport.get_object(conn, ot, args.object_id, q)
        end
    elseif action == "search_objects" then
        local ot, terr = require_type(args)
        if not ot then return tool_result.domain_error(terr) end
        local body: { [string]: JsonValue } = { limit = clamp_limit(args) }
        if args.query and args.query ~= "" then body.query = args.query end
        if args.after and args.after ~= "" then body.after = args.after end
        body.properties = args.properties or SUMMARY_PROPERTIES[ot]
        local groups, ferr = build_filter_groups(args.filters)
        if ferr then return tool_result.domain_error(ferr) end
        if groups then body.filterGroups = groups end
        local sorts, serr = build_sorts(args.sort)
        if serr then return tool_result.domain_error(serr) end
        if sorts then body.sorts = sorts end
        result, request_err = transport.search_objects(conn, ot, body)
    elseif action == "get_property" then
        local ot, terr = require_type(args)
        if not ot then return tool_result.domain_error(terr) end
        if not args.property_name or args.property_name == "" then return tool_result.domain_error("property_name required for get_property") end
        result, request_err = transport.get_property(conn, ot, args.property_name)
    elseif action == "get_pipeline" then
        local ot, terr = require_type(args)
        if not ot then return tool_result.domain_error(terr) end
        if not args.object_id or args.object_id == "" then return tool_result.domain_error("object_id required for get_pipeline") end
        result, request_err = transport.get_pipeline(conn, ot, args.object_id)
    elseif action == "get_owner" then
        if not args.object_id or args.object_id == "" then return tool_result.domain_error("object_id required for get_owner") end
        result, request_err = transport.get_owner(conn, args.object_id)
    elseif action == "list_owners" then
        local q: Query = { limit = clamp_limit(args) }
        if args.after and args.after ~= "" then q.after = args.after end
        result, request_err = transport.list_owners(conn, q)
    elseif action == "list_pipelines" then
        local ot = type(args.object_type) == "string" and args.object_type or "deals"
        if ot == "" then ot = "deals" end
        local valid, terr = require_type({ object_type = ot } :: Args)
        if not valid then return tool_result.domain_error(terr) end
        result, request_err = transport.list_pipelines(conn, valid)
    elseif action == "list_properties" then
        local ot, terr = require_type(args)
        if not ot then return tool_result.domain_error(terr) end
        result, request_err = transport.list_properties(conn, ot)
    else
        return tool_result.domain_error("unknown action '" .. tostring(action) ..
            "'. Use: list_objects, get_object, search_objects, list_owners, list_pipelines, list_properties")
    end

    if not result then return nil, request_err end
    if not result.success then return tool_result.domain_error(result.error, result) end
    local data = result.data

    -- HubSpot answers every property definition at once; the tool pages them by
    -- offset (after) with compact property rows.
    if action == "list_properties" then
        local property_data = type(data) == "table" and (data :: PropertyData) or ({} :: PropertyData)
        local list = property_data.results or {}
        local out: { Property } = {}
        local offset = parse_offset(args.after)
        local limit = clamp_limit(args)
        local total = #list
        for index = offset + 1, math.min(total, offset + limit) do
            local property = list[index]
            out[#out + 1] = {name = property.name, label = property.label, type = property.type, fieldType = property.fieldType, groupName = property.groupName}
        end
        local next_after = offset + #out < total and tostring(offset + #out) or nil
        return tool_result.ok(output.sanitize({
            object_type = args.object_type,
            total = total,
            count = #out,
            after = tostring(offset),
            next_after = next_after,
            properties = out,
        }))
    end

    if action == "list_objects" or action == "search_objects" then
        local selected = args.properties or SUMMARY_PROPERTIES[args.object_type]
        local page = type(data) == "table" and (data :: ObjectPage) or ({} :: ObjectPage)
        for _, row in ipairs(page.results or {}) do
            local properties: { [string]: JsonValue } = {}
            for _, name in ipairs(selected) do properties[name] = (row.properties or {})[name] end
            row.properties = properties
        end
    elseif action == "list_owners" then
        local page = type(data) == "table" and (data :: OwnerPage) or ({} :: OwnerPage)
        local rows: { Owner } = {}
        for _, owner in ipairs(page.results or {}) do
            rows[#rows + 1] = {id = owner.id, firstName = owner.firstName, lastName = owner.lastName,
                email = owner.email, archived = owner.archived, createdAt = owner.createdAt, updatedAt = owner.updatedAt}
        end
        page.results = rows
    elseif action == "list_pipelines" then
        local page = type(data) == "table" and (data :: PipelinePage) or ({} :: PipelinePage)
        local rows: { Pipeline } = {}
        local source = page.results or {}
        local offset = parse_offset(args.after)
        local limit = clamp_limit(args)
        for index = offset + 1, math.min(#source, offset + limit) do
            local pipeline = source[index]
            rows[#rows + 1] = {id = pipeline.id, label = pipeline.label, displayOrder = pipeline.displayOrder,
                createdAt = pipeline.createdAt, updatedAt = pipeline.updatedAt, archived = pipeline.archived}
        end
        page.results = rows
        page.next_after = offset + #rows < #source and tostring(offset + #rows) or nil
    end
    return tool_result.ok(output.sanitize(data))
end

return { handler = handler }
