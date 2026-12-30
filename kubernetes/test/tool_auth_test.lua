-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Mandatory negative-auth, multi-user isolation, exact-ID policy, Secret hard-deny,
-- and approval/scope metadata tests for kickside/kubernetes.

local test = require("test")
local contract = require("contract")
local registry = require("registry")
local funcs = require("funcs")
local security = require("security")
local uuid = require("uuid")
local component = require("component")
local create_policy = require("create_policy")
local handlers = require("handlers")
local update_handler = require("update_handler")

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
            local field_defaults = {}
            for _, f in ipairs(conn.meta.credential_schema.fields) do
                field_types[f.key] = f.type
                field_defaults[f.key] = f.default
            end
            test.eq(field_types.api_url, "url")
            test.eq(field_types.insecure_skip_verify, "checkbox")
            test.eq(field_types.ca, "textarea")
            test.eq(field_types.timeout_seconds, "number")
            test.eq(field_defaults.timeout_seconds, 30)
            test.eq(field_types.default_tail_lines, "number")
            test.eq(field_defaults.default_tail_lines, 200)

            local cp_err = create_policy.validate_private_context(conn, {
                api_url = "https://10.0.0.10:6443",
                token = "sa-token-schema-test",
                namespace = "default",
                timeout_seconds = 30,
                default_tail_lines = 200,
                insecure_skip_verify = false,
            })
            test.is_nil(cp_err)

            local upd_ep = registry.get("kickside.kubernetes.api:update_connection.endpoint")
            test.not_nil(upd_ep)
        end)

        test.it("delegates get_status purely to base_connection with no secret/HTTP policies or live probes", function()
            local gs = assert(registry.get("kickside.kubernetes.connection:get_status"))
            local pols = gs.data and gs.data.security and gs.data.security.policies or {}
            test.eq(#pols, 0, "get_status must not attach secret or HTTP policies")
            local imports = gs.data and gs.data.imports or {}
            test.is_nil(imports.service, "get_status must not import service/HTTP client")

            local conn_id = uuid.v4()
            local svc = assert(component.get_service())
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.kubernetes.connection:connection",
                meta = { class = "connection", provider = "kubernetes", title = "Status Cluster", connection_state = "connected" },
                private_context = {
                    api_url = "https://10.0.0.10:6443",
                    token = "k8s-status-no-http-tok",
                    namespace = "default",
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            local def = assert(contract.get("kickside.connection:connection"))
            local inst, o_err = def:open("kickside.kubernetes.connection:connection", { component_id = conn_id })
            test.is_nil(o_err)
            test.not_nil(inst)

            local st, st_err = inst:get_status({})
            test.is_nil(st_err)
            test.is_true(st.success)
            test.eq(st.status, "connected")
            test.eq(st.details.provider, "kubernetes")
            test.eq(st.details.name, "Status Cluster")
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

            -- A stored default namespace is checked only by the tools that use it
            local bad_ns_id = uuid.v4()
            local bad_reg = svc:register({
                component_id = bad_ns_id,
                impl_id = "kickside.kubernetes.connection:connection",
                meta = { class = "connection", provider = "kubernetes", title = "Bad NS Cluster" },
                private_context = {
                    api_url = "https://10.0.0.10:6443",
                    token = "sa-tok-bad-ns",
                    namespace = "../kube-system",
                },
            })
            test.is_true(bad_reg.success, tostring(bad_reg.error))
            local bad_res, bad_err = funcs.call("kickside.kubernetes.traits:list_namespaces_tool", {
                connection_id = bad_ns_id,
            })
            test.is_nil((tostring(bad_err or (bad_res and bad_res.error) or ""):find("RFC-1123", 1, true)))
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

        test.it("restricts POST /kubernetes/test-connection to admins and lets the connection owner update it", function()
            local mod_pol = assert(security.policy("kickside.kubernetes.security:module_access"))
            local member_actor = security.new_actor(uuid.v7(), {})
            test.eq(mod_pol:evaluate(member_actor, "access", "kickside.kubernetes.api:test_connection.endpoint"), "undefined")
            test.eq(mod_pol:evaluate(member_actor, "funcs.call", "kickside.kubernetes.api:test_connection"), "undefined")
            test.eq(mod_pol:evaluate(member_actor, "funcs.call", "kickside.kubernetes.api:update_connection"), "allow")

            local probe_pol = assert(security.policy("app:allow_probe_call"))
            local unauth_res = assert(funcs.new():with_scope(assert(security.new_scope({ probe_pol }))):call("app:test_connection_probe", { no_actor = true }))
            test.eq(unauth_res.status, 401)

            local member_scope = assert(security.new_scope({ mod_pol, probe_pol }))
            local member_res = assert(funcs.new():with_actor(member_actor):with_scope(member_scope):call("app:test_connection_probe", {}))
            test.eq(member_res.status, 403)

            local admin_pol = assert(security.policy("app:admin"))
            local admin_scope = assert(security.new_scope({ admin_pol }))
            local admin_res = assert(funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(admin_scope):call("app:test_connection_probe", {}))
            test.eq(admin_res.status, 200)
            test.is_true(admin_res.body.success)

            local u_unauth = assert(funcs.new():with_scope(assert(security.new_scope({ probe_pol }))):call("app:update_connection_probe", { no_actor = true }))
            test.eq(u_unauth.status, 401)
            test.is_false(u_unauth.updated)

            local sent = {
                api_url = "https://10.0.0.10:6443",
                token = "sa-valid-tok",
                timeout_seconds = 45,
                default_tail_lines = 500,
            }
            local u_ok = assert(funcs.new():with_actor(member_actor):with_scope(member_scope):call("app:update_connection_probe", {
                name = "Prod K8s",
                private_context = sent,
            }))
            test.eq(u_ok.status, 200, tostring(u_ok.body and u_ok.body.error))
            test.is_true(u_ok.probed)
            test.is_true(u_ok.updated)
            test.eq(u_ok.saved_context.timeout_seconds, 45)
            test.eq(u_ok.saved_context.default_tail_lines, 500)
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

local function probe_update_connection(args: any)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local orig_svc = update_handler._service
    local orig_sec = update_handler._security
    local orig_cmp = update_handler._component
    local probed = false
    local updated = false
    local saved_context: any = nil

    update_handler._service = {
        test_raw_config = function()
            probed = true
            return { success = true, version = "1.31.0", namespace_count = 2, sample_namespaces = { "apps", "prod" } }, nil
        end,
    }
    update_handler._component = {
        ACCESS = orig_cmp.ACCESS,
        validate_access = function() return true, nil end,
        get_service = function()
            return {
                get = function()
                    return { component = { impl_id = "kickside.kubernetes.connection:connection" } }
                end,
                update = function(_self: any, req: any)
                    updated = true
                    for _, cmd in ipairs(req.commands or {}) do
                        if cmd.type == "SET_CONTEXT" then
                            saved_context = cmd.payload.private_context
                        end
                    end
                    return { success = true }, nil
                end,
            }, nil
        end,
    }
    if a.no_actor == true then
        update_handler._security = {
            actor = function() return nil end,
            can = orig_sec.can,
        }
    end

    local status: number? = nil
    local body: any = nil
    local req_priv = a.private_context or { api_url = "https://10.0.0.10:6443", token = "tok" }
    local req = {
        param = function(_self: any, k: string) return k == "id" and "conn-k8s-1" or nil end,
        body_json = function() return { name = a.name, private_context = req_priv }, nil end,
    }
    local res = {
        set_content_type = function() end,
        set_status = function(_self: any, code: number) status = code end,
        write_json = function(_self: any, payload: any) body = payload end,
    }
    local ok, err = pcall(update_handler.handle_update_connection, req, res)
    update_handler._service = orig_svc
    update_handler._security = orig_sec
    update_handler._component = orig_cmp
    if not ok then error(err) end
    return { status = status, body = body, probed = probed, updated = updated, saved_context = saved_context }
end

return {
    run = test.run_cases(define_tests),
    probe_test_connection = probe_test_connection,
    probe_update_connection = probe_update_connection,
}
