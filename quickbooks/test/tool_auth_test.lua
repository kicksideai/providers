-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Mandatory negative-auth, multi-user ACL isolation, canonical kickside/oauth
-- provider descriptor verification, create_policy.validate_private_context,
-- exact-ID policy evaluation, zero-wildcard & zero-shadowing verification,
-- aligned Intuit provider_http_egress_policy + query-string + metadata deny
-- verification, confirm=true guardrails, pipe-table-free docs, and
-- least-privilege contract invocation tests.

local test = require("test")
local registry = require("registry")
local contract = require("contract")
local funcs = require("funcs")
local json = require("json")
local security = require("security")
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
    test.describe("quickbooks OAuth provider, auth, metadata, create_policy, policies, docs, and contract", function()
        test.it("declares canonical kickside/oauth provider descriptor (client_secret_basic) and validates settings", function()
            local oauth_prov = assert(registry.get("kickside.quickbooks.oauth:provider"))
            test.eq(oauth_prov.meta.oauth_provider, "quickbooks")
            test.eq(oauth_prov.meta.group, "Finance")
            test.eq(oauth_prov.data.component_contract_id, "kickside.oauth:oauth_connection")
            test.eq(oauth_prov.data.connector_contract.implementation_id, "kickside.oauth:base_connector")
            local cv = oauth_prov.data.connector_contract.context_values
            test.eq(cv.oauth_authorization_endpoint, "https://appcenter.intuit.com/connect/oauth2")
            test.eq(cv.oauth_token_endpoint, "https://oauth.platform.intuit.com/oauth2/v1/tokens/bearer")
            test.eq(cv.oauth_token_auth_method, "client_secret_basic")
            test.eq(cv.oauth_token_body_encoding, "form")
            test.eq(oauth_prov.data.default_scopes[1], "com.intuit.quickbooks.accounting")

            -- Secret settings declare read_access: admin; secret env var declares private: true
            test.eq(assert(registry.get("kickside.quickbooks.oauth:setting_client_id")).data.read_access, "admin")
            test.eq(assert(registry.get("kickside.quickbooks.oauth:setting_client_secret")).data.read_access, "admin")
            test.is_true(assert(registry.get("kickside.quickbooks.oauth:client_secret")).meta.private)

            -- All 6 non-secret OAuth settings declare validate_func and reject invalid typos
            local validator_cases = {
                { setting = "setting_realm_id", fn = "validate_realm_id", good = "1234567890123456", bad = "not-digits" },
                { setting = "setting_environment", fn = "validate_environment", good = "sandbox", bad = "staging" },
                { setting = "setting_minor_version", fn = "validate_minor_version", good = "75", bad = "75;drop" },
                { setting = "setting_access_mode", fn = "validate_access_mode", good = "read_only", bad = "admin" },
                { setting = "setting_max_invoice_amount", fn = "validate_max_invoice_amount", good = "5000.00", bad = "-10" },
                { setting = "setting_timeout_seconds", fn = "validate_timeout_seconds", good = "30", bad = "999" },
            }
            for _, vc in ipairs(validator_cases) do
                local s_entry = assert(registry.get("kickside.quickbooks.oauth:" .. vc.setting), vc.setting)
                test.eq(s_entry.data.validate_func, "kickside.quickbooks.oauth:" .. vc.fn)
                local ok_v, ok_err = funcs.call("kickside.quickbooks.oauth:" .. vc.fn, { value = vc.good })
                test.is_nil(ok_err, vc.fn)
                test.is_true(ok_v.valid, vc.fn .. " good")
                local bad_v, bad_err = funcs.call("kickside.quickbooks.oauth:" .. vc.fn, { value = vc.bad })
                test.is_nil(bad_err, vc.fn)
                test.is_false(bad_v.valid, vc.fn .. " bad")
            end

            -- No dead realm_id env.variable or contradictory non-Intuit endpoint_* overrides exist
            local dead_realm_env = registry.get("kickside.quickbooks.oauth:realm_id")
            test.is_nil(dead_realm_env)
            local ep_entry = registry.get("kickside.quickbooks:endpoints")
            test.is_nil(ep_entry)
        end)

        test.it("declares access-token connection metadata, 1 secret_field, context_required on all 4 contracts, pure lifecycle, and passes create_policy.validate_private_context", function()
            local binding = assert(registry.get("kickside.quickbooks.connection:connection"))
            test.eq(binding.meta.provider, "quickbooks")
            test.eq(binding.meta.group, "Finance")
            test.eq(binding.meta.icon, "tabler:receipt-2")
            test.eq(binding.meta.read_access, "admin")
            test.eq(#binding.meta.secret_fields, 1)
            test.eq(binding.meta.secret_fields[1].path[1], "access_token")
            test.eq(binding.meta.secret_fields[1].type, "string")

            local by_key = {}
            for _, f in ipairs(binding.meta.credential_schema.fields) do
                test.is_true(f.type ~= "number", "field " .. tostring(f.key) .. " must not use type: number")
                by_key[f.key] = f
            end
            test.eq(by_key.realm_id.type, "text")
            test.is_true(by_key.realm_id.required)
            test.eq(by_key.environment.type, "select")
            test.eq(by_key.environment.default, "production")
            test.eq(by_key.access_token.type, "password")
            test.is_true(by_key.access_token.required)
            test.is_nil(by_key.refresh_token)
            test.is_nil(by_key.client_secret)
            test.eq(by_key.minor_version.type, "text")
            test.eq(by_key.minor_version.default, "75")
            test.eq(by_key.access_mode.type, "select")
            test.eq(by_key.access_mode.default, "read_only")
            test.eq(by_key.max_invoice_amount.type, "text")
            test.eq(by_key.timeout_seconds.type, "text")
            test.eq(by_key.timeout_seconds.default, "30")

            local valid_err = create_policy.validate_private_context(binding, {
                realm_id = "1234567890123456",
                environment = "production",
                access_token = "qbo-valid-token",
                minor_version = "75",
                access_mode = "read_only",
                max_invoice_amount = "5000.00",
                timeout_seconds = "30",
            })
            test.is_nil(valid_err, tostring(valid_err))

            local num_err = create_policy.validate_private_context(binding, {
                realm_id = "1234567890123456",
                access_token = "qbo-valid-token",
                max_invoice_amount = 5000,
            })
            test.not_nil(num_err)

            local extra_err = create_policy.validate_private_context(binding, {
                realm_id = "1234567890123456",
                access_token = "qbo-valid-token",
                undeclared_key = "nope",
            })
            test.not_nil(extra_err)

            test.eq(#binding.data.contracts, 4)
            for _, c in ipairs(binding.data.contracts) do
                test.eq(#c.context_required, 1, c.contract)
                test.eq(c.context_required[1], "component_id", c.contract)
            end

            for _, id in ipairs({ "kickside.quickbooks.connection:get_status", "kickside.quickbooks.connection:delete" }) do
                local fn = assert(registry.get(id), id)
                local imports = fn.data and fn.data.imports or {}
                test.is_nil(imports.service, id .. " must not import service")
                local sec = fn.data and fn.data.security
                test.is_nil(sec and sec.policies, id .. " must not attach secret/HTTP policies")
            end
        end)

        test.it("exposes 10 read tools, 6 approval-gated write tools (additionalProperties=false), 3 traits, 3 MCP presets, and 3 pipe-table-free docs pages", function()
            local read_tools = {
                "kickside.quickbooks.traits:get_company_info_tool",
                "kickside.quickbooks.traits:list_customers_tool",
                "kickside.quickbooks.traits:get_customer_tool",
                "kickside.quickbooks.traits:list_invoices_tool",
                "kickside.quickbooks.traits:get_invoice_tool",
                "kickside.quickbooks.traits:list_payments_tool",
                "kickside.quickbooks.traits:list_bills_tool",
                "kickside.quickbooks.traits:list_accounts_tool",
                "kickside.quickbooks.traits:list_items_tool",
                "kickside.quickbooks.traits:get_report_tool",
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
                "kickside.quickbooks.traits:create_customer_tool",
                "kickside.quickbooks.traits:update_customer_tool",
                "kickside.quickbooks.traits:create_invoice_tool",
                "kickside.quickbooks.traits:send_invoice_tool",
                "kickside.quickbooks.traits:record_payment_tool",
                "kickside.quickbooks.traits:void_invoice_tool",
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

            test.eq(#assert(registry.get("kickside.quickbooks.traits:quickbooks_reader")).data.tools, 10)
            test.eq(#assert(registry.get("kickside.quickbooks.traits:quickbooks_bookkeeper")).data.tools, 15)
            test.eq(#assert(registry.get("kickside.quickbooks.traits:quickbooks_operator")).data.tools, 16)
            test.eq(#assert(registry.get("kickside.quickbooks.traits:preset.reader")).meta.tool_ids, 10)
            test.eq(#assert(registry.get("kickside.quickbooks.traits:preset.bookkeeper")).meta.tool_ids, 15)
            test.eq(#assert(registry.get("kickside.quickbooks.traits:preset.operator")).meta.tool_ids, 16)

            for _, doc_id in ipairs({
                "kickside.quickbooks.docs:pages.setup",
                "kickside.quickbooks.docs:pages.safety_model",
                "kickside.quickbooks.docs:pages.accounting_sync_and_reconciliation",
            }) do
                local doc = assert(registry.get(doc_id), doc_id)
                test.eq(doc.meta.type, "wippy.documentation.page")
                test.eq(doc.data.document_kind, "guide")
                test.eq(doc.data.status, "stable")
                test.is_true(type(doc.data.content) == "string" and #doc.data.content > 100, doc_id)
                test.is_false(has_pipe_table(doc.data.content), "GFM pipe table not allowed in " .. doc_id)
            end
        end)

        test.it("evaluates exact-ID policies with zero wildcards, zero tool shadowing, strict Intuit egress pinning (incl. query strings), and metadata denies", function()
            local actor = security.new_actor("qbo-policy-audit-actor", {})

            for _, pol_id in ipairs({
                "kickside.quickbooks.security:module_access",
                "kickside.quickbooks.security:module_runtime",
                "kickside.quickbooks.security:reader_tools",
                "kickside.quickbooks.security:bookkeeper_tools",
                "kickside.quickbooks.security:operator_tools",
                "kickside.quickbooks.security:settings_read",
                "kickside.quickbooks.security:component_oauth_read",
            }) do
                local decl = assert(registry.get(pol_id), pol_id)
                local resources = decl.data.policy.resources
                test.is_true(#resources > 0)
                for _, res in ipairs(resources) do
                    test.is_true(tostring(res):find("*", 1, true) == nil, "wildcard not allowed in " .. pol_id .. ": " .. tostring(res))
                end
            end

            local ma_decl = assert(registry.get("kickside.quickbooks.security:module_access"))
            for _, inc in ipairs(ma_decl.meta.includes or {}) do
                test.is_true(tostring(inc):find("deny_", 1, true) == nil, "module_access must not include " .. tostring(inc))
            end

            local ma_pol = assert(security.policy("kickside.quickbooks.security:module_access"))
            local mr_pol = assert(security.policy("kickside.quickbooks.security:module_runtime"))
            test.eq(ma_pol:evaluate(actor, "contract.open", "kickside.quickbooks:client"), "allow")
            test.eq(ma_pol:evaluate(actor, "registry.get", "kickside.quickbooks.oauth:provider"), "allow")
            test.eq(ma_pol:evaluate(actor, "funcs.call", "kickside.quickbooks.traits:list_invoices_tool"), "undefined")
            test.eq(ma_pol:evaluate(actor, "funcs.call", "kickside.quickbooks.traits:create_invoice_tool"), "undefined")
            test.eq(ma_pol:evaluate(actor, "registry.get", "kickside.quickbooks.traits:quickbooks_reader"), "undefined")
            test.eq(mr_pol:evaluate(actor, "funcs.call", "kickside.quickbooks.traits:list_invoices_tool"), "undefined")

            local reader_pol = assert(security.policy("kickside.quickbooks.security:reader_tools"))
            local bk_pol = assert(security.policy("kickside.quickbooks.security:bookkeeper_tools"))
            local op_pol = assert(security.policy("kickside.quickbooks.security:operator_tools"))
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.quickbooks.traits:get_report_tool"), "allow")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.quickbooks.traits:create_invoice_tool"), "undefined")
            test.eq(bk_pol:evaluate(actor, "funcs.call", "kickside.quickbooks.traits:create_invoice_tool"), "allow")
            test.eq(bk_pol:evaluate(actor, "funcs.call", "kickside.quickbooks.traits:void_invoice_tool"), "undefined")
            test.eq(op_pol:evaluate(actor, "funcs.call", "kickside.quickbooks.traits:void_invoice_tool"), "allow")

            -- provider_http_egress_policy pins strictly to Intuit QBO API origins including real query strings
            local egress_pol = assert(security.policy("kickside.quickbooks.security:provider_http_egress_policy"))
            local sandbox_p443 = "https://sandbox-quickbooks.api.intuit.com" .. ":443" .. "/v3/company/123456/invoice?operation=void&minorversion=75"
            local bad_port_url = "https://quickbooks.api.intuit.com" .. ":8443" .. "/v3/company/123456/query"
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://quickbooks.api.intuit.com/v3/company/123456/query?query=SELECT%20*%20FROM%20Invoice&minorversion=75"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", sandbox_p443), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://oauth.platform.intuit.com/oauth2/v1/tokens/bearer"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://quickbooks.api.intuit.com/v3/other/endpoint"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", bad_port_url), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://quickbooks.api.intuit.com.evil.com/v3/company/123456/query"), "undefined")

            local deny_meta = assert(security.policy("kickside.quickbooks.security:deny_metadata_http"))
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://169.254.169.254/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://100.100.100.200/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://[::ffff:6464:64c8]/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://metadata.google.internal/computeMetadata/v1/"), "deny")

            local deny_plain = assert(security.policy("kickside.quickbooks.security:deny_plain_http"))
            test.eq(deny_plain:evaluate(actor, "http_client.request", "http://quickbooks.api.intuit.com/v3/company/123456/query"), "deny")

            local deny_priv = assert(security.policy("kickside.quickbooks.security:deny_private_http"))
            test.eq(deny_priv:evaluate(actor, "http_client.private_ip", "10.0.0.1"), "deny")
            test.eq(deny_priv:evaluate(actor, "http_client.insecure_tls", "quickbooks.api.intuit.com"), "deny")
            test.eq(deny_priv:evaluate(actor, "http_client.unix_socket", "/var/run/docker.sock"), "deny")

            -- settings_read grants least-privilege get_namespace on kickside.settings:settings without admin secret reads
            local sr_pol = assert(security.policy("kickside.quickbooks.security:settings_read"))
            test.eq(sr_pol:evaluate(actor, "contract.get", "kickside.settings:settings"), "allow")
            test.eq(sr_pol:evaluate(actor, "contract.open", "kickside.settings:settings_binding"), "allow")
            test.eq(sr_pol:evaluate(actor, "contract.call", "get_namespace"), "allow")
            test.eq(sr_pol:evaluate(actor, "access", "kickside.settings.api:list_settings.endpoint"), "undefined")

            -- Verify live least-privilege settings_read contract call under narrow actor/scope (NO app:user wildcard!)
            local lp_scope = assert(security.new_scope({ sr_pol }))
            local lp_def = assert(contract.get("kickside.settings:settings"))
            local lp_inst = assert((lp_def :: any):with_actor(actor):with_scope(lp_scope):open())
            local lp_res, lp_err = lp_inst:get_namespace({ namespace = "kickside.quickbooks.oauth" })
            test.is_nil(lp_err)
            test.is_true(lp_res and lp_res.success)
            test.eq(lp_res.values.environment, "production")
            test.eq(lp_res.values.access_mode, "read_only")
            test.is_nil(lp_res.values.client_id)
            test.is_nil(lp_res.values.client_secret)

            -- Verify component_oauth_read exact-ID policy evaluation AND live narrow-scope execution without app:user wildcards
            local co_pol = assert(security.policy("kickside.quickbooks.security:component_oauth_read"))
            test.eq(co_pol:evaluate(actor, "contract.get", "kickside.component:component_service"), "allow")
            test.eq(co_pol:evaluate(actor, "contract.open", "kickside.component.binding:component_service_impl"), "allow")
            test.eq(co_pol:evaluate(actor, "contract.call", "get_access_context"), "allow")
            test.eq(co_pol:evaluate(actor, "contract.get", "kickside.oauth:oauth_connection_contract"), "allow")
            test.eq(co_pol:evaluate(actor, "contract.open", "kickside.oauth:oauth_connection"), "allow")
            test.eq(co_pol:evaluate(actor, "contract.call", "get_info"), "allow")
            test.eq(co_pol:evaluate(actor, "contract.call", "get_access_token"), "allow")
            test.eq(co_pol:evaluate(actor, "contract.security", "security"), "allow")
            test.eq(co_pol:evaluate(actor, "contract.call", "query"), "undefined")
            test.eq(co_pol:evaluate(actor, "contract.call", "delete"), "undefined")
            test.eq(co_pol:evaluate(actor, "contract.call", "register"), "undefined")

            -- Live narrow-scope get_access_context under ONLY component_oauth_read + db_only (NO app:user wildcard, NO component:module_runtime!)
            local db_only_pol = assert(security.policy("app:db_only"))
            local co_scope = assert(security.new_scope({ co_pol, db_only_pol }))
            local cs_def = assert(contract.get("kickside.component:component_service"))
            local cs_inst, cs_open_err = (cs_def :: any):with_actor(actor):with_scope(co_scope):open()
            test.is_nil(cs_open_err)
            local ac_res, ac_err = cs_inst:get_access_context({
                component_id = uuid.v4(),
                access_mask = component.ACCESS.READ,
                include_context = false,
            })
            test.is_nil(ac_err)
            test.is_false(ac_res and ac_res.success)

            -- Every outbound HTTP function.lua entry must attach all 8 service-only security policies
            local http_funcs = {
                "kickside.quickbooks.connection:test_connection",
                "kickside.quickbooks.connection:discover_resources",
                "kickside.quickbooks.connection:get_company_info",
                "kickside.quickbooks.connection:list_customers",
                "kickside.quickbooks.connection:get_customer",
                "kickside.quickbooks.connection:list_invoices",
                "kickside.quickbooks.connection:get_invoice",
                "kickside.quickbooks.connection:list_payments",
                "kickside.quickbooks.connection:list_bills",
                "kickside.quickbooks.connection:list_accounts",
                "kickside.quickbooks.connection:list_items",
                "kickside.quickbooks.connection:get_report",
                "kickside.quickbooks.connection:create_customer",
                "kickside.quickbooks.connection:update_customer",
                "kickside.quickbooks.connection:create_invoice",
                "kickside.quickbooks.connection:send_invoice",
                "kickside.quickbooks.connection:record_payment",
                "kickside.quickbooks.connection:void_invoice",
                "kickside.quickbooks.traits:get_company_info_tool",
                "kickside.quickbooks.traits:list_customers_tool",
                "kickside.quickbooks.traits:get_customer_tool",
                "kickside.quickbooks.traits:list_invoices_tool",
                "kickside.quickbooks.traits:get_invoice_tool",
                "kickside.quickbooks.traits:list_payments_tool",
                "kickside.quickbooks.traits:list_bills_tool",
                "kickside.quickbooks.traits:list_accounts_tool",
                "kickside.quickbooks.traits:list_items_tool",
                "kickside.quickbooks.traits:get_report_tool",
                "kickside.quickbooks.traits:create_customer_tool",
                "kickside.quickbooks.traits:update_customer_tool",
                "kickside.quickbooks.traits:create_invoice_tool",
                "kickside.quickbooks.traits:send_invoice_tool",
                "kickside.quickbooks.traits:record_payment_tool",
                "kickside.quickbooks.traits:void_invoice_tool",
                "kickside.quickbooks.source:pull_invoices",
                "kickside.quickbooks.source:pull_customers",
                "kickside.quickbooks.source:pull_payments",
                "kickside.quickbooks.source:pull_bills",
                "kickside.quickbooks.source:pull_invoices_keys",
                "kickside.quickbooks.source:pull_customers_keys",
                "kickside.quickbooks.source:pull_payments_keys",
                "kickside.quickbooks.source:pull_bills_keys",
                "kickside.quickbooks.sink:write_customer",
            }
            for _, fn_id in ipairs(http_funcs) do
                local fn_entry = assert(registry.get(fn_id), fn_id)
                local pols = fn_entry.data and fn_entry.data.security and fn_entry.data.security.policies or {}
                local has = {}
                for _, p in ipairs(pols) do has[p] = true end
                test.is_true(has["kickside.quickbooks.security:secret_context_dispatch"], fn_id .. " missing secret_context_dispatch")
                test.is_true(has["kickside.quickbooks.security:secret_context_read"], fn_id .. " missing secret_context_read")
                test.is_true(has["kickside.quickbooks.security:component_oauth_read"], fn_id .. " missing component_oauth_read")
                test.is_true(has["kickside.quickbooks.security:settings_read"], fn_id .. " missing settings_read")
                test.is_true(has["kickside.quickbooks.security:provider_http_egress_policy"], fn_id .. " missing provider_http_egress_policy")
                test.is_true(has["kickside.quickbooks.security:deny_private_http"], fn_id .. " missing deny_private_http")
                test.is_true(has["kickside.quickbooks.security:deny_plain_http"], fn_id .. " missing deny_plain_http")
                test.is_true(has["kickside.quickbooks.security:deny_metadata_http"], fn_id .. " missing deny_metadata_http")
            end
        end)

        test.it("requires confirm=true on all 6 write tools", function()
            local scope = assert(security.named_scope("app:user"))
            local exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)

            local cases = {
                { "kickside.quickbooks.traits:create_customer_tool", { connection_id = uuid.v4(), display_name = "Acme" } },
                { "kickside.quickbooks.traits:update_customer_tool", { connection_id = uuid.v4(), customer_id = "10", sync_token = "0", display_name = "Acme" } },
                { "kickside.quickbooks.traits:create_invoice_tool", { connection_id = uuid.v4(), customer_id = "10", lines = { { amount = 10 } } } },
                { "kickside.quickbooks.traits:send_invoice_tool", { connection_id = uuid.v4(), invoice_id = "55" } },
                { "kickside.quickbooks.traits:record_payment_tool", { connection_id = uuid.v4(), customer_id = "10", total_amt = 10 } },
                { "kickside.quickbooks.traits:void_invoice_tool", { connection_id = uuid.v4(), invoice_id = "55", sync_token = "1" } },
            }
            for _, c in ipairs(cases) do
                local r, e = exec:call(c[1], c[2])
                test.is_nil(e, c[1])
                test.is_false(r.success, c[1])
                test.is_true(tostring(r.error):find("confirm: true", 1, true) ~= nil, c[1])
            end
        end)

        test.it("enforces unauthenticated denial, stranger NOT_FOUND hiding, READ vs WRITE ACL isolation, and least-privilege scopes", function()
            local missing_id = uuid.v7()
            local unauth_exec = funcs.new():with_scope(assert(security.new_scope({})))
            local _, u_err = unauth_exec:call("kickside.quickbooks.traits:get_company_info_tool", {
                connection_id = missing_id,
            })
            test.not_nil(u_err)

            local scope = assert(security.named_scope("app:user"))
            local stranger_exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(scope)

            local secret_tok = "qbo-owner-secret-token-demo"
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.quickbooks.connection:connection",
                meta = { class = "connection", provider = "quickbooks", title = "Owner QBO", connection_state = "connected" },
                private_context = {
                    realm_id = "1234567890123456",
                    environment = "production",
                    access_token = secret_tok,
                    minor_version = "75",
                    access_mode = "read_only",
                    timeout_seconds = "30",
                },
            })
            test.is_true(reg.success, tostring(reg.error))
            test.is_true(tostring(reg):find(secret_tok, 1, true) == nil)

            local _, f_err = stranger_exec:call("kickside.quickbooks.traits:list_invoices_tool", { connection_id = conn_id })
            test.is_true(errors.is(f_err, errors.NOT_FOUND))
            test.is_true(tostring(f_err):find(secret_tok, 1, true) == nil)

            local conn_def = assert(contract.get("kickside.connection:connection"))
            local conn_inst, co_err = conn_def:open("kickside.quickbooks.connection:connection", { component_id = conn_id })
            test.is_nil(co_err)
            local st, st_err = conn_inst:get_status({})
            test.is_nil(st_err)
            test.is_true(st.success)
            test.eq(st.status, "connected")

            local client_def = assert(contract.get("kickside.quickbooks:client"))
            local client_inst, cl_err = client_def:open("kickside.quickbooks.connection:connection", { component_id = conn_id })
            test.is_nil(cl_err)
            local _, ro_wr_err = client_inst:create_customer({ display_name = "X", confirm = true })
            test.is_true(errors.is(ro_wr_err, errors.PERMISSION_DENIED))

            local ma_pol = assert(security.policy("kickside.quickbooks.security:module_access"))
            local mr_pol = assert(security.policy("kickside.quickbooks.security:module_runtime"))
            local cmp_ma = assert(security.policy("kickside.component.security:module_access"))
            local cmp_mr = assert(security.policy("kickside.component.security:module_runtime"))
            local db_pol = assert(security.policy("app:db_only"))

            local lp_exec = funcs.new():with_scope(assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol })))
            local _, denied_tool = lp_exec:call("app:scope_dispatch_stub", {
                target = "kickside.quickbooks.traits:list_customers_tool",
                args = { connection_id = uuid.v4() },
            })
            test.is_true(errors.is(denied_tool, errors.PERMISSION_DENIED))

            local reader_pol = assert(security.policy("kickside.quickbooks.security:reader_tools"))
            local reader_exec = funcs.new():with_scope(assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, reader_pol })))
            local _, r_reach = reader_exec:call("app:scope_dispatch_stub", {
                target = "kickside.quickbooks.traits:list_customers_tool",
                args = { connection_id = uuid.v4() },
            })
            test.is_true(errors.is(r_reach, errors.NOT_FOUND))
            local _, r_deny_wr = reader_exec:call("app:scope_dispatch_stub", {
                target = "kickside.quickbooks.traits:create_invoice_tool",
                args = { connection_id = conn_id, customer_id = "1", lines = { { amount = 10 } }, confirm = true },
            })
            test.is_true(errors.is(r_deny_wr, errors.PERMISSION_DENIED))

            local bk_pol = assert(security.policy("kickside.quickbooks.security:bookkeeper_tools"))
            local bk_exec = funcs.new():with_scope(assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, bk_pol })))
            local _, bk_reach = bk_exec:call("app:scope_dispatch_stub", {
                target = "kickside.quickbooks.traits:create_invoice_tool",
                args = { connection_id = uuid.v4(), customer_id = "1", lines = { { amount = 10 } }, confirm = true },
            })
            test.is_true(errors.is(bk_reach, errors.NOT_FOUND))
            local _, bk_deny_void = bk_exec:call("app:scope_dispatch_stub", {
                target = "kickside.quickbooks.traits:void_invoice_tool",
                args = { connection_id = conn_id, invoice_id = "1", sync_token = "0", confirm = true },
            })
            test.is_true(errors.is(bk_deny_void, errors.PERMISSION_DENIED))

            local op_pol = assert(security.policy("kickside.quickbooks.security:operator_tools"))
            local op_exec = funcs.new():with_scope(assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, op_pol })))
            local _, op_reach = op_exec:call("app:scope_dispatch_stub", {
                target = "kickside.quickbooks.traits:void_invoice_tool",
                args = { connection_id = uuid.v4(), invoice_id = "1", sync_token = "0", confirm = true },
            })
            test.is_true(errors.is(op_reach, errors.NOT_FOUND))

            local rw_id = uuid.v4()
            local rw_tok = "qbo-shared-rw-token-demo"
            local rw_reg = svc:register({
                component_id = rw_id,
                impl_id = "kickside.quickbooks.connection:connection",
                meta = { class = "connection", provider = "quickbooks", title = "Shared RW QBO" },
                private_context = {
                    realm_id = "1234567890123456",
                    environment = "production",
                    access_token = rw_tok,
                    access_mode = "read_write",
                },
            })
            test.is_true(rw_reg.success, tostring(rw_reg.error))

            local ro_user = uuid.v7()
            local grant = svc:grant_subtree({
                root_component_id = rw_id,
                subject = { subject_id = ro_user, subject_type = "user" },
                access_mask = component.ACCESS.READ,
            })
            test.is_true(grant.success, tostring(grant.error))

            local ro_exec = funcs.new():with_actor(security.new_actor(ro_user, {})):with_scope(scope)
            local ro_read_res, ro_read_err = ro_exec:call("kickside.quickbooks.traits:get_report_tool", {
                connection_id = rw_id,
                report_name = "DisallowedReport",
            })
            test.is_nil(ro_read_err)
            test.is_false(ro_read_res.success)

            local _, ro_write_err = ro_exec:call("kickside.quickbooks.traits:create_customer_tool", {
                connection_id = rw_id,
                display_name = "Blocked",
                confirm = true,
            })
            test.is_true(errors.is(ro_write_err, errors.NOT_FOUND))
            test.is_true(tostring(ro_write_err):find(rw_tok, 1, true) == nil)
        end)

        test.it("rejects mismatched connection_id when capability is bound", function()
            local scope = assert(security.named_scope("app:user"))
            local exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)
                :with_context({ connection_id = "conn-bound-a" })
            local res, err = exec:call("kickside.quickbooks.traits:get_company_info_tool", {
                connection_id = "conn-other-b",
            })
            test.is_nil(err)
            test.is_false(res.success)
            test.is_true(tostring(res.error):find("does not match", 1, true) ~= nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
