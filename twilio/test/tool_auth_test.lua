-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Mandatory negative-auth, multi-user isolation, exact-ID policy evaluation,
-- no-shadowing split tool_access verification, provider_http_egress_policy +
-- metadata deny verification, create_policy.validate_private_context checks,
-- confirm guardrails, pipe-table-free docs pages, and least-privilege contract tests.

local test = require("test")
local registry = require("registry")
local contract = require("contract")
local funcs = require("funcs")
local security = require("security")
local uuid = require("uuid")
local component = require("component")
local create_policy = require("create_policy")

local TEST_ACCT = "AC" .. string.rep("1020", 8)
local TEST_SK = "SK" .. string.rep("3040", 8)
local TEST_MG = "MG" .. string.rep("5060", 8)
local TEST_VA = "VA" .. string.rep("7080", 8)
local TEST_CA = "CA" .. string.rep("90a0", 8)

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
    test.describe("twilio auth, metadata, schema, policies, docs, and contract", function()
        test.it("declares connection metadata, read_access admin, secret_fields, string-typed credential_schema, and passes create_policy.validate_private_context", function()
            local binding = assert(registry.get("kickside.twilio.connection:connection"))
            test.eq(binding.meta.provider, "twilio")
            test.eq(binding.meta.group, "Messaging")
            test.eq(binding.meta.icon, "tabler:phone")
            test.eq(binding.meta.read_access, "admin")
            test.eq(#binding.meta.secret_fields, 2)
            test.eq(binding.meta.secret_fields[1].path[1], "auth_token")
            test.eq(binding.meta.secret_fields[2].path[1], "api_key_secret")

            local by_key = {}
            for _, f in ipairs(binding.meta.credential_schema.fields) do
                by_key[f.key] = f
                test.is_true(f.type == "text" or f.type == "password" or f.type == "select",
                    "field " .. tostring(f.key) .. " must use string-compatible type, got " .. tostring(f.type))
            end
            test.eq(by_key.account_sid.type, "text")
            test.is_true(by_key.account_sid.required)
            test.eq(by_key.auth_token.type, "password")
            test.eq(by_key.api_key_sid.type, "text")
            test.eq(by_key.api_key_secret.type, "password")
            test.eq(by_key.from_number.type, "text")
            test.eq(by_key.messaging_service_sid.type, "text")
            test.eq(by_key.verify_service_sid.type, "text")
            test.eq(by_key.access_mode.type, "select")
            test.eq(by_key.access_mode.default, "read_only")
            test.eq(by_key.allowed_recipient_prefixes.type, "text")
            test.is_nil(by_key.max_recipients_per_call)
            test.eq(by_key.timeout_seconds.type, "text")
            test.eq(by_key.timeout_seconds.default, "30")

            -- Live create_policy.validate_private_context compatibility checks
            test.is_nil(create_policy.validate_private_context(binding, {
                account_sid = TEST_ACCT,
                auth_token = "demo-auth-tok",
                from_number = "+14155552671",
                messaging_service_sid = TEST_MG,
                verify_service_sid = TEST_VA,
                access_mode = "read_only",
                allowed_recipient_prefixes = "+1415, +4420",
                timeout_seconds = "30",
            }))
            test.is_nil(create_policy.validate_private_context(binding, {
                account_sid = TEST_ACCT,
                api_key_sid = TEST_SK,
                api_key_secret = "demo-api-secret",
                access_mode = "read_write",
            }))
            test.eq(create_policy.validate_private_context(binding, {}), "account_sid is required")
            test.not_nil(create_policy.validate_private_context(binding, {
                account_sid = TEST_ACCT,
                access_mode = "invalid_mode",
            }))
            test.not_nil(create_policy.validate_private_context(binding, {
                account_sid = TEST_ACCT,
                undeclared_extra = "nope",
            }))

            -- All 4 contracts must declare context_required: [component_id]
            local contracts = binding.data and binding.data.contracts or {}
            test.eq(#contracts, 4)
            for _, cdef in ipairs(contracts) do
                test.eq(cdef.context_required[1], "component_id", tostring(cdef.contract))
            end

            -- get_status and delete must NOT carry secret/HTTP policies or service import
            for _, id in ipairs({ "kickside.twilio.connection:get_status", "kickside.twilio.connection:delete" }) do
                local fn = assert(registry.get(id), id)
                local imports = fn.data and fn.data.imports or {}
                test.is_nil(imports.service, id .. " must not import service")
                local sec = fn.data and fn.data.security
                test.is_nil(sec and sec.policies, id .. " must not attach secret/HTTP policies")
            end
        end)

        test.it("exposes 7 read tools, 4 approval-gated write tools, 3 traits, 3 MCP presets, and 3 pipe-table-free docs pages", function()
            local read_tools = {
                "kickside.twilio.traits:get_account_tool",
                "kickside.twilio.traits:list_messages_tool",
                "kickside.twilio.traits:get_message_tool",
                "kickside.twilio.traits:list_calls_tool",
                "kickside.twilio.traits:get_call_tool",
                "kickside.twilio.traits:list_phone_numbers_tool",
                "kickside.twilio.traits:list_verify_services_tool",
            }
            for _, id in ipairs(read_tools) do
                local e = assert(registry.get(id), id)
                test.eq(e.meta.type, "tool")
                test.is_true(e.meta.public, id)
                test.eq(#e.meta.mcp.required_scopes, 1)
                test.eq(e.meta.mcp.required_scopes[1], "state.read")
            end

            local write_tools = {
                "kickside.twilio.traits:send_sms_tool",
                "kickside.twilio.traits:start_verification_tool",
                "kickside.twilio.traits:check_verification_tool",
                "kickside.twilio.traits:cancel_call_tool",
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

            local r_trait = assert(registry.get("kickside.twilio.traits:twilio_reader"))
            test.eq(r_trait.meta.type, "agent.trait")
            test.eq(r_trait.meta.provider, "twilio")
            test.eq(r_trait.meta.web_component, "kickside-connection-trait-picker")
            test.is_true(r_trait.meta.public)
            test.eq(#r_trait.data.tools, 7)

            local m_trait = assert(registry.get("kickside.twilio.traits:twilio_messenger"))
            test.eq(m_trait.meta.type, "agent.trait")
            test.eq(m_trait.meta.provider, "twilio")
            test.is_true(m_trait.meta.public)
            test.eq(#m_trait.data.tools, 10)

            local o_trait = assert(registry.get("kickside.twilio.traits:twilio_operator"))
            test.eq(o_trait.meta.type, "agent.trait")
            test.eq(o_trait.meta.provider, "twilio")
            test.is_true(o_trait.meta.public)
            test.eq(#o_trait.data.tools, 11)

            test.eq(#assert(registry.get("kickside.twilio.traits:preset.reader")).meta.tool_ids, 7)
            test.eq(#assert(registry.get("kickside.twilio.traits:preset.messenger")).meta.tool_ids, 10)
            test.eq(#assert(registry.get("kickside.twilio.traits:preset.operator")).meta.tool_ids, 11)

            for _, doc_id in ipairs({
                "kickside.twilio.docs:pages.setup",
                "kickside.twilio.docs:pages.safety_model",
                "kickside.twilio.docs:pages.messaging_and_workflows",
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
            local actor = security.new_actor("twilio-policy-audit-actor", {})

            for _, pol_id in ipairs({
                "kickside.twilio.security:module_access",
                "kickside.twilio.security:module_runtime",
                "kickside.twilio.security:reader_tools",
                "kickside.twilio.security:messenger_tools",
                "kickside.twilio.security:operator_tools",
            }) do
                local decl = assert(registry.get(pol_id), pol_id)
                local resources = decl.data.policy.resources
                test.is_true(#resources > 0)
                for _, res in ipairs(resources) do
                    test.is_true(tostring(res):find("*", 1, true) == nil, "wildcard not allowed in " .. pol_id .. ": " .. tostring(res))
                end
            end

            -- module_access must NOT include deny_*_http policies
            local ma_decl = assert(registry.get("kickside.twilio.security:module_access"))
            for _, inc in ipairs(ma_decl.meta.includes or {}) do
                test.is_true(tostring(inc):find("deny_", 1, true) == nil, "module_access must not include " .. tostring(inc))
            end

            -- module_access & module_runtime must NOT shadow traits, presets, or *_tool entries
            local ma_pol = assert(security.policy("kickside.twilio.security:module_access"))
            local mr_pol = assert(security.policy("kickside.twilio.security:module_runtime"))
            test.eq(ma_pol:evaluate(actor, "contract.open", "kickside.twilio:client"), "allow")
            test.eq(ma_pol:evaluate(actor, "funcs.call", "kickside.twilio.connection:get_status"), "allow")
            test.eq(ma_pol:evaluate(actor, "funcs.call", "kickside.twilio.connection:verify_webhook_signature"), "allow")
            test.eq(mr_pol:evaluate(actor, "funcs.call", "kickside.twilio.connection:verify_webhook_signature"), "allow")
            test.eq(ma_pol:evaluate(actor, "funcs.call", "kickside.twilio.traits:get_account_tool"), "undefined")
            test.eq(ma_pol:evaluate(actor, "funcs.call", "kickside.twilio.traits:send_sms_tool"), "undefined")
            test.eq(ma_pol:evaluate(actor, "registry.get", "kickside.twilio.traits:twilio_reader"), "undefined")
            test.eq(ma_pol:evaluate(actor, "registry.get", "kickside.twilio.traits:preset.messenger"), "undefined")
            test.eq(mr_pol:evaluate(actor, "funcs.call", "kickside.twilio.traits:list_messages_tool"), "undefined")

            -- Split intent: tool_access policies
            local reader_pol = assert(security.policy("kickside.twilio.security:reader_tools"))
            local msg_pol = assert(security.policy("kickside.twilio.security:messenger_tools"))
            local op_pol = assert(security.policy("kickside.twilio.security:operator_tools"))

            test.eq(assert(registry.get("kickside.twilio.security:reader_tools")).meta.intent, "tool_access")
            test.eq(assert(registry.get("kickside.twilio.security:messenger_tools")).meta.intent, "tool_access")
            test.eq(assert(registry.get("kickside.twilio.security:operator_tools")).meta.intent, "tool_access")

            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.twilio.traits:list_messages_tool"), "allow")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.twilio.traits:send_sms_tool"), "undefined")
            test.eq(msg_pol:evaluate(actor, "funcs.call", "kickside.twilio.traits:send_sms_tool"), "allow")
            test.eq(msg_pol:evaluate(actor, "funcs.call", "kickside.twilio.traits:cancel_call_tool"), "undefined")
            test.eq(op_pol:evaluate(actor, "funcs.call", "kickside.twilio.traits:send_sms_tool"), "allow")
            test.eq(op_pol:evaluate(actor, "funcs.call", "kickside.twilio.traits:cancel_call_tool"), "allow")

            -- provider_http_egress_policy pins strictly to api.twilio.com/2010-04-01/ and verify.twilio.com/v2/
            local egress_pol = assert(security.policy("kickside.twilio.security:provider_http_egress_policy"))
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.twilio.com/2010-04-01/Accounts/" .. TEST_ACCT .. ".json"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.twilio.com:443/2010-04-01/Accounts/" .. TEST_ACCT .. "/Messages.json"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://verify.twilio.com/v2/Services"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://verify.twilio.com:443/v2/Services/" .. TEST_VA .. "/Verifications"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.twilio.com/v2/Services"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://verify.twilio.com/2010-04-01/Accounts"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.twilio.com.evil.com/2010-04-01/Accounts"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.twilio.com:8443/2010-04-01/Accounts"), "undefined")

            local deny_meta = assert(security.policy("kickside.twilio.security:deny_metadata_http"))
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://169.254.169.254/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://100.100.100.200/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://[::ffff:169.254.169.254]/latest"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://metadata.google.internal/computeMetadata/v1/"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://api.twilio.com/2010-04-01/"), "undefined")

            local deny_plain = assert(security.policy("kickside.twilio.security:deny_plain_http"))
            test.eq(deny_plain:evaluate(actor, "http_client.request", "http://api.twilio.com/2010-04-01/"), "deny")

            local deny_priv = assert(security.policy("kickside.twilio.security:deny_private_http"))
            test.eq(deny_priv:evaluate(actor, "http_client.private_ip", "10.0.0.1"), "deny")
            test.eq(deny_priv:evaluate(actor, "http_client.insecure_tls", "api.twilio.com"), "deny")
            test.eq(deny_priv:evaluate(actor, "http_client.unix_socket", "/var/run/docker.sock"), "deny")

            -- Every outbound HTTP function.lua attaches all 6 service-only security policies
            local http_funcs = {
                "kickside.twilio.connection:test_connection",
                "kickside.twilio.connection:discover_resources",
                "kickside.twilio.connection:get_account",
                "kickside.twilio.connection:list_messages",
                "kickside.twilio.connection:get_message",
                "kickside.twilio.connection:list_calls",
                "kickside.twilio.connection:get_call",
                "kickside.twilio.connection:list_phone_numbers",
                "kickside.twilio.connection:list_verify_services",
                "kickside.twilio.connection:send_sms",
                "kickside.twilio.connection:start_verification",
                "kickside.twilio.connection:check_verification",
                "kickside.twilio.connection:cancel_call",
                "kickside.twilio.traits:get_account_tool",
                "kickside.twilio.traits:list_messages_tool",
                "kickside.twilio.traits:get_message_tool",
                "kickside.twilio.traits:list_calls_tool",
                "kickside.twilio.traits:get_call_tool",
                "kickside.twilio.traits:list_phone_numbers_tool",
                "kickside.twilio.traits:list_verify_services_tool",
                "kickside.twilio.traits:send_sms_tool",
                "kickside.twilio.traits:start_verification_tool",
                "kickside.twilio.traits:check_verification_tool",
                "kickside.twilio.traits:cancel_call_tool",
                "kickside.twilio.source:pull_messages",
                "kickside.twilio.source:pull_calls",
                "kickside.twilio.sink:write_sms",
            }
            for _, fn_id in ipairs(http_funcs) do
                local fn_entry = assert(registry.get(fn_id), fn_id)
                local pols = fn_entry.data and fn_entry.data.security and fn_entry.data.security.policies or {}
                local has = {}
                for _, p in ipairs(pols) do has[p] = true end
                test.is_true(has["kickside.twilio.security:secret_context_dispatch"], fn_id .. " missing secret_context_dispatch")
                test.is_true(has["kickside.twilio.security:secret_context_read"], fn_id .. " missing secret_context_read")
                test.is_true(has["kickside.twilio.security:provider_http_egress_policy"], fn_id .. " missing provider_http_egress_policy")
                test.is_true(has["kickside.twilio.security:deny_private_http"], fn_id .. " missing deny_private_http")
                test.is_true(has["kickside.twilio.security:deny_plain_http"], fn_id .. " missing deny_plain_http")
                test.is_true(has["kickside.twilio.security:deny_metadata_http"], fn_id .. " missing deny_metadata_http")
            end

            -- verify_webhook_signature attaches secret_context_dispatch & secret_context_read (no outbound HTTP)
            local vw_entry = assert(registry.get("kickside.twilio.connection:verify_webhook_signature"))
            local vw_pols = vw_entry.data and vw_entry.data.security and vw_entry.data.security.policies or {}
            local vw_has = {}
            for _, p in ipairs(vw_pols) do vw_has[p] = true end
            test.is_true(vw_has["kickside.twilio.security:secret_context_dispatch"])
            test.is_true(vw_has["kickside.twilio.security:secret_context_read"])
        end)

        test.it("requires confirm=true on all 4 write tools", function()
            local scope = assert(security.named_scope("app:user"))
            local exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)

            local cases = {
                { "kickside.twilio.traits:send_sms_tool", { connection_id = uuid.v4(), to = "+14155552671", body = "Hi" } },
                { "kickside.twilio.traits:start_verification_tool", { connection_id = uuid.v4(), to = "+14155552671", channel = "sms" } },
                { "kickside.twilio.traits:check_verification_tool", { connection_id = uuid.v4(), to = "+14155552671", code = "123456" } },
                { "kickside.twilio.traits:cancel_call_tool", { connection_id = uuid.v4(), call_sid = TEST_CA } },
            }
            for _, c in ipairs(cases) do
                local r, e = exec:call(c[1], c[2])
                test.is_nil(e, c[1])
                test.is_false(r.success, c[1])
                test.is_true(tostring(r.error):find("confirm: true", 1, true) ~= nil, c[1])
            end
        end)

        test.it("denies unauthenticated calls, hides foreign connections as NOT_FOUND, and enforces READ vs WRITE ACL isolation", function()
            local missing_id = uuid.v7()
            local unauth_exec = funcs.new():with_scope(assert(security.new_scope({})))
            local _, u_err = unauth_exec:call("kickside.twilio.traits:get_account_tool", {
                connection_id = missing_id,
            })
            test.not_nil(u_err)

            local scope = assert(security.named_scope("app:user"))
            local stranger_exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(scope)

            local secret = "tw-owner-token-demo"
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.twilio.connection:connection",
                meta = { class = "connection", provider = "twilio", title = "Owner Twilio", connection_state = "connected" },
                private_context = {
                    account_sid = TEST_ACCT,
                    auth_token = secret,
                    access_mode = "read_only",
                    timeout_seconds = "30",
                },
            })
            test.is_true(reg.success, tostring(reg.error))
            test.is_true(tostring(reg):find(secret, 1, true) == nil)

            -- Stranger sees NOT_FOUND for both unknown and foreign connections
            local _, nf_err = stranger_exec:call("kickside.twilio.traits:get_account_tool", { connection_id = missing_id })
            test.is_true(errors.is(nf_err, errors.NOT_FOUND))

            local _, f_err = stranger_exec:call("kickside.twilio.traits:get_account_tool", { connection_id = conn_id })
            test.is_true(errors.is(f_err, errors.NOT_FOUND))
            test.is_true(tostring(f_err):find(secret, 1, true) == nil)

            -- get_status (zero HTTP) & client contract read_only write refusal
            local conn_def = assert(contract.get("kickside.connection:connection"))
            local conn_inst = assert(conn_def:open("kickside.twilio.connection:connection", { component_id = conn_id }))
            local st, st_err = conn_inst:get_status({})
            test.is_nil(st_err)
            test.is_true(st.success)
            test.eq(st.status, "connected")

            local client_def = assert(contract.get("kickside.twilio:client"))
            local client_inst = assert(client_def:open("kickside.twilio.connection:connection", { component_id = conn_id }))
            local _, ro_err = client_inst:send_sms({ to = "+14155552671", body = "Hi", confirm = true })
            test.is_true(errors.is(ro_err, errors.PERMISSION_DENIED))

            -- Secret-isolated verify_webhook_signature via kickside.twilio:client contract
            local wh_id = uuid.v4()
            test.is_true(svc:register({
                component_id = wh_id,
                impl_id = "kickside.twilio.connection:connection",
                meta = { class = "connection", provider = "twilio", title = "Webhook Twilio" },
                private_context = {
                    account_sid = TEST_ACCT,
                    auth_token = "12345",
                    access_mode = "read_only",
                },
            }).success)
            local wh_client = assert(client_def:open("kickside.twilio.connection:connection", { component_id = wh_id }))
            local wh_ok, wh_err = wh_client:verify_webhook_signature({
                url = "https://mycompany.com/myapp.php?foo=1&bar=2",
                params = {
                    CallSid = "CA1234567890ABCDE",
                    Caller = "+14158675309",
                    Digits = "1234",
                    From = "+14158675309",
                    To = "+18005551212",
                },
                signature = "RSOYDt4T1cUTdK1PDd93/VVr8B8=",
            })
            test.is_nil(wh_err)
            test.is_true(wh_ok.success)
            test.is_true(wh_ok.valid)
            test.eq(wh_ok.algorithm, "hmac-sha1")

            local wh_bad, wh_bad_err = wh_client:verify_webhook_signature({
                url = "https://mycompany.com/myapp.php?foo=1&bar=2",
                params = { CallSid = "CA1234567890ABCDE" },
                signature = "wrong-signature",
            })
            test.is_nil(wh_bad_err)
            test.is_true(wh_bad.success)
            test.is_false(wh_bad.valid)

            -- API-key-only connection without auth_token returns clear INVALID error
            local sk_id = uuid.v4()
            test.is_true(svc:register({
                component_id = sk_id,
                impl_id = "kickside.twilio.connection:connection",
                meta = { class = "connection", provider = "twilio", title = "API Key Only Twilio" },
                private_context = {
                    account_sid = TEST_ACCT,
                    api_key_sid = TEST_SK,
                    api_key_secret = "demo-sk-secret",
                    access_mode = "read_only",
                },
            }).success)
            local sk_client = assert(client_def:open("kickside.twilio.connection:connection", { component_id = sk_id }))
            local _, sk_wh_err = sk_client:verify_webhook_signature({
                url = "https://mycompany.com/hook",
                signature = "abc",
            })
            test.not_nil(sk_wh_err)
            test.is_true(errors.is(sk_wh_err, errors.INVALID))
            test.is_true(tostring(sk_wh_err):find("Account Auth Token", 1, true) ~= nil)

            -- Foreign caller invoking verify_webhook_signature gets NOT_FOUND
            local stranger_client = assert(client_def:with_actor(security.new_actor(uuid.v7(), {})):with_scope(scope):open("kickside.twilio.connection:connection", { component_id = wh_id }))
            local _, str_wh_err = stranger_client:verify_webhook_signature({
                url = "https://mycompany.com/hook",
                signature = "abc",
            })
            test.not_nil(str_wh_err)
            test.is_true(errors.is(str_wh_err, errors.NOT_FOUND))

            -- Least-privilege scope enforcement: module_access alone denies tools; reader allows read, denies write; messenger allows sms, denies cancel_call; operator allows all
            local ma_pol = assert(security.policy("kickside.twilio.security:module_access"))
            local mr_pol = assert(security.policy("kickside.twilio.security:module_runtime"))
            local cmp_ma = assert(security.policy("kickside.component.security:module_access"))
            local cmp_mr = assert(security.policy("kickside.component.security:module_runtime"))
            local db_pol = assert(security.policy("app:db_only"))

            local lp_exec = funcs.new():with_scope(assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol })))
            local _, lp_deny = lp_exec:call("app:scope_dispatch_stub", {
                target = "kickside.twilio.traits:get_account_tool",
                args = { connection_id = uuid.v4() },
            })
            test.is_true(errors.is(lp_deny, errors.PERMISSION_DENIED))

            local reader_pol = assert(security.policy("kickside.twilio.security:reader_tools"))
            local r_exec = funcs.new():with_scope(assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, reader_pol })))
            local _, r_ok = r_exec:call("app:scope_dispatch_stub", {
                target = "kickside.twilio.traits:get_account_tool",
                args = { connection_id = uuid.v4() },
            })
            test.is_true(errors.is(r_ok, errors.NOT_FOUND))
            local _, r_deny = r_exec:call("app:scope_dispatch_stub", {
                target = "kickside.twilio.traits:send_sms_tool",
                args = { connection_id = conn_id, to = "+14155552671", body = "x", confirm = true },
            })
            test.is_true(errors.is(r_deny, errors.PERMISSION_DENIED))

            local msg_pol = assert(security.policy("kickside.twilio.security:messenger_tools"))
            local m_exec = funcs.new():with_scope(assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, msg_pol })))
            local _, m_ok = m_exec:call("app:scope_dispatch_stub", {
                target = "kickside.twilio.traits:send_sms_tool",
                args = { connection_id = uuid.v4(), to = "+14155552671", body = "x", confirm = true },
            })
            test.is_true(errors.is(m_ok, errors.NOT_FOUND))
            local _, m_deny = m_exec:call("app:scope_dispatch_stub", {
                target = "kickside.twilio.traits:cancel_call_tool",
                args = { connection_id = conn_id, call_sid = TEST_CA, confirm = true },
            })
            test.is_true(errors.is(m_deny, errors.PERMISSION_DENIED))

            local op_pol = assert(security.policy("kickside.twilio.security:operator_tools"))
            local o_exec = funcs.new():with_scope(assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, op_pol })))
            local _, o_ok = o_exec:call("app:scope_dispatch_stub", {
                target = "kickside.twilio.traits:cancel_call_tool",
                args = { connection_id = uuid.v4(), call_sid = TEST_CA, confirm = true },
            })
            test.is_true(errors.is(o_ok, errors.NOT_FOUND))

            -- READ-only ACL user on shared read_write connection can read, cannot write
            local rw_id = uuid.v4()
            local rw_reg = svc:register({
                component_id = rw_id,
                impl_id = "kickside.twilio.connection:connection",
                meta = { class = "connection", provider = "twilio", title = "Shared RW Twilio" },
                private_context = {
                    account_sid = TEST_ACCT,
                    auth_token = "tw-shared-rw-tok",
                    from_number = "+14155550100",
                    access_mode = "read_write",
                },
            })
            test.is_true(rw_reg.success)

            local ro_user = uuid.v7()
            local grant = svc:grant_subtree({
                root_component_id = rw_id,
                subject = { subject_id = ro_user, subject_type = "user" },
                access_mask = component.ACCESS.READ,
            })
            test.is_true(grant.success)

            local ro_exec = funcs.new()
                :with_actor(security.new_actor(ro_user, {}))
                :with_scope(scope)
            -- Positive READ reaches SID validation
            local ro_read, ro_read_err = ro_exec:call("kickside.twilio.traits:get_message_tool", {
                connection_id = rw_id,
                message_sid = "BAD_SID",
            })
            test.is_nil(ro_read_err)
            test.is_false(ro_read.success)
            test.is_true(tostring(ro_read.error):find("message_sid", 1, true) ~= nil)
            -- Negative WRITE hidden as NOT_FOUND
            local _, ro_wr_err = ro_exec:call("kickside.twilio.traits:send_sms_tool", {
                connection_id = rw_id,
                to = "+14155552671",
                body = "Hi",
                confirm = true,
            })
            test.is_true(errors.is(ro_wr_err, errors.NOT_FOUND))
        end)

        test.it("rejects mismatched connection_id when capability is bound", function()
            local scope = assert(security.named_scope("app:user"))
            local exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)
                :with_context({ connection_id = "conn-bound-a" })
            local res, err = exec:call("kickside.twilio.traits:get_account_tool", {
                connection_id = "conn-other-b",
            })
            test.is_nil(err)
            test.is_false(res.success)
            test.is_true(tostring(res.error):find("does not match", 1, true) ~= nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
