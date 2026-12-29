-- kb10 implementation of the kickside.knowledge:kb_store_lifecycle contract.
--
-- Lifecycle methods adapt a single DTO to the positional kb10_store API. Node,
-- edge, embedding, summary and graph operations are kb10-internal
-- (persist:node_store + injection:materializer_store) and never cross the
-- contract seam.

local component = require("component")
local store = require("store")
local security = require("security")
local kb10 = require("kb10")

local COMPONENT_RETENTION_ACTOR = "system:kickside.component.retention"

local M = {}

local function arg_table(args: any): kb10.Map
    if type(args) == "table" then return args :: kb10.Map end
    return {}
end

local function is_component_retention_actor(): boolean
    local actor = security.actor()
    return actor ~= nil and actor:id() == COMPONENT_RETENTION_ACTOR
end

local function authorize(component_id: any, access: integer): error?
    if type(component_id) ~= "string" or component_id == "" then
        return (errors.new({ kind = errors.INVALID, message = "component_id is required" }) :: error)
    end
    local _, access_err = component.validate_access(component_id, access)
    return access_err
end

function M.create_store(args: any): (any, any?)
    local a = (arg_table(args) :: any) :: kb10.StoreCreateArgs
    local access_err = authorize(a.component_id, component.ACCESS.WRITE)
    if access_err then return nil, access_err end
    return store.create_store(a.component_id, a.embedding_model, a.config, a.opts)
end

function M.get_store(args: any): (any, error?)
    local a = arg_table(args)
    if a.component_ids == nil and a.stats ~= true then
        local access_err = authorize(a.component_id, component.ACCESS.READ)
        if access_err then return nil, access_err end
        return store.get_store(a.component_id)
    end
    if security.can("knowledge.store.stats", "kickside.knowledge:kb_store_lifecycle") ~= true then
        return nil, errors.new({kind = errors.PERMISSION_DENIED, message = "authorized Knowledge statistics read required"})
    end
    if a.component_ids ~= nil then
        local ids = a.component_ids
        if a.component_id ~= nil or type(ids) ~= "table" or #ids == 0 or #ids > 2000 then
            return nil, errors.new({kind = errors.INVALID, message = "statistics batch requires 1 to 2000 component IDs"})
        end
        local seen = {}
        for _, id in ipairs(ids) do
            if type(id) ~= "string" or id == "" or seen[id] then
                return nil, errors.new({kind = errors.INVALID, message = "statistics batch requires distinct component IDs"})
            end
            seen[id] = true
        end
        local rows, err = store.get_store_statistics(ids, false)
        if err then return nil, err end
        return {stores = rows}
    end
    if type(a.component_id) ~= "string" or a.component_id == "" then
        return nil, errors.new({kind = errors.INVALID, message = "component_id is required"})
    end
    local rows, err = store.get_store_statistics({a.component_id}, true)
    if err then return nil, err end
    if not rows[1] then return nil, errors.new({kind = errors.NOT_FOUND, message = "Knowledge store not found"}) end
    return rows[1]
end

function M.delete_store(args: any): (any, any?)
    local a = (arg_table(args) :: any) :: kb10.ComponentStoreArgs
    if not is_component_retention_actor() then
        local access_err = authorize(a.component_id, component.ACCESS.DELETE)
        if access_err then return nil, access_err end
    end
    return store.delete_store(a.component_id)
end

function M.update_config(args: any): (any, any?)
    local a = (arg_table(args) :: any) :: kb10.ComponentStoreArgs
    local access_err = authorize(a.component_id, component.ACCESS.WRITE)
    if access_err then return nil, access_err end
    return store.update_config(a.component_id, a.config)
end

return M
