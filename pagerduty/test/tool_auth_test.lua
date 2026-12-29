-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Mandatory negative-auth, multi-user isolation, exact-ID policy evaluation,
-- no-shadowing split tool_access verification, provider_http_egress_policy +
-- metadata deny verification, schema/metadata checks, confirm guardrails,
-- pipe-table-free docs pages, and real least-privilege contract invocation tests.

local test = require("test")
local registry = require("registry")
local contract = require("contract")
local funcs = require("funcs")
local hash = require("hash")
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
    test.describe("pagerduty auth, metadata, schema, policies, docs, and contract", function()
        test.it("declares connection metadata, read_access admin, secret_fields, and string-typed credential_schema", function()
            local binding = assert(registry.get("kickside.pagerduty.connection:connection"))
            test.eq(binding.meta.provider, "pagerduty")
            test.eq(binding.meta.group, "Operations")
            test.eq(binding.meta.icon, "tabler:bell-ringing")
            test.eq(binding.meta.read_access, "admin")
            test.eq(#binding.meta.secret_fields, 2)
            test.eq(binding.meta.secret_fields[1].path[1], "api_token")
            test.eq(binding.meta.secret_fields[2].path[1], "webhook_secret")

            local by_key = {}
            for _, f in ipairs(binding.meta.credential_schema.fields) do
                by_key[f.key] = f
            end
            test.eq(by_key.api_token.type, "password")
            test.is_true(by_key.api_token.required)
            test.eq(by_key.from_email.type, "email")
            test.eq(by_key.region.type, "select")
            test.eq(by_key.region.default, "us")
            test.eq(#by_key.region.options, 2)
            test.eq(by_key.access_mode.type, "select")
            test.eq(by_key.access_mode.default, "read_only")
            test.eq(by_key.allowed_service_ids.type, "text")
            test.eq(by_key.webhook_secret.type, "password")
            test.is_true(by_key.webhook_secret.advanced)
            test.eq(by_key.timeout_seconds.type, "text")
            test.eq(by_key.timeout_seconds.default, "15")
            test.is_true(by_key.timeout_seconds.advanced)

            -- get_status and delete must NOT carry secret/HTTP policies or unused service import
            for _, id in ipairs({ "kickside.pagerduty.connection:get_status", "kickside.pagerduty.connection:delete" }) do
                local fn = assert(registry.get(id), id)
                local imports = fn.data and fn.data.imports or {}
                test.is_nil(imports.service, id .. " must not import service")
                local sec = fn.data and fn.data.security
                test.is_nil(sec and sec.policies, id .. " must not attach secret/HTTP policies")
            end

            -- verify_webhook_signature must have ZERO HTTP policies
            local wh_fn = assert(registry.get("kickside.pagerduty.connection:verify_webhook_signature"))
            local wh_pols = wh_fn.data and wh_fn.data.security and wh_fn.data.security.policies or {}
            test.eq(#wh_pols, 2)
            for _, p in ipairs(wh_pols) do
                test.is_true(tostring(p):find("http", 1, true) == nil, "verify_webhook_signature must not attach HTTP policy: " .. tostring(p))
            end
        end)

        test.it("exposes 8 read tools, 6 approval-gated write tools, 3 traits, 3 MCP presets, and 3 pipe-table-free docs pages", function()
            local read_tools = {
                "kickside.pagerduty.traits:list_incidents_tool",
                "kickside.pagerduty.traits:get_incident_tool",
                "kickside.pagerduty.traits:list_incident_notes_tool",
                "kickside.pagerduty.traits:list_oncalls_tool",
                "kickside.pagerduty.traits:list_services_tool",
                "kickside.pagerduty.traits:list_escalation_policies_tool",
                "kickside.pagerduty.traits:list_schedules_tool",
                "kickside.pagerduty.traits:list_users_tool",
            }
            for _, id in ipairs(read_tools) do
                local e = assert(registry.get(id), id)
                test.eq(e.meta.type, "tool")
                test.is_true(e.meta.public, id)
                test.eq(#e.meta.mcp.required_scopes, 1)
                test.eq(e.meta.mcp.required_scopes[1], "state.read")
            end

            local write_tools = {
                "kickside.pagerduty.traits:trigger_incident_tool",
                "kickside.pagerduty.traits:acknowledge_incident_tool",
                "kickside.pagerduty.traits:resolve_incident_tool",
                "kickside.pagerduty.traits:reassign_incident_tool",
                "kickside.pagerduty.traits:add_incident_note_tool",
                "kickside.pagerduty.traits:create_maintenance_window_tool",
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

            local r_trait = assert(registry.get("kickside.pagerduty.traits:pagerduty_reader"))
            test.eq(r_trait.meta.type, "agent.trait")
            test.eq(r_trait.meta.provider, "pagerduty")
            test.eq(r_trait.meta.web_component, "kickside-connection-trait-picker")
            test.is_true(r_trait.meta.public)
            test.eq(#r_trait.data.tools, 8)

            local resp_trait = assert(registry.get("kickside.pagerduty.traits:pagerduty_responder"))
            test.eq(resp_trait.meta.type, "agent.trait")
            test.eq(resp_trait.meta.provider, "pagerduty")
            test.is_true(resp_trait.meta.public)
            test.eq(#resp_trait.data.tools, 11)

            local o_trait = assert(registry.get("kickside.pagerduty.traits:pagerduty_operator"))
            test.eq(o_trait.meta.type, "agent.trait")
            test.eq(o_trait.meta.provider, "pagerduty")
            test.is_true(o_trait.meta.public)
            test.eq(#o_trait.data.tools, 14)

            local pr = assert(registry.get("kickside.pagerduty.traits:preset.reader"))
            test.eq(pr.meta.type, "mcp.preset")
            test.eq(#pr.meta.tool_ids, 8)

            local presp = assert(registry.get("kickside.pagerduty.traits:preset.responder"))
            test.eq(presp.meta.type, "mcp.preset")
            test.eq(#presp.meta.tool_ids, 11)

            local po = assert(registry.get("kickside.pagerduty.traits:preset.operator"))
            test.eq(po.meta.type, "mcp.preset")
            test.eq(#po.meta.tool_ids, 14)

            for _, doc_id in ipairs({
                "kickside.pagerduty.docs:pages.setup",
                "kickside.pagerduty.docs:pages.safety_model",
                "kickside.pagerduty.docs:pages.incident_workflows",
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
            local actor = security.new_actor("pagerduty-policy-audit-actor", {})

            for _, pol_id in ipairs({
                "kickside.pagerduty.security:module_access",
                "kickside.pagerduty.security:module_runtime",
                "kickside.pagerduty.security:reader_tools",
                "kickside.pagerduty.security:responder_tools",
                "kickside.pagerduty.security:operator_tools",
            }) do
                local decl = assert(registry.get(pol_id), pol_id)
                local resources = decl.data.policy.resources
                test.is_true(#resources > 0)
                for _, res in ipairs(resources) do
                    test.is_true(tostring(res):find("*", 1, true) == nil, "wildcard not allowed in " .. pol_id .. ": " .. tostring(res))
                end
            end

            -- module_access must NOT include deny_*_http policies
            local ma_decl = assert(registry.get("kickside.pagerduty.security:module_access"))
            for _, inc in ipairs(ma_decl.meta.includes or {}) do
                test.is_true(tostring(inc):find("deny_", 1, true) == nil, "module_access must not include " .. tostring(inc))
            end

            -- module_access & module_runtime must NOT shadow traits, presets, or *_tool entries
            local ma_pol = assert(security.policy("kickside.pagerduty.security:module_access"))
            local mr_pol = assert(security.policy("kickside.pagerduty.security:module_runtime"))
            test.eq(ma_pol:evaluate(actor, "contract.open", "kickside.pagerduty:client"), "allow")
            test.eq(ma_pol:evaluate(actor, "funcs.call", "kickside.pagerduty.connection:get_status"), "allow")
            test.eq(ma_pol:evaluate(actor, "funcs.call", "kickside.pagerduty.traits:list_incidents_tool"), "undefined")
            test.eq(ma_pol:evaluate(actor, "funcs.call", "kickside.pagerduty.traits:trigger_incident_tool"), "undefined")
            test.eq(ma_pol:evaluate(actor, "registry.get", "kickside.pagerduty.traits:pagerduty_reader"), "undefined")
            test.eq(ma_pol:evaluate(actor, "registry.get", "kickside.pagerduty.traits:preset.responder"), "undefined")
            test.eq(ma_pol:evaluate(actor, "registry.get", "kickside.pagerduty.traits:preset.operator"), "undefined")
            test.eq(mr_pol:evaluate(actor, "funcs.call", "kickside.pagerduty.traits:list_incidents_tool"), "undefined")

            -- Split intent: tool_access policies (operator_tools is strict superset)
            local reader_pol = assert(security.policy("kickside.pagerduty.security:reader_tools"))
            local responder_pol = assert(security.policy("kickside.pagerduty.security:responder_tools"))
            local operator_pol = assert(security.policy("kickside.pagerduty.security:operator_tools"))

            test.eq(assert(registry.get("kickside.pagerduty.security:reader_tools")).meta.intent, "tool_access")
            test.eq(assert(registry.get("kickside.pagerduty.security:responder_tools")).meta.intent, "tool_access")
            test.eq(assert(registry.get("kickside.pagerduty.security:operator_tools")).meta.intent, "tool_access")

            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.pagerduty.traits:list_incidents_tool"), "allow")
            test.eq(reader_pol:evaluate(actor, "registry.get", "kickside.pagerduty.traits:preset.responder"), "undefined")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.pagerduty.traits:acknowledge_incident_tool"), "undefined")
            test.eq(responder_pol:evaluate(actor, "registry.get", "kickside.pagerduty.traits:preset.responder"), "allow")
            test.eq(responder_pol:evaluate(actor, "funcs.call", "kickside.pagerduty.traits:acknowledge_incident_tool"), "allow")
            test.eq(responder_pol:evaluate(actor, "funcs.call", "kickside.pagerduty.traits:trigger_incident_tool"), "undefined")
            test.eq(operator_pol:evaluate(actor, "funcs.call", "kickside.pagerduty.traits:list_incidents_tool"), "allow")
            test.eq(operator_pol:evaluate(actor, "funcs.call", "kickside.pagerduty.traits:acknowledge_incident_tool"), "allow")
            test.eq(operator_pol:evaluate(actor, "funcs.call", "kickside.pagerduty.traits:trigger_incident_tool"), "allow")
            test.eq(operator_pol:evaluate(actor, "funcs.call", "kickside.pagerduty.traits:create_maintenance_window_tool"), "allow")
            test.eq(operator_pol:evaluate(actor, "registry.get", "kickside.pagerduty.traits:preset.reader"), "allow")
            test.eq(operator_pol:evaluate(actor, "registry.get", "kickside.pagerduty.traits:preset.responder"), "allow")
            test.eq(operator_pol:evaluate(actor, "registry.get", "kickside.pagerduty.traits:preset.operator"), "allow")

            -- provider_http_egress_policy pins strictly to https://api.(eu.)?pagerduty.com(:443)?/
            local egress_pol = assert(security.policy("kickside.pagerduty.security:provider_http_egress_policy"))
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.pagerduty.com/incidents"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.pagerduty.com:443/abilities"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.eu.pagerduty.com/incidents"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.eu.pagerduty.com:443/abilities"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.uk.pagerduty.com/incidents"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://evil.example.com/incidents"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.pagerduty.com.evil.com/incidents"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.pagerduty.com:8443/incidents"), "undefined")

            -- Outbound deny policies including Alibaba CGNAT 100.100.100.200 & IPv6 forms
            local deny_meta = assert(security.policy("kickside.pagerduty.security:deny_metadata_http"))
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://100.100.100.200/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://[::ffff:100.100.100.200]/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://[::ffff:6464:64c8]/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://169.254.169.254/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://metadata.google.internal/computeMetadata/v1/"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://api.pagerduty.com/incidents"), "undefined")

            local deny_plain = assert(security.policy("kickside.pagerduty.security:deny_plain_http"))
            test.eq(deny_plain:evaluate(actor, "http_client.request", "http://api.pagerduty.com/incidents"), "deny")

            local deny_priv = assert(security.policy("kickside.pagerduty.security:deny_private_http"))
            test.eq(deny_priv:evaluate(actor, "http_client.private_ip", "10.0.0.1"), "deny")
            test.eq(deny_priv:evaluate(actor, "http_client.insecure_tls", "api.pagerduty.com"), "deny")
            test.eq(deny_priv:evaluate(actor, "http_client.unix_socket", "/var/run/docker.sock"), "deny")

            -- Every outbound HTTP function.lua entry must attach all 6 service-only security policies
            local http_funcs = {
                "kickside.pagerduty.connection:test_connection",
                "kickside.pagerduty.connection:discover_resources",
                "kickside.pagerduty.connection:list_incidents",
                "kickside.pagerduty.connection:get_incident",
                "kickside.pagerduty.connection:list_incident_notes",
                "kickside.pagerduty.connection:list_oncalls",
                "kickside.pagerduty.connection:list_services",
                "kickside.pagerduty.connection:list_escalation_policies",
                "kickside.pagerduty.connection:list_schedules",
                "kickside.pagerduty.connection:list_users",
                "kickside.pagerduty.connection:trigger_incident",
                "kickside.pagerduty.connection:acknowledge_incident",
                "kickside.pagerduty.connection:resolve_incident",
                "kickside.pagerduty.connection:reassign_incident",
                "kickside.pagerduty.connection:add_incident_note",
                "kickside.pagerduty.connection:create_maintenance_window",
                "kickside.pagerduty.traits:list_incidents_tool",
                "kickside.pagerduty.traits:get_incident_tool",
                "kickside.pagerduty.traits:list_incident_notes_tool",
                "kickside.pagerduty.traits:list_oncalls_tool",
                "kickside.pagerduty.traits:list_services_tool",
                "kickside.pagerduty.traits:list_escalation_policies_tool",
                "kickside.pagerduty.traits:list_schedules_tool",
                "kickside.pagerduty.traits:list_users_tool",
                "kickside.pagerduty.traits:trigger_incident_tool",
                "kickside.pagerduty.traits:acknowledge_incident_tool",
                "kickside.pagerduty.traits:resolve_incident_tool",
                "kickside.pagerduty.traits:reassign_incident_tool",
                "kickside.pagerduty.traits:add_incident_note_tool",
                "kickside.pagerduty.traits:create_maintenance_window_tool",
                "kickside.pagerduty.source:pull_incidents",
                "kickside.pagerduty.source:pull_incidents_keys",
                "kickside.pagerduty.source:pull_oncalls",
                "kickside.pagerduty.source:pull_oncalls_keys",
                "kickside.pagerduty.block:escalate_or_triage_incident_fn",
            }
            for _, fn_id in ipairs(http_funcs) do
                local fn_entry = assert(registry.get(fn_id), fn_id)
                local pols = fn_entry.data and fn_entry.data.security and fn_entry.data.security.policies or {}
                local has = {}
                for _, p in ipairs(pols) do has[p] = true end
                test.is_true(has["kickside.pagerduty.security:secret_context_dispatch"], fn_id .. " missing secret_context_dispatch")
                test.is_true(has["kickside.pagerduty.security:secret_context_read"], fn_id .. " missing secret_context_read")
                test.is_true(has["kickside.pagerduty.security:provider_http_egress_policy"], fn_id .. " missing provider_http_egress_policy")
                test.is_true(has["kickside.pagerduty.security:deny_private_http"], fn_id .. " missing deny_private_http")
                test.is_true(has["kickside.pagerduty.security:deny_plain_http"], fn_id .. " missing deny_plain_http")
                test.is_true(has["kickside.pagerduty.security:deny_metadata_http"], fn_id .. " missing deny_metadata_http")
            end
        end)

        test.it("requires confirm=true on resolve, reassign, and create_maintenance_window tools", function()
            local scope = assert(security.named_scope("app:user"))
            local exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)

            local r1, e1 = exec:call("kickside.pagerduty.traits:resolve_incident_tool", {
                connection_id = uuid.v4(), incident_id = "INC1",
            })
            test.is_nil(e1)
            test.is_false(r1.success)
            test.is_true(tostring(r1.error):find("confirm: true", 1, true) ~= nil)

            local r2, e2 = exec:call("kickside.pagerduty.traits:reassign_incident_tool", {
                connection_id = uuid.v4(), incident_id = "INC1", assignee_ids = { "PUSR1" },
            })
            test.is_nil(e2)
            test.is_false(r2.success)
            test.is_true(tostring(r2.error):find("confirm: true", 1, true) ~= nil)

            local r3, e3 = exec:call("kickside.pagerduty.traits:create_maintenance_window_tool", {
                connection_id = uuid.v4(),
                service_ids = { "PSVC1" },
                start_time = "2026-12-29T01:00:00Z",
                end_time = "2026-12-29T02:00:00Z",
                description = "DB patch",
            })
            test.is_nil(e3)
            test.is_false(r3.success)
            test.is_true(tostring(r3.error):find("confirm: true", 1, true) ~= nil)
        end)

        test.it("denies unauthenticated calls and hides unknown or foreign connections as NOT_FOUND", function()
            local missing_id = uuid.v7()
            local unauth_exec = funcs.new():with_scope(assert(security.new_scope({})))
            local _, u_err = unauth_exec:call("kickside.pagerduty.traits:list_incidents_tool", {
                connection_id = missing_id,
            })
            test.not_nil(u_err)

            local scope = assert(security.named_scope("app:user"))
            local stranger_exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(scope)

            local secret = "pd-owner-token-demo"
            local wh_secret = "pd-owner-webhook-demo"
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.pagerduty.connection:connection",
                meta = { class = "connection", provider = "pagerduty", title = "Owner PagerDuty" },
                private_context = {
                    api_token = secret,
                    webhook_secret = wh_secret,
                    from_email = "owner@acme.com",
                    access_mode = "read_only",
                    timeout_seconds = "15",
                },
            })
            test.is_true(reg.success, tostring(reg.error))
            test.is_true(tostring(reg):find(secret, 1, true) == nil)
            test.is_true(tostring(reg):find(wh_secret, 1, true) == nil)

            local _, nf_err = stranger_exec:call("kickside.pagerduty.traits:get_incident_tool", {
                connection_id = missing_id, incident_id = "INC1",
            })
            test.not_nil(nf_err)
            test.is_true(errors.is(nf_err, errors.NOT_FOUND))

            local _, f_err = stranger_exec:call("kickside.pagerduty.traits:get_incident_tool", {
                connection_id = conn_id, incident_id = "INC1",
            })
            test.not_nil(f_err)
            test.is_true(errors.is(f_err, errors.NOT_FOUND))
            test.is_true(tostring(f_err):find(secret, 1, true) == nil)

            local _, w_err = stranger_exec:call("kickside.pagerduty.traits:trigger_incident_tool", {
                connection_id = conn_id, service_id = "PSVC1", title = "Outage",
            })
            test.not_nil(w_err)
            test.is_true(errors.is(w_err, errors.NOT_FOUND))
            test.is_true(tostring(w_err):find(secret, 1, true) == nil)
        end)

        test.it("invokes get_status (no HTTP) and kickside.pagerduty:client contract under least-privilege scopes", function()
            local owner_id = uuid.v4()
            local wh_secret = "pd-contract-webhook-secret"
            local svc = assert(component.get_service())
            local reg = svc:register({
                component_id = owner_id,
                impl_id = "kickside.pagerduty.connection:connection",
                meta = { class = "connection", provider = "pagerduty", title = "Contract PagerDuty", connection_state = "connected" },
                private_context = {
                    api_token = "pd-contract-token",
                    webhook_secret = wh_secret,
                    from_email = "ops@acme.com",
                    access_mode = "read_only",
                    timeout_seconds = "15",
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            -- get_status delegates directly to base.get_status (zero HTTP)
            local conn_def = assert(contract.get("kickside.connection:connection"))
            local conn_inst, co_err = conn_def:open("kickside.pagerduty.connection:connection", { component_id = owner_id })
            test.is_nil(co_err)
            local st, st_err = conn_inst:get_status({})
            test.is_nil(st_err)
            test.is_true(st.success)
            test.eq(st.status, "connected")

            -- kickside.pagerduty:client contract invocation
            local def = assert(contract.get("kickside.pagerduty:client"))
            local inst, o_err = def:open("kickside.pagerduty.connection:connection", { component_id = owner_id })
            test.is_nil(o_err, "open client: " .. tostring(o_err))
            test.not_nil(inst, "client inst")

            local body = '{"event":{"event_type":"incident.triggered"}}'
            local sig = "v1=" .. assert(hash.hmac_sha256(body, wh_secret))
            local vres, verr = inst:verify_webhook_signature({ raw_body = body, signature_header = sig })
            test.is_nil(verr, "verify_webhook_signature: " .. tostring(verr))
            test.is_true(vres.success, "vres.success")
            test.is_true(vres.verified, "vres.verified")

            -- read_only refuses writes
            local wr_res, wr_err = inst:acknowledge_incident({ incident_id = "INC1" })
            test.not_nil(wr_err, "wr_err expected, got res=" .. tostring(wr_res))
            test.is_true(errors.is(wr_err, errors.PERMISSION_DENIED), "wr_err PERMISSION_DENIED")

            -- Least-privilege execution under module_access + module_runtime + component + db_only
            local ma_pol = assert(security.policy("kickside.pagerduty.security:module_access"))
            local mr_pol = assert(security.policy("kickside.pagerduty.security:module_runtime"))
            local cmp_ma = assert(security.policy("kickside.component.security:module_access"))
            local cmp_mr = assert(security.policy("kickside.component.security:module_runtime"))
            local db_pol = assert(security.policy("app:db_only"))
            local lp_scope = assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol }))
            local lp_exec = funcs.new():with_scope(lp_scope):with_context({ component_id = owner_id })
            local lp_res, lp_err = lp_exec:call("kickside.pagerduty.connection:verify_webhook_signature", {
                raw_body = body, signature_header = sig,
            })
            test.is_nil(lp_err, "lp_err: " .. tostring(lp_err))
            test.is_true(lp_res.success, "lp_res.success")
            test.is_true(lp_res.verified, "lp_res.verified")

            -- Under module_access ONLY (without tool_access policies), real restricted-scope dispatch MUST deny tool calls
            local _, tool_denied = lp_exec:call("app:scope_dispatch_stub", {
                target = "kickside.pagerduty.traits:list_incidents_tool",
                args = { connection_id = uuid.v4() },
            })
            test.not_nil(tool_denied, "tool_denied expected under module_access-only scope")
            test.is_true(errors.is(tool_denied, errors.PERMISSION_DENIED), "tool_denied PERMISSION_DENIED")

            -- Positive reader_tools allows read tool (reaches service NOT_FOUND, zero live HTTP), denies write tool
            local reader_pol = assert(security.policy("kickside.pagerduty.security:reader_tools"))
            local reader_exec = funcs.new():with_scope(assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, reader_pol })))
            local _, read_reach = reader_exec:call("app:scope_dispatch_stub", {
                target = "kickside.pagerduty.traits:list_incidents_tool",
                args = { connection_id = uuid.v4() },
            })
            test.is_true(errors.is(read_reach, errors.NOT_FOUND))
            local _, write_deny = reader_exec:call("app:scope_dispatch_stub", {
                target = "kickside.pagerduty.traits:acknowledge_incident_tool",
                args = { connection_id = owner_id, incident_id = "INC1" },
            })
            test.is_true(errors.is(write_deny, errors.PERMISSION_DENIED))

            -- Positive responder_tools allows acknowledge (reaches NOT_FOUND), denies trigger_incident
            local resp_pol = assert(security.policy("kickside.pagerduty.security:responder_tools"))
            local resp_exec = funcs.new():with_scope(assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, resp_pol })))
            local _, ack_reach = resp_exec:call("app:scope_dispatch_stub", {
                target = "kickside.pagerduty.traits:acknowledge_incident_tool",
                args = { connection_id = uuid.v4(), incident_id = "INC1" },
            })
            test.is_true(errors.is(ack_reach, errors.NOT_FOUND))
            local _, trig_deny = resp_exec:call("app:scope_dispatch_stub", {
                target = "kickside.pagerduty.traits:trigger_incident_tool",
                args = { connection_id = owner_id, service_id = "PSVC1", title = "Outage" },
            })
            test.is_true(errors.is(trig_deny, errors.PERMISSION_DENIED))

            -- Positive operator_tools allows trigger_incident (reaches NOT_FOUND on missing conn)
            local op_pol = assert(security.policy("kickside.pagerduty.security:operator_tools"))
            local op_exec = funcs.new():with_scope(assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, op_pol })))
            local _, trig_reach = op_exec:call("app:scope_dispatch_stub", {
                target = "kickside.pagerduty.traits:trigger_incident_tool",
                args = { connection_id = uuid.v4(), service_id = "PSVC1", title = "Outage" },
            })
            test.is_true(errors.is(trig_reach, errors.NOT_FOUND))

            -- Component READ vs WRITE ACL isolation on a shared read_write connection
            local rw_id = uuid.v4()
            local rw_secret = "pd-shared-rw-token"
            local rw_reg = svc:register({
                component_id = rw_id,
                impl_id = "kickside.pagerduty.connection:connection",
                meta = { class = "connection", provider = "pagerduty", title = "Shared RW PagerDuty" },
                private_context = {
                    api_token = rw_secret,
                    from_email = "ops@acme.com",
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
            -- Positive READ: reaches input validation (invalid incident_id), NOT NOT_FOUND
            local ro_read_res, ro_read_err = ro_user_exec:call("kickside.pagerduty.traits:get_incident_tool", {
                connection_id = rw_id,
                incident_id = "../bad",
            })
            test.is_nil(ro_read_err)
            test.is_false(ro_read_res.success)
            test.is_true(tostring(ro_read_res.error):find("incident_id", 1, true) ~= nil)
            -- Negative WRITE: lacks ACCESS.WRITE -> hidden as NOT_FOUND
            local _, ro_write_err = ro_user_exec:call("kickside.pagerduty.traits:acknowledge_incident_tool", {
                connection_id = rw_id,
                incident_id = "INC1",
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
            local res, err = exec:call("kickside.pagerduty.traits:list_incidents_tool", {
                connection_id = "conn-other-b",
            })
            test.is_nil(err)
            test.is_false(res.success)
            test.is_true(tostring(res.error):find("does not match", 1, true) ~= nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
