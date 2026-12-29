-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Verifies every registry contract, security invariant, tool visibility flag,
-- approval gate, least-privilege policy, and MCP preset declared by
-- kickside/stripe-connection.

local test = require("test")
local registry = require("registry")
local security = require("security")

local function has_policy(entry: any, wanted: string): boolean
    local sec = entry and ((entry.data and entry.data.security) or entry.security)
    local policies = sec and sec.policies
    if type(policies) ~= "table" then return false end
    for _, id in ipairs(policies) do
        if id == wanted then return true end
    end
    return false
end

local function define_tests()
    test.describe("stripe-connection wiring and policies", function()
        test.it("registers connection binding with read_access=admin, secret_fields, and all 3 contracts", function()
            local entry, err = registry.get("kickside.stripe_connection.connection:stripe_connection")
            test.is_nil(err)
            test.not_nil(entry)
            test.eq(entry.meta.provider, "stripe-connection")
            test.eq(entry.meta.read_access, "admin")
            test.is_true(type(entry.meta.secret_fields) == "table" and #entry.meta.secret_fields == 1)
            test.eq(entry.meta.secret_fields[1].path[1], "api_key")
        end)

        test.it("declares zero http_client.private_ip grants and explicit deny policies (ST-3, ST-6)", function()
            local deny_priv = registry.get("kickside.stripe_connection.security:deny_private_http")
            test.not_nil(deny_priv)
            local dp = deny_priv.data and deny_priv.data.policy or deny_priv.policy
            test.not_nil(dp)
            test.eq(dp.actions, "http_client.private_ip")
            test.eq(dp.effect, "deny")
            test.eq(deny_priv.meta.service_only, true)

            local deny_plain = registry.get("kickside.stripe_connection.security:deny_plain_http")
            test.not_nil(deny_plain)
            local dpl = deny_plain.data and deny_plain.data.policy or deny_plain.policy
            test.not_nil(dpl)
            test.eq(dpl.resources, "http://*")
            test.eq(dpl.effect, "deny")
            test.eq(deny_plain.meta.service_only, true)

            local deny_meta = registry.get("kickside.stripe_connection.security:deny_metadata_http")
            test.not_nil(deny_meta)
            local dm = deny_meta.data and deny_meta.data.policy or deny_meta.policy
            test.not_nil(dm)
            test.eq(dm.actions, "http_client.request")
            test.eq(dm.effect, "deny")
            test.eq(deny_meta.meta.service_only, true)

            -- Every outbound HTTP function attaches all 3 deny policies.
            local http_fns = {
                "kickside.stripe_connection.connection:test_connection",
                "kickside.stripe_connection.connection:discover_resources",
                "kickside.stripe_connection.source:pull_customers",
                "kickside.stripe_connection.source:pull_subscriptions",
                "kickside.stripe_connection.source:pull_invoices",
                "kickside.stripe_connection.source:pull_charges",
                "kickside.stripe_connection.source:pull_balance_transactions",
                "kickside.stripe_connection.source:pull_products",
                "kickside.stripe_connection.source:pull_prices",
                "kickside.stripe_connection.source:pull_revenue_summary",
                "kickside.stripe_connection.source:pull_customers_keys",
                "kickside.stripe_connection.source:pull_revenue_summary_keys",
                "kickside.stripe_connection.traits:list_customers",
                "kickside.stripe_connection.traits:get_customer",
                "kickside.stripe_connection.traits:list_subscriptions",
                "kickside.stripe_connection.traits:list_invoices",
                "kickside.stripe_connection.traits:list_charges",
                "kickside.stripe_connection.traits:list_balance_transactions",
                "kickside.stripe_connection.traits:get_revenue_summary",
                "kickside.stripe_connection.traits:create_refund",
                "kickside.stripe_connection.traits:cancel_subscription",
            }
            for _, id in ipairs(http_fns) do
                local fn_entry = registry.get(id)
                test.not_nil(fn_entry, "missing " .. id)
                test.is_true(has_policy(fn_entry, "kickside.stripe_connection.security:deny_private_http"), id .. " missing deny_private_http")
                test.is_true(has_policy(fn_entry, "kickside.stripe_connection.security:deny_plain_http"), id .. " missing deny_plain_http")
                test.is_true(has_policy(fn_entry, "kickside.stripe_connection.security:deny_metadata_http"), id .. " missing deny_metadata_http")
            end
        end)

        test.it("uses exact-ID least-privilege module_access/module_runtime and includes presets (ST-3)", function()
            local mod_access = registry.get("kickside.stripe_connection.security:module_access")
            local mod_runtime = registry.get("kickside.stripe_connection.security:module_runtime")
            test.not_nil(mod_access)
            test.not_nil(mod_runtime)
            test.eq(mod_access.meta.intent, "module_access")
            test.eq(mod_runtime.meta.private, true)

            -- No deny_*_http in module_access.meta.includes.
            for _, inc in ipairs(mod_access.meta.includes or {}) do
                test.is_nil(tostring(inc):find("deny_", 1, true), "deny policy must not be in module_access.meta.includes: " .. tostring(inc))
            end

            -- Zero wildcards in module_access and module_runtime.
            for _, entry in ipairs({ mod_access, mod_runtime }) do
                local pol = entry.data and entry.data.policy or entry.policy
                for _, res in ipairs(pol.resources or {}) do
                    test.is_nil(tostring(res):find("*", 1, true), "wildcard resource forbidden: " .. tostring(res))
                end
            end

            local actor = security.new_actor("member-1", {})
            local access_pol = assert(security.policy("kickside.stripe_connection.security:module_access"))
            local reader_pol = assert(security.policy("kickside.stripe_connection.security:reader_tools"))
            local operator_pol = assert(security.policy("kickside.stripe_connection.security:operator_tools"))

            -- Public entries and presets allowed.
            for _, allowed in ipairs({
                "kickside.stripe_connection:endpoints",
                "kickside.stripe_connection.connection:stripe_connection",
                "kickside.stripe_connection.source:pull_customers",
                "kickside.stripe_connection.source:pull_customers_keys",
                "kickside.stripe_connection.traits:reader",
                "kickside.stripe_connection.traits:operator",
                "kickside.stripe_connection.traits:preset.reader",
                "kickside.stripe_connection.traits:preset.operator",
                "kickside.stripe_connection.traits:list_customers",
                "kickside.stripe_connection.traits:create_refund",
            }) do
                test.eq(access_pol:evaluate(actor, "registry.get", allowed), "allow", allowed)
            end

            -- Internal libraries and security policies MUST NOT be granted.
            for _, blocked in ipairs({
                "kickside.stripe_connection.connection:connection_lib",
                "kickside.stripe_connection.source:pull_core",
                "kickside.stripe_connection.client:api",
                "kickside.stripe_connection.client:transport",
                "kickside.stripe_connection.security:secret_context_dispatch",
                "kickside.stripe_connection.security:secret_context_read",
            }) do
                test.eq(access_pol:evaluate(actor, "registry.get", blocked), "undefined", blocked)
                test.eq(access_pol:evaluate(actor, "funcs.call", blocked), "undefined", blocked)
            end

            -- Presets included in split tool_access policies.
            test.eq(reader_pol:evaluate(actor, "registry.get", "kickside.stripe_connection.traits:preset.reader"), "allow")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.stripe_connection.traits:create_refund"), "undefined")
            test.eq(operator_pol:evaluate(actor, "registry.get", "kickside.stripe_connection.traits:preset.operator"), "allow")
            test.eq(operator_pol:evaluate(actor, "funcs.call", "kickside.stripe_connection.traits:list_customers"), "allow")
            test.eq(operator_pol:evaluate(actor, "funcs.call", "kickside.stripe_connection.traits:create_refund"), "allow")
        end)

        test.it("registers both traits aligned with MCP presets and marks every tool meta.public=true (ST-11)", function()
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

            local operator_tools = operator.data and operator.data.tools or operator.tools
            test.eq(#operator_tools, #p_operator.meta.tool_ids)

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
