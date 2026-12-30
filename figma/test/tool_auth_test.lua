-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Mandatory negative-auth, multi-user ACL isolation, canonical kickside/oauth
-- provider descriptor verification (modern granular scopes, zero deprecated files:read),
-- settings read_access & validate_func checks, create_policy.validate_private_context,
-- exact-ID policy evaluation, zero-wildcard & zero-shadowing checks,
-- live narrow-scope OAuth + capacity_http.wrap + settings_read (denying list_settings.endpoint)
-- + settings_admin_read isolation ONLY on verify_webhook_passcode,
-- confirm=true guardrails, and pipe-table-free docs verification.

local test = require("test")
local registry = require("registry")
local contract = require("contract")
local funcs = require("funcs")
local json = require("json")
local security = require("security")
local sql = require("sql")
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
    test.describe("figma OAuth provider, settings, policies, narrow-scope execution, webhooks isolation, and ACLs", function()
        test.it("declares canonical Figma OAuth 2.0 provider with granular scopes (no deprecated files:read) and validates all settings", function()
            local oauth_prov = assert(registry.get("kickside.figma.oauth:provider"))
            test.eq(oauth_prov.meta.oauth_provider, "figma")
            test.eq(oauth_prov.meta.group, "Design")
            test.eq(oauth_prov.meta.component.icon, "tabler:brand-figma")
            test.eq(oauth_prov.data.component_contract_id, "kickside.oauth:oauth_connection")
            test.eq(oauth_prov.data.connector_contract.implementation_id, "kickside.oauth:base_connector")
            local cv = oauth_prov.data.connector_contract.context_values
            test.eq(cv.oauth_authorization_endpoint, "https://www.figma.com/oauth")
            test.eq(cv.oauth_token_endpoint, "https://api.figma.com/v1/oauth/token")
            test.eq(cv.oauth_token_auth_method, "client_secret_basic")
            test.eq(cv.oauth_token_body_encoding, "form")

            -- Modern granular scopes only — NEVER deprecated files:read
            local scope_set: { [string]: boolean } = {}
            for _, sc in ipairs(oauth_prov.data.default_scopes) do
                test.is_true(sc ~= "files:read", "deprecated files:read must not be in default_scopes")
                scope_set[sc] = true
            end
            test.is_true(scope_set["current_user:read"])
            test.is_true(scope_set["file_content:read"])
            test.is_true(scope_set["file_metadata:read"])
            test.is_true(scope_set["file_comments:read"])
            test.is_true(scope_set["projects:read"])
            test.is_true(scope_set["team_library_content:read"])
            test.is_true(scope_set["library_assets:read"])
            test.is_true(scope_set["file_versions:read"], "list_file_versions needs file_versions:read")
            test.is_true(scope_set["file_comments:write"], "comment and reaction tools need file_comments:write")
            local avail_set: { [string]: boolean } = {}
            for _, av in ipairs(oauth_prov.data.available_scopes) do
                test.is_true(av.scope ~= "files:read", "deprecated files:read must not be in available_scopes")
                avail_set[av.scope] = true
            end
            test.is_true(avail_set["team_library_content:read"])

            -- read_access: admin ONLY on secret settings; NEVER on non-secret policy settings
            for _, sid in ipairs({ "setting_client_id", "setting_client_secret", "setting_webhook_passcode" }) do
                local s = assert(registry.get("kickside.figma.oauth:" .. sid), sid)
                test.eq(s.data.read_access, "admin", sid)
                test.eq(s.data.value_type, "secret", sid)
                test.not_nil(s.data.validate_func, sid)
            end
            test.is_true(assert(registry.get("kickside.figma.oauth:client_secret")).meta.private)

            for _, sid in ipairs({ "setting_access_mode", "setting_default_team_id", "setting_allowed_file_keys", "setting_timeout_seconds" }) do
                local s = assert(registry.get("kickside.figma.oauth:" .. sid), sid)
                test.is_nil(s.data.read_access, sid .. " must NOT set read_access: admin")
                test.not_nil(s.data.validate_func, sid)
            end

            local validator_cases = {
                { setting = "setting_client_id", fn = "validate_secret_setting", good = "cid-123", bad = "bad\nline" },
                { setting = "setting_client_secret", fn = "validate_secret_setting", good = "sec-123", bad = "bad\x00nul" },
                { setting = "setting_webhook_passcode", fn = "validate_webhook_passcode", good = "hook-pass-42", bad = string.rep("x", 101) },
                { setting = "setting_access_mode", fn = "validate_access_mode", good = "read_only", bad = "admin" },
                { setting = "setting_default_team_id", fn = "validate_default_team_id", good = "1234567890", bad = "team-abc" },
                { setting = "setting_allowed_file_keys", fn = "validate_allowed_file_keys", good = "AbCd1234, EfGh5678", bad = "bad/key" },
                { setting = "setting_timeout_seconds", fn = "validate_timeout_seconds", good = "30", bad = "4" },
            }
            for _, vc in ipairs(validator_cases) do
                local s_entry = assert(registry.get("kickside.figma.oauth:" .. vc.setting), vc.setting)
                test.eq(s_entry.data.validate_func, "kickside.figma.oauth:" .. vc.fn)
                local ok_v, ok_err = funcs.call("kickside.figma.oauth:" .. vc.fn, { value = vc.good })
                test.is_nil(ok_err, vc.fn)
                test.is_true(ok_v.valid, vc.fn .. " good")
                local bad_v, bad_err = funcs.call("kickside.figma.oauth:" .. vc.fn, { value = vc.bad })
                test.is_nil(bad_err, vc.fn)
                test.is_false(bad_v.valid, vc.fn .. " bad")
            end
        end)

        test.it("declares PAT connection metadata, 2 secret_fields, context_required on all 4 contracts, pure lifecycle, and webhook isolation", function()
            local binding = assert(registry.get("kickside.figma.connection:connection"))
            test.eq(binding.meta.provider, "figma")
            test.eq(binding.meta.group, "Design")
            test.eq(binding.meta.icon, "tabler:brand-figma")
            test.eq(binding.meta.read_access, "admin")
            test.eq(#binding.meta.secret_fields, 2)
            local sf_map: { [string]: boolean } = {}
            for _, sf in ipairs(binding.meta.secret_fields) do
                test.eq(sf.type, "string")
                sf_map[sf.path[1]] = true
            end
            test.is_true(sf_map["access_token"])
            test.is_true(sf_map["webhook_passcode"])

            for _, f in ipairs(binding.meta.credential_schema.fields) do
                test.is_true(f.type ~= "number", "field " .. tostring(f.key) .. " must not use type: number")
            end

            local valid_err = create_policy.validate_private_context(binding, {
                access_token = "figd_validPatToken1234",
                default_team_id = "1234567890",
                access_mode = "read_only",
                allowed_file_keys = "AbCd1234, EfGh5678",
                webhook_passcode = "hook-pass-42",
                timeout_seconds = "30",
            })
            test.is_nil(valid_err, tostring(valid_err))

            local bad_num = create_policy.validate_private_context(binding, {
                access_token = "figd_validPatToken1234",
                timeout_seconds = 30,
            })
            test.not_nil(bad_num)

            test.eq(#binding.data.contracts, 4)
            for _, c in ipairs(binding.data.contracts) do
                test.eq(#c.context_required, 1, c.contract)
                test.eq(c.context_required[1], "component_id", c.contract)
            end

            -- Pure lifecycle & pure normalize_webhook_payload: ZERO service import, ZERO policies
            for _, id in ipairs({
                "kickside.figma.connection:get_status",
                "kickside.figma.connection:delete",
                "kickside.figma.connection:normalize_webhook_payload",
            }) do
                local fn = assert(registry.get(id), id)
                local imports = fn.data and fn.data.imports or {}
                test.is_nil(imports.service, id .. " must not import service")
                local sec = fn.data and fn.data.security
                test.is_nil(sec and sec.policies, id .. " must not attach policies")
            end

            -- verify_webhook_passcode: attaches settings_admin_read, ZERO HTTP egress policies, ZERO service import
            local vwp = assert(registry.get("kickside.figma.connection:verify_webhook_passcode"))
            test.is_nil((vwp.data.imports or {}).service)
            local vwp_pols: { [string]: boolean } = {}
            for _, p in ipairs(vwp.data.security.policies) do vwp_pols[p] = true end
            test.is_true(vwp_pols["kickside.figma.security:settings_admin_read"])
            test.is_true(vwp_pols["kickside.figma.security:settings_read"])
            test.is_nil(vwp_pols["kickside.figma.security:provider_http_egress_policy"])
            test.is_nil(vwp_pols["kickside.figma.security:deny_private_http"])
        end)

        test.it("exposes 10 read tools, 3 approval-gated write tools, 3 traits, 3 MCP presets, and 3 pipe-table-free docs pages", function()
            local read_tools = {
                "kickside.figma.traits:get_me_tool",
                "kickside.figma.traits:list_team_projects_tool",
                "kickside.figma.traits:list_project_files_tool",
                "kickside.figma.traits:get_file_tool",
                "kickside.figma.traits:get_file_nodes_tool",
                "kickside.figma.traits:get_file_metadata_tool",
                "kickside.figma.traits:list_file_comments_tool",
                "kickside.figma.traits:list_file_versions_tool",
                "kickside.figma.traits:list_team_components_tool",
                "kickside.figma.traits:get_file_images_tool",
            }
            for _, id in ipairs(read_tools) do
                local e = assert(registry.get(id), id)
                test.eq(e.meta.type, "tool")
                test.is_true(e.meta.public, id)
                test.eq(#e.meta.mcp.required_scopes, 1)
                test.eq(e.meta.mcp.required_scopes[1], "state.read")
                local schema = assert(json.decode(e.meta.input_schema), id)
                test.is_false(schema.additionalProperties, id)
            end

            local write_tools = {
                "kickside.figma.traits:post_comment_tool",
                "kickside.figma.traits:delete_comment_tool",
                "kickside.figma.traits:add_comment_reaction_tool",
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
                test.is_false(schema.additionalProperties, id)
            end

            test.eq(#assert(registry.get("kickside.figma.traits:figma_reader")).data.tools, 10)
            test.eq(#assert(registry.get("kickside.figma.traits:figma_reviewer")).data.tools, 12)
            test.eq(#assert(registry.get("kickside.figma.traits:figma_operator")).data.tools, 13)
            test.eq(#assert(registry.get("kickside.figma.traits:preset.reader")).meta.tool_ids, 10)
            test.eq(#assert(registry.get("kickside.figma.traits:preset.reviewer")).meta.tool_ids, 12)
            test.eq(#assert(registry.get("kickside.figma.traits:preset.operator")).meta.tool_ids, 13)

            for _, doc_id in ipairs({
                "kickside.figma.docs:pages.setup",
                "kickside.figma.docs:pages.safety_model",
                "kickside.figma.docs:pages.design_review_and_webhooks",
            }) do
                local doc = assert(registry.get(doc_id), doc_id)
                test.eq(doc.meta.type, "wippy.documentation.page")
                test.eq(doc.data.document_kind, "guide")
                test.eq(doc.data.status, "stable")
                test.is_true(type(doc.data.content) == "string" and #doc.data.content > 100, doc_id)
                test.is_false(has_pipe_table(doc.data.content), "GFM pipe table not allowed in " .. doc_id)
            end
        end)

        test.it("evaluates exact-ID policies, verifies live narrow-scope settings_read, component_oauth_read, and capacity_http.wrap", function()
            local actor = security.new_actor("figma-policy-audit-actor", {})

            for _, pol_id in ipairs({
                "kickside.figma.security:module_access",
                "kickside.figma.security:module_runtime",
                "kickside.figma.security:reader_tools",
                "kickside.figma.security:reviewer_tools",
                "kickside.figma.security:operator_tools",
                "kickside.figma.security:settings_read",
                "kickside.figma.security:settings_admin_read",
                "kickside.figma.security:component_oauth_read",
            }) do
                local decl = assert(registry.get(pol_id), pol_id)
                local resources = decl.data.policy.resources
                test.is_true(#resources > 0)
                for _, res in ipairs(resources) do
                    test.is_true(tostring(res):find("*", 1, true) == nil, "wildcard not allowed in " .. pol_id .. ": " .. tostring(res))
                end
            end

            -- module_access enumerates non-secret settings ONLY, zero tool shadowing, zero deny_* includes
            local ma_pol = assert(security.policy("kickside.figma.security:module_access"))
            test.eq(ma_pol:evaluate(actor, "registry.get", "kickside.figma.oauth:setting_access_mode"), "allow")
            test.eq(ma_pol:evaluate(actor, "registry.get", "kickside.figma.oauth:setting_client_secret"), "undefined")
            test.eq(ma_pol:evaluate(actor, "funcs.call", "kickside.figma.traits:get_file_tool"), "undefined")
            test.eq(ma_pol:evaluate(actor, "funcs.call", "kickside.figma.traits:post_comment_tool"), "undefined")

            local reader_pol = assert(security.policy("kickside.figma.security:reader_tools"))
            local rev_pol = assert(security.policy("kickside.figma.security:reviewer_tools"))
            local op_pol = assert(security.policy("kickside.figma.security:operator_tools"))
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.figma.traits:get_file_images_tool"), "allow")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.figma.traits:post_comment_tool"), "undefined")
            test.eq(rev_pol:evaluate(actor, "funcs.call", "kickside.figma.traits:post_comment_tool"), "allow")
            test.eq(rev_pol:evaluate(actor, "funcs.call", "kickside.figma.traits:add_comment_reaction_tool"), "allow")
            test.eq(rev_pol:evaluate(actor, "funcs.call", "kickside.figma.traits:delete_comment_tool"), "undefined")
            test.eq(op_pol:evaluate(actor, "funcs.call", "kickside.figma.traits:delete_comment_tool"), "allow")

            -- Egress policy pinned strictly to ^https://api\.figma\.com(:443)?/v(1|2)/
            local egress_pol = assert(security.policy("kickside.figma.security:provider_http_egress_policy"))
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.figma.com/v1/files/abc123?depth=2"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.figma.com:443/v2/webhooks"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.figma.com/v3/files/abc123"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://www.figma.com/oauth"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.figma.com.evil.com/v1/me"), "undefined")

            -- settings_read denies list_settings.endpoint; live narrow-scope get_namespace omits all 3 secret settings
            local sr_pol = assert(security.policy("kickside.figma.security:settings_read"))
            test.eq(sr_pol:evaluate(actor, "access", "kickside.settings.api:list_settings.endpoint"), "undefined")

            local admin_settings = assert((assert(contract.get("kickside.settings:settings")) :: any):open())
            local set_res = admin_settings:set({ namespace = "kickside.figma.oauth", key = "webhook_passcode", value = "ws-secret-pass-42" })
            test.is_true(set_res and set_res.success)

            local ok_run, run_err = pcall(function()
                local lp_scope = assert(security.new_scope({ sr_pol }))
                local lp_def = assert(contract.get("kickside.settings:settings"))
                local lp_inst = assert((lp_def :: any):with_actor(actor):with_scope(lp_scope):open())
                local lp_res, lp_err = lp_inst:get_namespace({ namespace = "kickside.figma.oauth" })
                test.is_nil(lp_err)
                test.is_true(lp_res and lp_res.success)
                test.eq(lp_res.values.access_mode, "read_only")
                test.eq(lp_res.values.timeout_seconds, "30")
                test.is_nil(lp_res.values.client_id)
                test.is_nil(lp_res.values.client_secret)
                test.is_nil(lp_res.values.webhook_passcode)

                -- With settings_admin_read (verify_webhook_passcode ONLY), webhook_passcode IS readable
                local sar_pol = assert(security.policy("kickside.figma.security:settings_admin_read"))
                local admin_scope = assert(security.new_scope({ sr_pol, sar_pol }))
                local adm_inst = assert((lp_def :: any):with_actor(actor):with_scope(admin_scope):open())
                local adm_res, adm_err = adm_inst:get_namespace({ namespace = "kickside.figma.oauth" })
                test.is_nil(adm_err)
                test.is_true(adm_res and adm_res.success)
                test.eq(adm_res.values.webhook_passcode, "ws-secret-pass-42")
            end)
            admin_settings:unset({ namespace = "kickside.figma.oauth", key = "webhook_passcode" })
            if not ok_run then error(run_err) end

            -- Live narrow-scope component_oauth_read + db_only: verifies get_access_context AND capacity_http.wrap!
            local co_pol = assert(security.policy("kickside.figma.security:component_oauth_read"))
            local db_only_pol = assert(security.policy("app:db_only"))
            local owner_actor = assert(security.actor())

            -- Register a real Figma connection owned by the current test actor
            local cid = uuid.v4()
            local reg_svc = assert(component.get_service())
            local reg_res = reg_svc:register({
                component_id = cid,
                impl_id = "kickside.figma.connection:connection",
                meta = { class = "connection", provider = "figma", title = "Narrow Scope Figma" },
                private_context = { access_token = "figd_narrowScopeToken01" },
            })
            test.is_true(reg_res.success, tostring(reg_res.error))
            local actual_cid = reg_res.component_id or cid

            -- Execute component_service:get_access_context AND capacity_http.wrap under narrow scope ONLY (NO app:user!)
            local narrow_scope = assert(security.new_scope({ co_pol, db_only_pol }))
            local cs_def = assert(contract.get("kickside.component:component_service"))
            local cs_inst, cs_err = (cs_def :: any):with_actor(owner_actor):with_scope(narrow_scope):open()
            test.is_nil(cs_err)
            local ac_res, ac_err = cs_inst:get_access_context({
                component_id = actual_cid,
                access_mask = component.ACCESS.READ,
                include_context = false,
            })
            test.is_nil(ac_err, "ac_err: " .. tostring(ac_err))
            test.is_true(ac_res and ac_res.success, "ac_res: " .. tostring(ac_res and ac_res.error))

            -- Run real capacity_http.wrap inside narrow_scope ONLY (NO app:user, NO component:module_runtime!)
            local q_res, q_err = cs_inst:query({
                component_ids = { actual_cid },
                meta = { class = "connection" },
                include = { meta = true },
                limit = 1,
            })
            test.is_nil(q_err)
            test.is_true(q_res and q_res.success, tostring(q_res and q_res.error))
            test.eq(#q_res.components, 1)

            local probe_allow = assert(security.policy("app:capacity_probe_policy"))
            local narrow_cap_scope = assert(security.new_scope({ co_pol, db_only_pol, probe_allow }))
            local cap_res, cap_err = funcs.new()
                :with_actor(owner_actor)
                :with_scope(narrow_cap_scope)
                :call("app:capacity_probe_stub", { component_id = actual_cid })
            test.is_nil(cap_err, tostring(cap_err))
            test.is_true(cap_res and cap_res.success)

            -- Live narrow-scope capacity_http.wrap 429 record against real component row:
            -- 1st call returns 429 and records retry floor into DB; 2nd call fails immediately with RATE_LIMITED scope="capacity"!
            local cap429_res, cap429_err = funcs.new()
                :with_actor(owner_actor)
                :with_scope(narrow_cap_scope)
                :call("app:capacity_probe_stub", {
                    component_id = actual_cid,
                    simulate_429 = true,
                    retry_after_ms = 5000,
                })
            test.is_nil(cap429_err, "429 record err: " .. tostring(cap429_err))
            test.is_false(cap429_res and cap429_res.success)
            test.eq(cap429_res.status_code, 429)

            local _, cap_wait_err = funcs.new()
                :with_actor(owner_actor)
                :with_scope(narrow_cap_scope)
                :call("app:capacity_probe_stub", { component_id = actual_cid })
            test.is_true(errors.is(cap_wait_err, errors.RATE_LIMITED), "expected RATE_LIMITED wait, got: " .. tostring(cap_wait_err))
            test.eq(cap_wait_err:details().scope, "capacity")
            test.eq(cap_wait_err:details().code, "connection_capacity_wait")

            -- Assert NO tool/source/sink/HTTP handler attaches settings_admin_read
            local http_funcs = {
                "kickside.figma.connection:test_connection",
                "kickside.figma.connection:discover_resources",
                "kickside.figma.connection:get_me",
                "kickside.figma.connection:list_team_projects",
                "kickside.figma.connection:list_project_files",
                "kickside.figma.connection:get_file",
                "kickside.figma.connection:get_file_nodes",
                "kickside.figma.connection:get_file_metadata",
                "kickside.figma.connection:list_file_comments",
                "kickside.figma.connection:list_file_versions",
                "kickside.figma.connection:list_team_components",
                "kickside.figma.connection:get_file_images",
                "kickside.figma.connection:post_comment",
                "kickside.figma.connection:delete_comment",
                "kickside.figma.connection:add_comment_reaction",
                "kickside.figma.traits:get_me_tool",
                "kickside.figma.traits:list_team_projects_tool",
                "kickside.figma.traits:list_project_files_tool",
                "kickside.figma.traits:get_file_tool",
                "kickside.figma.traits:get_file_nodes_tool",
                "kickside.figma.traits:get_file_metadata_tool",
                "kickside.figma.traits:list_file_comments_tool",
                "kickside.figma.traits:list_file_versions_tool",
                "kickside.figma.traits:list_team_components_tool",
                "kickside.figma.traits:get_file_images_tool",
                "kickside.figma.traits:post_comment_tool",
                "kickside.figma.traits:delete_comment_tool",
                "kickside.figma.traits:add_comment_reaction_tool",
                "kickside.figma.source:pull_project_files",
                "kickside.figma.source:pull_file_comments",
                "kickside.figma.source:pull_team_components",
                "kickside.figma.source:pull_file_comments_keys",
                "kickside.figma.source:pull_team_components_keys",
                "kickside.figma.sink:write_comment",
            }
            for _, fn_id in ipairs(http_funcs) do
                local fn_entry = assert(registry.get(fn_id), fn_id)
                local pols = fn_entry.data and fn_entry.data.security and fn_entry.data.security.policies or {}
                local has: { [string]: boolean } = {}
                for _, p in ipairs(pols) do has[p] = true end
                test.is_nil(has["kickside.figma.security:settings_admin_read"], fn_id .. " MUST NOT attach settings_admin_read")
                test.is_true(has["kickside.figma.security:secret_context_dispatch"], fn_id)
                test.is_true(has["kickside.figma.security:secret_context_read"], fn_id)
                test.is_true(has["kickside.figma.security:component_oauth_read"], fn_id)
                test.is_true(has["kickside.figma.security:settings_read"], fn_id)
                test.is_true(has["kickside.figma.security:provider_http_egress_policy"], fn_id)
                test.is_true(has["kickside.figma.security:deny_private_http"], fn_id)
                test.is_true(has["kickside.figma.security:deny_plain_http"], fn_id)
                test.is_true(has["kickside.figma.security:deny_metadata_http"], fn_id)
            end
        end)

        test.it("requires confirm=true on all 3 write tools and enforces multi-user ACL isolation & trait policy tiers", function()
            local scope = assert(security.named_scope("app:user"))
            local exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)

            for _, c in ipairs({
                { "kickside.figma.traits:post_comment_tool", { connection_id = uuid.v4(), file_key = "AbCd1234", message = "hi" } },
                { "kickside.figma.traits:delete_comment_tool", { connection_id = uuid.v4(), file_key = "AbCd1234", comment_id = "c1" } },
                { "kickside.figma.traits:add_comment_reaction_tool", { connection_id = uuid.v4(), file_key = "AbCd1234", comment_id = "c1", emoji = ":+1:" } },
            }) do
                local r, e = exec:call(c[1], c[2])
                test.is_nil(e, c[1])
                test.is_false(r.success, c[1])
                test.is_true(tostring(r.error):find("confirm: true", 1, true) ~= nil, c[1])
            end

            -- Unauthenticated call fails closed
            local unauth_exec = funcs.new():with_scope(assert(security.new_scope({})))
            local _, u_err = unauth_exec:call("kickside.figma.traits:get_me_tool", { connection_id = uuid.v4() })
            test.not_nil(u_err)

            -- Stranger gets NOT_FOUND and never sees token
            local secret_tok = "figd_ownerSecretTokenXYZ99"
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.figma.connection:connection",
                meta = { class = "connection", provider = "figma", title = "Owner Figma", connection_state = "connected" },
                private_context = { access_token = secret_tok, access_mode = "read_write" },
            })
            test.is_true(reg.success, tostring(reg.error))

            local stranger_exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(scope)
            local _, f_err = stranger_exec:call("kickside.figma.traits:get_me_tool", { connection_id = conn_id })
            test.is_true(errors.is(f_err, errors.NOT_FOUND))
            test.is_true(tostring(f_err):find(secret_tok, 1, true) == nil)

            -- Least-privilege tool tier checks via scope_dispatch_stub
            local ma_pol = assert(security.policy("kickside.figma.security:module_access"))
            local mr_pol = assert(security.policy("kickside.figma.security:module_runtime"))
            local cmp_ma = assert(security.policy("kickside.component.security:module_access"))
            local cmp_mr = assert(security.policy("kickside.component.security:module_runtime"))
            local db_pol = assert(security.policy("app:db_only"))
            local reader_pol = assert(security.policy("kickside.figma.security:reader_tools"))
            local rev_pol = assert(security.policy("kickside.figma.security:reviewer_tools"))
            local op_pol = assert(security.policy("kickside.figma.security:operator_tools"))

            local reader_exec = funcs.new():with_scope(assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, reader_pol })))
            local _, r_deny_post = reader_exec:call("app:scope_dispatch_stub", {
                target = "kickside.figma.traits:post_comment_tool",
                args = { connection_id = conn_id, file_key = "AbCd1234", message = "hi", confirm = true },
            })
            test.is_true(errors.is(r_deny_post, errors.PERMISSION_DENIED))

            local rev_exec = funcs.new():with_scope(assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, rev_pol })))
            local _, rev_deny_del = rev_exec:call("app:scope_dispatch_stub", {
                target = "kickside.figma.traits:delete_comment_tool",
                args = { connection_id = conn_id, file_key = "AbCd1234", comment_id = "c1", confirm = true },
            })
            test.is_true(errors.is(rev_deny_del, errors.PERMISSION_DENIED))

            local op_exec = funcs.new():with_scope(assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol, op_pol })))
            local _, op_reach = op_exec:call("app:scope_dispatch_stub", {
                target = "kickside.figma.traits:delete_comment_tool",
                args = { connection_id = uuid.v4(), file_key = "AbCd1234", comment_id = "c1", confirm = true },
            })
            test.is_true(errors.is(op_reach, errors.NOT_FOUND))

            -- Bound connection_id mismatch refused
            local bound_exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)
                :with_context({ connection_id = "conn-bound-1" })
            local br, be = bound_exec:call("kickside.figma.traits:get_me_tool", { connection_id = "conn-other-2" })
            test.is_nil(be)
            test.is_false(br.success)
            test.is_true(tostring(br.error):find("does not match", 1, true) ~= nil)
        end)

        test.it("verifies live end-to-end narrow-scope OAuth verify_webhook_passcode via workspace admin setting and rejects foreign OAuth providers", function()
            local owner_actor = assert(security.actor())
            local reg_svc = assert(component.get_service())

            -- Register real persisted OAuth components (figma + foreign google) with NO access_token in private_context
            local figma_oauth_cid = uuid.v4()
            local reg_figma = reg_svc:register({
                component_id = figma_oauth_cid,
                impl_id = "kickside.oauth:oauth_connection",
                meta = { class = "connection", provider = "figma", title = "Live OAuth Figma" },
                private_context = {},
            })
            test.is_true(reg_figma.success, tostring(reg_figma.error))
            local actual_figma_cid = reg_figma.component_id or figma_oauth_cid

            local google_oauth_cid = uuid.v4()
            local reg_google = reg_svc:register({
                component_id = google_oauth_cid,
                impl_id = "kickside.oauth:oauth_connection",
                meta = { class = "connection", provider = "google", title = "Foreign OAuth Google" },
                private_context = {},
            })
            test.is_true(reg_google.success, tostring(reg_google.error))
            local actual_google_cid = reg_google.component_id or google_oauth_cid

            -- Persist authoritative rows in kickside_oauth_connections (SQLite & Postgres compatible)
            local db, db_err = sql.get("app:db")
            test.is_nil(db_err)
            assert(db ~= nil)
            local _, ins1_err = (db :: any):execute(
                "INSERT INTO kickside_oauth_connections (id, component_id, provider, connection_name, connection_state, oauth_data_encrypted) VALUES ($1, $2, $3, $4, $5, $6)",
                { uuid.v4(), actual_figma_cid, "figma", "Live OAuth Figma", "connected", "{}" }
            )
            test.is_nil(ins1_err, tostring(ins1_err))
            local _, ins2_err = (db :: any):execute(
                "INSERT INTO kickside_oauth_connections (id, component_id, provider, connection_name, connection_state, oauth_data_encrypted) VALUES ($1, $2, $3, $4, $5, $6)",
                { uuid.v4(), actual_google_cid, "google", "Foreign OAuth Google", "connected", "{}" }
            )
            test.is_nil(ins2_err, tostring(ins2_err))
            ;(db :: any):release()

            -- Store workspace webhook_passcode in real admin-protected kickside.settings:settings
            local ws_passcode = "live-oauth-wh-passcode-secret-77"
            local admin_settings = assert((assert(contract.get("kickside.settings:settings")) :: any):open())
            local set_res = admin_settings:set({
                namespace = "kickside.figma.oauth",
                key = "webhook_passcode",
                value = ws_passcode,
            })
            test.is_true(set_res and set_res.success, tostring(set_res and set_res.error))

            local ok_run, run_err = pcall(function()
                -- Narrow caller scope ONLY (NO app:user wildcard!): module_access + module_runtime + db_only
                local ma_pol = assert(security.policy("kickside.figma.security:module_access"))
                local mr_pol = assert(security.policy("kickside.figma.security:module_runtime"))
                local db_pol = assert(security.policy("app:db_only"))
                local narrow_scope = assert(security.new_scope({ ma_pol, mr_pol, db_pol }))

                local narrow_exec = funcs.new()
                    :with_actor(owner_actor)
                    :with_scope(narrow_scope)

                -- a) Valid passcode against real OAuth Figma connection + workspace admin setting -> valid=true
                local ok_res, ok_err = narrow_exec:call("kickside.figma.connection:verify_webhook_passcode", {
                    connection_id = actual_figma_cid,
                    payload = { event_type = "FILE_COMMENT", passcode = ws_passcode },
                })
                test.is_nil(ok_err, tostring(ok_err))
                test.is_true(ok_res and ok_res.success)
                test.is_true(ok_res and ok_res.valid)
                test.is_true(ok_res and ok_res.verified)

                -- b) Invalid passcode -> valid=false without leaking stored secret
                local bad_res, bad_err = narrow_exec:call("kickside.figma.connection:verify_webhook_passcode", {
                    connection_id = actual_figma_cid,
                    payload = { event_type = "FILE_COMMENT", passcode = "wrong-oauth-passcode-00" },
                })
                test.is_nil(bad_err, tostring(bad_err))
                test.is_false(bad_res and bad_res.success)
                test.is_false(bad_res and bad_res.valid)
                test.is_false(bad_res and bad_res.verified)
                test.is_true(tostring(bad_res.error):find(ws_passcode, 1, true) == nil)
                test.is_true(tostring(bad_res.error):find("wrong-oauth-passcode-00", 1, true) == nil)

                -- c) Foreign OAuth provider (provider="google") is rejected with INVALID
                local _, foreign_err = narrow_exec:call("kickside.figma.connection:verify_webhook_passcode", {
                    connection_id = actual_google_cid,
                    payload = { event_type = "FILE_COMMENT", passcode = ws_passcode },
                })
                test.is_true(errors.is(foreign_err, errors.INVALID), "expected INVALID for foreign provider, got: " .. tostring(foreign_err))
            end)

            admin_settings:unset({ namespace = "kickside.figma.oauth", key = "webhook_passcode" })
            if not ok_run then error(run_err) end
        end)
    end)
end

return { run = test.run_cases(define_tests) }
