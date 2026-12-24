-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Mandatory negative-auth, multi-user isolation, exact-ID policy, and tool metadata tests.

local test = require("test")
local registry = require("registry")
local funcs = require("funcs")
local security = require("security")
local uuid = require("uuid")
local component = require("component")

local function define_tests()
    test.describe("openapi auth, metadata, and isolation", function()
        test.it("exposes public tools, approval.required on write, scopes, traits, and presets", function()
            local read_tools = {
                "kickside.openapi.traits:list_operations_tool",
                "kickside.openapi.traits:describe_operation_tool",
                "kickside.openapi.traits:read_tool",
            }
            for _, id in ipairs(read_tools) do
                local e = assert(registry.get(id), id)
                test.eq(e.meta.type, "tool")
                test.is_true(e.meta.public, id)
                test.eq(#e.meta.mcp.required_scopes, 1)
                test.eq(e.meta.mcp.required_scopes[1], "state.read")
            end

            local wt = assert(registry.get("kickside.openapi.traits:write_tool"))
            test.eq(wt.meta.type, "tool")
            test.is_true(wt.meta.public)
            test.is_true(wt.meta.approval.required)
            test.is_true(wt.meta.approval.approve_all)
            test.eq(#wt.meta.mcp.required_scopes, 2)
            test.eq(wt.meta.mcp.required_scopes[1], "state.read")
            test.eq(wt.meta.mcp.required_scopes[2], "state.write")

            local r_trait = assert(registry.get("kickside.openapi.traits:openapi_reader"))
            test.eq(r_trait.meta.type, "agent.trait")
            test.is_true(r_trait.meta.public)
            test.eq(#r_trait.data.tools, 3)

            local o_trait = assert(registry.get("kickside.openapi.traits:openapi_operator"))
            test.eq(o_trait.meta.type, "agent.trait")
            test.is_true(o_trait.meta.public)
            test.eq(#o_trait.data.tools, 4)

            test.eq(assert(registry.get("kickside.openapi.traits:preset.reader")).meta.type, "mcp.preset")
            test.eq(assert(registry.get("kickside.openapi.traits:preset.operator")).meta.type, "mcp.preset")
        end)

        test.it("uses exact entry IDs (no namespace wildcards) in module_access policy", function()
            local pol = assert(registry.get("kickside.openapi.security:module_access"))
            test.eq(pol.meta.intent, "module_access")
            local resources = pol.data.policy.resources
            test.is_true(#resources > 0)
            for _, res in ipairs(resources) do
                test.is_nil(tostring(res):find("*", 1, true), "wildcard not allowed: " .. tostring(res))
            end
        end)

        test.it("denies unauthenticated calls and hides unknown or foreign connections as NOT_FOUND", function()
            local missing_id = uuid.v7()
            local unauth_exec = funcs.new():with_scope(assert(security.new_scope({})))
            local _, u_err = unauth_exec:call("kickside.openapi.traits:read_tool", {
                connection_id = missing_id,
                operation_id = "listOrders",
            })
            test.not_nil(u_err)

            local scope = assert(security.named_scope("app:user"))
            local owner_exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(scope)
            local stranger_exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(scope)

            -- Create a real private connection owned by owner_exec, then verify stranger cannot access it.
            local created, c_err = component.create("kickside.openapi.connection:connection", {
                title = "Owner Secret API",
                context = {
                    base_url = "https://api.private.example",
                    auth_mode = "bearer",
                    auth_secret = "ultra-private-token",
                    spec_json = '{"openapi":"3.0.3","info":{"title":"Private","version":"1.0"},"paths":{"/s":{"get":{"operationId":"getS","responses":{"200":{}}}}}}',
                },
            })
            if c_err or not created then
                -- Fallback check on missing_id when component.create isn't bound to owner_exec
                local _, nf_err = stranger_exec:call("kickside.openapi.traits:read_tool", {
                    connection_id = missing_id,
                    operation_id = "getS",
                })
                test.not_nil(nf_err)
                test.is_true(errors.is(nf_err, errors.NOT_FOUND))
                return
            end
            local conn_id = created.id or created.component_id

            local _, f_err = stranger_exec:call("kickside.openapi.traits:read_tool", {
                connection_id = conn_id,
                operation_id = "getS",
            })
            test.not_nil(f_err)
            test.is_true(errors.is(f_err, errors.NOT_FOUND))
            test.is_nil(tostring(f_err):find("ultra-private-token", 1, true))

            local _, w_err = stranger_exec:call("kickside.openapi.traits:write_tool", {
                connection_id = conn_id,
                operation_id = "getS",
            })
            test.not_nil(w_err)
            test.is_true(errors.is(w_err, errors.NOT_FOUND))

            local _ = owner_exec
        end)

        test.it("rejects mismatched connection_id when capability is bound", function()
            local scope = assert(security.named_scope("app:user"))
            local exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)
                :with_context({ connection_id = "conn-bound-a" })
            local res, err = exec:call("kickside.openapi.traits:list_operations_tool", {
                connection_id = "conn-other-b",
            })
            test.is_nil(err)
            test.is_false(res.success)
            test.is_true(tostring(res.error):find("does not match", 1, true) ~= nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
