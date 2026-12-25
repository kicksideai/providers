-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Mandatory negative-auth, multi-user isolation, exact-ID policy, Secret hard-deny,
-- and approval/scope metadata tests for kickside/kubernetes.

local test = require("test")
local registry = require("registry")
local funcs = require("funcs")
local security = require("security")
local uuid = require("uuid")
local component = require("component")

local READ_TOOLS = {
    "kickside.kubernetes.traits:list_namespaces_tool",
    "kickside.kubernetes.traits:list_pods_tool",
    "kickside.kubernetes.traits:get_pod_logs_tool",
    "kickside.kubernetes.traits:list_deployments_tool",
    "kickside.kubernetes.traits:list_services_tool",
    "kickside.kubernetes.traits:list_events_tool",
    "kickside.kubernetes.traits:describe_resource_tool",
}

local WRITE_TOOLS = {
    "kickside.kubernetes.traits:scale_deployment_tool",
    "kickside.kubernetes.traits:restart_deployment_tool",
    "kickside.kubernetes.traits:delete_pod_tool",
}

local function define_tests()
    test.describe("kubernetes auth, metadata, and isolation", function()
        test.it("exposes 7 read tools, 3 approval-gated write tools, 2 traits, and 2 presets", function()
            for _, id in ipairs(READ_TOOLS) do
                local e = assert(registry.get(id), id)
                test.eq(e.meta.type, "tool")
                test.is_true(e.meta.public, id)
                test.eq(#e.meta.mcp.required_scopes, 1)
                test.eq(e.meta.mcp.required_scopes[1], "state.read")
            end

            for _, id in ipairs(WRITE_TOOLS) do
                local e = assert(registry.get(id), id)
                test.eq(e.meta.type, "tool")
                test.is_true(e.meta.public, id)
                test.is_true(e.meta.approval.required, id)
                test.is_true(e.meta.approval.approve_all, id)
                test.eq(#e.meta.mcp.required_scopes, 2)
                test.eq(e.meta.mcp.required_scopes[1], "state.read")
                test.eq(e.meta.mcp.required_scopes[2], "state.write")
            end

            local r_trait = assert(registry.get("kickside.kubernetes.traits:k8s_reader"))
            test.eq(r_trait.meta.type, "agent.trait")
            test.is_true(r_trait.meta.public)
            test.eq(r_trait.meta.icon, "tabler:brand-kubernetes")
            test.eq(#r_trait.data.tools, 7)

            local o_trait = assert(registry.get("kickside.kubernetes.traits:k8s_operator"))
            test.eq(o_trait.meta.type, "agent.trait")
            test.is_true(o_trait.meta.public)
            test.eq(o_trait.meta.icon, "tabler:brand-kubernetes")
            test.eq(#o_trait.data.tools, 10)

            test.eq(assert(registry.get("kickside.kubernetes.traits:preset.reader")).meta.type, "mcp.preset")
            test.eq(assert(registry.get("kickside.kubernetes.traits:preset.operator")).meta.type, "mcp.preset")

            local conn = assert(registry.get("kickside.kubernetes.connection:connection"))
            test.eq(conn.meta.icon, "tabler:brand-kubernetes")
            test.eq(conn.meta.provider, "kubernetes")
            test.eq(conn.meta.component.create.view, "kickside.kubernetes:connect_view")
            test.eq(conn.meta.secret_fields[1].path[1], "token")

            local field_types = {}
            for _, f in ipairs(conn.meta.credential_schema.fields) do
                field_types[f.key] = f.type
            end
            test.eq(field_types.api_url, "url")
            test.eq(field_types.insecure_skip_verify, "checkbox")
            test.eq(field_types.ca, "textarea")
            local upd_ep = registry.get("kickside.kubernetes.api:update_connection.endpoint")
            test.not_nil(upd_ep)
        end)

        test.it("uses exact entry IDs (no namespace wildcards) in module_access and module_runtime policies", function()
            for _, pid in ipairs({
                "kickside.kubernetes.security:module_access",
                "kickside.kubernetes.security:module_runtime",
            }) do
                local pol = assert(registry.get(pid), pid)
                local resources = pol.data.policy.resources
                test.is_true(#resources > 0)
                for _, res in ipairs(resources) do
                    test.is_true(tostring(res):find("*", 1, true) == nil, "wildcard not allowed: " .. tostring(res))
                end
            end
        end)

        test.it("denies unauthenticated calls and hides unknown or foreign connections as NOT_FOUND", function()
            local missing_id = uuid.v7()
            local unauth_exec = funcs.new():with_scope(assert(security.new_scope({})))
            local _, u_err = unauth_exec:call("kickside.kubernetes.traits:list_namespaces_tool", {
                connection_id = missing_id,
            })
            test.not_nil(u_err)

            local scope = assert(security.named_scope("app:user"))
            local stranger_exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(scope)

            local sa_secret = "k8s-owner-" .. uuid.v4()
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.kubernetes.connection:connection",
                meta = { class = "connection", provider = "kubernetes", title = "Owner Cluster" },
                private_context = {
                    api_url = "https://10.0.0.10:6443",
                    token = sa_secret,
                    namespace = "default",
                },
            })
            test.is_true(reg.success, tostring(reg.error))
            test.is_true(tostring(reg):find(sa_secret, 1, true) == nil)

            local _, nf_err = stranger_exec:call("kickside.kubernetes.traits:list_pods_tool", {
                connection_id = missing_id,
            })
            test.not_nil(nf_err, "missing_id should error")
            test.is_true(errors.is(nf_err, errors.NOT_FOUND), "missing_id err=" .. tostring(nf_err))

            local _, f_err = stranger_exec:call("kickside.kubernetes.traits:list_pods_tool", {
                connection_id = conn_id,
            })
            test.not_nil(f_err, "foreign read should error")
            test.is_true(errors.is(f_err, errors.NOT_FOUND), "foreign read err=" .. tostring(f_err))
            test.is_true(tostring(f_err):find(sa_secret, 1, true) == nil, "secret leaked in read err")

            local _, w_err = stranger_exec:call("kickside.kubernetes.traits:delete_pod_tool", {
                connection_id = conn_id,
                name = "web-0",
            })
            test.not_nil(w_err, "foreign write should error")
            test.is_true(errors.is(w_err, errors.NOT_FOUND), "foreign write err=" .. tostring(w_err))
            test.is_true(tostring(w_err):find(sa_secret, 1, true) == nil, "secret leaked in write err")

            -- Owner calling describe_resource on Secret is permanently denied.
            local _, sec_err = funcs.call("kickside.kubernetes.traits:describe_resource_tool", {
                connection_id = conn_id,
                kind = "secret",
                name = "db-credentials",
            })
            test.not_nil(sec_err, "secret describe should error")
            test.is_true(errors.is(sec_err, errors.PERMISSION_DENIED), "secret describe err=" .. tostring(sec_err))
            test.is_true(tostring(sec_err):find("Secret", 1, true) ~= nil, "secret describe message=" .. tostring(sec_err))
        end)

        test.it("rejects mismatched connection_id when capability is bound", function()
            local scope = assert(security.named_scope("app:user"))
            local exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)
                :with_context({ connection_id = "k8s-bound-a" })
            local res, err = exec:call("kickside.kubernetes.traits:list_namespaces_tool", {
                connection_id = "k8s-other-b",
            })
            test.is_nil(err)
            test.is_false(res.success)
            test.is_true(tostring(res.error):find("does not match", 1, true) ~= nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
