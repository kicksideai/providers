-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local registry = require("registry")
local test = require("test")

local NS = "kickside.discord"
local GET_TOOL = NS .. ".traits:discord_get"
local WRITE_TOOL = NS .. ".traits:discord_write"

local function has_item(list: any, expected: string): boolean
    for _, item in ipairs(list or {}) do
        if item == expected then return true end
    end
    return false
end

local function define_tests()
    test.describe("Discord agent traits contract", function()
        test.it("declares reader, operator, and manager with exact tool sets", function()
            local cases = {
                { name = "discord_reader", tools = { GET_TOOL } },
                { name = "discord_operator", tools = { WRITE_TOOL } },
                { name = "discord_manager", tools = { GET_TOOL, WRITE_TOOL } },
            }
            for _, spec in ipairs(cases) do
                local trait = assert(registry.get(NS .. ".traits:" .. spec.name))
                test.eq(trait.meta.type, "agent.trait")
                test.is_true(trait.meta.public)
                test.eq(trait.meta.provider, "discord")
                test.eq(trait.meta.web_component, "kickside-connection-trait-picker")
                test.is_false(trait.meta.context_schema.additionalProperties)
                test.not_nil(trait.meta.context_schema.properties.connection_id)
                test.eq(#trait.data.tools, #spec.tools)
                for i, id in ipairs(spec.tools) do
                    test.eq(trait.data.tools[i], id)
                end
            end
        end)

        test.it("enforces scopes, secret-context policies, and write approval on Discord tools", function()
            local get_entry = assert(registry.get(GET_TOOL))
            local write_entry = assert(registry.get(WRITE_TOOL))

            test.is_true(has_item(get_entry.meta.mcp.required_scopes, "state.read"))
            test.is_false(has_item(get_entry.meta.mcp.required_scopes, "state.write"))
            test.is_true(has_item(write_entry.meta.mcp.required_scopes, "state.read"))
            test.is_true(has_item(write_entry.meta.mcp.required_scopes, "state.write"))
            test.is_true(type(write_entry.meta.approval) == "table" and write_entry.meta.approval.required == true)

            for _, entry in ipairs({ get_entry, write_entry }) do
                test.is_true(has_item(entry.data.security.policies, NS .. ".security:secret_context_dispatch"))
                test.is_true(has_item(entry.data.security.policies, NS .. ".security:secret_context_read"))
            end
        end)
    end)
end

return { run = test.run_cases(define_tests) }
