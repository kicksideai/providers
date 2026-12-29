local ctx = require("ctx")
local security = require("security")
local component = require("component")
local store = require("store")
local thread_ingest = require("thread_ingest")

local COMPONENT_RETENTION_ACTOR = "system:kickside.component.retention"

local function is_component_retention_actor(): boolean
    local actor = security.actor()
    return actor ~= nil and actor:id() == COMPONENT_RETENTION_ACTOR
end

-- deletable contract method: tears down the kb10 store row and all its
-- children (nodes, edges, embeddings, fts) for the component in context, and
-- removes the KB-owned ingest thread if this binding is used directly.
local function handle(_request_dto)
    local component_id, err = ctx.get("component_id")
    if err or type(component_id) ~= "string" or component_id == "" then
        return { success = false, error = "no component context" }
    end

    if not is_component_retention_actor() then
        local _, access_err = component.validate_access(component_id :: string, component.ACCESS.DELETE)
        if access_err then
            return nil, access_err
        end
    end

    -- Stop ingestion FIRST: deleting the thread halts further materialization, so
    -- if the store delete then fails the leftover is inert data (safely
    -- re-deletable) rather than a live thread writing into a vanished store.
    local _, thread_err = thread_ingest.purge_thread(component_id)
    if thread_err then
        return nil, thread_err
    end

    local ok, del_err = store.delete_store(component_id)
    if del_err or not ok then
        return nil, del_err or errors.new({ message = "store deletion returns no proof", kind = errors.INTERNAL })
    end

    return { success = true }
end

return { handle = handle }
