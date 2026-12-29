-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive security, OAuth2 PKCE descriptor, settings validator,
-- create_policy.validate_private_context, secret-isolated webhook HMAC &
-- replay window, live narrow-scope OAuth & capacity_http.wrap, exact-ID
-- policy evaluation, zero-wildcard / zero-shadowing, pipe-table-free docs,
-- and multi-user ACL isolation tests for kickside/calendly.

local test = require("test")
local registry = require("registry")
local contract = require("contract")
local funcs = require("funcs")
local hash = require("hash")
local json = require("json")
local security = require("security")
local sql = require("sql")
local time = require("time")
local uuid = require("uuid")
local component = require("component")
local create_policy = require("create_policy")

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
    test.describe("calendly OAuth2 PKCE, settings, webhook secret isolation, policies, narrow-scope capacity_http.wrap, docs, and ACLs", function()
        test.it("declares canonical OAuth 2.0 PKCE (S256) provider and validates EVERY setting with read_access: admin ONLY on secrets", function()
            local oauth_prov = assert(registry.get("kickside.calendly.oauth:provider"))
            test.eq(oauth_prov.meta.oauth_provider, "calendly")
            test.eq(oauth_prov.meta.group, "Scheduling")
            test.eq(oauth_prov.meta.component.icon, "tabler:calendar-event")
            test.eq(oauth_prov.data.component_contract_id, "kickside.oauth:oauth_connection")
            test.eq(oauth_prov.data.connector_contract.implementation_id, "kickside.oauth:base_connector")

            local cv = oauth_prov.data.connector_contract.context_values
            test.eq(cv.oauth_authorization_endpoint, "https://auth.calendly.com/oauth/authorize")
            test.eq(cv.oauth_token_endpoint, "https://auth.calendly.com/oauth/token")
            test.eq(cv.oauth_token_auth_method, "client_secret_basic")
            test.eq(cv.oauth_token_body_encoding, "form")
            test.is_true(cv.oauth_use_pkce)
            test.eq(cv.oauth_pkce_method, "S256")

            -- Secret settings MUST declare read_access: admin; secret env vars MUST declare private: true
            for _, secret_setting in ipairs({
                "setting_client_id",
                "setting_client_secret",
                "setting_webhook_signing_key",
            }) do
                local s = assert(registry.get("kickside.calendly.oauth:" .. secret_setting), secret_setting)
                test.eq(s.data.read_access, "admin", secret_setting .. " must have read_access: admin")
                test.not_nil(s.data.validate_func, secret_setting .. " must declare validate_func")
            end
            test.is_true(assert(registry.get("kickside.calendly.oauth:client_secret")).meta.private)
            -- No dead CALENDLY_WEBHOOK_SIGNING_KEY env.variable exists (OAuth webhook signing key lives in workspace setting)
            local dead_wh_env = registry.get("kickside.calendly.oauth:webhook_signing_key")
            test.is_nil(dead_wh_env)

            -- Non-secret policy settings MUST NOT have read_access: admin and MUST declare validate_func
            for _, non_secret in ipairs({
                "setting_access_mode",
                "setting_default_organization_uri",
                "setting_allowed_invitee_domains",
                "setting_timeout_seconds",
            }) do
                local s = assert(registry.get("kickside.calendly.oauth:" .. non_secret), non_secret)
                test.is_nil(s.data.read_access, non_secret .. " MUST NOT have read_access: admin")
                test.not_nil(s.data.validate_func, non_secret .. " must declare validate_func")
            end

            local validator_cases = {
                { setting = "setting_client_id", fn = "validate_client_id", good = "cal-client-123", bad = "bad id with spaces" },
                { setting = "setting_client_secret", fn = "validate_client_secret", good = "cal-sec-123", bad = "bad\nsecret" },
                { setting = "setting_webhook_signing_key", fn = "validate_webhook_signing_key", good = "wh-key-123", bad = "bad key" },
                { setting = "setting_access_mode", fn = "validate_access_mode", good = "read_only", bad = "admin" },
                { setting = "setting_default_organization_uri", fn = "validate_default_organization_uri", good = "https://api.calendly.com/organizations/ORG-123", bad = "https://evil.com/organizations/ORG-123" },
                { setting = "setting_allowed_invitee_domains", fn = "validate_allowed_invitee_domains", good = "acme.com,partner.org", bad = "*.acme.com" },
                { setting = "setting_timeout_seconds", fn = "validate_timeout_seconds", good = "30", bad = "121" },
            }
            for _, vc in ipairs(validator_cases) do
                local s_entry = assert(registry.get("kickside.calendly.oauth:" .. vc.setting), vc.setting)
                test.eq(s_entry.data.validate_func, "kickside.calendly.oauth:" .. vc.fn)
                local ok_v, ok_err = funcs.call("kickside.calendly.oauth:" .. vc.fn, { value = vc.good })
                test.is_nil(ok_err, vc.fn)
                test.is_true(ok_v.valid, vc.fn .. " good")
                local bad_v, bad_err = funcs.call("kickside.calendly.oauth:" .. vc.fn, { value = vc.bad })
                test.is_nil(bad_err, vc.fn)
                test.is_false(bad_v.valid, vc.fn .. " bad")
            end
        end)

        test.it("declares PAT connection metadata, 2 secret_fields, context_required on all 4 contracts, pure lifecycle, pure normalizer, and secret-isolated webhook verifier", function()
            local binding = assert(registry.get("kickside.calendly.connection:connection"))
            test.eq(binding.meta.provider, "calendly")
            test.eq(binding.meta.group, "Scheduling")
            test.eq(binding.meta.icon, "tabler:calendar-event")
            test.eq(binding.meta.read_access, "admin")
            test.eq(#binding.meta.secret_fields, 2)
            local sec_set = {}
            for _, sf in ipairs(binding.meta.secret_fields) do
                test.eq(sf.type, "string")
                sec_set[sf.path[1]] = true
            end
            test.is_true(sec_set["access_token"])
            test.is_true(sec_set["webhook_signing_key"])

            for _, f in ipairs(binding.meta.credential_schema.fields) do
                test.is_true(f.type ~= "number", "field " .. tostring(f.key) .. " must be string-typed, not number")
            end

            local valid_err = create_policy.validate_private_context(binding, {
                access_token = "cal-pat-valid-token",
                webhook_signing_key = "cal-wh-signing-key",
                default_organization_uri = "https://api.calendly.com/organizations/ORG-1",
                access_mode = "read_only",
                allowed_invitee_domains = "acme.com",
                timeout_seconds = "30",
            })
            test.is_nil(valid_err, tostring(valid_err))

            local extra_err = create_policy.validate_private_context(binding, {
                access_token = "cal-pat-valid-token",
                undeclared_field = "nope",
            })
            test.not_nil(extra_err)

            test.eq(#binding.data.contracts, 4)
            for _, c in ipairs(binding.data.contracts) do
                test.eq(#c.context_required, 1, c.contract)
                test.eq(c.context_required[1], "component_id", c.contract)
            end

            -- Pure lifecycle & pure normalize_webhook_payload: zero service import, zero policies
            for _, id in ipairs({
                "kickside.calendly.connection:get_status",
                "kickside.calendly.connection:delete",
                "kickside.calendly.connection:normalize_webhook_payload",
            }) do
                local fn = assert(registry.get(id), id)
                local imports = fn.data and fn.data.imports or {}
                test.is_nil(imports.service, id .. " must not import service")
                local sec = fn.data and fn.data.security
                test.is_nil(sec and sec.policies, id .. " must not attach policies")
            end

            -- verify_webhook_signature: zero HTTP egress policies, zero service import, EXCLUSIVE holder of settings_admin_read
            local wh_fn = assert(registry.get("kickside.calendly.connection:verify_webhook_signature"))
            test.is_nil(wh_fn.data.imports and wh_fn.data.imports.service)
            local wh_pols = wh_fn.data.security and wh_fn.data.security.policies or {}
            local wh_has = {}
            for _, p in ipairs(wh_pols) do wh_has[p] = true end
            test.is_true(wh_has["kickside.calendly.security:settings_admin_read"])
            test.is_nil(wh_has["kickside.calendly.security:provider_http_egress_policy"])
            test.is_nil(wh_has["kickside.calendly.security:deny_private_http"])
        end)

        test.it("verifies Calendly-Webhook-Signature (t=...,v1=...) HMAC-SHA256 and replay window live via contract", function()
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local signing_key = "demo-wh-key-aaaa"
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.calendly.connection:connection",
                meta = { class = "connection", provider = "calendly", title = "WH Calendly", connection_state = "connected" },
                private_context = {
                    access_token = "cal-pat-wh-test",
                    webhook_signing_key = signing_key,
                    access_mode = "read_only",
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            local client_def = assert(contract.get("kickside.calendly:client"))
            local client_inst, cl_err = client_def:open("kickside.calendly.connection:connection", { component_id = conn_id })
            test.is_nil(cl_err)

            local payload = '{"event":"invitee.created","payload":{"email":"a@acme.com"}}'
            local now_ts = time.now():unix()
            local mac = assert(hash.hmac_sha256(tostring(now_ts) .. "." .. payload, signing_key))
            local valid_sig = "t=" .. tostring(now_ts) .. ",v1=" .. mac

            local ok_res, ok_err = client_inst:verify_webhook_signature({
                payload = payload,
                signature_header = valid_sig,
                tolerance_seconds = 300,
            })
            test.is_nil(ok_err)
            test.is_true(ok_res and ok_res.success)
            test.is_true(ok_res.valid)
            test.eq(ok_res.algorithm, "hmac-sha256")
            test.eq(ok_res.timestamp, now_ts)

            -- Replay window expired on real server clock: MUST reject stale timestamp
            -- EVEN IF caller attempts to forge now_unix = stale_ts!
            local stale_ts = now_ts - 1000
            local stale_mac = assert(hash.hmac_sha256(tostring(stale_ts) .. "." .. payload, signing_key))
            local stale_sig = "t=" .. tostring(stale_ts) .. ",v1=" .. stale_mac
            local stale_res, stale_err = client_inst:verify_webhook_signature({
                payload = payload,
                signature_header = stale_sig,
                tolerance_seconds = 300,
                now_unix = stale_ts,
            })
            test.is_nil(stale_err)
            test.is_true(stale_res and stale_res.success)
            test.is_false(stale_res.valid)
            test.eq(stale_res.reason, "timestamp_outside_tolerance")

            -- Excessively large caller tolerance_seconds (> 600) MUST be rejected server-side
            local _, bad_tol_err = client_inst:verify_webhook_signature({
                payload = payload,
                signature_header = valid_sig,
                tolerance_seconds = 601,
            })
            test.not_nil(bad_tol_err)

            -- Wrong HMAC
            local bad_mac = string.rep("a", 64)
            local bad_res, bad_err = client_inst:verify_webhook_signature({
                payload = payload,
                signature_header = "t=" .. tostring(now_ts) .. ",v1=" .. bad_mac,
            })
            test.is_nil(bad_err)
            test.is_false(bad_res.valid)
            test.eq(bad_res.reason, "signature_mismatch")

            -- Malformed header
            local mal_res, mal_err = client_inst:verify_webhook_signature({
                payload = payload,
                signature_header = "t=notanumber,v1=short",
            })
            test.is_nil(mal_err)
            test.is_false(mal_res.valid)
            test.eq(mal_res.reason, "malformed_signature_header")
        end)

        test.it("exposes 8 read tools, 3 approval-gated write tools (additionalProperties=false), 3 traits, 3 MCP presets, and 3 pipe-table-free docs pages", function()
            local read_tools = {
                "kickside.calendly.traits:get_current_user_tool",
                "kickside.calendly.traits:list_event_types_tool",
                "kickside.calendly.traits:get_event_type_tool",
                "kickside.calendly.traits:list_scheduled_events_tool",
                "kickside.calendly.traits:get_scheduled_event_tool",
                "kickside.calendly.traits:list_event_invitees_tool",
                "kickside.calendly.traits:list_available_times_tool",
                "kickside.calendly.traits:list_organization_memberships_tool",
            }
            for _, id in ipairs(read_tools) do
                local e = assert(registry.get(id), id)
                test.eq(e.meta.type, "tool")
                test.is_true(e.meta.public, id)
                test.eq(#e.meta.mcp.required_scopes, 1)
                test.eq(e.meta.mcp.required_scopes[1], "state.read")
                local schema = assert(json.decode(e.meta.input_schema), id)
                test.is_false(schema.additionalProperties, id .. " must set additionalProperties=false")
            end

            local write_tools = {
                "kickside.calendly.traits:create_scheduling_link_tool",
                "kickside.calendly.traits:cancel_event_tool",
                "kickside.calendly.traits:mark_invitee_no_show_tool",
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
                local schema = assert(json.decode(e.meta.input_schema), id)
                test.is_false(schema.additionalProperties, id .. " must set additionalProperties=false")
            end

            test.eq(#assert(registry.get("kickside.calendly.traits:calendly_reader")).data.tools, 8)
            test.eq(#assert(registry.get("kickside.calendly.traits:calendly_scheduler")).data.tools, 9)
            test.eq(#assert(registry.get("kickside.calendly.traits:calendly_operator")).data.tools, 11)
            test.eq(#assert(registry.get("kickside.calendly.traits:preset.reader")).meta.tool_ids, 8)
            test.eq(#assert(registry.get("kickside.calendly.traits:preset.scheduler")).meta.tool_ids, 9)
            test.eq(#assert(registry.get("kickside.calendly.traits:preset.operator")).meta.tool_ids, 11)

            for _, doc_id in ipairs({
                "kickside.calendly.docs:pages.setup",
                "kickside.calendly.docs:pages.safety_model",
                "kickside.calendly.docs:pages.scheduling_sync_and_webhooks",
            }) do
                local doc = assert(registry.get(doc_id), doc_id)
                test.eq(doc.meta.type, "wippy.documentation.page")
                test.eq(doc.data.document_kind, "guide")
                test.eq(doc.data.status, "stable")
                test.is_true(type(doc.data.content) == "string" and #doc.data.content > 100, doc_id)
                test.is_false(has_pipe_table(doc.data.content), "GFM pipe table not allowed in " .. doc_id)
            end
        end)

        test.it("evaluates exact-ID policies, narrow-scope settings_read, narrow-scope capacity_http.wrap, egress pinning, and metadata denies", function()
            local actor = security.new_actor("calendly-policy-audit-actor", {})

            for _, pol_id in ipairs({
                "kickside.calendly.security:module_access",
                "kickside.calendly.security:module_runtime",
                "kickside.calendly.security:module_management",
                "kickside.calendly.security:reader_tools",
                "kickside.calendly.security:scheduler_tools",
                "kickside.calendly.security:operator_tools",
                "kickside.calendly.security:settings_read",
                "kickside.calendly.security:settings_admin_read",
                "kickside.calendly.security:component_oauth_read",
            }) do
                local decl = assert(registry.get(pol_id), pol_id)
                local resources = decl.data.policy.resources
                test.is_true(#resources > 0)
                for _, res in ipairs(resources) do
                    test.is_true(tostring(res):find("*", 1, true) == nil, "wildcard not allowed in " .. pol_id .. ": " .. tostring(res))
                end
            end

            -- module_management exposes secret setting definitions and validators for delegated admins
            local mm_pol = assert(security.policy("kickside.calendly.security:module_management"))
            test.eq(mm_pol:evaluate(actor, "registry.get", "kickside.calendly.oauth:setting_client_id"), "allow")
            test.eq(mm_pol:evaluate(actor, "registry.get", "kickside.calendly.oauth:setting_client_secret"), "allow")
            test.eq(mm_pol:evaluate(actor, "registry.get", "kickside.calendly.oauth:setting_webhook_signing_key"), "allow")
            test.eq(mm_pol:evaluate(actor, "funcs.call", "kickside.calendly.oauth:validate_webhook_signing_key"), "allow")
            test.eq(mm_pol:evaluate(actor, "funcs.call", "kickside.calendly.traits:create_scheduling_link_tool"), "undefined")

            -- Zero tool shadowing in module_access / module_runtime
            local ma_pol = assert(security.policy("kickside.calendly.security:module_access"))
            local mr_pol = assert(security.policy("kickside.calendly.security:module_runtime"))
            test.eq(ma_pol:evaluate(actor, "contract.open", "kickside.calendly:client"), "allow")
            test.eq(ma_pol:evaluate(actor, "registry.get", "kickside.calendly.oauth:provider"), "allow")
            test.eq(ma_pol:evaluate(actor, "registry.get", "kickside.calendly.oauth:setting_access_mode"), "allow")
            test.eq(ma_pol:evaluate(actor, "registry.get", "kickside.calendly.oauth:setting_client_secret"), "undefined")
            test.eq(ma_pol:evaluate(actor, "funcs.call", "kickside.calendly.traits:get_current_user_tool"), "undefined")
            test.eq(ma_pol:evaluate(actor, "funcs.call", "kickside.calendly.traits:create_scheduling_link_tool"), "undefined")
            test.eq(mr_pol:evaluate(actor, "funcs.call", "kickside.calendly.traits:get_current_user_tool"), "undefined")

            local reader_pol = assert(security.policy("kickside.calendly.security:reader_tools"))
            local sched_pol = assert(security.policy("kickside.calendly.security:scheduler_tools"))
            local op_pol = assert(security.policy("kickside.calendly.security:operator_tools"))
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.calendly.traits:list_available_times_tool"), "allow")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.calendly.traits:create_scheduling_link_tool"), "undefined")
            test.eq(sched_pol:evaluate(actor, "funcs.call", "kickside.calendly.traits:create_scheduling_link_tool"), "allow")
            test.eq(sched_pol:evaluate(actor, "funcs.call", "kickside.calendly.traits:cancel_event_tool"), "undefined")
            test.eq(op_pol:evaluate(actor, "funcs.call", "kickside.calendly.traits:cancel_event_tool"), "allow")
            test.eq(op_pol:evaluate(actor, "funcs.call", "kickside.calendly.traits:mark_invitee_no_show_tool"), "allow")

            -- Egress & metadata denies
            local egress_pol = assert(security.policy("kickside.calendly.security:provider_http_egress_policy"))
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.calendly.com/users/me"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.calendly.com" .. ":443" .. "/event_types?count=10"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://auth.calendly.com/oauth/token"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.calendly.com" .. ":8443" .. "/users/me"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.calendly.com.evil.com/users/me"), "undefined")

            local deny_meta = assert(security.policy("kickside.calendly.security:deny_metadata_http"))
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://169.254.169.254/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://100.100.100.200/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://[::ffff:100.100.100.200]/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://[::ffff:6464:64c8]/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://metadata.google.internal/computeMetadata/v1/"), "deny")

            -- settings_read denies list_settings.endpoint and NEVER returns secrets under live narrow scope
            local sr_pol = assert(security.policy("kickside.calendly.security:settings_read"))
            test.eq(sr_pol:evaluate(actor, "access", "kickside.settings.api:list_settings.endpoint"), "undefined")
            local lp_scope = assert(security.new_scope({ sr_pol }))
            local lp_def = assert(contract.get("kickside.settings:settings"))
            local lp_inst = assert((lp_def :: any):with_actor(actor):with_scope(lp_scope):open())
            local lp_res, lp_err = lp_inst:get_namespace({ namespace = "kickside.calendly.oauth" })
            test.is_nil(lp_err)
            test.is_true(lp_res and lp_res.success)
            test.eq(lp_res.values.access_mode, "read_only")
            test.eq(lp_res.values.timeout_seconds, "30")
            test.is_nil(lp_res.values.client_id)
            test.is_nil(lp_res.values.client_secret)
            test.is_nil(lp_res.values.webhook_signing_key)

            -- Live narrow-scope component_oauth_read + db_only: exercises BOTH get_access_context AND capacity_http.wrap (query / query_components_func) with ZERO app:user wildcard!
            local co_pol = assert(security.policy("kickside.calendly.security:component_oauth_read"))
            local db_only_pol = assert(security.policy("app:db_only"))
            local co_scope = assert(security.new_scope({ co_pol, db_only_pol }))

            -- Register a real connection owned by current test actor so capacity_http.wrap queries it cleanly under narrow scope
            local svc = assert(component.get_service())
            local cap_conn_id = uuid.v4()
            local cap_reg = svc:register({
                component_id = cap_conn_id,
                impl_id = "kickside.calendly.connection:connection",
                meta = { class = "connection", provider = "calendly", title = "Capacity Narrow Test", connection_state = "connected" },
                private_context = { access_token = "cal-pat-cap-test", access_mode = "read_only" },
            })
            test.is_true(cap_reg.success, tostring(cap_reg.error))

            local current_actor = assert(security.actor())
            local cs_def = assert(contract.get("kickside.component:component_service"))
            local cs_inst, cs_open_err = (cs_def :: any):with_actor(current_actor):with_scope(co_scope):open()
            test.is_nil(cs_open_err)
            local q_res, q_err = cs_inst:query({
                component_ids = { cap_conn_id },
                meta = { class = "connection" },
                include = { meta = true },
                limit = 1,
            })
            test.is_nil(q_err)
            test.is_true(q_res and q_res.success)
            test.eq(#q_res.components, 1)

            -- Also run capacity_http.wrap directly inside a narrow-scope frame (ONLY component_oauth_read + db_only, NO app:user!)
            local cap_probe_exec = funcs.new():with_actor(current_actor):with_scope(co_scope)
            local cap_out, cap_err = cap_probe_exec:call("app:capacity_probe_stub", { component_id = cap_conn_id })
            test.is_nil(cap_err)
            test.is_true(cap_out and cap_out.success)
            test.eq(cap_out.component_id, cap_conn_id)

            -- Live DB-backed narrow-scope HTTP 429 capacity_http.wrap floor test (NO app:user!):
            -- 1st HTTP 429 records DB capacity floor; immediate 2nd call fails closed with
            -- errors.RATE_LIMITED, details.scope == "capacity", and ZERO extra HTTP calls!
            local cap_429_out, cap_429_err = cap_probe_exec:call("app:capacity_probe_stub", {
                component_id = cap_conn_id,
                mode = "rate_limit_429",
                retry_after_ms = 5000,
            })
            test.is_nil(cap_429_err, tostring(cap_429_err))
            test.is_nil(cap_429_out.e1, "first 429 should return envelope, got err: " .. tostring(cap_429_out.e1))
            test.is_false(cap_429_out.r1.success)
            test.eq(cap_429_out.r1.status_code, 429)
            test.is_nil(cap_429_out.r2)
            test.is_true(cap_429_out.e2_is_rate_limited, "immediate retry must fail with errors.RATE_LIMITED")
            test.eq(cap_429_out.e2_scope, "capacity")
            test.eq(cap_429_out.inner_hits, 1, "capacity_http must block immediate retry with 0 extra HTTP calls")

            -- Live narrow-scope OAuth verification in DB:
            -- Register real kickside.oauth:oauth_connection components and seed kickside_oauth_connections rows
            -- for (a) connected calendly, (b) foreign provider quickbooks, (c) needs_reauth, (d) disabled.
            local function seed_oauth_conn(provider: string, state: string): string
                local cid = uuid.v4()
                local reg = svc:register({
                    component_id = cid,
                    impl_id = "kickside.oauth:oauth_connection",
                    meta = { class = "connection", provider = "calendly", title = "OAuth " .. provider .. " " .. state, connection_state = "connected" },
                    private_context = {},
                })
                test.is_true(reg.success, tostring(reg.error))
                local db = assert(sql.get("app:db"))
                local _, ins_err = db:execute(
                    [[INSERT INTO kickside_oauth_connections (id, component_id, provider, connection_name, connection_state, oauth_data_encrypted)
                      VALUES ($1, $2, $3, $4, $5, $6)]],
                    { uuid.v4(), cid, provider, "OAuth " .. provider, state, "enc-stub" }
                )
                db:release()
                test.is_nil(ins_err, tostring(ins_err))
                return cid
            end

            local foreign_cid = seed_oauth_conn("quickbooks", "connected")
            local reauth_cid = seed_oauth_conn("calendly", "needs_reauth")
            local disabled_cid = seed_oauth_conn("calendly", "disabled")
            local live_oauth_cid = seed_oauth_conn("calendly", "connected")

            local ma_for_oauth = assert(security.policy("kickside.calendly.security:module_access"))
            local mr_for_oauth = assert(security.policy("kickside.calendly.security:module_runtime"))
            local cmp_ma_o = assert(security.policy("kickside.component.security:module_access"))
            local cmp_mr_o = assert(security.policy("kickside.component.security:module_runtime"))
            local reader_for_oauth = assert(security.policy("kickside.calendly.security:reader_tools"))
            local narrow_oauth_exec = funcs.new()
                :with_actor(current_actor)
                :with_scope(assert(security.new_scope({ ma_for_oauth, mr_for_oauth, cmp_ma_o, cmp_mr_o, db_only_pol, reader_for_oauth })))

            -- Foreign provider (quickbooks) spoofed as calendly in public_meta MUST be rejected via live opened:get_info({})!
            local for_res, for_err = narrow_oauth_exec:call("app:scope_dispatch_stub", {
                target = "kickside.calendly.traits:get_current_user_tool",
                args = { connection_id = foreign_cid },
            })
            test.is_nil(for_err)
            test.is_false(for_res and for_res.success)
            test.is_true(tostring(for_res.error):find("provider mismatch", 1, true) ~= nil)

            -- needs_reauth and disabled MUST be rejected with PERMISSION_DENIED under narrow scope!
            for _, cid in ipairs({ reauth_cid, disabled_cid }) do
                local _, st_err = narrow_oauth_exec:call("app:scope_dispatch_stub", {
                    target = "kickside.calendly.traits:get_current_user_tool",
                    args = { connection_id = cid },
                })
                test.is_true(errors.is(st_err, errors.PERMISSION_DENIED))
            end

            -- Unbound call to verify_webhook_signature without component_id context MUST fail closed!
            local _, unbound_err = funcs.call("kickside.calendly.connection:verify_webhook_signature", {
                connection_id = live_oauth_cid,
                payload = "{}",
                signature_header = "t=1,v1=" .. string.rep("0", 64),
            })
            test.not_nil(unbound_err)

            -- Live OAuth verify_webhook_signature invoked via contract.open reads workspace webhook_signing_key via exclusive settings_admin_read!
            local set_def = assert(contract.get("kickside.settings:settings"))
            local set_inst = assert((set_def :: any):open())
            local set_res, set_err = set_inst:set({
                namespace = "kickside.calendly.oauth",
                key = "webhook_signing_key",
                value = "demo-ws-key-aaaa",
            })
            test.is_nil(set_err)
            test.is_true(set_res and set_res.success, tostring(set_res and set_res.error))

            local wh_ts = time.now():unix()
            local wh_body = '{"event":"invitee.created","payload":{"email":"oauth@acme.com"}}'
            local wh_mac = assert(hash.hmac_sha256(tostring(wh_ts) .. "." .. wh_body, "demo-ws-key-aaaa"))
            local narrow_oauth_scope = assert(security.new_scope({ ma_for_oauth, mr_for_oauth, cmp_ma_o, cmp_mr_o, db_only_pol }))
            local wh_client_def = assert(contract.get("kickside.calendly:client"))
            local wh_client_inst, wh_open_err = (wh_client_def :: any)
                :with_actor(current_actor)
                :with_scope(narrow_oauth_scope)
                :open("kickside.calendly.connection:connection", { component_id = live_oauth_cid })
            test.is_nil(wh_open_err, tostring(wh_open_err))
            local wh_res, wh_err = wh_client_inst:verify_webhook_signature({
                payload = wh_body,
                signature_header = "t=" .. tostring(wh_ts) .. ",v1=" .. wh_mac,
            })
            test.is_nil(wh_err, tostring(wh_err))
            test.is_true(wh_res and wh_res.success and wh_res.valid)

            -- Clean up workspace setting override
            local _, unset_err = set_inst:unset({
                namespace = "kickside.calendly.oauth",
                key = "webhook_signing_key",
            })
            test.is_nil(unset_err)

            -- Verify NO tool, source, sink, or outbound HTTP handler attaches settings_admin_read
            local http_funcs = {
                "kickside.calendly.connection:test_connection",
                "kickside.calendly.connection:discover_resources",
                "kickside.calendly.connection:get_current_user",
                "kickside.calendly.connection:list_event_types",
                "kickside.calendly.connection:get_event_type",
                "kickside.calendly.connection:list_scheduled_events",
                "kickside.calendly.connection:get_scheduled_event",
                "kickside.calendly.connection:list_event_invitees",
                "kickside.calendly.connection:list_available_times",
                "kickside.calendly.connection:list_organization_memberships",
                "kickside.calendly.connection:create_scheduling_link",
                "kickside.calendly.connection:cancel_event",
                "kickside.calendly.connection:mark_invitee_no_show",
                "kickside.calendly.traits:get_current_user_tool",
                "kickside.calendly.traits:list_event_types_tool",
                "kickside.calendly.traits:get_event_type_tool",
                "kickside.calendly.traits:list_scheduled_events_tool",
                "kickside.calendly.traits:get_scheduled_event_tool",
                "kickside.calendly.traits:list_event_invitees_tool",
                "kickside.calendly.traits:list_available_times_tool",
                "kickside.calendly.traits:list_organization_memberships_tool",
                "kickside.calendly.traits:create_scheduling_link_tool",
                "kickside.calendly.traits:cancel_event_tool",
                "kickside.calendly.traits:mark_invitee_no_show_tool",
                "kickside.calendly.source:pull_scheduled_events",
                "kickside.calendly.source:pull_event_types",
                "kickside.calendly.source:pull_invitees",
                "kickside.calendly.source:pull_scheduled_events_keys",
                "kickside.calendly.source:pull_event_types_keys",
                "kickside.calendly.source:pull_invitees_keys",
                "kickside.calendly.sink:write_scheduling_link",
            }
            for _, fn_id in ipairs(http_funcs) do
                local fn_entry = assert(registry.get(fn_id), fn_id)
                local pols = fn_entry.data and fn_entry.data.security and fn_entry.data.security.policies or {}
                local has = {}
                for _, p in ipairs(pols) do has[p] = true end
                test.is_nil(has["kickside.calendly.security:settings_admin_read"], fn_id .. " MUST NOT attach settings_admin_read")
                test.is_true(has["kickside.calendly.security:secret_context_dispatch"], fn_id .. " missing secret_context_dispatch")
                test.is_true(has["kickside.calendly.security:secret_context_read"], fn_id .. " missing secret_context_read")
                test.is_true(has["kickside.calendly.security:component_oauth_read"], fn_id .. " missing component_oauth_read")
                test.is_true(has["kickside.calendly.security:settings_read"], fn_id .. " missing settings_read")
                test.is_true(has["kickside.calendly.security:provider_http_egress_policy"], fn_id .. " missing provider_http_egress_policy")
                test.is_true(has["kickside.calendly.security:deny_private_http"], fn_id .. " missing deny_private_http")
                test.is_true(has["kickside.calendly.security:deny_plain_http"], fn_id .. " missing deny_plain_http")
                test.is_true(has["kickside.calendly.security:deny_metadata_http"], fn_id .. " missing deny_metadata_http")
            end
        end)

        test.it("requires confirm=true on all 3 write tools and enforces ACL isolation + bound connection_id matching", function()
            local scope = assert(security.named_scope("app:user"))
            local exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)

            local cases = {
                { "kickside.calendly.traits:create_scheduling_link_tool", { connection_id = uuid.v4(), event_type = "ET-1" } },
                { "kickside.calendly.traits:cancel_event_tool", { connection_id = uuid.v4(), event = "EV-1" } },
                { "kickside.calendly.traits:mark_invitee_no_show_tool", { connection_id = uuid.v4(), invitee = "https://api.calendly.com/scheduled_events/EV-1/invitees/INV-1" } },
            }
            for _, c in ipairs(cases) do
                local r, e = exec:call(c[1], c[2])
                test.is_nil(e, c[1])
                test.is_false(r.success, c[1])
                test.is_true(tostring(r.error):find("confirm: true", 1, true) ~= nil, c[1])
            end

            -- Unauthenticated call denied
            local unauth_exec = funcs.new():with_scope(assert(security.new_scope({})))
            local _, u_err = unauth_exec:call("kickside.calendly.traits:get_current_user_tool", { connection_id = uuid.v7() })
            test.not_nil(u_err)

            -- Stranger gets NOT_FOUND and secret never leaks
            local secret_tok = "cal-owner-secret-token-xyz"
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.calendly.connection:connection",
                meta = { class = "connection", provider = "calendly", title = "Owner Calendly", connection_state = "connected" },
                private_context = { access_token = secret_tok, access_mode = "read_only" },
            })
            test.is_true(reg.success, tostring(reg.error))

            local stranger_exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(scope)
            local _, f_err = stranger_exec:call("kickside.calendly.traits:get_current_user_tool", { connection_id = conn_id })
            test.is_true(errors.is(f_err, errors.NOT_FOUND))
            test.is_true(tostring(f_err):find(secret_tok, 1, true) == nil)

            -- Split tool policies under least privilege
            local ma_pol = assert(security.policy("kickside.calendly.security:module_access"))
            local mr_pol = assert(security.policy("kickside.calendly.security:module_runtime"))
            local cmp_ma = assert(security.policy("kickside.component.security:module_access"))
            local cmp_mr = assert(security.policy("kickside.component.security:module_runtime"))
            local db_pol = assert(security.policy("app:db_only"))

            local reader_pol = assert(security.policy("kickside.calendly.security:reader_tools"))
            local reader_exec = funcs.new():with_scope(assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, reader_pol })))
            local _, r_deny_wr = reader_exec:call("app:scope_dispatch_stub", {
                target = "kickside.calendly.traits:create_scheduling_link_tool",
                args = { connection_id = conn_id, event_type = "ET-1", confirm = true },
            })
            test.is_true(errors.is(r_deny_wr, errors.PERMISSION_DENIED))

            local sched_pol = assert(security.policy("kickside.calendly.security:scheduler_tools"))
            local sched_exec = funcs.new():with_scope(assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, sched_pol })))
            local _, s_deny_cancel = sched_exec:call("app:scope_dispatch_stub", {
                target = "kickside.calendly.traits:cancel_event_tool",
                args = { connection_id = conn_id, event = "EV-1", confirm = true },
            })
            test.is_true(errors.is(s_deny_cancel, errors.PERMISSION_DENIED))

            -- Bound connection_id mismatch rejected
            local bound_exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)
                :with_context({ connection_id = "conn-bound-1" })
            local bm_res, bm_err = bound_exec:call("kickside.calendly.traits:get_current_user_tool", {
                connection_id = "conn-other-2",
            })
            test.is_nil(bm_err)
            test.is_false(bm_res.success)
            test.is_true(tostring(bm_res.error):find("does not match", 1, true) ~= nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
