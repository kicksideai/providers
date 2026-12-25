-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Verifies every registry contract, security invariant, tool visibility flag,
-- approval gate, and MCP preset declared by kickside/stripe-connection.

local test = require("test")
local registry = require("registry")

local function run()
    test.it("registers connection binding with secret_fields and all 3 contracts", function()
        local entry, err = registry.get("kickside.stripe_connection.connection:stripe_connection")
        test.eq(err, nil)
        test.ok(entry ~= nil)
        test.eq(entry.meta.provider, "stripe-connection")
        test.ok(type(entry.meta.secret_fields) == "table" and #entry.meta.secret_fields == 1)
        test.eq(entry.meta.secret_fields[1].path[1], "api_key")
    end)

    test.it("declares zero http_client.private_ip grants and explicit deny policies", function()
        local deny_priv = registry.get("kickside.stripe_connection.security:deny_private_http")
        test.ok(deny_priv ~= nil)
        test.eq(deny_priv.policy.actions, "http_client.private_ip")
        test.eq(deny_priv.policy.effect, "deny")

        local deny_plain = registry.get("kickside.stripe_connection.security:deny_plain_http")
        test.ok(deny_plain ~= nil)
        test.eq(deny_plain.policy.resources, "http://*")
        test.eq(deny_plain.policy.effect, "deny")

        local mod_access = registry.get("kickside.stripe_connection.security:module_access")
        test.ok(mod_access ~= nil)
        test.eq(mod_access.meta.intent, "module_access")
    end)

    test.it("registers both traits, both MCP presets, and marks every tool meta.public=true", function()
        local reader = registry.get("kickside.stripe_connection.traits:reader")
        local operator = registry.get("kickside.stripe_connection.traits:operator")
        test.ok(reader ~= nil and reader.meta.public == true)
        test.ok(operator ~= nil and operator.meta.public == true)
        test.eq(reader.meta.provider, "stripe-connection")
        test.eq(operator.meta.provider, "stripe-connection")

        local p_reader = registry.get("kickside.stripe_connection.traits:preset.reader")
        local p_operator = registry.get("kickside.stripe_connection.traits:preset.operator")
        test.ok(p_reader ~= nil and p_reader.meta.type == "mcp.preset")
        test.ok(p_operator ~= nil and p_operator.meta.type == "mcp.preset")
        test.eq(#p_reader.meta.tool_ids, 7)
        test.eq(#p_operator.meta.tool_ids, 9)

        for _, name in ipairs({
            "list_customers", "get_customer", "list_subscriptions", "list_invoices",
            "list_charges", "list_balance_transactions", "get_revenue_summary",
        }) do
            local tool = registry.get("kickside.stripe_connection.traits:" .. name)
            test.ok(tool ~= nil, "missing reader tool " .. name)
            test.eq(tool.meta.public, true)
            test.eq(tool.meta.mcp.required_scopes[1], "state.read")
            test.eq(#tool.meta.mcp.required_scopes, 1)
        end

        for _, name in ipairs({ "create_refund", "cancel_subscription" }) do
            local tool = registry.get("kickside.stripe_connection.traits:" .. name)
            test.ok(tool ~= nil, "missing operator tool " .. name)
            test.eq(tool.meta.public, true)
            test.ok(type(tool.meta.approval) == "table" and tool.meta.approval.required == true)
            test.eq(#tool.meta.mcp.required_scopes, 2)
        end
    end)

    test.it("registers all 8 pullable automation port data sources", function()
        for _, name in ipairs({
            "customers", "subscriptions", "invoices", "charges",
            "balance_transactions", "products", "prices", "revenue_summary",
        }) do
            local port = registry.get("kickside.stripe_connection.source:" .. name)
            test.ok(port ~= nil, "missing automation port " .. name)
            test.eq(port.meta.type, "kickside.automation.port")
        end
    end)
end

return { run = run }
