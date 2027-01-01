local test = require("test")
local registry = require("registry")
local security = require("security")
local function define_tests()
    test.describe("Module access composition", function()
        test.it("admits exactly the listed endpoint identities", function()
            local policy_id = "kickside.kb10.security:kb10_endpoint_access"
            local declaration, declaration_err = registry.get(policy_id)
            test.is_nil(declaration_err)
            test.not_nil(declaration)
            test.is_nil(declaration.data.policy.conditions)
            local expected = {
                ["kickside.kb10.api:browse.endpoint"] = true,
                ["kickside.kb10.api:concepts_create.endpoint"] = true,
                ["kickside.kb10.api:concepts_delete.endpoint"] = true,
                ["kickside.kb10.api:concepts_move.endpoint"] = true,
                ["kickside.kb10.api:concepts_update.endpoint"] = true,
                ["kickside.kb10.api:delete_node.endpoint"] = true,
                ["kickside.kb10.api:documents_comments_create.endpoint"] = true,
                ["kickside.kb10.api:documents_comments_list.endpoint"] = true,
                ["kickside.kb10.api:documents_comments_resolve.endpoint"] = true,
                ["kickside.kb10.api:documents_create.endpoint"] = true,
                ["kickside.kb10.api:documents_get.endpoint"] = true,
                ["kickside.kb10.api:documents_live_get_updates.endpoint"] = true,
                ["kickside.kb10.api:documents_live_join.endpoint"] = true,
                ["kickside.kb10.api:documents_live_leave.endpoint"] = true,
                ["kickside.kb10.api:documents_live_presence.endpoint"] = true,
                ["kickside.kb10.api:documents_live_settle.endpoint"] = true,
                ["kickside.kb10.api:documents_live_updates.endpoint"] = true,
                ["kickside.kb10.api:documents_org_update.endpoint"] = true,
                ["kickside.kb10.api:documents_restore.endpoint"] = true,
                ["kickside.kb10.api:documents_suggestions_create.endpoint"] = true,
                ["kickside.kb10.api:documents_suggestions_list.endpoint"] = true,
                ["kickside.kb10.api:documents_suggestions_resolve.endpoint"] = true,
                ["kickside.kb10.api:documents_update.endpoint"] = true,
                ["kickside.kb10.api:documents_versions.endpoint"] = true,
                ["kickside.kb10.api:enrichment.endpoint"] = true,
                ["kickside.kb10.api:folders_create.endpoint"] = true,
                ["kickside.kb10.api:folders_delete.endpoint"] = true,
                ["kickside.kb10.api:folders_list.endpoint"] = true,
                ["kickside.kb10.api:folders_update.endpoint"] = true,
                ["kickside.kb10.api:graph.endpoint"] = true,
                ["kickside.kb10.api:maintenance_get.endpoint"] = true,
                ["kickside.kb10.api:reembed.endpoint"] = true,
                ["kickside.kb10.api:resummarize.endpoint"] = true,
                ["kickside.kb10.api:search.endpoint"] = true,
                ["kickside.kb10.api:source.endpoint"] = true,
                ["kickside.kb10.api:wiki_links_search.endpoint"] = true,
                ["kickside.kb10.api:wiki_page_connections.endpoint"] = true,
                ["kickside.kb10.api:wiki_page_update.endpoint"] = true,
                ["kickside.kb10.api:wiki_tree.endpoint"] = true,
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
            local requirement, err = registry.get("kickside.kb10.security:user_security_scope")
            test.is_nil(err)
            test.not_nil(requirement)
            test.eq(requirement.kind, "ns.requirement")
            test.eq(requirement.data.targets[1].entry, "kickside.kb10.security:kb10_endpoint_access")
            test.eq(requirement.data.targets[1].path, ".groups +=")
            local bundle = assert(registry.get("kickside.kb10.security:module_access"))
            local included = false
            for _, id in ipairs(bundle.meta.includes) do
                if id == "kickside.kb10.security:kb10_endpoint_access" then included = true end
            end
            test.is_true(included)
            local component = assert(registry.get("kickside.kb10.security:kb10_endpoint_access"))
            test.is_true(component.meta.private)
            -- Reusable packs may already contain the declared default group;
            -- the host binding must still be appended without unrelated grants.
            local found_host, seen = false, {}
            for _, group in ipairs(component.data.groups) do
                test.is_nil(seen[group], group)
                seen[group] = true
                test.is_true(group == "app:user" or group == requirement.data.default, group)
                if group == "app:user" then found_host = true end
            end
            test.is_true(found_host, "host user scope was not bound")
        end)
        test.it("admits owned member endpoints and rejects other modules", function()
            local policy, err = security.policy("kickside.kb10.security:kb10_endpoint_access")
            test.is_nil(err)
            test.not_nil(policy)
            local actor = security.new_actor("module-member", {})
            for _, id in ipairs({
                "kickside.kb10.api:browse.endpoint",
                "kickside.kb10.api:graph.endpoint",
                "kickside.kb10.api:search.endpoint",
                "kickside.kb10.api:delete_node.endpoint",
                "kickside.kb10.api:documents_comments_create.endpoint",
                "kickside.kb10.api:documents_comments_list.endpoint",
                "kickside.kb10.api:documents_comments_resolve.endpoint",
                "kickside.kb10.api:documents_create.endpoint",
                "kickside.kb10.api:documents_get.endpoint",
                "kickside.kb10.api:documents_live_get_updates.endpoint",
                "kickside.kb10.api:documents_live_join.endpoint",
                "kickside.kb10.api:documents_live_leave.endpoint",
                "kickside.kb10.api:documents_live_presence.endpoint",
                "kickside.kb10.api:documents_live_settle.endpoint",
                "kickside.kb10.api:documents_live_updates.endpoint",
                "kickside.kb10.api:documents_org_update.endpoint",
                "kickside.kb10.api:documents_restore.endpoint",
                "kickside.kb10.api:documents_suggestions_create.endpoint",
                "kickside.kb10.api:documents_suggestions_list.endpoint",
                "kickside.kb10.api:documents_suggestions_resolve.endpoint",
                "kickside.kb10.api:documents_update.endpoint",
                "kickside.kb10.api:documents_versions.endpoint",
                "kickside.kb10.api:folders_create.endpoint",
                "kickside.kb10.api:folders_delete.endpoint",
                "kickside.kb10.api:folders_list.endpoint",
                "kickside.kb10.api:folders_update.endpoint",
                "kickside.kb10.api:concepts_create.endpoint",
                "kickside.kb10.api:concepts_update.endpoint",
                "kickside.kb10.api:concepts_move.endpoint",
                "kickside.kb10.api:concepts_delete.endpoint",
                "kickside.kb10.api:source.endpoint",
                "kickside.kb10.api:enrichment.endpoint",
                "kickside.kb10.api:reembed.endpoint",
                "kickside.kb10.api:resummarize.endpoint",
                "kickside.kb10.api:maintenance_get.endpoint",
                "kickside.kb10.api:wiki_links_search.endpoint",
                "kickside.kb10.api:wiki_page_connections.endpoint",
                "kickside.kb10.api:wiki_page_update.endpoint",
                "kickside.kb10.api:wiki_tree.endpoint",
            }) do
                test.not_nil(registry.get(id), id)
                test.eq(policy:evaluate(actor, "access", id), "allow", id)
                test.eq(policy:evaluate(actor, "access", (id .. ".unlisted")), "undefined", id)
                test.eq(policy:evaluate(actor, "funcs.call", id), "undefined", id)
            end
            for _, id in ipairs({ "unrelated.module:list.endpoint", "kickside.kb10_extension:list.endpoint" }) do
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
            include("kickside.kb10.security:module_access")
            local declaration = registry.get("kickside.kb10.security:module_access")
            test.is_true(type(declaration.meta.title) == "string" and declaration.meta.title ~= "")
            test.eq(declaration.meta.intent, "module_access")
            test.eq(declaration.meta.surface, "kickside.kb10")
            test.is_true(declaration.meta.private ~= true)
            local scope, scope_err = security.new_scope(policies)
            test.is_nil(scope_err)
            local actor = security.new_actor("module-member", {})
            test.eq(scope:evaluate(actor, "registry.get", "kickside.kb10:text_limits"), "allow")
            local direct = assert(security.policy("kickside.kb10.security:module_access"))
            local expected = {
                ["kickside.kb10.api:browse.endpoint"] = true,
                ["kickside.kb10.api:concepts_create.endpoint"] = true,
                ["kickside.kb10.api:concepts_delete.endpoint"] = true,
                ["kickside.kb10.api:concepts_move.endpoint"] = true,
                ["kickside.kb10.api:concepts_update.endpoint"] = true,
                ["kickside.kb10.api:delete_node.endpoint"] = true,
                ["kickside.kb10.api:documents_comments_create.endpoint"] = true,
                ["kickside.kb10.api:documents_comments_list.endpoint"] = true,
                ["kickside.kb10.api:documents_comments_resolve.endpoint"] = true,
                ["kickside.kb10.api:documents_create.endpoint"] = true,
                ["kickside.kb10.api:documents_get.endpoint"] = true,
                ["kickside.kb10.api:documents_live_get_updates.endpoint"] = true,
                ["kickside.kb10.api:documents_live_join.endpoint"] = true,
                ["kickside.kb10.api:documents_live_leave.endpoint"] = true,
                ["kickside.kb10.api:documents_live_presence.endpoint"] = true,
                ["kickside.kb10.api:documents_live_settle.endpoint"] = true,
                ["kickside.kb10.api:documents_live_updates.endpoint"] = true,
                ["kickside.kb10.api:documents_org_update.endpoint"] = true,
                ["kickside.kb10.api:documents_restore.endpoint"] = true,
                ["kickside.kb10.api:documents_suggestions_create.endpoint"] = true,
                ["kickside.kb10.api:documents_suggestions_list.endpoint"] = true,
                ["kickside.kb10.api:documents_suggestions_resolve.endpoint"] = true,
                ["kickside.kb10.api:documents_update.endpoint"] = true,
                ["kickside.kb10.api:documents_versions.endpoint"] = true,
                ["kickside.kb10.api:enrichment.endpoint"] = true,
                ["kickside.kb10.api:folders_create.endpoint"] = true,
                ["kickside.kb10.api:folders_delete.endpoint"] = true,
                ["kickside.kb10.api:folders_list.endpoint"] = true,
                ["kickside.kb10.api:folders_update.endpoint"] = true,
                ["kickside.kb10.api:graph.endpoint"] = true,
                ["kickside.kb10.api:maintenance_get.endpoint"] = true,
                ["kickside.kb10.api:reembed.endpoint"] = true,
                ["kickside.kb10.api:resummarize.endpoint"] = true,
                ["kickside.kb10.api:search.endpoint"] = true,
                ["kickside.kb10.api:source.endpoint"] = true,
                ["kickside.kb10.api:wiki_links_search.endpoint"] = true,
                ["kickside.kb10.api:wiki_page_connections.endpoint"] = true,
                ["kickside.kb10.api:wiki_page_update.endpoint"] = true,
                ["kickside.kb10.api:wiki_tree.endpoint"] = true,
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
        end)

        test.it("binds all three policies in user_security_scope and uses exact-ID module_runtime without wildcards", function()
            local req = assert(registry.get("kickside.kb10.security:user_security_scope"))
            test.eq(#req.data.targets, 3)
            test.eq(req.data.targets[1].entry, "kickside.kb10.security:kb10_endpoint_access")
            test.eq(req.data.targets[2].entry, "kickside.kb10.security:module_access")
            test.eq(req.data.targets[3].entry, "kickside.kb10.security:module_runtime")

            local runtime = assert(registry.get("kickside.kb10.security:module_runtime"))
            for _, resource in ipairs(runtime.data.policy.resources or {}) do
                test.is_nil(tostring(resource):find("*", 1, true), "module_runtime must not use wildcards: " .. tostring(resource))
            end

            local runtime_policy = assert(security.policy("kickside.kb10.security:module_runtime"))
            local actor = security.new_actor("module-member", {})
            for _, forbidden in ipairs({
                "kickside.kb10.migrations:01_kb10_schema",
                "kickside.kb10.persist:node_store",
                "kickside.kb10.security:module_access",
                "kickside.kb10.engine:maintenance_worker",
                "kickside.kb10.injection:content_extractor",
                "kickside.kb10.injection:source_worker",
                "kickside.kb10.injection:digest_worker",
                "kickside.kb10.injection:source_repair_boot",
            }) do
                test.eq(runtime_policy:evaluate(actor, "funcs.call", forbidden), "undefined", forbidden)
            end
            test.eq(runtime_policy:evaluate(actor, "funcs.security", "kickside.kb10.binding:embed_func"), "undefined")
            test.eq(runtime_policy:evaluate(actor, "funcs.call", "kickside.kb10.binding:embed_func"), "allow")

            local access_policy = assert(security.policy("kickside.kb10.security:module_access"))
            test.eq(access_policy:evaluate(actor, "registry.get", "kickside.kb10.engine.live:process_config"), "allow")
            test.eq(access_policy:evaluate(actor, "registry.get", "kickside.kb10.engine.live:doc_room"), "undefined")
            -- Core reads the checkpoint declaration of the worker with the rights of the projection's owner.
            test.eq(access_policy:evaluate(actor, "registry.get", "kickside.kb10.injection:source_worker_proc"), "allow")
        end)
        test.it("lets a member find and call every tool and status reader that runs with a member's rights", function()
            local access = assert(security.policy("kickside.kb10.security:module_access"))
            local runtime = assert(security.policy("kickside.kb10.security:module_runtime"))
            local actor = security.new_actor("module-member", {})
            local found = {}
            for _, kind in ipairs({ "tool", "automation.publication_outcomes_reader" }) do
                local entries = assert(registry.find({ [".kind"] = "function.lua", ["meta.type"] = kind }))
                for _, entry in ipairs(entries) do
                    local id = tostring(entry.id)
                    if id:sub(1, #"kickside.kb10") == "kickside.kb10" then
                        found[id] = true
                        test.eq(access:evaluate(actor, "registry.get", id), "allow", id)
                        test.eq(runtime:evaluate(actor, "funcs.call", id), "allow", id)
                    end
                end
            end
            for _, id in ipairs({
                "kickside.kb10.injection:publication_outcomes",
                "kickside.kb10.graph:browse_tree",
                "kickside.kb10.graph:create_concept",
                "kickside.kb10.graph:attach_document",
                "kickside.kb10.graph:move_document",
                "kickside.kb10.graph:get_concept_documents",
                "kickside.kb10.graph:merge_concept",
            }) do
                test.is_true(found[id] == true, id)
            end
        end)
    end)
end
local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
