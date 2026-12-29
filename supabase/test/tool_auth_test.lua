-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Mandatory negative-auth, multi-user isolation, exact-ID policy evaluation,
-- no-shadowing split tool_access verification, provider_http_egress_policy +
-- metadata deny verification, schema/metadata checks, confirm guardrails,
-- pipe-table-free docs pages, and real least-privilege contract invocation tests.

local test = require("test")
local registry = require("registry")
local contract = require("contract")
local funcs = require("funcs")
local security = require("security")
local uuid = require("uuid")
local component = require("component")

local function has_pipe_table(md: string): boolean
    local lines: { string } = {}
    for line in (md .. "\n"):gmatch("(.-)\n") do
        lines[#lines + 1] = line
    end
    local fenced = false
    for i = 1, #lines - 1 do
        local line = lines[i]
        if line:match("^%s*```") or line:match("^%s*~~~") then
            fenced = not fenced
        elseif not fenced and line:match("^%s*|.*|%s*$") and lines[i + 1]:match("^%s*|%s*:?%-+%s*:?|") then
            return true
        end
    end
    return false
end

local function define_tests()
    test.describe("supabase auth, metadata, schema, policies, docs, and contract", function()
        test.it("declares connection metadata, read_access admin, secret_fields, and string-typed credential_schema", function()
            local binding = assert(registry.get("kickside.supabase.connection:connection"))
            test.eq(binding.meta.provider, "supabase")
            test.eq(binding.meta.group, "Data")
            test.eq(binding.meta.icon, "tabler:database")
            test.eq(binding.meta.read_access, "admin")
            test.eq(#binding.meta.secret_fields, 1)
            test.eq(binding.meta.secret_fields[1].path[1], "api_key")

            local by_key = {}
            for _, f in ipairs(binding.meta.credential_schema.fields) do
                by_key[f.key] = f
            end
            test.eq(by_key.project_ref.type, "text")
            test.is_true(by_key.project_ref.required)
            test.eq(by_key.api_key.type, "password")
            test.is_true(by_key.api_key.required)
            test.eq(by_key.default_schema.type, "text")
            test.eq(by_key.default_schema.default, "public")
            test.eq(by_key.access_mode.type, "select")
            test.eq(by_key.access_mode.default, "read_only")
            test.eq(by_key.allowed_tables.type, "text")
            test.eq(by_key.allowed_buckets.type, "text")
            test.eq(by_key.timeout_seconds.type, "text")
            test.eq(by_key.timeout_seconds.default, "15")
            test.is_true(by_key.timeout_seconds.advanced)

            -- get_status and delete must NOT carry secret/HTTP policies or service import
            for _, id in ipairs({ "kickside.supabase.connection:get_status", "kickside.supabase.connection:delete" }) do
                local fn = assert(registry.get(id), id)
                local imports = fn.data and fn.data.imports or {}
                test.is_nil(imports.service, id .. " must not import service")
                local sec = fn.data and fn.data.security
                test.is_nil(sec and sec.policies, id .. " must not attach secret/HTTP policies")
            end
        end)

        test.it("exposes 7 read tools, 6 approval-gated write tools, 3 traits, 3 MCP presets, and 3 pipe-table-free docs pages", function()
            local read_tools = {
                "kickside.supabase.traits:list_tables_tool",
                "kickside.supabase.traits:select_rows_tool",
                "kickside.supabase.traits:call_rpc_readonly_tool",
                "kickside.supabase.traits:list_buckets_tool",
                "kickside.supabase.traits:list_objects_tool",
                "kickside.supabase.traits:create_signed_url_tool",
                "kickside.supabase.traits:list_auth_users_tool",
            }
            for _, id in ipairs(read_tools) do
                local e = assert(registry.get(id), id)
                test.eq(e.meta.type, "tool")
                test.is_true(e.meta.public, id)
                test.eq(#e.meta.mcp.required_scopes, 1)
                test.eq(e.meta.mcp.required_scopes[1], "state.read")
            end

            local write_tools = {
                "kickside.supabase.traits:insert_rows_tool",
                "kickside.supabase.traits:update_rows_tool",
                "kickside.supabase.traits:delete_rows_tool",
                "kickside.supabase.traits:call_rpc_tool",
                "kickside.supabase.traits:invoke_edge_function_tool",
                "kickside.supabase.traits:delete_objects_tool",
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

            local r_trait = assert(registry.get("kickside.supabase.traits:supabase_reader"))
            test.eq(r_trait.meta.type, "agent.trait")
            test.eq(r_trait.meta.provider, "supabase")
            test.eq(r_trait.meta.web_component, "kickside-connection-trait-picker")
            test.is_true(r_trait.meta.public)
            test.eq(#r_trait.data.tools, 7)

            local dw_trait = assert(registry.get("kickside.supabase.traits:supabase_data_writer"))
            test.eq(dw_trait.meta.type, "agent.trait")
            test.eq(dw_trait.meta.provider, "supabase")
            test.is_true(dw_trait.meta.public)
            test.eq(#dw_trait.data.tools, 11)

            local o_trait = assert(registry.get("kickside.supabase.traits:supabase_operator"))
            test.eq(o_trait.meta.type, "agent.trait")
            test.eq(o_trait.meta.provider, "supabase")
            test.is_true(o_trait.meta.public)
            test.eq(#o_trait.data.tools, 13)

            local pr = assert(registry.get("kickside.supabase.traits:preset.reader"))
            test.eq(pr.meta.type, "mcp.preset")
            test.eq(#pr.meta.tool_ids, 7)

            local pdw = assert(registry.get("kickside.supabase.traits:preset.data_writer"))
            test.eq(pdw.meta.type, "mcp.preset")
            test.eq(#pdw.meta.tool_ids, 11)

            local po = assert(registry.get("kickside.supabase.traits:preset.operator"))
            test.eq(po.meta.type, "mcp.preset")
            test.eq(#po.meta.tool_ids, 13)

            for _, doc_id in ipairs({
                "kickside.supabase.docs:pages.setup",
                "kickside.supabase.docs:pages.safety_model",
                "kickside.supabase.docs:pages.data_sync_and_workflows",
            }) do
                local doc = assert(registry.get(doc_id), doc_id)
                test.eq(doc.meta.type, "wippy.documentation.page")
                test.eq(doc.data.document_kind, "guide")
                test.eq(doc.data.status, "stable")
                test.is_true(type(doc.data.content) == "string" and #doc.data.content > 100, doc_id)
                test.is_false(has_pipe_table(doc.data.content), "GFM pipe table not allowed in " .. doc_id)
            end
        end)

        test.it("evaluates least-privilege exact-ID policies with zero wildcards, zero tool shadowing, egress pinning, and metadata denies", function()
            local actor = security.new_actor("supabase-policy-audit-actor", {})

            for _, pol_id in ipairs({
                "kickside.supabase.security:module_access",
                "kickside.supabase.security:module_runtime",
                "kickside.supabase.security:reader_tools",
                "kickside.supabase.security:data_writer_tools",
                "kickside.supabase.security:operator_tools",
            }) do
                local decl = assert(registry.get(pol_id), pol_id)
                local resources = decl.data.policy.resources
                test.is_true(#resources > 0)
                for _, res in ipairs(resources) do
                    test.is_true(tostring(res):find("*", 1, true) == nil, "wildcard not allowed in " .. pol_id .. ": " .. tostring(res))
                end
            end

            -- module_access must NOT include deny_*_http policies
            local ma_decl = assert(registry.get("kickside.supabase.security:module_access"))
            for _, inc in ipairs(ma_decl.meta.includes or {}) do
                test.is_true(tostring(inc):find("deny_", 1, true) == nil, "module_access must not include " .. tostring(inc))
            end

            -- module_access & module_runtime must NOT shadow traits, presets, or *_tool entries
            local ma_pol = assert(security.policy("kickside.supabase.security:module_access"))
            local mr_pol = assert(security.policy("kickside.supabase.security:module_runtime"))
            test.eq(ma_pol:evaluate(actor, "contract.open", "kickside.supabase:client"), "allow")
            test.eq(ma_pol:evaluate(actor, "funcs.call", "kickside.supabase.connection:get_status"), "allow")
            test.eq(ma_pol:evaluate(actor, "funcs.call", "kickside.supabase.traits:list_tables_tool"), "undefined")
            test.eq(ma_pol:evaluate(actor, "funcs.call", "kickside.supabase.traits:insert_rows_tool"), "undefined")
            test.eq(ma_pol:evaluate(actor, "registry.get", "kickside.supabase.traits:supabase_reader"), "undefined")
            test.eq(ma_pol:evaluate(actor, "registry.get", "kickside.supabase.traits:preset.data_writer"), "undefined")
            test.eq(ma_pol:evaluate(actor, "registry.get", "kickside.supabase.traits:preset.operator"), "undefined")
            test.eq(mr_pol:evaluate(actor, "funcs.call", "kickside.supabase.traits:list_tables_tool"), "undefined")

            -- Split intent: tool_access policies (operator_tools is strict superset)
            local reader_pol = assert(security.policy("kickside.supabase.security:reader_tools"))
            local dw_pol = assert(security.policy("kickside.supabase.security:data_writer_tools"))
            local operator_pol = assert(security.policy("kickside.supabase.security:operator_tools"))

            test.eq(assert(registry.get("kickside.supabase.security:reader_tools")).meta.intent, "tool_access")
            test.eq(assert(registry.get("kickside.supabase.security:data_writer_tools")).meta.intent, "tool_access")
            test.eq(assert(registry.get("kickside.supabase.security:operator_tools")).meta.intent, "tool_access")

            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.supabase.traits:select_rows_tool"), "allow")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.supabase.traits:insert_rows_tool"), "undefined")
            test.eq(dw_pol:evaluate(actor, "funcs.call", "kickside.supabase.traits:insert_rows_tool"), "allow")
            test.eq(dw_pol:evaluate(actor, "funcs.call", "kickside.supabase.traits:invoke_edge_function_tool"), "undefined")
            test.eq(operator_pol:evaluate(actor, "funcs.call", "kickside.supabase.traits:select_rows_tool"), "allow")
            test.eq(operator_pol:evaluate(actor, "funcs.call", "kickside.supabase.traits:insert_rows_tool"), "allow")
            test.eq(operator_pol:evaluate(actor, "funcs.call", "kickside.supabase.traits:invoke_edge_function_tool"), "allow")
            test.eq(operator_pol:evaluate(actor, "funcs.call", "kickside.supabase.traits:delete_objects_tool"), "allow")
            test.eq(operator_pol:evaluate(actor, "registry.get", "kickside.supabase.traits:preset.reader"), "allow")
            test.eq(operator_pol:evaluate(actor, "registry.get", "kickside.supabase.traits:preset.data_writer"), "allow")
            test.eq(operator_pol:evaluate(actor, "registry.get", "kickside.supabase.traits:preset.operator"), "allow")

            -- provider_http_egress_policy pins strictly to https://<project_ref>.supabase.co(:443)?/(rest/v1/|storage/v1/|auth/v1/|functions/v1/)
            local egress_pol = assert(security.policy("kickside.supabase.security:provider_http_egress_policy"))
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://demoproj01.supabase.co/rest/v1/orders"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://demoproj01.supabase.co:443/storage/v1/bucket"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://demoproj01.supabase.co/auth/v1/admin/users"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://demoproj01.supabase.co/functions/v1/send-email"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://demoproj01.supabase.co/admin/secret"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://ab.supabase.co/rest/v1/orders"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://evil.example.com/rest/v1/orders"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://demoproj01.supabase.co.evil.com/rest/v1/orders"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://demoproj01.supabase.co:8443/rest/v1/orders"), "undefined")

            -- Outbound deny policies including Alibaba CGNAT 100.100.100.200 & IPv6 forms
            local deny_meta = assert(security.policy("kickside.supabase.security:deny_metadata_http"))
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://100.100.100.200/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://[::ffff:100.100.100.200]/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://[::ffff:6464:64c8]/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://169.254.169.254/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://metadata.google.internal/computeMetadata/v1/"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://demoproj01.supabase.co/rest/v1/"), "undefined")

            local deny_plain = assert(security.policy("kickside.supabase.security:deny_plain_http"))
            test.eq(deny_plain:evaluate(actor, "http_client.request", "http://demoproj01.supabase.co/rest/v1/"), "deny")

            local deny_priv = assert(security.policy("kickside.supabase.security:deny_private_http"))
            test.eq(deny_priv:evaluate(actor, "http_client.private_ip", "10.0.0.1"), "deny")
            test.eq(deny_priv:evaluate(actor, "http_client.insecure_tls", "demoproj01.supabase.co"), "deny")
            test.eq(deny_priv:evaluate(actor, "http_client.unix_socket", "/var/run/docker.sock"), "deny")

            -- Every outbound HTTP function.lua entry must attach all 6 service-only security policies
            local http_funcs = {
                "kickside.supabase.connection:test_connection",
                "kickside.supabase.connection:discover_resources",
                "kickside.supabase.connection:list_tables",
                "kickside.supabase.connection:select_rows",
                "kickside.supabase.connection:call_rpc_readonly",
                "kickside.supabase.connection:list_buckets",
                "kickside.supabase.connection:list_objects",
                "kickside.supabase.connection:create_signed_url",
                "kickside.supabase.connection:list_auth_users",
                "kickside.supabase.connection:insert_rows",
                "kickside.supabase.connection:update_rows",
                "kickside.supabase.connection:delete_rows",
                "kickside.supabase.connection:call_rpc",
                "kickside.supabase.connection:invoke_edge_function",
                "kickside.supabase.connection:delete_objects",
                "kickside.supabase.traits:list_tables_tool",
                "kickside.supabase.traits:select_rows_tool",
                "kickside.supabase.traits:call_rpc_readonly_tool",
                "kickside.supabase.traits:list_buckets_tool",
                "kickside.supabase.traits:list_objects_tool",
                "kickside.supabase.traits:create_signed_url_tool",
                "kickside.supabase.traits:list_auth_users_tool",
                "kickside.supabase.traits:insert_rows_tool",
                "kickside.supabase.traits:update_rows_tool",
                "kickside.supabase.traits:delete_rows_tool",
                "kickside.supabase.traits:call_rpc_tool",
                "kickside.supabase.traits:invoke_edge_function_tool",
                "kickside.supabase.traits:delete_objects_tool",
                "kickside.supabase.source:pull_table_rows",
                "kickside.supabase.source:pull_table_rows_keys",
                "kickside.supabase.sink:write_table_row",
            }
            for _, fn_id in ipairs(http_funcs) do
                local fn_entry = assert(registry.get(fn_id), fn_id)
                local pols = fn_entry.data and fn_entry.data.security and fn_entry.data.security.policies or {}
                local has = {}
                for _, p in ipairs(pols) do has[p] = true end
                test.is_true(has["kickside.supabase.security:secret_context_dispatch"], fn_id .. " missing secret_context_dispatch")
                test.is_true(has["kickside.supabase.security:secret_context_read"], fn_id .. " missing secret_context_read")
                test.is_true(has["kickside.supabase.security:provider_http_egress_policy"], fn_id .. " missing provider_http_egress_policy")
                test.is_true(has["kickside.supabase.security:deny_private_http"], fn_id .. " missing deny_private_http")
                test.is_true(has["kickside.supabase.security:deny_plain_http"], fn_id .. " missing deny_plain_http")
                test.is_true(has["kickside.supabase.security:deny_metadata_http"], fn_id .. " missing deny_metadata_http")
            end
        end)

        test.it("requires confirm=true on update_rows, delete_rows, call_rpc, invoke_edge_function, and delete_objects tools", function()
            local scope = assert(security.named_scope("app:user"))
            local exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)

            local cases = {
                { "kickside.supabase.traits:update_rows_tool", { connection_id = uuid.v4(), table = "orders", filters = { id = "eq.1" }, values = { status = "x" } } },
                { "kickside.supabase.traits:delete_rows_tool", { connection_id = uuid.v4(), table = "orders", filters = { id = "eq.1" } } },
                { "kickside.supabase.traits:call_rpc_tool", { connection_id = uuid.v4(), function_name = "recalc" } },
                { "kickside.supabase.traits:invoke_edge_function_tool", { connection_id = uuid.v4(), function_name = "hook" } },
                { "kickside.supabase.traits:delete_objects_tool", { connection_id = uuid.v4(), bucket = "invoices", paths = { "a.pdf" } } },
            }
            for _, c in ipairs(cases) do
                local r, e = exec:call(c[1], c[2])
                test.is_nil(e, c[1])
                test.is_false(r.success, c[1])
                test.is_true(tostring(r.error):find("confirm: true", 1, true) ~= nil, c[1])
            end
        end)

        test.it("denies unauthenticated calls and hides unknown or foreign connections as NOT_FOUND", function()
            local missing_id = uuid.v7()
            local unauth_exec = funcs.new():with_scope(assert(security.new_scope({})))
            local _, u_err = unauth_exec:call("kickside.supabase.traits:list_tables_tool", {
                connection_id = missing_id,
            })
            test.not_nil(u_err)

            local scope = assert(security.named_scope("app:user"))
            local stranger_exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(scope)

            local secret = "sb-owner-key-demo"
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.supabase.connection:connection",
                meta = { class = "connection", provider = "supabase", title = "Owner Supabase" },
                private_context = {
                    project_ref = "demoproj01",
                    api_key = secret,
                    default_schema = "public",
                    access_mode = "read_only",
                    timeout_seconds = "15",
                },
            })
            test.is_true(reg.success, tostring(reg.error))
            test.is_true(tostring(reg):find(secret, 1, true) == nil)

            local _, nf_err = stranger_exec:call("kickside.supabase.traits:select_rows_tool", {
                connection_id = missing_id, table = "orders",
            })
            test.not_nil(nf_err)
            test.is_true(errors.is(nf_err, errors.NOT_FOUND))

            local _, f_err = stranger_exec:call("kickside.supabase.traits:select_rows_tool", {
                connection_id = conn_id, table = "orders",
            })
            test.not_nil(f_err)
            test.is_true(errors.is(f_err, errors.NOT_FOUND))
            test.is_true(tostring(f_err):find(secret, 1, true) == nil)

            local _, w_err = stranger_exec:call("kickside.supabase.traits:insert_rows_tool", {
                connection_id = conn_id, table = "orders", rows = { { name = "x" } },
            })
            test.not_nil(w_err)
            test.is_true(errors.is(w_err, errors.NOT_FOUND))
            test.is_true(tostring(w_err):find(secret, 1, true) == nil)
        end)

        test.it("invokes get_status (no HTTP), delete, and kickside.supabase:client contract under least-privilege scopes", function()
            local owner_id = uuid.v4()
            local svc = assert(component.get_service())
            local reg = svc:register({
                component_id = owner_id,
                impl_id = "kickside.supabase.connection:connection",
                meta = { class = "connection", provider = "supabase", title = "Contract Supabase", connection_state = "connected" },
                private_context = {
                    project_ref = "demoproj01",
                    api_key = "sb-contract-key-demo",
                    default_schema = "public",
                    access_mode = "read_only",
                    timeout_seconds = "15",
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            -- get_status delegates directly to base.get_status (zero HTTP)
            local conn_def = assert(contract.get("kickside.connection:connection"))
            local conn_inst, co_err = conn_def:open("kickside.supabase.connection:connection", { component_id = owner_id })
            test.is_nil(co_err)
            local st, st_err = conn_inst:get_status({})
            test.is_nil(st_err)
            test.is_true(st.success)
            test.eq(st.status, "connected")

            -- kickside.supabase:client contract invocation (read_only refuses writes cleanly without HTTP)
            local def = assert(contract.get("kickside.supabase:client"))
            local inst, o_err = def:open("kickside.supabase.connection:connection", { component_id = owner_id })
            test.is_nil(o_err, "open client: " .. tostring(o_err))
            local _, wr_err = inst:insert_rows({ table = "orders", rows = { { name = "x" } } })
            test.not_nil(wr_err)
            test.is_true(errors.is(wr_err, errors.PERMISSION_DENIED))

            -- Least-privilege execution under module_access + module_runtime + component + db_only
            local ma_pol = assert(security.policy("kickside.supabase.security:module_access"))
            local mr_pol = assert(security.policy("kickside.supabase.security:module_runtime"))
            local cmp_ma = assert(security.policy("kickside.component.security:module_access"))
            local cmp_mr = assert(security.policy("kickside.component.security:module_runtime"))
            local db_pol = assert(security.policy("app:db_only"))
            local lp_scope = assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol }))
            local lp_exec = funcs.new():with_scope(lp_scope):with_context({ component_id = owner_id })

            -- Under module_access ONLY (without tool_access policies), real restricted-scope dispatch MUST deny tool calls
            local _, tool_denied = lp_exec:call("app:scope_dispatch_stub", {
                target = "kickside.supabase.traits:list_tables_tool",
                args = { connection_id = uuid.v4() },
            })
            test.not_nil(tool_denied)
            test.is_true(errors.is(tool_denied, errors.PERMISSION_DENIED))

            -- Positive reader_tools allows read tool (reaches NOT_FOUND), denies write tool
            local reader_pol = assert(security.policy("kickside.supabase.security:reader_tools"))
            local reader_exec = funcs.new():with_scope(assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, reader_pol })))
            local _, read_reach = reader_exec:call("app:scope_dispatch_stub", {
                target = "kickside.supabase.traits:list_tables_tool",
                args = { connection_id = uuid.v4() },
            })
            test.is_true(errors.is(read_reach, errors.NOT_FOUND))
            local _, write_deny = reader_exec:call("app:scope_dispatch_stub", {
                target = "kickside.supabase.traits:insert_rows_tool",
                args = { connection_id = owner_id, table = "orders", rows = { { a = 1 } } },
            })
            test.is_true(errors.is(write_deny, errors.PERMISSION_DENIED))

            -- Positive data_writer_tools allows insert_rows, denies invoke_edge_function
            local dw_pol = assert(security.policy("kickside.supabase.security:data_writer_tools"))
            local dw_exec = funcs.new():with_scope(assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, dw_pol })))
            local _, ins_reach = dw_exec:call("app:scope_dispatch_stub", {
                target = "kickside.supabase.traits:insert_rows_tool",
                args = { connection_id = uuid.v4(), table = "orders", rows = { { a = 1 } } },
            })
            test.is_true(errors.is(ins_reach, errors.NOT_FOUND))
            local _, ef_deny = dw_exec:call("app:scope_dispatch_stub", {
                target = "kickside.supabase.traits:invoke_edge_function_tool",
                args = { connection_id = owner_id, function_name = "hook", confirm = true },
            })
            test.is_true(errors.is(ef_deny, errors.PERMISSION_DENIED))

            -- Positive operator_tools allows invoke_edge_function (reaches NOT_FOUND)
            local op_pol = assert(security.policy("kickside.supabase.security:operator_tools"))
            local op_exec = funcs.new():with_scope(assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, op_pol })))
            local _, ef_reach = op_exec:call("app:scope_dispatch_stub", {
                target = "kickside.supabase.traits:invoke_edge_function_tool",
                args = { connection_id = uuid.v4(), function_name = "hook", confirm = true },
            })
            test.is_true(errors.is(ef_reach, errors.NOT_FOUND))

            -- Component READ vs WRITE ACL isolation on a shared read_write connection
            local rw_id = uuid.v4()
            local rw_secret = "sb-shared-rw-key"
            local rw_reg = svc:register({
                component_id = rw_id,
                impl_id = "kickside.supabase.connection:connection",
                meta = { class = "connection", provider = "supabase", title = "Shared RW Supabase" },
                private_context = {
                    project_ref = "demoproj01",
                    api_key = rw_secret,
                    default_schema = "public",
                    access_mode = "read_write",
                    timeout_seconds = "15",
                },
            })
            test.is_true(rw_reg.success, tostring(rw_reg.error))

            local read_only_user = uuid.v7()
            local grant = svc:grant_subtree({
                root_component_id = rw_id,
                subject = { subject_id = read_only_user, subject_type = "user" },
                access_mask = component.ACCESS.READ,
            })
            test.is_true(grant.success, tostring(grant.error))

            local ro_user_exec = funcs.new()
                :with_actor(security.new_actor(read_only_user, {}))
                :with_scope(assert(security.named_scope("app:user")))
            -- Positive READ: reaches input validation (invalid table), NOT NOT_FOUND
            local ro_read_res, ro_read_err = ro_user_exec:call("kickside.supabase.traits:select_rows_tool", {
                connection_id = rw_id,
                table = "../bad",
            })
            test.is_nil(ro_read_err)
            test.is_false(ro_read_res.success)
            test.is_true(tostring(ro_read_res.error):find("table", 1, true) ~= nil)
            -- Negative WRITE: lacks ACCESS.WRITE -> hidden as NOT_FOUND
            local _, ro_write_err = ro_user_exec:call("kickside.supabase.traits:insert_rows_tool", {
                connection_id = rw_id,
                table = "orders",
                rows = { { a = 1 } },
            })
            test.not_nil(ro_write_err)
            test.is_true(errors.is(ro_write_err, errors.NOT_FOUND))
            test.is_true(tostring(ro_write_err):find(rw_secret, 1, true) == nil)
        end)

        test.it("rejects mismatched connection_id when capability is bound", function()
            local scope = assert(security.named_scope("app:user"))
            local exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)
                :with_context({ connection_id = "conn-bound-a" })
            local res, err = exec:call("kickside.supabase.traits:list_tables_tool", {
                connection_id = "conn-other-b",
            })
            test.is_nil(err)
            test.is_false(res.success)
            test.is_true(tostring(res.error):find("does not match", 1, true) ~= nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
