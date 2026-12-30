-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Mandatory negative-auth, multi-user isolation, exact-ID policy evaluation,
-- no-shadowing split tool_access verification, provider_http_egress_policy +
-- metadata/plain/private HTTP deny policies, schema/metadata, confirm guardrails,
-- pipe-table-free docs pages, and real least-privilege contract open + invocation tests.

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
    test.describe("datadog auth, metadata, schema, policies, docs, and contract", function()
        test.it("declares connection metadata, read_access admin, secret_fields, string defaults, and clean lifecycle handlers", function()
            local binding = assert(registry.get("kickside.datadog.connection:connection"))
            test.eq(binding.meta.provider, "datadog")
            test.eq(binding.meta.group, "Observability")
            test.eq(binding.meta.icon, "tabler:activity-heartbeat")
            test.eq(binding.meta.read_access, "admin")
            test.eq(#binding.meta.secret_fields, 2)
            test.eq(binding.meta.secret_fields[1].path[1], "api_key")
            test.eq(binding.meta.secret_fields[2].path[1], "app_key")

            local by_key = {}
            for _, f in ipairs(binding.meta.credential_schema.fields) do
                by_key[f.key] = f
            end
            test.eq(by_key.site.type, "select")
            test.is_true(by_key.site.required)
            test.eq(by_key.site.default, "datadoghq.com")
            test.eq(#by_key.site.options, 9)
            test.eq(by_key.api_key.type, "password")
            test.is_true(by_key.api_key.required)
            test.eq(by_key.app_key.type, "password")
            test.is_true(by_key.app_key.required)
            test.eq(by_key.access_mode.type, "select")
            test.eq(by_key.access_mode.default, "read_only")
            test.eq(by_key.allowed_tags.type, "text")
            test.eq(by_key.timeout_seconds.type, "text")
            test.eq(by_key.timeout_seconds.default, "15")
            test.is_true(by_key.timeout_seconds.advanced)

            -- get_status and delete MUST NOT carry secret/HTTP policies or service import
            for _, id in ipairs({ "kickside.datadog.connection:get_status", "kickside.datadog.connection:delete" }) do
                local fn = assert(registry.get(id), id)
                local imports = fn.data and fn.data.imports or {}
                test.is_nil(imports.service, id .. " must not import service")
                local sec = fn.data and fn.data.security
                test.is_nil(sec and sec.policies, id .. " must not attach secret/HTTP policies")
            end
        end)

        test.it("exposes 9 read tools, 5 approval-gated write tools, 3 traits, 3 MCP presets, and 3 pipe-table-free docs pages", function()
            local read_tools = {
                "kickside.datadog.traits:list_monitors_tool",
                "kickside.datadog.traits:get_monitor_tool",
                "kickside.datadog.traits:query_metrics_tool",
                "kickside.datadog.traits:search_logs_tool",
                "kickside.datadog.traits:list_events_tool",
                "kickside.datadog.traits:list_downtimes_tool",
                "kickside.datadog.traits:list_slos_tool",
                "kickside.datadog.traits:list_dashboards_tool",
                "kickside.datadog.traits:list_incidents_tool",
            }
            for _, id in ipairs(read_tools) do
                local e = assert(registry.get(id), id)
                test.eq(e.meta.type, "tool")
                test.is_true(e.meta.public, id)
                test.eq(#e.meta.mcp.required_scopes, 1)
                test.eq(e.meta.mcp.required_scopes[1], "state.read")
            end

            local write_tools = {
                "kickside.datadog.traits:mute_monitor_tool",
                "kickside.datadog.traits:unmute_monitor_tool",
                "kickside.datadog.traits:create_downtime_tool",
                "kickside.datadog.traits:cancel_downtime_tool",
                "kickside.datadog.traits:create_event_tool",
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

            local r_trait = assert(registry.get("kickside.datadog.traits:datadog_reader"))
            test.eq(r_trait.meta.type, "agent.trait")
            test.eq(r_trait.meta.provider, "datadog")
            test.eq(r_trait.meta.web_component, "kickside-connection-trait-picker")
            test.is_true(r_trait.meta.public)
            test.eq(#r_trait.data.tools, 9)

            local resp_trait = assert(registry.get("kickside.datadog.traits:datadog_responder"))
            test.eq(resp_trait.meta.type, "agent.trait")
            test.eq(resp_trait.meta.provider, "datadog")
            test.is_true(resp_trait.meta.public)
            test.eq(#resp_trait.data.tools, 12)

            local op_trait = assert(registry.get("kickside.datadog.traits:datadog_operator"))
            test.eq(op_trait.meta.type, "agent.trait")
            test.eq(op_trait.meta.provider, "datadog")
            test.is_true(op_trait.meta.public)
            test.eq(#op_trait.data.tools, 14)

            local pr = assert(registry.get("kickside.datadog.traits:preset.reader"))
            test.eq(pr.meta.type, "mcp.preset")
            test.eq(#pr.meta.tool_ids, 9)

            local presp = assert(registry.get("kickside.datadog.traits:preset.responder"))
            test.eq(presp.meta.type, "mcp.preset")
            test.eq(#presp.meta.tool_ids, 12)

            local po = assert(registry.get("kickside.datadog.traits:preset.operator"))
            test.eq(po.meta.type, "mcp.preset")
            test.eq(#po.meta.tool_ids, 14)

            for _, doc_id in ipairs({
                "kickside.datadog.docs:pages.setup",
                "kickside.datadog.docs:pages.safety_model",
                "kickside.datadog.docs:pages.observability_workflows",
            }) do
                local doc = assert(registry.get(doc_id), doc_id)
                test.eq(doc.meta.type, "wippy.documentation.page")
                test.eq(doc.data.document_kind, "guide")
                test.eq(doc.data.status, "stable")
                test.is_true(tostring(doc.data.path):find("^connectors/datadog/") ~= nil)
                test.is_true(type(doc.data.content) == "string" and #doc.data.content > 100, doc_id)
                test.is_false(has_pipe_table(doc.data.content), "GFM pipe table not allowed in " .. doc_id)
            end
        end)

        test.it("evaluates exact-ID policies with zero wildcards, zero shadowing, operator superset, and strict HTTP egress pinning", function()
            local actor = security.new_actor("dd-policy-audit-actor", {})

            for _, pol_id in ipairs({
                "kickside.datadog.security:module_access",
                "kickside.datadog.security:module_runtime",
                "kickside.datadog.security:reader_tools",
                "kickside.datadog.security:responder_tools",
                "kickside.datadog.security:operator_tools",
            }) do
                local decl = assert(registry.get(pol_id), pol_id)
                local resources = decl.data.policy.resources
                test.is_true(#resources > 0)
                for _, res in ipairs(resources) do
                    test.is_true(tostring(res):find("*", 1, true) == nil, "wildcard not allowed in " .. pol_id .. ": " .. tostring(res))
                end
            end

            -- module_access must NOT include deny_*_http policies
            local ma_decl = assert(registry.get("kickside.datadog.security:module_access"))
            for _, inc in ipairs(ma_decl.meta.includes or {}) do
                test.is_true(tostring(inc):find("deny_", 1, true) == nil, "module_access must not include " .. tostring(inc))
            end

            local ma_pol = assert(security.policy("kickside.datadog.security:module_access"))
            local mr_pol = assert(security.policy("kickside.datadog.security:module_runtime"))
            local reader_pol = assert(security.policy("kickside.datadog.security:reader_tools"))
            local responder_pol = assert(security.policy("kickside.datadog.security:responder_tools"))
            local operator_pol = assert(security.policy("kickside.datadog.security:operator_tools"))

            test.eq(assert(registry.get("kickside.datadog.security:reader_tools")).meta.intent, "tool_access")
            test.eq(assert(registry.get("kickside.datadog.security:responder_tools")).meta.intent, "tool_access")
            test.eq(assert(registry.get("kickside.datadog.security:operator_tools")).meta.intent, "tool_access")

            -- Zero shadowing across all 14 tools, 3 traits, 3 presets + operator_tools strict superset
            local op_trait = assert(registry.get("kickside.datadog.traits:datadog_operator"))
            for _, tid in ipairs(op_trait.data.tools) do
                test.eq(ma_pol:evaluate(actor, "funcs.call", tid), "undefined", "module_access must not shadow " .. tid)
                test.eq(mr_pol:evaluate(actor, "funcs.call", tid), "undefined", "module_runtime must not shadow " .. tid)
                test.eq(operator_pol:evaluate(actor, "funcs.call", tid), "allow", "operator_tools must allow " .. tid)
            end
            for _, eid in ipairs({
                "kickside.datadog.traits:datadog_reader",
                "kickside.datadog.traits:datadog_responder",
                "kickside.datadog.traits:datadog_operator",
                "kickside.datadog.traits:preset.reader",
                "kickside.datadog.traits:preset.responder",
                "kickside.datadog.traits:preset.operator",
            }) do
                test.eq(ma_pol:evaluate(actor, "registry.get", eid), "undefined")
                test.eq(mr_pol:evaluate(actor, "registry.get", eid), "undefined")
                test.eq(operator_pol:evaluate(actor, "registry.get", eid), "allow")
            end

            -- Split role separation
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.datadog.traits:list_monitors_tool"), "allow")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.datadog.traits:mute_monitor_tool"), "undefined")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.datadog.traits:create_downtime_tool"), "undefined")

            test.eq(responder_pol:evaluate(actor, "funcs.call", "kickside.datadog.traits:mute_monitor_tool"), "allow")
            test.eq(responder_pol:evaluate(actor, "funcs.call", "kickside.datadog.traits:create_event_tool"), "allow")
            test.eq(responder_pol:evaluate(actor, "funcs.call", "kickside.datadog.traits:create_downtime_tool"), "undefined")
            test.eq(responder_pol:evaluate(actor, "funcs.call", "kickside.datadog.traits:cancel_downtime_tool"), "undefined")

            -- Outbound egress pinning + deny policies
            local egress_pol = assert(security.policy("kickside.datadog.security:provider_http_egress_policy"))
            local deny_priv = assert(security.policy("kickside.datadog.security:deny_private_http"))
            local deny_plain = assert(security.policy("kickside.datadog.security:deny_plain_http"))
            local deny_meta = assert(security.policy("kickside.datadog.security:deny_metadata_http"))
            local net_scope = assert(security.new_scope({ egress_pol, deny_priv, deny_plain, deny_meta }))

            for _, allowed_url in ipairs({
                "https://api.datadoghq.com/api/v1/validate",
                "https://api.datadoghq.com:443/api/v1/monitor",
                "https://api.us3.datadoghq.com/api/v2/logs/events/search",
                "https://api.us5.datadoghq.com/api/v2/downtime",
                "https://api.datadoghq.eu/api/v1/slo",
                "https://api.ap1.datadoghq.com/api/v2/incidents",
                "https://api.ddog-gov.com/api/v1/validate",
                "https://api.ap2.datadoghq.com/api/v1/validate",
                "https://api.uk1.datadoghq.com/api/v1/validate",
                "https://api.us2.ddog-gov.com/api/v1/validate",
            }) do
                test.eq(net_scope:evaluate(actor, "http_client.request", allowed_url), "allow", allowed_url)
            end

            for _, denied_or_undef in ipairs({
                "https://api.us3.datadoghq.eu/api/v1/validate",
                "https://evil.datadoghq.com/api/v1/validate",
                "https://api.datadoghq.com/not-api/v1/validate",
                "https://api.datadoghq.com/api/v3/validate",
                "https://api.datadoghq.com/api/other",
                "https://api.datadoghq.com:8443/api/v1/validate",
                "https://example.com/api/v1/validate",
            }) do
                test.is_true(net_scope:evaluate(actor, "http_client.request", denied_or_undef) ~= "allow", denied_or_undef)
            end

            test.eq(net_scope:evaluate(actor, "http_client.request", "http://api.datadoghq.com/api/v1/validate"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.request", "https://100.100.100.200/latest/meta-data"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.request", "http://100.100.100.200/latest/meta-data"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.request", "https://[::ffff:100.100.100.200]/latest/meta-data"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.request", "https://[::ffff:6464:64c8]/latest/meta-data"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.request", "https://169.254.169.254/latest/meta-data"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.request", "https://metadata.google.internal/computeMetadata/v1/"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.private_ip", "10.0.0.1"), "deny")
        end)

        test.it("enforces confirm=true on mute_monitor_tool, create_downtime_tool, and cancel_downtime_tool", function()
            local scope = assert(security.new_scope({ assert(security.policy("app:user")) }))
            local exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)

            local r1, e1 = exec:call("kickside.datadog.traits:mute_monitor_tool", {
                connection_id = uuid.v4(),
                monitor_id = "12345",
            })
            test.is_nil(e1)
            test.is_false(r1.success)
            test.is_true(tostring(r1.error):find("confirm: true", 1, true) ~= nil)

            local r2, e2 = exec:call("kickside.datadog.traits:create_downtime_tool", {
                connection_id = uuid.v4(),
                scope = "env:prod",
                monitor_identifier = { monitor_id = "12345" },
            })
            test.is_nil(e2)
            test.is_false(r2.success)
            test.is_true(tostring(r2.error):find("confirm: true", 1, true) ~= nil)

            local r3, e3 = exec:call("kickside.datadog.traits:cancel_downtime_tool", {
                connection_id = uuid.v4(),
                downtime_id = "dt-abc",
            })
            test.is_nil(e3)
            test.is_false(r3.success)
            test.is_true(tostring(r3.error):find("confirm: true", 1, true) ~= nil)
        end)

        test.it("denies unauthenticated calls and hides unknown or foreign connections as NOT_FOUND without leaking secrets", function()
            local missing_id = uuid.v7()
            local unauth_exec = funcs.new():with_scope(assert(security.new_scope({})))
            local _, u_err = unauth_exec:call("kickside.datadog.traits:list_monitors_tool", {
                connection_id = missing_id,
            })
            test.not_nil(u_err)

            local scope = assert(security.new_scope({ assert(security.policy("app:user")) }))
            local stranger_exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(scope)

            local api_secret = "owner-dd-api-key"
            local app_secret = "owner-dd-app-key"
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.datadog.connection:connection",
                meta = { class = "connection", provider = "datadog", title = "Owner Datadog" },
                private_context = {
                    site = "datadoghq.com",
                    api_key = api_secret,
                    app_key = app_secret,
                    access_mode = "read_only",
                    timeout_seconds = "15",
                },
            })
            test.is_true(reg.success, tostring(reg.error))
            test.is_true(tostring(reg):find(api_secret, 1, true) == nil)
            test.is_true(tostring(reg):find(app_secret, 1, true) == nil)

            local r_nf, nf_err = stranger_exec:call("kickside.datadog.traits:get_monitor_tool", {
                connection_id = missing_id,
                monitor_id = "12345",
            })
            test.not_nil(nf_err, "nf_err nil; res=" .. tostring(r_nf))
            test.is_true(errors.is(nf_err, errors.NOT_FOUND), "nf_err=" .. tostring(nf_err))

            local r_f, f_err = stranger_exec:call("kickside.datadog.traits:get_monitor_tool", {
                connection_id = conn_id,
                monitor_id = "12345",
            })
            test.not_nil(f_err, "f_err nil; res=" .. tostring(r_f))
            test.is_true(errors.is(f_err, errors.NOT_FOUND), "f_err=" .. tostring(f_err))
            test.is_true(tostring(f_err):find(api_secret, 1, true) == nil)
            test.is_true(tostring(f_err):find(app_secret, 1, true) == nil)
        end)

        test.it("invokes get_status (zero HTTP), kickside.datadog:client contract, and least-privilege tool_access scopes", function()
            local owner_id = uuid.v4()
            local svc = assert(component.get_service())
            local reg = svc:register({
                component_id = owner_id,
                impl_id = "kickside.datadog.connection:connection",
                meta = { class = "connection", provider = "datadog", title = "Contract Datadog", connection_state = "connected" },
                private_context = {
                    site = "datadoghq.com",
                    api_key = "test-dd-api-key",
                    app_key = "test-dd-app-key",
                    access_mode = "read_only",
                    timeout_seconds = "15",
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            -- get_status delegates directly to base_connection (pure read model, zero HTTP)
            local conn_def = assert(contract.get("kickside.connection:connection"))
            local conn_inst, co_err = conn_def:open("kickside.datadog.connection:connection", { component_id = owner_id })
            test.is_nil(co_err)
            local st, st_err = conn_inst:get_status({})
            test.is_nil(st_err)
            test.is_true(st.success)
            test.eq(st.status, "connected")

            -- kickside.datadog:client contract enforces read_only refusal on writes
            local client_def = assert(contract.get("kickside.datadog:client"))
            local client_inst, cl_err = client_def:open("kickside.datadog.connection:connection", { component_id = owner_id })
            test.is_nil(cl_err, "cl_err=" .. tostring(cl_err))
            local wr_res, wr_err = client_inst:mute_monitor({ monitor_id = "12345", confirm = true })
            test.not_nil(wr_err, "wr_err nil; res=" .. tostring(wr_res))
            test.is_true(errors.is(wr_err, errors.PERMISSION_DENIED), "wr_err=" .. tostring(wr_err))

            -- Least-privilege execution via app:scope_dispatch_stub (genuinely evaluates funcs.call under each scope!)
            local ma_pol = assert(security.policy("kickside.datadog.security:module_access"))
            local mr_pol = assert(security.policy("kickside.datadog.security:module_runtime"))
            local cmp_ma = assert(security.policy("kickside.component.security:module_access"))
            local cmp_mr = assert(security.policy("kickside.component.security:module_runtime"))
            local db_pol = assert(security.policy("app:db_only"))
            local lp_actor = security.new_actor(uuid.v7(), {})

            local lp_scope = assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol }))
            local lp_exec = funcs.new():with_actor(lp_actor):with_scope(lp_scope)

            local dt_res, denied_tool_err = lp_exec:call("app:scope_dispatch_stub", {
                target = "kickside.datadog.traits:list_monitors_tool",
                args = { connection_id = owner_id },
            })
            test.not_nil(denied_tool_err, "denied_tool_err nil; res=" .. tostring(dt_res))
            test.is_true(errors.is(denied_tool_err, errors.PERMISSION_DENIED), "denied_tool_err=" .. tostring(denied_tool_err))

            -- reader_tools admits read tool (reaches NOT_FOUND) and denies responder/operator writes
            local reader_pol = assert(security.policy("kickside.datadog.security:reader_tools"))
            local reader_scope = assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, reader_pol }))
            local reader_exec = funcs.new():with_actor(lp_actor):with_scope(reader_scope)
            local rr_res, r_reach_err = reader_exec:call("app:scope_dispatch_stub", {
                target = "kickside.datadog.traits:list_monitors_tool",
                args = { connection_id = uuid.v4() },
            })
            test.not_nil(r_reach_err, "r_reach_err nil; res=" .. tostring(rr_res))
            test.is_true(errors.is(r_reach_err, errors.NOT_FOUND), "r_reach_err=" .. tostring(r_reach_err))

            local rw_res, r_write_deny = reader_exec:call("app:scope_dispatch_stub", {
                target = "kickside.datadog.traits:mute_monitor_tool",
                args = { connection_id = owner_id, monitor_id = "12345", confirm = true },
            })
            test.not_nil(r_write_deny, "r_write_deny nil; res=" .. tostring(rw_res))
            test.is_true(errors.is(r_write_deny, errors.PERMISSION_DENIED), "r_write_deny=" .. tostring(r_write_deny))

            -- responder_tools admits mute_monitor_tool and denies create_downtime_tool
            local responder_pol = assert(security.policy("kickside.datadog.security:responder_tools"))
            local responder_scope = assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, responder_pol }))
            local responder_exec = funcs.new():with_actor(lp_actor):with_scope(responder_scope)
            local rsp_res, resp_reach_err = responder_exec:call("app:scope_dispatch_stub", {
                target = "kickside.datadog.traits:mute_monitor_tool",
                args = { connection_id = uuid.v4(), monitor_id = "12345", confirm = true },
            })
            test.not_nil(resp_reach_err, "resp_reach_err nil; res=" .. tostring(rsp_res))
            test.is_true(errors.is(resp_reach_err, errors.NOT_FOUND), "resp_reach_err=" .. tostring(resp_reach_err))

            local rdt_res, resp_dt_deny = responder_exec:call("app:scope_dispatch_stub", {
                target = "kickside.datadog.traits:create_downtime_tool",
                args = { connection_id = owner_id, scope = "env:prod", monitor_identifier = { monitor_id = "12345" }, confirm = true },
            })
            test.not_nil(resp_dt_deny, "resp_dt_deny nil; res=" .. tostring(rdt_res))
            test.is_true(errors.is(resp_dt_deny, errors.PERMISSION_DENIED), "resp_dt_deny=" .. tostring(resp_dt_deny))

            -- operator_tools admits create_downtime_tool (reaches NOT_FOUND on missing connection)
            local operator_pol = assert(security.policy("kickside.datadog.security:operator_tools"))
            local operator_scope = assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, operator_pol }))
            local operator_exec = funcs.new():with_actor(lp_actor):with_scope(operator_scope)
            local odt_res, op_reach_err = operator_exec:call("app:scope_dispatch_stub", {
                target = "kickside.datadog.traits:create_downtime_tool",
                args = { connection_id = uuid.v4(), scope = "env:prod", monitor_identifier = { monitor_id = "12345" }, confirm = true },
            })
            test.not_nil(op_reach_err, "op_reach_err nil; res=" .. tostring(odt_res))
            test.is_true(errors.is(op_reach_err, errors.NOT_FOUND), "op_reach_err=" .. tostring(op_reach_err))
        end)

        test.it("rejects mismatched connection_id when capability is bound", function()
            local scope = assert(security.new_scope({ assert(security.policy("app:user")) }))
            local exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)
                :with_context({ connection_id = "conn-bound-a" })
            local res, err = exec:call("kickside.datadog.traits:list_monitors_tool", {
                connection_id = "conn-other-b",
            })
            test.is_nil(err)
            test.is_false(res.success)
            test.is_true(tostring(res.error):find("does not match", 1, true) ~= nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
