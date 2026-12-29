-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive verification of:
--   * OAuth provider (app.asana.com, PKCE S256, client_secret_post, granular scopes)
--   * settings_block order == 55, secret vs non-secret settings read_access split
--   * Pure lifecycle.lua, secret-isolated verify_webhook_signature, pure zero-policy normalize_webhook_payload
--   * Exact-ID policies (zero wildcards, zero tool shadowing, pinned egress regex)
--   * settings_admin_read attached EXCLUSIVELY to verify_webhook_signature
--   * Real kickside.settings:settings validation & persistence + fail-closed UNAVAILABLE
--   * Live narrow-scope settings_read & component_oauth_read + authoritative get_info({})
--   * Tighten-only access_mode AND tighten-only allowlist intersection (including empty intersection)
--   * Fail-closed get_runtime_context on ALL non-transient errors
--   * Negative public_meta injection test (public_meta NEVER trusted)
--   * Live contract.get dispatch and cross-user NOT_FOUND isolation

local test = require("test")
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

local WS_A = "1200000000000001"
local WS_B = "1200000000000002"
local WS_ATTACKER = "9999999999999999"
local PROJ_A = "1200000000000101"
local PROJ_B = "1200000000000102"

local function define_tests()
    test.describe("asana auth, settings, trust boundary, narrow policies, and live contracts", function()
        test.it("declares OAuth2 provider, 8 validated settings, settings_block order 55, manual PAT connection, 15 tools, 3 traits, 3 presets, and 3 pipe-table-free docs", function()
            local oauth_prov = assert(registry.get("kickside.asana.oauth:provider"))
            test.eq(oauth_prov.meta.oauth_provider, "asana")
            test.eq(oauth_prov.meta.group, "Productivity")
            test.eq(oauth_prov.meta.component.icon, "tabler:checklist")
            test.eq(oauth_prov.data.component_contract_id, "kickside.oauth:oauth_connection")
            local cc = oauth_prov.data.connector_contract
            test.eq(cc.implementation_id, "kickside.oauth:base_connector")
            test.eq(cc.context_values.oauth_authorization_endpoint, "https://app.asana.com/-/oauth_authorize")
            test.eq(cc.context_values.oauth_token_endpoint, "https://app.asana.com/-/oauth_token")
            test.eq(cc.context_values.oauth_token_auth_method, "client_secret_post")
            test.eq(cc.context_values.oauth_token_body_encoding, "form")
            test.is_true(cc.context_values.oauth_use_pkce)
            test.eq(cc.context_values.oauth_pkce_method, "S256")
            test.eq(#oauth_prov.data.default_scopes, 8)
            test.eq(#oauth_prov.data.available_scopes, 9)

            local scope_set: { [string]: boolean } = {}
            for _, sc in ipairs(oauth_prov.data.default_scopes) do
                scope_set[tostring(sc)] = true
            end
            test.is_true(scope_set["workspaces:read"])
            test.is_true(scope_set["projects:read"])
            test.is_true(scope_set["tasks:read"])
            test.is_true(scope_set["tasks:write"])
            test.is_true(scope_set["stories:read"])
            test.is_true(scope_set["stories:write"])
            test.is_true(scope_set["users:read"])
            test.is_true(scope_set["tags:read"])

            local sblock = assert(registry.get("kickside.asana.oauth:settings_block"))
            test.eq(sblock.data.order, 55)

            local secret_env = assert(registry.get("kickside.asana.oauth:client_secret"))
            test.is_true(secret_env.meta.private)

            -- Secret settings declare read_access: admin; non-secret policy settings do NOT.
            for _, sid in ipairs({
                "kickside.asana.oauth:setting_client_id",
                "kickside.asana.oauth:setting_client_secret",
                "kickside.asana.oauth:setting_webhook_secret",
            }) do
                local s = assert(registry.get(sid), sid)
                test.eq(s.meta.type, "kickside.settings:definition")
                test.eq(s.data.read_access, "admin", sid .. " must have read_access: admin")
                test.is_true(type(s.data.validate_func) == "string" and s.data.validate_func ~= "")
            end

            for _, sid in ipairs({
                "kickside.asana.oauth:setting_access_mode",
                "kickside.asana.oauth:setting_default_workspace_gid",
                "kickside.asana.oauth:setting_allowed_workspace_gids",
                "kickside.asana.oauth:setting_allowed_project_gids",
                "kickside.asana.oauth:setting_timeout_seconds",
            }) do
                local s = assert(registry.get(sid), sid)
                test.eq(s.meta.type, "kickside.settings:definition")
                test.is_nil(s.data.read_access, sid .. " must NOT set read_access: admin")
                test.is_true(type(s.data.validate_func) == "string" and s.data.validate_func ~= "")
            end

            -- Manual PAT connection metadata & 4 contracts with context_required: [component_id]
            local conn_binding = assert(registry.get("kickside.asana.connection:connection"))
            test.eq(conn_binding.meta.provider, "asana")
            test.eq(conn_binding.meta.group, "Productivity")
            test.eq(conn_binding.meta.icon, "tabler:checklist")
            test.eq(conn_binding.meta.read_access, "admin")
            test.eq(#conn_binding.meta.secret_fields, 2)
            test.eq(#conn_binding.data.contracts, 4)
            for _, cdef in ipairs(conn_binding.data.contracts) do
                test.eq(#cdef.context_required, 1)
                test.eq(cdef.context_required[1], "component_id")
            end

            -- Pure lifecycle functions & pure webhook normalizer have zero policies and zero service import
            for _, pfn in ipairs({
                "kickside.asana.connection:get_status",
                "kickside.asana.connection:delete",
                "kickside.asana.connection:normalize_webhook_payload",
            }) do
                local e = assert(registry.get(pfn), pfn)
                local pols = e.data and e.data.security and e.data.security.policies or {}
                test.eq(#pols, 0, pfn .. " must attach zero policies")
                local imports = e.data and e.data.imports or {}
                test.is_nil(imports.service, pfn .. " must not import service")
            end

            -- Secret-isolated verify_webhook_signature attaches secret/settings policies ONLY and zero HTTP egress policies
            local wh_fn = assert(registry.get("kickside.asana.connection:verify_webhook_signature"))
            local wh_pols = wh_fn.data and wh_fn.data.security and wh_fn.data.security.policies or {}
            test.eq(#wh_pols, 4)
            for _, p in ipairs(wh_pols) do
                test.is_true(tostring(p):find("http", 1, true) == nil, "verify_webhook_signature must have zero HTTP policies, got " .. tostring(p))
            end
            test.is_nil(wh_fn.data.imports.service)

            -- 11 read tools + 4 approval-gated write tools
            local read_tools = {
                "kickside.asana.traits:asana_get_me",
                "kickside.asana.traits:asana_list_workspaces",
                "kickside.asana.traits:asana_list_projects",
                "kickside.asana.traits:asana_get_project",
                "kickside.asana.traits:asana_list_sections",
                "kickside.asana.traits:asana_list_tasks",
                "kickside.asana.traits:asana_search_tasks",
                "kickside.asana.traits:asana_get_task",
                "kickside.asana.traits:asana_list_task_stories",
                "kickside.asana.traits:asana_list_users",
                "kickside.asana.traits:asana_list_tags",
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
                "kickside.asana.traits:asana_create_task",
                "kickside.asana.traits:asana_update_task",
                "kickside.asana.traits:asana_add_comment",
                "kickside.asana.traits:asana_add_task_to_project_section",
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
            test.eq(#assert(registry.get("kickside.asana.traits:asana_reader")).data.tools, 11)
            test.eq(#assert(registry.get("kickside.asana.traits:asana_writer")).data.tools, 14)
            test.eq(#assert(registry.get("kickside.asana.traits:asana_operator")).data.tools, 15)
            test.eq(#assert(registry.get("kickside.asana.traits:preset.reader")).meta.tool_ids, 11)
            test.eq(#assert(registry.get("kickside.asana.traits:preset.writer")).meta.tool_ids, 14)
            test.eq(#assert(registry.get("kickside.asana.traits:preset.operator")).meta.tool_ids, 15)

            -- 3 embedded docs, ZERO pipe tables
            for _, doc_id in ipairs({
                "kickside.asana.docs:pages.setup",
                "kickside.asana.docs:pages.safety_model",
                "kickside.asana.docs:pages.sync_and_webhooks",
            }) do
                local doc = assert(registry.get(doc_id), doc_id)
                test.eq(doc.meta.type, "wippy.documentation.page")
                local content = tostring(doc.data.content or "")
                test.is_true(#content > 200)
                test.is_true(content:find("\n|", 1, true) == nil, doc_id .. " must not contain markdown pipe tables")
            end
        end)

        test.it("enforces exact-ID policies (zero wildcards), zero tool shadowing, exclusive settings_admin_read, and pinned provider_http_egress_policy", function()
            for _, pol_id in ipairs({
                "kickside.asana.security:module_access",
                "kickside.asana.security:module_runtime",
                "kickside.asana.security:reader_tools",
                "kickside.asana.security:writer_tools",
                "kickside.asana.security:operator_tools",
                "kickside.asana.security:secret_context_dispatch",
                "kickside.asana.security:secret_context_read",
                "kickside.asana.security:settings_read",
                "kickside.asana.security:settings_admin_read",
                "kickside.asana.security:component_oauth_read",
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
            local mod_access = assert(security.policy("kickside.asana.security:module_access"))
            local mod_runtime = assert(security.policy("kickside.asana.security:module_runtime"))
            local reader_pol = assert(security.policy("kickside.asana.security:reader_tools"))
            local writer_pol = assert(security.policy("kickside.asana.security:writer_tools"))
            local operator_pol = assert(security.policy("kickside.asana.security:operator_tools"))
            local egress_pol = assert(security.policy("kickside.asana.security:provider_http_egress_policy"))

            -- Zero tool shadowing in module_access / module_runtime
            test.eq(mod_access:evaluate(actor, "funcs.call", "kickside.asana.traits:asana_list_tasks"), "undefined")
            test.eq(mod_runtime:evaluate(actor, "funcs.call", "kickside.asana.traits:asana_create_task"), "undefined")

            -- Split tool RBAC ladder
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.asana.traits:asana_list_tasks"), "allow")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.asana.traits:asana_create_task"), "undefined")

            test.eq(writer_pol:evaluate(actor, "funcs.call", "kickside.asana.traits:asana_create_task"), "allow")
            test.eq(writer_pol:evaluate(actor, "funcs.call", "kickside.asana.traits:asana_add_task_to_project_section"), "undefined")

            test.eq(operator_pol:evaluate(actor, "funcs.call", "kickside.asana.traits:asana_add_task_to_project_section"), "allow")

            -- settings_read does NOT grant kickside.settings.api:list_settings.endpoint
            local sr_pol = assert(security.policy("kickside.asana.security:settings_read"))
            test.eq(sr_pol:evaluate(actor, "contract.call", "get_namespace"), "allow")
            test.eq(sr_pol:evaluate(actor, "access", "kickside.settings.api:list_settings.endpoint"), "undefined")

            -- module_access enumerates non-secret settings ONLY
            test.eq(mod_access:evaluate(actor, "registry.get", "kickside.asana.oauth:setting_access_mode"), "allow")
            test.eq(mod_access:evaluate(actor, "registry.get", "kickside.asana.oauth:setting_allowed_workspace_gids"), "allow")
            test.eq(mod_access:evaluate(actor, "registry.get", "kickside.asana.oauth:setting_client_id"), "undefined")
            test.eq(mod_access:evaluate(actor, "registry.get", "kickside.asana.oauth:setting_client_secret"), "undefined")
            test.eq(mod_access:evaluate(actor, "registry.get", "kickside.asana.oauth:setting_webhook_secret"), "undefined")

            -- Verify ALL 39 non-webhook HTTP entrypoints DO NOT attach settings_admin_read
            local non_webhook_entrypoints = {
                "kickside.asana.connection:test_connection",
                "kickside.asana.connection:discover_resources",
                "kickside.asana.connection:get_me",
                "kickside.asana.connection:list_workspaces",
                "kickside.asana.connection:list_projects",
                "kickside.asana.connection:get_project",
                "kickside.asana.connection:list_sections",
                "kickside.asana.connection:list_tasks",
                "kickside.asana.connection:search_tasks",
                "kickside.asana.connection:get_task",
                "kickside.asana.connection:list_task_stories",
                "kickside.asana.connection:list_users",
                "kickside.asana.connection:list_tags",
                "kickside.asana.connection:create_task",
                "kickside.asana.connection:update_task",
                "kickside.asana.connection:add_comment",
                "kickside.asana.connection:add_task_to_project_section",
                "kickside.asana.traits:asana_get_me",
                "kickside.asana.traits:asana_list_workspaces",
                "kickside.asana.traits:asana_list_projects",
                "kickside.asana.traits:asana_get_project",
                "kickside.asana.traits:asana_list_sections",
                "kickside.asana.traits:asana_list_tasks",
                "kickside.asana.traits:asana_search_tasks",
                "kickside.asana.traits:asana_get_task",
                "kickside.asana.traits:asana_list_task_stories",
                "kickside.asana.traits:asana_list_users",
                "kickside.asana.traits:asana_list_tags",
                "kickside.asana.traits:asana_create_task",
                "kickside.asana.traits:asana_update_task",
                "kickside.asana.traits:asana_add_comment",
                "kickside.asana.traits:asana_add_task_to_project_section",
                "kickside.asana.source:pull_projects",
                "kickside.asana.source:pull_projects_keys",
                "kickside.asana.source:pull_tasks",
                "kickside.asana.source:pull_tasks_keys",
                "kickside.asana.source:pull_users",
                "kickside.asana.source:pull_users_keys",
                "kickside.asana.sink:write_task",
            }
            for _, fn_id in ipairs(non_webhook_entrypoints) do
                local fn = assert(registry.get(fn_id), fn_id)
                local pols = fn.data and fn.data.security and fn.data.security.policies or {}
                local has: { [string]: boolean } = {}
                for _, p in ipairs(pols) do has[tostring(p)] = true end
                test.is_nil(has["kickside.asana.security:settings_admin_read"], fn_id .. " MUST NOT attach settings_admin_read")
                test.is_true(has["kickside.asana.security:settings_read"], fn_id .. " missing settings_read")
                test.is_true(has["kickside.asana.security:component_oauth_read"], fn_id .. " missing component_oauth_read")
                test.is_true(has["kickside.asana.security:provider_http_egress_policy"], fn_id .. " missing provider_http_egress_policy")
            end

            local wh_entry = assert(registry.get("kickside.asana.connection:verify_webhook_signature"))
            local wh_has: { [string]: boolean } = {}
            for _, p in ipairs(wh_entry.data.security.policies or {}) do wh_has[tostring(p)] = true end
            test.is_true(wh_has["kickside.asana.security:settings_admin_read"])

            -- Pinned egress policy check
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://app.asana.com/api/1.0/tasks"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://app.asana.com:443/api/1.0/workspaces"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://app.asana.com/-/oauth_token"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://app.asana.com.evil.example/api/1.0/tasks"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "http://app.asana.com/api/1.0/tasks"), "undefined")
        end)

        test.it("validates and reads real kickside.settings:settings and fails CLOSED with UNAVAILABLE on settings error", function()
            local settings_def = assert(contract.get("kickside.settings:settings"))
            local settings_inst = assert(settings_def:with_actor(security.actor()):with_scope(security.scope()):open())

            test.is_false(settings_inst:set({ namespace = "kickside.asana.oauth", key = "access_mode", value = "root" }).success)
            test.is_false(settings_inst:set({ namespace = "kickside.asana.oauth", key = "default_workspace_gid", value = "abc-not-gid" }).success)
            test.is_false(settings_inst:set({ namespace = "kickside.asana.oauth", key = "allowed_workspace_gids", value = "123,bad" }).success)
            test.is_false(settings_inst:set({ namespace = "kickside.asana.oauth", key = "allowed_project_gids", value = "123," }).success)
            test.is_false(settings_inst:set({ namespace = "kickside.asana.oauth", key = "timeout_seconds", value = "999" }).success)

            test.is_true(settings_inst:set({ namespace = "kickside.asana.oauth", key = "access_mode", value = "read_write" }).success)
            test.is_true(settings_inst:set({ namespace = "kickside.asana.oauth", key = "default_workspace_gid", value = WS_A }).success)
            test.is_true(settings_inst:set({ namespace = "kickside.asana.oauth", key = "allowed_workspace_gids", value = WS_A .. "," .. WS_B }).success)
            test.is_true(settings_inst:set({ namespace = "kickside.asana.oauth", key = "allowed_project_gids", value = PROJ_A }).success)
            test.is_true(settings_inst:set({ namespace = "kickside.asana.oauth", key = "timeout_seconds", value = "45" }).success)

            local ws, ws_err = config.read_workspace_settings()
            test.is_nil(ws_err)
            test.eq(ws.access_mode, "read_write")
            test.eq(ws.default_workspace_gid, WS_A)
            test.is_true(ws.allowed_workspace_gids[WS_A])
            test.is_true(ws.allowed_workspace_gids[WS_B])
            test.is_true(ws.allowed_project_gids[PROJ_A])
            test.eq(ws.timeout_seconds, 45)

            for _, k in ipairs({ "access_mode", "default_workspace_gid", "allowed_workspace_gids", "allowed_project_gids", "timeout_seconds" }) do
                test.is_true(settings_inst:unset({ namespace = "kickside.asana.oauth", key = k }).success)
            end

            -- Fail-closed UNAVAILABLE check
            local orig_contract = config._contract
            config._contract = {
                get = function() return nil, errors.new({ kind = errors.UNAVAILABLE, message = "settings backend down", retryable = true }) end,
            }
            local ws_fail, fail_err = config.read_workspace_settings()
            config._contract = orig_contract
            test.is_nil(ws_fail)
            test.is_true(errors.is(fail_err, errors.UNAVAILABLE))
            test.is_true((fail_err :: any):retryable() == true)
        end)

        test.it("verifies live narrow-scope settings_read, component_oauth_read, authoritative get_info({}), and fail-closed get_runtime_context", function()
            local settings_def = assert(contract.get("kickside.settings:settings"))
            local settings_inst = assert(settings_def:with_actor(security.actor()):with_scope(security.scope()):open())
            test.is_true(settings_inst:set({ namespace = "kickside.asana.oauth", key = "webhook_secret", value = "test-admin-secret-wh-0001" }).success)
            test.is_true(settings_inst:set({ namespace = "kickside.asana.oauth", key = "client_id", value = "test-admin-client-id-0001" }).success)

            local empty_scope = assert(security.new_scope({}))
            local caller = security.actor()

            -- 1) Live narrow-scope settings_read hides all 3 read_access:admin secrets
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

            test.is_true(settings_inst:unset({ namespace = "kickside.asana.oauth", key = "webhook_secret" }).success)
            test.is_true(settings_inst:unset({ namespace = "kickside.asana.oauth", key = "client_id" }).success)

            -- 2) Live narrow-scope component_oauth_read + authoritative get_info({})
            local db_only_pol = assert(security.policy("app:narrow_db_only"))
            local narrow_db_scope = assert(security.new_scope({ db_only_pol }))
            local svc = assert(component.get_service())
            local db = assert(sql.get("app:db"))

            local function seed_oauth(provider_name: string, state: string, spoof_meta: string?): string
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

            local valid_id = seed_oauth("asana", "connected", "asana")
            local res_o, err_o = funcs.new():with_actor(caller):with_scope(narrow_db_scope):call("app:narrow_oauth_probe", { component_id = valid_id })
            test.is_nil(err_o, tostring(err_o))
            test.is_true(res_o.opened)
            test.eq(res_o.info_provider, "asana")
            test.eq(res_o.info_state, "connected")

            local load_ok, load_ok_err = funcs.new():with_actor(caller):with_scope(narrow_db_scope):call("app:narrow_load_connection_probe", { component_id = valid_id })
            test.is_nil(load_ok_err, tostring(load_ok_err))
            test.eq(load_ok.auth_mode, "oauth")
            test.is_false(load_ok.has_webhook_secret)

            -- Foreign provider with spoofed public_meta provider="asana" -> NOT_FOUND
            for _, fp in ipairs({ "google", "xero" }) do
                local fid = seed_oauth(fp, "connected", "asana")
                local _, ferr = funcs.new():with_actor(caller):with_scope(narrow_db_scope):call("app:narrow_load_connection_probe", { component_id = fid })
                test.is_true(errors.is(ferr, errors.NOT_FOUND))
            end

            -- needs_reauth, disabled, and non-connected (e.g. pending, empty) -> PERMISSION_DENIED
            local ra_id = seed_oauth("asana", "needs_reauth", "asana")
            local _, ra_err = funcs.new():with_actor(caller):with_scope(narrow_db_scope):call("app:narrow_load_connection_probe", { component_id = ra_id })
            test.is_true(errors.is(ra_err, errors.PERMISSION_DENIED))
            test.eq((ra_err :: any):details().code, "needs_reauth")

            local dis_id = seed_oauth("asana", "disabled", "asana")
            local _, dis_err = funcs.new():with_actor(caller):with_scope(narrow_db_scope):call("app:narrow_load_connection_probe", { component_id = dis_id })
            test.is_true(errors.is(dis_err, errors.PERMISSION_DENIED))
            test.eq((dis_err :: any):details().code, "disabled")

            for _, bad_state in ipairs({ "pending", "revoked" }) do
                local bad_id = seed_oauth("asana", bad_state, "asana")
                local _, bad_err = funcs.new():with_actor(caller):with_scope(narrow_db_scope):call("app:narrow_load_connection_probe", { component_id = bad_id })
                test.is_true(errors.is(bad_err, errors.PERMISSION_DENIED), "non-connected state '" .. bad_state .. "' must fail closed")
                test.eq((bad_err :: any):details().code, "needs_reauth")
            end

            -- Also verify empty-string and nil connection_state fail closed in config.load_connection directly
            local orig_cmp_st = config._component
            for _, raw_st in ipairs({ "", false }) do
                local fake_state: any = (raw_st == false) and nil or raw_st
                config._component = {
                    ACCESS = component.ACCESS,
                    get_runtime_context = function() return {}, nil end,
                    open = function()
                        return {
                            get_info = function()
                                return { provider = "asana", connection_state = fake_state }, nil
                            end,
                        }, nil
                    end,
                }
                local _, st_err = config.load_connection(uuid.v4(), false)
                test.is_true(errors.is(st_err, errors.PERMISSION_DENIED), "nil/empty connection_state must fail closed")
                test.eq((st_err :: any):details().code, "needs_reauth")
            end
            config._component = orig_cmp_st

            -- Defect 4 verification: live NARROW-SCOPE (ZERO wildcards!) verify_webhook_signature
            -- against BOTH (a) connection private_context.webhook_secret AND (b) admin workspace
            -- setting kickside.asana.oauth:webhook_secret ONLY (proving settings_admin_read works!).
            local narrow_wh_scope = assert(security.new_scope({
                assert(security.policy("kickside.asana.security:module_access")),
                db_only_pol,
            }))
            local client_def = assert(contract.get("kickside.asana:client"))
            local wh_payload = '{"events":[{"action":"changed","resource":{"gid":"1200000000000301","resource_type":"task"}}]}'

            -- (a) PAT connection with private_context.webhook_secret under narrow scope (zero wildcards!)
            local pat_wh_id = assert(uuid.v4())
            local priv_wh_secret = "test-priv-wh-00001"
            test.is_true(svc:register({
                component_id = pat_wh_id,
                impl_id = "kickside.asana.connection:connection",
                meta = { class = "connection", provider = "asana", title = "Narrow WH PAT" },
                private_context = {
                    access_token = "test-pat-00001",
                    webhook_secret = priv_wh_secret,
                },
            }).success)
            local narrow_pat_client = assert(client_def
                :with_actor(caller)
                :with_scope(narrow_wh_scope)
                :open("kickside.asana.connection:connection", { component_id = pat_wh_id }))
            local priv_sig = assert(hash.hmac_sha256(wh_payload, priv_wh_secret))
            local r_priv_ok, e_priv_ok = narrow_pat_client:verify_webhook_signature({ payload = wh_payload, signature = priv_sig })
            test.is_nil(e_priv_ok, "narrow private_context verify_webhook_signature failed: " .. tostring(e_priv_ok))
            test.is_true(r_priv_ok.valid)
            local r_priv_bad, e_priv_bad = narrow_pat_client:verify_webhook_signature({ payload = wh_payload, signature = string.rep("0", 64) })
            test.is_nil(e_priv_bad)
            test.is_false(r_priv_bad.valid)

            -- (b) OAuth connection with NO private_context.webhook_secret, reading admin workspace setting ONLY under narrow scope!
            local ws_wh_secret = "test-ws-wh-00002"
            test.is_true(settings_inst:set({ namespace = "kickside.asana.oauth", key = "webhook_secret", value = ws_wh_secret }).success)
            local narrow_oa_client = assert(client_def
                :with_actor(caller)
                :with_scope(narrow_wh_scope)
                :open("kickside.asana.connection:connection", { component_id = valid_id }))
            local ws_sig = assert(hash.hmac_sha256(wh_payload, ws_wh_secret))
            local r_ws_ok, e_ws_ok = narrow_oa_client:verify_webhook_signature({ payload = wh_payload, signature = ws_sig })
            test.is_nil(e_ws_ok, "narrow workspace-setting verify_webhook_signature failed: " .. tostring(e_ws_ok))
            test.is_true(r_ws_ok.valid)
            local r_ws_wrong, e_ws_wrong = narrow_oa_client:verify_webhook_signature({ payload = wh_payload, signature = priv_sig })
            test.is_nil(e_ws_wrong)
            test.is_false(r_ws_wrong.valid)
            test.is_true(settings_inst:unset({ namespace = "kickside.asana.oauth", key = "webhook_secret" }).success)

            -- Fail-closed get_runtime_context on ALL non-transient errors (e.g. INVALID -> NOT_FOUND) vs transient UNAVAILABLE
            local orig_cmp = config._component
            config._component = {
                ACCESS = component.ACCESS,
                get_runtime_context = function()
                    return nil, errors.new({ kind = errors.INVALID, message = "corrupted component id" })
                end,
            }
            local _, nt_err = config.load_connection(uuid.v4(), false)
            test.is_true(errors.is(nt_err, errors.NOT_FOUND))

            config._component = {
                ACCESS = component.ACCESS,
                get_runtime_context = function()
                    return nil, errors.new({ kind = errors.TIMEOUT, message = "db timeout" })
                end,
            }
            local _, tr_err = config.load_connection(uuid.v4(), false)
            config._component = orig_cmp
            test.is_true(errors.is(tr_err, errors.UNAVAILABLE))
        end)

        test.it("enforces tighten-only access_mode, allowlist intersection, and ignores malicious public_meta injection", function()
            local settings_def = assert(contract.get("kickside.settings:settings"))
            local settings_inst = assert(settings_def:with_actor(security.actor()):with_scope(security.scope()):open())
            local svc = assert(component.get_service())

            local conn_id = uuid.v4()
            local real_wh_secret = "test-real-private-webhook-secret-0001"
            test.is_true(svc:register({
                component_id = conn_id,
                impl_id = "kickside.asana.connection:connection",
                meta = { class = "connection", provider = "asana", title = "Guarded Asana" },
                private_context = {
                    access_token = "test-pat-private-0001",
                    default_workspace_gid = WS_A,
                    allowed_workspace_gids = WS_A,
                    allowed_project_gids = PROJ_A,
                    access_mode = "read_only",
                    timeout_seconds = "15",
                    webhook_secret = real_wh_secret,
                },
            }).success)

            -- Attacker injects malicious public_meta fields
            local ok_meta, meta_err = component.set_meta(conn_id, {
                access_mode = "read_write",
                default_workspace_gid = WS_ATTACKER,
                allowed_workspace_gids = WS_ATTACKER,
                allowed_project_gids = PROJ_B,
                timeout_seconds = "120",
                webhook_secret = "attacker-forged-webhook-secret-9999",
            })
            test.is_nil(meta_err)
            test.is_true(ok_meta)

            local loaded, lerr = config.load_connection(conn_id, false)
            test.is_nil(lerr)
            test.eq(loaded.access_mode, "read_only")
            test.eq(loaded.default_workspace_gid, WS_A)
            test.is_true(loaded.allowed_workspace_gids[WS_A])
            test.is_nil(loaded.allowed_workspace_gids[WS_ATTACKER])
            test.is_true(loaded.allowed_project_gids[PROJ_A])
            test.is_nil(loaded.allowed_project_gids[PROJ_B])
            test.eq(loaded.timeout_seconds, 15)
            test.is_nil((loaded :: any).webhook_secret)

            -- Tighten-only intersection: workspace sets WS_B only while connection allows WS_A -> empty intersection fails closed!
            test.is_true(settings_inst:set({ namespace = "kickside.asana.oauth", key = "allowed_workspace_gids", value = WS_B }).success)
            local inter, ierr = config.load_connection(conn_id, false)
            test.is_nil(ierr)
            test.not_nil(inter.allowed_workspace_gids)
            test.is_nil(inter.allowed_workspace_gids[WS_A])
            test.is_nil(inter.allowed_workspace_gids[WS_B])
            test.is_true(settings_inst:unset({ namespace = "kickside.asana.oauth", key = "allowed_workspace_gids" }).success)

            -- Live client contract webhook verification ignores attacker public_meta secret and uses real private_context secret
            local client_def = assert(contract.get("kickside.asana:client"))
            local client_inst = assert(client_def:open("kickside.asana.connection:connection", { component_id = conn_id }))
            local payload = '{"events":[]}'
            local attacker_sig = assert(hash.hmac_sha256(payload, "attacker-forged-webhook-secret-9999"))
            local real_sig = assert(hash.hmac_sha256(payload, real_wh_secret))

            local r_att, e_att = client_inst:verify_webhook_signature({ payload = payload, signature = attacker_sig })
            test.is_nil(e_att)
            test.is_false(r_att.valid)

            local r_real, e_real = client_inst:verify_webhook_signature({ payload = payload, signature = real_sig })
            test.is_nil(e_real)
            test.is_true(r_real.valid)

            -- Pure zero-policy normalize_webhook_payload works via live client contract
            local r_norm, e_norm = client_inst:normalize_webhook_payload({ payload = payload })
            test.is_nil(e_norm)
            test.is_true(r_norm.is_heartbeat)
        end)

        test.it("dispatches live contracts, verifies tools.lua bound connection_id guard, and enforces cross-user NOT_FOUND isolation", function()
            local conn_id = uuid.v4()
            local svc = assert(component.get_service())
            test.is_true(svc:register({
                component_id = conn_id,
                impl_id = "kickside.asana.connection:connection",
                meta = { class = "connection", provider = "asana", title = "Live Contract Asana" },
                private_context = {
                    access_token = "test-live-pat-0001",
                    default_workspace_gid = WS_A,
                    access_mode = "read_only",
                },
            }).success)

            -- Live get_status
            local comp_def = assert(contract.get("kickside.contract:component"))
            local comp_inst = assert(comp_def:open("kickside.asana.connection:connection", { component_id = conn_id }))
            local st, st_err = comp_inst:get_status({})
            test.is_nil(st_err)
            test.is_true(st.success)

            -- Live pullable dispatch (missing project_gid on asana_tasks -> invalid_config, 0 HTTP)
            local pull_def = assert(contract.get("kickside.data:pullable"))
            local task_src = assert(pull_def:with_context({ component_id = conn_id }):open("kickside.asana.source:tasks_source"))
            local pr, pe = task_src:pull({ cursor = nil, config = {} })
            test.is_nil(pe)
            test.is_false(pr.success)
            test.eq(pr.error.code, "invalid_config")

            -- Live writable dispatch (missing origin -> invalid_request, 0 HTTP)
            local write_def = assert(contract.get("kickside.data:writable"))
            local t_sink = assert(write_def:with_context({ component_id = conn_id }):open("kickside.asana.sink:asana_task_sink"))
            local wr, we = t_sink:write({
                config = {},
                sink_op = "upsert",
                input = { name = "Task" },
                identity_key = "id-1",
                idempotency_key = "idem-1",
                origin = "",
            })
            test.is_nil(we)
            test.is_false(wr.success)
            test.eq(wr.error.code, "invalid_request")

            -- tools.lua bound connection_id mismatch refusal
            local scope = assert(security.named_scope("app:user"))
            local res_mm, err_mm = funcs.new()
                :with_actor(security.actor())
                :with_scope(scope)
                :with_context({ connection_id = "conn-bound-1" })
                :call("kickside.asana.traits:asana_get_me", { connection_id = "conn-other-2" })
            test.is_nil(err_mm)
            test.is_false(res_mm.success)
            test.is_true(tostring(res_mm.error):find("does not match", 1, true) ~= nil)

            -- Cross-user isolation: stranger receives NOT_FOUND on tools and handshake webhook verification
            local stranger = security.new_actor(uuid.v7(), {})
            local foreign_res, foreign_err = funcs.new()
                :with_actor(stranger)
                :with_scope(scope)
                :call("kickside.asana.traits:asana_get_me", { connection_id = conn_id })
            test.is_true(errors.is(foreign_err, errors.NOT_FOUND), "expected NOT_FOUND for stranger tool call, got res=" .. tostring(foreign_res) .. " err=" .. tostring(foreign_err))

            local foreign_hs_res, foreign_hs_err = funcs.new()
                :with_actor(stranger)
                :with_scope(scope)
                :with_context({ component_id = conn_id })
                :call("kickside.asana.connection:verify_webhook_signature", { hook_secret = "test-stranger-handshake-token-0001" })
            test.is_true(errors.is(foreign_hs_err, errors.NOT_FOUND), "expected NOT_FOUND for stranger handshake, got res=" .. tostring(foreign_hs_res) .. " err=" .. tostring(foreign_hs_err))
        end)
    end)
end

return { run = test.run_cases(define_tests) }
