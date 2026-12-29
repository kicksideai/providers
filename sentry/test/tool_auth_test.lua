-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Mandatory negative-auth, multi-user isolation, exact-ID policy evaluation,
-- no-shadowing split tool_access verification, outbound HTTP/metadata deny
-- policies, schema/metadata, confirm guardrail, pipe-table-free docs pages,
-- and real least-privilege contract open + invocation tests.

local test = require("test")
local registry = require("registry")
local contract = require("contract")
local funcs = require("funcs")
local hash = require("hash")
local security = require("security")
local uuid = require("uuid")
local component = require("component")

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
    test.describe("sentry auth, metadata, schema, policies, docs, and contract", function()
        test.it("declares connection metadata, read_access admin, secret_fields, and string-typed credential_schema", function()
            local binding = assert(registry.get("kickside.sentry.connection:connection"))
            test.eq(binding.meta.provider, "sentry")
            test.eq(binding.meta.group, "Observability")
            test.eq(binding.meta.icon, "tabler:bug")
            test.eq(binding.meta.read_access, "admin")
            test.eq(#binding.meta.secret_fields, 2)
            test.eq(binding.meta.secret_fields[1].path[1], "auth_token")
            test.eq(binding.meta.secret_fields[2].path[1], "webhook_secret")

            local by_key = {}
            for _, f in ipairs(binding.meta.credential_schema.fields) do
                by_key[f.key] = f
            end
            test.eq(by_key.auth_token.type, "password")
            test.is_true(by_key.auth_token.required)
            test.eq(by_key.organization_slug.type, "text")
            test.is_true(by_key.organization_slug.required)
            test.eq(by_key.region_url.type, "select")
            test.eq(by_key.region_url.default, "https://sentry.io")
            test.eq(#by_key.region_url.options, 3)
            test.eq(by_key.access_mode.type, "select")
            test.eq(by_key.access_mode.default, "read_only")
            test.eq(by_key.allowed_projects.type, "text")
            test.eq(by_key.webhook_secret.type, "password")
            test.is_true(by_key.webhook_secret.advanced)
            test.eq(by_key.timeout_seconds.type, "text")
            test.eq(by_key.timeout_seconds.default, "15")
            test.is_true(by_key.timeout_seconds.advanced)

            -- get_status and delete must NOT carry secret/HTTP policies or unused service import
            for _, id in ipairs({ "kickside.sentry.connection:get_status", "kickside.sentry.connection:delete" }) do
                local fn = assert(registry.get(id), id)
                local imports = fn.data and fn.data.imports or {}
                test.is_nil(imports.service, id .. " must not import service")
                local sec = fn.data and fn.data.security
                test.is_nil(sec and sec.policies, id .. " must not attach secret/HTTP policies")
            end
        end)

        test.it("exposes 8 read tools, 4 approval-gated write tools, 3 traits, 2 MCP presets, and 3 pipe-table-free docs pages", function()
            local read_tools = {
                "kickside.sentry.traits:get_organization_tool",
                "kickside.sentry.traits:list_projects_tool",
                "kickside.sentry.traits:list_issues_tool",
                "kickside.sentry.traits:get_issue_tool",
                "kickside.sentry.traits:get_latest_event_tool",
                "kickside.sentry.traits:list_releases_tool",
                "kickside.sentry.traits:get_release_health_tool",
                "kickside.sentry.traits:list_alert_rules_tool",
            }
            for _, id in ipairs(read_tools) do
                local e = assert(registry.get(id), id)
                test.eq(e.meta.type, "tool")
                test.is_true(e.meta.public, id)
                test.eq(#e.meta.mcp.required_scopes, 1)
                test.eq(e.meta.mcp.required_scopes[1], "state.read")
            end

            local write_tools = {
                "kickside.sentry.traits:assign_issue_tool",
                "kickside.sentry.traits:add_issue_comment_tool",
                "kickside.sentry.traits:update_issue_status_tool",
                "kickside.sentry.traits:create_deploy_tool",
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

            local r_trait = assert(registry.get("kickside.sentry.traits:sentry_reader"))
            test.eq(r_trait.meta.type, "agent.trait")
            test.eq(r_trait.meta.provider, "sentry")
            test.eq(r_trait.meta.web_component, "kickside-connection-trait-picker")
            test.is_true(r_trait.meta.public)
            test.eq(#r_trait.data.tools, 8)

            local t_trait = assert(registry.get("kickside.sentry.traits:sentry_triage"))
            test.eq(t_trait.meta.type, "agent.trait")
            test.eq(t_trait.meta.provider, "sentry")
            test.is_true(t_trait.meta.public)
            test.eq(#t_trait.data.tools, 11)

            local o_trait = assert(registry.get("kickside.sentry.traits:sentry_operator"))
            test.eq(o_trait.meta.type, "agent.trait")
            test.eq(o_trait.meta.provider, "sentry")
            test.is_true(o_trait.meta.public)
            test.eq(#o_trait.data.tools, 12)

            local pr = assert(registry.get("kickside.sentry.traits:preset.reader"))
            test.eq(pr.meta.type, "mcp.preset")
            test.eq(#pr.meta.tool_ids, 8)

            local po = assert(registry.get("kickside.sentry.traits:preset.operator"))
            test.eq(po.meta.type, "mcp.preset")
            test.eq(#po.meta.tool_ids, 12)

            for _, doc_id in ipairs({
                "kickside.sentry.docs:pages.setup_and_scopes",
                "kickside.sentry.docs:pages.webhook_hmac",
                "kickside.sentry.docs:pages.auto_triage_recipes",
            }) do
                local doc = assert(registry.get(doc_id), doc_id)
                test.eq(doc.meta.type, "wippy.documentation.page")
                test.eq(doc.data.document_kind, "guide")
                test.eq(doc.data.status, "stable")
                test.is_true(type(doc.data.content) == "string" and #doc.data.content > 100, doc_id)
                test.is_false(has_pipe_table(doc.data.content), "GFM pipe table not allowed in " .. doc_id)
            end
        end)

        test.it("evaluates least-privilege exact-ID policies with zero wildcards, zero tool shadowing, and metadata IP denies", function()
            local actor = security.new_actor("sentry-policy-audit-actor", {})

            for _, pol_id in ipairs({
                "kickside.sentry.security:module_access",
                "kickside.sentry.security:module_runtime",
                "kickside.sentry.security:reader_tools",
                "kickside.sentry.security:triage_tools",
                "kickside.sentry.security:operator_tools",
            }) do
                local decl = assert(registry.get(pol_id), pol_id)
                local resources = decl.data.policy.resources
                test.is_true(#resources > 0)
                for _, res in ipairs(resources) do
                    test.is_true(tostring(res):find("*", 1, true) == nil, "wildcard not allowed in " .. pol_id .. ": " .. tostring(res))
                end
            end

            -- module_access must NOT include deny_*_http policies
            local ma_decl = assert(registry.get("kickside.sentry.security:module_access"))
            for _, inc in ipairs(ma_decl.meta.includes or {}) do
                test.is_true(tostring(inc):find("deny_", 1, true) == nil, "module_access must not include " .. tostring(inc))
            end

            -- module_access & module_runtime must NOT shadow traits, presets, or *_tool entries
            local ma_pol = assert(security.policy("kickside.sentry.security:module_access"))
            local mr_pol = assert(security.policy("kickside.sentry.security:module_runtime"))
            test.eq(ma_pol:evaluate(actor, "contract.open", "kickside.sentry:client"), "allow")
            test.eq(ma_pol:evaluate(actor, "funcs.call", "kickside.sentry.connection:get_status"), "allow")
            test.eq(ma_pol:evaluate(actor, "funcs.call", "kickside.sentry.traits:list_issues_tool"), "undefined")
            test.eq(ma_pol:evaluate(actor, "funcs.call", "kickside.sentry.traits:create_deploy_tool"), "undefined")
            test.eq(ma_pol:evaluate(actor, "registry.get", "kickside.sentry.traits:sentry_reader"), "undefined")
            test.eq(ma_pol:evaluate(actor, "registry.get", "kickside.sentry.traits:preset.operator"), "undefined")
            test.eq(mr_pol:evaluate(actor, "funcs.call", "kickside.sentry.traits:list_issues_tool"), "undefined")
            test.eq(ma_pol:evaluate(actor, "registry.get", "unrelated.module:secret"), "undefined")

            -- Split intent: tool_access policies
            local reader_pol = assert(security.policy("kickside.sentry.security:reader_tools"))
            local triage_pol = assert(security.policy("kickside.sentry.security:triage_tools"))
            local operator_pol = assert(security.policy("kickside.sentry.security:operator_tools"))

            test.eq(assert(registry.get("kickside.sentry.security:reader_tools")).meta.intent, "tool_access")
            test.eq(assert(registry.get("kickside.sentry.security:triage_tools")).meta.intent, "tool_access")
            test.eq(assert(registry.get("kickside.sentry.security:operator_tools")).meta.intent, "tool_access")

            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.sentry.traits:list_issues_tool"), "allow")
            test.eq(reader_pol:evaluate(actor, "registry.get", "kickside.sentry.traits:preset.reader"), "allow")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.sentry.traits:assign_issue_tool"), "undefined")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.sentry.traits:create_deploy_tool"), "undefined")

            test.eq(triage_pol:evaluate(actor, "funcs.call", "kickside.sentry.traits:list_issues_tool"), "allow")
            test.eq(triage_pol:evaluate(actor, "funcs.call", "kickside.sentry.traits:assign_issue_tool"), "allow")
            test.eq(triage_pol:evaluate(actor, "funcs.call", "kickside.sentry.traits:create_deploy_tool"), "undefined")

            -- operator_tools includes all bundled read tools AND all 4 write tools
            test.eq(operator_pol:evaluate(actor, "funcs.call", "kickside.sentry.traits:list_issues_tool"), "allow")
            test.eq(operator_pol:evaluate(actor, "funcs.call", "kickside.sentry.traits:get_release_health_tool"), "allow")
            test.eq(operator_pol:evaluate(actor, "funcs.call", "kickside.sentry.traits:create_deploy_tool"), "allow")
            test.eq(operator_pol:evaluate(actor, "registry.get", "kickside.sentry.traits:preset.operator"), "allow")

            -- Outbound deny policies including Alibaba CGNAT 100.100.100.200
            local deny_meta = assert(security.policy("kickside.sentry.security:deny_metadata_http"))
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://100.100.100.200/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "http://100.100.100.200/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://[::ffff:100.100.100.200]/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://169.254.169.254/latest/meta-data"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://metadata.google.internal/computeMetadata/v1/"), "deny")
            test.eq(deny_meta:evaluate(actor, "http_client.request", "https://sentry.io/api/0/organizations/acme/"), "undefined")

            local deny_plain = assert(security.policy("kickside.sentry.security:deny_plain_http"))
            test.eq(deny_plain:evaluate(actor, "http_client.request", "http://sentry.io/api/0/organizations/acme/"), "deny")

            local deny_priv = assert(security.policy("kickside.sentry.security:deny_private_http"))
            test.eq(deny_priv:evaluate(actor, "http_client.private_ip", "10.0.0.1"), "deny")
        end)

        test.it("requires confirm=true when resolving or ignoring an issue via SentryUpdateIssueStatus (including padded/cased status)", function()
            local scope = assert(security.named_scope("app:user"))
            local exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)
            for _, status in ipairs({ "resolved", "ignored", " resolved ", " ignored ", " RESOLVED " }) do
                local res, err = exec:call("kickside.sentry.traits:update_issue_status_tool", {
                    connection_id = uuid.v4(),
                    issue_id = "9001",
                    status = status,
                })
                test.is_nil(err, status)
                test.is_false(res.success, status)
                test.is_true(tostring(res.error):find("confirm: true", 1, true) ~= nil, status)
            end
        end)

        test.it("denies unauthenticated calls and hides unknown or foreign connections as NOT_FOUND", function()
            local missing_id = uuid.v7()
            local unauth_exec = funcs.new():with_scope(assert(security.new_scope({})))
            local _, u_err = unauth_exec:call("kickside.sentry.traits:list_issues_tool", {
                connection_id = missing_id,
            })
            test.not_nil(u_err)

            local scope = assert(security.named_scope("app:user"))
            local stranger_exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(scope)

            local secret = "sntrys_privateSecret-" .. uuid.v4()
            local wh_secret = "whsec_privateWebhook-" .. uuid.v4()
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.sentry.connection:connection",
                meta = { class = "connection", provider = "sentry", title = "Owner Sentry" },
                private_context = {
                    auth_token = secret,
                    webhook_secret = wh_secret,
                    organization_slug = "acme-corp",
                    region_url = "https://sentry.io",
                    access_mode = "read_only",
                    timeout_seconds = "15",
                },
            })
            test.is_true(reg.success, tostring(reg.error))
            test.is_true(tostring(reg):find(secret, 1, true) == nil)
            test.is_true(tostring(reg):find(wh_secret, 1, true) == nil)

            local _, nf_err = stranger_exec:call("kickside.sentry.traits:get_issue_tool", {
                connection_id = missing_id,
                issue_id = "9001",
            })
            test.not_nil(nf_err)
            test.is_true(errors.is(nf_err, errors.NOT_FOUND))

            local _, f_err = stranger_exec:call("kickside.sentry.traits:get_issue_tool", {
                connection_id = conn_id,
                issue_id = "9001",
            })
            test.not_nil(f_err)
            test.is_true(errors.is(f_err, errors.NOT_FOUND))
            test.is_true(tostring(f_err):find(secret, 1, true) == nil)

            local _, w_err = stranger_exec:call("kickside.sentry.traits:create_deploy_tool", {
                connection_id = conn_id,
                version = "1.0.0",
                environment = "production",
            })
            test.not_nil(w_err)
            test.is_true(errors.is(w_err, errors.NOT_FOUND))
            test.is_true(tostring(w_err):find(secret, 1, true) == nil)
        end)

        test.it("invokes get_status (no HTTP) and kickside.sentry:client contract (verify_webhook_signature + read_only write refusal)", function()
            local owner_id = uuid.v4()
            local wh_secret = "test-webhook-secret"
            local svc = assert(component.get_service())
            local reg = svc:register({
                component_id = owner_id,
                impl_id = "kickside.sentry.connection:connection",
                meta = { class = "connection", provider = "sentry", title = "Contract Sentry", connection_state = "connected" },
                private_context = {
                    auth_token = "test-sentry-token",
                    webhook_secret = wh_secret,
                    organization_slug = "acme-corp",
                    region_url = "https://sentry.io",
                    access_mode = "read_only",
                    timeout_seconds = "15",
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            -- get_status delegates directly to base.get_status (pure component read model, zero HTTP)
            local conn_def = assert(contract.get("kickside.connection:connection"))
            local conn_inst, co_err = conn_def:open("kickside.sentry.connection:connection", { component_id = owner_id })
            test.is_nil(co_err)
            local st, st_err = conn_inst:get_status({})
            test.is_nil(st_err)
            test.is_true(st.success)
            test.eq(st.status, "connected")

            -- kickside.sentry:client contract invocation
            local def = assert(contract.get("kickside.sentry:client"))
            local inst, o_err = def:open("kickside.sentry.connection:connection", { component_id = owner_id })
            test.is_nil(o_err)
            test.not_nil(inst)

            local body = '{"action":"triggered"}'
            local sig = assert(hash.hmac_sha256(body, wh_secret))
            local vres, verr = inst:verify_webhook_signature({ raw_body = body, signature = sig })
            test.is_nil(verr)
            test.is_true(vres.success)
            test.is_true(vres.verified)

            local _, wr_err = inst:assign_issue({ issue_id = "9001", assigned_to = "dev@acme.com" })
            test.not_nil(wr_err)
            test.is_true(errors.is(wr_err, errors.PERMISSION_DENIED))

            -- Least-privilege execution under sentry:module_access + component runtime + db_only (ZERO wildcards)
            local ma_pol = assert(security.policy("kickside.sentry.security:module_access"))
            local mr_pol = assert(security.policy("kickside.sentry.security:module_runtime"))
            local cmp_ma = assert(security.policy("kickside.component.security:module_access"))
            local cmp_mr = assert(security.policy("kickside.component.security:module_runtime"))
            local db_pol = assert(security.policy("app:db_only"))
            local lp_scope = assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol }))
            local lp_exec = funcs.new():with_scope(lp_scope):with_context({ component_id = owner_id })
            local lp_res, lp_err = lp_exec:call("kickside.sentry.connection:verify_webhook_signature", {
                raw_body = body,
                signature = sig,
            })
            test.is_nil(lp_err)
            test.is_true(lp_res.success)
            test.is_true(lp_res.verified)

            -- Under module_access ONLY (without reader_tools/operator_tools), calling a tool MUST be denied!
            local _, tool_denied_err = lp_exec:call("kickside.sentry.traits:list_issues_tool", {
                connection_id = owner_id,
            })
            test.not_nil(tool_denied_err)
            test.is_true(errors.is(tool_denied_err, errors.PERMISSION_DENIED))

            -- Positive least-privilege check: reader_tools ALLOWS invoking list_issues_tool (reaches service/NOT_FOUND, not funcs.call PERMISSION_DENIED)
            -- while still denying triage/operator write tools with PERMISSION_DENIED.
            local reader_pol = assert(security.policy("kickside.sentry.security:reader_tools"))
            local reader_scope = assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, reader_pol }))
            local reader_exec = funcs.new():with_scope(reader_scope)
            local _, reader_ok_reach_err = reader_exec:call("kickside.sentry.traits:list_issues_tool", {
                connection_id = uuid.v4(),
            })
            test.not_nil(reader_ok_reach_err)
            test.is_true(errors.is(reader_ok_reach_err, errors.NOT_FOUND))

            local _, write_denied_err = reader_exec:call("kickside.sentry.traits:create_deploy_tool", {
                connection_id = owner_id,
                version = "1.0.0",
                environment = "production",
            })
            test.not_nil(write_denied_err)
            test.is_true(errors.is(write_denied_err, errors.PERMISSION_DENIED))

            -- Positive least-privilege check: triage_tools ALLOWS invoking add_issue_comment_tool (reaches tool/service)
            -- while still denying create_deploy_tool with PERMISSION_DENIED.
            local triage_pol = assert(security.policy("kickside.sentry.security:triage_tools"))
            local triage_scope = assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, triage_pol }))
            local triage_exec = funcs.new():with_scope(triage_scope)
            local _, triage_ok_reach_err = triage_exec:call("kickside.sentry.traits:add_issue_comment_tool", {
                connection_id = uuid.v4(),
                issue_id = "9001",
                text = "Triaging",
            })
            test.not_nil(triage_ok_reach_err)
            test.is_true(errors.is(triage_ok_reach_err, errors.NOT_FOUND))

            local _, deploy_denied_err = triage_exec:call("kickside.sentry.traits:create_deploy_tool", {
                connection_id = owner_id,
                version = "1.0.0",
                environment = "production",
            })
            test.not_nil(deploy_denied_err)
            test.is_true(errors.is(deploy_denied_err, errors.PERMISSION_DENIED))
        end)

        test.it("rejects mismatched connection_id when capability is bound", function()
            local scope = assert(security.named_scope("app:user"))
            local exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)
                :with_context({ connection_id = "conn-bound-a" })
            local res, err = exec:call("kickside.sentry.traits:list_issues_tool", {
                connection_id = "conn-other-b",
            })
            test.is_nil(err)
            test.is_false(res.success)
            test.is_true(tostring(res.error):find("does not match", 1, true) ~= nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
