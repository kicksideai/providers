-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Mandatory negative-auth, multi-user isolation, component READ vs WRITE ACL
-- isolation, exact-ID policy evaluation (zero shadowing, operator superset,
-- egress + metadata SSRF policies, restricted-scope live dispatch), base.get_status
-- delegation (no HTTP), schema/metadata, approval & confirm gates, zero-pipe-table
-- documentation pages, and live contract.open tests for connection, client,
-- kickside.data:pullable, and kickside.data:writable.

local test = require("test")
local registry = require("registry")
local contract = require("contract")
local funcs = require("funcs")
local json = require("json")
local security = require("security")
local uuid = require("uuid")
local component = require("component")

local function define_tests()
    test.describe("shopify auth, metadata, schema, policies, docs, and contracts", function()
        test.it("declares connection metadata, read_access admin, both secret_fields, text numeric defaults, and base get_status/delete", function()
            local binding = assert(registry.get("kickside.shopify.connection:connection"))
            test.eq(binding.meta.provider, "shopify")
            test.eq(binding.meta.group, "Commerce")
            test.eq(binding.meta.icon, "tabler:shopping-bag")
            test.eq(binding.meta.read_access, "admin")

            local secrets = {}
            for _, sf in ipairs(binding.meta.secret_fields) do
                secrets[sf.path[1]] = true
            end
            test.is_true(secrets.access_token)
            test.is_true(secrets.webhook_secret)
            test.eq(#binding.meta.secret_fields, 2)

            local by_key = {}
            for _, f in ipairs(binding.meta.credential_schema.fields) do
                by_key[f.key] = f
            end
            test.eq(by_key.shop_domain.type, "text")
            test.is_true(by_key.shop_domain.required)
            test.eq(by_key.access_token.type, "password")
            test.is_true(by_key.access_token.required)
            test.eq(by_key.api_version.type, "text")
            test.eq(by_key.api_version.default, "2025-01")
            test.is_true(by_key.api_version.advanced)
            test.eq(by_key.access_mode.type, "select")
            test.eq(by_key.access_mode.default, "read_only")
            test.eq(by_key.max_refund_amount.type, "text")
            test.eq(by_key.max_refund_amount.default, "500")
            test.eq(by_key.webhook_secret.type, "password")
            test.is_true(by_key.webhook_secret.advanced)
            test.eq(by_key.timeout_seconds.type, "text")
            test.eq(by_key.timeout_seconds.default, "20")
            test.is_true(by_key.timeout_seconds.advanced)

            -- get_status and delete delegate directly to base_connection (no live HTTP probe, no secret/egress policies)
            local gs = assert(registry.get("kickside.shopify.connection:get_status"))
            test.is_nil(gs.data.security)
            local del = assert(registry.get("kickside.shopify.connection:delete"))
            test.is_nil(del.data.security)
        end)

        test.it("exposes 9 read tools, 6 approval-gated write tools (confirm=true on high-impact), 4 traits, 2 presets, and 3 pipe-table-free docs", function()
            local read_tools = {
                "kickside.shopify.traits:get_shop_tool",
                "kickside.shopify.traits:list_products_tool",
                "kickside.shopify.traits:get_product_tool",
                "kickside.shopify.traits:list_inventory_levels_tool",
                "kickside.shopify.traits:list_orders_tool",
                "kickside.shopify.traits:get_order_tool",
                "kickside.shopify.traits:list_customers_tool",
                "kickside.shopify.traits:get_customer_tool",
                "kickside.shopify.traits:get_sales_summary_tool",
            }
            for _, id in ipairs(read_tools) do
                local e = assert(registry.get(id), id)
                test.eq(e.meta.type, "tool")
                test.is_true(e.meta.public, id)
                test.eq(#e.meta.mcp.required_scopes, 1)
                test.eq(e.meta.mcp.required_scopes[1], "state.read")
            end

            local write_tools = {
                "kickside.shopify.traits:update_product_tool",
                "kickside.shopify.traits:adjust_inventory_tool",
                "kickside.shopify.traits:create_fulfillment_tool",
                "kickside.shopify.traits:add_order_note_tags_tool",
                "kickside.shopify.traits:cancel_order_tool",
                "kickside.shopify.traits:create_refund_tool",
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

            for _, id in ipairs({
                "kickside.shopify.traits:adjust_inventory_tool",
                "kickside.shopify.traits:cancel_order_tool",
                "kickside.shopify.traits:create_refund_tool",
            }) do
                local e = assert(registry.get(id), id)
                local schema = assert(json.decode(e.meta.input_schema))
                test.is_true(schema.properties.confirm ~= nil, id)
                test.eq(schema.properties.confirm.const, true)
            end

            local reader = assert(registry.get("kickside.shopify.traits:shopify_reader"))
            test.eq(reader.meta.type, "agent.trait")
            test.eq(reader.meta.provider, "shopify")
            test.eq(reader.meta.web_component, "kickside-connection-trait-picker")
            test.is_true(reader.meta.public)
            test.eq(#reader.data.tools, 9)

            local catalog = assert(registry.get("kickside.shopify.traits:shopify_catalog"))
            test.eq(catalog.meta.type, "agent.trait")
            test.is_true(catalog.meta.public)
            test.eq(#catalog.data.tools, 6)

            local fulfillment = assert(registry.get("kickside.shopify.traits:shopify_fulfillment"))
            test.eq(fulfillment.meta.type, "agent.trait")
            test.is_true(fulfillment.meta.public)
            test.eq(#fulfillment.data.tools, 7)

            local operator = assert(registry.get("kickside.shopify.traits:shopify_operator"))
            test.eq(operator.meta.type, "agent.trait")
            test.is_true(operator.meta.public)
            test.eq(#operator.data.tools, 15)

            local pr = assert(registry.get("kickside.shopify.traits:preset.reader"))
            test.eq(pr.meta.type, "mcp.preset")
            test.eq(#pr.meta.tool_ids, 9)

            local po = assert(registry.get("kickside.shopify.traits:preset.operator"))
            test.eq(po.meta.type, "mcp.preset")
            test.eq(#po.meta.tool_ids, 15)

            for _, doc_id in ipairs({
                "kickside.shopify.docs:setup_and_scopes",
                "kickside.shopify.docs:refund_safety_guardrails",
                "kickside.shopify.docs:automation_recipes",
            }) do
                local page = assert(registry.get(doc_id), doc_id)
                test.eq(page.meta.type, "wippy.documentation.page")
                test.eq(page.data.document_kind, "guide")
                test.eq(page.data.status, "stable")
                test.is_true(tostring(page.data.path):find("^connectors/shopify/") ~= nil)
                test.is_true(type(page.data.content) == "string" and #page.data.content > 100)
                -- Zero GFM pipe tables in documentation pages
                test.is_nil(tostring(page.data.content):match("\n%s*|[^\n]+|%s*\n%s*|%s*%-+"), "GFM pipe table forbidden in " .. doc_id)
            end
        end)

        test.it("evaluates exact-ID policies (zero shadowing, operator superset, live restricted-scope dispatch, and HTTP egress/SSRF policies)", function()
            local actor = security.new_actor("policy-eval-user", {})

            for _, pol_id in ipairs({
                "kickside.shopify.security:module_access",
                "kickside.shopify.security:module_runtime",
                "kickside.shopify.security:reader_tools",
                "kickside.shopify.security:catalog_tools",
                "kickside.shopify.security:fulfillment_tools",
                "kickside.shopify.security:operator_tools",
            }) do
                local pol = assert(registry.get(pol_id), pol_id)
                local resources = pol.data.policy.resources
                test.is_true(#resources > 0)
                for _, res in ipairs(resources) do
                    test.is_true(tostring(res):find("*", 1, true) == nil, "wildcard forbidden in " .. pol_id .. ": " .. tostring(res))
                end
            end

            -- module_access must NEVER include deny_*_http policies
            local ma_entry = assert(registry.get("kickside.shopify.security:module_access"))
            for _, inc in ipairs(ma_entry.meta.includes or {}) do
                test.is_true(tostring(inc):find("deny_", 1, true) == nil, "module_access must not include " .. tostring(inc))
            end

            local mod_access = assert(security.policy("kickside.shopify.security:module_access"))
            local mod_runtime = assert(security.policy("kickside.shopify.security:module_runtime"))
            local reader_pol = assert(security.policy("kickside.shopify.security:reader_tools"))
            local catalog_pol = assert(security.policy("kickside.shopify.security:catalog_tools"))
            local fulfill_pol = assert(security.policy("kickside.shopify.security:fulfillment_tools"))
            local op_pol = assert(security.policy("kickside.shopify.security:operator_tools"))

            -- Zero shadowing: module_access & module_runtime MUST NOT grant tools, traits, or presets
            local op_trait = assert(registry.get("kickside.shopify.traits:shopify_operator"))
            for _, tid in ipairs(op_trait.data.tools) do
                test.eq(mod_access:evaluate(actor, "funcs.call", tid), "undefined", "module_access must not shadow " .. tid)
                test.eq(mod_runtime:evaluate(actor, "funcs.call", tid), "undefined", "module_runtime must not shadow " .. tid)
                test.eq(op_pol:evaluate(actor, "funcs.call", tid), "allow", "operator_tools must allow " .. tid)
            end
            for _, eid in ipairs({
                "kickside.shopify.traits:shopify_reader",
                "kickside.shopify.traits:shopify_catalog",
                "kickside.shopify.traits:shopify_fulfillment",
                "kickside.shopify.traits:shopify_operator",
                "kickside.shopify.traits:preset.reader",
                "kickside.shopify.traits:preset.operator",
            }) do
                test.eq(mod_access:evaluate(actor, "registry.get", eid), "undefined", "module_access must not shadow " .. eid)
                test.eq(mod_runtime:evaluate(actor, "registry.get", eid), "undefined", "module_runtime must not shadow " .. eid)
                test.eq(op_pol:evaluate(actor, "registry.get", eid), "allow", "operator_tools must include " .. eid)
            end

            -- Split role separation
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.shopify.traits:list_orders_tool"), "allow")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.shopify.traits:create_refund_tool"), "undefined")
            test.eq(catalog_pol:evaluate(actor, "funcs.call", "kickside.shopify.traits:update_product_tool"), "allow")
            test.eq(catalog_pol:evaluate(actor, "funcs.call", "kickside.shopify.traits:create_refund_tool"), "undefined")
            test.eq(fulfill_pol:evaluate(actor, "funcs.call", "kickside.shopify.traits:create_fulfillment_tool"), "allow")
            test.eq(fulfill_pol:evaluate(actor, "funcs.call", "kickside.shopify.traits:cancel_order_tool"), "undefined")

            -- Restricted-scope live execution test via app:scope_dispatch_stub
            local restricted_actor = security.new_actor(uuid.v7(), {})
            local cmp_db_pol = assert(security.policy("app:component_runtime_db"))
            local reader_scope = assert(security.new_scope({ cmp_db_pol, mod_access, mod_runtime, reader_pol }))
            local operator_scope = assert(security.new_scope({ cmp_db_pol, mod_access, mod_runtime, op_pol }))
            local missing_conn = uuid.v7()

            local reader_exec = funcs.new():with_actor(restricted_actor):with_scope(reader_scope)
            local _, r_read_err = reader_exec:call("app:scope_dispatch_stub", {
                target = "kickside.shopify.traits:get_shop_tool",
                args = { connection_id = missing_conn },
            })
            test.not_nil(r_read_err)
            test.is_true(errors.is(r_read_err, errors.NOT_FOUND), "reader_scope should admit read tool, got: " .. tostring(r_read_err))

            local _, r_write_err = reader_exec:call("app:scope_dispatch_stub", {
                target = "kickside.shopify.traits:create_refund_tool",
                args = { connection_id = missing_conn, order_id = "1", amount = 5, confirm = true, idempotency_key = "scope-test-0001" },
            })
            test.not_nil(r_write_err)
            test.is_true(errors.is(r_write_err, errors.PERMISSION_DENIED), "reader_scope must deny write tool, got: " .. tostring(r_write_err))

            local op_exec = funcs.new():with_actor(restricted_actor):with_scope(operator_scope)
            local _, o_write_err = op_exec:call("app:scope_dispatch_stub", {
                target = "kickside.shopify.traits:create_refund_tool",
                args = { connection_id = missing_conn, order_id = "1", amount = 5, confirm = true, idempotency_key = "scope-test-0002" },
            })
            test.not_nil(o_write_err)
            test.is_true(errors.is(o_write_err, errors.NOT_FOUND), "operator_scope should admit write tool, got: " .. tostring(o_write_err))

            -- Direct evaluation of HTTP egress + SSRF / metadata deny policies
            local egress_pol = assert(security.policy("kickside.shopify.security:provider_http_egress_policy"))
            local deny_priv = assert(security.policy("kickside.shopify.security:deny_private_http"))
            local deny_plain = assert(security.policy("kickside.shopify.security:deny_plain_http"))
            local deny_meta = assert(security.policy("kickside.shopify.security:deny_metadata_http"))
            local net_scope = assert(security.new_scope({ egress_pol, deny_priv, deny_plain, deny_meta }))

            test.eq(net_scope:evaluate(actor, "http_client.request", "https://acme-store.myshopify.com/admin/api/2025-01/shop.json"), "allow")
            test.eq(net_scope:evaluate(actor, "http_client.request", "http://acme-store.myshopify.com/admin/api/2025-01/shop.json"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.request", "https://100.100.100.200/latest/meta-data"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.request", "http://100.100.100.200/latest/meta-data"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.request", "https://[::ffff:100.100.100.200]/latest/meta-data"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.request", "https://169.254.169.254/latest/meta-data"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.request", "https://metadata.google.internal/computeMetadata/v1/"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.request", "https://evil.example/admin/api/2025-01/shop.json"), "undefined")
            test.eq(net_scope:evaluate(actor, "http_client.request", "https://acme-store.myshopify.com.evil.com/admin/api/2025-01/shop.json"), "undefined")
            test.eq(net_scope:evaluate(actor, "http_client.request", "https://acme-store.myshopify.com/other"), "undefined")
            test.eq(net_scope:evaluate(actor, "http_client.private_ip", "127.0.0.1"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.insecure_tls", "acme-store.myshopify.com"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.unix_socket", "/var/run/docker.sock"), "deny")

            -- Every outbound HTTP function.lua must attach all 6 service-only security policies
            local http_funcs = {
                "kickside.shopify.connection:test_connection",
                "kickside.shopify.connection:discover_resources",
                "kickside.shopify.connection:get_shop",
                "kickside.shopify.connection:list_products",
                "kickside.shopify.connection:get_product",
                "kickside.shopify.connection:list_inventory_levels",
                "kickside.shopify.connection:list_orders",
                "kickside.shopify.connection:get_order",
                "kickside.shopify.connection:list_customers",
                "kickside.shopify.connection:get_customer",
                "kickside.shopify.connection:get_sales_summary",
                "kickside.shopify.connection:update_product",
                "kickside.shopify.connection:adjust_inventory",
                "kickside.shopify.connection:create_fulfillment",
                "kickside.shopify.connection:add_order_note_tags",
                "kickside.shopify.connection:cancel_order",
                "kickside.shopify.connection:create_refund",
                "kickside.shopify.source:pull_orders",
                "kickside.shopify.source:pull_products",
                "kickside.shopify.source:pull_inventory_levels",
                "kickside.shopify.source:pull_sales_summary",
                "kickside.shopify.source:pull_orders_keys",
                "kickside.shopify.source:pull_products_keys",
                "kickside.shopify.source:pull_inventory_levels_keys",
                "kickside.shopify.source:pull_sales_summary_keys",
                "kickside.shopify.sink:write_product_catalog",
                "kickside.shopify.traits:get_shop_tool",
                "kickside.shopify.traits:list_products_tool",
                "kickside.shopify.traits:get_product_tool",
                "kickside.shopify.traits:list_inventory_levels_tool",
                "kickside.shopify.traits:list_orders_tool",
                "kickside.shopify.traits:get_order_tool",
                "kickside.shopify.traits:list_customers_tool",
                "kickside.shopify.traits:get_customer_tool",
                "kickside.shopify.traits:get_sales_summary_tool",
                "kickside.shopify.traits:update_product_tool",
                "kickside.shopify.traits:adjust_inventory_tool",
                "kickside.shopify.traits:create_fulfillment_tool",
                "kickside.shopify.traits:add_order_note_tags_tool",
                "kickside.shopify.traits:cancel_order_tool",
                "kickside.shopify.traits:create_refund_tool",
            }
            for _, fn_id in ipairs(http_funcs) do
                local fn_entry = assert(registry.get(fn_id), fn_id)
                local pols = fn_entry.data and fn_entry.data.security and fn_entry.data.security.policies or {}
                local has = {}
                for _, p in ipairs(pols) do has[p] = true end
                test.is_true(has["kickside.shopify.security:secret_context_dispatch"], fn_id .. " missing secret_context_dispatch")
                test.is_true(has["kickside.shopify.security:secret_context_read"], fn_id .. " missing secret_context_read")
                test.is_true(has["kickside.shopify.security:provider_http_egress_policy"], fn_id .. " missing provider_http_egress_policy")
                test.is_true(has["kickside.shopify.security:deny_private_http"], fn_id .. " missing deny_private_http")
                test.is_true(has["kickside.shopify.security:deny_plain_http"], fn_id .. " missing deny_plain_http")
                test.is_true(has["kickside.shopify.security:deny_metadata_http"], fn_id .. " missing deny_metadata_http")
            end
        end)

        test.it("denies unauthenticated calls and hides unknown or foreign connections as NOT_FOUND without leaking secrets", function()
            local missing_id = uuid.v7()
            local unauth_exec = funcs.new():with_scope(assert(security.new_scope({})))
            local _, u_err = unauth_exec:call("kickside.shopify.traits:get_shop_tool", {
                connection_id = missing_id,
            })
            test.not_nil(u_err)

            local scope = assert(security.named_scope("app:user"))
            local stranger_exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(scope)

            local token_secret = "shpat_ownerSecret-" .. uuid.v4()
            local wh_secret = "shpss_ownerWebhook-" .. uuid.v4()
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.shopify.connection:connection",
                meta = { class = "connection", provider = "shopify", title = "Owner Shopify" },
                private_context = {
                    shop_domain = "acme-store.myshopify.com",
                    access_token = token_secret,
                    webhook_secret = wh_secret,
                    access_mode = "read_write",
                },
            })
            test.is_true(reg.success, tostring(reg.error))
            test.is_true(tostring(reg):find(token_secret, 1, true) == nil)
            test.is_true(tostring(reg):find(wh_secret, 1, true) == nil)

            local _, nf_err = stranger_exec:call("kickside.shopify.traits:get_order_tool", {
                connection_id = missing_id,
                order_id = "3001",
            })
            test.not_nil(nf_err)
            test.is_true(errors.is(nf_err, errors.NOT_FOUND))

            local _, f_err = stranger_exec:call("kickside.shopify.traits:get_order_tool", {
                connection_id = conn_id,
                order_id = "3001",
            })
            test.not_nil(f_err)
            test.is_true(errors.is(f_err, errors.NOT_FOUND))
            test.is_true(tostring(f_err):find(token_secret, 1, true) == nil)
            test.is_true(tostring(f_err):find(wh_secret, 1, true) == nil)

            local _, w_err = stranger_exec:call("kickside.shopify.traits:create_refund_tool", {
                connection_id = conn_id,
                order_id = "3001",
                amount = 10,
                confirm = true,
                idempotency_key = "stranger-refund-1",
            })
            test.not_nil(w_err)
            test.is_true(errors.is(w_err, errors.NOT_FOUND))
            test.is_true(tostring(w_err):find(token_secret, 1, true) == nil)
        end)

        test.it("enforces component READ vs WRITE ACL isolation on shared read_write connections", function()
            local secret = "shpat_aclTestSecret_" .. uuid.v4()
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.shopify.connection:connection",
                meta = { class = "connection", provider = "shopify", title = "Shared Shopify" },
                private_context = {
                    shop_domain = "acme-store.myshopify.com",
                    access_token = secret,
                    access_mode = "read_write",
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            local reader_user_id = uuid.v7()
            local grant = svc:grant_subtree({
                root_component_id = conn_id,
                subject = { subject_id = reader_user_id, subject_type = "user" },
                access_mask = component.ACCESS.READ,
            })
            test.is_true(grant.success, tostring(grant.error))

            local scope = assert(security.named_scope("app:user"))
            local reader_exec = funcs.new():with_actor(security.new_actor(reader_user_id, {})):with_scope(scope)

            -- Positive READ check: reader has ACCESS.READ -> reaches input validation (invalid product_id), NOT NOT_FOUND
            local read_res, read_err = reader_exec:call("kickside.shopify.traits:get_product_tool", {
                connection_id = conn_id,
                product_id = "invalid-non-numeric",
            })
            test.is_nil(read_err)
            test.is_false(read_res.success)
            test.is_true(tostring(read_res.error):find("product_id", 1, true) ~= nil)
            test.is_true(tostring(read_res.error):find(secret, 1, true) == nil)

            -- Negative WRITE check: reader lacks ACCESS.WRITE -> fails as NOT_FOUND
            local _, write_err = reader_exec:call("kickside.shopify.traits:create_refund_tool", {
                connection_id = conn_id,
                order_id = "3001",
                amount = 10,
                confirm = true,
                idempotency_key = "acl-refund-0001",
            })
            test.not_nil(write_err)
            test.is_true(errors.is(write_err, errors.NOT_FOUND))
            test.is_true(tostring(write_err):find(secret, 1, true) == nil)
        end)

        test.it("invokes connection:get_status (no HTTP), discover_resources, kickside.shopify:client, kickside.data:pullable, and kickside.data:writable via contract.open", function()
            local svc = assert(component.get_service())
            local ro_id = uuid.v4()
            local reg_ro = svc:register({
                component_id = ro_id,
                impl_id = "kickside.shopify.connection:connection",
                meta = { class = "connection", provider = "shopify", title = "Contract RO Shopify" },
                private_context = {
                    shop_domain = "acme-store.myshopify.com",
                    access_token = "test-token-ro-0001",
                    webhook_secret = "test-webhook-0001",
                    access_mode = "read_only",
                },
            })
            test.is_true(reg_ro.success, tostring(reg_ro.error))

            local rw_id = uuid.v4()
            local reg_rw = svc:register({
                component_id = rw_id,
                impl_id = "kickside.shopify.connection:connection",
                meta = { class = "connection", provider = "shopify", title = "Contract RW Shopify" },
                private_context = {
                    shop_domain = "acme-store.myshopify.com",
                    access_token = "test-token-rw-0002",
                    access_mode = "read_write",
                },
            })
            test.is_true(reg_rw.success, tostring(reg_rw.error))

            -- connection:get_status delegates to base.get_status (no HTTP)
            local conn_def = assert(contract.get("kickside.connection:connection"))
            local conn_inst, conn_o_err = conn_def:open("kickside.shopify.connection:connection", { component_id = ro_id })
            test.is_nil(conn_o_err)
            local status_res, status_err = conn_inst:get_status({})
            test.is_nil(status_err)
            test.is_true(status_res.success)

            -- connection:discover_resources with unknown type succeeds with strict keys and zero HTTP
            local disc_res, disc_err = conn_inst:discover_resources({ type = "unknown_type" })
            test.is_nil(disc_err)
            test.is_true(disc_res.success)
            test.eq(#disc_res.resources, 0)
            local allowed_disc = { success = true, resources = true, next_cursor = true, error = true }
            for k, _ in pairs(disc_res) do
                test.is_true(allowed_disc[k] == true, "undeclared discover_resources key: " .. tostring(k))
            end

            -- kickside.shopify:client contract
            local client_def = assert(contract.get("kickside.shopify:client"))
            local ro_inst, o_err = client_def:open("kickside.shopify.connection:connection", { component_id = ro_id })
            test.is_nil(o_err)

            local _, ref_err = ro_inst:create_refund({
                order_id = "3001",
                amount = 15,
                confirm = true,
                idempotency_key = "contract-refund-001",
            })
            test.not_nil(ref_err)
            test.is_true(errors.is(ref_err, errors.PERMISSION_DENIED))

            local hmac_res, h_err = ro_inst:verify_webhook_hmac({
                payload = '{"id":1}',
                hmac_header = "wrong-signature",
            })
            test.is_nil(h_err)
            test.is_true(hmac_res.success)
            test.is_false(hmac_res.valid)

            local rw_inst, rw_o_err = client_def:open("kickside.shopify.connection:connection", { component_id = rw_id })
            test.is_nil(rw_o_err)
            local _, inv_conf_err = rw_inst:adjust_inventory({
                location_id = "7001",
                inventory_item_id = "9001",
                available_adjustment = 5,
            })
            test.not_nil(inv_conf_err)
            test.is_true(errors.is(inv_conf_err, errors.INVALID))

            -- kickside.data:pullable contract dispatch for all 4 sources
            local pull_def = assert(contract.get("kickside.data:pullable"))
            for _, src_binding in ipairs({
                "kickside.shopify.source:orders_source",
                "kickside.shopify.source:products_source",
                "kickside.shopify.source:inventory_levels_source",
                "kickside.shopify.source:sales_summary_source",
            }) do
                local p_inst, p_o_err = pull_def:open(src_binding, { component_id = ro_id })
                test.is_nil(p_o_err, src_binding)
                -- Mismatched config.connection_id against bound component_id must fail closed with permission_denied
                local mis_res, mis_err = p_inst:pull({ cursor = nil, config = { connection_id = rw_id }, limit = 10 })
                test.is_nil(mis_err, src_binding)
                test.is_false(mis_res.success, src_binding)
                test.eq(mis_res.error.code, "permission_denied", src_binding)
                test.is_nil(mis_res.items, src_binding)
            end

            -- reconcile.pull_keys mismatch check via funcs.call
            local keys_mis, keys_mis_err = funcs.new():with_context({ component_id = ro_id }):call("kickside.shopify.source:pull_orders_keys", {
                cursor = nil,
                config = { connection_id = rw_id },
                limit = 10,
            })
            test.is_nil(keys_mis_err)
            test.is_false(keys_mis.success)
            test.eq(keys_mis.error.code, "permission_denied")

            -- kickside.data:writable contract dispatch (read_only refusal with valid origin & optional identity_key)
            local write_def = assert(contract.get("kickside.data:writable"))
            local sink_inst, s_o_err = write_def:open("kickside.shopify.sink:product_catalog_sink", { component_id = ro_id })
            test.is_nil(s_o_err)
            local _, sink_ro_err = sink_inst:write({
                idempotency_key = "sync-ro-1",
                origin = "automation-contract-test",
                sink_op = "upsert",
                config = { connection_id = ro_id },
                input = { title = "Blocked" },
            })
            test.not_nil(sink_ro_err)
            test.is_true(errors.is(sink_ro_err, errors.PERMISSION_DENIED))
        end)

        test.it("rejects mismatched connection_id when capability is bound", function()
            local scope = assert(security.named_scope("app:user"))
            local exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)
                :with_context({ connection_id = "conn-bound-a" })
            local res, err = exec:call("kickside.shopify.traits:get_shop_tool", {
                connection_id = "conn-other-b",
            })
            test.is_nil(err)
            test.is_false(res.success)
            test.is_true(tostring(res.error):find("does not match", 1, true) ~= nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
