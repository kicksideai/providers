-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Mandatory negative-auth, multi-user isolation, exact-ID policy, and metadata tests.

local test = require("test")
local registry = require("registry")
local funcs = require("funcs")
local security = require("security")
local uuid = require("uuid")
local component = require("component")

local function define_tests()
    test.describe("teams auth, metadata, and isolation", function()
        test.it("exposes public tools, approval.required on send, scopes, traits, and presets", function()
            for _, id in ipairs({
                "kickside.teams.traits:list_conversations_tool",
                "kickside.teams.traits:read_tool",
            }) do
                local e = assert(registry.get(id), id)
                test.eq(e.meta.type, "tool")
                test.is_true(e.meta.public, id)
                test.eq(#e.meta.mcp.required_scopes, 1)
                test.eq(e.meta.mcp.required_scopes[1], "state.read")
            end

            local st = assert(registry.get("kickside.teams.traits:send_message_tool"))
            test.eq(st.meta.type, "tool")
            test.is_true(st.meta.public)
            test.is_true(st.meta.approval.required)
            test.is_true(st.meta.approval.approve_all)
            test.eq(#st.meta.mcp.required_scopes, 2)
            test.eq(st.meta.mcp.required_scopes[1], "state.read")
            test.eq(st.meta.mcp.required_scopes[2], "state.write")

            local r_trait = assert(registry.get("kickside.teams.traits:teams_reader"))
            test.eq(r_trait.meta.type, "agent.trait")
            test.is_true(r_trait.meta.public)
            test.eq(#r_trait.data.tools, 2)

            local o_trait = assert(registry.get("kickside.teams.traits:teams_operator"))
            test.eq(o_trait.meta.type, "agent.trait")
            test.is_true(o_trait.meta.public)
            test.eq(#o_trait.data.tools, 3)

            test.eq(assert(registry.get("kickside.teams.traits:preset.reader")).meta.type, "mcp.preset")
            test.eq(assert(registry.get("kickside.teams.traits:preset.operator")).meta.type, "mcp.preset")
        end)

        test.it("uses exact entry IDs (no namespace wildcards) in module_access policy", function()
            local pol = assert(registry.get("kickside.teams.security:module_access"))
            test.eq(pol.meta.intent, "module_access")
            local resources = pol.data.policy.resources
            test.is_true(#resources > 0)
            for _, res in ipairs(resources) do
                test.is_true(tostring(res):find("*", 1, true) == nil, "wildcard not allowed: " .. tostring(res))
            end

            -- get_status must be config-only with no secret/HTTP policies; test_connection must not carry secret_list_dispatch.
            local gs = assert(registry.get("kickside.teams.connection:get_status"))
            test.is_nil(gs.data.security and gs.data.security.policies, "get_status must not attach secret or HTTP policies")
            local tc = assert(registry.get("kickside.teams.connection:test_connection"))
            for _, p in ipairs((tc.data.security and tc.data.security.policies) or {}) do
                test.is_true(tostring(p) ~= "kickside.teams.security:secret_list_dispatch",
                    "test_connection must not scan all Teams connections via secret_list_dispatch")
            end
        end)

        test.it("denies unauthenticated calls and hides unknown or foreign connections as NOT_FOUND", function()
            local missing_id = uuid.v7()
            local unauth_exec = funcs.new():with_scope(assert(security.new_scope({})))
            local _, u_err = unauth_exec:call("kickside.teams.traits:list_conversations_tool", {
                connection_id = missing_id,
            })
            test.not_nil(u_err)

            local scope = assert(security.named_scope("app:user"))
            local stranger_exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(scope)

            local secret = "teams-private-secret-" .. uuid.v4()
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.teams.connection:connection",
                meta = { class = "connection", provider = "teams", title = "Owner Teams Bot" },
                private_context = {
                    tenant_id = "botframework.com",
                    app_id = "app-owner-1",
                    app_secret = secret,
                    service_url = "https://smba.trafficmanager.net/amer",
                },
            })
            test.is_true(reg.success, tostring(reg.error))
            test.is_true(tostring(reg):find(secret, 1, true) == nil)

            local _, nf_err = stranger_exec:call("kickside.teams.traits:read_tool", {
                connection_id = missing_id,
                conversation_id = "c1",
            })
            test.not_nil(nf_err)
            test.is_true(errors.is(nf_err, errors.NOT_FOUND))

            local _, f_err = stranger_exec:call("kickside.teams.traits:read_tool", {
                connection_id = conn_id,
                conversation_id = "c1",
            })
            test.not_nil(f_err)
            test.is_true(errors.is(f_err, errors.NOT_FOUND))
            test.is_true(tostring(f_err):find(secret, 1, true) == nil)

            local _, w_err = stranger_exec:call("kickside.teams.traits:send_message_tool", {
                connection_id = conn_id,
                conversation_id = "c1",
                text = "denied",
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
            local res, err = exec:call("kickside.teams.traits:list_conversations_tool", {
                connection_id = "conn-other-b",
            })
            test.is_nil(err)
            test.is_false(res.success)
            test.is_true(tostring(res.error):find("does not match", 1, true) ~= nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
