-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive verification of:
--   * OAuth provider, manual connection metadata, secret_fields, 4 contracts
--   * Pure lifecycle.lua (0 policies, no service), zero-egress verify_webhook_request
--     (ONLY entrypoint with settings_admin_read, 0 HTTP policies, no service),
--     and pure zero-policy normalize_webhook_payload
--   * Exact-ID policies (zero wildcards, zero tool shadowing, 3-tier RBAC, egress regex)
--   * Real kickside.settings:settings validation & persistence + fail-closed UNAVAILABLE
--   * Tighten-only guardrails (access_mode, allowed_pipeline_ids intersection including
--     empty intersection fail-closed, max_deal_value min)
--   * Live zero-wildcard narrow-scope settings_read, component_oauth_read (authoritative
--     connection_state == "connected" allowlist), AND live narrow-scope webhook verification
--     for BOTH manual PAT and OAuth connections
--   * Negative public_meta injection test (public_meta NEVER trusted)
--   * Live contract.get dispatch for component, client, pullable, writable + cross-user isolation

local test = require("test")
local base64 = require("base64")
local contract = require("contract")
local funcs = require("funcs")
local json = require("json")
local registry = require("registry")
local security = require("security")
local sql = require("sql")
local uuid = require("uuid")
local component = require("component")
local config = require("config")
local oauth_repo = require("oauth_repo")

local function define_tests()
    test.describe("pipedrive auth, settings, trust boundary, narrow policies, and live contracts", function()
        test.it("declares OAuth2 provider, 7 validated settings, order 57 settings_block, manual connection, 15 tools, 3 traits, 3 presets, and 3 pipe-table-free docs", function()
            local oauth_prov = assert(registry.get("kickside.pipedrive.oauth:provider"))
            test.eq(oauth_prov.meta.oauth_provider, "pipedrive")
            test.eq(oauth_prov.meta.group, "CRM")
            test.eq(oauth_prov.meta.component.icon, "tabler:briefcase")
            test.eq(oauth_prov.data.component_contract_id, "kickside.oauth:oauth_connection")
            local cc = oauth_prov.data.connector_contract
            test.eq(cc.implementation_id, "kickside.oauth:base_connector")
            test.eq(cc.context_values.oauth_authorization_endpoint, "https://oauth.pipedrive.com/oauth/authorize")
            test.eq(cc.context_values.oauth_token_endpoint, "https://oauth.pipedrive.com/oauth/token")
            test.eq(cc.context_values.oauth_token_auth_method, "client_secret_basic")
            test.eq(cc.context_values.oauth_token_body_encoding, "form")
            test.eq(cc.context_values.oauth_scope_separator, " ")
            test.eq(cc.context_values.oauth_token_fields[1], "api_domain")

            local scope_set: { [string]: boolean } = {}
            for _, sc in ipairs(oauth_prov.data.default_scopes) do
                scope_set[tostring(sc)] = true
            end
            test.is_true(scope_set["base"])
            test.is_true(scope_set["deals:full"])
            test.is_true(scope_set["contacts:full"])
            test.is_true(scope_set["activities:full"])
            test.is_true(scope_set["users:read"])
            test.is_true(scope_set["search:read"])
            test.eq(#oauth_prov.data.available_scopes, 9)

            -- Settings block order >= 57
            local sb = assert(registry.get("kickside.pipedrive.oauth:settings_block"))
            test.eq(sb.data.order, 57)

            local secret_env_id = assert(registry.get("kickside.pipedrive.oauth:client_id"))
            local secret_env_sec = assert(registry.get("kickside.pipedrive.oauth:client_secret"))
            test.is_true(secret_env_id.meta.private)
            test.is_true(secret_env_sec.meta.private)

            -- Secret settings declare read_access: admin; non-secret policy settings do NOT
            for _, sid in ipairs({
                "kickside.pipedrive.oauth:setting_client_id",
                "kickside.pipedrive.oauth:setting_client_secret",
                "kickside.pipedrive.oauth:setting_webhook_secret",
            }) do
                local s = assert(registry.get(sid), sid)
                test.eq(s.meta.type, "kickside.settings:definition")
                test.eq(s.data.read_access, "admin", sid .. " must have read_access: admin")
                test.is_true(type(s.data.validate_func) == "string" and s.data.validate_func ~= "")
            end

            for _, sid in ipairs({
                "kickside.pipedrive.oauth:setting_access_mode",
                "kickside.pipedrive.oauth:setting_allowed_pipeline_ids",
                "kickside.pipedrive.oauth:setting_max_deal_value",
                "kickside.pipedrive.oauth:setting_timeout_seconds",
            }) do
                local s = assert(registry.get(sid), sid)
                test.eq(s.meta.type, "kickside.settings:definition")
                test.is_nil(s.data.read_access, sid .. " must NOT set read_access: admin")
                test.is_true(type(s.data.validate_func) == "string" and s.data.validate_func ~= "")
            end

            -- Manual connection metadata & 4 contracts
            local conn_binding = assert(registry.get("kickside.pipedrive.connection:connection"))
            test.eq(conn_binding.meta.provider, "pipedrive")
            test.eq(conn_binding.meta.group, "CRM")
            test.eq(conn_binding.meta.icon, "tabler:briefcase")
            test.eq(conn_binding.meta.read_access, "admin")
            test.eq(#conn_binding.meta.secret_fields, 2)
            test.eq(#conn_binding.data.contracts, 4)
            for _, cdef in ipairs(conn_binding.data.contracts) do
                test.eq(#cdef.context_required, 1)
                test.eq(cdef.context_required[1], "component_id")
            end

            -- Pure lifecycle & pure normalize_webhook_payload have zero policies and zero service import
            for _, pfn in ipairs({
                "kickside.pipedrive.connection:get_status",
                "kickside.pipedrive.connection:delete",
                "kickside.pipedrive.connection:normalize_webhook_payload",
            }) do
                local e = assert(registry.get(pfn), pfn)
                local pols = e.data and e.data.security and e.data.security.policies or {}
                test.eq(#pols, 0, pfn .. " must attach zero policies")
                local imports = e.data and e.data.imports or {}
                test.is_nil(imports.service, pfn .. " must not import service")
            end

            -- Zero-egress verify_webhook_request attaches secret/settings + zero-token provider verification policies ONLY,
            -- zero HTTP policies, zero get_access_token, zero service import
            local wh_fn = assert(registry.get("kickside.pipedrive.connection:verify_webhook_request"))
            local wh_pols = wh_fn.data and wh_fn.data.security and wh_fn.data.security.policies or {}
            test.eq(#wh_pols, 6)
            for _, p in ipairs(wh_pols) do
                test.is_true(tostring(p):find("http", 1, true) == nil, "verify_webhook_request must have zero HTTP policies, got " .. tostring(p))
                test.is_true(tostring(p) ~= "kickside.pipedrive.security:component_oauth_read", "verify_webhook_request must not attach component_oauth_read (no get_access_token)")
            end
            test.is_nil(wh_fn.data.imports.service, "verify_webhook_request must not import service")

            -- 10 read tools + 5 approval-gated write tools
            local read_tools = {
                "kickside.pipedrive.traits:pipedrive_list_pipelines",
                "kickside.pipedrive.traits:pipedrive_list_stages",
                "kickside.pipedrive.traits:pipedrive_list_deals",
                "kickside.pipedrive.traits:pipedrive_get_deal",
                "kickside.pipedrive.traits:pipedrive_list_persons",
                "kickside.pipedrive.traits:pipedrive_get_person",
                "kickside.pipedrive.traits:pipedrive_list_organizations",
                "kickside.pipedrive.traits:pipedrive_list_activities",
                "kickside.pipedrive.traits:pipedrive_search_items",
                "kickside.pipedrive.traits:pipedrive_list_users",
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
                "kickside.pipedrive.traits:pipedrive_create_deal",
                "kickside.pipedrive.traits:pipedrive_update_deal",
                "kickside.pipedrive.traits:pipedrive_create_person",
                "kickside.pipedrive.traits:pipedrive_create_activity",
                "kickside.pipedrive.traits:pipedrive_add_note",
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
            test.eq(#assert(registry.get("kickside.pipedrive.traits:pipedrive_reader")).data.tools, 10)
            test.eq(#assert(registry.get("kickside.pipedrive.traits:pipedrive_writer")).data.tools, 13)
            test.eq(#assert(registry.get("kickside.pipedrive.traits:pipedrive_operator")).data.tools, 15)
            test.eq(#assert(registry.get("kickside.pipedrive.traits:preset.reader")).meta.tool_ids, 10)
            test.eq(#assert(registry.get("kickside.pipedrive.traits:preset.writer")).meta.tool_ids, 13)
            test.eq(#assert(registry.get("kickside.pipedrive.traits:preset.operator")).meta.tool_ids, 15)

            -- 3 embedded docs, zero GFM pipe tables, SPDX header present
            for _, doc_id in ipairs({
                "kickside.pipedrive.docs:pages.setup",
                "kickside.pipedrive.docs:pages.safety_model",
                "kickside.pipedrive.docs:pages.crm_sync_and_webhooks",
            }) do
                local doc = assert(registry.get(doc_id), doc_id)
                test.eq(doc.meta.type, "wippy.documentation.page")
                local content = tostring(doc.data.content or "")
                test.is_true(#content > 200)
                test.is_true(content:find("SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0", 1, true) ~= nil, doc_id .. " missing SPDX header")
                test.is_true(content:find("\n|", 1, true) == nil, doc_id .. " must not contain markdown pipe tables")
            end
        end)

        test.it("enforces exact-ID policies (zero wildcards), zero tool shadowing, exclusive settings_admin_read, and pinned egress regex", function()
            for _, pol_id in ipairs({
                "kickside.pipedrive.security:module_access",
                "kickside.pipedrive.security:module_runtime",
                "kickside.pipedrive.security:reader_tools",
                "kickside.pipedrive.security:writer_tools",
                "kickside.pipedrive.security:operator_tools",
                "kickside.pipedrive.security:secret_context_dispatch",
                "kickside.pipedrive.security:secret_context_read",
                "kickside.pipedrive.security:settings_read",
                "kickside.pipedrive.security:settings_admin_read",
                "kickside.pipedrive.security:db_config_read",
                "kickside.pipedrive.security:oauth_provider_verify",
                "kickside.pipedrive.security:component_oauth_read",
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

            -- Verify secret_context_dispatch is strictly narrowed to funcs.call on read_runtime_context
            -- (zero action/resource cross-products with component.secrets.read or db_config)
            local scd = assert(registry.get("kickside.pipedrive.security:secret_context_dispatch"))
            test.eq(scd.data.policy.actions, "funcs.call")
            test.eq(#scd.data.policy.resources, 1)
            test.eq(scd.data.policy.resources[1], "kickside.component.system:read_runtime_context")

            local scr = assert(registry.get("kickside.pipedrive.security:secret_context_read"))
            local scr_set: { [string]: boolean } = {}
            for _, r in ipairs(scr.data.policy.resources) do scr_set[tostring(r)] = true end
            test.eq(scr.data.policy.actions, "component.secrets.read")
            test.is_true(scr_set["kickside.pipedrive.connection:connection"])
            test.is_true(scr_set["kickside.oauth:oauth_connection"])

            local actor = security.new_actor(uuid.v7(), {})
            local mod_access = assert(security.policy("kickside.pipedrive.security:module_access"))
            local mod_runtime = assert(security.policy("kickside.pipedrive.security:module_runtime"))
            local reader_pol = assert(security.policy("kickside.pipedrive.security:reader_tools"))
            local writer_pol = assert(security.policy("kickside.pipedrive.security:writer_tools"))
            local operator_pol = assert(security.policy("kickside.pipedrive.security:operator_tools"))
            local egress_pol = assert(security.policy("kickside.pipedrive.security:provider_http_egress_policy"))

            -- Zero tool shadowing
            test.eq(mod_access:evaluate(actor, "funcs.call", "kickside.pipedrive.traits:pipedrive_list_deals"), "undefined")
            test.eq(mod_runtime:evaluate(actor, "funcs.call", "kickside.pipedrive.traits:pipedrive_create_deal"), "undefined")

            -- Split tool RBAC ladder
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.pipedrive.traits:pipedrive_list_deals"), "allow")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.pipedrive.traits:pipedrive_create_person"), "undefined")

            test.eq(writer_pol:evaluate(actor, "funcs.call", "kickside.pipedrive.traits:pipedrive_create_person"), "allow")
            test.eq(writer_pol:evaluate(actor, "funcs.call", "kickside.pipedrive.traits:pipedrive_add_note"), "allow")
            test.eq(writer_pol:evaluate(actor, "funcs.call", "kickside.pipedrive.traits:pipedrive_create_deal"), "undefined")
            test.eq(writer_pol:evaluate(actor, "funcs.call", "kickside.pipedrive.traits:pipedrive_update_deal"), "undefined")

            test.eq(operator_pol:evaluate(actor, "funcs.call", "kickside.pipedrive.traits:pipedrive_create_deal"), "allow")
            test.eq(operator_pol:evaluate(actor, "funcs.call", "kickside.pipedrive.traits:pipedrive_update_deal"), "allow")

            -- settings_read does NOT grant admin list_settings.endpoint
            local sr_pol = assert(security.policy("kickside.pipedrive.security:settings_read"))
            test.eq(sr_pol:evaluate(actor, "contract.call", "get_namespace"), "allow")
            test.eq(sr_pol:evaluate(actor, "access", "kickside.settings.api:list_settings.endpoint"), "undefined")

            -- module_access exposes non-secret settings ONLY
            test.eq(mod_access:evaluate(actor, "registry.get", "kickside.pipedrive.oauth:setting_access_mode"), "allow")
            test.eq(mod_access:evaluate(actor, "registry.get", "kickside.pipedrive.oauth:setting_allowed_pipeline_ids"), "allow")
            test.eq(mod_access:evaluate(actor, "registry.get", "kickside.pipedrive.oauth:setting_max_deal_value"), "allow")
            test.eq(mod_access:evaluate(actor, "registry.get", "kickside.pipedrive.oauth:setting_timeout_seconds"), "allow")
            test.eq(mod_access:evaluate(actor, "registry.get", "kickside.pipedrive.oauth:setting_client_id"), "undefined")
            test.eq(mod_access:evaluate(actor, "registry.get", "kickside.pipedrive.oauth:setting_client_secret"), "undefined")
            test.eq(mod_access:evaluate(actor, "registry.get", "kickside.pipedrive.oauth:setting_webhook_secret"), "undefined")

            -- Verify ALL 39 non-webhook HTTP entrypoints DO NOT attach settings_admin_read
            local non_webhook_entrypoints = {
                "kickside.pipedrive.connection:test_connection",
                "kickside.pipedrive.connection:discover_resources",
                "kickside.pipedrive.connection:list_pipelines",
                "kickside.pipedrive.connection:list_stages",
                "kickside.pipedrive.connection:list_deals",
                "kickside.pipedrive.connection:get_deal",
                "kickside.pipedrive.connection:list_persons",
                "kickside.pipedrive.connection:get_person",
                "kickside.pipedrive.connection:list_organizations",
                "kickside.pipedrive.connection:list_activities",
                "kickside.pipedrive.connection:search_items",
                "kickside.pipedrive.connection:list_users",
                "kickside.pipedrive.connection:create_deal",
                "kickside.pipedrive.connection:update_deal",
                "kickside.pipedrive.connection:create_person",
                "kickside.pipedrive.connection:create_activity",
                "kickside.pipedrive.connection:add_note",
                "kickside.pipedrive.traits:pipedrive_list_pipelines",
                "kickside.pipedrive.traits:pipedrive_list_stages",
                "kickside.pipedrive.traits:pipedrive_list_deals",
                "kickside.pipedrive.traits:pipedrive_get_deal",
                "kickside.pipedrive.traits:pipedrive_list_persons",
                "kickside.pipedrive.traits:pipedrive_get_person",
                "kickside.pipedrive.traits:pipedrive_list_organizations",
                "kickside.pipedrive.traits:pipedrive_list_activities",
                "kickside.pipedrive.traits:pipedrive_search_items",
                "kickside.pipedrive.traits:pipedrive_list_users",
                "kickside.pipedrive.traits:pipedrive_create_deal",
                "kickside.pipedrive.traits:pipedrive_update_deal",
                "kickside.pipedrive.traits:pipedrive_create_person",
                "kickside.pipedrive.traits:pipedrive_create_activity",
                "kickside.pipedrive.traits:pipedrive_add_note",
                "kickside.pipedrive.source:pull_deals",
                "kickside.pipedrive.source:pull_deals_keys",
                "kickside.pipedrive.source:pull_persons",
                "kickside.pipedrive.source:pull_persons_keys",
                "kickside.pipedrive.source:pull_organizations",
                "kickside.pipedrive.source:pull_organizations_keys",
                "kickside.pipedrive.sink:write_deal",
            }
            for _, fn_id in ipairs(non_webhook_entrypoints) do
                local fn = assert(registry.get(fn_id), fn_id)
                local pols = fn.data and fn.data.security and fn.data.security.policies or {}
                local has: { [string]: boolean } = {}
                for _, p in ipairs(pols) do has[tostring(p)] = true end
                test.is_nil(has["kickside.pipedrive.security:settings_admin_read"], fn_id .. " MUST NOT attach settings_admin_read")
                test.is_true(has["kickside.pipedrive.security:settings_read"], fn_id .. " missing settings_read")
                test.is_true(has["kickside.pipedrive.security:component_oauth_read"], fn_id .. " missing component_oauth_read")
                test.is_true(has["kickside.pipedrive.security:provider_http_egress_policy"], fn_id .. " missing provider_http_egress_policy")
                test.is_true(has["kickside.pipedrive.security:deny_oauth_host_http"], fn_id .. " missing deny_oauth_host_http")
            end

            -- Pinned egress policy checks + explicit policy-level oauth.pipedrive.com deny
            local deny_oauth_pol = assert(security.policy("kickside.pipedrive.security:deny_oauth_host_http"))
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.pipedrive.com/api/v2/deals"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://acme-sales.pipedrive.com:443/api/v2/persons"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://acme.pipedrive.com/api/v1/notes"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://acme.pipedrive.com/other/path"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://evil.example/api/v2/deals"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://acme.pipedrive.com.evil.example/api/v2/deals"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "http://api.pipedrive.com/api/v2/deals"), "undefined")
            test.eq(deny_oauth_pol:evaluate(actor, "http_client.request", "https://oauth.pipedrive.com/api/v2/deals"), "deny")
            test.eq(deny_oauth_pol:evaluate(actor, "http_client.request", "https://oauth.pipedrive.com:443/api/v2/deals"), "deny")
            test.eq(deny_oauth_pol:evaluate(actor, "http_client.request", "http://oauth.pipedrive.com/oauth/token"), "deny")
            test.eq(deny_oauth_pol:evaluate(actor, "http_client.request", "https://api.pipedrive.com/api/v2/deals"), "undefined")
            local combined_egress = assert(security.new_scope({ egress_pol, deny_oauth_pol }))
            test.eq(combined_egress:evaluate(actor, "http_client.request", "https://oauth.pipedrive.com/api/v2/deals"), "deny")
            test.eq(combined_egress:evaluate(actor, "http_client.request", "https://api.pipedrive.com/api/v2/deals"), "allow")
        end)

        test.it("validates and reads real kickside.settings:settings and fails CLOSED with UNAVAILABLE on settings error", function()
            local settings_def = assert(contract.get("kickside.settings:settings"))
            local settings_inst = assert(settings_def:with_actor(security.actor()):with_scope(security.scope()):open())

            test.is_false(settings_inst:set({ namespace = "kickside.pipedrive.oauth", key = "access_mode", value = "root" }).success)
            test.is_false(settings_inst:set({ namespace = "kickside.pipedrive.oauth", key = "allowed_pipeline_ids", value = "1, abc" }).success)
            test.is_false(settings_inst:set({ namespace = "kickside.pipedrive.oauth", key = "max_deal_value", value = "-10" }).success)
            test.is_false(settings_inst:set({ namespace = "kickside.pipedrive.oauth", key = "timeout_seconds", value = "2" }).success)
            test.is_false(settings_inst:set({ namespace = "kickside.pipedrive.oauth", key = "webhook_secret", value = ":missinguser" }).success)

            test.is_true(settings_inst:set({ namespace = "kickside.pipedrive.oauth", key = "access_mode", value = "read_write" }).success)
            test.is_true(settings_inst:set({ namespace = "kickside.pipedrive.oauth", key = "allowed_pipeline_ids", value = "1, 4" }).success)
            test.is_true(settings_inst:set({ namespace = "kickside.pipedrive.oauth", key = "max_deal_value", value = "75000.50" }).success)
            test.is_true(settings_inst:set({ namespace = "kickside.pipedrive.oauth", key = "timeout_seconds", value = "45" }).success)

            local ws, ws_err = config.read_workspace_settings()
            test.is_nil(ws_err)
            test.eq(ws.access_mode, "read_write")
            test.is_true(ws.allowed_pipeline_ids[1])
            test.is_true(ws.allowed_pipeline_ids[4])
            test.eq(ws.max_deal_value, 75000.50)
            test.eq(ws.timeout_seconds, 45)

            test.is_true(settings_inst:unset({ namespace = "kickside.pipedrive.oauth", key = "access_mode" }).success)
            test.is_true(settings_inst:unset({ namespace = "kickside.pipedrive.oauth", key = "allowed_pipeline_ids" }).success)
            test.is_true(settings_inst:unset({ namespace = "kickside.pipedrive.oauth", key = "max_deal_value" }).success)
            test.is_true(settings_inst:unset({ namespace = "kickside.pipedrive.oauth", key = "timeout_seconds" }).success)

            -- Fail-closed UNAVAILABLE when settings contract fails
            local orig_contract = config._contract
            config._contract = {
                get = function() return nil, errors.new({ kind = errors.UNAVAILABLE, message = "settings down", retryable = true }) end,
            }
            local ws_fail, fail_err = config.read_workspace_settings()
            config._contract = orig_contract
            test.is_nil(ws_fail)
            test.not_nil(fail_err)
            test.is_true(errors.is(fail_err, errors.UNAVAILABLE))
            test.is_true((fail_err :: any):retryable() == true)
        end)

        test.it("verifies live zero-wildcard narrow-scope settings_read, OAuth state allowlist, AND live narrow-scope webhook verification for BOTH PAT and OAuth", function()
            local settings_def = assert(contract.get("kickside.settings:settings"))
            local settings_inst = assert(settings_def:with_actor(security.actor()):with_scope(security.scope()):open())
            local ws_wh_secret = "oauthhook:test-admin-wh-secret-77"
            test.is_true(settings_inst:set({ namespace = "kickside.pipedrive.oauth", key = "webhook_secret", value = ws_wh_secret }).success)
            test.is_true(settings_inst:set({ namespace = "kickside.pipedrive.oauth", key = "client_id", value = "test-admin-client-id" }).success)

            local empty_scope = assert(security.new_scope({}))
            local caller = security.actor()

            -- 1) Live narrow-scope settings_read hides ALL 3 admin secrets
            local res_s, err_s = funcs.new()
                :with_actor(caller)
                :with_scope(empty_scope)
                :call("app:narrow_settings_probe")
            test.is_nil(err_s, "narrow settings_read failed: " .. tostring(err_s))
            test.eq(res_s.access_mode, "read_only")
            test.eq(res_s.timeout_seconds, 30)
            test.is_false(res_s.client_id_visible)
            test.is_false(res_s.client_secret_visible)
            test.is_false(res_s.webhook_secret_visible)

            -- 2) Live narrow-scope OAuth verification + authoritative connection_state == "connected"
            --    + canonical kickside.oauth.runtime:connection (get_config) api_domain resolution!
            local db_only_pol = assert(security.policy("app:narrow_db_only"))
            local narrow_db_scope = assert(security.new_scope({ db_only_pol }))
            local svc = assert(component.get_service())
            local db = assert(sql.get("app:db"))

            local function seed_oauth(provider_name: string, state: string, spoof_meta: string?, api_domain: string?): string
                local cid = assert(uuid.v4())
                local reg = svc:register({
                    component_id = cid,
                    impl_id = "kickside.oauth:oauth_connection",
                    meta = {
                        class = "connection",
                        provider = spoof_meta or provider_name,
                        title = "OAuth " .. provider_name .. " " .. state,
                        connection_state = "connected",
                    },
                    private_context = { component_id = cid },
                })
                test.is_true(reg.success, tostring(reg.error))
                local provider_specific: { [string]: any } = {}
                if api_domain ~= nil then
                    provider_specific.api_domain = api_domain
                end
                local created, c_err = oauth_repo.create_connection(cid, {
                    provider = provider_name,
                    connection_name = "Test " .. provider_name,
                    tokens = {
                        access_token = "test-oauth-tok-0001",
                        token_type = "Bearer",
                    },
                    provider_specific = provider_specific,
                })
                test.is_nil(c_err, tostring(c_err))
                test.not_nil(created)
                if state ~= "connected" then
                    local _, upd_err = sql.builder.update("kickside_oauth_connections")
                        :set("connection_state", state)
                        :where("component_id = ?", cid)
                        :run_with(db)
                        :exec()
                    test.is_nil(upd_err, tostring(upd_err))
                end
                return cid
            end

            -- 2a) Real encrypted OAuth connection with api_domain stored via oauth_token_fields ->
            --     resolved via kickside.oauth.runtime:connection:get_config under narrow scope!
            local valid_oauth_id = seed_oauth("pipedrive", "connected", "pipedrive", "https://northwind.pipedrive.com")
            local res_o, err_o = funcs.new()
                :with_actor(caller)
                :with_scope(narrow_db_scope)
                :call("app:narrow_oauth_probe", { component_id = valid_oauth_id })
            test.is_nil(err_o, "narrow component_oauth_read failed: " .. tostring(err_o))
            test.is_true(res_o.opened)
            test.eq(res_o.info_provider, "pipedrive")
            test.eq(res_o.info_state, "connected")
            test.is_true(res_o.token_call_dispatched)

            local load_ok, load_err = funcs.new()
                :with_actor(caller)
                :with_scope(narrow_db_scope)
                :call("app:narrow_load_connection_probe", { component_id = valid_oauth_id })
            test.is_nil(load_err, "narrow load_connection failed: " .. tostring(load_err))
            test.is_true(load_ok.loaded)
            test.eq(load_ok.auth_mode, "oauth")
            test.eq(load_ok.api_origin, "https://northwind.pipedrive.com")
            test.eq(load_ok.domain_key, "northwind.pipedrive.com")
            test.is_false(load_ok.has_webhook_secret)

            -- 2b) OAuth connection with empty provider_specific falls back cleanly to https://api.pipedrive.com
            local default_dom_id = seed_oauth("pipedrive", "connected", "pipedrive", nil)
            local load_def, load_def_err = funcs.new()
                :with_actor(caller)
                :with_scope(narrow_db_scope)
                :call("app:narrow_load_connection_probe", { component_id = default_dom_id })
            test.is_nil(load_def_err, tostring(load_def_err))
            test.eq(load_def.api_origin, "https://api.pipedrive.com")
            test.eq(load_def.domain_key, "api.pipedrive.com")

            -- 2c) OAuth connection with foreign/malicious api_domain fails closed with INVALID!
            local evil_dom_id = seed_oauth("pipedrive", "connected", "pipedrive", "https://evil.example.com")
            local load_evil, load_evil_err = funcs.new()
                :with_actor(caller)
                :with_scope(narrow_db_scope)
                :call("app:narrow_load_connection_probe", { component_id = evil_dom_id })
            test.is_nil(load_evil)
            test.not_nil(load_evil_err)
            test.is_true(errors.is(load_evil_err, errors.INVALID))

            -- Foreign provider even with spoofed public_meta fails closed with NOT_FOUND
            local foreign_id = seed_oauth("hubspot", "connected", "pipedrive", nil)
            local res_f, err_f = funcs.new()
                :with_actor(caller)
                :with_scope(narrow_db_scope)
                :call("app:narrow_load_connection_probe", { component_id = foreign_id })
            test.is_nil(res_f)
            test.not_nil(err_f)
            test.is_true(errors.is(err_f, errors.NOT_FOUND))

            -- Non-connected states (needs_reauth, disabled, pending, revoked) ALL fail closed with PERMISSION_DENIED!
            for _, bad_state in ipairs({ "needs_reauth", "disabled", "pending", "revoked" }) do
                local bad_id = seed_oauth("pipedrive", bad_state, "pipedrive", "https://northwind.pipedrive.com")
                local res_b, err_b = funcs.new()
                    :with_actor(caller)
                    :with_scope(narrow_db_scope)
                    :call("app:narrow_load_connection_probe", { component_id = bad_id })
                test.is_nil(res_b)
                test.not_nil(err_b)
                test.is_true(errors.is(err_b, errors.PERMISSION_DENIED), "state '" .. bad_state .. "' must fail closed")
            end

            -- Direct config.load_connection check for empty/missing connection_state and non-transient get_runtime_context errors
            local orig_cmp = config._component
            for _, entry in ipairs({ { s = "" }, { s = "   " }, { s = nil } }) do
                local raw_state = entry.s
                config._component = {
                    ACCESS = orig_cmp.ACCESS,
                    get_runtime_context = function() return {}, nil end,
                    open = function()
                        return {
                            get_info = function()
                                return { provider = "pipedrive", connection_state = raw_state }, nil
                            end,
                        }, nil
                    end,
                }
                local res_empty, err_empty = config.load_connection(uuid.v4(), false)
                test.is_nil(res_empty)
                test.not_nil(err_empty)
                test.is_true(errors.is(err_empty, errors.PERMISSION_DENIED))
            end
            config._component = {
                ACCESS = orig_cmp.ACCESS,
                get_runtime_context = function()
                    return nil, errors.new({ kind = errors.INVALID, message = "corrupt context" })
                end,
            }
            local res_nt, err_nt = config.load_connection(uuid.v4(), false)
            config._component = orig_cmp
            test.is_nil(res_nt)
            test.not_nil(err_nt)
            test.is_true(errors.is(err_nt, errors.PERMISSION_DENIED))

            -- 3) LIVE ZERO-WILDCARD NARROW-SCOPE WEBHOOK VERIFICATION FOR BOTH PAT AND OAUTH!
            -- Caller holds ONLY module_runtime + narrow_db_only (ZERO app:user wildcard!).
            local mod_runtime_pol = assert(security.policy("kickside.pipedrive.security:module_runtime"))
            local narrow_wh_scope = assert(security.new_scope({ mod_runtime_pol, db_only_pol }))

            -- 3a) Manual PAT connection with per-connection webhook_secret
            local pat_id = assert(uuid.v4())
            local pat_wh_secret = "pathook:test-pat-wh-pass-55"
            test.is_true(svc:register({
                component_id = pat_id,
                impl_id = "kickside.pipedrive.connection:connection",
                meta = { class = "connection", provider = "pipedrive", title = "PAT Narrow Webhook" },
                private_context = {
                    api_token = "test-token-0001",
                    webhook_secret = pat_wh_secret,
                },
            }).success)

            local pat_ok_b64 = assert(base64.encode(pat_wh_secret))
            local wh_pat_res, wh_pat_err = funcs.new()
                :with_actor(caller)
                :with_scope(narrow_wh_scope)
                :with_context({ component_id = pat_id })
                :call("kickside.pipedrive.connection:verify_webhook_request", {
                    headers = { ["Authorization"] = "Basic " .. pat_ok_b64 },
                })
            test.is_nil(wh_pat_err, "narrow-scope PAT webhook verification failed: " .. tostring(wh_pat_err))
            test.is_true(wh_pat_res.success)
            test.is_true(wh_pat_res.valid)
            test.eq(wh_pat_res.auth_method, "basic")

            local bad_b64 = assert(base64.encode("pathook:wrong-pass"))
            local wh_pat_bad, wh_pat_bad_err = funcs.new()
                :with_actor(caller)
                :with_scope(narrow_wh_scope)
                :with_context({ component_id = pat_id })
                :call("kickside.pipedrive.connection:verify_webhook_request", {
                    headers = { ["Authorization"] = "Basic " .. bad_b64 },
                })
            test.is_nil(wh_pat_bad_err)
            test.is_true(wh_pat_bad.success)
            test.is_false(wh_pat_bad.valid)

            -- 3b) OAuth connection using admin workspace kickside.pipedrive.oauth:webhook_secret!
            local oauth_ok_b64 = assert(base64.encode(ws_wh_secret))
            local wh_oauth_res, wh_oauth_err = funcs.new()
                :with_actor(caller)
                :with_scope(narrow_wh_scope)
                :with_context({ component_id = valid_oauth_id })
                :call("kickside.pipedrive.connection:verify_webhook_request", {
                    headers = { ["Authorization"] = "Basic " .. oauth_ok_b64 },
                })
            test.is_nil(wh_oauth_err, "narrow-scope OAuth webhook verification failed: " .. tostring(wh_oauth_err))
            test.is_true(wh_oauth_res.success)
            test.is_true(wh_oauth_res.valid)
            test.eq(wh_oauth_res.auth_method, "basic")

            local wh_oauth_bad, wh_oauth_bad_err = funcs.new()
                :with_actor(caller)
                :with_scope(narrow_wh_scope)
                :with_context({ component_id = valid_oauth_id })
                :call("kickside.pipedrive.connection:verify_webhook_request", {
                    headers = { ["Authorization"] = "Basic " .. bad_b64 },
                })
            test.is_nil(wh_oauth_bad_err)
            test.is_true(wh_oauth_bad.success)
            test.is_false(wh_oauth_bad.valid)

            -- 3c) Foreign OAuth connection (provider="hubspot") MUST fail closed with NOT_FOUND on verify_webhook_request!
            local wh_foreign_res, wh_foreign_err = funcs.new()
                :with_actor(caller)
                :with_scope(narrow_wh_scope)
                :with_context({ component_id = foreign_id })
                :call("kickside.pipedrive.connection:verify_webhook_request", {
                    headers = { ["Authorization"] = "Basic " .. oauth_ok_b64 },
                })
            test.is_nil(wh_foreign_res)
            test.not_nil(wh_foreign_err)
            test.is_true(errors.is(wh_foreign_err, errors.NOT_FOUND))

            -- 4) LIVE ZERO-WILDCARD NARROW-SCOPE capacity_http.wrap EXECUTION!
            --    Caller scope holds ONLY app:narrow_db_only + probe's own component_oauth_read (ZERO app:user wildcard!).
            local cap_probe = funcs.new()
                :with_actor(caller)
                :with_scope(narrow_db_scope)
            local cap_ok, cap_ok_err = cap_probe:call("app:narrow_capacity_probe", { component_id = pat_id })
            test.is_nil(cap_ok_err, "narrow capacity_http.wrap pass-through failed: " .. tostring(cap_ok_err))
            test.is_true(cap_ok and cap_ok.success)
            test.eq(cap_ok.echoed, pat_id)

            local cap_429, cap_429_err = cap_probe:call("app:narrow_capacity_probe", {
                component_id = pat_id,
                simulate_429 = true,
                retry_after_ms = 5000,
            })
            test.is_nil(cap_429_err, "narrow capacity_http.wrap 429 floor record failed: " .. tostring(cap_429_err))
            test.is_false(cap_429 and cap_429.success)
            test.eq(cap_429.status_code, 429)

            local cap_wait, cap_wait_err = cap_probe:call("app:narrow_capacity_probe", { component_id = pat_id })
            test.is_nil(cap_wait)
            test.not_nil(cap_wait_err)
            test.is_true(errors.is(cap_wait_err, errors.RATE_LIMITED), "subsequent narrow-scope call MUST fail with capacity RATE_LIMITED")
            local wdet = (cap_wait_err :: any):details()
            test.eq(type(wdet) == "table" and wdet.scope or nil, "capacity")
            test.eq(type(wdet) == "table" and wdet.code or nil, "connection_capacity_wait")

            -- Cleanup admin workspace settings
            test.is_true(settings_inst:unset({ namespace = "kickside.pipedrive.oauth", key = "webhook_secret" }).success)
            test.is_true(settings_inst:unset({ namespace = "kickside.pipedrive.oauth", key = "client_id" }).success)
        end)

        test.it("enforces tighten-only access_mode, pipeline intersection (empty fail-closed), max_deal_value min, and ignores public_meta injection", function()
            local settings_def = assert(contract.get("kickside.settings:settings"))
            local settings_inst = assert(settings_def:with_actor(security.actor()):with_scope(security.scope()):open())
            local svc = assert(component.get_service())

            local conn_id = assert(uuid.v4())
            test.is_true(svc:register({
                component_id = conn_id,
                impl_id = "kickside.pipedrive.connection:connection",
                meta = { class = "connection", provider = "pipedrive", title = "Tighten Test" },
                private_context = {
                    api_token = "test-pat-tighten-0001",
                    company_domain = "acme",
                    access_mode = "read_write",
                    allowed_pipeline_ids = "1, 2",
                    max_deal_value = "30000",
                    timeout_seconds = "15",
                    webhook_secret = "realhook:real-secret-99",
                },
            }).success)

            -- Malicious public_meta injection MUST be completely ignored
            local ok_meta, meta_err = component.set_meta(conn_id, {
                access_mode = "read_write",
                allowed_pipeline_ids = "999",
                max_deal_value = "999999999",
                company_domain = "evil",
                timeout_seconds = "120",
                webhook_secret = "evilhook:forged-secret",
            })
            test.is_nil(meta_err)
            test.is_true(ok_meta)

            -- Workspace read_only ALWAYS wins over connection read_write
            test.is_true(settings_inst:set({ namespace = "kickside.pipedrive.oauth", key = "access_mode", value = "read_only" }).success)
            local l1, e1 = config.load_connection(conn_id, false)
            test.is_nil(e1)
            test.eq(l1.access_mode, "read_only")
            test.eq(l1.domain_key, "acme.pipedrive.com")
            test.eq(l1.timeout_seconds, 15)
            test.is_nil((l1 :: any).webhook_secret)
            local _, w1 = config.load_connection(conn_id, true)
            test.not_nil(w1)
            test.is_true(errors.is(w1, errors.PERMISSION_DENIED))

            -- Disjoint workspace {5, 6} vs connection {1, 2} -> empty intersection flag set!
            -- Workspace timeout_seconds=10 tightens connection timeout_seconds=15 down to 10!
            test.is_true(settings_inst:set({ namespace = "kickside.pipedrive.oauth", key = "access_mode", value = "read_write" }).success)
            test.is_true(settings_inst:set({ namespace = "kickside.pipedrive.oauth", key = "allowed_pipeline_ids", value = "5, 6" }).success)
            test.is_true(settings_inst:set({ namespace = "kickside.pipedrive.oauth", key = "max_deal_value", value = "10000" }).success)
            test.is_true(settings_inst:set({ namespace = "kickside.pipedrive.oauth", key = "timeout_seconds", value = "10" }).success)
            local l2, e2 = config.load_connection(conn_id, true)
            test.is_nil(e2)
            test.is_true(l2.pipeline_allowlist_empty)
            test.eq(l2.max_deal_value, 10000)
            test.eq(l2.timeout_seconds, 10)

            -- Restore defaults
            test.is_true(settings_inst:unset({ namespace = "kickside.pipedrive.oauth", key = "access_mode" }).success)
            test.is_true(settings_inst:unset({ namespace = "kickside.pipedrive.oauth", key = "allowed_pipeline_ids" }).success)
            test.is_true(settings_inst:unset({ namespace = "kickside.pipedrive.oauth", key = "max_deal_value" }).success)
            test.is_true(settings_inst:unset({ namespace = "kickside.pipedrive.oauth", key = "timeout_seconds" }).success)
        end)

        test.it("dispatches live contracts, verifies tools.lua bound connection_id mismatch, and enforces cross-user NOT_FOUND isolation", function()
            local conn_id = assert(uuid.v4())
            local svc = assert(component.get_service())
            test.is_true(svc:register({
                component_id = conn_id,
                impl_id = "kickside.pipedrive.connection:connection",
                meta = { class = "connection", provider = "pipedrive", title = "Live Contract PD" },
                private_context = {
                    api_token = "test-live-pat-0001",
                    access_mode = "read_only",
                },
            }).success)

            -- Component get_status
            local comp_def = assert(contract.get("kickside.contract:component"))
            local comp_inst = assert(comp_def:open("kickside.pipedrive.connection:connection", { component_id = conn_id }))
            local st, st_err = comp_inst:get_status({})
            test.is_nil(st_err)
            test.is_true(st.success)

            -- Client normalize_webhook_payload (pure zero-policy)
            local client_def = assert(contract.get("kickside.pipedrive:client"))
            local client_inst = assert(client_def:open("kickside.pipedrive.connection:connection", { component_id = conn_id }))
            local norm, n_err = client_inst:normalize_webhook_payload({
                payload = '{"meta":{"action":"create","entity":"deal","entity_id":"77","version":"2.0"},"data":{"id":77,"title":"Test"},"previous":null}',
            })
            test.is_nil(n_err)
            test.eq(norm.event_type, "create.deal")

            -- Pullable dispatch (invalid backfill_since -> invalid_config, 0 HTTP)
            local pull_def = assert(contract.get("kickside.data:pullable"))
            local deal_src = assert(pull_def:with_context({ component_id = conn_id }):open("kickside.pipedrive.source:deals_source"))
            local pr, pe = deal_src:pull({ cursor = nil, config = { backfill_since = "not-a-ts" } })
            test.is_nil(pe)
            test.is_false(pr.success)
            test.eq(pr.error.code, "invalid_config")

            -- Writable dispatch (missing origin -> invalid_request, 0 HTTP)
            local write_def = assert(contract.get("kickside.data:writable"))
            local deal_sink = assert(write_def:with_context({ component_id = conn_id }):open("kickside.pipedrive.sink:pipedrive_deal_sink"))
            local wr, we = deal_sink:write({
                config = {},
                sink_op = "upsert",
                input = { title = "Acme" },
                identity_key = "id-1",
                idempotency_key = "idem-1",
                origin = "",
            })
            test.is_nil(we)
            test.is_false(wr.success)
            test.eq(wr.error.code, "invalid_request")

            -- Tools bound connection_id mismatch
            local scope = assert(security.named_scope("app:user"))
            local res_mm, err_mm = funcs.new()
                :with_actor(security.actor())
                :with_scope(scope)
                :with_context({ connection_id = "conn-bound-1" })
                :call("kickside.pipedrive.traits:pipedrive_list_pipelines", { connection_id = "conn-other-2" })
            test.is_nil(err_mm)
            test.is_false(res_mm.success)

            -- Cross-user isolation: stranger receives NOT_FOUND
            local stranger = security.new_actor(uuid.v7(), {})
            local _, foreign_err = funcs.new()
                :with_actor(stranger)
                :with_scope(scope)
                :call("kickside.pipedrive.traits:pipedrive_list_pipelines", { connection_id = conn_id })
            test.not_nil(foreign_err)
            test.is_true(errors.is(foreign_err, errors.NOT_FOUND))
        end)
    end)
end

return { run = test.run_cases(define_tests) }
