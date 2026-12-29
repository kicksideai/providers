-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Mandatory negative-auth, multi-user isolation, exact-ID policy, schema/metadata,
-- trait/preset/docs wiring, and kickside.vercel:client contract invocation tests.

local test = require("test")
local registry = require("registry")
local contract = require("contract")
local funcs = require("funcs")
local hash = require("hash")
local json = require("json")
local security = require("security")
local uuid = require("uuid")
local component = require("component")

local function define_tests()
    test.describe("vercel auth, metadata, schema, policies, docs, and contract", function()
        test.it("declares connection metadata, read_access admin, secret_fields, and credential_schema", function()
            local binding = assert(registry.get("kickside.vercel.connection:connection"))
            test.eq(binding.meta.provider, "vercel")
            test.eq(binding.meta.group, "Infrastructure")
            test.eq(binding.meta.icon, "tabler:rocket")
            test.eq(binding.meta.read_access, "admin")
            test.eq(#binding.meta.secret_fields, 2)
            local sec_names = {}
            for _, sf in ipairs(binding.meta.secret_fields) do
                sec_names[sf.path[1]] = true
            end
            test.is_true(sec_names.token)
            test.is_true(sec_names.webhook_secret)

            local by_key = {}
            for _, f in ipairs(binding.meta.credential_schema.fields) do
                by_key[f.key] = f
            end
            test.eq(by_key.token.type, "password")
            test.is_true(by_key.token.required)
            test.eq(by_key.team_id.type, "text")
            test.eq(by_key.access_mode.type, "select")
            test.eq(by_key.access_mode.default, "read_only")
            test.eq(by_key.allowed_project_ids.type, "text")
            test.eq(by_key.webhook_secret.type, "password")
            test.is_true(by_key.webhook_secret.advanced)
            test.eq(by_key.timeout_seconds.type, "text")
            test.eq(by_key.timeout_seconds.default, "15")
            test.is_true(by_key.timeout_seconds.advanced)
        end)

        test.it("exposes 8 read tools, 5 approval-gated write tools, 3 traits, 2 MCP presets, and 3 doc pages", function()
            local read_tools = {
                "kickside.vercel.traits:get_user_tool",
                "kickside.vercel.traits:list_projects_tool",
                "kickside.vercel.traits:get_project_tool",
                "kickside.vercel.traits:list_deployments_tool",
                "kickside.vercel.traits:get_deployment_tool",
                "kickside.vercel.traits:get_deployment_events_tool",
                "kickside.vercel.traits:list_domains_tool",
                "kickside.vercel.traits:list_env_vars_tool",
            }
            for _, id in ipairs(read_tools) do
                local e = assert(registry.get(id), id)
                test.eq(e.meta.type, "tool")
                test.is_true(e.meta.public, id)
                test.eq(#e.meta.mcp.required_scopes, 1)
                test.eq(e.meta.mcp.required_scopes[1], "state.read")
            end

            local write_tools = {
                "kickside.vercel.traits:redeploy_tool",
                "kickside.vercel.traits:promote_deployment_tool",
                "kickside.vercel.traits:rollback_deployment_tool",
                "kickside.vercel.traits:cancel_deployment_tool",
                "kickside.vercel.traits:upsert_env_var_tool",
            }
            local confirm_required = {
                ["kickside.vercel.traits:promote_deployment_tool"] = true,
                ["kickside.vercel.traits:rollback_deployment_tool"] = true,
                ["kickside.vercel.traits:upsert_env_var_tool"] = true,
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
                if confirm_required[id] then
                    local schema = assert(json.decode(e.meta.input_schema))
                    test.not_nil(schema.properties.confirm, id .. " must declare confirm property")
                    local found_req = false
                    for _, req in ipairs(schema.required or {}) do
                        if req == "confirm" then found_req = true end
                    end
                    test.is_true(found_req, id .. " must require confirm")
                end
            end

            local r_trait = assert(registry.get("kickside.vercel.traits:vercel_reader"))
            test.eq(r_trait.meta.type, "agent.trait")
            test.eq(r_trait.meta.provider, "vercel")
            test.eq(r_trait.meta.web_component, "kickside-connection-trait-picker")
            test.is_true(r_trait.meta.public)
            test.eq(#r_trait.data.tools, 8)

            local d_trait = assert(registry.get("kickside.vercel.traits:vercel_deployer"))
            test.eq(d_trait.meta.type, "agent.trait")
            test.eq(d_trait.meta.provider, "vercel")
            test.is_true(d_trait.meta.public)
            test.eq(#d_trait.data.tools, 12)

            local o_trait = assert(registry.get("kickside.vercel.traits:vercel_operator"))
            test.eq(o_trait.meta.type, "agent.trait")
            test.eq(o_trait.meta.provider, "vercel")
            test.is_true(o_trait.meta.public)
            test.eq(#o_trait.data.tools, 13)

            local p_reader = assert(registry.get("kickside.vercel.traits:preset.reader"))
            test.eq(p_reader.meta.type, "mcp.preset")
            test.eq(#p_reader.meta.tool_ids, 8)

            local p_operator = assert(registry.get("kickside.vercel.traits:preset.operator"))
            test.eq(p_operator.meta.type, "mcp.preset")
            test.eq(#p_operator.meta.tool_ids, 13)

            for _, doc_id in ipairs({
                "kickside.vercel.docs:pages.overview_and_security",
                "kickside.vercel.docs:pages.deployment_operations",
                "kickside.vercel.docs:pages.release_automation_recipes",
            }) do
                local doc = assert(registry.get(doc_id), doc_id)
                test.eq(doc.meta.type, "wippy.documentation.page")
                test.is_true(tostring(doc.data.path):sub(1, 18) == "connectors/vercel/")
                test.eq(doc.data.document_kind, "guide")
                test.eq(doc.data.status, "stable")
                test.is_true(type(doc.data.content) == "string" and #doc.data.content > 200)
            end
        end)

        test.it("uses exact entry IDs (zero wildcards) and enforces real reader/deployer/operator policy boundaries", function()
            for _, pol_id in ipairs({
                "kickside.vercel.security:module_access",
                "kickside.vercel.security:module_runtime",
                "kickside.vercel.security:reader_tools",
                "kickside.vercel.security:deployer_tools",
                "kickside.vercel.security:operator_tools",
            }) do
                local pol = assert(registry.get(pol_id), pol_id)
                local resources = pol.data.policy.resources
                test.is_true(#resources > 0)
                for _, res in ipairs(resources) do
                    test.is_true(tostring(res):find("*", 1, true) == nil, "wildcard not allowed in " .. pol_id .. ": " .. tostring(res))
                end
            end

            local actor = security.new_actor(uuid.v7(), {})
            local mod_access = assert(security.policy("kickside.vercel.security:module_access"))
            local mod_runtime = assert(security.policy("kickside.vercel.security:module_runtime"))
            local reader_pol = assert(security.policy("kickside.vercel.security:reader_tools"))
            local deployer_pol = assert(security.policy("kickside.vercel.security:deployer_tools"))
            local operator_pol = assert(security.policy("kickside.vercel.security:operator_tools"))

            test.eq(assert(registry.get("kickside.vercel.security:reader_tools")).meta.intent, "tool_access")
            test.eq(assert(registry.get("kickside.vercel.security:deployer_tools")).meta.intent, "tool_access")
            test.eq(assert(registry.get("kickside.vercel.security:operator_tools")).meta.intent, "tool_access")

            -- module_access and module_runtime MUST NOT shadow *_tool policies
            local all_tools = {
                "kickside.vercel.traits:get_user_tool",
                "kickside.vercel.traits:list_projects_tool",
                "kickside.vercel.traits:get_project_tool",
                "kickside.vercel.traits:list_deployments_tool",
                "kickside.vercel.traits:get_deployment_tool",
                "kickside.vercel.traits:get_deployment_events_tool",
                "kickside.vercel.traits:list_domains_tool",
                "kickside.vercel.traits:list_env_vars_tool",
                "kickside.vercel.traits:redeploy_tool",
                "kickside.vercel.traits:promote_deployment_tool",
                "kickside.vercel.traits:rollback_deployment_tool",
                "kickside.vercel.traits:cancel_deployment_tool",
                "kickside.vercel.traits:upsert_env_var_tool",
            }
            for _, tool_id in ipairs(all_tools) do
                test.eq(mod_access:evaluate(actor, "funcs.call", tool_id), "undefined", "module_access must not grant " .. tool_id)
                test.eq(mod_runtime:evaluate(actor, "funcs.call", tool_id), "undefined", "module_runtime must not grant " .. tool_id)
            end

            -- reader_tools allows read tools only
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.vercel.traits:list_projects_tool"), "allow")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.vercel.traits:redeploy_tool"), "undefined")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.vercel.traits:upsert_env_var_tool"), "undefined")

            -- deployer_tools allows vercel_reader, preset.reader, vercel_deployer, read tools, and the 4 deploy tools; denies env-var writes & operator entries
            test.eq(deployer_pol:evaluate(actor, "registry.get", "kickside.vercel.traits:vercel_reader"), "allow")
            test.eq(deployer_pol:evaluate(actor, "registry.get", "kickside.vercel.traits:preset.reader"), "allow")
            test.eq(deployer_pol:evaluate(actor, "registry.get", "kickside.vercel.traits:vercel_deployer"), "allow")
            test.eq(deployer_pol:evaluate(actor, "funcs.call", "kickside.vercel.traits:list_deployments_tool"), "allow")
            test.eq(deployer_pol:evaluate(actor, "funcs.call", "kickside.vercel.traits:redeploy_tool"), "allow")
            test.eq(deployer_pol:evaluate(actor, "funcs.call", "kickside.vercel.traits:promote_deployment_tool"), "allow")
            test.eq(deployer_pol:evaluate(actor, "funcs.call", "kickside.vercel.traits:rollback_deployment_tool"), "allow")
            test.eq(deployer_pol:evaluate(actor, "funcs.call", "kickside.vercel.traits:cancel_deployment_tool"), "allow")
            test.eq(deployer_pol:evaluate(actor, "funcs.call", "kickside.vercel.traits:upsert_env_var_tool"), "undefined")
            test.eq(deployer_pol:evaluate(actor, "registry.get", "kickside.vercel.traits:vercel_operator"), "undefined")
            test.eq(deployer_pol:evaluate(actor, "registry.get", "kickside.vercel.traits:preset.operator"), "undefined")

            -- operator_tools allows reader/deployer/operator traits+presets and all 13 tools including upsert_env_var_tool
            test.eq(operator_pol:evaluate(actor, "registry.get", "kickside.vercel.traits:vercel_reader"), "allow")
            test.eq(operator_pol:evaluate(actor, "registry.get", "kickside.vercel.traits:preset.reader"), "allow")
            test.eq(operator_pol:evaluate(actor, "registry.get", "kickside.vercel.traits:vercel_operator"), "allow")
            test.eq(operator_pol:evaluate(actor, "funcs.call", "kickside.vercel.traits:upsert_env_var_tool"), "allow")

            for _, sec_id in ipairs({
                "kickside.vercel.security:secret_context_dispatch",
                "kickside.vercel.security:secret_context_read",
                "kickside.vercel.security:deny_private_http",
                "kickside.vercel.security:deny_plain_http",
            }) do
                local sec = assert(registry.get(sec_id), sec_id)
                test.is_true(sec.meta.service_only, sec_id .. " must set service_only: true")
            end

            -- Verify get_status delegates to base.get_status without secret_context_read or outbound HTTP policies
            local status_fn = assert(registry.get("kickside.vercel.connection:get_status"))
            local status_pols = status_fn.data and status_fn.data.security and status_fn.data.security.policies or {}
            test.eq(#status_pols, 0, "get_status must delegate to base.get_status with no live HTTP/secret policies")

            -- Verify every outbound HTTP function.lua attaches deny_private_http and deny_plain_http
            local http_fns = {
                "kickside.vercel.connection:test_connection",
                "kickside.vercel.connection:discover_resources",
                "kickside.vercel.connection:get_user",
                "kickside.vercel.connection:list_projects",
                "kickside.vercel.connection:get_project",
                "kickside.vercel.connection:list_deployments",
                "kickside.vercel.connection:get_deployment",
                "kickside.vercel.connection:get_deployment_events",
                "kickside.vercel.connection:list_domains",
                "kickside.vercel.connection:list_env_vars",
                "kickside.vercel.connection:redeploy",
                "kickside.vercel.connection:promote_deployment",
                "kickside.vercel.connection:rollback_deployment",
                "kickside.vercel.connection:cancel_deployment",
                "kickside.vercel.connection:upsert_env_var",
                "kickside.vercel.connection:verify_webhook_signature",
                "kickside.vercel.source:pull_deployments",
                "kickside.vercel.source:pull_deployments_keys",
                "kickside.vercel.traits:get_user_tool",
                "kickside.vercel.traits:list_projects_tool",
                "kickside.vercel.traits:get_project_tool",
                "kickside.vercel.traits:list_deployments_tool",
                "kickside.vercel.traits:get_deployment_tool",
                "kickside.vercel.traits:get_deployment_events_tool",
                "kickside.vercel.traits:list_domains_tool",
                "kickside.vercel.traits:list_env_vars_tool",
                "kickside.vercel.traits:redeploy_tool",
                "kickside.vercel.traits:promote_deployment_tool",
                "kickside.vercel.traits:rollback_deployment_tool",
                "kickside.vercel.traits:cancel_deployment_tool",
                "kickside.vercel.traits:upsert_env_var_tool",
            }
            for _, fn_id in ipairs(http_fns) do
                local fn_entry = assert(registry.get(fn_id), fn_id)
                local pols = fn_entry.data and fn_entry.data.security and fn_entry.data.security.policies or {}
                local has_priv, has_plain, has_disp, has_read = false, false, false, false
                for _, p in ipairs(pols) do
                    if p == "kickside.vercel.security:deny_private_http" then has_priv = true end
                    if p == "kickside.vercel.security:deny_plain_http" then has_plain = true end
                    if p == "kickside.vercel.security:secret_context_dispatch" then has_disp = true end
                    if p == "kickside.vercel.security:secret_context_read" then has_read = true end
                end
                test.is_true(has_priv, fn_id .. " missing deny_private_http")
                test.is_true(has_plain, fn_id .. " missing deny_plain_http")
                test.is_true(has_disp, fn_id .. " missing secret_context_dispatch")
                test.is_true(has_read, fn_id .. " missing secret_context_read")
            end
        end)

        test.it("denies unauthenticated calls and hides unknown or foreign connections as NOT_FOUND", function()
            local missing_id = uuid.v7()
            local unauth_exec = funcs.new():with_scope(assert(security.new_scope({})))
            local _, u_err = unauth_exec:call("kickside.vercel.traits:list_projects_tool", {
                connection_id = missing_id,
            })
            test.not_nil(u_err)

            local scope = assert(security.named_scope("app:user"))
            local stranger_exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(scope)

            local secret = "vcp_privateSecret-" .. uuid.v4()
            local wh_secret = "whsec_private-" .. uuid.v4()
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.vercel.connection:connection",
                meta = { class = "connection", provider = "vercel", title = "Owner Vercel" },
                private_context = {
                    token = secret,
                    webhook_secret = wh_secret,
                    access_mode = "read_only",
                },
            })
            test.is_true(reg.success, tostring(reg.error))
            test.is_true(tostring(reg):find(secret, 1, true) == nil)
            test.is_true(tostring(reg):find(wh_secret, 1, true) == nil)

            local _, nf_err = stranger_exec:call("kickside.vercel.traits:get_project_tool", {
                connection_id = missing_id,
                project_id = "prj_web",
            })
            test.not_nil(nf_err)
            test.is_true(errors.is(nf_err, errors.NOT_FOUND))

            local _, f_err = stranger_exec:call("kickside.vercel.traits:list_env_vars_tool", {
                connection_id = conn_id,
                project_id = "prj_web",
            })
            test.not_nil(f_err)
            test.is_true(errors.is(f_err, errors.NOT_FOUND))
            test.is_true(tostring(f_err):find(secret, 1, true) == nil)
            test.is_true(tostring(f_err):find(wh_secret, 1, true) == nil)

            local _, w_err = stranger_exec:call("kickside.vercel.traits:rollback_deployment_tool", {
                connection_id = conn_id,
                project_id = "prj_web",
                deployment_id = "dpl_1",
                confirm = true,
            })
            test.not_nil(w_err)
            test.is_true(errors.is(w_err, errors.NOT_FOUND))
        end)

        test.it("invokes kickside.vercel:client contract for webhook verification and refuses writes on read_only", function()
            local def = assert(contract.get("kickside.vercel:client"))
            local owner_id = uuid.v4()
            local wh_secret = "whsec_contract_stub_999"
            local svc = assert(component.get_service())
            local reg = svc:register({
                component_id = owner_id,
                impl_id = "kickside.vercel.connection:connection",
                meta = { class = "connection", provider = "vercel", title = "Contract Vercel" },
                private_context = {
                    token = "vcp_contractStub00001111",
                    webhook_secret = wh_secret,
                    access_mode = "read_only",
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            local inst, o_err = def:open("kickside.vercel.connection:connection", { component_id = owner_id })
            test.is_nil(o_err)
            test.not_nil(inst)

            local body = '{"id":"evt_1","type":"deployment.ready"}'
            local sig = assert(hash.hmac_sha1(body, wh_secret))
            local vres, verr = inst:verify_webhook_signature({ payload = body, signature = sig })
            test.is_nil(verr)
            test.is_true(vres.valid)

            local _, promo_err = inst:promote_deployment({ project_id = "prj_web", deployment_id = "dpl_1", confirm = true })
            test.not_nil(promo_err)
            test.is_true(errors.is(promo_err, errors.PERMISSION_DENIED))
        end)

        test.it("opens kickside.data:pullable contract binding and calls pull_deployments_keys via funcs.call", function()
            local owner_id = uuid.v4()
            local svc = assert(component.get_service())
            local reg = svc:register({
                component_id = owner_id,
                impl_id = "kickside.vercel.connection:connection",
                meta = { class = "connection", provider = "vercel", title = "Pullable Vercel" },
                private_context = {
                    token = "vcp_pullableStub00001111",
                    access_mode = "read_only",
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            local pullable = assert(contract.get("kickside.data:pullable"))
            local src_inst, open_err = pullable
                :with_context({ component_id = owner_id })
                :open("kickside.vercel.source:deployments_source")
            test.is_nil(open_err)
            test.not_nil(src_inst)

            -- Invoke pull through the live contract binding with an invalid target (0 outbound HTTP)
            local pull_res, pull_err = src_inst:pull({
                cursor = nil,
                config = { target = "staging" },
                limit = 5,
            })
            test.is_nil(pull_err)
            test.is_false(pull_res.success)
            test.eq(pull_res.error.code, "invalid_config")

            -- Invoke pull_deployments_keys through live funcs.call with invalid state (0 outbound HTTP)
            local scope = assert(security.named_scope("app:user"))
            local exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)
                :with_context({ component_id = owner_id })
            local keys_res, keys_err = exec:call("kickside.vercel.source:pull_deployments_keys", {
                cursor = nil,
                config = { state = "NOT_A_REAL_STATE" },
                limit = 5,
            })
            test.is_nil(keys_err)
            test.is_false(keys_res.success)
            test.eq(keys_res.error.code, "invalid_config")
        end)

        test.it("rejects mismatched connection_id when capability is bound", function()
            local scope = assert(security.named_scope("app:user"))
            local exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)
                :with_context({ connection_id = "conn-bound-a" })
            local res, err = exec:call("kickside.vercel.traits:list_projects_tool", {
                connection_id = "conn-other-b",
            })
            test.is_nil(err)
            test.is_false(res.success)
            test.is_true(tostring(res.error):find("does not match", 1, true) ~= nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
