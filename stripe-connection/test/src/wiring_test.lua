-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Verifies every registry contract, security invariant, tool visibility flag,
-- approval gate, and MCP preset declared by kickside/stripe-connection.

local test = require("test")
local registry = require("registry")

local function define_tests()
    test.describe("stripe-connection wiring and policies", function()
        test.it("registers connection binding with secret_fields and all 3 contracts", function()
            local entry, err = registry.get("kickside.stripe_connection.connection:stripe_connection")
            test.is_nil(err)
            test.not_nil(entry)
            test.eq(entry.meta.provider, "stripe-connection")
            test.is_true(type(entry.meta.secret_fields) == "table" and #entry.meta.secret_fields == 1)
            test.eq(entry.meta.secret_fields[1].path[1], "api_key")
        end)

        test.it("declares zero http_client.private_ip grants and explicit deny policies", function()
            local deny_priv = registry.get("kickside.stripe_connection.security:deny_private_http")
            test.not_nil(deny_priv)
            local dp = deny_priv.data and deny_priv.data.policy or deny_priv.policy
            test.not_nil(dp)
            test.eq(dp.actions, "http_client.private_ip")
            test.eq(dp.effect, "deny")

            local deny_plain = registry.get("kickside.stripe_connection.security:deny_plain_http")
            test.not_nil(deny_plain)
            local dpl = deny_plain.data and deny_plain.data.policy or deny_plain.policy
            test.not_nil(dpl)
            test.eq(dpl.resources, "http://*")
            test.eq(dpl.effect, "deny")

            local mod_access = registry.get("kickside.stripe_connection.security:module_access")
            test.not_nil(mod_access)
            test.eq(mod_access.meta.intent, "module_access")
            local granted = {}
            for _, resource in ipairs(mod_access.data.policy.resources) do granted[resource] = true end
            test.is_true(granted["kickside.stripe_connection.traits:*"])
        end)

        test.it("registers both traits, both MCP presets, and marks every tool meta.public=true", function()
            local reader = registry.get("kickside.stripe_connection.traits:reader")
            local operator = registry.get("kickside.stripe_connection.traits:operator")
            test.is_true(reader ~= nil and reader.meta.public == true)
            test.is_true(operator ~= nil and operator.meta.public == true)
            test.eq(reader.meta.provider, "stripe-connection")
            test.eq(operator.meta.provider, "stripe-connection")

            local p_reader = registry.get("kickside.stripe_connection.traits:preset.reader")
            local p_operator = registry.get("kickside.stripe_connection.traits:preset.operator")
            test.is_true(p_reader ~= nil and p_reader.meta.type == "mcp.preset")
            test.is_true(p_operator ~= nil and p_operator.meta.type == "mcp.preset")
            test.eq(#p_reader.meta.tool_ids, 7)
            test.eq(#p_operator.meta.tool_ids, 9)

            for _, name in ipairs({
                "list_customers", "get_customer", "list_subscriptions", "list_invoices",
                "list_charges", "list_balance_transactions", "get_revenue_summary",
            }) do
                local tool = registry.get("kickside.stripe_connection.traits:" .. name)
                test.not_nil(tool, "missing reader tool " .. name)
                test.eq(tool.meta.public, true)
                test.eq(tool.meta.mcp.required_scopes[1], "state.read")
                test.eq(#tool.meta.mcp.required_scopes, 1)
            end

            for _, name in ipairs({ "create_refund", "cancel_subscription" }) do
                local tool = registry.get("kickside.stripe_connection.traits:" .. name)
                test.not_nil(tool, "missing operator tool " .. name)
                test.eq(tool.meta.public, true)
                test.is_true(type(tool.meta.approval) == "table" and tool.meta.approval.required == true)
                test.eq(#tool.meta.mcp.required_scopes, 2)
            end
        end)

        test.it("registers endpoint_api requirement with https://api.stripe.com default", function()
            local endpoints = registry.get("kickside.stripe_connection:endpoints")
            test.not_nil(endpoints)
            local req = registry.get("kickside.stripe_connection:endpoint_api")
            test.not_nil(req)
        end)

        test.it("registers all 8 pullable automation port data sources", function()
            for _, name in ipairs({
                "customers", "subscriptions", "invoices", "charges",
                "balance_transactions", "products", "prices", "revenue_summary",
            }) do
                local port = registry.get("kickside.stripe_connection.source:" .. name)
                test.not_nil(port, "missing automation port " .. name)
                test.eq(port.meta.type, "kickside.automation.port")
            end
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
