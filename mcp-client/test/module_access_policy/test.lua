local test = require("test")
local registry = require("registry")
local security = require("security")
local function define_tests()
    test.describe("Module access composition", function()
        test.it("admits exactly the listed endpoint identities", function()
            local policy_id = "kickside.mcp_client.security:module_access"
            local declaration, declaration_err = registry.get(policy_id)
            test.is_nil(declaration_err)
            test.not_nil(declaration)
            test.is_nil(declaration.data.policy.conditions)
            local expected = {
                ["kickside.mcp_client.api:reconnect.endpoint"] = true,
                ["kickside.mcp_client.api:catalog.endpoint"] = true,
                ["kickside.mcp_client.api:catalog_item.endpoint"] = true,
                ["kickside.mcp_client.api:catalog_connect.endpoint"] = true,
            }
            local listed = {}
            for _, id in ipairs(declaration.data.policy.resources) do
                test.is_true(expected[id] == true, id)
                test.is_nil(listed[id], id)
                listed[id] = true
                local entry, err = registry.get(id)
                test.is_nil(err, id)
                test.not_nil(entry, id)
                test.eq(entry.kind, "http.endpoint", id)
            end
            for id in pairs(expected) do test.is_true(listed[id] == true, id) end
            local policy, policy_err = security.policy(policy_id)
            test.is_nil(policy_err)
            local actor = security.new_actor("listed-endpoint-member", {})
            local endpoints, find_err = registry.find({[".kind"] = "http.endpoint"})
            test.is_nil(find_err)
            for _, entry in ipairs(endpoints) do
                local id = tostring(entry.id)
                test.eq(policy:evaluate(actor, "access", id), expected[id] and "allow" or "undefined", id)
            end
            for id in pairs(expected) do
                test.eq(policy:evaluate(actor, "access", id .. ".unlisted"), "undefined", id)
            end
        end)
        test.it("admits owned member endpoints and rejects other modules", function()
            local policy, err = security.policy("kickside.mcp_client.security:module_access")
            test.is_nil(err)
            test.not_nil(policy)
            local actor = security.new_actor("module-member", {})
            for _, id in ipairs({
                "kickside.mcp_client.api:reconnect.endpoint",
                "kickside.mcp_client.api:catalog.endpoint",
                "kickside.mcp_client.api:catalog_item.endpoint",
                "kickside.mcp_client.api:catalog_connect.endpoint",
            }) do
                test.not_nil(registry.get(id), id)
                test.eq(policy:evaluate(actor, "access", id), "allow", id)
                test.eq(policy:evaluate(actor, "access", (id .. ".unlisted")), "undefined", id)
                test.eq(policy:evaluate(actor, "funcs.call", id), "undefined", id)
            end
            for _, id in ipairs({ "unrelated.module:list.endpoint", "kickside.mcp_client_extension:list.endpoint" }) do
                test.eq(policy:evaluate(actor, "access", id), "undefined", id)
            end
        end)
        test.it("includes module discovery without an application blanket grant", function()
            local policies, seen = {}, {}
            local function include(id)
                if seen[id] then return end
                seen[id] = true
                local entry, entry_err = registry.get(id)
                test.is_nil(entry_err, id)
                test.not_nil(entry, id)
                local policy, policy_err = security.policy(id)
                test.is_nil(policy_err, id)
                policies[#policies + 1] = policy
                for _, child in ipairs(entry.meta.includes or {}) do include(child) end
            end
            include("kickside.mcp_client.security:module_access")
            local declaration = registry.get("kickside.mcp_client.security:module_access")
            test.is_true(type(declaration.meta.title) == "string" and declaration.meta.title ~= "")
            test.eq(declaration.meta.intent, "module_access")
            test.eq(declaration.meta.surface, "kickside.mcp_client")
            test.is_true(declaration.meta.private ~= true)
            local scope, scope_err = security.new_scope(policies)
            test.is_nil(scope_err)
            local actor = security.new_actor("module-member", {})
            test.eq(scope:evaluate(actor, "registry.get", "kickside.mcp_client:connect_view"), "allow")
            for _, action in ipairs({ "access", "registry.get", "funcs.call" }) do
                test.eq(scope:evaluate(actor, action, "unrelated.module:list.endpoint"), "undefined", action)
            end

            -- Verify module_runtime uses exact resource IDs (zero wildcards) and does NOT expose
            -- worker, supervisor, api:reconnect, api:catalog_connect, or security policies. Members keep
            -- the OAuth connector methods that signing in to a remote server calls.
            local runtime_decl = assert(registry.get("kickside.mcp_client.security:module_runtime"))
            local resources = runtime_decl.data.policy.resources or {}
            test.is_true(#resources > 0)
            for _, res in ipairs(resources) do
                test.is_nil(tostring(res):find("*", 1, true), "wildcard forbidden in module_runtime: " .. tostring(res))
            end
            for _, signin in ipairs({
                "kickside.mcp_client.oauth:init",
                "kickside.mcp_client.oauth:callback",
                "kickside.mcp_client.oauth:refresh",
            }) do
                test.eq(scope:evaluate(actor, "funcs.call", signin), "allow", signin)
            end
            for _, forbidden in ipairs({
                "kickside.mcp_client:worker",
                "kickside.mcp_client:supervisor",
                "kickside.mcp_client:supervisor.service",
                "kickside.mcp_client.api:reconnect",
                "kickside.mcp_client.api:catalog_connect",
                "kickside.mcp_client.security:secret_context_read",
                "kickside.mcp_client.security:deny_private_egress",
            }) do
                test.eq(scope:evaluate(actor, "funcs.call", forbidden), "undefined", forbidden)
                test.eq(scope:evaluate(actor, "registry.get", forbidden), "undefined", forbidden)
            end
        end)
    end)
end
local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
