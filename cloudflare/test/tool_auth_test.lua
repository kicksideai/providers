-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Mandatory negative-auth, multi-user isolation, component READ vs WRITE ACL
-- isolation, exact-ID policy evaluation (egress + reader_tools + operator_tools),
-- base.get_status delegation (no live HTTP probe), schema/metadata, approval gate,
-- tiered trait, Automation Source contract dispatch, documentation page, and
-- kickside.cloudflare:client contract tests.

local test = require("test")
local registry = require("registry")
local contract = require("contract")
local funcs = require("funcs")
local json = require("json")
local security = require("security")
local uuid = require("uuid")
local component = require("component")

local ZONE_A = "abcdef0123456789abcdef0123456789"
local REC_1  = "372e67954025e0ba6aaa6d586b9e0b59"

local function define_tests()
    test.describe("cloudflare auth, metadata, schema, policies, sources, docs, and contract", function()
        test.it("declares connection metadata, read_access admin, secret_fields, tabler icon, and schema fields", function()
            local binding = assert(registry.get("kickside.cloudflare.connection:connection"))
            test.eq(binding.meta.provider, "cloudflare")
            test.eq(binding.meta.group, "Infrastructure")
            test.eq(binding.meta.icon, "tabler:cloud")
            test.eq(binding.meta.read_access, "admin")
            test.eq(#binding.meta.secret_fields, 1)
            test.eq(binding.meta.secret_fields[1].path[1], "api_token")

            local by_key = {}
            for _, f in ipairs(binding.meta.credential_schema.fields) do
                by_key[f.key] = f
            end
            test.eq(by_key.api_token.type, "password")
            test.is_true(by_key.api_token.required)
            test.eq(by_key.access_mode.default, "read_only")
            test.eq(by_key.account_id.type, "text")
            test.is_true(by_key.zone_allowlist.advanced)
            test.is_true(by_key.bucket_allowlist.advanced)
            test.is_true(by_key.timeout_seconds.advanced)
            test.eq(by_key.timeout_seconds.type, "text")
            test.eq(by_key.timeout_seconds.default, "30")

            -- get_status delegates to base_connection and does not require secret/egress policies
            local gs = assert(registry.get("kickside.cloudflare.connection:get_status"))
            test.is_nil(gs.data.security)
        end)

        test.it("exposes 15 read tools, 10 approval-gated mutating tools, 4 tiered traits, 4 MCP presets, 2 sources, and 2 doc pages", function()
            local read_tools = {
                "kickside.cloudflare.traits:verify_token_tool",
                "kickside.cloudflare.traits:list_accounts_tool",
                "kickside.cloudflare.traits:get_account_tool",
                "kickside.cloudflare.traits:list_r2_buckets_tool",
                "kickside.cloudflare.traits:get_r2_bucket_tool",
                "kickside.cloudflare.traits:get_r2_bucket_cors_tool",
                "kickside.cloudflare.traits:get_r2_bucket_lifecycle_tool",
                "kickside.cloudflare.traits:get_r2_bucket_domains_tool",
                "kickside.cloudflare.traits:list_zones_tool",
                "kickside.cloudflare.traits:get_zone_tool",
                "kickside.cloudflare.traits:list_dns_records_tool",
                "kickside.cloudflare.traits:get_dns_record_tool",
                "kickside.cloudflare.traits:list_workers_tool",
                "kickside.cloudflare.traits:list_kv_namespaces_tool",
                "kickside.cloudflare.traits:list_tunnels_tool",
            }
            for _, id in ipairs(read_tools) do
                local e = assert(registry.get(id), id)
                test.eq(e.meta.type, "tool")
                test.is_true(e.meta.public, id)
                test.eq(#e.meta.mcp.required_scopes, 1)
                test.eq(e.meta.mcp.required_scopes[1], "state.read")
            end

            local write_tools = {
                "kickside.cloudflare.traits:create_r2_bucket_tool",
                "kickside.cloudflare.traits:delete_r2_bucket_tool",
                "kickside.cloudflare.traits:put_r2_bucket_cors_tool",
                "kickside.cloudflare.traits:delete_r2_bucket_cors_tool",
                "kickside.cloudflare.traits:put_r2_bucket_lifecycle_tool",
                "kickside.cloudflare.traits:delete_r2_bucket_lifecycle_tool",
                "kickside.cloudflare.traits:create_dns_record_tool",
                "kickside.cloudflare.traits:update_dns_record_tool",
                "kickside.cloudflare.traits:delete_dns_record_tool",
                "kickside.cloudflare.traits:purge_cache_tool",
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
                "kickside.cloudflare.traits:delete_r2_bucket_tool",
                "kickside.cloudflare.traits:delete_r2_bucket_cors_tool",
                "kickside.cloudflare.traits:delete_r2_bucket_lifecycle_tool",
                "kickside.cloudflare.traits:delete_dns_record_tool",
                "kickside.cloudflare.traits:purge_cache_tool",
            }) do
                local e = assert(registry.get(id), id)
                local schema = assert(json.decode(e.meta.input_schema))
                test.is_true(schema.properties.confirm ~= nil, id)
                test.eq(schema.properties.confirm.const, true)
            end

            local reader = assert(registry.get("kickside.cloudflare.traits:cloudflare_reader"))
            test.eq(reader.meta.type, "agent.trait")
            test.is_true(reader.meta.public)
            test.eq(#reader.data.tools, 15)

            local r2_op = assert(registry.get("kickside.cloudflare.traits:cloudflare_r2_operator"))
            test.eq(r2_op.meta.type, "agent.trait")
            test.is_true(r2_op.meta.public)
            test.eq(#r2_op.data.tools, 21)

            local dns_op = assert(registry.get("kickside.cloudflare.traits:cloudflare_dns_operator"))
            test.eq(dns_op.meta.type, "agent.trait")
            test.is_true(dns_op.meta.public)
            test.eq(#dns_op.data.tools, 19)

            local full_op = assert(registry.get("kickside.cloudflare.traits:cloudflare_operator"))
            test.eq(full_op.meta.type, "agent.trait")
            test.is_true(full_op.meta.public)
            test.eq(#full_op.data.tools, 25)

            test.eq(assert(registry.get("kickside.cloudflare.traits:preset.reader")).meta.type, "mcp.preset")
            test.eq(assert(registry.get("kickside.cloudflare.traits:preset.r2_operator")).meta.type, "mcp.preset")
            test.eq(assert(registry.get("kickside.cloudflare.traits:preset.dns_operator")).meta.type, "mcp.preset")
            test.eq(assert(registry.get("kickside.cloudflare.traits:preset.operator")).meta.type, "mcp.preset")

            -- Automation Sources & Ports metadata (canonical wc-schema-form pickers, no invented class)
            local r2_src = assert(registry.get("kickside.cloudflare.source:r2_buckets_source"))
            test.is_nil(r2_src.meta.class)
            local dns_src = assert(registry.get("kickside.cloudflare.source:dns_records_source"))
            test.is_nil(dns_src.meta.class)

            local r2_port = assert(registry.get("kickside.cloudflare.source:r2_buckets"))
            test.eq(r2_port.meta.type, "kickside.automation.port")
            test.eq(r2_port.data.config_schema.account_id.picker, "wc-schema-form")
            test.eq(r2_port.data.config_schema.account_id.title, "Account ID")
            test.eq(r2_port.data.config_schema.name_contains.picker, "wc-schema-form")

            local dns_port = assert(registry.get("kickside.cloudflare.source:dns_records"))
            test.eq(dns_port.meta.type, "kickside.automation.port")
            test.eq(dns_port.data.config_schema.zone_id.picker, "wc-schema-form")
            test.eq(dns_port.data.config_schema.zone_id.title, "Zone ID")
            test.eq(dns_port.data.config_schema.name.picker, "wc-schema-form")
            test.eq(dns_port.data.config_schema.content.picker, "wc-schema-form")
            test.eq(dns_port.data.config_schema.proxied.picker, "wc-schema-form")

            -- Documentation pages
            for _, doc_id in ipairs({
                "kickside.cloudflare.docs:guide.setup",
                "kickside.cloudflare.docs:guide.r2_dns_composition",
            }) do
                local doc = assert(registry.get(doc_id), doc_id)
                test.eq(doc.meta.type, "wippy.documentation.page")
                test.eq(doc.data.document_kind, "guide")
                test.eq(doc.data.status, "stable")
                test.is_true(type(doc.data.content) == "string" and #doc.data.content > 100)
            end
        end)

        test.it("evaluates exact-ID policies, reader_tools vs operator_tools, and HTTP egress/SSRF policies directly", function()
            local actor = security.new_actor("policy-eval-user", {})

            for _, pol_id in ipairs({
                "kickside.cloudflare.security:module_access",
                "kickside.cloudflare.security:module_runtime",
                "kickside.cloudflare.security:reader_tools",
                "kickside.cloudflare.security:r2_operator_tools",
                "kickside.cloudflare.security:dns_operator_tools",
                "kickside.cloudflare.security:operator_tools",
            }) do
                local pol = assert(registry.get(pol_id), pol_id)
                local resources = pol.data.policy.resources
                test.is_true(#resources > 0)
                for _, res in ipairs(resources) do
                    test.is_true(tostring(res):find("*", 1, true) == nil, "wildcard not allowed in " .. pol_id .. ": " .. tostring(res))
                end
            end

            -- Evaluate module_access / module_runtime: MUST NOT shadow reader_tools / operator_tools
            local mod_access = assert(security.policy("kickside.cloudflare.security:module_access"))
            local mod_runtime = assert(security.policy("kickside.cloudflare.security:module_runtime"))
            local reader_pol = assert(security.policy("kickside.cloudflare.security:reader_tools"))
            local op_pol = assert(security.policy("kickside.cloudflare.security:operator_tools"))

            local full_op_trait = assert(registry.get("kickside.cloudflare.traits:cloudflare_operator"))
            for _, tid in ipairs(full_op_trait.data.tools) do
                test.eq(mod_access:evaluate(actor, "funcs.call", tid), "undefined", "module_access must not shadow " .. tid)
                test.eq(mod_runtime:evaluate(actor, "funcs.call", tid), "undefined", "module_runtime must not shadow " .. tid)
            end

            local reader_trait = assert(registry.get("kickside.cloudflare.traits:cloudflare_reader"))
            for _, tid in ipairs(reader_trait.data.tools) do
                test.eq(reader_pol:evaluate(actor, "funcs.call", tid), "allow", "reader_tools must allow " .. tid)
                test.eq(op_pol:evaluate(actor, "funcs.call", tid), "allow", "operator_tools must allow read tool " .. tid)
            end

            -- Least-privilege execution test using restricted scopes (NO wildcard app:user)
            -- Runs via app:scope_dispatch_stub so the Wippy runtime enforces funcs.call
            -- against the caller's restricted ambient scope (reader_scope vs operator_scope).
            -- Includes only narrow component_runtime_db (db_config + app:db) so read_runtime_context
            -- executes real SQL ACL lookups without granting any tool or wildcard privileges.
            local restricted_actor = security.new_actor(uuid.v7(), {})
            local cmp_db_pol = assert(security.policy("app:component_runtime_db"))
            local reader_scope = assert(security.new_scope({ cmp_db_pol, mod_access, mod_runtime, reader_pol }))
            local operator_scope = assert(security.new_scope({ cmp_db_pol, mod_access, mod_runtime, op_pol }))
            local missing_conn = uuid.v7()

            test.eq(reader_scope:evaluate(restricted_actor, "funcs.call", "kickside.cloudflare.traits:list_zones_tool"), "allow")
            test.eq(reader_scope:evaluate(restricted_actor, "funcs.call", "kickside.cloudflare.traits:create_r2_bucket_tool"), "undefined")
            test.eq(operator_scope:evaluate(restricted_actor, "funcs.call", "kickside.cloudflare.traits:list_zones_tool"), "allow")
            test.eq(operator_scope:evaluate(restricted_actor, "funcs.call", "kickside.cloudflare.traits:create_r2_bucket_tool"), "allow")

            local reader_exec = funcs.new():with_actor(restricted_actor):with_scope(reader_scope)
            -- Read tool admitted by reader_scope -> reaches handler -> NOT_FOUND on missing connection
            local _, r_read_err = reader_exec:call("app:scope_dispatch_stub", {
                target = "kickside.cloudflare.traits:list_zones_tool",
                args = { connection_id = missing_conn },
            })
            test.not_nil(r_read_err)
            test.is_true(errors.is(r_read_err, errors.NOT_FOUND), "reader_scope should admit read tool, got: " .. tostring(r_read_err))

            -- Write tools DENIED by reader_scope at Wippy runtime policy layer (PERMISSION_DENIED)
            local _, r_write_err = reader_exec:call("app:scope_dispatch_stub", {
                target = "kickside.cloudflare.traits:create_r2_bucket_tool",
                args = { connection_id = missing_conn, bucket_name = "test-bucket" },
            })
            test.not_nil(r_write_err)
            test.is_true(errors.is(r_write_err, errors.PERMISSION_DENIED), "reader_scope must deny write tool, got: " .. tostring(r_write_err))

            local _, r_purge_err = reader_exec:call("app:scope_dispatch_stub", {
                target = "kickside.cloudflare.traits:purge_cache_tool",
                args = { connection_id = missing_conn, zone_id = ZONE_A, purge_everything = true, confirm = true },
            })
            test.not_nil(r_purge_err)
            test.is_true(errors.is(r_purge_err, errors.PERMISSION_DENIED), "reader_scope must deny purge tool, got: " .. tostring(r_purge_err))

            -- Operator scope admits BOTH read and write tools (reaches handler -> NOT_FOUND on missing connection)
            local op_exec = funcs.new():with_actor(restricted_actor):with_scope(operator_scope)
            local _, o_read_err = op_exec:call("app:scope_dispatch_stub", {
                target = "kickside.cloudflare.traits:list_zones_tool",
                args = { connection_id = missing_conn },
            })
            test.not_nil(o_read_err)
            test.is_true(errors.is(o_read_err, errors.NOT_FOUND), "operator_scope should admit read tool, got: " .. tostring(o_read_err))

            local _, o_write_err = op_exec:call("app:scope_dispatch_stub", {
                target = "kickside.cloudflare.traits:create_r2_bucket_tool",
                args = { connection_id = missing_conn, bucket_name = "test-bucket" },
            })
            test.not_nil(o_write_err)
            test.is_true(errors.is(o_write_err, errors.NOT_FOUND), "operator_scope should admit write tool, got: " .. tostring(o_write_err))

            -- operator_tools is a true superset including cloudflare_reader and preset.reader
            test.eq(op_pol:evaluate(actor, "registry.get", "kickside.cloudflare.traits:cloudflare_reader"), "allow")
            test.eq(op_pol:evaluate(actor, "registry.get", "kickside.cloudflare.traits:preset.reader"), "allow")

            for _, trait_id in ipairs({
                "kickside.cloudflare.traits:cloudflare_r2_operator",
                "kickside.cloudflare.traits:cloudflare_dns_operator",
                "kickside.cloudflare.traits:cloudflare_operator",
            }) do
                local tr = assert(registry.get(trait_id), trait_id)
                test.eq(op_pol:evaluate(actor, "registry.get", trait_id), "allow", trait_id)
                for _, tid in ipairs(tr.data.tools) do
                    test.eq(op_pol:evaluate(actor, "funcs.call", tid), "allow", "operator_tools must allow " .. tid)
                end
            end

            for _, preset_id in ipairs({
                "kickside.cloudflare.traits:preset.r2_operator",
                "kickside.cloudflare.traits:preset.dns_operator",
                "kickside.cloudflare.traits:preset.operator",
            }) do
                local pr = assert(registry.get(preset_id), preset_id)
                test.eq(op_pol:evaluate(actor, "registry.get", preset_id), "allow", preset_id)
                for _, tid in ipairs(pr.meta.tool_ids) do
                    test.eq(op_pol:evaluate(actor, "funcs.call", tid), "allow", "operator_tools must allow preset tool " .. tid)
                end
            end

            -- reader_tools must NOT grant write tools
            for _, wid in ipairs({
                "kickside.cloudflare.traits:create_r2_bucket_tool",
                "kickside.cloudflare.traits:delete_r2_bucket_tool",
                "kickside.cloudflare.traits:delete_r2_bucket_cors_tool",
                "kickside.cloudflare.traits:delete_r2_bucket_lifecycle_tool",
                "kickside.cloudflare.traits:delete_dns_record_tool",
                "kickside.cloudflare.traits:purge_cache_tool",
            }) do
                test.eq(reader_pol:evaluate(actor, "funcs.call", wid), "undefined", "reader_tools must not allow " .. wid)
            end

            -- Split r2_operator_tools and dns_operator_tools enforce role separation
            local r2_pol = assert(security.policy("kickside.cloudflare.security:r2_operator_tools"))
            local dns_pol = assert(security.policy("kickside.cloudflare.security:dns_operator_tools"))
            test.eq(r2_pol:evaluate(actor, "funcs.call", "kickside.cloudflare.traits:delete_r2_bucket_tool"), "allow")
            test.eq(r2_pol:evaluate(actor, "funcs.call", "kickside.cloudflare.traits:delete_r2_bucket_cors_tool"), "allow")
            test.eq(r2_pol:evaluate(actor, "funcs.call", "kickside.cloudflare.traits:delete_r2_bucket_lifecycle_tool"), "allow")
            test.eq(r2_pol:evaluate(actor, "funcs.call", "kickside.cloudflare.traits:list_zones_tool"), "allow")
            test.eq(r2_pol:evaluate(actor, "funcs.call", "kickside.cloudflare.traits:delete_dns_record_tool"), "undefined")
            test.eq(r2_pol:evaluate(actor, "funcs.call", "kickside.cloudflare.traits:purge_cache_tool"), "undefined")

            test.eq(dns_pol:evaluate(actor, "funcs.call", "kickside.cloudflare.traits:delete_dns_record_tool"), "allow")
            test.eq(dns_pol:evaluate(actor, "funcs.call", "kickside.cloudflare.traits:purge_cache_tool"), "allow")
            test.eq(dns_pol:evaluate(actor, "funcs.call", "kickside.cloudflare.traits:list_r2_buckets_tool"), "allow")
            test.eq(dns_pol:evaluate(actor, "funcs.call", "kickside.cloudflare.traits:delete_r2_bucket_tool"), "undefined")
            test.eq(dns_pol:evaluate(actor, "funcs.call", "kickside.cloudflare.traits:create_r2_bucket_tool"), "undefined")

            -- Evaluate HTTP egress + SSRF deny policies directly
            local egress_pol = assert(security.policy("kickside.cloudflare.security:provider_http_egress_policy"))
            local deny_priv = assert(security.policy("kickside.cloudflare.security:deny_private_http"))
            local deny_plain = assert(security.policy("kickside.cloudflare.security:deny_plain_http"))
            local deny_meta = assert(security.policy("kickside.cloudflare.security:deny_metadata_http"))
            local net_scope = assert(security.new_scope({ egress_pol, deny_priv, deny_plain, deny_meta }))

            test.eq(net_scope:evaluate(actor, "http_client.request", "https://api.cloudflare.com/client/v4/zones"), "allow")
            test.eq(net_scope:evaluate(actor, "http_client.request", "http://api.cloudflare.com/client/v4/zones"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.request", "https://100.100.100.200/latest/meta-data"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.request", "http://100.100.100.200/latest/meta-data"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.request", "https://[::ffff:100.100.100.200]/latest/meta-data"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.request", "http://[::ffff:100.100.100.200]/latest/meta-data"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.request", "https://169.254.169.254/latest/meta-data"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.request", "https://metadata.google.internal/computeMetadata/v1/"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.request", "https://evil.example/client/v4/zones"), "undefined")
            test.eq(net_scope:evaluate(actor, "http_client.private_ip", "127.0.0.1"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.private_ip", "10.0.0.1"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.insecure_tls", "api.cloudflare.com"), "deny")
            test.eq(net_scope:evaluate(actor, "http_client.unix_socket", "/var/run/docker.sock"), "deny")
        end)

        test.it("denies unauthenticated calls and hides unknown or foreign connections as NOT_FOUND without leaking tokens", function()
            local missing_id = uuid.v7()
            local unauth_exec = funcs.new():with_scope(assert(security.new_scope({})))
            local _, u_err = unauth_exec:call("kickside.cloudflare.traits:list_zones_tool", {
                connection_id = missing_id,
            })
            test.not_nil(u_err)

            local scope = assert(security.named_scope("app:user"))
            local stranger_exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(scope)

            local secret = "cf_privateSecret_" .. uuid.v4()
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.cloudflare.connection:connection",
                meta = { class = "connection", provider = "cloudflare", title = "Owner Cloudflare" },
                private_context = {
                    api_token = secret,
                    access_mode = "read_write",
                },
            })
            test.is_true(reg.success, tostring(reg.error))
            test.is_true(tostring(reg):find(secret, 1, true) == nil)

            local _, nf_err = stranger_exec:call("kickside.cloudflare.traits:list_zones_tool", {
                connection_id = missing_id,
            })
            test.not_nil(nf_err)
            test.is_true(errors.is(nf_err, errors.NOT_FOUND))

            local _, f_err = stranger_exec:call("kickside.cloudflare.traits:list_zones_tool", {
                connection_id = conn_id,
            })
            test.not_nil(f_err)
            test.is_true(errors.is(f_err, errors.NOT_FOUND))
            test.is_true(tostring(f_err):find(secret, 1, true) == nil)

            local _, w_err = stranger_exec:call("kickside.cloudflare.traits:purge_cache_tool", {
                connection_id = conn_id,
                zone_id = ZONE_A,
                purge_everything = true,
                confirm = true,
            })
            test.not_nil(w_err)
            test.is_true(errors.is(w_err, errors.NOT_FOUND))
            test.is_true(tostring(w_err):find(secret, 1, true) == nil)
        end)

        test.it("enforces component READ vs WRITE ACL isolation on shared read_write connections", function()
            local secret = "cf_aclTestSecret_" .. uuid.v4()
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.cloudflare.connection:connection",
                meta = { class = "connection", provider = "cloudflare", title = "Shared Cloudflare" },
                private_context = {
                    api_token = secret,
                    access_mode = "read_write",
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            local reader_user_id = uuid.v7()
            local grant = svc:grant_subtree({
                root_component_id = conn_id,
                subject = {
                    subject_id = reader_user_id,
                    subject_type = "user",
                },
                access_mask = component.ACCESS.READ,
            })
            test.is_true(grant.success, tostring(grant.error))

            local scope = assert(security.named_scope("app:user"))
            local reader_exec = funcs.new():with_actor(security.new_actor(reader_user_id, {})):with_scope(scope)

            -- Positive READ check: reader_user_id HAS component.ACCESS.READ, so load_connection succeeds
            -- and reaches input validation (tool_result domain_error for missing account_id, NOT NOT_FOUND).
            local read_res, read_err = reader_exec:call("kickside.cloudflare.traits:list_r2_buckets_tool", {
                connection_id = conn_id,
            })
            test.is_nil(read_err)
            test.eq(type(read_res), "table")
            test.is_false(read_res.success)
            test.is_true(tostring(read_res.error):find("account_id", 1, true) ~= nil)
            test.is_true(tostring(read_res.error):find(secret, 1, true) == nil)

            -- Negative WRITE check: reader_user_id lacks component.ACCESS.WRITE, so mutation fails as NOT_FOUND.
            local _, write_err = reader_exec:call("kickside.cloudflare.traits:delete_dns_record_tool", {
                connection_id = conn_id,
                zone_id = ZONE_A,
                record_id = REC_1,
                confirm = true,
            })
            test.not_nil(write_err)
            test.is_true(errors.is(write_err, errors.NOT_FOUND))
            test.is_true(tostring(write_err):find(secret, 1, true) == nil)
        end)

        test.it("invokes connection:get_status without HTTP, kickside.cloudflare:client contract, and kickside.data:pullable via contract", function()
            local svc = assert(component.get_service())

            local ro_id = uuid.v4()
            local reg_ro = svc:register({
                component_id = ro_id,
                impl_id = "kickside.cloudflare.connection:connection",
                meta = { class = "connection", provider = "cloudflare", title = "RO Contract Cloudflare" },
                private_context = {
                    api_token = "cf_contractStub00001111",
                    access_mode = "read_only",
                },
            })
            test.is_true(reg_ro.success, tostring(reg_ro.error))

            -- connection:get_status delegates to base.get_status (no live HTTP probe)
            local conn_def = assert(contract.get("kickside.connection:connection"))
            local conn_inst, conn_o_err = conn_def:open("kickside.cloudflare.connection:connection", { component_id = ro_id })
            test.is_nil(conn_o_err)
            local status_res, status_err = conn_inst:get_status({})
            test.is_nil(status_err)
            test.not_nil(status_res)
            test.is_true(status_res.success)

            -- connection:test_connection invoked through contract returns canonical {success, details?, error?} shape
            local tc_res, tc_err = conn_inst:test_connection({})
            if tc_err ~= nil then
                test.is_true(errors.is(tc_err, errors.UNAVAILABLE), "unexpected test_connection error: " .. tostring(tc_err))
                test.is_true(tostring(tc_err):find("cf_contractStub00001111", 1, true) == nil)
            else
                test.eq(type(tc_res), "table")
                test.eq(type(tc_res.success), "boolean")
                if tc_res.success == true then
                    test.eq(type(tc_res.details), "table")
                else
                    test.eq(type(tc_res.error), "string")
                    test.is_true(tostring(tc_res.error):find("cf_contractStub00001111", 1, true) == nil)
                end
            end

            -- connection:discover_resources invoked through contract enforces strict {success, resources, next_cursor, error} keys
            local disc_res, disc_err = conn_inst:discover_resources({ type = "unknown_type" })
            test.is_nil(disc_err)
            test.eq(type(disc_res), "table")
            test.is_true(disc_res.success)
            test.eq(#disc_res.resources, 0)
            local allowed_disc = { success = true, resources = true, next_cursor = true, error = true }
            for k, _ in pairs(disc_res) do
                test.is_true(allowed_disc[k] == true, "undeclared discover_resources key: " .. tostring(k))
            end

            local disc_live, disc_live_err = conn_inst:discover_resources({})
            if disc_live_err ~= nil then
                test.is_true(errors.is(disc_live_err, errors.UNAVAILABLE), "unexpected discover_resources error: " .. tostring(disc_live_err))
                test.is_true(tostring(disc_live_err):find("cf_contractStub00001111", 1, true) == nil)
            else
                test.eq(type(disc_live), "table")
                test.eq(type(disc_live.success), "boolean")
                for k, _ in pairs(disc_live) do
                    test.is_true(allowed_disc[k] == true, "undeclared discover_resources key: " .. tostring(k))
                end
                test.is_true(tostring(disc_live.error or ""):find("cf_contractStub00001111", 1, true) == nil)
            end

            -- kickside.cloudflare:client contract
            local def = assert(contract.get("kickside.cloudflare:client"))
            local ro_inst, o_err = def:open("kickside.cloudflare.connection:connection", { component_id = ro_id })
            test.is_nil(o_err)
            test.not_nil(ro_inst)

            local _, create_err = ro_inst:create_r2_bucket({ bucket_name = "ml-test-bucket" })
            test.not_nil(create_err)
            test.is_true(errors.is(create_err, errors.PERMISSION_DENIED))

            local rw_id = uuid.v4()
            local reg_rw = svc:register({
                component_id = rw_id,
                impl_id = "kickside.cloudflare.connection:connection",
                meta = { class = "connection", provider = "cloudflare", title = "RW Contract Cloudflare" },
                private_context = {
                    api_token = "cf_contractStub00002222",
                    access_mode = "read_write",
                },
            })
            test.is_true(reg_rw.success, tostring(reg_rw.error))

            local rw_inst, rw_o_err = def:open("kickside.cloudflare.connection:connection", { component_id = rw_id })
            test.is_nil(rw_o_err)
            local _, conf_err = rw_inst:purge_cache({ zone_id = ZONE_A, purge_everything = true })
            test.not_nil(conf_err)
            test.is_true(errors.is(conf_err, errors.INVALID))

            -- kickside.data:pullable contract dispatch for both sources returns valid DataError envelopes on invalid config / missing conn
            local pull_def = assert(contract.get("kickside.data:pullable"))
            local r2_inst, r2_o_err = pull_def:open("kickside.cloudflare.source:r2_buckets_source", { component_id = ro_id })
            test.is_nil(r2_o_err)
            -- Missing account_id (none on connection or config) -> structured invalid_config DataError
            local r2_res, r2_call_err = r2_inst:pull({ cursor = nil, config = {}, limit = 10 })
            test.is_nil(r2_call_err)
            test.is_false(r2_res.success)
            test.eq(r2_res.error.code, "invalid_config")
            test.is_nil(r2_res.items)
            test.is_nil(r2_res.next_cursor)

            -- Mismatched config.connection_id against bound component_id must fail closed with permission_denied
            local r2_mis, r2_mis_err = r2_inst:pull({ cursor = nil, config = { connection_id = rw_id }, limit = 10 })
            test.is_nil(r2_mis_err)
            test.is_false(r2_mis.success)
            test.eq(r2_mis.error.code, "permission_denied")
            test.is_nil(r2_mis.items)

            local dns_inst, dns_o_err = pull_def:open("kickside.cloudflare.source:dns_records_source", { component_id = ro_id })
            test.is_nil(dns_o_err)
            local dns_res, dns_call_err = dns_inst:pull({ cursor = nil, config = {}, limit = 10 })
            test.is_nil(dns_call_err)
            test.is_false(dns_res.success)
            test.eq(dns_res.error.code, "invalid_config")
            test.is_nil(dns_res.items)

            local dns_mis, dns_mis_err = dns_inst:pull({ cursor = nil, config = { connection_id = rw_id, zone_id = ZONE_A }, limit = 10 })
            test.is_nil(dns_mis_err)
            test.is_false(dns_mis.success)
            test.eq(dns_mis.error.code, "permission_denied")
            test.is_nil(dns_mis.items)

            -- reconcile.pull_keys dispatch via funcs.call (both invalid_config and component_id mismatch)
            local keys_res, keys_err = funcs.call("kickside.cloudflare.source:pull_dns_records_keys", {
                cursor = nil,
                config = { connection_id = ro_id },
                component_id = ro_id,
                limit = 10,
            })
            test.is_nil(keys_err)
            test.is_false(keys_res.success)
            test.eq(keys_res.error.code, "invalid_config")

            local keys_mis, keys_mis_err = funcs.new():with_context({ component_id = ro_id }):call("kickside.cloudflare.source:pull_r2_buckets_keys", {
                cursor = nil,
                config = { connection_id = rw_id },
                limit = 10,
            })
            test.is_nil(keys_mis_err)
            test.is_false(keys_mis.success)
            test.eq(keys_mis.error.code, "permission_denied")
        end)

        test.it("rejects mismatched connection_id when capability is bound", function()
            local scope = assert(security.named_scope("app:user"))
            local exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)
                :with_context({ connection_id = "conn-bound-a" })
            local res, err = exec:call("kickside.cloudflare.traits:list_zones_tool", {
                connection_id = "conn-other-b",
            })
            test.is_nil(err)
            test.is_false(res.success)
            test.is_true(tostring(res.error):find("does not match", 1, true) ~= nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
