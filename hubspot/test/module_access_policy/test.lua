local test = require("test")
local registry = require("registry")
local security = require("security")
local function define_tests()
    test.describe("Module access composition", function()
        test.it("admits exactly the listed endpoint identities", function()
            local policy_id = "kickside.hubspot.security:module_access"
            local declaration, declaration_err = registry.get(policy_id)
            test.is_nil(declaration_err)
            test.not_nil(declaration)
            local expected = {
            }
            local runtime, runtime_err = registry.get(declaration.meta.includes[1])
            test.is_nil(runtime_err)
            test.not_nil(runtime)
            test.is_true(#declaration.data.policy.resources > 0)
            test.eq(#declaration.data.policy.resources, #runtime.data.policy.resources)
            for index, resource in ipairs(runtime.data.policy.resources) do
                test.eq(declaration.data.policy.resources[index], resource)
            end
            test.eq(#declaration.data.policy.actions, #runtime.data.policy.actions)
            for index, action in ipairs(runtime.data.policy.actions) do
                test.eq(declaration.data.policy.actions[index], action)
                test.is_true(action ~= "access", action)
            end
            test.eq(declaration.data.policy.effect, runtime.data.policy.effect)
            local runtime_policy, runtime_policy_err = security.policy(tostring(runtime.id))
            test.is_nil(runtime_policy_err)
            local entries, entries_err = registry.find({})
            test.is_nil(entries_err)
            local actor = security.new_actor("runtime-grant-member", {})
            local member_policy, member_policy_err = security.policy(policy_id)
            test.is_nil(member_policy_err)
            for _, entry in ipairs(entries) do
                for _, action in ipairs(runtime.data.policy.actions) do
                    test.eq(member_policy:evaluate(actor, action, tostring(entry.id)),
                        runtime_policy:evaluate(actor, action, tostring(entry.id)), tostring(entry.id))
                end
            end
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
            local policy, err = security.policy("kickside.hubspot.security:module_access")
            test.is_nil(err)
            test.not_nil(policy)
            local actor = security.new_actor("module-member", {})
            for _, id in ipairs({

            }) do
                test.not_nil(registry.get(id), id)
                test.eq(policy:evaluate(actor, "access", id), "allow", id)
                test.eq(policy:evaluate(actor, "access", (id .. ".unlisted")), "undefined", id)
                test.eq(policy:evaluate(actor, "funcs.call", id), "undefined", id)
            end
            for _, id in ipairs({ "unrelated.module:list.endpoint", "kickside.hubspot_extension:list.endpoint" }) do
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
            include("kickside.hubspot.security:module_access")
            local declaration = registry.get("kickside.hubspot.security:module_access")
            test.is_true(type(declaration.meta.title) == "string" and declaration.meta.title ~= "")
            test.eq(declaration.meta.intent, "module_access")
            test.eq(declaration.meta.surface, "kickside.hubspot")
            test.is_true(declaration.meta.private ~= true)
            local scope, scope_err = security.new_scope(policies)
            test.is_nil(scope_err)
            local actor = security.new_actor("module-member", {})
            test.eq(scope:evaluate(actor, "registry.get", "kickside.hubspot:endpoints"), "allow")
            for _, action in ipairs({ "access", "registry.get", "funcs.call" }) do
                test.eq(scope:evaluate(actor, action, "unrelated.module:list.endpoint"), "undefined", action)
            end
        end)
        test.it("uses exact-ID least-privilege policies without wildcards, denies internal/security/files, and defines tool_access presets (HS-1, HS-8)", function()
            local declaration = registry.get("kickside.hubspot.security:module_access")
            local runtime = registry.get("kickside.hubspot.security:module_runtime")
            test.not_nil(declaration)
            test.not_nil(runtime)
            for _, inc in ipairs(declaration.meta.includes or {}) do
                test.is_nil(tostring(inc):find("deny_", 1, true), "deny policy must not be in module_access.meta.includes: " .. tostring(inc))
            end
            for _, entry in ipairs({ declaration, runtime }) do
                for _, resource in ipairs(entry.data.policy.resources or {}) do
                    test.is_nil(tostring(resource):find("*", 1, true), "wildcard resource forbidden: " .. tostring(resource))
                end
            end
            local policy = assert(security.policy("kickside.hubspot.security:module_access"))
            local actor = security.new_actor("module-member", {})
            for _, blocked in ipairs({
                "kickside.hubspot.security:secret_context_dispatch",
                "kickside.hubspot.security:secret_context_read",
                "kickside.hubspot.files:fetch_attachment",
                "kickside.hubspot.client:api",
                "kickside.hubspot.client:transport",
                "kickside.hubspot.source:pull_core",
                "kickside.hubspot.sink:object_sink",
                "kickside.hubspot.connection:connection_implementation",
            }) do
                test.eq(policy:evaluate(actor, "registry.get", blocked), "undefined", blocked)
                test.eq(policy:evaluate(actor, "funcs.call", blocked), "undefined", blocked)
            end
            local reader_pol = assert(security.policy("kickside.hubspot.security:reader_tools"))
            local writer_pol = assert(security.policy("kickside.hubspot.security:writer_tools"))
            test.eq(reader_pol:evaluate(actor, "registry.get", "kickside.hubspot.traits:preset.reader"), "allow")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.hubspot.traits:read_tool"), "allow")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.hubspot.traits:write_tool"), "undefined")
            test.eq(writer_pol:evaluate(actor, "registry.get", "kickside.hubspot.traits:preset.writer"), "allow")
            test.eq(writer_pol:evaluate(actor, "funcs.call", "kickside.hubspot.traits:read_tool"), "allow")
            test.eq(writer_pol:evaluate(actor, "funcs.call", "kickside.hubspot.traits:write_tool"), "allow")

            -- Scoped CRM attachment_parsers group policy grants fetch_attachment + attachment_fetcher
            -- without exposing fetch_attachment to general module_access users.
            local fetcher_entry = registry.get("kickside.hubspot.files:crm_attachment_fetcher_call")
            test.not_nil(fetcher_entry)
            test.eq(fetcher_entry.meta.private, true)
            test.eq(fetcher_entry.data.groups[1], "kickside.crm.files:attachment_parsers")
            local fetcher_pol = assert(security.policy("kickside.hubspot.files:crm_attachment_fetcher_call"))
            test.eq(fetcher_pol:evaluate(actor, "funcs.call", "kickside.hubspot.files:fetch_attachment"), "allow")
            test.eq(fetcher_pol:evaluate(actor, "funcs.call", "kickside.hubspot.traits:write_tool"), "undefined")
            local decl_pol = assert(security.policy("kickside.hubspot.files:crm_attachment_parser_declaration"))
            test.eq(decl_pol:evaluate(actor, "registry.get", "kickside.hubspot.files:attachment_fetcher"), "allow")
            test.eq(decl_pol:evaluate(actor, "registry.find", "kickside.hubspot.files:attachment_fetcher"), "allow")
        end)
    end)
end
local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
