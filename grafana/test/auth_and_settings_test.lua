-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive verification of:
--   * Live create_policy.validate_private_context, secret_fields, 4 contracts
--   * settings_block order: 56 & 7 admin-validated settings (read_access: admin on webhook_secret ONLY)
--   * Pure lifecycle.lua & normalize_webhook_event (zero policies, zero service import)
--   * Zero-egress verify_webhook_request (settings_admin_read attached EXCLUSIVELY here)
--   * Exact-ID policies (zero wildcards, zero tool shadowing, zero http_client.private_ip grant)
--   * Live narrow-scope settings_read (hides admin webhook_secret) & tool RBAC ladder
--   * Tighten-only guardrail precedence & fail-closed get_runtime_context / settings errors
--   * CRITICAL TRUST BOUNDARY: public_meta injection completely ignored
--   * Live contract.get dispatch across client, pullable, and writable + cross-user NOT_FOUND isolation
--   * 3 embedded docs with ZERO GFM pipe tables

local test = require("test")
local contract = require("contract")
local funcs = require("funcs")
local hash = require("hash")
local json = require("json")
local registry = require("registry")
local security = require("security")
local uuid = require("uuid")
local component = require("component")
local config = require("config")
local create_policy = require("create_policy")

local BASE_URL = "https://metrics.grafana.example.com"
local FAKE_TOKEN = "glsa" .. "_auth_test_tok_0001"

local function has_policy(pols: { string }, target: string): boolean
    for _, p in ipairs(pols) do
        if p == target then return true end
    end
    return false
end

local function define_tests()
    test.describe("grafana auth, settings, trust boundary, narrow policies, docs, and live contracts", function()
        test.it("validates credential_schema live via create_policy, 7 settings with order 56, 11 tools, 3 traits, 3 presets, and 3 pipe-table-free docs", function()
            -- Settings block order: 56
            local block = assert(registry.get("kickside.grafana.settings:settings_block"))
            test.eq(block.meta.type, "kickside.settings:block")
            test.eq(block.data.order, 56)
            test.eq(block.data.namespace, "kickside.grafana.settings")

            -- read_access: admin strictly on secret setting ONLY
            local wh_setting = assert(registry.get("kickside.grafana.settings:setting_webhook_secret"))
            test.eq(wh_setting.data.value_type, "secret")
            test.eq(wh_setting.data.read_access, "admin")
            test.is_true(type(wh_setting.data.validate_func) == "string" and wh_setting.data.validate_func ~= "")

            for _, sid in ipairs({
                "kickside.grafana.settings:setting_access_mode",
                "kickside.grafana.settings:setting_allowed_datasource_uids",
                "kickside.grafana.settings:setting_allowed_folder_uids",
                "kickside.grafana.settings:setting_max_query_range_seconds",
                "kickside.grafana.settings:setting_max_silence_duration_seconds",
                "kickside.grafana.settings:setting_timeout_seconds",
            }) do
                local s = assert(registry.get(sid), sid)
                test.eq(s.meta.type, "kickside.settings:definition")
                test.is_nil(s.data.read_access, sid .. " must NOT set read_access: admin")
                test.is_true(type(s.data.validate_func) == "string" and s.data.validate_func ~= "")
            end

            -- Connection binding & live create_policy.validate_private_context
            local binding = assert(registry.get("kickside.grafana.connection:connection"))
            test.eq(binding.meta.provider, "grafana")
            test.eq(binding.meta.group, "Observability")
            test.eq(binding.meta.icon, "tabler:chart-line")
            test.eq(binding.meta.read_access, "admin")
            test.eq(#binding.meta.secret_fields, 2)
            local sec_fields: { [string]: boolean } = {}
            for _, sf in ipairs(binding.meta.secret_fields) do
                sec_fields[sf.path[1]] = true
            end
            test.is_true(sec_fields.service_account_token)
            test.is_true(sec_fields.webhook_secret)

            test.eq(#binding.data.contracts, 4)
            for _, cdef in ipairs(binding.data.contracts) do
                test.eq(#cdef.context_required, 1)
                test.eq(cdef.context_required[1], "component_id")
            end

            test.is_nil(create_policy.validate_private_context(binding, {
                base_url = BASE_URL,
                service_account_token = FAKE_TOKEN,
                org_id = "1",
                access_mode = "read_only",
                allowed_datasource_uids = "prom-1,prom-2",
                allowed_folder_uids = "sre",
                max_query_range_seconds = "86400",
                max_silence_duration_seconds = "86400",
                webhook_secret = "wh_secret_123",
                timeout_seconds = "15",
            }))
            test.is_nil(create_policy.validate_private_context(binding, {
                base_url = BASE_URL,
                service_account_token = FAKE_TOKEN,
            }))
            test.not_nil(create_policy.validate_private_context(binding, {}))
            test.not_nil(create_policy.validate_private_context(binding, {
                base_url = BASE_URL,
                service_account_token = FAKE_TOKEN,
                access_mode = "superadmin",
            }))
            test.not_nil(create_policy.validate_private_context(binding, {
                base_url = BASE_URL,
                service_account_token = FAKE_TOKEN,
                undeclared_field = "nope",
            }))

            -- 8 read tools + 3 approval-gated write tools
            local read_tools = {
                "kickside.grafana.traits:grafana_list_dashboards",
                "kickside.grafana.traits:grafana_get_dashboard",
                "kickside.grafana.traits:grafana_list_datasources",
                "kickside.grafana.traits:grafana_query_prometheus",
                "kickside.grafana.traits:grafana_list_alerts",
                "kickside.grafana.traits:grafana_list_alert_rules",
                "kickside.grafana.traits:grafana_list_annotations",
                "kickside.grafana.traits:grafana_list_silences",
            }
            for _, tid in ipairs(read_tools) do
                local e = assert(registry.get(tid), tid)
                test.eq(e.meta.type, "tool")
                test.is_true(e.meta.public)
                test.eq(#e.meta.mcp.required_scopes, 1)
                test.eq(e.meta.mcp.required_scopes[1], "state.read")
                local schema = assert(json.decode(e.meta.input_schema))
                test.is_false(schema.additionalProperties)
            end

            local write_tools = {
                "kickside.grafana.traits:grafana_create_annotation",
                "kickside.grafana.traits:grafana_create_silence",
                "kickside.grafana.traits:grafana_expire_silence",
            }
            for _, tid in ipairs(write_tools) do
                local e = assert(registry.get(tid), tid)
                test.eq(e.meta.type, "tool")
                test.is_true(e.meta.public)
                test.is_true(e.meta.approval.required)
                test.is_true(e.meta.approval.approve_all)
                test.eq(#e.meta.mcp.required_scopes, 2)
                test.eq(e.meta.mcp.required_scopes[1], "state.read")
                test.eq(e.meta.mcp.required_scopes[2], "state.write")
                local schema = assert(json.decode(e.meta.input_schema))
                test.is_false(schema.additionalProperties)
                test.not_nil(schema.properties.confirm)
            end

            -- 3 traits + 3 MCP presets
            test.eq(#assert(registry.get("kickside.grafana.traits:grafana_reader")).data.tools, 8)
            test.eq(#assert(registry.get("kickside.grafana.traits:grafana_responder")).data.tools, 10)
            test.eq(#assert(registry.get("kickside.grafana.traits:grafana_operator")).data.tools, 11)
            test.eq(#assert(registry.get("kickside.grafana.traits:preset.reader")).meta.tool_ids, 8)
            test.eq(#assert(registry.get("kickside.grafana.traits:preset.responder")).meta.tool_ids, 10)
            test.eq(#assert(registry.get("kickside.grafana.traits:preset.operator")).meta.tool_ids, 11)

            -- 3 embedded docs under connectors/grafana/, ZERO GFM pipe tables
            for _, doc_id in ipairs({
                "kickside.grafana.docs:pages.setup",
                "kickside.grafana.docs:pages.safety_model",
                "kickside.grafana.docs:pages.observability_sync_and_webhooks",
            }) do
                local doc = assert(registry.get(doc_id), doc_id)
                test.eq(doc.meta.type, "wippy.documentation.page")
                test.is_true(tostring(doc.data.path):sub(1, 19) == "connectors/grafana/")
                local content = tostring(doc.data.content or "")
                test.is_true(#content > 300)
                test.is_true(content:find("\n|", 1, true) == nil, doc_id .. " must not contain markdown pipe tables")
                test.is_true(content:find("| ---", 1, true) == nil, doc_id .. " must not contain markdown pipe tables")
            end
        end)

        test.it("enforces exact-ID policies, zero tool shadowing, zero private_ip grant, pure lifecycle/normalizer, and exclusive settings_admin_read on verify_webhook_request", function()
            for _, pol_id in ipairs({
                "kickside.grafana.security:module_access",
                "kickside.grafana.security:module_runtime",
                "kickside.grafana.security:reader_tools",
                "kickside.grafana.security:responder_tools",
                "kickside.grafana.security:operator_tools",
                "kickside.grafana.security:secret_context_dispatch",
                "kickside.grafana.security:secret_context_read",
                "kickside.grafana.security:component_capacity_read",
                "kickside.grafana.security:settings_read",
                "kickside.grafana.security:settings_admin_read",
            }) do
                local pol = assert(registry.get(pol_id), pol_id)
                local resources = pol.data.policy.resources
                test.is_true(#resources > 0)
                for _, r in ipairs(resources) do
                    test.is_true(tostring(r):find("*", 1, true) == nil, "wildcard disallowed in " .. pol_id .. ": " .. tostring(r))
                end
            end

            local actor = security.new_actor(uuid.v7(), {})
            local mod_access = assert(security.policy("kickside.grafana.security:module_access"))
            local mod_runtime = assert(security.policy("kickside.grafana.security:module_runtime"))
            local deny_priv = assert(security.policy("kickside.grafana.security:deny_private_http"))
            local deny_plain = assert(security.policy("kickside.grafana.security:deny_plain_http"))
            local deny_meta = assert(security.policy("kickside.grafana.security:deny_metadata_http"))

            -- Zero tool shadowing
            test.eq(mod_access:evaluate(actor, "funcs.call", "kickside.grafana.traits:grafana_list_dashboards"), "undefined")
            test.eq(mod_runtime:evaluate(actor, "funcs.call", "kickside.grafana.traits:grafana_expire_silence"), "undefined")

            -- module_access exposes non-secret settings ONLY, never secret setting_webhook_secret
            test.eq(mod_access:evaluate(actor, "registry.get", "kickside.grafana.settings:setting_access_mode"), "allow")
            test.eq(mod_access:evaluate(actor, "registry.get", "kickside.grafana.settings:setting_webhook_secret"), "undefined")

            -- Private IP, insecure TLS, plain HTTP, and IMDS explicitly denied
            test.eq(deny_priv:evaluate(actor, "http_client.private_ip", "10.0.0.1"), "deny")
            test.eq(deny_priv:evaluate(actor, "http_client.insecure_tls", "https://ops.example.com"), "deny")
            test.eq(deny_plain:evaluate(actor, "http_client.request", "http://ops.example.com/api/org"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://169.254.169.254/latest/meta-data"), "deny")

            -- Pure lifecycle & webhook_normalize: zero policies, zero service import
            for _, pure_id in ipairs({
                "kickside.grafana.connection:get_status",
                "kickside.grafana.connection:delete",
                "kickside.grafana.connection:normalize_webhook_event",
            }) do
                local fn = assert(registry.get(pure_id), pure_id)
                local pols = fn.data and fn.data.security and fn.data.security.policies or {}
                test.eq(#pols, 0, pure_id .. " must have zero policies")
                local imports = fn.data and fn.data.imports or {}
                test.is_nil(imports.service, pure_id .. " must not import service")
            end

            -- Verify settings_read omits unnecessary 'security' resource and 'contract.security' action
            local sr = assert(registry.get("kickside.grafana.security:settings_read"))
            for _, r in ipairs(sr.data.policy.resources) do
                test.is_true(r ~= "security", "settings_read must not include unnecessary 'security' resource")
            end
            for _, act in ipairs(sr.data.policy.actions) do
                test.is_true(act ~= "contract.security", "settings_read must not include unnecessary 'contract.security' action")
            end

            -- Verify secret_context_dispatch has zero cross-products (strictly funcs.call on read_runtime_context)
            local scd = assert(registry.get("kickside.grafana.security:secret_context_dispatch"))
            test.eq(scd.data.policy.actions, "funcs.call")
            test.eq(#scd.data.policy.resources, 1)
            test.eq(scd.data.policy.resources[1], "kickside.component.system:read_runtime_context")

            -- verify_webhook_request: ONLY secret + settings policies, ZERO HTTP policies, ZERO service import
            local wh_fn = assert(registry.get("kickside.grafana.connection:verify_webhook_request"))
            local wh_pols = wh_fn.data and wh_fn.data.security and wh_fn.data.security.policies or {}
            test.eq(#wh_pols, 4)
            test.is_true(has_policy(wh_pols, "kickside.grafana.security:secret_context_dispatch"))
            test.is_true(has_policy(wh_pols, "kickside.grafana.security:secret_context_read"))
            test.is_true(has_policy(wh_pols, "kickside.grafana.security:settings_read"))
            test.is_true(has_policy(wh_pols, "kickside.grafana.security:settings_admin_read"))
            test.is_false(has_policy(wh_pols, "kickside.grafana.security:component_capacity_read"))
            for _, p in ipairs(wh_pols) do
                test.is_true(tostring(p):find("http", 1, true) == nil, "verify_webhook_request must have zero HTTP policies")
            end
            test.is_nil((wh_fn.data and wh_fn.data.imports or {}).service)

            -- ALL non-webhook HTTP entrypoints MUST NOT attach settings_admin_read and MUST attach deny_private_http
            local non_wh_fns = {
                "kickside.grafana.connection:test_connection",
                "kickside.grafana.connection:discover_resources",
                "kickside.grafana.connection:list_dashboards",
                "kickside.grafana.connection:get_dashboard",
                "kickside.grafana.connection:list_datasources",
                "kickside.grafana.connection:query_prometheus",
                "kickside.grafana.connection:list_alerts",
                "kickside.grafana.connection:list_alert_rules",
                "kickside.grafana.connection:list_annotations",
                "kickside.grafana.connection:list_silences",
                "kickside.grafana.connection:create_annotation",
                "kickside.grafana.connection:create_silence",
                "kickside.grafana.connection:expire_silence",
                "kickside.grafana.traits:grafana_list_dashboards",
                "kickside.grafana.traits:grafana_get_dashboard",
                "kickside.grafana.traits:grafana_list_datasources",
                "kickside.grafana.traits:grafana_query_prometheus",
                "kickside.grafana.traits:grafana_list_alerts",
                "kickside.grafana.traits:grafana_list_alert_rules",
                "kickside.grafana.traits:grafana_list_annotations",
                "kickside.grafana.traits:grafana_list_silences",
                "kickside.grafana.traits:grafana_create_annotation",
                "kickside.grafana.traits:grafana_create_silence",
                "kickside.grafana.traits:grafana_expire_silence",
                "kickside.grafana.source:pull_dashboards",
                "kickside.grafana.source:pull_dashboards_keys",
                "kickside.grafana.source:pull_alerts",
                "kickside.grafana.source:pull_alerts_keys",
                "kickside.grafana.source:pull_annotations",
                "kickside.grafana.source:pull_annotations_keys",
                "kickside.grafana.sink:write_annotation",
            }
            for _, fn_id in ipairs(non_wh_fns) do
                local fn = assert(registry.get(fn_id), fn_id)
                local pols = fn.data and fn.data.security and fn.data.security.policies or {}
                test.is_false(has_policy(pols, "kickside.grafana.security:settings_admin_read"), fn_id .. " MUST NOT attach settings_admin_read")
                test.is_true(has_policy(pols, "kickside.grafana.security:component_capacity_read"), fn_id)
                test.is_true(has_policy(pols, "kickside.grafana.security:settings_read"), fn_id)
                test.is_true(has_policy(pols, "kickside.grafana.security:deny_private_http"), fn_id)
                test.is_true(has_policy(pols, "kickside.grafana.security:deny_plain_http"), fn_id)
                test.is_true(has_policy(pols, "kickside.grafana.security:deny_metadata_http"), fn_id)
            end
        end)

        test.it("validates workspace settings, hides admin webhook_secret under narrow settings_read, enforces tighten-only precedence, and fails closed on errors", function()
            local settings_def = assert(contract.get("kickside.settings:settings"))
            local settings_inst = assert(settings_def:with_actor(security.actor()):with_scope(security.scope()):open())

            -- Invalid settings rejected by validate_func
            test.is_false(settings_inst:set({ namespace = "kickside.grafana.settings", key = "access_mode", value = "root" }).success)
            test.is_false(settings_inst:set({ namespace = "kickside.grafana.settings", key = "allowed_datasource_uids", value = "bad uid!" }).success)
            test.is_false(settings_inst:set({ namespace = "kickside.grafana.settings", key = "max_query_range_seconds", value = "10" }).success)
            test.is_false(settings_inst:set({ namespace = "kickside.grafana.settings", key = "max_silence_duration_seconds", value = "9999999" }).success)
            test.is_false(settings_inst:set({ namespace = "kickside.grafana.settings", key = "timeout_seconds", value = "2" }).success)

            -- Seed admin-only webhook_secret and prove narrow settings_read hides it!
            test.is_true(settings_inst:set({ namespace = "kickside.grafana.settings", key = "webhook_secret", value = "ws_admin_secret_0001" }).success)
            local empty_scope = assert(security.new_scope({}))
            local probe_res, probe_err = funcs.new()
                :with_actor(security.actor())
                :with_scope(empty_scope)
                :call("app:narrow_settings_probe")
            test.is_nil(probe_err, tostring(probe_err))
            test.eq(probe_res.access_mode, "read_only")
            test.eq(probe_res.max_query_range_seconds, 86400)
            test.eq(probe_res.max_silence_duration_seconds, 86400)
            test.is_false(probe_res.webhook_secret_visible, "settings_read must NOT expose read_access:admin webhook_secret")

            -- Tighten-only precedence across workspace & connection private_context
            local svc = assert(component.get_service())
            local cid = uuid.v4()
            test.is_true(svc:register({
                component_id = cid,
                impl_id = "kickside.grafana.connection:connection",
                meta = { class = "connection", provider = "grafana", title = "Tighten Grafana" },
                private_context = {
                    base_url = BASE_URL,
                    service_account_token = FAKE_TOKEN,
                    access_mode = "read_write",
                    allowed_datasource_uids = "ds-a,ds-b",
                    allowed_folder_uids = "fl-a,fl-b",
                    max_query_range_seconds = "7200",
                    max_silence_duration_seconds = "14400",
                },
            }).success)

            -- Workspace read_only overrides connection read_write
            test.is_true(settings_inst:set({ namespace = "kickside.grafana.settings", key = "access_mode", value = "read_only" }).success)
            local l1, e1 = config.load_connection(cid, false)
            test.is_nil(e1)
            test.eq(l1.access_mode, "read_only")
            local _, w1_err = config.load_connection(cid, true)
            test.not_nil(w1_err)
            test.is_true(errors.is(w1_err, errors.PERMISSION_DENIED))

            -- Workspace read_write + tighter allowlists & caps
            test.is_true(settings_inst:set({ namespace = "kickside.grafana.settings", key = "access_mode", value = "read_write" }).success)
            test.is_true(settings_inst:set({ namespace = "kickside.grafana.settings", key = "allowed_datasource_uids", value = "ds-b,ds-c" }).success)
            test.is_true(settings_inst:set({ namespace = "kickside.grafana.settings", key = "max_query_range_seconds", value = "3600" }).success)
            test.is_true(settings_inst:set({ namespace = "kickside.grafana.settings", key = "max_silence_duration_seconds", value = "1800" }).success)

            local l2, e2 = config.load_connection(cid, true)
            test.is_nil(e2)
            test.eq(l2.access_mode, "read_write")
            test.eq(#l2.allowed_datasource_uids, 1)
            test.eq(l2.allowed_datasource_uids[1], "ds-b")
            test.eq(l2.max_query_range_seconds, 3600)
            test.eq(l2.max_silence_duration_seconds, 1800)

            -- Fail-closed get_runtime_context on transient vs non-transient errors
            local orig_cmp = config._component
            config._component = {
                ACCESS = orig_cmp.ACCESS,
                get_runtime_context = function()
                    return nil, errors.new({ kind = errors.TIMEOUT, message = "db slow" })
                end,
            }
            local _, tr_err = config.load_connection(cid, false)
            test.not_nil(tr_err)
            test.is_true(errors.is(tr_err, errors.UNAVAILABLE))
            test.is_true((tr_err :: any):retryable() == true)

            config._component = {
                ACCESS = orig_cmp.ACCESS,
                get_runtime_context = function()
                    return nil, errors.new({ kind = errors.INVALID, message = "weird non-transient" })
                end,
            }
            local _, nt_err = config.load_connection(cid, false)
            config._component = orig_cmp
            test.not_nil(nt_err)
            test.is_true(errors.is(nt_err, errors.NOT_FOUND))

            -- Cleanup settings
            for _, k in ipairs({ "access_mode", "allowed_datasource_uids", "max_query_range_seconds", "max_silence_duration_seconds", "webhook_secret" }) do
                settings_inst:unset({ namespace = "kickside.grafana.settings", key = k })
            end
        end)

        test.it("CRITICAL TRUST BOUNDARY: completely ignores public_meta injection, enforces tool RBAC ladder, cross-user NOT_FOUND isolation, and live contracts", function()
            local cid = uuid.v4()
            local real_wh = "real_priv_wh_secret_77"
            local svc = assert(component.get_service())
            test.is_true(svc:register({
                component_id = cid,
                impl_id = "kickside.grafana.connection:connection",
                meta = { class = "connection", provider = "grafana", title = "Guarded Grafana" },
                private_context = {
                    base_url = BASE_URL,
                    service_account_token = FAKE_TOKEN,
                    access_mode = "read_only",
                    allowed_datasource_uids = "prom-safe",
                    max_query_range_seconds = "1800",
                    webhook_secret = real_wh,
                },
            }).success)

            -- Malicious public_meta injection attempt
            local ok_meta, m_err = component.set_meta(cid, {
                base_url = "https://evil.attacker.example.com",
                access_mode = "read_write",
                allowed_datasource_uids = "prom-evil",
                max_query_range_seconds = "2592000",
                webhook_secret = "attacker_forged_wh_secret",
            })
            test.is_nil(m_err)
            test.is_true(ok_meta)

            local loaded, l_err = config.load_connection(cid, false)
            test.is_nil(l_err)
            test.eq(loaded.base_url, BASE_URL)
            test.eq(loaded.access_mode, "read_only")
            test.eq(loaded.allowed_datasource_uids[1], "prom-safe")
            test.eq(loaded.max_query_range_seconds, 1800)
            test.is_nil((loaded :: any).webhook_secret)

            -- Live client contract: verify_webhook_request rejects forged public_meta key, accepts real private key
            local client_def = assert(contract.get("kickside.grafana:client"))
            local client_inst = assert(client_def:open("kickside.grafana.connection:connection", { component_id = cid }))
            local wh_body = '{"status":"firing","receiver":"ops","alerts":[{"status":"firing","fingerprint":"fp9"}]}'
            local bad_sig = assert(hash.hmac_sha256(wh_body, "attacker_forged_wh_secret"))
            local good_sig = assert(hash.hmac_sha256(wh_body, real_wh))

            local v_bad, e_bad = client_inst:verify_webhook_request({ payload = wh_body, signature = bad_sig })
            test.is_nil(e_bad)
            test.is_false(v_bad.valid)

            local v_good, e_good = client_inst:verify_webhook_request({ payload = wh_body, signature = good_sig })
            test.is_nil(e_good)
            test.is_true(v_good.valid)

            local n_res, n_err = client_inst:normalize_webhook_event({ payload = wh_body })
            test.is_nil(n_err)
            test.is_true(n_res.success)
            test.eq(n_res.event.status, "firing")
            test.eq(n_res.event.firing_count, 1)

            -- Live narrow-scope tool RBAC ladder: reader -> responder -> operator
            local reader_exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(assert(security.new_scope({ assert(security.policy("kickside.grafana.security:reader_tools")) })))
            local r_ok, r_ok_err = reader_exec:call("app:narrow_caller", {
                target = "kickside.grafana.traits:grafana_list_dashboards",
                payload = { connection_id = "" },
            })
            test.is_nil(r_ok_err)
            test.is_false(r_ok.success)

            local _, r_deny = reader_exec:call("app:narrow_caller", {
                target = "kickside.grafana.traits:grafana_create_annotation",
                payload = { connection_id = cid, text = "x", confirm = true },
            })
            test.not_nil(r_deny)
            test.is_true(errors.is(r_deny, errors.PERMISSION_DENIED))

            local resp_exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(assert(security.new_scope({ assert(security.policy("kickside.grafana.security:responder_tools")) })))
            local sp_ok, sp_ok_err = resp_exec:call("app:narrow_caller", {
                target = "kickside.grafana.traits:grafana_create_silence",
                payload = { connection_id = "" },
            })
            test.is_nil(sp_ok_err)
            test.is_false(sp_ok.success)

            local _, sp_deny = resp_exec:call("app:narrow_caller", {
                target = "kickside.grafana.traits:grafana_expire_silence",
                payload = { connection_id = cid, silence_id = "sil-1", confirm = true },
            })
            test.not_nil(sp_deny)
            test.is_true(errors.is(sp_deny, errors.PERMISSION_DENIED))

            local op_exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(assert(security.new_scope({ assert(security.policy("kickside.grafana.security:operator_tools")) })))
            local op_ok, op_ok_err = op_exec:call("app:narrow_caller", {
                target = "kickside.grafana.traits:grafana_expire_silence",
                payload = { connection_id = "" },
            })
            test.is_nil(op_ok_err)
            test.is_false(op_ok.success)

            -- Cross-user isolation: stranger receives NOT_FOUND
            local user_scope = assert(security.new_scope({ assert(security.policy("app:user")) }))
            local _, stranger_err = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(user_scope)
                :call("kickside.grafana.traits:grafana_list_dashboards", { connection_id = cid })
            test.not_nil(stranger_err)
            test.is_true(errors.is(stranger_err, errors.NOT_FOUND))

            -- Bound connection_id mismatch refused
            local bm_res, bm_err = funcs.new()
                :with_actor(security.actor())
                :with_scope(user_scope)
                :with_context({ connection_id = "conn-a" })
                :call("kickside.grafana.traits:grafana_list_dashboards", { connection_id = "conn-b" })
            test.is_nil(bm_err)
            test.is_false(bm_res.success)
            test.is_true(tostring(bm_res.error):find("does not match", 1, true) ~= nil)

            -- Live pullable & writable contract dispatch (0 HTTP)
            local pull_def = assert(contract.get("kickside.data:pullable"))
            local ann_src = assert(pull_def:with_context({ component_id = cid }):open("kickside.grafana.source:annotations_source"))
            local pr, pe = ann_src:pull({ cursor = nil, config = { backfill_since = "not-a-timestamp" } })
            test.is_nil(pe)
            test.is_false(pr.success)
            test.eq(pr.error.code, "invalid_config")

            local write_def = assert(contract.get("kickside.data:writable"))
            local sink_inst = assert(write_def:open("kickside.grafana.sink:grafana_annotation_sink"))
            local wr, we = sink_inst:write({
                origin = "auto_live",
                identity_key = "ik1",
                idempotency_key = "idemp1",
                config = { connection_id = cid },
                input = { text = "Blocked on read_only" },
            })
            test.is_nil(we)
            test.is_false(wr.success)
            test.eq(wr.error.code, "permission_denied")
            test.is_false(wr.error.retriable)
            test.eq(wr.error.scope, "connection")
        end)

        test.it("verifies live zero-wildcard narrow-scope capacity_http.wrap pass-through and 429 floor short-circuit", function()
            local cap_conn_id = uuid.v4()
            local svc = assert(component.get_service())
            local reg = svc:register({
                component_id = cap_conn_id,
                impl_id = "kickside.grafana.connection:connection",
                meta = { class = "connection", provider = "grafana", title = "Capacity Probe Grafana" },
                private_context = {
                    base_url = BASE_URL,
                    service_account_token = FAKE_TOKEN,
                    access_mode = "read_only",
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            -- Zero-wildcard narrow scope: ONLY component_capacity_read + app:db_only (NO app:user!)
            local narrow_scope = assert(security.new_scope({
                assert(security.policy("kickside.grafana.security:component_capacity_read")),
                assert(security.policy("app:db_only")),
            }))
            local probe_exec = funcs.new()
                :with_actor(security.actor())
                :with_scope(narrow_scope)

            -- 1. Pass-through succeeds under zero-wildcard narrow scope
            local wres, werr = probe_exec:call("app:narrow_capacity_probe", { component_id = cap_conn_id })
            test.is_nil(werr, "narrow capacity_http.wrap err: " .. tostring(werr))
            test.is_true(wres and wres.success, "narrow capacity_http.wrap failed: " .. tostring(wres and wres.error))
            test.eq(wres.echoed, cap_conn_id)

            -- 2. 429 records retry floor under narrow scope
            local r429, e429 = probe_exec:call("app:narrow_capacity_probe", {
                component_id = cap_conn_id,
                simulate_429 = true,
                retry_after_ms = 5000,
            })
            test.is_nil(e429, "narrow 429 record err: " .. tostring(e429))
            test.is_false(r429 and r429.success)
            test.eq(r429.status_code, 429)

            -- 3. Immediate follow-up short-circuits with capacity-scoped RATE_LIMITED
            local r_wait, e_wait = probe_exec:call("app:narrow_capacity_probe", { component_id = cap_conn_id })
            test.is_nil(r_wait)
            test.is_true(errors.is(e_wait, errors.RATE_LIMITED), "subsequent narrow-scope call MUST fail with capacity RATE_LIMITED")
            local wdet = e_wait and (e_wait :: any):details()
            test.eq(type(wdet) == "table" and wdet.scope or nil, "capacity")
            test.eq(type(wdet) == "table" and wdet.code or nil, "connection_capacity_wait")
        end)

        test.it("verifies live zero-wildcard narrow-scope verify_webhook_request workspace fallback with and without settings_admin_read", function()
            local settings_def = assert(contract.get("kickside.settings:settings"))
            local settings_inst = assert(settings_def:with_actor(security.actor()):with_scope(security.scope()):open())
            local ws_secret = "ws_fallback_narrow_secret_9001"
            test.is_true(settings_inst:set({ namespace = "kickside.grafana.settings", key = "webhook_secret", value = ws_secret }).success)

            -- Connection with NO per-connection webhook_secret (must fall back to admin-only workspace setting)
            local conn_id = uuid.v4()
            local svc = assert(component.get_service())
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.grafana.connection:connection",
                meta = { class = "connection", provider = "grafana", title = "WS Fallback Webhook Grafana" },
                private_context = {
                    base_url = BASE_URL,
                    service_account_token = FAKE_TOKEN,
                    access_mode = "read_only",
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            local payload = '{"status":"firing","receiver":"ops","alerts":[{"status":"firing","fingerprint":"fp-ws"}]}'
            local sig = assert(hash.hmac_sha256(payload, ws_secret))

            local ok, run_err = pcall(function()
                -- 1. Live zero-wildcard invocation of production kickside.grafana.connection:verify_webhook_request
                --    (caller scope has ONLY module_runtime + app:db_only, ZERO app:user wildcard;
                --    verify_webhook_request's own 4 policies including settings_admin_read enable fallback).
                local narrow_wh_scope = assert(security.new_scope({
                    assert(security.policy("kickside.grafana.security:module_runtime")),
                    assert(security.policy("app:db_only")),
                }))
                local vres, verr = funcs.new()
                    :with_actor(security.actor())
                    :with_scope(narrow_wh_scope)
                    :with_context({ component_id = conn_id })
                    :call("kickside.grafana.connection:verify_webhook_request", {
                        payload = payload,
                        signature = sig,
                    })
                test.is_nil(verr, "narrow verify_webhook_request workspace fallback failed: " .. tostring(verr))
                test.is_true(vres and vres.success)
                test.is_true(vres and vres.valid)
                test.eq(vres.method, "hmac_sha256")

                -- 2. Exact same zero-wildcard caller scope WITHOUT settings_admin_read:
                --    runtime_context read succeeds, but admin workspace webhook_secret is hidden -> fails closed with INVALID!
                local nres, nerr = funcs.new()
                    :with_actor(security.actor())
                    :with_scope(narrow_wh_scope)
                    :call("app:narrow_webhook_no_admin_probe", {
                        connection_id = conn_id,
                        payload = payload,
                        signature = sig,
                    })
                test.is_nil(nres)
                test.not_nil(nerr, "without settings_admin_read, workspace webhook_secret fallback must fail")
                test.is_true(errors.is(nerr, errors.INVALID), "expected INVALID when webhook_secret hidden, got: " .. tostring(nerr))
            end)
            settings_inst:unset({ namespace = "kickside.grafana.settings", key = "webhook_secret" })
            test.is_true(ok, tostring(run_err))
        end)
    end)
end

return { run = test.run_cases(define_tests) }
