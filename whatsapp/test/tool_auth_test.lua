-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Mandatory negative-auth, multi-user isolation, create_policy.validate_private_context,
-- exact-ID policy evaluation, no-shadowing split tool_access verification,
-- provider_http_egress_policy + metadata deny verification, schema/metadata checks,
-- confirm guardrails, pipe-table-free docs pages, and real least-privilege contract tests.

local test = require("test")
local registry = require("registry")
local contract = require("contract")
local crypto = require("crypto")
local funcs = require("funcs")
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
    test.describe("whatsapp auth, metadata, create_policy, policies, docs, and contract", function()
        test.it("declares connection metadata, read_access admin, secret_fields, and validates via create_policy.validate_private_context", function()
            local binding = assert(registry.get("kickside.whatsapp.connection:connection"))
            test.eq(binding.meta.provider, "whatsapp")
            test.eq(binding.meta.group, "Messaging")
            test.eq(binding.meta.icon, "tabler:brand-whatsapp")
            test.eq(binding.meta.read_access, "admin")
            test.eq(#binding.meta.secret_fields, 3)

            local secret_set = {}
            for _, sf in ipairs(binding.meta.secret_fields) do
                secret_set[sf.path[1]] = sf.type
            end
            test.eq(secret_set.access_token, "string")
            test.eq(secret_set.app_secret, "string")
            test.eq(secret_set.webhook_verify_token, "string")

            -- Every credential_schema field must be string-typed (NEVER type: number)
            local by_key = {}
            for _, f in ipairs(binding.meta.credential_schema.fields) do
                test.is_true(f.type ~= "number", "credential_schema field must not be type: number: " .. tostring(f.key))
                by_key[f.key] = f
            end
            test.eq(by_key.phone_number_id.type, "text")
            test.is_true(by_key.phone_number_id.required)
            test.eq(by_key.waba_id.type, "text")
            test.is_true(by_key.waba_id.required)
            test.eq(by_key.access_token.type, "password")
            test.is_true(by_key.access_token.required)
            test.eq(by_key.app_secret.type, "password")
            test.eq(by_key.webhook_verify_token.type, "password")
            test.eq(by_key.api_version.type, "text")
            test.eq(by_key.api_version.default, "v22.0")
            test.eq(by_key.access_mode.type, "select")
            test.eq(by_key.access_mode.default, "read_only")
            test.eq(by_key.allowed_recipient_prefixes.type, "text")
            test.eq(by_key.timeout_seconds.type, "text")
            test.eq(by_key.timeout_seconds.default, "30")

            -- Live create_policy.validate_private_context verification
            local ok_err = create_policy.validate_private_context(binding, {
                phone_number_id = "106540352242922",
                waba_id = "102290129340398",
                access_token = "wa-token-demo",
                app_secret = "wa-app-secret-demo",
                webhook_verify_token = "wa-verify-demo",
                api_version = "v22.0",
                access_mode = "read_only",
                allowed_recipient_prefixes = "1415",
                timeout_seconds = "30",
            })
            test.is_nil(ok_err, "valid private_context failed create_policy: " .. tostring(ok_err))

            -- Missing required field rejected
            local miss_err = create_policy.validate_private_context(binding, {
                phone_number_id = "106540352242922",
                access_token = "wa-token-demo",
            })
            test.not_nil(miss_err)

            -- Non-string value rejected by create_policy
            local num_err = create_policy.validate_private_context(binding, {
                phone_number_id = "106540352242922",
                waba_id = "102290129340398",
                access_token = "wa-token-demo",
                timeout_seconds = 30,
            })
            test.not_nil(num_err)

            -- Undeclared field rejected
            local extra_err = create_policy.validate_private_context(binding, {
                phone_number_id = "106540352242922",
                waba_id = "102290129340398",
                access_token = "wa-token-demo",
                rogue_field = "nope",
            })
            test.not_nil(extra_err)

            -- All 4 contracts must declare context_required: [component_id]
            test.eq(#binding.data.contracts, 4)
            for _, c in ipairs(binding.data.contracts) do
                test.eq(#c.context_required, 1, c.contract)
                test.eq(c.context_required[1], "component_id", c.contract)
            end

            -- get_status, delete, and normalize_webhook_payload must NOT carry secret/HTTP policies or service import
            for _, id in ipairs({
                "kickside.whatsapp.connection:get_status",
                "kickside.whatsapp.connection:delete",
                "kickside.whatsapp.connection:normalize_webhook_payload",
            }) do
                local fn = assert(registry.get(id), id)
                local imports = fn.data and fn.data.imports or {}
                test.is_nil(imports.service, id .. " must not import service")
                local sec = fn.data and fn.data.security
                test.is_nil(sec and sec.policies, id .. " must not attach secret/HTTP policies")
            end
        end)

        test.it("exposes 5 read tools, 4 approval-gated write tools, 3 traits, 3 MCP presets, and 3 pipe-table-free docs pages", function()
            local read_tools = {
                "kickside.whatsapp.traits:get_phone_profile_tool",
                "kickside.whatsapp.traits:list_phone_numbers_tool",
                "kickside.whatsapp.traits:list_templates_tool",
                "kickside.whatsapp.traits:get_template_tool",
                "kickside.whatsapp.traits:get_media_metadata_tool",
            }
            for _, id in ipairs(read_tools) do
                local e = assert(registry.get(id), id)
                test.eq(e.meta.type, "tool")
                test.is_true(e.meta.public, id)
                test.eq(#e.meta.mcp.required_scopes, 1)
                test.eq(e.meta.mcp.required_scopes[1], "state.read")
            end

            local write_tools = {
                "kickside.whatsapp.traits:send_text_tool",
                "kickside.whatsapp.traits:send_template_tool",
                "kickside.whatsapp.traits:send_media_tool",
                "kickside.whatsapp.traits:mark_read_tool",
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

            local r_trait = assert(registry.get("kickside.whatsapp.traits:whatsapp_reader"))
            test.eq(r_trait.meta.type, "agent.trait")
            test.eq(r_trait.meta.provider, "whatsapp")
            test.eq(r_trait.meta.web_component, "kickside-connection-trait-picker")
            test.is_true(r_trait.meta.public)
            test.eq(#r_trait.data.tools, 5)

            local m_trait = assert(registry.get("kickside.whatsapp.traits:whatsapp_messenger"))
            test.eq(m_trait.meta.type, "agent.trait")
            test.eq(m_trait.meta.provider, "whatsapp")
            test.is_true(m_trait.meta.public)
            test.eq(#m_trait.data.tools, 8)

            local o_trait = assert(registry.get("kickside.whatsapp.traits:whatsapp_operator"))
            test.eq(o_trait.meta.type, "agent.trait")
            test.eq(o_trait.meta.provider, "whatsapp")
            test.is_true(o_trait.meta.public)
            test.eq(#o_trait.data.tools, 9)

            local pr = assert(registry.get("kickside.whatsapp.traits:preset.reader"))
            test.eq(pr.meta.type, "mcp.preset")
            test.eq(#pr.meta.tool_ids, 5)

            local pm = assert(registry.get("kickside.whatsapp.traits:preset.messenger"))
            test.eq(pm.meta.type, "mcp.preset")
            test.eq(#pm.meta.tool_ids, 8)

            local po = assert(registry.get("kickside.whatsapp.traits:preset.operator"))
            test.eq(po.meta.type, "mcp.preset")
            test.eq(#po.meta.tool_ids, 9)

            for _, doc_id in ipairs({
                "kickside.whatsapp.docs:pages.setup",
                "kickside.whatsapp.docs:pages.safety_model",
                "kickside.whatsapp.docs:pages.messaging_and_webhooks",
            }) do
                local doc = assert(registry.get(doc_id), doc_id)
                test.eq(doc.meta.type, "wippy.documentation.page")
                test.eq(doc.data.document_kind, "guide")
                test.eq(doc.data.status, "stable")
                test.is_true(type(doc.data.content) == "string" and #doc.data.content > 100, doc_id)
                test.is_false(has_pipe_table(doc.data.content), "GFM pipe table not allowed in " .. doc_id)
            end
        end)

        test.it("evaluates least-privilege exact-ID policies with zero wildcards, zero tool shadowing, egress pinning, and metadata denies", function()
            local actor = security.new_actor("whatsapp-policy-audit-actor", {})

            for _, pol_id in ipairs({
                "kickside.whatsapp.security:module_access",
                "kickside.whatsapp.security:module_runtime",
                "kickside.whatsapp.security:reader_tools",
                "kickside.whatsapp.security:messenger_tools",
                "kickside.whatsapp.security:operator_tools",
            }) do
                local decl = assert(registry.get(pol_id), pol_id)
                local resources = decl.data.policy.resources
                test.is_true(#resources > 0)
                for _, res in ipairs(resources) do
                    test.is_true(tostring(res):find("*", 1, true) == nil, "wildcard not allowed in " .. pol_id .. ": " .. tostring(res))
                end
            end

            -- module_access must NOT include deny_*_http policies
            local ma_decl = assert(registry.get("kickside.whatsapp.security:module_access"))
            for _, inc in ipairs(ma_decl.meta.includes or {}) do
                test.is_true(tostring(inc):find("deny_", 1, true) == nil, "module_access must not include " .. tostring(inc))
            end

            -- module_access & module_runtime must NOT shadow traits, presets, or *_tool entries
            local ma_pol = assert(security.policy("kickside.whatsapp.security:module_access"))
            local mr_pol = assert(security.policy("kickside.whatsapp.security:module_runtime"))
            test.eq(ma_pol:evaluate(actor, "contract.open", "kickside.whatsapp:client"), "allow")
            test.eq(ma_pol:evaluate(actor, "funcs.call", "kickside.whatsapp.connection:get_status"), "allow")
            test.eq(ma_pol:evaluate(actor, "funcs.call", "kickside.whatsapp.traits:list_templates_tool"), "undefined")
            test.eq(ma_pol:evaluate(actor, "funcs.call", "kickside.whatsapp.traits:send_text_tool"), "undefined")
            test.eq(ma_pol:evaluate(actor, "registry.get", "kickside.whatsapp.traits:whatsapp_reader"), "undefined")
            test.eq(ma_pol:evaluate(actor, "registry.get", "kickside.whatsapp.traits:preset.messenger"), "undefined")
            test.eq(ma_pol:evaluate(actor, "registry.get", "kickside.whatsapp.traits:preset.operator"), "undefined")
            test.eq(mr_pol:evaluate(actor, "funcs.call", "kickside.whatsapp.traits:list_templates_tool"), "undefined")

            -- Split intent: tool_access policies
            local reader_pol = assert(security.policy("kickside.whatsapp.security:reader_tools"))
            local msg_pol = assert(security.policy("kickside.whatsapp.security:messenger_tools"))
            local op_pol = assert(security.policy("kickside.whatsapp.security:operator_tools"))

            test.eq(assert(registry.get("kickside.whatsapp.security:reader_tools")).meta.intent, "tool_access")
            test.eq(assert(registry.get("kickside.whatsapp.security:messenger_tools")).meta.intent, "tool_access")
            test.eq(assert(registry.get("kickside.whatsapp.security:operator_tools")).meta.intent, "tool_access")

            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.whatsapp.traits:list_templates_tool"), "allow")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.whatsapp.traits:send_text_tool"), "undefined")
            test.eq(msg_pol:evaluate(actor, "funcs.call", "kickside.whatsapp.traits:send_text_tool"), "allow")
            test.eq(msg_pol:evaluate(actor, "funcs.call", "kickside.whatsapp.traits:send_media_tool"), "undefined")
            test.eq(op_pol:evaluate(actor, "funcs.call", "kickside.whatsapp.traits:send_media_tool"), "allow")
            test.eq(op_pol:evaluate(actor, "registry.get", "kickside.whatsapp.traits:preset.operator"), "allow")

            -- provider_http_egress_policy pins strictly to https://graph.facebook.com(:443)?/v[0-9]+\.[0-9]+/
            local egress_pol = assert(security.policy("kickside.whatsapp.security:provider_http_egress_policy"))
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://graph.facebook.com/v22.0/106540352242922/messages"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://graph.facebook.com:443/v21.0/102290129340398/message_templates"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://graph.facebook.com/me"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://graph.facebook.com:8443/v22.0/123"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://evil.example.com/v22.0/123"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://graph.facebook.com.evil.com/v22.0/123"), "undefined")

            -- Metadata / plain / private denies
            local deny_meta = assert(security.policy("kickside.whatsapp.security:deny_metadata_http"))
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://169.254.169.254/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://100.100.100.200/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://[::ffff:100.100.100.200]/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://graph.facebook.com/v22.0/123"), "undefined")

            local deny_plain = assert(security.policy("kickside.whatsapp.security:deny_plain_http"))
            test.eq(deny_plain:evaluate(actor, "http_client.request", "http://graph.facebook.com/v22.0/123"), "deny")

            local deny_priv = assert(security.policy("kickside.whatsapp.security:deny_private_http"))
            test.eq(deny_priv:evaluate(actor, "http_client.private_ip", "10.0.0.1"), "deny")
            test.eq(deny_priv:evaluate(actor, "http_client.insecure_tls", "graph.facebook.com"), "deny")
            test.eq(deny_priv:evaluate(actor, "http_client.unix_socket", "/var/run/docker.sock"), "deny")

            -- Every outbound HTTP function.lua entry must attach all 6 service-only security policies
            local http_funcs = {
                "kickside.whatsapp.connection:test_connection",
                "kickside.whatsapp.connection:discover_resources",
                "kickside.whatsapp.connection:get_phone_profile",
                "kickside.whatsapp.connection:list_phone_numbers",
                "kickside.whatsapp.connection:list_templates",
                "kickside.whatsapp.connection:get_template",
                "kickside.whatsapp.connection:get_media_metadata",
                "kickside.whatsapp.connection:send_text",
                "kickside.whatsapp.connection:send_template",
                "kickside.whatsapp.connection:send_media",
                "kickside.whatsapp.connection:mark_read",
                "kickside.whatsapp.traits:get_phone_profile_tool",
                "kickside.whatsapp.traits:list_phone_numbers_tool",
                "kickside.whatsapp.traits:list_templates_tool",
                "kickside.whatsapp.traits:get_template_tool",
                "kickside.whatsapp.traits:get_media_metadata_tool",
                "kickside.whatsapp.traits:send_text_tool",
                "kickside.whatsapp.traits:send_template_tool",
                "kickside.whatsapp.traits:send_media_tool",
                "kickside.whatsapp.traits:mark_read_tool",
                "kickside.whatsapp.source:pull_templates",
                "kickside.whatsapp.source:pull_templates_keys",
                "kickside.whatsapp.sink:write_message",
            }
            for _, fn_id in ipairs(http_funcs) do
                local fn_entry = assert(registry.get(fn_id), fn_id)
                local pols = fn_entry.data and fn_entry.data.security and fn_entry.data.security.policies or {}
                local has = {}
                for _, p in ipairs(pols) do has[p] = true end
                test.is_true(has["kickside.whatsapp.security:secret_context_dispatch"], fn_id .. " missing secret_context_dispatch")
                test.is_true(has["kickside.whatsapp.security:secret_context_read"], fn_id .. " missing secret_context_read")
                test.is_true(has["kickside.whatsapp.security:provider_http_egress_policy"], fn_id .. " missing provider_http_egress_policy")
                test.is_true(has["kickside.whatsapp.security:deny_private_http"], fn_id .. " missing deny_private_http")
                test.is_true(has["kickside.whatsapp.security:deny_plain_http"], fn_id .. " missing deny_plain_http")
                test.is_true(has["kickside.whatsapp.security:deny_metadata_http"], fn_id .. " missing deny_metadata_http")
            end

            -- Secret-only webhook verification methods must NOT attach outbound HTTP egress policies
            for _, wh_id in ipairs({
                "kickside.whatsapp.connection:verify_webhook_signature",
                "kickside.whatsapp.connection:verify_webhook_challenge",
            }) do
                local fn_entry = assert(registry.get(wh_id), wh_id)
                local pols = fn_entry.data and fn_entry.data.security and fn_entry.data.security.policies or {}
                local has = {}
                for _, p in ipairs(pols) do has[p] = true end
                test.is_true(has["kickside.whatsapp.security:secret_context_dispatch"], wh_id .. " missing secret_context_dispatch")
                test.is_true(has["kickside.whatsapp.security:secret_context_read"], wh_id .. " missing secret_context_read")
                test.is_nil(has["kickside.whatsapp.security:provider_http_egress_policy"], wh_id .. " should not attach HTTP egress")
            end

            -- Internal library.lua entry kickside.whatsapp.client:webhook must not be in module_access/module_runtime
            test.eq(ma_pol:evaluate(actor, "registry.get", "kickside.whatsapp.client:webhook"), "undefined")
            test.eq(mr_pol:evaluate(actor, "registry.get", "kickside.whatsapp.client:webhook"), "undefined")
        end)

        test.it("requires confirm=true on all 4 write tools", function()
            local scope = assert(security.named_scope("app:user"))
            local exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)

            local cases = {
                { "kickside.whatsapp.traits:send_text_tool", { connection_id = uuid.v4(), to = "14155550199", body = "Hi" } },
                { "kickside.whatsapp.traits:send_template_tool", { connection_id = uuid.v4(), to = "14155550199", template_name = "hello", language_code = "en_US" } },
                { "kickside.whatsapp.traits:send_media_tool", { connection_id = uuid.v4(), to = "14155550199", media_type = "image", media_id = "12345" } },
                { "kickside.whatsapp.traits:mark_read_tool", { connection_id = uuid.v4(), wamid = "wamid.abc" } },
            }
            for _, c in ipairs(cases) do
                local r, e = exec:call(c[1], c[2])
                test.is_nil(e, c[1])
                test.is_false(r.success, c[1])
                test.is_true(tostring(r.error):find("confirm: true", 1, true) ~= nil, c[1])
            end
        end)

        test.it("denies unauthenticated calls and hides unknown or foreign connections as NOT_FOUND", function()
            local missing_id = uuid.v7()
            local unauth_exec = funcs.new():with_scope(assert(security.new_scope({})))
            local _, u_err = unauth_exec:call("kickside.whatsapp.traits:list_templates_tool", {
                connection_id = missing_id,
            })
            test.not_nil(u_err)

            local scope = assert(security.named_scope("app:user"))
            local stranger_exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(scope)

            local secret = "wa-owner-secret-token"
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.whatsapp.connection:connection",
                meta = { class = "connection", provider = "whatsapp", title = "Owner WhatsApp" },
                private_context = {
                    phone_number_id = "106540352242922",
                    waba_id = "102290129340398",
                    access_token = secret,
                    api_version = "v22.0",
                    access_mode = "read_only",
                    timeout_seconds = "30",
                },
            })
            test.is_true(reg.success, tostring(reg.error))
            test.is_true(tostring(reg):find(secret, 1, true) == nil)

            local _, nf_err = stranger_exec:call("kickside.whatsapp.traits:list_templates_tool", {
                connection_id = missing_id,
            })
            test.not_nil(nf_err)
            test.is_true(errors.is(nf_err, errors.NOT_FOUND))

            local _, f_err = stranger_exec:call("kickside.whatsapp.traits:list_templates_tool", {
                connection_id = conn_id,
            })
            test.not_nil(f_err)
            test.is_true(errors.is(f_err, errors.NOT_FOUND))
            test.is_true(tostring(f_err):find(secret, 1, true) == nil)

            local _, w_err = stranger_exec:call("kickside.whatsapp.traits:send_text_tool", {
                connection_id = conn_id, to = "14155550199", body = "Hi", confirm = true,
            })
            test.not_nil(w_err)
            test.is_true(errors.is(w_err, errors.NOT_FOUND))
            test.is_true(tostring(w_err):find(secret, 1, true) == nil)
        end)

        test.it("invokes get_status (no HTTP), kickside.whatsapp:client contract, least-privilege scopes, and READ vs WRITE ACL isolation", function()
            local owner_id = uuid.v4()
            local app_sec = "wa-contract-app-secret-value"
            local verify_tok = "wa-contract-verify-token-value"
            local svc = assert(component.get_service())
            local reg = svc:register({
                component_id = owner_id,
                impl_id = "kickside.whatsapp.connection:connection",
                meta = { class = "connection", provider = "whatsapp", title = "Contract WhatsApp", connection_state = "connected" },
                private_context = {
                    phone_number_id = "106540352242922",
                    waba_id = "102290129340398",
                    access_token = "wa-contract-token-demo",
                    app_secret = app_sec,
                    webhook_verify_token = verify_tok,
                    api_version = "v22.0",
                    access_mode = "read_only",
                    timeout_seconds = "30",
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            -- get_status delegates directly to base.get_status (zero HTTP)
            local conn_def = assert(contract.get("kickside.connection:connection"))
            local conn_inst, co_err = conn_def:open("kickside.whatsapp.connection:connection", { component_id = owner_id })
            test.is_nil(co_err)
            local st, st_err = conn_inst:get_status({})
            test.is_nil(st_err)
            test.is_true(st.success)
            test.eq(st.status, "connected")

            -- kickside.whatsapp:client contract invocation (read_only refuses writes cleanly;
            -- secret-free webhook methods verify signatures & challenges without leaking secrets)
            local def = assert(contract.get("kickside.whatsapp:client"))
            local inst, o_err = def:open("kickside.whatsapp.connection:connection", { component_id = owner_id })
            test.is_nil(o_err, "open client: " .. tostring(o_err))
            local _, wr_err = inst:send_text({ to = "14155550199", body = "Hi", confirm = true })
            test.not_nil(wr_err)
            test.is_true(errors.is(wr_err, errors.PERMISSION_DENIED))

            local raw_hook = '{"object":"whatsapp_business_account","entry":[]}'
            local good_sig = "sha256=" .. crypto.hmac.sha256(app_sec, raw_hook)
            local sig_ok, sig_err = inst:verify_webhook_signature({ raw_body = raw_hook, signature = good_sig })
            test.is_nil(sig_err)
            test.is_true(sig_ok.success)
            test.is_true(sig_ok.valid)
            test.eq(sig_ok.algorithm, "hmac-sha256")
            test.is_true(tostring(sig_ok):find(app_sec, 1, true) == nil)

            local sig_bad, sig_bad_err = inst:verify_webhook_signature({ raw_body = raw_hook .. "!", signature = good_sig })
            test.is_nil(sig_bad_err)
            test.is_true(sig_bad.success)
            test.is_false(sig_bad.valid)

            local ch_ok, ch_err = inst:verify_webhook_challenge({ mode = "subscribe", token = verify_tok, challenge = "998877" })
            test.is_nil(ch_err)
            test.is_true(ch_ok.success)
            test.is_true(ch_ok.valid)
            test.eq(ch_ok.challenge, "998877")

            local ch_bad, ch_bad_err = inst:verify_webhook_challenge({ mode = "subscribe", token = "short", challenge = "998877" })
            test.is_nil(ch_bad_err)
            test.is_true(ch_bad.success)
            test.is_false(ch_bad.valid)

            -- Explicit boolean false MUST NOT fall through to fallback keys
            local ch_false, ch_false_err = inst:verify_webhook_challenge({
                mode = false,
                ["hub.mode"] = "subscribe",
                token = verify_tok,
                challenge = "998877",
            })
            test.is_nil(ch_false_err)
            test.is_true(ch_false.success)
            test.is_false(ch_false.valid)

            local _, sig_false_err = inst:verify_webhook_signature({
                raw_body = false,
                payload = raw_hook,
                signature = good_sig,
            })
            test.not_nil(sig_false_err)
            test.is_true(errors.is(sig_false_err, errors.INVALID))

            local norm_ok, norm_err = inst:normalize_webhook_payload({
                payload = { object = "whatsapp_business_account", entry = {} },
            })
            test.is_nil(norm_err)
            test.is_true(norm_ok.success)
            test.eq(norm_ok.messages_count, 0)

            -- Explicit payload=false MUST NOT fall through to outer table in normalize_webhook_payload
            local norm_false, norm_false_err = inst:normalize_webhook_payload({
                object = "whatsapp_business_account",
                entry = {},
                payload = false,
            })
            test.is_nil(norm_false_err)
            test.is_false(norm_false.success)

            -- Least-privilege execution under module_access + module_runtime + component + db_only
            local ma_pol = assert(security.policy("kickside.whatsapp.security:module_access"))
            local mr_pol = assert(security.policy("kickside.whatsapp.security:module_runtime"))
            local cmp_ma = assert(security.policy("kickside.component.security:module_access"))
            local cmp_mr = assert(security.policy("kickside.component.security:module_runtime"))
            local db_pol = assert(security.policy("app:db_only"))
            local lp_scope = assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol }))
            local lp_exec = funcs.new():with_scope(lp_scope):with_context({ component_id = owner_id })

            -- Under module_access ONLY (without tool_access policies), dispatch MUST deny tool calls
            local _, tool_denied = lp_exec:call("app:scope_dispatch_stub", {
                target = "kickside.whatsapp.traits:list_templates_tool",
                args = { connection_id = uuid.v4() },
            })
            test.not_nil(tool_denied)
            test.is_true(errors.is(tool_denied, errors.PERMISSION_DENIED))

            -- reader_tools allows read tool, denies write tool
            local reader_pol = assert(security.policy("kickside.whatsapp.security:reader_tools"))
            local reader_exec = funcs.new():with_scope(assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, reader_pol })))
            local _, read_reach = reader_exec:call("app:scope_dispatch_stub", {
                target = "kickside.whatsapp.traits:list_templates_tool",
                args = { connection_id = uuid.v4() },
            })
            test.is_true(errors.is(read_reach, errors.NOT_FOUND))
            local _, write_deny = reader_exec:call("app:scope_dispatch_stub", {
                target = "kickside.whatsapp.traits:send_text_tool",
                args = { connection_id = owner_id, to = "14155550199", body = "Hi", confirm = true },
            })
            test.is_true(errors.is(write_deny, errors.PERMISSION_DENIED))

            -- messenger_tools allows send_text, denies send_media
            local msg_pol = assert(security.policy("kickside.whatsapp.security:messenger_tools"))
            local msg_exec = funcs.new():with_scope(assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, msg_pol })))
            local _, txt_reach = msg_exec:call("app:scope_dispatch_stub", {
                target = "kickside.whatsapp.traits:send_text_tool",
                args = { connection_id = uuid.v4(), to = "14155550199", body = "Hi", confirm = true },
            })
            test.is_true(errors.is(txt_reach, errors.NOT_FOUND))
            local _, med_deny = msg_exec:call("app:scope_dispatch_stub", {
                target = "kickside.whatsapp.traits:send_media_tool",
                args = { connection_id = owner_id, to = "14155550199", media_type = "image", media_id = "123", confirm = true },
            })
            test.is_true(errors.is(med_deny, errors.PERMISSION_DENIED))

            -- operator_tools allows send_media
            local op_pol = assert(security.policy("kickside.whatsapp.security:operator_tools"))
            local op_exec = funcs.new():with_scope(assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, op_pol })))
            local _, med_reach = op_exec:call("app:scope_dispatch_stub", {
                target = "kickside.whatsapp.traits:send_media_tool",
                args = { connection_id = uuid.v4(), to = "14155550199", media_type = "image", media_id = "123", confirm = true },
            })
            test.is_true(errors.is(med_reach, errors.NOT_FOUND))

            -- Component READ vs WRITE ACL isolation on a shared read_write connection
            local rw_id = uuid.v4()
            local rw_secret = "wa-shared-rw-token"
            local rw_reg = svc:register({
                component_id = rw_id,
                impl_id = "kickside.whatsapp.connection:connection",
                meta = { class = "connection", provider = "whatsapp", title = "Shared RW WhatsApp" },
                private_context = {
                    phone_number_id = "106540352242922",
                    waba_id = "102290129340398",
                    access_token = rw_secret,
                    api_version = "v22.0",
                    access_mode = "read_write",
                    timeout_seconds = "30",
                },
            })
            test.is_true(rw_reg.success, tostring(rw_reg.error))

            local read_only_user = uuid.v7()
            local grant = svc:grant_subtree({
                root_component_id = rw_id,
                subject = { subject_id = read_only_user, subject_type = "user" },
                access_mask = component.ACCESS.READ,
            })
            test.is_true(grant.success, tostring(grant.error))

            local ro_user_exec = funcs.new()
                :with_actor(security.new_actor(read_only_user, {}))
                :with_scope(assert(security.named_scope("app:user")))
            -- Positive READ reaches input validation (bad media_id), NOT NOT_FOUND
            local ro_read_res, ro_read_err = ro_user_exec:call("kickside.whatsapp.traits:get_media_metadata_tool", {
                connection_id = rw_id,
                media_id = "not-numeric!",
            })
            test.is_nil(ro_read_err)
            test.is_false(ro_read_res.success)
            test.is_true(tostring(ro_read_res.error):find("media_id", 1, true) ~= nil)
            -- Negative WRITE lacks ACCESS.WRITE -> hidden as NOT_FOUND
            local _, ro_write_err = ro_user_exec:call("kickside.whatsapp.traits:send_text_tool", {
                connection_id = rw_id,
                to = "14155550199",
                body = "Hi",
                confirm = true,
            })
            test.not_nil(ro_write_err)
            test.is_true(errors.is(ro_write_err, errors.NOT_FOUND))
            test.is_true(tostring(ro_write_err):find(rw_secret, 1, true) == nil)
        end)

        test.it("rejects mismatched or non-string connection_id when capability is bound", function()
            local scope = assert(security.named_scope("app:user"))
            local exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)
                :with_context({ connection_id = "conn-bound-a" })
            local res, err = exec:call("kickside.whatsapp.traits:list_templates_tool", {
                connection_id = "conn-other-b",
            })
            test.is_nil(err)
            test.is_false(res.success)
            test.is_true(tostring(res.error):find("does not match", 1, true) ~= nil)

            local non_str_res, non_str_err = exec:call("kickside.whatsapp.traits:list_templates_tool", {
                connection_id = 12345,
            })
            test.is_nil(non_str_err)
            test.is_false(non_str_res.success)
            test.is_true(tostring(non_str_res.error):find("must be a string", 1, true) ~= nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
