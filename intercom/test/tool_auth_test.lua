-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Mandatory live create_policy.validate_private_context, schema/metadata,
-- exact-ID policy & narrow-scope enforcement, provider_http_egress_policy,
-- lifecycle & webhook policy isolation, pipe-table-free docs, negative-auth,
-- multi-user isolation, and live contract.get dispatch tests.

local test = require("test")
local registry = require("registry")
local contract = require("contract")
local funcs = require("funcs")
local hash = require("hash")
local json = require("json")
local security = require("security")
local uuid = require("uuid")
local component = require("component")
local create_policy = require("create_policy")

local function has_policy(pols: { string }, target: string): boolean
    for _, p in ipairs(pols) do
        if p == target then return true end
    end
    return false
end

local function define_tests()
    test.describe("intercom auth, create_policy, policies, isolation, docs, and live contracts", function()
        test.it("validates credential_schema live against create_policy.validate_private_context and checks all 4 contracts", function()
            local binding = assert(registry.get("kickside.intercom.connection:connection"))
            test.eq(binding.meta.provider, "intercom")
            test.eq(binding.meta.group, "Support")
            test.eq(binding.meta.icon, "tabler:message-circle")
            test.eq(binding.meta.read_access, "admin")
            test.eq(#binding.meta.secret_fields, 2)

            local sec_names: { [string]: boolean } = {}
            for _, sf in ipairs(binding.meta.secret_fields) do
                sec_names[sf.path[1]] = true
            end
            test.is_true(sec_names.access_token)
            test.is_true(sec_names.client_secret)

            -- Verify all 4 contracts declare context_required: [component_id]
            local contracts = binding.data.contracts
            test.eq(#contracts, 4)
            local seen_contracts: { [string]: boolean } = {}
            for _, c in ipairs(contracts) do
                seen_contracts[c.contract] = true
                test.eq(#c.context_required, 1)
                test.eq(c.context_required[1], "component_id")
            end
            test.is_true(seen_contracts["kickside.contract:component"])
            test.is_true(seen_contracts["kickside.connection:connection"])
            test.is_true(seen_contracts["kickside.contract:deletable"])
            test.is_true(seen_contracts["kickside.intercom:client"])

            -- Live create_policy.validate_private_context checks
            test.is_nil(create_policy.validate_private_context(binding, {
                access_token = "dG9r:valid_token_123",
                region = "eu",
                access_mode = "read_only",
                default_admin_id = "12345",
                client_secret = "wh_secret_123",
                timeout_seconds = "30",
            }))
            test.is_nil(create_policy.validate_private_context(binding, {
                access_token = "dG9r:minimal_token",
            }))
            test.not_nil(create_policy.validate_private_context(binding, {}))
            test.not_nil(create_policy.validate_private_context(binding, {
                access_token = "dG9r:tok",
                region = "ap",
            }))
            test.not_nil(create_policy.validate_private_context(binding, {
                access_token = "dG9r:tok",
                access_mode = "admin",
            }))
            test.not_nil(create_policy.validate_private_context(binding, {
                access_token = "dG9r:tok",
                timeout_seconds = 15, -- must be string per create_policy
            }))
            test.not_nil(create_policy.validate_private_context(binding, {
                access_token = "dG9r:tok",
                undeclared_field = "nope",
            }))
        end)

        test.it("exposes 9 read tools, 5 approval-gated write tools, 3 traits, 3 MCP presets, 3 sources, 1 sink, and 3 pipe-table-free docs", function()
            local read_tools = {
                "kickside.intercom.traits:intercom_get_workspace",
                "kickside.intercom.traits:intercom_list_conversations",
                "kickside.intercom.traits:intercom_get_conversation",
                "kickside.intercom.traits:intercom_search_conversations",
                "kickside.intercom.traits:intercom_list_contacts",
                "kickside.intercom.traits:intercom_get_contact",
                "kickside.intercom.traits:intercom_list_companies",
                "kickside.intercom.traits:intercom_list_articles",
                "kickside.intercom.traits:intercom_list_admins",
            }
            for _, id in ipairs(read_tools) do
                local e = assert(registry.get(id), id)
                test.eq(e.meta.type, "tool")
                test.is_true(e.meta.public, id)
                test.eq(#e.meta.mcp.required_scopes, 1)
                test.eq(e.meta.mcp.required_scopes[1], "state.read")
                local schema = assert(json.decode(e.meta.input_schema))
                test.is_false(schema.additionalProperties, id .. " must set additionalProperties=false")
            end

            local write_tools = {
                "kickside.intercom.traits:intercom_add_internal_note",
                "kickside.intercom.traits:intercom_reply_conversation",
                "kickside.intercom.traits:intercom_update_conversation_state",
                "kickside.intercom.traits:intercom_tag_conversation",
                "kickside.intercom.traits:intercom_create_or_update_contact",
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
                test.is_false(schema.additionalProperties, id .. " must set additionalProperties=false")
                test.not_nil(schema.properties.confirm, id .. " must declare confirm")
                local has_req = false
                for _, r in ipairs(schema.required or {}) do
                    if r == "confirm" then has_req = true end
                end
                test.is_true(has_req, id .. " must require confirm")
            end

            local t_reader = assert(registry.get("kickside.intercom.traits:intercom_reader"))
            test.eq(t_reader.meta.type, "agent.trait")
            test.eq(t_reader.meta.web_component, "kickside-connection-trait-picker")
            test.eq(#t_reader.data.tools, 9)

            local t_support = assert(registry.get("kickside.intercom.traits:intercom_support"))
            test.eq(t_support.meta.type, "agent.trait")
            test.eq(#t_support.data.tools, 13)

            local t_operator = assert(registry.get("kickside.intercom.traits:intercom_operator"))
            test.eq(t_operator.meta.type, "agent.trait")
            test.eq(#t_operator.data.tools, 14)

            test.eq(#assert(registry.get("kickside.intercom.traits:preset.reader")).meta.tool_ids, 9)
            test.eq(#assert(registry.get("kickside.intercom.traits:preset.support")).meta.tool_ids, 13)
            test.eq(#assert(registry.get("kickside.intercom.traits:preset.operator")).meta.tool_ids, 14)

            -- Verify sink port matches writable ABI and declares contract-aligned output_schema
            local sink_port = assert(registry.get("kickside.intercom.sink:intercom_conversation_note"))
            test.eq(sink_port.meta.type, "kickside.automation.port")
            test.not_nil(sink_port.data.operations.upsert)
            local sink_out_schema = assert(json.decode(sink_port.data.output_schema))
            test.eq(sink_out_schema.type, "object")
            test.eq(#sink_out_schema.required, 1)
            test.eq(sink_out_schema.required[1], "success")
            test.not_nil(sink_out_schema.properties.dest_ref)
            test.not_nil(sink_out_schema.properties.error)
            test.not_nil(sink_out_schema.properties.retry_after_ms)
            test.not_nil(sink_out_schema.allOf)
            test.not_nil(sink_out_schema["$defs"].DataError)
            local sink_binding = assert(registry.get("kickside.intercom.sink:conversation_note_sink"))
            test.eq(sink_binding.meta.delivery, "at_most_once")
            test.eq(sink_binding.meta.input_shape, "record")

            -- Verify 3 pipe-table-free doc pages
            for _, doc_id in ipairs({
                "kickside.intercom.docs:pages.setup",
                "kickside.intercom.docs:pages.safety_model",
                "kickside.intercom.docs:pages.support_sync_and_webhooks",
            }) do
                local doc = assert(registry.get(doc_id), doc_id)
                test.eq(doc.meta.type, "wippy.documentation.page")
                test.is_true(tostring(doc.data.path):sub(1, 20) == "connectors/intercom/")
                test.eq(doc.data.document_kind, "guide")
                test.eq(doc.data.status, "stable")
                local content = tostring(doc.data.content or "")
                test.is_true(#content > 300)
                test.is_true(content:find("\n|", 1, true) == nil, doc_id .. " must not contain markdown pipe tables")
                test.is_true(content:find("| ---", 1, true) == nil, doc_id .. " must not contain markdown pipe tables")
            end
        end)

        test.it("enforces exact-ID policies, zero tool shadowing, provider_http_egress_policy, and strict lifecycle/webhook isolation", function()
            for _, pol_id in ipairs({
                "kickside.intercom.security:module_access",
                "kickside.intercom.security:module_runtime",
                "kickside.intercom.security:reader_tools",
                "kickside.intercom.security:support_tools",
                "kickside.intercom.security:operator_tools",
            }) do
                local pol = assert(registry.get(pol_id), pol_id)
                local resources = pol.data.policy.resources
                test.is_true(#resources > 0)
                for _, res in ipairs(resources) do
                    test.is_true(tostring(res):find("*", 1, true) == nil, "wildcard not allowed in " .. pol_id .. ": " .. tostring(res))
                end
            end

            local actor = security.new_actor(uuid.v7(), {})
            local mod_access = assert(security.policy("kickside.intercom.security:module_access"))
            local mod_runtime = assert(security.policy("kickside.intercom.security:module_runtime"))
            local reader_pol = assert(security.policy("kickside.intercom.security:reader_tools"))
            local support_pol = assert(security.policy("kickside.intercom.security:support_tools"))
            local operator_pol = assert(security.policy("kickside.intercom.security:operator_tools"))
            local egress_pol = assert(security.policy("kickside.intercom.security:provider_http_egress_policy"))

            -- Zero tool shadowing in module_access / module_runtime
            for _, tool_id in ipairs({
                "kickside.intercom.traits:intercom_get_workspace",
                "kickside.intercom.traits:intercom_add_internal_note",
                "kickside.intercom.traits:intercom_create_or_update_contact",
            }) do
                test.eq(mod_access:evaluate(actor, "funcs.call", tool_id), "undefined")
                test.eq(mod_runtime:evaluate(actor, "funcs.call", tool_id), "undefined")
            end

            -- Split tool_access boundaries
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.intercom.traits:intercom_list_conversations"), "allow")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.intercom.traits:intercom_add_internal_note"), "undefined")
            test.eq(support_pol:evaluate(actor, "funcs.call", "kickside.intercom.traits:intercom_add_internal_note"), "allow")
            test.eq(support_pol:evaluate(actor, "funcs.call", "kickside.intercom.traits:intercom_create_or_update_contact"), "undefined")
            test.eq(operator_pol:evaluate(actor, "funcs.call", "kickside.intercom.traits:intercom_create_or_update_contact"), "allow")

            -- provider_http_egress_policy pins strictly to ^https://api(\.(eu|au))?\.intercom\.io(:443)?/
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.intercom.io/me"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.eu.intercom.io/conversations/search"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.au.intercom.io:443/articles"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.intercom.io.evil.com/me"), "deny")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.intercom.io:8443/me"), "deny")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.intercom.io@evil.com/me"), "deny")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://169.254.169.254/latest/meta-data"), "deny")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "http://api.intercom.io/me"), "deny")

            -- Pure lifecycle & webhook_normalize isolation: ZERO service import, ZERO policies
            for _, pure_id in ipairs({
                "kickside.intercom.connection:get_status",
                "kickside.intercom.connection:delete",
                "kickside.intercom.connection:normalize_webhook_payload",
            }) do
                local fn = assert(registry.get(pure_id), pure_id)
                local pols = fn.data and fn.data.security and fn.data.security.policies or {}
                test.eq(#pols, 0, pure_id .. " must have zero security policies")
                local imports = fn.data and fn.data.imports or {}
                test.is_nil(imports.service, pure_id .. " must not import service")
            end

            -- Secret-isolated verify_webhook_signature: secret policies ONLY, ZERO HTTP egress policies
            local ver_fn = assert(registry.get("kickside.intercom.connection:verify_webhook_signature"))
            local ver_pols = ver_fn.data and ver_fn.data.security and ver_fn.data.security.policies or {}
            test.eq(#ver_pols, 2)
            test.is_true(has_policy(ver_pols, "kickside.intercom.security:secret_context_dispatch"))
            test.is_true(has_policy(ver_pols, "kickside.intercom.security:secret_context_read"))
            test.is_false(has_policy(ver_pols, "kickside.intercom.security:provider_http_egress_policy"))
            test.is_nil((ver_fn.data and ver_fn.data.imports or {}).service)

            -- Outbound HTTP functions carry all 6 secret + egress policies
            local http_fns = {
                "kickside.intercom.connection:test_connection",
                "kickside.intercom.connection:discover_resources",
                "kickside.intercom.connection:get_workspace",
                "kickside.intercom.connection:add_internal_note",
                "kickside.intercom.traits:intercom_get_workspace",
                "kickside.intercom.traits:intercom_add_internal_note",
                "kickside.intercom.traits:intercom_create_or_update_contact",
                "kickside.intercom.source:pull_conversations",
                "kickside.intercom.source:pull_contacts",
                "kickside.intercom.source:pull_articles",
                "kickside.intercom.sink:conversation_note_write",
            }
            for _, fn_id in ipairs(http_fns) do
                local fn = assert(registry.get(fn_id), fn_id)
                local pols = fn.data and fn.data.security and fn.data.security.policies or {}
                test.is_true(has_policy(pols, "kickside.intercom.security:secret_context_dispatch"), fn_id)
                test.is_true(has_policy(pols, "kickside.intercom.security:secret_context_read"), fn_id)
                test.is_true(has_policy(pols, "kickside.intercom.security:provider_http_egress_policy"), fn_id)
                test.is_true(has_policy(pols, "kickside.intercom.security:deny_private_http"), fn_id)
                test.is_true(has_policy(pols, "kickside.intercom.security:deny_plain_http"), fn_id)
                test.is_true(has_policy(pols, "kickside.intercom.security:deny_metadata_http"), fn_id)
            end
        end)

        test.it("enforces live narrow-scope policy execution, multi-user isolation, and live contract.get dispatch across client, pullable, and writable", function()
            local owner_id = uuid.v4()
            local secret_token = "dG9r:ownerSecret_" .. uuid.v4()
            local client_secret = "cs_owner_" .. uuid.v4()
            local svc = assert(component.get_service())
            local reg = svc:register({
                component_id = owner_id,
                impl_id = "kickside.intercom.connection:connection",
                meta = { class = "connection", provider = "intercom", title = "Live Contract Intercom" },
                private_context = {
                    access_token = secret_token,
                    client_secret = client_secret,
                    region = "us",
                    access_mode = "read_only",
                    timeout_seconds = "15",
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            -- 1. Unauthenticated call denied
            local unauth_exec = funcs.new():with_scope(assert(security.new_scope({})))
            local _, u_err = unauth_exec:call("kickside.intercom.traits:intercom_get_workspace", { connection_id = owner_id })
            test.not_nil(u_err)

            -- 2. Live narrow-scope reader_tools actor: ALLOWED on read tools, DENIED on write tools
            local reader_scope = assert(security.new_scope({
                assert(security.policy("kickside.intercom.security:reader_tools")),
            }))
            local reader_exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(reader_scope)
            local r_ok, r_ok_err = reader_exec:call("app:narrow_caller", {
                target = "kickside.intercom.traits:intercom_get_workspace",
                payload = { connection_id = "" },
            })
            test.is_nil(r_ok_err, "reader_tools must allow entering read tool: " .. tostring(r_ok_err))
            test.is_false(r_ok.success)

            local _, rw_deny = reader_exec:call("app:narrow_caller", {
                target = "kickside.intercom.traits:intercom_add_internal_note",
                payload = { connection_id = owner_id, conversation_id = "conv_1", body = "blocked", confirm = true },
            })
            test.not_nil(rw_deny, "reader_tools must deny write tool")
            test.is_true(errors.is(rw_deny, errors.PERMISSION_DENIED), "rw_deny kind: " .. tostring(rw_deny))

            -- 3. Live narrow-scope support_tools actor: ALLOWED on note tool, DENIED on create_or_update_contact
            local support_scope = assert(security.new_scope({
                assert(security.policy("kickside.intercom.security:support_tools")),
            }))
            local support_exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(support_scope)
            local s_ok, s_ok_err = support_exec:call("app:narrow_caller", {
                target = "kickside.intercom.traits:intercom_add_internal_note",
                payload = { connection_id = "" },
            })
            test.is_nil(s_ok_err, "support_tools must allow entering conversation write tool: " .. tostring(s_ok_err))
            test.is_false(s_ok.success)

            local _, sc_deny = support_exec:call("app:narrow_caller", {
                target = "kickside.intercom.traits:intercom_create_or_update_contact",
                payload = { connection_id = owner_id, email = "x@example.com", confirm = true },
            })
            test.not_nil(sc_deny, "support_tools must deny create_or_update_contact")
            test.is_true(errors.is(sc_deny, errors.PERMISSION_DENIED), "sc_deny kind: " .. tostring(sc_deny))

            -- 3b. Live narrow-scope operator_tools actor: ALLOWED on create_or_update_contact
            local operator_scope = assert(security.new_scope({
                assert(security.policy("kickside.intercom.security:operator_tools")),
            }))
            local operator_exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(operator_scope)
            local o_ok, o_ok_err = operator_exec:call("app:narrow_caller", {
                target = "kickside.intercom.traits:intercom_create_or_update_contact",
                payload = { connection_id = "" },
            })
            test.is_nil(o_ok_err, "operator_tools must allow entering create_or_update_contact: " .. tostring(o_ok_err))
            test.is_false(o_ok.success)

            -- 4. Stranger with real app:user scope gets NOT_FOUND and zero secret leakage
            local user_scope = assert(security.new_scope({ assert(security.policy("app:user")) }))
            local stranger_exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(user_scope)
            local _, str_err = stranger_exec:call("kickside.intercom.traits:intercom_get_workspace", { connection_id = owner_id })
            test.not_nil(str_err, "stranger must be denied")
            test.is_true(errors.is(str_err, errors.NOT_FOUND), "str_err kind: " .. tostring(str_err))
            test.is_true(tostring(str_err):find(secret_token, 1, true) == nil)
            test.is_true(tostring(str_err):find(client_secret, 1, true) == nil)

            -- 5. Live contract.get("kickside.intercom:client") dispatch
            local client_def = assert(contract.get("kickside.intercom:client"))
            local client_inst, c_open_err = client_def:open("kickside.intercom.connection:connection", { component_id = owner_id })
            test.is_nil(c_open_err, "client open err: " .. tostring(c_open_err))
            test.not_nil(client_inst)

            local payload = '{"type":"notification_event","id":"notif_77","topic":"conversation.user.created","app_id":"app_1","created_at":1700000100,"data":{"item":{"type":"conversation","id":"conv_77","state":"open","updated_at":1700000100}}}'
            local sig = "sha1=" .. assert(hash.hmac_sha1(payload, client_secret))
            local vres, verr = client_inst:verify_webhook_signature({ payload = payload, signature = sig })
            test.is_nil(verr, "verify err: " .. tostring(verr))
            test.is_true(vres.valid, "verify valid")

            local nres, nerr = client_inst:normalize_webhook_payload({ payload = payload })
            test.is_nil(nerr, "normalize err: " .. tostring(nerr))
            test.is_true(nres.success, "normalize success")
            test.eq(nres.event.id, "notif_77")
            test.eq(nres.event.topic, "conversation.user.created")
            test.eq(nres.event.item.conversation_id, "conv_77")

            -- Admin-initiated conversation webhook MUST NOT attribute admin author.id as contact_id
            local admin_wh = '{"type":"notification_event","id":"notif_78","topic":"conversation.admin.replied","app_id":"app_1","created_at":1700000101,"data":{"item":{"type":"conversation","id":"conv_78","state":"open","source":{"author":{"type":"admin","id":"adm_900"}}}}}'
            local ares, aerr = client_inst:normalize_webhook_payload({ payload = admin_wh })
            test.is_nil(aerr)
            test.is_true(ares.success)
            test.eq(ares.event.item.conversation_id, "conv_78")
            test.eq(ares.event.item.author_type, "admin")
            test.is_nil(ares.event.item.contact_id, "admin author.id must not be misattributed as contact_id")

            -- User-initiated conversation webhook SHOULD attribute user author.id as contact_id
            local user_wh = '{"type":"notification_event","id":"notif_79","topic":"conversation.user.created","app_id":"app_1","created_at":1700000102,"data":{"item":{"type":"conversation","id":"conv_79","state":"open","source":{"author":{"type":"user","id":"usr_99"}}}}}'
            local ures, uerr = client_inst:normalize_webhook_payload({ payload = user_wh })
            test.is_nil(uerr)
            test.is_true(ures.success)
            test.eq(ures.event.item.author_type, "user")
            test.eq(ures.event.item.contact_id, "usr_99")

            local _, ro_err = client_inst:add_internal_note({ conversation_id = "conv_77", body = "note", confirm = true })
            test.not_nil(ro_err, "read_only must deny add_internal_note")
            test.is_true(errors.is(ro_err, errors.PERMISSION_DENIED), "ro_err kind: " .. tostring(ro_err))

            -- 6. Live contract.get("kickside.data:pullable") dispatch on all 3 sources (0 HTTP via invalid_config)
            local pullable = assert(contract.get("kickside.data:pullable"))
            for _, spec in ipairs({
                { binding = "kickside.intercom.source:conversations_source", cfg = { state = "invalid_state" } },
                { binding = "kickside.intercom.source:contacts_source", cfg = { role = "invalid_role" } },
                { binding = "kickside.intercom.source:articles_source", cfg = { state = "archived" } },
            }) do
                local src, s_err = pullable:with_context({ component_id = owner_id }):open(spec.binding)
                test.is_nil(s_err, spec.binding)
                local pr, perr = src:pull({ cursor = nil, config = spec.cfg, limit = 5 })
                test.is_nil(perr, spec.binding)
                test.is_false(pr.success)
                test.eq(pr.error.code, "invalid_config")
            end

            -- 7. Live contract.get("kickside.data:writable") dispatch on conversation_note_sink
            local writable_def = assert(contract.get("kickside.data:writable"))
            local sink_inst, sink_open_err = writable_def:open("kickside.intercom.sink:conversation_note_sink")
            test.is_nil(sink_open_err)
            local wr, werr = sink_inst:write({
                origin = "auto_live",
                identity_key = "ik1",
                idempotency_key = "idemp1",
                config = { connection_id = owner_id },
                input = { conversation_id = "conv_77", body = "Blocked on read_only" },
            })
            test.is_nil(werr)
            test.is_false(wr.success)
            test.eq(wr.error.code, "permission_denied")

            -- 8. Bound connection_id mismatch rejected
            local bound_exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(user_scope)
                :with_context({ connection_id = "conn-a" })
            local br, berr = bound_exec:call("kickside.intercom.traits:intercom_get_workspace", { connection_id = "conn-b" })
            test.is_nil(berr)
            test.is_false(br.success)
            test.is_true(tostring(br.error):find("does not match", 1, true) ~= nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
