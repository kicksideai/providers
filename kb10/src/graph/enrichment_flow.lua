-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local component = require("component")
local placement_tools = require("placement_tools")
local flow = require("flow")
local kb_types = require("kb_types")

local MAX_ITERATIONS = 25

local function run(args: any): (any, any)
    if type(args) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "enrichment flow arguments are required" })
    end
    local store_data, auth_err = placement_tools.authorize_graph_access(args.component_id, args.store_id, component.ACCESS.WRITE)
    if auth_err then
        return nil, auth_err
    end
    local agent_id = type(args.enrichment_agent_id) == "string" and args.enrichment_agent_id or ""
    if agent_id == "" or store_data.enrichment_agent_id ~= agent_id then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "enrichment agent is not configured for this knowledge base" })
    end
    local tool_context = {
        graph_store_id = args.store_id,
        graph_component_id = args.component_id,
        graph_embedding_model = store_data.embedding_model,
    }
    local tools = {
        { id = kb_types.TOOL_BROWSE_TREE, context = tool_context },
        { id = kb_types.TOOL_CREATE_CONCEPT, context = tool_context },
        { id = kb_types.TOOL_ATTACH_DOCUMENT, context = tool_context },
        { id = kb_types.TOOL_MOVE_DOCUMENT, context = tool_context },
        { id = kb_types.TOOL_GET_CONCEPT_DOCUMENTS, context = tool_context },
        { id = kb_types.TOOL_MERGE_CONCEPT, context = tool_context },
    }
    return flow.create()
        :with_title("Graph Enrichment")
        :with_input({ message = args.message })
        :agent("user_agent:" .. agent_id, {
            arena = { max_iterations = MAX_ITERATIONS, tool_calling = "auto", tools = tools },
        })
        :run()
end

return { run = run }
