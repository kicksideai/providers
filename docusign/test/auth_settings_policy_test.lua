-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Live registry, metadata, exact-ID policy, narrow-scope settings_read &
-- component_oauth_read, real kickside.settings:settings validation (with pcall
-- cleanup), negative spoofed public_meta & foreign-provider isolation, and live
-- contract.get dispatch tests across SQLite and PostgreSQL.

local test = require("test")
local base64 = require("base64")
local contract = require("contract")
local funcs = require("funcs")
local hash = require("hash")
local json = require("json")
local registry = require("registry")
local security = require("security")
local uuid = require("uuid")
local component = require("component")
local oauth_repo = require("oauth_repo")

local function define_tests()
    test.describe("docusign auth, settings, narrow policies, and live contracts", function()
        test.it("declares connection metadata, read_access admin, secret_fields, string credential_schema, and 4 contracts with context_required", function()
            local binding = assert(registry.get("kickside.docusign.connection:connection"))
            test.eq(binding.meta.provider, "docusign")
            test.eq(binding.meta.group, "Productivity")
            test.eq(binding.meta.icon, "tabler:writing-sign")
            test.eq(binding.meta.read_access, "admin")
            test.eq(#binding.meta.secret_fields, 2)
            local sec_names = {}
            for _, sf in ipairs(binding.meta.secret_fields) do
                sec_names[sf.path[1]] = true
            end
            test.is_true(sec_names.access_token)
            test.is_true(sec_names.connect_hmac_key)

            -- Verify all 4 contracts declare context_required: [component_id]
            local contracts = binding.data.contracts
            test.eq(#contracts, 4)
            local seen_contracts = {}
            for _, c in ipairs(contracts) do
                seen_contracts[c.contract] = true
                test.eq(#(c.context_required or {}), 1, c.contract .. " must require component_id")
                test.eq(c.context_required[1], "component_id")
            end
            test.is_true(seen_contracts["kickside.contract:component"])
            test.is_true(seen_contracts["kickside.connection:connection"])
            test.is_true(seen_contracts["kickside.contract:deletable"])
            test.is_true(seen_contracts["kickside.docusign:client"])

            -- Verify both Production (docusign) and Demo (docusign-demo) OAuth provider entries and private client_secret env
            local oauth_prov = assert(registry.get("kickside.docusign.oauth:provider"))
            test.eq(oauth_prov.meta.oauth_provider, "docusign")
            test.eq(oauth_prov.data.connector_contract.context_values.oauth_authorization_endpoint, "https://account.docusign.com/oauth/auth")
            test.eq(oauth_prov.data.connector_contract.context_values.oauth_token_endpoint, "https://account.docusign.com/oauth/token")
            test.eq(oauth_prov.data.connector_contract.context_values.oauth_client_id_env, "kickside.docusign.oauth:client_id")
            test.eq(oauth_prov.data.connector_contract.context_values.oauth_client_secret_env, "kickside.docusign.oauth:client_secret")
            test.eq(oauth_prov.data.connector_contract.context_values.oauth_client_id_setting, "kickside.docusign.oauth:client_id")
            test.eq(oauth_prov.data.connector_contract.context_values.oauth_client_secret_setting, "kickside.docusign.oauth:client_secret")
            test.eq(oauth_prov.data.connector_contract.context_values.oauth_token_auth_method, "client_secret_basic")
            test.eq(oauth_prov.data.connector_contract.context_values.oauth_token_body_encoding, "form")

            local oauth_demo = assert(registry.get("kickside.docusign.oauth:provider_demo"))
            test.eq(oauth_demo.meta.oauth_provider, "docusign-demo")
            test.eq(oauth_demo.data.connector_contract.context_values.oauth_authorization_endpoint, "https://account-d.docusign.com/oauth/auth")
            test.eq(oauth_demo.data.connector_contract.context_values.oauth_token_endpoint, "https://account-d.docusign.com/oauth/token")
            test.eq(oauth_demo.data.connector_contract.context_values.oauth_client_id_env, "kickside.docusign.oauth:demo_client_id")
            test.eq(oauth_demo.data.connector_contract.context_values.oauth_client_secret_env, "kickside.docusign.oauth:demo_client_secret")
            test.eq(oauth_demo.data.connector_contract.context_values.oauth_client_id_setting, "kickside.docusign.oauth:demo_client_id")
            test.eq(oauth_demo.data.connector_contract.context_values.oauth_client_secret_setting, "kickside.docusign.oauth:demo_client_secret")
            test.eq(oauth_demo.data.connector_contract.context_values.oauth_token_auth_method, "client_secret_basic")
            test.eq(oauth_demo.data.connector_contract.context_values.oauth_token_body_encoding, "form")

            for _, env_id in ipairs({
                "kickside.docusign.oauth:client_id",
                "kickside.docusign.oauth:client_secret",
                "kickside.docusign.oauth:demo_client_id",
                "kickside.docusign.oauth:demo_client_secret",
            }) do
                local env_entry = assert(registry.get(env_id), env_id)
                test.is_true(env_entry.meta.private, env_id .. " must declare meta.private: true")
            end
        end)

        test.it("exposes 7 read tools, 4 approval-gated write tools, 3 traits, 3 presets, and 3 pipe-table-free doc pages", function()
            local read_tools = {
                "kickside.docusign.traits:get_account_tool",
                "kickside.docusign.traits:list_templates_tool",
                "kickside.docusign.traits:get_template_tool",
                "kickside.docusign.traits:list_envelopes_tool",
                "kickside.docusign.traits:get_envelope_tool",
                "kickside.docusign.traits:list_recipients_tool",
                "kickside.docusign.traits:list_documents_tool",
            }
            for _, id in ipairs(read_tools) do
                local e = assert(registry.get(id), id)
                test.eq(e.meta.type, "tool")
                test.is_true(e.meta.public, id)
                test.eq(#e.meta.mcp.required_scopes, 1)
                test.eq(e.meta.mcp.required_scopes[1], "state.read")
                local schema = assert(json.decode(e.meta.input_schema))
                test.is_false(schema.additionalProperties, id .. " must forbid additionalProperties")
            end

            local write_tools = {
                "kickside.docusign.traits:create_envelope_from_template_tool",
                "kickside.docusign.traits:send_draft_envelope_tool",
                "kickside.docusign.traits:void_envelope_tool",
                "kickside.docusign.traits:resend_envelope_tool",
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
                local schema = assert(json.decode(e.meta.input_schema))
                test.is_false(schema.additionalProperties)
                local has_confirm = false
                for _, req in ipairs(schema.required or {}) do
                    if req == "confirm" then has_confirm = true end
                end
                test.is_true(has_confirm, id .. " must require confirm")
            end

            test.eq(#assert(registry.get("kickside.docusign.traits:docusign_reader")).data.tools, 7)
            test.eq(#assert(registry.get("kickside.docusign.traits:docusign_sender")).data.tools, 10)
            test.eq(#assert(registry.get("kickside.docusign.traits:docusign_operator")).data.tools, 11)
            test.eq(#assert(registry.get("kickside.docusign.traits:preset.reader")).meta.tool_ids, 7)
            test.eq(#assert(registry.get("kickside.docusign.traits:preset.sender")).meta.tool_ids, 10)
            test.eq(#assert(registry.get("kickside.docusign.traits:preset.operator")).meta.tool_ids, 11)

            for _, doc_id in ipairs({
                "kickside.docusign.docs:pages.setup",
                "kickside.docusign.docs:pages.safety_model",
                "kickside.docusign.docs:pages.envelopes_and_webhooks",
            }) do
                local doc = assert(registry.get(doc_id), doc_id)
                test.eq(doc.meta.type, "wippy.documentation.page")
                test.is_true(tostring(doc.data.path):sub(1, 20) == "connectors/docusign/")
                test.is_true(type(doc.data.content) == "string" and #doc.data.content > 200)
                -- Pipe-table-free check
                test.is_true(doc.data.content:find("\n|%s*[-:]+%s*|", 1) == nil, doc_id .. " must not contain markdown pipe tables")
            end
        end)

        test.it("enforces exact-ID policies, zero tool shadowing, egress regex pinning, pure lifecycle, and secret-isolated webhook", function()
            for _, pol_id in ipairs({
                "kickside.docusign.security:module_access",
                "kickside.docusign.security:module_runtime",
                "kickside.docusign.security:module_management",
                "kickside.docusign.security:reader_tools",
                "kickside.docusign.security:sender_tools",
                "kickside.docusign.security:operator_tools",
                "kickside.docusign.security:settings_read",
                "kickside.docusign.security:component_oauth_read",
            }) do
                local pol = assert(registry.get(pol_id), pol_id)
                local resources = pol.data.policy.resources
                test.is_true(#resources > 0)
                for _, res in ipairs(resources) do
                    test.is_true(tostring(res):find("*", 1, true) == nil, "wildcard forbidden in " .. pol_id .. ": " .. tostring(res))
                end
            end

            local actor = security.new_actor(uuid.v7(), {})
            local mod_access = assert(security.policy("kickside.docusign.security:module_access"))
            local mod_runtime = assert(security.policy("kickside.docusign.security:module_runtime"))
            local reader_pol = assert(security.policy("kickside.docusign.security:reader_tools"))
            local sender_pol = assert(security.policy("kickside.docusign.security:sender_tools"))
            local operator_pol = assert(security.policy("kickside.docusign.security:operator_tools"))
            local egress_pol = assert(security.policy("kickside.docusign.security:provider_http_egress_policy"))
            local deny_plain = assert(security.policy("kickside.docusign.security:deny_plain_http"))
            local deny_meta = assert(security.policy("kickside.docusign.security:deny_metadata_http"))

            -- Zero tool shadowing in module_access/module_runtime
            test.eq(mod_access:evaluate(actor, "funcs.call", "kickside.docusign.traits:get_account_tool"), "undefined")
            test.eq(mod_runtime:evaluate(actor, "funcs.call", "kickside.docusign.traits:void_envelope_tool"), "undefined")

            -- Split tool policies
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.docusign.traits:list_envelopes_tool"), "allow")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.docusign.traits:create_envelope_from_template_tool"), "undefined")
            test.eq(sender_pol:evaluate(actor, "funcs.call", "kickside.docusign.traits:create_envelope_from_template_tool"), "allow")
            test.eq(sender_pol:evaluate(actor, "funcs.call", "kickside.docusign.traits:send_draft_envelope_tool"), "allow")
            test.eq(sender_pol:evaluate(actor, "funcs.call", "kickside.docusign.traits:void_envelope_tool"), "undefined")
            test.eq(operator_pol:evaluate(actor, "funcs.call", "kickside.docusign.traits:void_envelope_tool"), "allow")

            -- Egress policy evaluation (anchored /oauth/userinfo$ and strict DNS label regex)
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://account.docusign.com/oauth/userinfo"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://account-d.docusign.com/oauth/userinfo"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://account.docusign.com/oauth/userinfo/extra"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://account.docusign.com/oauth/userinfo?x=1"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://na1.docusign.net/restapi/v2.1/accounts/acc-1/envelopes"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://a.docusign.net/restapi/v2.1/accounts/acc-1"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://demo.docusign.net:443/restapi/v2.1/accounts/acc-1"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://-bad.docusign.net/restapi/v2.1/accounts/acc-1"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://bad-.docusign.net/restapi/v2.1/accounts/acc-1"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://evil.example.com/restapi/v2.1/accounts/acc-1"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://na1.docusign.net.evil.com/restapi/v2.1/accounts/acc-1"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://account.docusign.com/oauth/token"), "undefined")
            test.eq(deny_plain:evaluate(actor, "http_client.request", "http://na1.docusign.net/restapi/v2.1/accounts/acc-1"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://169.254.169.254/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://[::ffff:100.100.100.200]/latest"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://[::ffff:6464:64c8]/latest"), "deny")

            -- secret_context_read targets connection + canonical kickside.oauth:oauth_connection
            local scr_pol = assert(security.policy("kickside.docusign.security:secret_context_read"))
            test.eq(scr_pol:evaluate(actor, "component.secrets.read", "kickside.docusign.connection:connection"), "allow")
            test.eq(scr_pol:evaluate(actor, "component.secrets.read", "kickside.oauth:oauth_connection"), "allow")
            test.eq(scr_pol:evaluate(actor, "component.secrets.read", "kickside.docusign.oauth:provider"), "undefined")
            test.eq(scr_pol:evaluate(actor, "component.secrets.read", "kickside.docusign.oauth:provider_demo"), "undefined")

            -- Pure lifecycle.lua: zero policies, zero service import
            for _, fn_id in ipairs({ "kickside.docusign.connection:get_status", "kickside.docusign.connection:delete" }) do
                local fn = assert(registry.get(fn_id), fn_id)
                local pols = fn.data and fn.data.security and fn.data.security.policies or {}
                test.eq(#pols, 0, fn_id .. " must have zero security policies")
                test.is_nil(fn.data.imports.service, fn_id .. " must not import service")
            end

            -- Secret-isolated verify_webhook_signature: zero HTTP egress policies!
            local vwh = assert(registry.get("kickside.docusign.connection:verify_webhook_signature"))
            for _, p in ipairs(vwh.data.security.policies or {}) do
                test.is_true(tostring(p):find("http", 1, true) == nil, "verify_webhook_signature must have zero HTTP policies, found: " .. tostring(p))
            end

            -- Pure metadata-only normalize_webhook_payload: zero policies, zero service import
            local nwh = assert(registry.get("kickside.docusign.connection:normalize_webhook_payload"))
            local nwh_pols = nwh.data and nwh.data.security and nwh.data.security.policies or {}
            test.eq(#nwh_pols, 0)
            test.is_nil(nwh.data.imports.service)
        end)

        test.it("validates ALL 11 workspace settings through real kickside.settings:settings with pcall cleanup and live narrow-scope settings_read", function()
            local settings_def = assert(contract.get("kickside.settings:settings"))
            local admin_actor = security.actor()
            local admin_scope = security.scope()
            local admin_settings = assert(settings_def:with_actor(admin_actor):with_scope(admin_scope):open())

            local ns = "kickside.docusign.oauth"
            local all_keys = {
                "client_id", "client_secret", "demo_client_id", "demo_client_secret",
                "default_account_id", "demo_default_account_id",
                "access_mode", "allowed_recipient_domains", "timeout_seconds",
                "connect_hmac_key", "demo_connect_hmac_key",
            }
            -- Verify every declared setting has an explicit validate_func
            for _, name in ipairs({
                "setting_client_id", "setting_client_secret",
                "setting_demo_client_id", "setting_demo_client_secret",
                "setting_default_account_id", "setting_demo_default_account_id",
                "setting_access_mode", "setting_allowed_recipient_domains",
                "setting_timeout_seconds", "setting_connect_hmac_key", "setting_demo_connect_hmac_key",
            }) do
                local def_entry = assert(registry.get("kickside.docusign.oauth:" .. name), name)
                test.is_true(type(def_entry.data.validate_func) == "string" and def_entry.data.validate_func ~= "", name .. " missing validate_func")
            end

            local ok, test_err = pcall(function()
                -- Reject invalid values on every single setting
                test.is_false(admin_settings:set({ namespace = ns, key = "access_mode", value = "superadmin" }).success)
                test.is_false(admin_settings:set({ namespace = ns, key = "timeout_seconds", value = 2 }).success)
                test.is_false(admin_settings:set({ namespace = ns, key = "timeout_seconds", value = 500 }).success)
                test.is_false(admin_settings:set({ namespace = ns, key = "default_account_id", value = "../bad" }).success)
                test.is_false(admin_settings:set({ namespace = ns, key = "demo_default_account_id", value = "../bad-demo" }).success)
                test.is_false(admin_settings:set({ namespace = ns, key = "allowed_recipient_domains", value = "not_a_domain" }).success)
                test.is_false(admin_settings:set({ namespace = ns, key = "client_id", value = "has spaces" }).success)
                test.is_false(admin_settings:set({ namespace = ns, key = "client_secret", value = "has\nnewline" }).success)
                test.is_false(admin_settings:set({ namespace = ns, key = "demo_client_id", value = "demo spaces" }).success)
                test.is_false(admin_settings:set({ namespace = ns, key = "demo_client_secret", value = "demo\nnewline" }).success)
                test.is_false(admin_settings:set({ namespace = ns, key = "connect_hmac_key", value = "bad\r\nkey" }).success)
                test.is_false(admin_settings:set({ namespace = ns, key = "demo_connect_hmac_key", value = "bad\r\ndemo-key" }).success)

                -- Accept valid values
                test.is_true(admin_settings:set({ namespace = ns, key = "access_mode", value = "read_write" }).success)
                test.is_true(admin_settings:set({ namespace = ns, key = "timeout_seconds", value = 30 }).success)
                test.is_true(admin_settings:set({ namespace = ns, key = "default_account_id", value = "acc-live-123" }).success)
                test.is_true(admin_settings:set({ namespace = ns, key = "demo_default_account_id", value = "acc-demo-456" }).success)
                test.is_true(admin_settings:set({ namespace = ns, key = "demo_client_id", value = "demo-integration-key-1" }).success)
                test.is_true(admin_settings:set({ namespace = ns, key = "demo_client_secret", value = "demo-secret-key-1" }).success)
                test.is_true(admin_settings:set({ namespace = ns, key = "allowed_recipient_domains", value = "acme.com, partners.acme.com" }).success)
                test.is_true(admin_settings:set({ namespace = ns, key = "connect_hmac_key", value = "hmac-live-secret-1234" }).success)
                test.is_true(admin_settings:set({ namespace = ns, key = "demo_connect_hmac_key", value = "hmac-demo-secret-5678" }).success)

                -- LIVE narrow-scope test for kickside.docusign.security:settings_read (ZERO wildcards!)
                local narrow_actor = security.new_actor(uuid.v7(), {})
                local narrow_read_scope = assert(security.new_scope({
                    assert(security.policy("kickside.docusign.security:settings_read")),
                }))
                local narrow_settings, open_err = settings_def:with_actor(narrow_actor):with_scope(narrow_read_scope):open()
                test.is_nil(open_err)
                local ns_res, ns_err = narrow_settings:get_namespace({ namespace = ns })
                test.is_nil(ns_err)
                test.is_true(ns_res.success)
                test.eq(ns_res.values.access_mode, "read_write")
                test.eq(ns_res.values.timeout_seconds, 30)
                test.eq(ns_res.values.default_account_id, "acc-live-123")
                test.eq(ns_res.values.demo_default_account_id, "acc-demo-456")
                test.eq(ns_res.values.allowed_recipient_domains, "acme.com, partners.acme.com")
                -- Without settings_admin_read, admin secrets are NOT exposed!
                test.is_nil(ns_res.values.connect_hmac_key)
                test.is_nil(ns_res.values.demo_connect_hmac_key)
                test.is_nil(ns_res.values.demo_client_id)
                test.is_nil(ns_res.values.demo_client_secret)

                -- With settings_admin_read added, both connect_hmac_key and demo_connect_hmac_key ARE readable
                local narrow_wh_scope = assert(security.new_scope({
                    assert(security.policy("kickside.docusign.security:settings_read")),
                    assert(security.policy("kickside.docusign.security:settings_admin_read")),
                }))
                local wh_settings = assert(settings_def:with_actor(narrow_actor):with_scope(narrow_wh_scope):open())
                local wh_res, wh_err = wh_settings:get_namespace({ namespace = ns })
                test.is_nil(wh_err)
                test.is_true(wh_res.success)
                test.eq(wh_res.values.connect_hmac_key, "hmac-live-secret-1234")
                test.eq(wh_res.values.demo_connect_hmac_key, "hmac-demo-secret-5678")
            end)

            -- Always restore settings defaults via pcall cleanup
            for _, k in ipairs(all_keys) do
                pcall(function() admin_settings:unset({ namespace = ns, key = k }) end)
            end
            if not ok then error(test_err) end
        end)

        test.it("verifies live narrow-scope component_oauth_read, spoofed public_meta rejection, and live contract.get dispatch", function()
            local owner_actor = security.actor()
            local svc = assert(component.get_service())

            -- 1. Register a real manual DocuSign connection and test live contract.get dispatch
            local manual_id = uuid.v4()
            local wh_secret = "ds-connect-live-hmac-" .. uuid.v4()
            local reg = svc:register({
                component_id = manual_id,
                impl_id = "kickside.docusign.connection:connection",
                meta = { class = "connection", provider = "docusign", title = "Live Manual DocuSign" },
                private_context = {
                    access_token = "ds_live_manual_token_001",
                    account_id = "acc-live-1",
                    base_uri = "https://na1.docusign.net",
                    access_mode = "read_only",
                    connect_hmac_key = wh_secret,
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            -- Live contract.get for kickside.docusign:client
            local client_def = assert(contract.get("kickside.docusign:client"))
            local client_inst, c_err = client_def:open("kickside.docusign.connection:connection", { component_id = manual_id })
            test.is_nil(c_err)

            local payload = '{"event":"envelope-sent","data":{"accountId":"acc-live-1","envelopeId":"env-live-1","envelopeSummary":{"status":"sent"}}}'
            local sig_b64 = base64.encode(assert(hash.hmac_sha256(payload, wh_secret, true)))
            local vres, verr = client_inst:verify_webhook_signature({
                payload = payload,
                headers = { ["X-DocuSign-Signature-1"] = sig_b64 },
            })
            test.is_nil(verr)
            test.is_true(vres.valid)

            local nres, nerr = client_inst:normalize_webhook_payload({ payload = payload })
            test.is_nil(nerr)
            test.eq(nres.envelope_id, "env-live-1")

            -- Write refused on read_only connection even if caller tries to spoof public_meta.access_mode = "read_write"!
            local sm_ok, sm_err = component.set_meta(manual_id, {
                access_mode = "read_write",
                account_id = "spoofed-acc",
                base_uri = "https://evil.example.com",
            })
            test.is_true(sm_ok, "set_meta failed: " .. tostring(sm_err))
            local _, ro_err = client_inst:void_envelope({
                envelope_id = "env-live-1",
                voided_reason = "Should fail read_only",
                confirm = true,
            })
            test.not_nil(ro_err, "void_envelope on read_only must error")
            test.is_true(errors.is(ro_err, errors.PERMISSION_DENIED), "expected PERMISSION_DENIED, got: " .. tostring(ro_err))

            -- Pure lifecycle get_status via kickside.connection:connection
            local conn_def = assert(contract.get("kickside.connection:connection"))
            local conn_inst = assert(conn_def:open("kickside.docusign.connection:connection", { component_id = manual_id }))
            local st_res, st_err = conn_inst:get_status({})
            test.is_nil(st_err, "get_status error: " .. tostring(st_err))
            test.is_true(st_res.success, "get_status success false")

            -- Live contract.get for kickside.data:pullable (envelopes + templates) and kickside.data:writable
            local pull_def = assert(contract.get("kickside.data:pullable"))
            local env_src = assert(pull_def:with_context({ component_id = manual_id }):open("kickside.docusign.source:envelopes_source"))
            local bad_env_pull, bep_err = env_src:pull({ cursor = nil, config = { backfill_since = "not-a-timestamp" } })
            test.is_nil(bep_err, "env pull err: " .. tostring(bep_err))
            test.is_false(bad_env_pull.success, "expected invalid_config on bad backfill_since")
            test.eq(bad_env_pull.error.code, "invalid_config")

            local tpl_src = assert(pull_def:with_context({ component_id = manual_id }):open("kickside.docusign.source:templates_source"))
            local bad_tpl_pull, btp_err = tpl_src:pull({ cursor = nil, config = { folder_ids = "   " } })
            test.is_nil(btp_err, "tpl pull err: " .. tostring(btp_err))
            test.is_false(bad_tpl_pull.success, "expected invalid_config on whitespace folder_ids")
            test.eq(bad_tpl_pull.error.code, "invalid_config")

            local write_def = assert(contract.get("kickside.data:writable"))
            local env_sink = assert(write_def:open("kickside.docusign.sink:docusign_envelope_sink"))
            local bad_sink, bs_err = env_sink:write({
                origin = "",
                identity_key = "k1",
                idempotency_key = "idem1",
                config = { connection_id = manual_id },
                input = { template_roles = {} },
            })
            test.is_nil(bs_err, "sink write err: " .. tostring(bs_err))
            test.is_false(bad_sink.success, "expected invalid_request on empty origin")
            test.eq(bad_sink.error.code, "invalid_request")

            -- 2. Spoofed public_meta on a foreign component (impl_id = app:foreign_component) MUST be rejected as NOT_FOUND
            local spoof_id = uuid.v4()
            local spoof_reg = svc:register({
                component_id = spoof_id,
                impl_id = "app:foreign_component",
                meta = {
                    class = "connection",
                    provider = "docusign",
                    connection_state = "connected",
                    access_mode = "read_write",
                    title = "Spoofed Foreign",
                },
                private_context = {
                    access_token = "spoofed-token",
                    account_id = "acc-spoof",
                    base_uri = "https://na1.docusign.net",
                },
            })
            test.is_true(spoof_reg.success, "spoof register failed: " .. tostring(spoof_reg.error))
            local _, spoof_err = funcs.new():call("kickside.docusign.traits:get_account_tool", {
                connection_id = spoof_id,
            })
            test.not_nil(spoof_err, "spoofed foreign component must error")
            test.is_true(errors.is(spoof_err, errors.NOT_FOUND), "expected NOT_FOUND for spoofed foreign component, got: " .. tostring(spoof_err))

            -- 3. Unauthenticated & foreign-actor isolation
            local stranger_exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(assert(security.new_scope({ assert(security.policy("app:user")) })))
            local _, str_err = stranger_exec:call("kickside.docusign.traits:get_account_tool", {
                connection_id = manual_id,
            })
            test.not_nil(str_err, "stranger access must error")
            test.is_true(errors.is(str_err, errors.NOT_FOUND), "expected NOT_FOUND for stranger, got: " .. tostring(str_err))

            -- 4. Real OAuth connection + LIVE narrow-scope component_oauth_read test!
            local oauth_id = uuid.v4()
            local future_exp = os.time() + 3600
            local _, o_create_err = oauth_repo.create_connection(oauth_id, {
                provider = "docusign",
                connection_name = "Live OAuth DocuSign",
                connection_state = "connected",
                scopes_granted = "signature extended",
                expires_at = future_exp,
                tokens = {
                    access_token = "ds_live_oauth_token_999",
                    refresh_token = "ds_live_refresh_token_999",
                },
            })
            test.is_nil(o_create_err, "oauth_repo create error: " .. tostring(o_create_err))
            local o_reg = svc:register({
                component_id = oauth_id,
                impl_id = "kickside.oauth:oauth_connection",
                meta = { class = "connection", oauth_connection = true, provider = "docusign", title = "Live OAuth DocuSign" },
                private_context = {},
            })
            test.is_true(o_reg.success, "oauth register failed: " .. tostring(o_reg.error))

            -- Test component_oauth_read under a narrow ZERO-WILDCARD scope (exact component_oauth_read + host app:db read)!
            local narrow_oauth_scope = assert(security.new_scope({
                assert(security.policy("kickside.docusign.security:component_oauth_read")),
                assert(security.policy("app:test_db_read")),
            }))
            local cs_def = assert(contract.get("kickside.component:component_service"))
            local cs_inst, cs_open_err = cs_def:with_actor(owner_actor):with_scope(narrow_oauth_scope):open()
            test.is_nil(cs_open_err, "component_oauth_read must allow opening component_service: " .. tostring(cs_open_err))
            local ac_res, ac_err = cs_inst:get_access_context({
                component_id = oauth_id,
                access_mask = component.ACCESS.READ,
                include_context = false,
            })
            test.is_nil(ac_err, "component_oauth_read must allow get_access_context: " .. tostring(ac_err))
            test.is_true(ac_res.success, "get_access_context failed: " .. tostring(ac_res and ac_res.error))
            test.eq(ac_res.impl_id, "kickside.oauth:oauth_connection")

            local oauth_def = assert(contract.get("kickside.oauth:oauth_connection_contract"))
            local oauth_inst, oa_open_err = oauth_def:with_actor(owner_actor):with_scope(narrow_oauth_scope):open("kickside.oauth:oauth_connection", { component_id = oauth_id })
            test.is_nil(oa_open_err, "component_oauth_read must allow opening oauth_connection_contract: " .. tostring(oa_open_err))

            local info_res, info_err = oauth_inst:get_info({})
            test.is_nil(info_err, "component_oauth_read must allow get_info: " .. tostring(info_err))
            test.eq(info_res.provider, "docusign")
            test.eq(info_res.connection_state, "connected")

            local tok_res, tok_err = oauth_inst:get_access_token({})
            test.is_nil(tok_err, "component_oauth_read must allow get_access_token: " .. tostring(tok_err))
            test.is_true(tok_res.success, "get_access_token failed: " .. tostring(tok_res and tok_res.error))
            test.eq(tok_res.access_token, "ds_live_oauth_token_999")

            -- 5. Real foreign-provider OAuth connection with spoofed public_meta.provider = "docusign" MUST be rejected!
            local foreign_oauth_id = uuid.v4()
            local _, fo_err = oauth_repo.create_connection(foreign_oauth_id, {
                provider = "google",
                connection_name = "Actually Google",
                connection_state = "connected",
                expires_at = future_exp,
                tokens = { access_token = "goog_tok_123" },
            })
            test.is_nil(fo_err, "foreign oauth create error: " .. tostring(fo_err))
            local fo_reg = svc:register({
                component_id = foreign_oauth_id,
                impl_id = "kickside.oauth:oauth_connection",
                meta = { class = "connection", oauth_connection = true, provider = "docusign", title = "Spoofed OAuth" },
                private_context = {},
            })
            test.is_true(fo_reg.success, "foreign oauth register failed: " .. tostring(fo_reg.error))
            local _, fo_call_err = funcs.new():call("kickside.docusign.traits:get_account_tool", {
                connection_id = foreign_oauth_id,
            })
            test.not_nil(fo_call_err, "foreign OAuth connection must error")
            test.is_true(errors.is(fo_call_err, errors.NOT_FOUND), "expected NOT_FOUND for foreign OAuth, got: " .. tostring(fo_call_err))

            -- 6. LIVE OAuth webhook verification (connected + needs_reauth succeed via settings_admin_read; disabled rejected)
            --    AND live end-to-end narrow-scope tool/client calls + real capacity_http.wrap under narrow scope!
            local settings_def = assert(contract.get("kickside.settings:settings"))
            local admin_settings = assert(settings_def:with_actor(owner_actor):with_scope(security.scope()):open())
            local oauth_hmac = "ds-oauth-live-hmac-" .. uuid.v4()
            local demo_oauth_hmac = "ds-demo-oauth-live-hmac-" .. uuid.v4()

            local demo_oauth_id = uuid.v4()
            test.is_nil(select(2, oauth_repo.create_connection(demo_oauth_id, {
                provider = "docusign-demo",
                connection_name = "Live Demo OAuth",
                connection_state = "connected",
                scopes_granted = "signature extended",
                expires_at = future_exp,
                tokens = { access_token = "ds_live_demo_oauth_tok_888", refresh_token = "ds_demo_ref_888" },
            })))
            test.is_true(svc:register({
                component_id = demo_oauth_id,
                impl_id = "kickside.oauth:oauth_connection",
                meta = { class = "connection", oauth_connection = true, provider = "docusign-demo", title = "Live Demo OAuth" },
                private_context = {},
            }).success)

            local reauth_oauth_id = uuid.v4()
            test.is_nil(select(2, oauth_repo.create_connection(reauth_oauth_id, {
                provider = "docusign",
                connection_name = "Needs Reauth OAuth",
                connection_state = "needs_reauth",
                scopes_granted = "signature extended",
                expires_at = future_exp,
                tokens = { access_token = "ds_reauth_tok_777" },
            })))
            test.is_true(svc:register({
                component_id = reauth_oauth_id,
                impl_id = "kickside.oauth:oauth_connection",
                meta = { class = "connection", oauth_connection = true, provider = "docusign", title = "Needs Reauth OAuth" },
                private_context = {},
            }).success)

            local disabled_oauth_id = uuid.v4()
            test.is_nil(select(2, oauth_repo.create_connection(disabled_oauth_id, {
                provider = "docusign",
                connection_name = "Disabled OAuth",
                connection_state = "disabled",
                scopes_granted = "signature extended",
                expires_at = future_exp,
                tokens = { access_token = "ds_disabled_tok_666" },
            })))
            test.is_true(svc:register({
                component_id = disabled_oauth_id,
                impl_id = "kickside.oauth:oauth_connection",
                meta = { class = "connection", oauth_connection = true, provider = "docusign", title = "Disabled OAuth" },
                private_context = {},
            }).success)

            local live_ok, live_err = pcall(function()
                test.is_true(admin_settings:set({
                    namespace = "kickside.docusign.oauth",
                    key = "connect_hmac_key",
                    value = oauth_hmac,
                }).success)
                test.is_true(admin_settings:set({
                    namespace = "kickside.docusign.oauth",
                    key = "demo_connect_hmac_key",
                    value = demo_oauth_hmac,
                }).success)
                test.is_true(admin_settings:set({
                    namespace = "kickside.docusign.oauth",
                    key = "default_account_id",
                    value = "acc-live-prod",
                }).success)
                test.is_true(admin_settings:set({
                    namespace = "kickside.docusign.oauth",
                    key = "demo_default_account_id",
                    value = "acc-live-demo",
                }).success)

                -- Live narrow-scope verify_webhook_signature on real OAuth connection (ZERO wildcards!)
                -- Production uses connect_hmac_key and rejects demo_connect_hmac_key;
                -- Demo uses demo_connect_hmac_key and rejects connect_hmac_key.
                local narrow_wh_exec_scope = assert(security.new_scope({
                    assert(security.policy("kickside.docusign.security:module_access")),
                    assert(security.policy("app:test_db_read")),
                }))
                local wh_payload = '{"event":"envelope-completed","data":{"accountId":"acc-oauth-1","envelopeId":"env-oa-1","envelopeSummary":{"status":"completed"}}}'
                local wh_sig = base64.encode(assert(hash.hmac_sha256(wh_payload, oauth_hmac, true)))
                local demo_wh_sig = base64.encode(assert(hash.hmac_sha256(wh_payload, demo_oauth_hmac, true)))

                local oa_client_conn = assert(client_def
                    :with_actor(owner_actor)
                    :with_scope(narrow_wh_exec_scope)
                    :open("kickside.docusign.connection:connection", { component_id = oauth_id }))
                local oa_v, oa_verr = oa_client_conn:verify_webhook_signature({
                    payload = wh_payload,
                    headers = { ["X-DocuSign-Signature-1"] = wh_sig },
                })
                test.is_nil(oa_verr, "OAuth verify_webhook_signature failed: " .. tostring(oa_verr))
                test.is_true(oa_v.valid)

                -- Production connection MUST NOT validate a Demo HMAC signature!
                local oa_cross, oa_cross_err = oa_client_conn:verify_webhook_signature({
                    payload = wh_payload,
                    headers = { ["X-DocuSign-Signature-1"] = demo_wh_sig },
                })
                test.is_nil(oa_cross_err)
                test.is_false(oa_cross.valid, "production OAuth must reject demo HMAC signature")

                -- Demo OAuth connection validates demo_connect_hmac_key and rejects production connect_hmac_key!
                local demo_client_conn = assert(client_def
                    :with_actor(owner_actor)
                    :with_scope(narrow_wh_exec_scope)
                    :open("kickside.docusign.connection:connection", { component_id = demo_oauth_id }))
                local demo_v, demo_verr = demo_client_conn:verify_webhook_signature({
                    payload = wh_payload,
                    headers = { ["X-DocuSign-Signature-1"] = demo_wh_sig },
                })
                test.is_nil(demo_verr, "Demo OAuth verify_webhook_signature failed: " .. tostring(demo_verr))
                test.is_true(demo_v.valid)
                local demo_cross, demo_cross_err = demo_client_conn:verify_webhook_signature({
                    payload = wh_payload,
                    headers = { ["X-DocuSign-Signature-1"] = wh_sig },
                })
                test.is_nil(demo_cross_err)
                test.is_false(demo_cross.valid, "demo OAuth must reject production HMAC signature")

                -- Also succeeds on needs_reauth OAuth connection (HMAC check needs no OAuth token)
                local oa_reauth_client = assert(client_def
                    :with_actor(owner_actor)
                    :with_scope(narrow_wh_exec_scope)
                    :open("kickside.docusign.connection:connection", { component_id = reauth_oauth_id }))
                local reauth_v, reauth_verr = oa_reauth_client:verify_webhook_signature({
                    payload = wh_payload,
                    headers = { ["X-DocuSign-Signature-1"] = wh_sig },
                })
                test.is_nil(reauth_verr, "needs_reauth OAuth verify_webhook_signature failed: " .. tostring(reauth_verr))
                test.is_true(reauth_v.valid)

                -- Still rejects disabled OAuth connection
                local oa_dis_client = assert(client_def
                    :with_actor(owner_actor)
                    :with_scope(narrow_wh_exec_scope)
                    :open("kickside.docusign.connection:connection", { component_id = disabled_oauth_id }))
                local _, dis_verr = oa_dis_client:verify_webhook_signature({
                    payload = wh_payload,
                    headers = { ["X-DocuSign-Signature-1"] = wh_sig },
                })
                test.not_nil(dis_verr)
                test.is_true(errors.is(dis_verr, errors.PERMISSION_DENIED))

                -- Live narrow-scope tool dispatch on real OAuth connection (read_only refusal after full OAuth + settings load, 0 external HTTP)
                local narrow_op_scope = assert(security.new_scope({
                    assert(security.policy("kickside.docusign.security:operator_tools")),
                    assert(security.policy("app:test_db_read")),
                }))
                local _, oa_ro_err = funcs.new()
                    :with_actor(owner_actor)
                    :with_scope(narrow_op_scope)
                    :call("kickside.docusign.traits:void_envelope_tool", {
                        connection_id = oauth_id,
                        envelope_id = "env-oa-1",
                        voided_reason = "Must fail read_only on OAuth workspace default",
                        confirm = true,
                    })
                test.not_nil(oa_ro_err, "read_only OAuth write via tool must fail closed")
                test.is_true(errors.is(oa_ro_err, errors.PERMISSION_DENIED), "expected PERMISSION_DENIED, got: " .. tostring(oa_ro_err))

                -- Live end-to-end narrow-scope probe (exact tool_security policies + app:test_db_read, ZERO wildcards, 0 external HTTP):
                -- exercises real Production OAuth + real Demo OAuth + real settings_read + real capacity_http.wrap!
                local narrow_probe_scope = assert(security.new_scope({
                    assert(security.policy("app:narrow_probe_call")),
                    assert(security.policy("app:test_db_read")),
                }))
                local probe, probe_err = funcs.new()
                    :with_actor(owner_actor)
                    :with_scope(narrow_probe_scope)
                    :call("app:narrow_scope_probe", {
                        prod_oauth_id = oauth_id,
                        demo_oauth_id = demo_oauth_id,
                    })
                test.is_nil(probe_err, "narrow_scope_probe call failed: " .. tostring(probe_err))
                test.is_nil(probe.prod_err, "narrow-scope Prod OAuth get_account failed: " .. tostring(probe.prod_err))
                test.is_true(probe.prod_res.success)
                test.eq(probe.prod_res.account.account_name, "Live OAuth Prod")
                test.eq(probe.seen_urls[1], "https://account.docusign.com/oauth/userinfo")
                test.eq(probe.seen_urls[2], "https://na1.docusign.net/restapi/v2.1/accounts/acc-live-prod")
                test.eq(probe.seen_urls[3], "https://account-d.docusign.com/oauth/userinfo")

                -- Real capacity_http.wrap under narrow tool_security scope: 1st 429 records floor, 2nd call blocked immediately!
                test.is_nil(probe.demo_e1, "first 429 under narrow scope should return result, got err: " .. tostring(probe.demo_e1))
                test.is_false(probe.demo_r1.success)
                test.eq(probe.demo_r1.status_code, 429)
                test.is_nil(probe.demo_r2)
                test.eq(probe.demo_e2_kind, errors.RATE_LIMITED)
                test.eq(probe.demo_e2_scope, "capacity")
                test.eq(probe.demo_hits, 1, "capacity_http must block immediate retry under narrow scope without hitting HTTP")
            end)
            pcall(function() admin_settings:unset({ namespace = "kickside.docusign.oauth", key = "connect_hmac_key" }) end)
            pcall(function() admin_settings:unset({ namespace = "kickside.docusign.oauth", key = "demo_connect_hmac_key" }) end)
            pcall(function() admin_settings:unset({ namespace = "kickside.docusign.oauth", key = "default_account_id" }) end)
            pcall(function() admin_settings:unset({ namespace = "kickside.docusign.oauth", key = "demo_default_account_id" }) end)
            if not live_ok then error(live_err) end
        end)
    end)
end

return { run = test.run_cases(define_tests) }
