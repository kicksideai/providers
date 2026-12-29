local json = require("json")

local M = {}

local MAX_ALIAS = 64
M.MAX_DESCRIPTION_BYTES = 2048
M.MAX_SCHEMA_DEPTH = 12
M.MAX_SCHEMA_NODES = 512
M.MAX_SCHEMA_BYTES = 32768

local function sanitize(value: any): string
    local out = tostring(value or ""):gsub("[^%w_]", "_"):gsub("_+", "_")
    out = out:gsub("^_+", ""):gsub("_+$", "")
    if out == "" then out = "mcp_tool" end
    if out:match("^%d") then out = "mcp_" .. out end
    if #out > MAX_ALIAS then out = out:sub(1, MAX_ALIAS) end
    return out
end
M.sanitize = sanitize

local function sanitize_description(raw: any, name: string): string
    local text = type(raw) == "string" and raw or ("Remote MCP tool " .. name)
    -- Strip control characters except newline and tab.
    text = text:gsub("[%z\1-\8\11\12\14-\31\127]", " ")
    text = (text:gsub("^%s+", ""):gsub("%s+$", ""))
    if text == "" then text = "Remote MCP tool " .. name end
    if #text > M.MAX_DESCRIPTION_BYTES then
        text = text:sub(1, M.MAX_DESCRIPTION_BYTES - 3) .. "..."
    end
    return text
end

local function validate_schema_node(node: any, depth: integer, state: { nodes: integer }, seen: { [any]: boolean }): string?
    if depth > M.MAX_SCHEMA_DEPTH then
        return "inputSchema exceeds maximum nesting depth"
    end
    if type(node) ~= "table" then return nil end
    if seen[node] then
        return "inputSchema contains a cycle"
    end
    seen[node] = true
    state.nodes = state.nodes + 1
    if state.nodes > M.MAX_SCHEMA_NODES then
        seen[node] = nil
        return "inputSchema exceeds maximum node count"
    end
    for _, v in pairs(node :: { [any]: any }) do
        if type(v) == "table" then
            local err = validate_schema_node(v, depth + 1, state, seen)
            if err then
                seen[node] = nil
                return err
            end
        end
    end
    seen[node] = nil
    return nil
end

local function selected_set(selected: any): (any?, string?)
    if selected == nil then return nil, nil end
    if type(selected) ~= "table" then return nil, "selected_tools must be an array of tool names" end
    local out: any = {}
    for _, name in ipairs(selected :: { any }) do
        if type(name) == "string" and name ~= "" then out[name] = true end
    end
    return out, nil
end

function M.build(component_id: string, tools: any, options: any): (any?, string?)
    if component_id == "" then return nil, "connection_id is required" end
    if type(tools) ~= "table" then return nil, "MCP tools must be an array" end
    options = type(options) == "table" and options or {}
    local allow, allow_err = selected_set((options :: any).selected_tools)
    if allow_err then return nil, allow_err end
    local raw_prefix = (options :: any).tool_prefix
    local prefix = (type(raw_prefix) == "string" and raw_prefix:match("%S")) and sanitize(raw_prefix) or "mcp"
    local used: any = {}
    local reserved = (options :: any).reserved_aliases
    if type(reserved) == "table" then
        for k, v in pairs(reserved :: { [any]: any }) do
            if type(k) == "number" and type(v) == "string" and v ~= "" then
                used[v] = true
            elseif type(k) == "string" and v == true then
                used[k] = true
            end
        end
    end
    local out: { any } = {}

    for _, raw in ipairs(tools :: { any }) do
        if type(raw) == "table" then
            local name = (raw :: any).name
            if type(name) == "string" and name ~= "" and (allow == nil or allow[name]) then
                local base = sanitize(prefix .. "_" .. name)
                local alias = base
                local n = 2
                while used[alias] do
                    local suffix = "_" .. tostring(n)
                    alias = base:sub(1, MAX_ALIAS - #suffix) .. suffix
                    n = n + 1
                end
                used[alias] = true
                local schema = (raw :: any).inputSchema
                if type(schema) ~= "table" then schema = { type = "object", additionalProperties = true } end
                local bound_err = validate_schema_node(schema, 0, { nodes = 0 }, {})
                if bound_err then return nil, "tool " .. name .. ": " .. bound_err end
                -- Encoding here proves the schema can survive agent compilation and enforces byte cap.
                local encoded, schema_err = json.encode(schema)
                if schema_err or type(encoded) ~= "string" then return nil, "tool " .. name .. " has an unserializable inputSchema" end
                if #encoded > M.MAX_SCHEMA_BYTES then
                    return nil, "tool " .. name .. ": inputSchema exceeds maximum size (" .. tostring(M.MAX_SCHEMA_BYTES) .. " bytes)"
                end
                out[#out + 1] = {
                    id = "kickside.mcp_client:invoke_tool",
                    alias = alias,
                    description = sanitize_description((raw :: any).description, name),
                    schema = schema,
                    context = {
                        connection_id = component_id,
                        remote_tool_name = name,
                    },
                }
            end
        end
    end
    return out, nil
end

return M
