local test = require("test")
local registry = require("registry")
local security = require("security")
local function define_tests()
    test.describe("Module access composition", function()
        test.it("admits exactly the listed endpoint identities", function()
            local policy_id = "kickside.google.security:module_access"
            local declaration, declaration_err = registry.get(policy_id)
            test.is_nil(declaration_err)
            test.not_nil(declaration)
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
            local endpoints, find_err = registry.find({[".kind"] = "http.endpoint"})
            test.is_nil(find_err)
            for _, entry in ipairs(endpoints) do
                local id = tostring(entry.id)
                test.eq(member_policy:evaluate(actor, "access", id), "undefined", id)
            end
        end)
        test.it("admits owned member endpoints and rejects other modules", function()
            local id = "kickside.google.security:drive_picker_access"
            local policy, err = security.policy(id)
            test.is_nil(err)
            test.not_nil(policy)
            local declaration = registry.get("kickside.google.security:module_access")
            test.eq(declaration.meta.includes[2], id)
            local actor = security.new_actor("module-member", {})
            local expected = {
                ["kickside.google.api:drive_picker.endpoint"] = true,
            }
            local endpoints = assert(registry.find({[".kind"] = "http.endpoint"}))
            for _, endpoint in ipairs(endpoints) do
                local endpoint_id = tostring(endpoint.id)
                test.eq(policy:evaluate(actor, "access", endpoint_id), expected[endpoint_id] and "allow" or "undefined", endpoint_id)
                test.eq(policy:evaluate(actor, "funcs.call", endpoint_id), "undefined", endpoint_id)
            end
            for endpoint_id in pairs(expected) do
                test.not_nil(registry.get(endpoint_id), endpoint_id)
                test.eq(policy:evaluate(actor, "access", endpoint_id .. ".unlisted"), "undefined", endpoint_id)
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
            include("kickside.google.security:module_access")
            local declaration = registry.get("kickside.google.security:module_access")
            test.is_true(type(declaration.meta.title) == "string" and declaration.meta.title ~= "")
            test.eq(declaration.meta.intent, "module_access")
            test.eq(declaration.meta.surface, "kickside.google")
            test.is_true(declaration.meta.private ~= true)
            local scope, scope_err = security.new_scope(policies)
            test.is_nil(scope_err)
            local actor = security.new_actor("module-member", {})
            test.eq(scope:evaluate(actor, "registry.get", "kickside.google:types"), "allow")
            for _, action in ipairs({ "access", "registry.get", "funcs.call" }) do
                test.eq(scope:evaluate(actor, action, "unrelated.module:list.endpoint"), "undefined", action)
            end
        end)
        test.it("excludes sheets_importer and sheets_import_tool from default module access and grants them via sheets_importer_access", function()
            local actor = security.new_actor("module-member", {})
            local module_access = assert(security.policy("kickside.google.security:module_access"))
            local module_runtime = assert(security.policy("kickside.google.security:module_runtime"))
            local importer_access = assert(security.policy("kickside.google.security:sheets_importer_access"))
            for _, resource in ipairs({
                "kickside.google.traits:sheets_importer",
                "kickside.google.traits:sheets_import_tool",
            }) do
                test.eq(module_access:evaluate(actor, "registry.get", resource), "undefined", resource)
                test.eq(module_access:evaluate(actor, "funcs.call", resource), "undefined", resource)
                test.eq(module_runtime:evaluate(actor, "funcs.call", resource), "undefined", resource)
                test.eq(importer_access:evaluate(actor, "registry.get", resource), "allow", resource)
                test.eq(importer_access:evaluate(actor, "registry.find", resource), "allow", resource)
                test.eq(importer_access:evaluate(actor, "funcs.call", resource), "allow", resource)
            end
        end)
        test.it("excludes Google Ads tools, traits, and private developer token from module_access and grants Ads via tool_access policies", function()
            local actor = security.new_actor("module-member", {})
            local module_access = assert(security.policy("kickside.google.security:module_access"))
            local module_runtime = assert(security.policy("kickside.google.security:module_runtime"))
            local ads_reader = assert(security.policy("kickside.google.security:ads_reader_access"))
            local ads_operator = assert(security.policy("kickside.google.security:ads_operator_access"))

            -- Private developer token env var MUST NEVER be in module_access or module_runtime
            test.eq(module_access:evaluate(actor, "env.get", "kickside.google:ads_developer_token"), "undefined")
            test.eq(module_access:evaluate(actor, "registry.get", "kickside.google:ads_developer_token"), "undefined")
            test.eq(module_runtime:evaluate(actor, "env.get", "kickside.google:ads_developer_token"), "undefined")

            for _, resource in ipairs({
                "kickside.google.traits:ads_reader",
                "kickside.google.traits:ads_read_tool",
                "kickside.google.traits:preset.ads_reader",
            }) do
                test.eq(module_access:evaluate(actor, "funcs.call", resource), "undefined", resource)
                test.eq(module_runtime:evaluate(actor, "funcs.call", resource), "undefined", resource)
                test.eq(ads_reader:evaluate(actor, "funcs.call", resource), "allow", resource)
                test.eq(ads_operator:evaluate(actor, "funcs.call", resource), "allow", resource)
            end

            for _, resource in ipairs({
                "kickside.google.traits:ads_writer",
                "kickside.google.traits:ads_write_tool",
                "kickside.google.traits:preset.ads_operator",
            }) do
                test.eq(module_access:evaluate(actor, "funcs.call", resource), "undefined", resource)
                test.eq(module_runtime:evaluate(actor, "funcs.call", resource), "undefined", resource)
                test.eq(ads_reader:evaluate(actor, "funcs.call", resource), "undefined", resource)
                test.eq(ads_operator:evaluate(actor, "funcs.call", resource), "allow", resource)
            end

            -- ads_settings_read MUST NOT grant admin list_settings.endpoint
            local settings_read = assert(security.policy("kickside.google.security:ads_settings_read"))
            test.eq(settings_read:evaluate(actor, "funcs.call", "kickside.settings:get_namespace"), "allow")
            test.eq(settings_read:evaluate(actor, "access", "kickside.settings.api:list_settings.endpoint"), "undefined")
            test.eq(settings_read:evaluate(actor, "funcs.call", "kickside.settings.api:list_settings.endpoint"), "undefined")

            -- ads_http_egress_policy allows strictly https://googleads.googleapis.com(:443)?/v<N>/
            local egress = assert(security.policy("kickside.google.security:ads_http_egress_policy"))
            test.eq(egress:evaluate(actor, "http_client.request", "https://googleads.googleapis.com/v26/customers:listAccessibleCustomers"), "allow")
            test.eq(egress:evaluate(actor, "http_client.request", "https://googleads.googleapis.com:443/v26/customers/1234567890/googleAds:search"), "allow")
            test.eq(egress:evaluate(actor, "http_client.request", "https://evil.example.com/v26/customers:listAccessibleCustomers"), "undefined")
            test.eq(egress:evaluate(actor, "http_client.request", "http://googleads.googleapis.com/v26/customers:listAccessibleCustomers"), "undefined")
        end)
    end)
end
local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
