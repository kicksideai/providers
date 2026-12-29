-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive verification of:
--   * OAuth provider, manual connection metadata, secret_fields, 4 contracts
--   * Pure lifecycle.lua (zero secret/HTTP policies) & secret-isolated webhook
--   * Exact-ID policies (zero wildcards, zero tool shadowing, egress regex)
--   * Real kickside.settings:settings validation & persistence + fail-closed UNAVAILABLE
--   * Live narrow-scope settings_read & component_oauth_read policy execution
--   * Negative public_meta injection test (public_meta NEVER trusted)
--   * Live contract.get dispatch for client, pullable, and writable contracts
--   * Negative auth & cross-user NOT_FOUND isolation

local test = require("test")
local base64 = require("base64")
local contract = require("contract")
local funcs = require("funcs")
local hash = require("hash")
local json = require("json")
local registry = require("registry")
local security = require("security")
local sql = require("sql")
local uuid = require("uuid")
local component = require("component")
local config = require("config")

local TENANT_A = "11111111-1111-4111-8111-111111111111"
local TENANT_ATTACKER = "99999999-9999-4999-8999-999999999999"

local function define_tests()
    test.describe("xero auth, settings, trust boundary, narrow policies, and live contracts", function()
        test.it("declares OAuth2 provider, 7 validated admin settings, manual connection, 14 tools, 3 traits, 3 presets, and 3 pipe-table-free docs", function()
            -- OAuth provider check
            local oauth_prov = assert(registry.get("kickside.xero.oauth:provider"))
            test.eq(oauth_prov.meta.oauth_provider, "xero")
            test.eq(oauth_prov.meta.group, "Finance")
            test.eq(oauth_prov.meta.component.icon, "tabler:receipt-tax")
            test.eq(oauth_prov.data.component_contract_id, "kickside.oauth:oauth_connection")
            local cc = oauth_prov.data.connector_contract
            test.eq(cc.implementation_id, "kickside.oauth:base_connector")
            test.eq(cc.context_values.oauth_authorization_endpoint, "https://login.xero.com/identity/connect/authorize")
            test.eq(cc.context_values.oauth_token_endpoint, "https://identity.xero.com/connect/token")
            test.eq(cc.context_values.oauth_token_auth_method, "client_secret_basic")
            test.eq(cc.context_values.oauth_token_body_encoding, "form")
            test.is_true(cc.context_values.oauth_use_pkce)
            test.eq(#oauth_prov.data.default_scopes, 8)
            test.eq(#oauth_prov.data.available_scopes, 12)
            local scope_set: { [string]: boolean } = {}
            for _, sc in ipairs(oauth_prov.data.default_scopes) do
                scope_set[tostring(sc)] = true
            end
            test.is_true(scope_set["offline_access"])
            test.is_true(scope_set["accounting.invoices"])
            test.is_true(scope_set["accounting.payments"])
            test.is_true(scope_set["accounting.contacts"])
            test.is_true(scope_set["accounting.settings.read"])
            test.is_nil(scope_set["accounting.settings"])
            test.is_true(scope_set["accounting.reports.profitandloss.read"])
            test.is_true(scope_set["accounting.reports.balancesheet.read"])
            test.is_true(scope_set["accounting.reports.trialbalance.read"])
            test.is_nil(scope_set["accounting.transactions"])
            test.is_nil(scope_set["accounting.reports.read"])

            local secret_env = assert(registry.get("kickside.xero.oauth:client_secret"))
            test.is_true(secret_env.meta.private)

            -- Secret settings declare read_access: admin; non-secret policy settings do NOT (writes are still admin-only).
            local secret_settings = {
                "kickside.xero.oauth:setting_client_id",
                "kickside.xero.oauth:setting_client_secret",
                "kickside.xero.oauth:setting_webhook_key",
            }
            for _, sid in ipairs(secret_settings) do
                local s = assert(registry.get(sid), sid)
                test.eq(s.meta.type, "kickside.settings:definition")
                test.eq(s.data.read_access, "admin", sid .. " must have read_access: admin")
                test.is_true(type(s.data.validate_func) == "string" and s.data.validate_func ~= "", sid .. " must declare validate_func")
            end

            local non_secret_settings = {
                "kickside.xero.oauth:setting_access_mode",
                "kickside.xero.oauth:setting_max_invoice_amount",
                "kickside.xero.oauth:setting_timeout_seconds",
                "kickside.xero.oauth:setting_default_tenant_id",
            }
            for _, sid in ipairs(non_secret_settings) do
                local s = assert(registry.get(sid), sid)
                test.eq(s.meta.type, "kickside.settings:definition")
                test.is_nil(s.data.read_access, sid .. " must NOT set read_access: admin")
                test.is_true(type(s.data.validate_func) == "string" and s.data.validate_func ~= "", sid .. " must declare validate_func")
            end

            -- Manual connection metadata & 4 contracts with context_required: [component_id]
            local conn_binding = assert(registry.get("kickside.xero.connection:connection"))
            test.eq(conn_binding.meta.provider, "xero")
            test.eq(conn_binding.meta.group, "Finance")
            test.eq(conn_binding.meta.icon, "tabler:receipt-tax")
            test.eq(conn_binding.meta.read_access, "admin")
            test.eq(#conn_binding.meta.secret_fields, 2)
            test.eq(#conn_binding.data.contracts, 4)
            for _, cdef in ipairs(conn_binding.data.contracts) do
                test.eq(#cdef.context_required, 1)
                test.eq(cdef.context_required[1], "component_id")
            end

            -- Pure lifecycle functions have zero security policies and zero service import
            for _, lfn in ipairs({ "kickside.xero.connection:get_status", "kickside.xero.connection:delete" }) do
                local e = assert(registry.get(lfn), lfn)
                local pols = e.data and e.data.security and e.data.security.policies or {}
                test.eq(#pols, 0, lfn .. " must attach zero policies")
                local imports = e.data and e.data.imports or {}
                test.is_nil(imports.service, lfn .. " must not import service")
            end

            -- Secret-isolated verify_webhook_signature attaches secret/settings policies ONLY and zero HTTP egress policies
            local wh_fn = assert(registry.get("kickside.xero.connection:verify_webhook_signature"))
            local wh_pols = wh_fn.data and wh_fn.data.security and wh_fn.data.security.policies or {}
            test.eq(#wh_pols, 4)
            for _, p in ipairs(wh_pols) do
                test.is_true(tostring(p):find("http", 1, true) == nil, "verify_webhook_signature must have zero HTTP policies, got " .. tostring(p))
            end

            -- 9 read tools + 5 approval-gated write tools
            local read_tools = {
                "kickside.xero.traits:xero_get_organisation",
                "kickside.xero.traits:xero_list_tenants",
                "kickside.xero.traits:xero_list_accounts",
                "kickside.xero.traits:xero_list_contacts",
                "kickside.xero.traits:xero_get_contact",
                "kickside.xero.traits:xero_list_invoices",
                "kickside.xero.traits:xero_get_invoice",
                "kickside.xero.traits:xero_list_payments",
                "kickside.xero.traits:xero_get_report",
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
                "kickside.xero.traits:xero_create_contact",
                "kickside.xero.traits:xero_update_contact",
                "kickside.xero.traits:xero_create_invoice",
                "kickside.xero.traits:xero_update_invoice_status",
                "kickside.xero.traits:xero_record_payment",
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

            -- 3 traits + 3 presets
            test.eq(#assert(registry.get("kickside.xero.traits:xero_reader")).data.tools, 9)
            test.eq(#assert(registry.get("kickside.xero.traits:xero_bookkeeper")).data.tools, 12)
            test.eq(#assert(registry.get("kickside.xero.traits:xero_operator")).data.tools, 14)
            test.eq(#assert(registry.get("kickside.xero.traits:preset.reader")).meta.tool_ids, 9)
            test.eq(#assert(registry.get("kickside.xero.traits:preset.bookkeeper")).meta.tool_ids, 12)
            test.eq(#assert(registry.get("kickside.xero.traits:preset.operator")).meta.tool_ids, 14)

            -- 3 embedded docs, zero pipe tables
            for _, doc_id in ipairs({
                "kickside.xero.docs:pages.setup",
                "kickside.xero.docs:pages.safety_model",
                "kickside.xero.docs:pages.accounting_sync_and_webhooks",
            }) do
                local doc = assert(registry.get(doc_id), doc_id)
                test.eq(doc.meta.type, "wippy.documentation.page")
                local content = tostring(doc.data.content or "")
                test.is_true(#content > 200)
                test.is_true(content:find("\n|", 1, true) == nil, doc_id .. " must not contain markdown pipe tables")
            end
        end)

        test.it("enforces exact-ID policies (zero wildcards), zero tool shadowing, and pinned provider_http_egress_policy", function()
            for _, pol_id in ipairs({
                "kickside.xero.security:module_access",
                "kickside.xero.security:module_runtime",
                "kickside.xero.security:reader_tools",
                "kickside.xero.security:bookkeeper_tools",
                "kickside.xero.security:operator_tools",
                "kickside.xero.security:secret_context_dispatch",
                "kickside.xero.security:secret_context_read",
                "kickside.xero.security:settings_read",
                "kickside.xero.security:settings_admin_read",
                "kickside.xero.security:component_oauth_read",
            }) do
                local pol = assert(registry.get(pol_id), pol_id)
                local res_list = pol.data.policy.resources
                if type(res_list) == "table" then
                    test.is_true(#res_list > 0)
                    for _, r in ipairs(res_list) do
                        test.is_true(tostring(r):find("*", 1, true) == nil, "wildcard disallowed in " .. pol_id .. ": " .. tostring(r))
                    end
                else
                    test.is_true(tostring(res_list):find("*", 1, true) == nil, "wildcard disallowed in " .. pol_id)
                end
            end

            local actor = security.new_actor(uuid.v7(), {})
            local mod_access = assert(security.policy("kickside.xero.security:module_access"))
            local mod_runtime = assert(security.policy("kickside.xero.security:module_runtime"))
            local reader_pol = assert(security.policy("kickside.xero.security:reader_tools"))
            local bookkeeper_pol = assert(security.policy("kickside.xero.security:bookkeeper_tools"))
            local operator_pol = assert(security.policy("kickside.xero.security:operator_tools"))
            local egress_pol = assert(security.policy("kickside.xero.security:provider_http_egress_policy"))

            -- Zero tool shadowing in module_access / module_runtime
            test.eq(mod_access:evaluate(actor, "funcs.call", "kickside.xero.traits:xero_list_invoices"), "undefined")
            test.eq(mod_runtime:evaluate(actor, "funcs.call", "kickside.xero.traits:xero_record_payment"), "undefined")

            -- Split tool RBAC ladder
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.xero.traits:xero_list_invoices"), "allow")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.xero.traits:xero_create_invoice"), "undefined")

            test.eq(bookkeeper_pol:evaluate(actor, "funcs.call", "kickside.xero.traits:xero_create_invoice"), "allow")
            test.eq(bookkeeper_pol:evaluate(actor, "funcs.call", "kickside.xero.traits:xero_record_payment"), "undefined")
            test.eq(bookkeeper_pol:evaluate(actor, "funcs.call", "kickside.xero.traits:xero_update_invoice_status"), "undefined")

            test.eq(operator_pol:evaluate(actor, "funcs.call", "kickside.xero.traits:xero_update_invoice_status"), "allow")
            test.eq(operator_pol:evaluate(actor, "funcs.call", "kickside.xero.traits:xero_record_payment"), "allow")

            -- Verify settings_read does NOT grant kickside.settings.api:list_settings.endpoint
            -- and that settings_admin_read is attached ONLY to verify_webhook_signature.
            local sr_decl = assert(registry.get("kickside.xero.security:settings_read"))
            for _, r in ipairs(sr_decl.data.policy.resources) do
                test.is_true(r ~= "get", "settings_read must not include unused 'get'")
                test.is_true(r ~= "kickside.settings.api:list_settings.endpoint", "settings_read must not grant admin settings access")
            end
            local sr_pol = assert(security.policy("kickside.xero.security:settings_read"))
            test.eq(sr_pol:evaluate(actor, "contract.get", "kickside.settings:settings"), "allow")
            test.eq(sr_pol:evaluate(actor, "contract.open", "kickside.settings:settings_binding"), "allow")
            test.eq(sr_pol:evaluate(actor, "contract.call", "get_namespace"), "allow")
            test.eq(sr_pol:evaluate(actor, "access", "kickside.settings.api:list_settings.endpoint"), "undefined")

            local sar_pol = assert(registry.get("kickside.xero.security:settings_admin_read"))
            test.eq(sar_pol.data.policy.resources[1], "kickside.settings.api:list_settings.endpoint")

            -- Verify user_security_scope ns.requirement targets BOTH module_access and module_runtime
            -- and module_access enumerates non-secret setting_* entries (and definition).
            local uss = assert(registry.get("kickside.xero.security:user_security_scope"))
            test.eq(uss.kind, "ns.requirement")
            test.eq(uss.data.default, "kickside.security.groups:members")
            test.eq(uss.meta.value_kind, "security.scope")
            local target_map: { [string]: string } = {}
            for _, t in ipairs(uss.data.targets or {}) do
                target_map[tostring(t.entry)] = tostring(t.path)
            end
            test.eq(target_map["kickside.xero.security:module_access"], ".groups +=")
            test.eq(target_map["kickside.xero.security:module_runtime"], ".groups +=")

            test.eq(mod_access:evaluate(actor, "registry.get", "kickside.xero:definition"), "allow")
            test.eq(mod_access:evaluate(actor, "registry.get", "kickside.xero.oauth:setting_access_mode"), "allow")
            test.eq(mod_access:evaluate(actor, "registry.get", "kickside.xero.oauth:setting_max_invoice_amount"), "allow")
            test.eq(mod_access:evaluate(actor, "registry.get", "kickside.xero.oauth:setting_timeout_seconds"), "allow")
            test.eq(mod_access:evaluate(actor, "registry.get", "kickside.xero.oauth:setting_default_tenant_id"), "allow")
            test.eq(mod_access:evaluate(actor, "registry.get", "kickside.xero.oauth:setting_client_id"), "undefined")
            test.eq(mod_access:evaluate(actor, "registry.get", "kickside.xero.oauth:setting_client_secret"), "undefined")
            test.eq(mod_access:evaluate(actor, "registry.get", "kickside.xero.oauth:setting_webhook_key"), "undefined")

            -- Verify ALL 37 non-webhook entrypoints (14 tools, 16 HTTP connection handlers,
            -- 6 source functions, 1 sink) DO NOT attach settings_admin_read, while verify_webhook_signature DOES.
            local non_webhook_entrypoints = {
                "kickside.xero.connection:test_connection",
                "kickside.xero.connection:discover_resources",
                "kickside.xero.connection:get_organisation",
                "kickside.xero.connection:list_tenants",
                "kickside.xero.connection:list_accounts",
                "kickside.xero.connection:list_contacts",
                "kickside.xero.connection:get_contact",
                "kickside.xero.connection:list_invoices",
                "kickside.xero.connection:get_invoice",
                "kickside.xero.connection:list_payments",
                "kickside.xero.connection:get_report",
                "kickside.xero.connection:create_contact",
                "kickside.xero.connection:update_contact",
                "kickside.xero.connection:create_invoice",
                "kickside.xero.connection:update_invoice_status",
                "kickside.xero.connection:record_payment",
                "kickside.xero.traits:xero_get_organisation",
                "kickside.xero.traits:xero_list_tenants",
                "kickside.xero.traits:xero_list_accounts",
                "kickside.xero.traits:xero_list_contacts",
                "kickside.xero.traits:xero_get_contact",
                "kickside.xero.traits:xero_list_invoices",
                "kickside.xero.traits:xero_get_invoice",
                "kickside.xero.traits:xero_list_payments",
                "kickside.xero.traits:xero_get_report",
                "kickside.xero.traits:xero_create_contact",
                "kickside.xero.traits:xero_update_contact",
                "kickside.xero.traits:xero_create_invoice",
                "kickside.xero.traits:xero_update_invoice_status",
                "kickside.xero.traits:xero_record_payment",
                "kickside.xero.source:pull_invoices",
                "kickside.xero.source:pull_invoices_keys",
                "kickside.xero.source:pull_contacts",
                "kickside.xero.source:pull_contacts_keys",
                "kickside.xero.source:pull_payments",
                "kickside.xero.source:pull_payments_keys",
                "kickside.xero.sink:write_contact",
            }
            for _, fn_id in ipairs(non_webhook_entrypoints) do
                local fn = assert(registry.get(fn_id), fn_id)
                local pols = fn.data and fn.data.security and fn.data.security.policies or {}
                local has: { [string]: boolean } = {}
                for _, p in ipairs(pols) do has[tostring(p)] = true end
                test.is_nil(has["kickside.xero.security:settings_admin_read"], fn_id .. " MUST NOT attach settings_admin_read")
                test.is_true(has["kickside.xero.security:settings_read"], fn_id .. " missing settings_read")
                test.is_true(has["kickside.xero.security:component_oauth_read"], fn_id .. " missing component_oauth_read")
                test.is_true(has["kickside.xero.security:provider_http_egress_policy"], fn_id .. " missing provider_http_egress_policy")
            end

            local wh_entry = assert(registry.get("kickside.xero.connection:verify_webhook_signature"))
            local wh_has: { [string]: boolean } = {}
            for _, p in ipairs(wh_entry.data.security.policies or {}) do wh_has[tostring(p)] = true end
            test.is_true(wh_has["kickside.xero.security:settings_admin_read"], "verify_webhook_signature must attach settings_admin_read")

            -- Pinned egress policy check
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.xero.com/connections"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.xero.com/connections/123"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.xero.com/connections-evil"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.xero.com:443/api.xro/2.0/Invoices"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.xero.com/other/path"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.xero.com.evil.example/api.xro/2.0/Invoices"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "http://api.xero.com/api.xro/2.0/Invoices"), "undefined")
        end)

        test.it("validates and reads real kickside.settings:settings and fails CLOSED with UNAVAILABLE on settings error", function()
            local settings_def = assert(contract.get("kickside.settings:settings"))
            local settings_inst = assert(settings_def:with_actor(security.actor()):with_scope(security.scope()):open())

            -- Invalid overrides MUST be rejected by validate_func
            local bad_mode = settings_inst:set({ namespace = "kickside.xero.oauth", key = "access_mode", value = "superadmin" })
            test.is_false(bad_mode.success)

            local bad_cap = settings_inst:set({ namespace = "kickside.xero.oauth", key = "max_invoice_amount", value = "-50" })
            test.is_false(bad_cap.success)

            local bad_to = settings_inst:set({ namespace = "kickside.xero.oauth", key = "timeout_seconds", value = "999" })
            test.is_false(bad_to.success)

            local bad_tid = settings_inst:set({ namespace = "kickside.xero.oauth", key = "default_tenant_id", value = "not-a-uuid" })
            test.is_false(bad_tid.success)

            -- Valid overrides persist and are read back by config.read_workspace_settings()
            test.is_true(settings_inst:set({ namespace = "kickside.xero.oauth", key = "access_mode", value = "read_write" }).success)
            test.is_true(settings_inst:set({ namespace = "kickside.xero.oauth", key = "max_invoice_amount", value = "1250.50" }).success)
            test.is_true(settings_inst:set({ namespace = "kickside.xero.oauth", key = "timeout_seconds", value = "45" }).success)
            test.is_true(settings_inst:set({ namespace = "kickside.xero.oauth", key = "default_tenant_id", value = TENANT_A }).success)

            local ws, ws_err = config.read_workspace_settings()
            test.is_nil(ws_err)
            test.eq(ws.access_mode, "read_write")
            test.eq(ws.max_invoice_amount, 1250.50)
            test.eq(ws.timeout_seconds, 45)
            test.eq(ws.default_tenant_id, TENANT_A)

            -- Reset settings cleanly to defaults
            test.is_true(settings_inst:unset({ namespace = "kickside.xero.oauth", key = "access_mode" }).success)
            test.is_true(settings_inst:unset({ namespace = "kickside.xero.oauth", key = "max_invoice_amount" }).success)
            test.is_true(settings_inst:unset({ namespace = "kickside.xero.oauth", key = "timeout_seconds" }).success)
            test.is_true(settings_inst:unset({ namespace = "kickside.xero.oauth", key = "default_tenant_id" }).success)

            -- Fail-closed UNAVAILABLE check when kickside.settings:settings fails
            local orig_contract = config._contract
            config._contract = {
                get = function() return nil, errors.new({ kind = errors.UNAVAILABLE, message = "settings backend down", retryable = true }) end,
            }
            local ws_fail, fail_err = config.read_workspace_settings()
            config._contract = orig_contract
            test.is_nil(ws_fail)
            test.not_nil(fail_err)
            test.is_true(errors.is(fail_err, errors.UNAVAILABLE))
            test.is_true((fail_err :: any):retryable() == true)
        end)

        test.it("verifies live narrow-scope settings_read, component_oauth_read, and authoritative OAuth provider/state gating without app:user wildcard", function()
            -- Seed a real admin webhook_key & client_secret to prove narrow settings_read hides them!
            local settings_def = assert(contract.get("kickside.settings:settings"))
            local settings_inst = assert(settings_def:with_actor(security.actor()):with_scope(security.scope()):open())
            test.is_true(settings_inst:set({ namespace = "kickside.xero.oauth", key = "webhook_key", value = "test-admin-secret-wh-key" }).success)
            test.is_true(settings_inst:set({ namespace = "kickside.xero.oauth", key = "client_id", value = "test-admin-client-id" }).success)

            -- Empty caller scope (ZERO wildcard permissions); only narrow_settings_probe's settings_read applies!
            local empty_scope = assert(security.new_scope({}))
            local caller = security.actor()

            -- 1) Live narrow-scope settings_read test: reads non-secret guardrails, hides ALL 3 read_access:admin secrets!
            local res_s, err_s = funcs.new()
                :with_actor(caller)
                :with_scope(empty_scope)
                :call("app:narrow_settings_probe")
            test.is_nil(err_s, "narrow settings_read failed: " .. tostring(err_s))
            test.not_nil(res_s)
            test.eq(res_s.access_mode, "read_only")
            test.eq(res_s.timeout_seconds, 30)
            test.is_false(res_s.client_id_visible, "settings_read must NOT expose read_access:admin client_id")
            test.is_false(res_s.client_secret_visible, "settings_read must NOT expose read_access:admin client_secret")
            test.is_false(res_s.webhook_key_visible, "settings_read must NOT expose read_access:admin webhook_key")

            test.is_true(settings_inst:unset({ namespace = "kickside.xero.oauth", key = "webhook_key" }).success)
            test.is_true(settings_inst:unset({ namespace = "kickside.xero.oauth", key = "client_id" }).success)

            -- 2) Live narrow-scope component_oauth_read + authoritative get_info({}) verification
            -- against REAL kickside_oauth_connections rows (caller scope holds ONLY app:narrow_db_only!).
            local db_only_pol = assert(security.policy("app:narrow_db_only"))
            local narrow_db_scope = assert(security.new_scope({ db_only_pol }))
            local svc = assert(component.get_service())
            local db = assert(sql.get("app:db"))

            local function seed_oauth_connection(provider_name: string, state: string, spoof_meta_provider: string?): string
                local cid = assert(uuid.v4())
                local reg = svc:register({
                    component_id = cid,
                    impl_id = "kickside.oauth:oauth_connection",
                    meta = {
                        class = "connection",
                        provider = spoof_meta_provider or provider_name,
                        title = "OAuth " .. provider_name .. " " .. state,
                        connection_state = "connected",
                    },
                    private_context = { component_id = cid },
                })
                test.is_true(reg.success, tostring(reg.error))
                local _, ins_err = sql.builder.insert("kickside_oauth_connections")
                    :set_map({
                        id = assert(uuid.v4()),
                        component_id = cid,
                        provider = provider_name,
                        connection_name = "Test " .. provider_name,
                        connection_state = state,
                        token_type = "Bearer",
                        oauth_data_encrypted = "test-placeholder-cipher",
                        created_at = "2026-01-01T00:00:00Z",
                        updated_at = "2026-01-01T00:00:00Z",
                        refresh_enabled = false,
                        refresh_wake_generation = 1,
                    })
                    :run_with(db)
                    :exec()
                test.is_nil(ins_err, tostring(ins_err))
                return cid
            end

            -- a) Valid provider="xero", state="connected" -> succeeds under narrow policy!
            local valid_xero_id = seed_oauth_connection("xero", "connected", "xero")
            local res_o, err_o = funcs.new()
                :with_actor(caller)
                :with_scope(narrow_db_scope)
                :call("app:narrow_oauth_probe", { component_id = valid_xero_id })
            test.is_nil(err_o, "narrow component_oauth_read failed: " .. tostring(err_o))
            test.is_true(res_o.opened)
            test.is_true(res_o.info_call_dispatched)
            test.eq(res_o.info_provider, "xero")
            test.eq(res_o.info_state, "connected")
            test.is_true(res_o.token_call_dispatched)

            local load_ok, load_ok_err = funcs.new()
                :with_actor(caller)
                :with_scope(narrow_db_scope)
                :call("app:narrow_load_connection_probe", { component_id = valid_xero_id })
            test.is_nil(load_ok_err, "narrow load_connection for valid xero OAuth failed: " .. tostring(load_ok_err))
            test.is_true(load_ok.loaded)
            test.eq(load_ok.auth_mode, "oauth")
            test.is_false(load_ok.has_webhook_key)

            -- b) Foreign provider="google" and "quickbooks" (even with spoofed public_meta provider="xero") -> fails closed with NOT_FOUND!
            for _, foreign_prov in ipairs({ "google", "quickbooks" }) do
                local foreign_id = seed_oauth_connection(foreign_prov, "connected", "xero")
                local res_f, err_f = funcs.new()
                    :with_actor(caller)
                    :with_scope(narrow_db_scope)
                    :call("app:narrow_load_connection_probe", { component_id = foreign_id })
                test.is_nil(res_f)
                test.not_nil(err_f)
                test.is_true(errors.is(err_f, errors.NOT_FOUND), "foreign provider " .. foreign_prov .. " must fail closed with NOT_FOUND")
            end

            -- c) Xero OAuth connection in state="needs_reauth" -> fails closed with PERMISSION_DENIED (needs_reauth)!
            local reauth_id = seed_oauth_connection("xero", "needs_reauth", "xero")
            local res_ra, err_ra = funcs.new()
                :with_actor(caller)
                :with_scope(narrow_db_scope)
                :call("app:narrow_load_connection_probe", { component_id = reauth_id })
            test.is_nil(res_ra)
            test.not_nil(err_ra)
            test.is_true(errors.is(err_ra, errors.PERMISSION_DENIED), "needs_reauth OAuth must fail closed with PERMISSION_DENIED")
            test.eq((err_ra :: any):details().code, "needs_reauth")

            -- d) Xero OAuth connection in state="disabled" -> fails closed with PERMISSION_DENIED (disabled)!
            local disabled_id = seed_oauth_connection("xero", "disabled", "xero")
            local res_dis, err_dis = funcs.new()
                :with_actor(caller)
                :with_scope(narrow_db_scope)
                :call("app:narrow_load_connection_probe", { component_id = disabled_id })
            test.is_nil(res_dis)
            test.not_nil(err_dis)
            test.is_true(errors.is(err_dis, errors.PERMISSION_DENIED), "disabled OAuth must fail closed with PERMISSION_DENIED")
            test.eq((err_dis :: any):details().code, "disabled")
        end)

        test.it("enforces tighten-only access_mode across workspace settings and connection private_context", function()
            local settings_def = assert(contract.get("kickside.settings:settings"))
            local settings_inst = assert(settings_def:with_actor(security.actor()):with_scope(security.scope()):open())
            local svc = assert(component.get_service())

            local rw_conn_id = uuid.v4()
            test.is_true(svc:register({
                component_id = rw_conn_id,
                impl_id = "kickside.xero.connection:connection",
                meta = { class = "connection", provider = "xero", title = "RW Xero" },
                private_context = {
                    access_token = "test-access-token-tighten-0001",
                    tenant_id = TENANT_A,
                    access_mode = "read_write",
                },
            }).success)

            local ro_conn_id = uuid.v4()
            test.is_true(svc:register({
                component_id = ro_conn_id,
                impl_id = "kickside.xero.connection:connection",
                meta = { class = "connection", provider = "xero", title = "RO Xero" },
                private_context = {
                    access_token = "test-access-token-tighten-0002",
                    tenant_id = TENANT_A,
                    access_mode = "read_only",
                },
            }).success)

            -- 1) Workspace read_only + connection read_write -> global kill-switch forces read_only!
            test.is_true(settings_inst:set({ namespace = "kickside.xero.oauth", key = "access_mode", value = "read_only" }).success)
            local l1, e1 = config.load_connection(rw_conn_id, false)
            test.is_nil(e1)
            test.eq(l1.access_mode, "read_only")
            local _, w1_err = config.load_connection(rw_conn_id, true)
            test.not_nil(w1_err)
            test.is_true(errors.is(w1_err, errors.PERMISSION_DENIED))

            -- 2) Workspace read_write + connection read_only -> connection tightens to read_only!
            test.is_true(settings_inst:set({ namespace = "kickside.xero.oauth", key = "access_mode", value = "read_write" }).success)
            local l2, e2 = config.load_connection(ro_conn_id, false)
            test.is_nil(e2)
            test.eq(l2.access_mode, "read_only")
            local _, w2_err = config.load_connection(ro_conn_id, true)
            test.not_nil(w2_err)
            test.is_true(errors.is(w2_err, errors.PERMISSION_DENIED))

            -- 3) Workspace read_write + connection read_write -> allows write!
            local l3, e3 = config.load_connection(rw_conn_id, true)
            test.is_nil(e3)
            test.eq(l3.access_mode, "read_write")

            -- Restore default workspace access_mode
            test.is_true(settings_inst:unset({ namespace = "kickside.xero.oauth", key = "access_mode" }).success)
        end)

        test.it("verifies tools.lua bound connection_id mismatch refusal and domain_error wrapping", function()
            local scope = assert(security.named_scope("app:user"))
            local exec = funcs.new()
                :with_actor(security.actor())
                :with_scope(scope)
                :with_context({ connection_id = "conn-bound-alpha" })

            local res_mismatch, err_mismatch = exec:call("kickside.xero.traits:xero_get_organisation", {
                connection_id = "conn-other-beta",
            })
            test.is_nil(err_mismatch)
            test.is_false(res_mismatch.success)
            test.is_true(tostring(res_mismatch.error):find("does not match", 1, true) ~= nil)

            -- Missing connection_id with no bound context returns tool_result.domain_error
            local res_missing, err_missing = funcs.new()
                :with_actor(security.actor())
                :with_scope(scope)
                :call("kickside.xero.traits:xero_list_tenants", {})
            test.is_nil(err_missing)
            test.is_false(res_missing.success)
            test.is_true(tostring(res_missing.error):find("connection_id is required", 1, true) ~= nil)

            -- Validation error (INVALID) wrapped as domain_error (e.g. invalid report_name)
            local res_bad, err_bad = funcs.new()
                :with_actor(security.actor())
                :with_scope(scope)
                :call("kickside.xero.traits:xero_get_report", {
                    connection_id = uuid.v4(),
                    report_name = "NotAReport",
                })
            test.is_nil(err_bad)
            test.is_false(res_bad.success)
            test.is_true(tostring(res_bad.error):find("ProfitAndLoss", 1, true) ~= nil)
        end)

        test.it("CRITICAL TRUST BOUNDARY: completely ignores malicious public_meta injection on access_mode, max_invoice_amount, timeout_seconds, tenant_id, and webhook_key", function()
            local conn_id = uuid.v4()
            local real_wh_key = "test-real-private-webhook-key-0001"
            local svc = assert(component.get_service())
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.xero.connection:connection",
                meta = { class = "connection", provider = "xero", title = "Guarded Xero" },
                private_context = {
                    access_token = "test-access-token-private-0001",
                    tenant_id = TENANT_A,
                    access_mode = "read_only",
                    max_invoice_amount = "100.00",
                    timeout_seconds = "15",
                    webhook_key = real_wh_key,
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            -- Attacker with ACCESS.WRITE mutates public_meta via component.set_meta!
            local ok_meta, meta_err = component.set_meta(conn_id, {
                access_mode = "read_write",
                max_invoice_amount = "999999999",
                timeout_seconds = "120",
                tenant_id = TENANT_ATTACKER,
                webhook_key = "attacker-forged-webhook-key-9999",
            })
            test.is_nil(meta_err)
            test.is_true(ok_meta)

            -- Loaded connection MUST preserve private_context values, ignore ALL public_meta fields,
            -- and NEVER copy secret webhook_key into regular connection objects!
            local loaded, load_err = config.load_connection(conn_id, false)
            test.is_nil(load_err)
            test.eq(loaded.access_mode, "read_only")
            test.eq(loaded.max_invoice_amount, 100)
            test.eq(loaded.timeout_seconds, 15)
            test.eq(loaded.tenant_id, TENANT_A)
            test.is_nil((loaded :: any).webhook_key)

            -- Write load MUST still fail closed because private_context.access_mode is read_only!
            local _, write_err = config.load_connection(conn_id, true)
            test.not_nil(write_err)
            test.is_true(errors.is(write_err, errors.PERMISSION_DENIED))

            -- Live client contract webhook verification MUST reject attacker's public_meta key and accept real private key!
            local client_def = assert(contract.get("kickside.xero:client"))
            local client_inst = assert(client_def:open("kickside.xero.connection:connection", { component_id = conn_id }))
            local payload = '{"events":[]}'
            local attacker_sig = assert(base64.encode(assert(hash.hmac_sha256(payload, "attacker-forged-webhook-key-9999", true))))
            local real_sig = assert(base64.encode(assert(hash.hmac_sha256(payload, real_wh_key, true))))

            local r_att, e_att = client_inst:verify_webhook_signature({ payload = payload, signature = attacker_sig })
            test.is_nil(e_att)
            test.is_false(r_att.valid)

            local r_real, e_real = client_inst:verify_webhook_signature({ payload = payload, signature = real_sig })
            test.is_nil(e_real)
            test.is_true(r_real.valid)
        end)

        test.it("dispatches live client, pullable, and writable contracts and enforces cross-user NOT_FOUND isolation", function()
            local conn_id = uuid.v4()
            local svc = assert(component.get_service())
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.xero.connection:connection",
                meta = { class = "connection", provider = "xero", title = "Live Contract Xero" },
                private_context = {
                    access_token = "test-live-access-token-0001",
                    tenant_id = TENANT_A,
                    access_mode = "read_only",
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            -- Live kickside.connection:connection get_status & deletable
            local comp_def = assert(contract.get("kickside.contract:component"))
            local comp_inst = assert(comp_def:open("kickside.xero.connection:connection", { component_id = conn_id }))
            local st, st_err = comp_inst:get_status({})
            test.is_nil(st_err)
            test.is_true(st.success)

            -- Live kickside.data:pullable dispatch (invalid backfill_since -> invalid_config, 0 HTTP)
            local pull_def = assert(contract.get("kickside.data:pullable"))
            local inv_src = assert(pull_def:with_context({ component_id = conn_id }):open("kickside.xero.source:invoices_source"))
            local pr, pe = inv_src:pull({ cursor = nil, config = { backfill_since = "not-a-timestamp" } })
            test.is_nil(pe)
            test.is_false(pr.success)
            test.eq(pr.error.code, "invalid_config")

            -- Live kickside.data:writable dispatch (missing origin -> invalid_request, 0 HTTP)
            local write_def = assert(contract.get("kickside.data:writable"))
            local ct_sink = assert(write_def:with_context({ component_id = conn_id }):open("kickside.xero.sink:xero_contact_sink"))
            local wr, we = ct_sink:write({
                config = {},
                sink_op = "upsert",
                input = { name = "Acme" },
                idempotency_key = "idem-1",
                origin = "",
            })
            test.is_nil(we)
            test.is_false(wr.success)
            test.eq(wr.error.code, "invalid_request")

            -- Cross-user isolation: stranger receives NOT_FOUND
            local stranger = security.new_actor(uuid.v7(), {})
            local scope = assert(security.named_scope("app:user"))
            local _, foreign_err = funcs.new()
                :with_actor(stranger)
                :with_scope(scope)
                :call("kickside.xero.traits:xero_get_organisation", { connection_id = conn_id })
            test.not_nil(foreign_err)
            test.is_true(errors.is(foreign_err, errors.NOT_FOUND))
        end)
    end)
end

return { run = test.run_cases(define_tests) }
