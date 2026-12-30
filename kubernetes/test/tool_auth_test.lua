-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Mandatory negative-auth, multi-user isolation, exact-ID policy, Secret hard-deny,
-- and approval/scope metadata tests for kickside/kubernetes.

local test = require("test")
local registry = require("registry")
local funcs = require("funcs")
local security = require("security")
local uuid = require("uuid")
local component = require("component")
local handlers = require("handlers")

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

        test.it("blocks IPv6 metadata endpoints at policy layer and restricts POST /kubernetes/test-connection to admins", function()
            local actor = security.new_actor("k8s-policy-probe", {})
            local deny_meta, dm_err = security.policy("kickside.kubernetes.security:deny_metadata_http")
            test.is_nil(dm_err)
            for _, target in ipairs({
                "https://[::169.254.169.254]/latest/meta-data/",
                "https://[::a9fe:a9fe]/latest/meta-data/",
                "https://[64:ff9b::169.254.169.254]/latest/meta-data/",
                "https://[64:ff9b::a9fe:a9fe]/latest/meta-data/",
                "https://[64:ff9b:1::1]/latest/meta-data/",
                "https://[0:0:0:0:0:ffff:a9fe:a9fe]/latest/meta-data/",
                "http://[::169.254.169.254]/latest/meta-data/",
                "http://[::a9fe:a9fe]/latest/meta-data/",
                "http://[64:ff9b::169.254.169.254]/latest/meta-data/",
                "http://[64:ff9b::a9fe:a9fe]/latest/meta-data/",
                "http://[64:ff9b:1::1]/latest/meta-data/",
                "http://[0:0:0:0:0:ffff:a9fe:a9fe]/latest/meta-data/",
                "http://169.254.169.254/latest/meta-data/",
                "http://metadata.google.internal/computeMetadata/v1/",
            }) do
                test.eq(deny_meta:evaluate(actor, "http_client.request", target), "deny", "expected deny for " .. target)
            end

            -- module_access dispatches the connection check; the HTTP endpoint needs its own access grant
            local mod_pol = assert(security.policy("kickside.kubernetes.security:module_access"))
            local member_actor = security.new_actor(uuid.v7(), {})
            test.eq(mod_pol:evaluate(member_actor, "access", "kickside.kubernetes.api:test_connection.endpoint"), "undefined")
            test.eq(mod_pol:evaluate(member_actor, "funcs.call", "kickside.kubernetes.api:test_connection"), "allow")

            local probe_pol = assert(security.policy("app:allow_probe_call"))

            -- Unauthenticated -> 401
            local unauth_res = assert(funcs.new():with_scope(assert(security.new_scope({ probe_pol }))):call("app:test_connection_probe", { no_actor = true }))
            test.eq(unauth_res.status, 401)

            -- Non-admin member with module_access only -> 403
            local member_scope = assert(security.new_scope({ mod_pol, probe_pol }))
            local member_res = assert(funcs.new():with_actor(member_actor):with_scope(member_scope):call("app:test_connection_probe", {}))
            test.eq(member_res.status, 403)

            -- Admin -> 200
            local admin_pol = assert(security.policy("app:admin"))
            local admin_scope = assert(security.new_scope({ admin_pol }))
            local admin_res = assert(funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(admin_scope):call("app:test_connection_probe", {}))
            test.eq(admin_res.status, 200)
            test.is_true(admin_res.body.success)
        end)
    end)
end

local function probe_test_connection(args: any)
    local orig_svc = handlers._service
    local orig_sec = handlers._security
    handlers._service = {
        test_raw_config = function()
            return { success = true, version = "1.31.0", namespace_count = 1 }, nil
        end,
    }
    if type(args) == "table" and (args :: { [string]: any }).no_actor == true then
        handlers._security = {
            actor = function() return nil end,
            can = orig_sec.can,
        }
    end
    local status: number? = nil
    local body: any = nil
    local req = {
        body_json = function() return { api_url = "https://10.0.0.10:6443", token = "tok" }, nil end,
    }
    local res = {
        set_content_type = function() end,
        set_status = function(_self: any, code: number) status = code end,
        write_json = function(_self: any, payload: any) body = payload end,
    }
    local ok, err = pcall(handlers.handle_test_connection, req, res)
    handlers._service = orig_svc
    handlers._security = orig_sec
    if not ok then error(err) end
    return { status = status, body = body }
end

return {
    run = test.run_cases(define_tests),
    probe_test_connection = probe_test_connection,
}
