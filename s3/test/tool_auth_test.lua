-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Mandatory negative-auth, multi-user isolation, exact-ID policy, schema/metadata,
-- approval gate, MCP preset, docs, and kickside.s3:client contract tests.

local test = require("test")
local registry = require("registry")
local contract = require("contract")
local funcs = require("funcs")
local security = require("security")
local uuid = require("uuid")
local component = require("component")

local function define_tests()
    test.describe("s3 auth, metadata, policies, docs, and contract", function()
        test.it("declares connection metadata, read_access admin, secret_fields, and credential_schema fields", function()
            local binding = assert(registry.get("kickside.s3.connection:connection"))
            test.eq(binding.meta.provider, "s3")
            test.eq(binding.meta.group, "Infrastructure")
            test.eq(binding.meta.icon, "tabler:bucket")
            test.eq(binding.meta.read_access, "admin")
            test.eq(#binding.meta.secret_fields, 3)

            local secret_names: { [string]: boolean } = {}
            for _, sf in ipairs(binding.meta.secret_fields) do
                secret_names[sf.path[1]] = true
            end
            test.is_true(secret_names["access_key_id"])
            test.is_true(secret_names["secret_access_key"])
            test.is_true(secret_names["session_token"])

            local by_key: { [string]: any } = {}
            for _, f in ipairs(binding.meta.credential_schema.fields) do
                by_key[f.key] = f
            end
            test.eq(by_key.provider_preset.type, "select")
            test.eq(by_key.provider_preset.default, "cloudflare_r2")
            test.eq(by_key.endpoint_url.type, "url")
            test.is_true(by_key.endpoint_url.required)
            test.eq(by_key.region.default, "auto")
            test.is_true(by_key.region.required)
            test.eq(by_key.default_bucket.type, "text")
            test.is_true(by_key.default_bucket.required)
            test.eq(by_key.access_key_id.type, "password")
            test.eq(by_key.secret_access_key.type, "password")
            test.eq(by_key.session_token.type, "password")
            test.is_true(by_key.session_token.advanced)
            test.eq(by_key.path_style.type, "checkbox")
            test.eq(by_key.path_style.default, true)
            test.eq(by_key.access_mode.default, "read_only")
            test.eq(by_key.project_storage_entry.type, "checkbox")
            test.eq(by_key.project_storage_entry.default, false)
            test.is_true(by_key.project_storage_entry.advanced)
            test.eq(by_key.projected_entry_name.type, "text")
            test.eq(by_key.max_object_bytes.type, "text")
            test.eq(by_key.max_object_bytes.default, "10485760")
            test.eq(by_key.max_presign_seconds.type, "text")
            test.eq(by_key.max_presign_seconds.default, "3600")
            test.eq(by_key.timeout_seconds.type, "text")
            test.eq(by_key.timeout_seconds.default, "20")
        end)

        test.it("exposes 5 read tools, 4 approval-gated write tools, 3 traits, 2 MCP presets, and 4 docs pages", function()
            local read_tools = {
                "kickside.s3.traits:list_buckets_tool",
                "kickside.s3.traits:list_objects_tool",
                "kickside.s3.traits:head_object_tool",
                "kickside.s3.traits:get_object_text_tool",
                "kickside.s3.traits:presign_get_url_tool",
            }
            for _, id in ipairs(read_tools) do
                local e = assert(registry.get(id), id)
                test.eq(e.meta.type, "tool")
                test.is_true(e.meta.public, id)
                test.eq(#e.meta.mcp.required_scopes, 1)
                test.eq(e.meta.mcp.required_scopes[1], "state.read")
            end

            local write_tools = {
                "kickside.s3.traits:put_object_text_tool",
                "kickside.s3.traits:presign_put_url_tool",
                "kickside.s3.traits:copy_object_tool",
                "kickside.s3.traits:delete_object_tool",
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

            local r_trait = assert(registry.get("kickside.s3.traits:s3_reader"))
            test.eq(r_trait.meta.type, "agent.trait")
            test.eq(r_trait.meta.provider, "s3")
            test.eq(r_trait.meta.web_component, "kickside-connection-trait-picker")
            test.is_true(r_trait.meta.public)
            test.eq(#r_trait.data.tools, 5)

            local p_trait = assert(registry.get("kickside.s3.traits:s3_publisher"))
            test.eq(p_trait.meta.type, "agent.trait")
            test.is_true(p_trait.meta.public)
            test.eq(#p_trait.data.tools, 8)
            for _, tid in ipairs(p_trait.data.tools) do
                test.neq(tid, "kickside.s3.traits:delete_object_tool")
            end

            local o_trait = assert(registry.get("kickside.s3.traits:s3_operator"))
            test.eq(o_trait.meta.type, "agent.trait")
            test.is_true(o_trait.meta.public)
            test.eq(#o_trait.data.tools, 9)

            local pr = assert(registry.get("kickside.s3.traits:preset.reader"))
            test.eq(pr.meta.type, "mcp.preset")
            test.eq(#pr.meta.tool_ids, 5)

            local po = assert(registry.get("kickside.s3.traits:preset.operator"))
            test.eq(po.meta.type, "mcp.preset")
            test.eq(#po.meta.tool_ids, 9)

            for _, doc_id in ipairs({
                "kickside.s3.docs:pages.connectors.s3.cloudflare-r2",
                "kickside.s3.docs:pages.connectors.s3.aws-s3-iam",
                "kickside.s3.docs:pages.connectors.s3.presigned-staging",
                "kickside.s3.docs:pages.connectors.s3.kb10-and-workflows",
            }) do
                local doc = assert(registry.get(doc_id), doc_id)
                test.eq(doc.meta.type, "wippy.documentation.page")
                test.eq(doc.data.document_kind, "guide")
                test.eq(doc.data.status, "stable")
                test.is_true(type(doc.data.content) == "string" and #doc.data.content > 100)
            end
        end)

        test.it("uses exact entry IDs (no wildcards) in module_access, module_runtime, and split tool_access policies", function()
            for _, pol_id in ipairs({
                "kickside.s3.security:module_access",
                "kickside.s3.security:module_runtime",
                "kickside.s3.security:projection_admin",
                "kickside.s3.security:reader_tools",
                "kickside.s3.security:publisher_tools",
                "kickside.s3.security:operator_tools",
            }) do
                local pol = assert(registry.get(pol_id), pol_id)
                local resources = pol.data.policy.resources
                test.is_true(#resources > 0, pol_id)
                for _, res in ipairs(resources) do
                    test.is_true(tostring(res):find("*", 1, true) == nil, "wildcard not allowed in " .. pol_id .. ": " .. tostring(res))
                end
            end

            test.eq(assert(registry.get("kickside.s3.security:reader_tools")).meta.intent, "tool_access")
            test.eq(assert(registry.get("kickside.s3.security:operator_tools")).meta.intent, "tool_access")
            test.is_true(assert(registry.get("kickside.s3.security:secret_context_dispatch")).meta.service_only)
            test.is_true(assert(registry.get("kickside.s3.security:secret_context_read")).meta.service_only)
            test.is_true(assert(registry.get("kickside.s3.security:projection_registry_read")).meta.service_only)
            test.is_true(assert(registry.get("kickside.s3.security:projection_dispatch")).meta.service_only)
            test.is_true(assert(registry.get("kickside.s3.security:projection_monitor")).meta.service_only)
            test.eq(assert(registry.get("kickside.s3.security:deny_private_http")).data.policy.effect, "deny")
            test.eq(assert(registry.get("kickside.s3.security:deny_plain_http")).data.policy.effect, "deny")

            -- Data-plane methods and read-only probes must NEVER carry projection_dispatch or overlay write policies!
            local no_proj_mutate = {
                "kickside.s3.connection:get_status",
                "kickside.s3.connection:test_connection",
                "kickside.s3.connection:discover_resources",
                "kickside.s3.connection:list_buckets",
                "kickside.s3.connection:list_objects",
                "kickside.s3.connection:head_object",
                "kickside.s3.connection:get_object_text",
                "kickside.s3.connection:presign_get_url",
                "kickside.s3.connection:put_object_text",
                "kickside.s3.connection:presign_put_url",
                "kickside.s3.connection:copy_object",
                "kickside.s3.connection:delete_object",
                "kickside.s3.connection:get_projected_entry",
            }
            for _, fn_id in ipairs(no_proj_mutate) do
                local fn_entry = assert(registry.get(fn_id), fn_id)
                local sec = type(fn_entry.data) == "table" and fn_entry.data.security or nil
                local pols = type(sec) == "table" and sec.policies or {}
                for _, pid in ipairs(pols) do
                    test.neq(pid, "kickside.s3.security:projection_dispatch", fn_id .. " must NOT carry projection_dispatch")
                    test.is_nil(tostring(pid):find("projection_writer", 1, true), fn_id .. " must NOT carry projection_writer policies")
                end
            end

            -- Even sync_projected_storage and delete must route via projection_dispatch (actor RPC)
            -- and NEVER carry direct overlay-write or env.set policies!
            for _, fn_id in ipairs({ "kickside.s3.connection:sync_projected_storage", "kickside.s3.connection:delete" }) do
                local fn_entry = assert(registry.get(fn_id), fn_id)
                local pols = fn_entry.data.security.policies
                local has_dispatch = false
                for _, pid in ipairs(pols) do
                    if pid == "kickside.s3.security:projection_dispatch" then has_dispatch = true end
                    test.is_nil(tostring(pid):find("projection_writer", 1, true), fn_id .. " must NOT hold direct writer policies")
                end
                test.is_true(has_dispatch, fn_id .. " must dispatch via projection_dispatch")
            end

            -- Least-privilege subject evaluation: module_access and reader/operator policies must NOT grant registry.get on projected *.aws!
            for _, pol_id in ipairs({
                "kickside.s3.security:module_access",
                "kickside.s3.security:module_runtime",
                "kickside.s3.security:projection_admin",
                "kickside.s3.security:reader_tools",
                "kickside.s3.security:publisher_tools",
                "kickside.s3.security:operator_tools",
            }) do
                local pol = assert(security.policy(pol_id), pol_id)
                test.neq(pol:evaluate(security.actor(), "registry.get", "kickside.s3.projected:prod.aws"), "allow", pol_id .. " must NOT grant registry.get on *.aws")
                test.neq(pol:evaluate(security.actor(), "registry.apply", "kickside.s3.projected:prod"), "allow", pol_id .. " must NOT grant registry.apply")
            end

            -- Directly evaluate deny_plain_http and deny_private_http policies via security.policy.
            local deny_plain = assert(security.policy("kickside.s3.security:deny_plain_http"))
            test.eq(deny_plain:evaluate(security.actor(), "http_client.request", "http://169.254.169.254/latest/meta-data/"), "deny")
            test.eq(deny_plain:evaluate(security.actor(), "http_client.request", "http://s3.us-east-1.amazonaws.com/bucket"), "deny")
            test.neq(deny_plain:evaluate(security.actor(), "http_client.request", "https://s3.us-east-1.amazonaws.com/bucket"), "deny")
            local deny_priv = assert(security.policy("kickside.s3.security:deny_private_http"))
            test.eq(deny_priv:evaluate(security.actor(), "http_client.private_ip", "https://127.0.0.1/bucket"), "deny")
            test.eq(deny_priv:evaluate(security.actor(), "http_client.private_ip", "https://169.254.169.254/latest/"), "deny")

            -- Verify module_access and module_runtime do NOT shadow split tool_access policies
            -- AND do NOT grant sync_projected_storage (gated strictly by projection_admin).
            local mod_access_pol = assert(security.policy("kickside.s3.security:module_access"))
            local mod_runtime_pol = assert(security.policy("kickside.s3.security:module_runtime"))
            local proj_admin_pol = assert(security.policy("kickside.s3.security:projection_admin"))
            test.neq(mod_access_pol:evaluate(security.actor(), "funcs.call", "kickside.s3.connection:sync_projected_storage"), "allow")
            test.neq(mod_runtime_pol:evaluate(security.actor(), "funcs.call", "kickside.s3.connection:sync_projected_storage"), "allow")
            test.eq(proj_admin_pol:evaluate(security.actor(), "funcs.call", "kickside.s3.connection:sync_projected_storage"), "allow")

            -- Verify single-writer actor projection_writer policies use fine-grained volatile overlay actions
            -- (ZERO durable registry.apply anywhere in kickside.s3.security!).
            local proj_ov_pol = assert(security.policy("kickside.s3.security:projection_writer_overlay"))
            local proj_ent_pol = assert(security.policy("kickside.s3.security:projection_writer_entries"))
            local proj_ep_pol = assert(security.policy("kickside.s3.security:projection_endpoints_read"))
            local proj_env_pol = assert(security.policy("kickside.s3.security:projection_writer_env"))
            local proj_disp_pol = assert(security.policy("kickside.s3.security:projection_dispatch"))
            test.eq(proj_ov_pol:evaluate(security.actor(), "registry.overlay.get", "kickside.s3:projection"), "allow")
            test.eq(proj_ov_pol:evaluate(security.actor(), "registry.overlay.apply", "kickside.s3:projection"), "allow")
            test.neq(proj_ov_pol:evaluate(security.actor(), "registry.apply", "kickside.s3.projected:prod"), "allow")
            test.eq(proj_ent_pol:evaluate(security.actor(), "registry.overlay.create.cloudstorage.s3", "kickside.s3.projected:prod"), "allow")
            test.eq(proj_ent_pol:evaluate(security.actor(), "registry.overlay.create.config.aws", "kickside.s3.projected:prod.aws"), "allow")
            test.eq(proj_ent_pol:evaluate(security.actor(), "registry.overlay.create.env.variable", "kickside.s3.projected:prod.ak"), "allow")
            test.neq(proj_ent_pol:evaluate(security.actor(), "registry.overlay.create.cloudstorage.s3", "app:other"), "allow")
            test.eq(proj_ep_pol:evaluate(security.actor(), "registry.get", "kickside.s3:endpoints"), "allow")
            test.eq(proj_env_pol:evaluate(security.actor(), "env.set", "KICKSIDE_S3_0123456789ABCDEF0123_AK"), "allow")
            test.neq(proj_env_pol:evaluate(security.actor(), "env.get", "KICKSIDE_S3_0123456789ABCDEF0123_AK"), "allow")
            test.neq(proj_env_pol:evaluate(security.actor(), "env.set", "OTHER_ENV_VAR"), "allow")
            test.eq(proj_disp_pol:evaluate(security.actor(), "funcs.call", "kickside.s3.projection:dispatch_request"), "allow")
            test.neq(proj_disp_pol:evaluate(security.actor(), "funcs.call", "kickside.s3.connection:delete"), "allow")

            local pw_hub = assert(security.policy("kickside.s3.security:projection_writer_hub"))
            test.eq(pw_hub:evaluate(security.actor(), "process.registry.register", "kickside.s3.projection.reconciler"), "allow")
            test.neq(pw_hub:evaluate(security.actor(), "process.registry.register.consistent", "kickside.s3.projection.reconciler"), "allow")
            test.neq(pw_hub:evaluate(security.actor(), "process.registry.register", "other.hub"), "allow")

            local pw_events = assert(security.policy("kickside.s3.security:projection_writer_events"))
            test.eq(pw_events:evaluate(security.actor(), "events.subscribe", "registry"), "allow")
            test.eq(pw_events:evaluate(security.actor(), "events.subscribe", "kickside.s3.projection"), "allow")
            test.neq(pw_events:evaluate(security.actor(), "events.subscribe", "other.system"), "allow")

            for _, tid in ipairs(assert(registry.get("kickside.s3.traits:s3_operator")).data.tools) do
                test.neq(mod_access_pol:evaluate(security.actor(), "funcs.call", tid), "allow", "module_access must NOT grant " .. tid)
                test.neq(mod_runtime_pol:evaluate(security.actor(), "funcs.call", tid), "allow", "module_runtime must NOT grant " .. tid)
            end

            -- Verify operator_tools grants every tool bundled in s3_operator and preset.operator.
            local op_policy = assert(security.policy("kickside.s3.security:operator_tools"))
            for _, tid in ipairs(assert(registry.get("kickside.s3.traits:s3_operator")).data.tools) do
                test.eq(op_policy:evaluate(security.actor(), "funcs.call", tid), "allow", "operator_tools must grant " .. tid)
            end
            local rd_policy = assert(security.policy("kickside.s3.security:reader_tools"))
            for _, tid in ipairs(assert(registry.get("kickside.s3.traits:s3_reader")).data.tools) do
                test.eq(rd_policy:evaluate(security.actor(), "funcs.call", tid), "allow", "reader_tools must grant " .. tid)
            end
            test.neq(rd_policy:evaluate(security.actor(), "funcs.call", "kickside.s3.traits:delete_object_tool"), "allow")
            local pub_policy = assert(security.policy("kickside.s3.security:publisher_tools"))
            test.eq(pub_policy:evaluate(security.actor(), "funcs.call", "kickside.s3.traits:put_object_text_tool"), "allow")
            test.neq(pub_policy:evaluate(security.actor(), "funcs.call", "kickside.s3.traits:delete_object_tool"), "allow")
        end)

        test.it("denies unauthenticated calls and hides unknown or foreign connections as NOT_FOUND", function()
            local missing_id = uuid.v7()
            local unauth_exec = funcs.new():with_scope(assert(security.new_scope({})))
            local _, u_err = unauth_exec:call("kickside.s3.traits:list_objects_tool", {
                connection_id = missing_id,
            })
            test.not_nil(u_err)

            local scope = assert(security.named_scope("app:user"))
            local stranger_exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(scope)

            local secret = "s3SuperSecret-" .. uuid.v4()
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.s3.connection:connection",
                meta = { class = "connection", provider = "s3", title = "Owner R2" },
                private_context = {
                    endpoint_url = "https://owner123.r2.cloudflarestorage.com",
                    region = "auto",
                    default_bucket = "owner-bucket",
                    access_key_id = "AKIAOWNER00000000001",
                    secret_access_key = secret,
                    access_mode = "read_only",
                    project_storage_entry = false,
                },
            })
            test.is_true(reg.success, tostring(reg.error))
            test.is_true(tostring(reg):find(secret, 1, true) == nil)

            local _, nf_err = stranger_exec:call("kickside.s3.traits:head_object_tool", {
                connection_id = missing_id,
                key = "a.txt",
            })
            test.not_nil(nf_err)
            test.is_true(errors.is(nf_err, errors.NOT_FOUND))

            local _, f_err = stranger_exec:call("kickside.s3.traits:head_object_tool", {
                connection_id = conn_id,
                key = "a.txt",
            })
            test.not_nil(f_err)
            test.is_true(errors.is(f_err, errors.NOT_FOUND))
            test.is_true(tostring(f_err):find(secret, 1, true) == nil)

            local _, w_err = stranger_exec:call("kickside.s3.traits:delete_object_tool", {
                connection_id = conn_id,
                key = "a.txt",
                confirm = true,
            })
            test.not_nil(w_err)
            test.is_true(errors.is(w_err, errors.NOT_FOUND))
            test.is_true(tostring(w_err):find(secret, 1, true) == nil)
        end)

        test.it("invokes kickside.s3:client contract and refuses writes on read_only connections", function()
            local def = assert(contract.get("kickside.s3:client"))
            local owner_id = uuid.v4()
            local svc = assert(component.get_service())
            local reg = svc:register({
                component_id = owner_id,
                impl_id = "kickside.s3.connection:connection",
                meta = { class = "connection", provider = "s3", title = "Contract R2" },
                private_context = {
                    endpoint_url = "https://contract123.r2.cloudflarestorage.com",
                    region = "auto",
                    default_bucket = "contract-bucket",
                    access_key_id = "TEST_KEY_0001",
                    secret_access_key = "test-secret-0001",
                    access_mode = "read_only",
                    project_storage_entry = false,
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            local inst, o_err = def:open("kickside.s3.connection:connection", { component_id = owner_id })
            test.is_nil(o_err)
            test.not_nil(inst)

            local presigned, pg_err = inst:presign_get_url({ key = "docs/readme.md", expires_in = 300 })
            test.is_nil(pg_err)
            test.is_true(presigned.success)
            test.is_true(presigned.url:find("https://contract123.r2.cloudflarestorage.com/contract-bucket/docs/readme.md", 1, true) == 1)

            local _, put_err = inst:put_object_text({ key = "docs/out.md", content = "blocked" })
            test.not_nil(put_err)
            test.is_true(errors.is(put_err, errors.PERMISSION_DENIED))
        end)

        test.it("rejects mismatched connection_id when capability is bound", function()
            local scope = assert(security.named_scope("app:user"))
            local exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)
                :with_context({ connection_id = "conn-bound-a" })
            local res, err = exec:call("kickside.s3.traits:list_objects_tool", {
                connection_id = "conn-other-b",
            })
            test.is_nil(err)
            test.is_false(res.success)
            test.is_true(tostring(res.error):find("does not match", 1, true) ~= nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
