-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local flow = require("flow")
local kb_types = require("kb_types")

local MAX_ITERATIONS = 25

local function run(args: any): (any, any)
    local tool_context = {
        graph_store_id = args.store_id,
        graph_component_id = args.component_id,
        graph_embedding_model = args.embedding_model,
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
        :agent("user_agent:" .. args.enrichment_agent_id, {
            arena = { max_iterations = MAX_ITERATIONS, tool_calling = "auto", tools = tools },
        })
        :run()
end

return { run = run }
