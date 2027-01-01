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

        test.it("denies private addresses and plain HTTP in the function for public services, which every entry calls", function()
            local required = {
                ["kickside.openapi.security:deny_private_http"] = true,
                ["kickside.openapi.security:deny_plain_http"] = true,
            }
            for _, id in ipairs({
                "kickside.openapi.connection:test_connection",
                "kickside.openapi.connection:discover_resources",
                "kickside.openapi.traits:list_operations_tool",
                "kickside.openapi.traits:describe_operation_tool",
                "kickside.openapi.traits:read_tool",
                "kickside.openapi.traits:write_tool",
            }) do
                local entry = assert(registry.get(id), id)
                test.eq(entry.data.imports.dispatch, "kickside.openapi.client:dispatch", id)
                test.is_nil(entry.data.imports.service, id)
            end
            local id = "kickside.openapi.client:execute"
            local entry = assert(registry.get(id), id)
            local attached = {}
            for _, p in ipairs((entry.data and entry.data.security and entry.data.security.policies) or {}) do
                attached[p] = true
            end
            test.is_nil(attached["kickside.openapi.security:deny_metadata_http"], id)
            for req_pol in pairs(required) do
                test.is_true(attached[req_pol] == true, id .. " missing " .. req_pol)
            end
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
            local stranger_exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(scope)

            -- Register a real private connection owned by the test actor, then verify stranger gets NOT_FOUND with zero secret leakage.
            local secret = "ultra-private-token-" .. uuid.v4()
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.openapi.connection:connection",
                meta = { class = "connection", provider = "openapi", title = "Owner Secret API" },
                private_context = {
                    base_url = "https://api.private.example",
                    auth_mode = "bearer",
                    auth_secret = secret,
                    spec_json = '{"openapi":"3.0.3","info":{"title":"Private","version":"1.0"},"paths":{"/s":{"get":{"operationId":"getS","responses":{"200":{}}}}}}',
                },
            })
            test.is_true(reg.success, tostring(reg.error))
            test.is_true(tostring(reg):find(secret, 1, true) == nil)

            local _, nf_err = stranger_exec:call("kickside.openapi.traits:read_tool", {
                connection_id = missing_id,
                operation_id = "getS",
            })
            test.not_nil(nf_err)
            test.is_true(errors.is(nf_err, errors.NOT_FOUND))

            local _, f_err = stranger_exec:call("kickside.openapi.traits:read_tool", {
                connection_id = conn_id,
                operation_id = "getS",
            })
            test.not_nil(f_err)
            test.is_true(errors.is(f_err, errors.NOT_FOUND))
            test.is_true(tostring(f_err):find(secret, 1, true) == nil)

            local _, w_err = stranger_exec:call("kickside.openapi.traits:write_tool", {
                connection_id = conn_id,
                operation_id = "getS",
            })
            test.not_nil(w_err)
            test.is_true(errors.is(w_err, errors.NOT_FOUND))
            test.is_true(tostring(w_err):find(secret, 1, true) == nil)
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
