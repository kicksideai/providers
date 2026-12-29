-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local funcs = require("funcs")
local registry = require("registry")
local security = require("security")
local test = require("test")
local uuid = require("uuid")

local NS = "kickside.salesforce"
local TOOLS = {
    { id = NS .. ".traits:describe_tool", args = {} },
    { id = NS .. ".traits:search_tool", args = { email = "user@example.com" } },
    { id = NS .. ".traits:list_tool", args = { object = "Account" } },
    { id = NS .. ".traits:get_tool", args = { object = "Account", id = "001000000000001AAA" } },
}

local function scope(): any
    return assert(security.new_scope({ assert(security.policy("app:user")) }))
end

local function actor(prefix: string): any
    return assert(security.new_actor(prefix .. "-" .. uuid.v7(), {}))
end

local function has_item(list: any, expected: string): boolean
    for _, item in ipairs(list or {}) do
        if item == expected then return true end
    end
    return false
end

local function call_tool(who: any?, connection_id: string?, tool_id: string, args: any): (any, any?)
    local builder = funcs.new()
    if who then
        builder = builder:with_actor(who):with_scope(scope())
    end
    if connection_id ~= nil then
        builder = builder:with_context({ connection_id = connection_id })
    end
    return builder:call(tool_id, args)
end

local function define_tests()
    test.describe("Salesforce reader trait and tool auth isolation", function()
        test.it("declares reader trait metadata, closed context_schema, and read-only MCP scopes", function()
            local trait = assert(registry.get(NS .. ".traits:reader"))
            test.eq(trait.meta.type, "agent.trait")
            test.is_true(trait.meta.public)
            test.eq(trait.meta.provider, "salesforce")
            test.eq(trait.meta.web_component, "kickside-connection-trait-picker")
            test.is_false(trait.meta.context_schema.additionalProperties)
            test.not_nil(trait.meta.context_schema.properties.connection_id)
            test.eq(#trait.data.tools, 4)

            for _, spec in ipairs(TOOLS) do
                local entry = assert(registry.get(spec.id))
                test.eq(entry.meta.type, "tool")
                test.is_true(has_item(entry.meta.mcp.required_scopes, "state.read"))
                test.is_false(has_item(entry.meta.mcp.required_scopes, "state.write"))
                test.is_true(has_item(entry.data.security.policies, NS .. ".security:secret_context_dispatch"))
                test.is_true(has_item(entry.data.security.policies, NS .. ".security:deny_private_http"))
                test.is_true(has_item(entry.data.security.policies, NS .. ".security:deny_plain_http"))
                test.is_true(has_item(entry.data.security.policies, NS .. ".security:deny_metadata_http"))
                test.is_true(has_item(trait.data.tools, spec.id))
            end

            for _, policy_id in ipairs({ NS .. ".security:module_access", NS .. ".security:module_runtime" }) do
                local decl = assert(registry.get(policy_id))
                for _, res in ipairs(decl.data.policy.resources) do
                    test.is_nil((tostring(res):find("*", 1, true)), policy_id .. " must not use wildcard: " .. tostring(res))
                end
            end
            local policy = assert(security.policy(NS .. ".security:module_access"))
            local member = security.new_actor("sf-member", {})
            for _, forbidden in ipairs({
                NS .. ".client:session",
                NS .. ".client:reader",
                NS .. ".security:secret_context_dispatch",
                NS .. ".oauth:client_secret",
            }) do
                test.eq(policy:evaluate(member, "registry.get", forbidden), "undefined", forbidden)
                test.eq(policy:evaluate(member, "funcs.call", forbidden), "undefined", forbidden)
            end
        end)

        test.it("refuses all four tools when called without an actor or scope", function()
            local unknown_conn = uuid.v4()
            for _, spec in ipairs(TOOLS) do
                local out, err = call_tool(nil, unknown_conn, spec.id, spec.args)
                test.is_true(err ~= nil or (type(out) == "table" and out.success == false), spec.id)
            end
        end)

        test.it("refuses all four tools when no connection_id is configured", function()
            local user = actor("sf-no-conn")
            for _, spec in ipairs(TOOLS) do
                local out, err = call_tool(user, nil, spec.id, spec.args)
                test.is_nil(err, spec.id .. ": " .. tostring(err))
                test.is_false(out.success, spec.id)
                test.eq(out.code, "no_connection", spec.id)
            end
        end)

        test.it("refuses all four tools for an unknown or unshared connection_id", function()
            local user = actor("sf-foreign")
            local other_conn = uuid.v4()
            for _, spec in ipairs(TOOLS) do
                local out, err = call_tool(user, other_conn, spec.id, spec.args)
                test.is_nil(err, spec.id .. ": " .. tostring(err))
                test.is_false(out.success, spec.id)
                test.eq(out.code, "not_shared", spec.id)
            end
        end)
    end)
end

return { run = test.run_cases(define_tests) }
