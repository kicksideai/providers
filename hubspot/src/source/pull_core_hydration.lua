local config = require("config")

local M = {}

type Properties = { [string]: unknown }
type Row = { id: unknown, properties: Properties? }
type Config = { connection_id: string? }
type Result = { success: boolean?, data: unknown?, error: unknown? }
type Connection = { component_id: unknown }
type Transport = {
    list_properties: fun(Connection, string): (Result?, unknown?),
    batch_read_objects: fun(Connection, string, { string }, { string }, config.PageEvidence?): (Result?, unknown?),
}

local function trim(value: unknown): string
    if type(value) ~= "string" then return "" end
    return value:gsub("^%s+", ""):gsub("%s+$", "")
end

local function slice(values: { string }, first: number, last: number): { string }
    local out: { string } = {}
    for index = first, math.min(last, #values) do out[#out + 1] = values[index] end
    return out
end

function M.hydrate(tp: Transport, conn: Connection, object_type: string, source_config: Config, rows: { Row }, evidence: config.PageEvidence)
    local mirror, config_err = config.mirrors_all_properties(source_config, object_type)
    if config_err then return nil, config_err end
    if not mirror then return rows, nil end
    if type(tp.list_properties) ~= "function" or type(tp.batch_read_objects) ~= "function" then
        return nil, { success=false, error="HubSpot full-property mirror requires property discovery and batch read support" }
    end

    local schema, schema_err = tp.list_properties(conn, object_type)
    if schema_err then return nil, schema_err end
    if type(schema) ~= "table" or schema.success ~= true then return nil, schema end
    local schema_data = type(schema.data) == "table" and schema.data :: { results: unknown } or {}
    local definitions = type(schema_data.results) == "table" and schema_data.results :: { Properties } or {}
    local property_names: { string } = {}
    local requested: { [string]: boolean } = {}
    for _, definition in ipairs(definitions) do
        local name = trim(definition.name)
        if name ~= "" then
            property_names[#property_names + 1] = name
            requested[name] = true
        end
    end
    table.sort(property_names)

    local row_index: { [string]: integer } = {}
    local ids: { string } = {}
    for i, row in ipairs(rows) do
        local id = trim(tostring(row.id or ""))
        if id ~= "" then row_index[id], ids[#ids + 1] = i, id end
    end
    if #ids == 0 or #property_names == 0 then return rows, nil, requested end

    for id_start = 1, #ids, 100 do
        local id_chunk = slice(ids, id_start, id_start + 99)
        for property_start = 1, #property_names, 100 do
            local property_chunk = slice(property_names, property_start, property_start + 99)
            local batch_evidence: config.PageEvidence = {}
            local batch, batch_err = tp.batch_read_objects(conn, object_type, id_chunk, property_chunk, batch_evidence)
            if batch_err then return nil, batch_err end
            if type(batch) ~= "table" or batch.success ~= true then return nil, batch end
            local batch_data = type(batch.data) == "table" and batch.data :: Properties or {}
            if batch_data.status ~= "COMPLETE" or (tonumber(batch_data.numErrors) or 0) > 0
                or (type(batch_data.errors) == "table" and next(batch_data.errors :: Properties) ~= nil) then
                return nil, { success = false, error = "HubSpot property batch did not complete successfully" }
            end
            local results = type(batch_data.results) == "table" and batch_data.results :: { Row } or {}
            local received: { [string]: boolean } = {}
            for i, result in ipairs(results) do
                local id = trim(tostring(result.id or ""))
                local index = row_index[id]
                if index and type(result.properties) == "table" then
                    local target = rows[index]
                    received[id] = true
                    target.properties = target.properties or {}
                    local observed = evidence[index] or {}
                    evidence[index] = observed
                    for _, name in ipairs(property_chunk) do
                        if batch_evidence[i] and batch_evidence[i][name] then
                            observed[name] = true
                        elseif result.properties[name] == nil and target.properties[name] ~= nil then
                            observed[name] = false
                        else
                            observed[name] = nil
                        end
                    end
                    for name, value in pairs(result.properties) do
                        target.properties[name] = value
                    end
                end
            end
            for _, id in ipairs(id_chunk) do
                if not received[id] then
                    return nil, { success = false, error = "incomplete HubSpot property batch for object " .. id }
                end
            end
        end
    end
    return rows, nil, requested
end

return M
