-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Mandatory negative-auth, multi-user isolation, component READ vs WRITE ACL
-- isolation, exact-ID policy evaluation (egress + metadata + unix_socket +
-- reader_tools + guest_operator_tools + operator_tools), restricted-scope
-- runtime enforcement via scope_dispatch_stub, lifecycle zero-HTTP delegation,
-- credential schema, approval/confirm metadata, pipe-table-free doc checks,
-- automation source binding validation, and kickside.proxmox:client contract tests.

local test = require("test")
local registry = require("registry")
local contract = require("contract")
local funcs = require("funcs")
local json = require("json")
local security = require("security")
local uuid = require("uuid")
local component = require("component")

local SAMPLE_UPID = "UPID:pve1:00001001:000ABC01:67A00000:qmstart:100:kickside@pve!automation:"

local function define_tests()
    test.describe("proxmox auth, metadata, schema, policies, sources, docs, and contract", function()
        test.it("declares connection metadata, read_access admin, secret_fields, tabler icon, string credential_schema, and zero-HTTP lifecycle", function()
            local binding = assert(registry.get("kickside.proxmox.connection:connection"))
            test.eq(binding.meta.provider, "proxmox")
            test.eq(binding.meta.group, "Infrastructure")
            test.eq(binding.meta.icon, "tabler:server")
            test.eq(binding.meta.read_access, "admin")
            test.eq(#binding.meta.secret_fields, 1)
            test.eq(binding.meta.secret_fields[1].path[1], "token_secret")

            local by_key = {}
            for _, f in ipairs(binding.meta.credential_schema.fields) do
                by_key[f.key] = f
                test.is_true(f.type ~= "number" and f.type ~= "checkbox", "private_context fields must be string-compatible: " .. tostring(f.key))
            end
            test.eq(by_key.base_url.type, "text")
            test.is_true(by_key.base_url.required)
            test.eq(by_key.token_id.type, "text")
            test.is_true(by_key.token_id.required)
            test.eq(by_key.token_secret.type, "password")
            test.is_true(by_key.token_secret.required)
            test.eq(by_key.access_mode.default, "read_only")
            test.eq(by_key.insecure_skip_verify.type, "select")
            test.eq(by_key.insecure_skip_verify.default, "false")
            test.eq(by_key.ca_cert_pem.type, "textarea")
            test.eq(by_key.timeout_seconds.type, "text")
            test.eq(by_key.timeout_seconds.default, "15")

            -- get_status and delete delegate directly to base_connection with ZERO secret/HTTP policies and ZERO service import
            for _, fn_id in ipairs({
                "kickside.proxmox.connection:get_status",
                "kickside.proxmox.connection:delete",
            }) do
                local fn = assert(registry.get(fn_id), fn_id)
                test.is_nil(fn.data.security, fn_id .. " must not attach security policies")
                test.is_nil(fn.data.imports.service, fn_id .. " must not import service")
                test.eq(fn.data.imports.base, "kickside.connection:base_connection")
            end
        end)

        test.it("exposes 10 read tools, 6 approval-gated write tools, 3 tiered traits, 2 MCP presets, 2 pullable sources, and 3 pipe-table-free doc pages", function()
            local read_tools = {
                "kickside.proxmox.traits:cluster_status_tool",
                "kickside.proxmox.traits:list_nodes_tool",
                "kickside.proxmox.traits:get_node_status_tool",
                "kickside.proxmox.traits:list_guests_tool",
                "kickside.proxmox.traits:get_guest_tool",
                "kickside.proxmox.traits:list_snapshots_tool",
                "kickside.proxmox.traits:list_storage_tool",
                "kickside.proxmox.traits:list_tasks_tool",
                "kickside.proxmox.traits:get_task_tool",
                "kickside.proxmox.traits:api_read_tool",
            }
            for _, id in ipairs(read_tools) do
                local e = assert(registry.get(id), id)
                test.eq(e.meta.type, "tool")
                test.is_true(e.meta.public, id)
                test.eq(#e.meta.mcp.required_scopes, 1)
                test.eq(e.meta.mcp.required_scopes[1], "state.read")
            end

            local write_tools = {
                "kickside.proxmox.traits:guest_power_tool",
                "kickside.proxmox.traits:manage_snapshot_tool",
                "kickside.proxmox.traits:clone_guest_tool",
                "kickside.proxmox.traits:trigger_backup_tool",
                "kickside.proxmox.traits:stop_task_tool",
                "kickside.proxmox.traits:api_mutate_tool",
            }
            for _, id in ipairs(write_tools) do
                local e = assert(registry.get(id), id)
                test.eq(e.meta.type, "tool")
                test.is_true(e.meta.public, id)
                test.is_true(e.meta.approval.required, id)
                test.is_true(e.meta.approval.approve_all, id)
                test.eq(#e.meta.mcp.required_scopes, 2)
                test.eq(e.meta.mcp.required_scopes[1], "state.read")
                test.eq(e.meta.mcp.required_scopes[2], "state.write")
            end

            for _, id in ipairs({
                "kickside.proxmox.traits:stop_task_tool",
                "kickside.proxmox.traits:api_mutate_tool",
            }) do
                local e = assert(registry.get(id), id)
                local schema = assert(json.decode(e.meta.input_schema))
                test.eq(schema.properties.confirm.const, true, id)
            end

            local reader = assert(registry.get("kickside.proxmox.traits:proxmox_reader"))
            test.eq(reader.meta.type, "agent.trait")
            test.is_true(reader.meta.public)
            test.eq(#reader.data.tools, 10)

            local guest_op = assert(registry.get("kickside.proxmox.traits:proxmox_guest_operator"))
            test.eq(guest_op.meta.type, "agent.trait")
            test.is_true(guest_op.meta.public)
            test.eq(#guest_op.data.tools, 14)

            local full_op = assert(registry.get("kickside.proxmox.traits:proxmox_operator"))
            test.eq(full_op.meta.type, "agent.trait")
            test.is_true(full_op.meta.public)
            test.eq(#full_op.data.tools, 16)

            local pr_reader = assert(registry.get("kickside.proxmox.traits:preset.reader"))
            test.eq(pr_reader.meta.type, "mcp.preset")
            test.eq(#pr_reader.meta.tool_ids, 10)

            local pr_op = assert(registry.get("kickside.proxmox.traits:preset.operator"))
            test.eq(pr_op.meta.type, "mcp.preset")
            test.eq(#pr_op.meta.tool_ids, 16)

            -- Pullable automation sources & ports
            local g_port = assert(registry.get("kickside.proxmox.source:proxmox_guests"))
            test.eq(g_port.meta.type, "kickside.automation.port")
            test.eq(g_port.data.reconcile.pull_keys, "kickside.proxmox.source:pull_proxmox_guests_keys")
            test.eq(g_port.data.config_schema.connection_id.picker, "kickside-connection-trait-picker")
            test.eq(g_port.data.config_schema.connection_id.role, "primary")

            local t_port = assert(registry.get("kickside.proxmox.source:proxmox_tasks"))
            test.eq(t_port.meta.type, "kickside.automation.port")
            test.is_nil(t_port.data.reconcile, "rolling-history delta proxmox_tasks must not declare reconcile.pull_keys")
            local old_tasks_keys = registry.get("kickside.proxmox.source:pull_proxmox_tasks_keys")
            test.is_nil(old_tasks_keys, "pull_proxmox_tasks_keys must be removed")

            -- 3 pipe-table-free documentation pages under connectors/proxmox/
            for _, doc_id in ipairs({
                "kickside.proxmox.docs:guide.setup",
                "kickside.proxmox.docs:guide.safety_model",
                "kickside.proxmox.docs:guide.operations_and_automation",
            }) do
                local doc = assert(registry.get(doc_id), doc_id)
                test.eq(doc.meta.type, "wippy.documentation.page")
                test.eq(doc.data.document_kind, "guide")
                test.eq(doc.data.status, "stable")
                test.eq(doc.data.path:sub(1, 19), "connectors/proxmox/")
                test.is_true(type(doc.data.content) == "string" and #doc.data.content > 200)
                test.is_nil(doc.data.content:find("\n|%s*%-%-%-", 1), doc_id .. " must not contain markdown pipe tables")
            end
        end)

        test.it("evaluates exact-ID policies, tool tier separation, and LAN + metadata SSRF policies directly", function()
            local actor = security.new_actor("policy-eval-user", {})

            for _, pol_id in ipairs({
                "kickside.proxmox.security:module_access",
                "kickside.proxmox.security:module_runtime",
                "kickside.proxmox.security:reader_tools",
                "kickside.proxmox.security:guest_operator_tools",
                "kickside.proxmox.security:operator_tools",
            }) do
                local pol = assert(registry.get(pol_id), pol_id)
                local resources = pol.data.policy.resources
                test.is_true(#resources > 0)
                for _, res in ipairs(resources) do
                    test.is_true(tostring(res):find("*", 1, true) == nil, "wildcard not allowed in " .. pol_id .. ": " .. tostring(res))
                end
            end

            -- module_access must NOT include any deny_*_http policy
            local mod_access_entry = assert(registry.get("kickside.proxmox.security:module_access"))
            for _, inc in ipairs(mod_access_entry.meta.includes or {}) do
                test.is_nil(tostring(inc):find("deny_", 1, true), "module_access.meta.includes must not contain deny policy: " .. tostring(inc))
            end

            local mod_access = assert(security.policy("kickside.proxmox.security:module_access"))
            local mod_runtime = assert(security.policy("kickside.proxmox.security:module_runtime"))
            local reader_pol = assert(security.policy("kickside.proxmox.security:reader_tools"))
            local guest_op_pol = assert(security.policy("kickside.proxmox.security:guest_operator_tools"))
            local op_pol = assert(security.policy("kickside.proxmox.security:operator_tools"))

            -- module_access & module_runtime MUST NOT shadow tools, traits, or presets
            local full_op_trait = assert(registry.get("kickside.proxmox.traits:proxmox_operator"))
            for _, tid in ipairs(full_op_trait.data.tools) do
                test.eq(mod_access:evaluate(actor, "funcs.call", tid), "undefined", "module_access must not shadow " .. tid)
                test.eq(mod_runtime:evaluate(actor, "funcs.call", tid), "undefined", "module_runtime must not shadow " .. tid)
                test.eq(op_pol:evaluate(actor, "funcs.call", tid), "allow", "operator_tools must allow " .. tid)
            end

            -- Outbound transport security policies: LAN HTTPS allowed, plain HTTP / unix socket / metadata DENIED
            local https_egress = assert(security.policy("kickside.proxmox.security:allow_cluster_https_egress"))
            local priv_ip = assert(security.policy("kickside.proxmox.security:allow_cluster_private_http"))
            local insec_tls = assert(security.policy("kickside.proxmox.security:allow_cluster_insecure_tls"))
            local deny_http = assert(security.policy("kickside.proxmox.security:deny_plain_http"))
            local deny_unix = assert(security.policy("kickside.proxmox.security:deny_unix_socket"))
            local deny_meta = assert(security.policy("kickside.proxmox.security:deny_metadata_http"))
            local deny_meta_ip = assert(security.policy("kickside.proxmox.security:deny_metadata_private_ip"))

            local egress_scope = assert(security.new_scope({
                https_egress, priv_ip, insec_tls, deny_http, deny_unix, deny_meta, deny_meta_ip,
            }))
            test.eq(egress_scope:evaluate(actor, "http_client.request", "https://192.168.1.10:8006/api2/json/version"), "allow")
            test.eq(egress_scope:evaluate(actor, "http_client.private_ip", "192.168.1.10"), "allow")
            test.eq(egress_scope:evaluate(actor, "http_client.private_ip", "10.0.0.5"), "allow")
            test.eq(egress_scope:evaluate(actor, "http_client.request", "http://192.168.1.10:8006/api2/json/version"), "deny")
            test.eq(egress_scope:evaluate(actor, "http_client.unix_socket", "/var/run/docker.sock"), "deny")
            test.eq(egress_scope:evaluate(actor, "http_client.request", "https://169.254.169.254/latest/meta-data"), "deny")
            test.eq(egress_scope:evaluate(actor, "http_client.request", "https://100.100.100.200/latest/meta-data"), "deny")
            test.eq(egress_scope:evaluate(actor, "http_client.request", "https://[fd00:ec2::254]/latest/meta-data"), "deny")
            test.eq(egress_scope:evaluate(actor, "http_client.request", "https://[fe90::1]/api2/json/version"), "deny")
            test.eq(egress_scope:evaluate(actor, "http_client.request", "https://[febf::1]/api2/json/version"), "deny")
            test.eq(egress_scope:evaluate(actor, "http_client.request", "https://metadata.google.internal/computeMetadata/v1/"), "deny")
            test.eq(egress_scope:evaluate(actor, "http_client.request", "https://0.1.2.3/api2/json/version"), "deny")
            test.eq(egress_scope:evaluate(actor, "http_client.insecure_tls", "https://169.254.169.254/"), "deny")
            test.eq(egress_scope:evaluate(actor, "http_client.private_ip", "169.254.169.254"), "deny")
            test.eq(egress_scope:evaluate(actor, "http_client.private_ip", "100.100.100.200"), "deny")
            test.eq(egress_scope:evaluate(actor, "http_client.private_ip", "0.0.0.0"), "deny")
            test.eq(egress_scope:evaluate(actor, "http_client.private_ip", "0.1.2.3"), "deny")
            test.eq(egress_scope:evaluate(actor, "http_client.private_ip", "64:ff9b::169.254.169.254"), "deny")
            test.eq(egress_scope:evaluate(actor, "http_client.private_ip", "64:ff9b::a9fe:a9fe"), "deny")
            test.eq(egress_scope:evaluate(actor, "http_client.private_ip", "64:ff9b::100.100.100.200"), "deny")
            test.eq(egress_scope:evaluate(actor, "http_client.private_ip", "64:ff9b::6464:64c8"), "deny")
            test.eq(egress_scope:evaluate(actor, "http_client.private_ip", "::169.254.169.254"), "deny")
            test.eq(egress_scope:evaluate(actor, "http_client.private_ip", "::a9fe:a9fe"), "deny")
            test.eq(egress_scope:evaluate(actor, "http_client.private_ip", "::100.100.100.200"), "deny")
            test.eq(egress_scope:evaluate(actor, "http_client.private_ip", "::6464:64c8"), "deny")
            test.eq(egress_scope:evaluate(actor, "http_client.private_ip", "::ffff:0:169.254.169.254"), "deny")
            test.eq(egress_scope:evaluate(actor, "http_client.private_ip", "fd00:ec2::254"), "deny")
            test.eq(egress_scope:evaluate(actor, "http_client.private_ip", "fe80::1"), "deny")

            -- Least-privilege runtime execution via app:scope_dispatch_stub
            local restricted_actor = security.new_actor(uuid.v7(), {})
            local cmp_db_pol = assert(security.policy("app:component_runtime_db"))
            local reader_scope = assert(security.new_scope({ cmp_db_pol, mod_access, mod_runtime, reader_pol }))
            local guest_scope = assert(security.new_scope({ cmp_db_pol, mod_access, mod_runtime, guest_op_pol }))
            local op_scope = assert(security.new_scope({ cmp_db_pol, mod_access, mod_runtime, op_pol }))
            local missing_conn = uuid.v7()

            local reader_exec = funcs.new():with_actor(restricted_actor):with_scope(reader_scope)
            local _, r_read_err = reader_exec:call("app:scope_dispatch_stub", {
                target = "kickside.proxmox.traits:list_nodes_tool",
                args = { connection_id = missing_conn },
            })
            test.is_true(errors.is(r_read_err, errors.NOT_FOUND), "reader_scope admits read tool")

            local _, r_write_err = reader_exec:call("app:scope_dispatch_stub", {
                target = "kickside.proxmox.traits:guest_power_tool",
                args = { connection_id = missing_conn, node = "pve1", guest_type = "qemu", vmid = 100, action = "start" },
            })
            test.is_true(errors.is(r_write_err, errors.PERMISSION_DENIED), "reader_scope denies write tool")

            local guest_exec = funcs.new():with_actor(restricted_actor):with_scope(guest_scope)
            local _, g_power_err = guest_exec:call("app:scope_dispatch_stub", {
                target = "kickside.proxmox.traits:guest_power_tool",
                args = { connection_id = missing_conn, node = "pve1", guest_type = "qemu", vmid = 100, action = "start" },
            })
            test.is_true(errors.is(g_power_err, errors.NOT_FOUND), "guest_operator_scope admits guest_power_tool")

            local _, g_mut_err = guest_exec:call("app:scope_dispatch_stub", {
                target = "kickside.proxmox.traits:api_mutate_tool",
                args = { connection_id = missing_conn, method = "PUT", path = "/nodes/pve1/qemu/100/config", confirm = true },
            })
            test.is_true(errors.is(g_mut_err, errors.PERMISSION_DENIED), "guest_operator_scope denies api_mutate_tool")

            local op_exec = funcs.new():with_actor(restricted_actor):with_scope(op_scope)
            local _, o_mut_err = op_exec:call("app:scope_dispatch_stub", {
                target = "kickside.proxmox.traits:api_mutate_tool",
                args = { connection_id = missing_conn, method = "PUT", path = "/nodes/pve1/qemu/100/config", confirm = true },
            })
            test.is_true(errors.is(o_mut_err, errors.NOT_FOUND), "operator_scope admits api_mutate_tool")
        end)

        test.it("enforces multi-user component isolation, READ vs WRITE ACLs, zero-HTTP get_status, delete lifecycle, and client/pullable contracts", function()
            local secret = "pve-test-secret-0001"
            local svc = assert(component.get_service())
            local cid = uuid.v4()
            local reg = svc:register({
                component_id = cid,
                impl_id = "kickside.proxmox.connection:connection",
                meta = {
                    class = "connection",
                    provider = "proxmox",
                    title = "Homelab PVE",
                    connection_state = "connected",
                },
                private_context = {
                    base_url = "https://pve.lan:8006",
                    token_id = "kickside@pve!automation",
                    token_secret = secret,
                    access_mode = "read_write",
                    timeout_seconds = "15",
                },
            })
            test.is_true(reg.success, tostring(reg.error))
            test.is_true(tostring(reg):find(secret, 1, true) == nil)

            local reader_id = uuid.v7()
            local grant = svc:grant_subtree({
                root_component_id = cid,
                subject = {
                    subject_id = reader_id,
                    subject_type = "user",
                },
                access_mask = component.ACCESS.READ,
            })
            test.is_true(grant.success, tostring(grant.error))

            local full_scope = assert(security.named_scope("app:user"))
            local stranger_exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(full_scope)
            local reader_exec = funcs.new():with_actor(security.new_actor(reader_id, {})):with_scope(full_scope)

            -- Unauthenticated call fails closed
            local unauth_exec = funcs.new():with_scope(assert(security.new_scope({})))
            local _, u_err = unauth_exec:call("kickside.proxmox.traits:list_nodes_tool", { connection_id = cid })
            test.not_nil(u_err)

            -- Stranger gets NOT_FOUND on read and write tools without leaking secret
            local _, s_err = stranger_exec:call("kickside.proxmox.traits:list_nodes_tool", { connection_id = cid })
            test.is_true(errors.is(s_err, errors.NOT_FOUND), "stranger must receive NOT_FOUND, got: " .. tostring(s_err))
            test.is_true(tostring(s_err):find(secret, 1, true) == nil)

            -- READ-only grantee passes READ ACL (reaches input validation domain_error, NOT NOT_FOUND)
            local rd_res, rd_err = reader_exec:call("kickside.proxmox.traits:get_guest_tool", {
                connection_id = cid,
                node = "pve1",
                guest_type = "invalid",
                vmid = 100,
            })
            test.is_nil(rd_err)
            test.is_false(rd_res.success)
            test.is_true(tostring(rd_res.error):find("guest_type", 1, true) ~= nil)

            -- READ-only grantee gets NOT_FOUND on write tools (WRITE ACL fails closed)
            local _, rw_err = reader_exec:call("kickside.proxmox.traits:stop_task_tool", {
                connection_id = cid,
                upid = SAMPLE_UPID,
                confirm = true,
            })
            test.is_true(errors.is(rw_err, errors.NOT_FOUND), "READ-only grantee must not pass WRITE ACL, got: " .. tostring(rw_err))
            test.is_true(tostring(rw_err):find(secret, 1, true) == nil)

            -- Projected get_status delegates to base_connection with ZERO HTTP calls
            local conn_def = assert(contract.get("kickside.connection:connection"))
            local conn_inst, open_err = conn_def:open("kickside.proxmox.connection:connection", { component_id = cid })
            test.is_nil(open_err)
            local st, st_err = conn_inst:get_status({})
            test.is_nil(st_err)
            test.is_true(st.success)
            test.eq(st.status, "connected")
            test.eq(st.details.provider, "proxmox")

            -- kickside.proxmox:client contract enforces read_only mode on a read_only connection
            local ro_id = uuid.v4()
            local reg_ro = svc:register({
                component_id = ro_id,
                impl_id = "kickside.proxmox.connection:connection",
                meta = { class = "connection", provider = "proxmox", title = "RO PVE" },
                private_context = {
                    base_url = "https://pve.lan:8006",
                    token_id = "kickside@pve!ro",
                    token_secret = "pve-test-ro-secret-0002",
                    access_mode = "read_only",
                },
            })
            test.is_true(reg_ro.success, tostring(reg_ro.error))
            local client_def = assert(contract.get("kickside.proxmox:client"))
            local client_inst, c_open_err = client_def:open("kickside.proxmox.connection:connection", { component_id = ro_id })
            test.is_nil(c_open_err)
            local _, ro_write_err = client_inst:guest_power({ node = "pve1", guest_type = "qemu", vmid = 100, action = "start" })
            test.is_true(errors.is(ro_write_err, errors.PERMISSION_DENIED), "read_only connection must refuse guest_power")

            -- kickside.data:pullable contract rejects mismatched connection_id via contract dispatch
            local pull_def = assert(contract.get("kickside.data:pullable"))
            local pull_inst, p_open_err = pull_def:open("kickside.proxmox.source:proxmox_guests_source", { component_id = ro_id })
            test.is_nil(p_open_err)
            local pull_res, pull_err = pull_inst:pull({ cursor = nil, config = { connection_id = cid } })
            test.is_nil(pull_err)
            test.is_false(pull_res.success)
            test.eq(pull_res.error.code, "permission_denied")

            -- Deletable contract succeeds cleanly
            local del_def = assert(contract.get("kickside.contract:deletable"))
            local del_inst, d_open_err = del_def:open("kickside.proxmox.connection:connection", { component_id = cid })
            test.is_nil(d_open_err)
            local del_res, del_err = del_inst:delete()
            test.is_nil(del_err)
            test.is_true(del_res.success)
        end)
    end)
end

return test.run_cases(define_tests)
