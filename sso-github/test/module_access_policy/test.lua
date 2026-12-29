local test = require("test")
local registry = require("registry")
local security = require("security")

local function define_tests()
    test.describe("Module access composition", function()
        test.it("separates registry discovery from exact-ID runtime grants and excludes sso_connector_complete", function()
            local policy_id = "kickside.sso.providers.github.security:module_access"
            local declaration, declaration_err = registry.get(policy_id)
            test.is_nil(declaration_err)
            test.not_nil(declaration)
            local runtime_id = declaration.meta.includes[1]
            test.eq(runtime_id, "kickside.sso.providers.github.security:module_runtime")
            local runtime, runtime_err = registry.get(runtime_id)
            test.is_nil(runtime_err)
            test.not_nil(runtime)
            test.is_true(runtime.meta.private == true)

            -- module_access holds registry discovery only (no funcs.call or access)
            for _, action in ipairs(declaration.data.policy.actions) do
                test.is_true(action == "registry.get" or action == "registry.find", action)
            end
            -- module_runtime holds exact-ID runtime entries (no wildcards, no sso_connector_complete)
            local expected_runtime = {
                ["kickside.sso.providers.github:validate"] = true,
                ["kickside.sso.providers.github:sso_connector_authorize"] = true,
            }
            test.eq(#runtime.data.policy.resources, 2)
            for _, res in ipairs(runtime.data.policy.resources) do
                test.is_true(expected_runtime[res] == true, res)
            end
            for _, action in ipairs(runtime.data.policy.actions) do
                test.is_true(action ~= "access" and action ~= "registry.get" and action ~= "registry.find", action)
            end

            local member_policy = assert(security.policy(policy_id))
            local runtime_policy = assert(security.policy(runtime_id))
            local actor = security.new_actor("runtime-grant-member", {})
            test.eq(member_policy:evaluate(actor, "funcs.call", "kickside.sso.providers.github:validate"), "undefined")
            test.eq(runtime_policy:evaluate(actor, "funcs.call", "kickside.sso.providers.github:validate"), "allow")
            test.eq(runtime_policy:evaluate(actor, "funcs.call", "kickside.sso.providers.github:sso_connector_authorize"), "allow")
            test.eq(runtime_policy:evaluate(actor, "funcs.call", "kickside.sso.providers.github:sso_connector_complete"), "undefined")
            test.eq(runtime_policy:evaluate(actor, "funcs.call", "kickside.sso.providers.github:unlisted"), "undefined")

            local endpoints, find_err = registry.find({ [".kind"] = "http.endpoint" })
            test.is_nil(find_err)
            for _, entry in ipairs(endpoints) do
                local id = tostring(entry.id)
                test.eq(member_policy:evaluate(actor, "access", id), "undefined", id)
                test.eq(runtime_policy:evaluate(actor, "access", id), "undefined", id)
            end
        end)

        test.it("rejects unrelated modules", function()
            local policy, err = security.policy("kickside.sso.providers.github.security:module_access")
            test.is_nil(err)
            test.not_nil(policy)
            local actor = security.new_actor("module-member", {})
            for _, id in ipairs({ "unrelated.module:list.endpoint", "kickside.sso.providers.github_extension:list.endpoint" }) do
                test.eq(policy:evaluate(actor, "access", id), "undefined", id)
                test.eq(policy:evaluate(actor, "registry.get", id), "undefined", id)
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
            include("kickside.sso.providers.github.security:module_access")
            local declaration = registry.get("kickside.sso.providers.github.security:module_access")
            test.is_true(type(declaration.meta.title) == "string" and declaration.meta.title ~= "")
            test.eq(declaration.meta.intent, "module_access")
            test.eq(declaration.meta.surface, "kickside.sso.providers.github")
            test.is_true(declaration.meta.private ~= true)
            local scope, scope_err = security.new_scope(policies)
            test.is_nil(scope_err)
            local actor = security.new_actor("module-member", {})
            test.eq(scope:evaluate(actor, "registry.get", "kickside.sso.providers.github:provider"), "allow")
            test.eq(scope:evaluate(actor, "funcs.call", "kickside.sso.providers.github:validate"), "allow")
            test.eq(scope:evaluate(actor, "funcs.call", "kickside.sso.providers.github:sso_connector_complete"), "undefined")
            for _, action in ipairs({ "access", "registry.get", "funcs.call" }) do
                test.eq(scope:evaluate(actor, action, "unrelated.module:list.endpoint"), "undefined", action)
            end
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
