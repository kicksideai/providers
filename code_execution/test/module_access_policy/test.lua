local test = require("test")
local registry = require("registry")
local security = require("security")
local function define_tests()
    test.describe("Module access composition", function()
        test.it("admits exactly the listed endpoint identities", function()
            local policy_id = "kickside.code_execution.security:endpoint_access"
            local declaration, declaration_err = registry.get(policy_id)
            test.is_nil(declaration_err)
            test.not_nil(declaration)
            test.is_nil(declaration.data.policy.conditions)
            local expected = {
                ["kickside.code_execution:assist.endpoint"] = true,
                ["kickside.code_execution:recommend_tools_api.endpoint"] = true,
                ["kickside.code_execution:sdk_reference.endpoint"] = true,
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
        test.it("preserves the published requirement and its real endpoint grant", function()
            local requirement, err = registry.get("kickside.code_execution.security:user_security_scope")
            test.is_nil(err)
            test.not_nil(requirement)
            test.eq(requirement.kind, "ns.requirement")
            test.eq(requirement.data.targets[1].entry, "kickside.code_execution.security:endpoint_access")
            test.eq(requirement.data.targets[1].path, ".groups +=")
            local target_entries = {}
            for _, t in ipairs(requirement.data.targets) do
                target_entries[t.entry] = t.path
            end
            test.eq(target_entries["kickside.code_execution.security:module_access"], ".groups +=")
            test.eq(target_entries["kickside.code_execution.security:module_runtime"], ".groups +=")
            local bundle = assert(registry.get("kickside.code_execution.security:module_access"))
            local included = false
            for _, id in ipairs(bundle.meta.includes) do
                if id == "kickside.code_execution.security:endpoint_access" then included = true end
            end
            test.is_true(included)
            local component = assert(registry.get("kickside.code_execution.security:endpoint_access"))
            test.is_true(component.meta.private)
            test.eq(component.data.groups[1], "app:user")
        end)
        test.it("admits owned member endpoints and rejects other modules", function()
            local policy, err = security.policy("kickside.code_execution.security:endpoint_access")
            test.is_nil(err)
            test.not_nil(policy)
            local actor = security.new_actor("module-member", {})
            for _, id in ipairs({
                "kickside.code_execution:sdk_reference.endpoint",
                "kickside.code_execution:assist.endpoint",
                "kickside.code_execution:recommend_tools_api.endpoint",
            }) do
                test.not_nil(registry.get(id), id)
                test.eq(policy:evaluate(actor, "access", id), "allow", id)
                test.eq(policy:evaluate(actor, "access", (id .. ".unlisted")), "undefined", id)
                test.eq(policy:evaluate(actor, "funcs.call", id), "undefined", id)
            end
            for _, id in ipairs({ "unrelated.module:list.endpoint", "kickside.code_execution_extension:list.endpoint" }) do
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
            include("kickside.code_execution.security:module_access")
            local declaration = registry.get("kickside.code_execution.security:module_access")
            test.is_true(type(declaration.meta.title) == "string" and declaration.meta.title ~= "")
            test.eq(declaration.meta.intent, "module_access")
            test.eq(declaration.meta.surface, "kickside.code_execution")
            test.is_true(declaration.meta.private ~= true)
            local scope, scope_err = security.new_scope(policies)
            test.is_nil(scope_err)
            local actor = security.new_actor("module-member", {})
            test.eq(scope:evaluate(actor, "registry.get", "kickside.code_execution:run_code_config_view"), "allow")
            local direct = assert(security.policy("kickside.code_execution.security:module_access"))
            local expected = {
                ["kickside.code_execution:assist.endpoint"] = true,
                ["kickside.code_execution:recommend_tools_api.endpoint"] = true,
                ["kickside.code_execution:sdk_reference.endpoint"] = true,
            }
            for _, entry in ipairs(assert(registry.find({[".kind"] = "http.endpoint"}))) do
                if expected[tostring(entry.id)] then
                    test.eq(scope:evaluate(actor, "access", entry.id), "allow", entry.id)
                    test.eq(direct:evaluate(actor, "access", entry.id), "undefined", entry.id)
                end
            end
            for _, action in ipairs({ "access", "registry.get", "funcs.call" }) do
                test.eq(scope:evaluate(actor, action, "unrelated.module:list.endpoint"), "undefined", action)
            end
            -- Exact-ID module_runtime excludes un-gated run_code, private workers,
            -- internal dataflow nodes, raw HTTP handlers, and approval-gated run_code_tool
            test.eq(scope:evaluate(actor, "funcs.call", "kickside.code_execution:generate_code"), "allow")
            test.eq(scope:evaluate(actor, "funcs.call", "kickside.code_execution:run_code_dry_run"), "allow")
            test.eq(scope:evaluate(actor, "funcs.call", "kickside.code_execution:recommend_tools"), "allow")
            for _, excluded in ipairs({
                "kickside.code_execution:run_code",
                "kickside.code_execution:run_code_worker",
                "kickside.code_execution:generate_code_worker",
                "kickside.code_execution:resolve_sdk_tools",
                "kickside.code_execution:node_generate",
                "kickside.code_execution:assist",
                "kickside.code_execution:recommend_tools_api",
                "kickside.code_execution:sdk_reference",
                "kickside.code_execution.traits:run_code_tool",
            }) do
                test.eq(scope:evaluate(actor, "funcs.call", excluded), "undefined", excluded)
            end

            -- Canonical intent: tool_access policy grants the agent tools without exposing un-gated run_code
            local tool_decl = assert(registry.get("kickside.code_execution.security:code_execution_tools"))
            test.eq(tool_decl.meta.intent, "tool_access")
            test.eq(tool_decl.meta.surface, "kickside.code_execution")
            test.is_true(tool_decl.meta.private ~= true)
            local tool_policy = assert(security.policy("kickside.code_execution.security:code_execution_tools"))
            test.eq(tool_policy:evaluate(actor, "funcs.call", "kickside.code_execution.traits:run_code_tool"), "allow")
            test.eq(tool_policy:evaluate(actor, "funcs.call", "kickside.code_execution.traits:recommend_tools_tool"), "allow")
            test.eq(tool_policy:evaluate(actor, "access", "kickside.code_execution.traits:run_code_tool"), "allow")
            test.eq(tool_policy:evaluate(actor, "funcs.call", "kickside.code_execution:run_code"), "undefined")
            test.eq(tool_policy:evaluate(actor, "funcs.call", "kickside.code_execution:run_code_worker"), "undefined")
        end)
    end)
end
local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
