-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Mandatory negative-auth, multi-user isolation, exact-ID policy evaluation
-- (zero wildcards, zero shadowing, superset tool_access), schema/metadata,
-- base.get_status delegation, docs (no pipe tables), and live contract tests.

local test = require("test")
local registry = require("registry")
local contract = require("contract")
local funcs = require("funcs")
local security = require("security")
local uuid = require("uuid")
local component = require("component")

local function define_tests()
    test.describe("zendesk auth, policies, metadata, schema, docs, and contracts", function()
        test.it("declares connection metadata, read_access admin, secret_fields, text timeout_seconds, and clean get_status/delete", function()
            local binding = assert(registry.get("kickside.zendesk.connection:connection"))
            test.eq(binding.meta.provider, "zendesk")
            test.eq(binding.meta.group, "Support")
            test.eq(binding.meta.icon, "tabler:headset")
            test.eq(binding.meta.read_access, "admin")
            test.eq(#binding.meta.secret_fields, 1)
            test.eq(binding.meta.secret_fields[1].path[1], "api_token")

            local by_key: { [string]: any } = {}
            for _, f in ipairs(binding.meta.credential_schema.fields) do
                by_key[f.key] = f
            end
            test.eq(by_key.subdomain.type, "text")
            test.is_true(by_key.subdomain.required)
            test.eq(by_key.email.type, "email")
            test.is_true(by_key.email.required)
            test.eq(by_key.api_token.type, "password")
            test.is_true(by_key.api_token.required)
            test.eq(by_key.access_mode.type, "select")
            test.eq(by_key.access_mode.default, "read_only")
            test.eq(by_key.allow_public_replies.type, "checkbox")
            test.is_false(by_key.allow_public_replies.default)
            test.eq(by_key.allowed_group_ids.type, "text")
            test.eq(by_key.timeout_seconds.type, "text")
            test.eq(by_key.timeout_seconds.default, "15")
            test.is_true(by_key.timeout_seconds.advanced)

            -- get_status and delete have NO security policies and NO service import
            for _, fn_id in ipairs({
                "kickside.zendesk.connection:get_status",
                "kickside.zendesk.connection:delete",
            }) do
                local fn_entry = assert(registry.get(fn_id), fn_id)
                local sec = fn_entry.data and fn_entry.data.security or nil
                test.is_true(sec == nil or sec.policies == nil or #sec.policies == 0, fn_id .. " must not attach secret/HTTP policies")
                local imports = fn_entry.data and fn_entry.data.imports or {}
                test.is_nil(imports.service, fn_id .. " must not import service")
            end
        end)

        test.it("exposes 10 read tools, 4 approval-gated write tools, 3 tiered traits, 2 MCP presets, and 3 table-free docs pages", function()
            local read_tools = {
                "kickside.zendesk.traits:get_me_tool",
                "kickside.zendesk.traits:list_tickets_tool",
                "kickside.zendesk.traits:get_ticket_tool",
                "kickside.zendesk.traits:list_ticket_comments_tool",
                "kickside.zendesk.traits:search_tickets_tool",
                "kickside.zendesk.traits:list_users_tool",
                "kickside.zendesk.traits:list_organizations_tool",
                "kickside.zendesk.traits:list_groups_tool",
                "kickside.zendesk.traits:list_help_center_articles_tool",
                "kickside.zendesk.traits:get_ticket_metrics_tool",
            }
            for _, id in ipairs(read_tools) do
                local e = assert(registry.get(id), id)
                test.eq(e.meta.type, "tool")
                test.is_true(e.meta.public, id)
                test.eq(#e.meta.mcp.required_scopes, 1)
                test.eq(e.meta.mcp.required_scopes[1], "state.read")
            end

            local write_tools = {
                "kickside.zendesk.traits:create_ticket_tool",
                "kickside.zendesk.traits:add_internal_note_tool",
                "kickside.zendesk.traits:update_ticket_tool",
                "kickside.zendesk.traits:post_public_reply_tool",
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

            local reader = assert(registry.get("kickside.zendesk.traits:zendesk_reader"))
            test.eq(reader.meta.type, "agent.trait")
            test.is_true(reader.meta.public)
            test.eq(reader.meta.provider, "zendesk")
            test.eq(reader.meta.web_component, "kickside-connection-trait-picker")
            test.eq(#reader.data.tools, 10)

            local triage = assert(registry.get("kickside.zendesk.traits:zendesk_triage"))
            test.eq(triage.meta.type, "agent.trait")
            test.is_true(triage.meta.public)
            test.eq(#triage.data.tools, 12)
            for _, t in ipairs(triage.data.tools) do
                test.is_true(t ~= "kickside.zendesk.traits:post_public_reply_tool", "triage trait must NOT include public reply")
                test.is_true(t ~= "kickside.zendesk.traits:create_ticket_tool", "triage trait must NOT include create_ticket")
            end

            local agent = assert(registry.get("kickside.zendesk.traits:zendesk_agent"))
            test.eq(agent.meta.type, "agent.trait")
            test.is_true(agent.meta.public)
            test.eq(#agent.data.tools, 14)

            local p_reader = assert(registry.get("kickside.zendesk.traits:preset.reader"))
            test.eq(p_reader.meta.type, "mcp.preset")
            test.eq(#p_reader.meta.tool_ids, 10)

            local p_op = assert(registry.get("kickside.zendesk.traits:preset.operator"))
            test.eq(p_op.meta.type, "mcp.preset")
            test.eq(#p_op.meta.tool_ids, 14)

            for _, doc_id in ipairs({
                "kickside.zendesk.docs:pages.setup",
                "kickside.zendesk.docs:pages.safety_model",
                "kickside.zendesk.docs:pages.workflows",
            }) do
                local doc = assert(registry.get(doc_id), doc_id)
                test.eq(doc.meta.type, "wippy.documentation.page")
                test.eq(doc.data.document_kind, "guide")
                test.eq(doc.data.status, "stable")
                test.is_true(tostring(doc.data.path):find("^connectors/zendesk/") ~= nil)
                test.is_true(type(doc.data.content) == "string" and #doc.data.content > 100)
                -- Zero GFM pipe tables in documentation pages
                test.is_true(doc.data.content:find("\n|%s*%-+%s*|", 1) == nil, doc_id .. " must not contain GFM pipe tables")
            end
        end)

        test.it("evaluates exact-ID policies with zero wildcards, zero tool shadowing, superset operator_tools, and metadata/Alibaba CGNAT denies", function()
            for _, pol_id in ipairs({
                "kickside.zendesk.security:module_access",
                "kickside.zendesk.security:module_runtime",
                "kickside.zendesk.security:reader_tools",
                "kickside.zendesk.security:triage_tools",
                "kickside.zendesk.security:operator_tools",
            }) do
                local pol = assert(registry.get(pol_id), pol_id)
                local resources = pol.data.policy.resources
                test.is_true(#resources > 0)
                for _, res in ipairs(resources) do
                    test.is_true(tostring(res):find("*", 1, true) == nil, "wildcard not allowed in " .. pol_id .. ": " .. tostring(res))
                end
            end

            local ma_entry = assert(registry.get("kickside.zendesk.security:module_access"))
            for _, inc in ipairs(ma_entry.meta.includes or {}) do
                test.is_true(tostring(inc):find("deny_", 1, true) == nil, "module_access.meta.includes must not contain deny_*_http")
            end

            local actor = security.new_actor(uuid.v7(), {})
            local mod_access = assert(security.policy("kickside.zendesk.security:module_access"))
            local mod_runtime = assert(security.policy("kickside.zendesk.security:module_runtime"))
            local reader_pol = assert(security.policy("kickside.zendesk.security:reader_tools"))
            local triage_pol = assert(security.policy("kickside.zendesk.security:triage_tools"))
            local operator_pol = assert(security.policy("kickside.zendesk.security:operator_tools"))
            local metadata_pol = assert(security.policy("kickside.zendesk.security:deny_metadata_http"))

            -- Zero shadowing: module_access & module_runtime must NOT grant tools, traits, or presets
            for _, shadowed in ipairs({
                "kickside.zendesk.traits:zendesk_reader",
                "kickside.zendesk.traits:zendesk_triage",
                "kickside.zendesk.traits:zendesk_agent",
                "kickside.zendesk.traits:preset.reader",
                "kickside.zendesk.traits:preset.operator",
                "kickside.zendesk.traits:list_tickets_tool",
                "kickside.zendesk.traits:post_public_reply_tool",
            }) do
                test.eq(mod_access:evaluate(actor, "funcs.call", shadowed), "undefined", "module_access must not shadow " .. shadowed)
                test.eq(mod_runtime:evaluate(actor, "funcs.call", shadowed), "undefined", "module_runtime must not shadow " .. shadowed)
            end

            -- reader_tools allows read tools, denies write tools
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.zendesk.traits:list_tickets_tool"), "allow")
            test.eq(reader_pol:evaluate(actor, "registry.get", "kickside.zendesk.traits:zendesk_reader"), "allow")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.zendesk.traits:add_internal_note_tool"), "undefined")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.zendesk.traits:post_public_reply_tool"), "undefined")

            -- triage_tools allows read + internal note + update, excludes public reply & create
            test.eq(triage_pol:evaluate(actor, "funcs.call", "kickside.zendesk.traits:list_tickets_tool"), "allow")
            test.eq(triage_pol:evaluate(actor, "funcs.call", "kickside.zendesk.traits:add_internal_note_tool"), "allow")
            test.eq(triage_pol:evaluate(actor, "funcs.call", "kickside.zendesk.traits:update_ticket_tool"), "allow")
            test.eq(triage_pol:evaluate(actor, "funcs.call", "kickside.zendesk.traits:post_public_reply_tool"), "undefined")
            test.eq(triage_pol:evaluate(actor, "funcs.call", "kickside.zendesk.traits:create_ticket_tool"), "undefined")

            -- operator_tools is a true superset (includes reader + triage + agent traits/presets + all 14 tools)
            for _, id in ipairs({
                "kickside.zendesk.traits:zendesk_reader",
                "kickside.zendesk.traits:zendesk_triage",
                "kickside.zendesk.traits:zendesk_agent",
                "kickside.zendesk.traits:preset.reader",
                "kickside.zendesk.traits:preset.operator",
                "kickside.zendesk.traits:list_tickets_tool",
                "kickside.zendesk.traits:add_internal_note_tool",
                "kickside.zendesk.traits:create_ticket_tool",
                "kickside.zendesk.traits:post_public_reply_tool",
            }) do
                test.eq(operator_pol:evaluate(actor, "registry.get", id), "allow", "operator_tools must include " .. id)
            end

            -- deny_metadata_http blocks AWS/GCP/Azure + Alibaba CGNAT
            test.eq(metadata_pol:evaluate(actor, "http_client.request", "https://169.254.169.254/latest/meta-data"), "deny")
            test.eq(metadata_pol:evaluate(actor, "http_client.request", "https://100.100.100.200/latest/meta-data"), "deny")
            test.eq(metadata_pol:evaluate(actor, "http_client.request", "https://[::ffff:100.100.100.200]/latest/meta-data"), "deny")

            -- All three tool_access policies allow registry.get on kickside.zendesk:endpoints for standalone dispatch
            test.eq(reader_pol:evaluate(actor, "registry.get", "kickside.zendesk:endpoints"), "allow")
            test.eq(triage_pol:evaluate(actor, "registry.get", "kickside.zendesk:endpoints"), "allow")
            test.eq(operator_pol:evaluate(actor, "registry.get", "kickside.zendesk:endpoints"), "allow")
        end)

        test.it("enforces live least-privilege tool dispatch without wildcard app:user scope", function()
            local caller = security.new_actor(uuid.v7(), {})

            local function dispatch_under(policy_id: string, target: string, args: any): (any, error?)
                local scope = assert(security.new_scope({ assert(security.policy(policy_id)) }))
                return funcs.new():with_actor(caller):with_scope(scope):call("app:member_call", {
                    target = target,
                    args = args,
                })
            end

            -- reader_tools scope ONLY: read tool executes handler; write tools blocked by security policy
            local r_ok, r_err = dispatch_under("kickside.zendesk.security:reader_tools", "kickside.zendesk.traits:list_tickets_tool", {})
            test.is_nil(r_err, "reader_tools must allow funcs.call on list_tickets_tool")
            test.is_false(r_ok.success)
            test.is_true(tostring(r_ok.error):find("connection_id is required", 1, true) ~= nil)

            local _, r_note_err = dispatch_under("kickside.zendesk.security:reader_tools", "kickside.zendesk.traits:add_internal_note_tool", { ticket_id = "101", body = "note" })
            test.not_nil(r_note_err, "reader_tools must deny add_internal_note_tool")
            test.is_true(errors.is(r_note_err, errors.PERMISSION_DENIED))

            local _, r_pub_err = dispatch_under("kickside.zendesk.security:reader_tools", "kickside.zendesk.traits:post_public_reply_tool", { ticket_id = "101", body = "hi", confirm = true })
            test.not_nil(r_pub_err, "reader_tools must deny post_public_reply_tool")
            test.is_true(errors.is(r_pub_err, errors.PERMISSION_DENIED))

            -- triage_tools scope ONLY: add_internal_note_tool allowed; post_public_reply_tool & create_ticket_tool denied
            local t_note, t_note_err = dispatch_under("kickside.zendesk.security:triage_tools", "kickside.zendesk.traits:add_internal_note_tool", { ticket_id = "101", body = "note" })
            test.is_nil(t_note_err, "triage_tools must allow funcs.call on add_internal_note_tool")
            test.is_false(t_note.success)
            test.is_true(tostring(t_note.error):find("connection_id is required", 1, true) ~= nil)

            local _, t_pub_err = dispatch_under("kickside.zendesk.security:triage_tools", "kickside.zendesk.traits:post_public_reply_tool", { ticket_id = "101", body = "hi", confirm = true })
            test.not_nil(t_pub_err, "triage_tools must deny post_public_reply_tool")
            test.is_true(errors.is(t_pub_err, errors.PERMISSION_DENIED))

            local _, t_create_err = dispatch_under("kickside.zendesk.security:triage_tools", "kickside.zendesk.traits:create_ticket_tool", { subject = "S", body = "B" })
            test.not_nil(t_create_err, "triage_tools must deny create_ticket_tool")
            test.is_true(errors.is(t_create_err, errors.PERMISSION_DENIED))

            -- operator_tools scope ONLY: both read tool and post_public_reply_tool pass funcs.call gate
            local o_read, o_read_err = dispatch_under("kickside.zendesk.security:operator_tools", "kickside.zendesk.traits:list_tickets_tool", {})
            test.is_nil(o_read_err, "operator_tools must allow funcs.call on list_tickets_tool")
            test.is_false(o_read.success)

            local o_pub, o_pub_err = dispatch_under("kickside.zendesk.security:operator_tools", "kickside.zendesk.traits:post_public_reply_tool", { ticket_id = "101", body = "hi", confirm = false })
            test.is_nil(o_pub_err, "operator_tools must allow funcs.call on post_public_reply_tool")
            test.is_false(o_pub.success)
            test.is_true(tostring(o_pub.error):find("connection_id is required", 1, true) ~= nil)
        end)

        test.it("denies unauthenticated calls and hides unknown or foreign connections as NOT_FOUND", function()
            local missing_id = uuid.v7()
            local unauth_exec = funcs.new():with_scope(assert(security.new_scope({})))
            local _, u_err = unauth_exec:call("kickside.zendesk.traits:list_tickets_tool", {
                connection_id = missing_id,
            })
            test.not_nil(u_err)

            local scope = assert(security.new_scope({ assert(security.policy("app:user")) }))
            local stranger_exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(scope)

            local secret = "zd_privateSecret-" .. uuid.v4()
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.zendesk.connection:connection",
                meta = { class = "connection", provider = "zendesk", title = "Owner Zendesk" },
                private_context = {
                    subdomain = "acme",
                    email = "bot@acme.com",
                    api_token = secret,
                    access_mode = "read_only",
                    allow_public_replies = false,
                },
            })
            test.is_true(reg.success, tostring(reg.error))
            test.is_true(tostring(reg):find(secret, 1, true) == nil)

            local _, nf_err = stranger_exec:call("kickside.zendesk.traits:get_ticket_tool", {
                connection_id = missing_id,
                ticket_id = "101",
            })
            test.not_nil(nf_err, "missing connection must error")
            test.is_true(errors.is(nf_err, errors.NOT_FOUND), "expected NOT_FOUND for missing_id, got: " .. tostring(nf_err:kind()) .. " / " .. tostring(nf_err))

            local _, f_err = stranger_exec:call("kickside.zendesk.traits:get_ticket_tool", {
                connection_id = conn_id,
                ticket_id = "101",
            })
            test.not_nil(f_err, "foreign connection must error")
            test.is_true(errors.is(f_err, errors.NOT_FOUND), "expected NOT_FOUND for foreign conn_id, got: " .. tostring(f_err:kind()) .. " / " .. tostring(f_err))
            test.is_true(tostring(f_err):find(secret, 1, true) == nil, "foreign error leaked secret")

            local _, w_err = stranger_exec:call("kickside.zendesk.traits:add_internal_note_tool", {
                connection_id = conn_id,
                ticket_id = "101",
                body = "note",
            })
            test.not_nil(w_err, "foreign write must error")
            test.is_true(errors.is(w_err, errors.NOT_FOUND), "expected NOT_FOUND for foreign write, got: " .. tostring(w_err:kind()) .. " / " .. tostring(w_err))
            test.is_true(tostring(w_err):find(secret, 1, true) == nil, "foreign write error leaked secret")
        end)

        test.it("invokes live kickside.connection:connection (base.get_status) and kickside.zendesk:client contracts", function()
            local owner_id = uuid.v4()
            local svc = assert(component.get_service())
            local reg = svc:register({
                component_id = owner_id,
                impl_id = "kickside.zendesk.connection:connection",
                meta = { class = "connection", provider = "zendesk", title = "Contract Zendesk" },
                private_context = {
                    subdomain = "acme",
                    email = "bot@acme.com",
                    api_token = "test-zendesk-token",
                    access_mode = "read_only",
                    allow_public_replies = false,
                    timeout_seconds = "15",
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            -- Live kickside.connection:connection get_status delegates to base.get_status (zero HTTP)
            local conn_def = assert(contract.get("kickside.connection:connection"))
            local conn_inst, co_err = conn_def:open("kickside.zendesk.connection:connection", { component_id = owner_id })
            test.is_nil(co_err)
            local st, st_err = conn_inst:get_status({})
            test.is_nil(st_err)
            test.is_true(st.success)

            -- Live kickside.zendesk:client refuses writes on read_only connections
            local def = assert(contract.get("kickside.zendesk:client"))
            local inst, o_err = def:open("kickside.zendesk.connection:connection", { component_id = owner_id })
            test.is_nil(o_err)
            test.not_nil(inst)

            local _, note_err = inst:add_internal_note({ ticket_id = "101", body = "note" })
            test.not_nil(note_err)
            test.is_true(errors.is(note_err, errors.PERMISSION_DENIED))

            local _, pub_err = inst:post_public_reply({ ticket_id = "101", body = "hello", confirm = true })
            test.not_nil(pub_err)
            test.is_true(errors.is(pub_err, errors.PERMISSION_DENIED))
        end)

        test.it("rejects mismatched connection_id and requires confirm=true on ZendeskPostPublicReply", function()
            local scope = assert(security.new_scope({ assert(security.policy("app:user")) }))
            local exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)
                :with_context({ connection_id = "conn-bound-a" })

            local res, err = exec:call("kickside.zendesk.traits:list_tickets_tool", {
                connection_id = "conn-other-b",
            })
            test.is_nil(err)
            test.is_false(res.success)
            test.is_true(tostring(res.error):find("does not match", 1, true) ~= nil)

            local pub_res, pub_err = exec:call("kickside.zendesk.traits:post_public_reply_tool", {
                ticket_id = "101",
                body = "Hi customer",
                confirm = false,
            })
            test.is_nil(pub_err)
            test.is_false(pub_res.success)
            test.is_true(tostring(pub_res.error):find("confirm: true", 1, true) ~= nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
