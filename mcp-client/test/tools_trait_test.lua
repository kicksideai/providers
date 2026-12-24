-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local funcs = require("funcs")
local registry = require("registry")
local security = require("security")
local test = require("test")
local uuid = require("uuid")

local TRAIT_ID = "kickside.mcp_client:tools_trait"
local BUILD_ID = "kickside.mcp_client:build_tools"

local function scope(): any
    return assert(security.new_scope({ assert(security.policy("app:user")) }))
end

local function actor(prefix: string): any
    return assert(security.new_actor(prefix .. "-" .. uuid.v7(), {}))
end

local function define_tests()
    test.describe("MCP client tools_trait contract", function()
        test.it("declares a public dynamic agent.trait requiring connection_id", function()
            local trait = assert(registry.get(TRAIT_ID))
            test.eq(trait.meta.type, "agent.trait")
            test.is_true(trait.meta.public)
            test.eq(trait.meta.provider, "mcp_remote")
            test.eq(trait.meta.web_component, "kickside-mcp-trait-picker")
            test.eq(trait.data.build_func_id, BUILD_ID)

            local schema = trait.meta.context_schema
            test.eq(schema.type, "object")
            test.is_false(schema.additionalProperties)
            test.eq(schema.required[1], "connection_id")
            test.not_nil(schema.properties.connection_id)
            test.not_nil(schema.properties.selected_tools)
            test.not_nil(schema.properties.tool_prefix)
            test.contains(trait.data.prompt, "untrusted data")
        end)

        test.it("reports missing connection_id without exposing any tools", function()
            local out, err = funcs.new()
                :with_actor(actor("mcp-no-conn"))
                :with_scope(scope())
                :call(BUILD_ID, "base prompt", {})
            test.is_nil(err, tostring(err))
            test.contains(out.prompt, "connection_id is required")
            test.is_nil(out.tools)
        end)

        test.it("fails closed when connection_id does not exist or is not shared", function()
            local missing = uuid.v4()
            local out, err = funcs.new()
                :with_actor(actor("mcp-missing"))
                :with_scope(scope())
                :call(BUILD_ID, "base prompt", { connection_id = missing })
            test.is_nil(err, tostring(err))
            test.contains(out.prompt, "unavailable")
            test.is_nil(out.tools)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
