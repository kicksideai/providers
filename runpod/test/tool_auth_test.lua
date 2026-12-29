-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Mandatory negative-auth, multi-user isolation, exact-ID policy, schema/metadata,
-- and kickside.runpod:client contract invocation tests.

local test = require("test")
local registry = require("registry")
local contract = require("contract")
local funcs = require("funcs")
local security = require("security")
local uuid = require("uuid")
local component = require("component")
local create_policy = require("create_policy")

local function define_tests()
    test.describe("runpod auth, metadata, schema, and contract", function()
        test.it("declares connection metadata, read_access admin, secret_fields, and advanced schema fields", function()
            local binding = assert(registry.get("kickside.runpod.connection:connection"))
            test.eq(binding.meta.provider, "runpod")
            test.eq(binding.meta.group, "Infrastructure")
            test.eq(binding.meta.icon, "tabler:cpu")
            test.eq(binding.meta.read_access, "admin")
            test.eq(#binding.meta.secret_fields, 1)
            test.eq(binding.meta.secret_fields[1].path[1], "api_key")

            local by_key = {}
            for _, f in ipairs(binding.meta.credential_schema.fields) do
                by_key[f.key] = f
            end
            test.eq(by_key.api_key.type, "password")
            test.is_true(by_key.api_key.required)
            test.eq(by_key.access_mode.default, "read_only")
            test.is_true(by_key.default_cloud_type.advanced)
            test.eq(by_key.default_cloud_type.default, "SECURE")
            test.is_true(by_key.default_datacenter_id.advanced)
            test.is_true(by_key.max_hourly_usd.advanced)
            test.eq(by_key.max_hourly_usd.type, "text")
            test.eq(by_key.max_hourly_usd.default, "0.65")
            test.is_true(by_key.timeout_seconds.advanced)
            test.eq(by_key.timeout_seconds.type, "text")
            test.eq(by_key.timeout_seconds.default, "30")
            for _, f in ipairs(binding.meta.credential_schema.fields) do
                test.neq(f.type, "number", "credential_schema must not use type=number: " .. tostring(f.key))
            end

            -- Platform create_policy accepts string-typed schema defaults cleanly
            local ok_err = create_policy.validate_private_context(binding, {
                api_key = "rpa_schemaTest00001111",
                access_mode = "read_only",
                default_cloud_type = "SECURE",
                max_hourly_usd = "0.65",
                timeout_seconds = "30",
            })
            test.is_nil(ok_err)

            -- create_pod_tool must not expose caller-controlled hourly_rate_usd
            local create_tool = assert(registry.get("kickside.runpod.traits:create_pod_tool"))
            test.is_true(tostring(create_tool.meta.input_schema):find("hourly_rate_usd", 1, true) == nil)
        end)

        test.it("delegates get_status purely to base_connection with no secret/HTTP policies or live probes", function()
            local gs = assert(registry.get("kickside.runpod.connection:get_status"))
            local pols = gs.data and gs.data.security and gs.data.security.policies or {}
            test.eq(#pols, 0, "get_status must not attach secret or HTTP policies")
            local imports = gs.data and gs.data.imports or {}
            test.is_nil(imports.service, "get_status must not import service/HTTP client")

            local conn_id = uuid.v4()
            local svc = assert(component.get_service())
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.runpod.connection:connection",
                meta = { class = "connection", provider = "runpod", title = "Status Test RunPod", connection_state = "connected" },
                private_context = {
                    api_key = "rpa_statusOnlyNoHttp0001",
                    access_mode = "read_only",
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            local def = assert(contract.get("kickside.connection:connection"))
            local inst, o_err = def:open("kickside.runpod.connection:connection", { component_id = conn_id })
            test.is_nil(o_err)
            test.not_nil(inst)

            local st, st_err = inst:get_status({})
            test.is_nil(st_err)
            test.is_true(st.success)
            test.eq(st.status, "connected")
            test.eq(st.details.provider, "runpod")
            test.eq(st.details.name, "Status Test RunPod")
        end)

        test.it("exposes 6 read tools, 4 approval-gated mutating tools, 2 traits, and 2 MCP presets", function()
            local read_tools = {
                "kickside.runpod.traits:list_pods_tool",
                "kickside.runpod.traits:get_pod_tool",
                "kickside.runpod.traits:list_gpu_types_tool",
                "kickside.runpod.traits:list_endpoints_tool",
                "kickside.runpod.traits:list_templates_tool",
                "kickside.runpod.traits:list_network_volumes_tool",
            }
            for _, id in ipairs(read_tools) do
                local e = assert(registry.get(id), id)
                test.eq(e.meta.type, "tool")
                test.is_true(e.meta.public, id)
                test.eq(#e.meta.mcp.required_scopes, 1)
                test.eq(e.meta.mcp.required_scopes[1], "state.read")
            end

            local write_tools = {
                "kickside.runpod.traits:create_pod_tool",
                "kickside.runpod.traits:start_pod_tool",
                "kickside.runpod.traits:stop_pod_tool",
                "kickside.runpod.traits:terminate_pod_tool",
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

            local r_trait = assert(registry.get("kickside.runpod.traits:runpod_reader"))
            test.eq(r_trait.meta.type, "agent.trait")
            test.is_true(r_trait.meta.public)
            test.eq(#r_trait.data.tools, 6)

            local o_trait = assert(registry.get("kickside.runpod.traits:runpod_operator"))
            test.eq(o_trait.meta.type, "agent.trait")
            test.is_true(o_trait.meta.public)
            test.eq(#o_trait.data.tools, 10)

            test.eq(assert(registry.get("kickside.runpod.traits:preset.reader")).meta.type, "mcp.preset")
            test.eq(assert(registry.get("kickside.runpod.traits:preset.operator")).meta.type, "mcp.preset")
        end)

        test.it("uses exact entry IDs (no wildcards) in module_access and module_runtime policies", function()
            for _, pol_id in ipairs({
                "kickside.runpod.security:module_access",
                "kickside.runpod.security:module_runtime",
            }) do
                local pol = assert(registry.get(pol_id), pol_id)
                local resources = pol.data.policy.resources
                test.is_true(#resources > 0)
                for _, res in ipairs(resources) do
                    test.is_true(tostring(res):find("*", 1, true) == nil, "wildcard not allowed in " .. pol_id .. ": " .. tostring(res))
                end
            end
        end)

        test.it("denies unauthenticated calls and hides unknown or foreign connections as NOT_FOUND", function()
            local missing_id = uuid.v7()
            local unauth_exec = funcs.new():with_scope(assert(security.new_scope({})))
            local _, u_err = unauth_exec:call("kickside.runpod.traits:list_pods_tool", {
                connection_id = missing_id,
            })
            test.not_nil(u_err)

            local scope = assert(security.named_scope("app:user"))
            local stranger_exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(scope)

            local secret = "rpa_privateSecret-" .. uuid.v4()
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.runpod.connection:connection",
                meta = { class = "connection", provider = "runpod", title = "Owner RunPod" },
                private_context = {
                    api_key = secret,
                    access_mode = "read_only",
                },
            })
            test.is_true(reg.success, tostring(reg.error))
            test.is_true(tostring(reg):find(secret, 1, true) == nil)

            local _, nf_err = stranger_exec:call("kickside.runpod.traits:get_pod_tool", {
                connection_id = missing_id,
                pod_id = "pod-1",
            })
            test.not_nil(nf_err)
            test.is_true(errors.is(nf_err, errors.NOT_FOUND))

            local _, f_err = stranger_exec:call("kickside.runpod.traits:get_pod_tool", {
                connection_id = conn_id,
                pod_id = "pod-1",
            })
            test.not_nil(f_err)
            test.is_true(errors.is(f_err, errors.NOT_FOUND))
            test.is_true(tostring(f_err):find(secret, 1, true) == nil)

            local _, w_err = stranger_exec:call("kickside.runpod.traits:terminate_pod_tool", {
                connection_id = conn_id,
                pod_id = "pod-1",
            })
            test.not_nil(w_err)
            test.is_true(errors.is(w_err, errors.NOT_FOUND))
            test.is_true(tostring(w_err):find(secret, 1, true) == nil)
        end)

        test.it("invokes kickside.runpod:client contract and refuses writes on read_only connections", function()
            local def = assert(contract.get("kickside.runpod:client"))
            local owner_id = uuid.v4()
            local svc = assert(component.get_service())
            local reg = svc:register({
                component_id = owner_id,
                impl_id = "kickside.runpod.connection:connection",
                meta = { class = "connection", provider = "runpod", title = "Contract RunPod" },
                private_context = {
                    api_key = "rpa_contractStub00001111",
                    access_mode = "read_only",
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            local inst, o_err = def:open("kickside.runpod.connection:connection", { component_id = owner_id })
            test.is_nil(o_err)
            test.not_nil(inst)

            local _, stop_err = inst:stop_pod({ pod_id = "pod-1" })
            test.not_nil(stop_err)
            test.is_true(errors.is(stop_err, errors.PERMISSION_DENIED))
        end)

        test.it("rejects mismatched connection_id when capability is bound", function()
            local scope = assert(security.named_scope("app:user"))
            local exec = funcs.new()
                :with_actor(security.new_actor(uuid.v7(), {}))
                :with_scope(scope)
                :with_context({ connection_id = "conn-bound-a" })
            local res, err = exec:call("kickside.runpod.traits:list_pods_tool", {
                connection_id = "conn-other-b",
            })
            test.is_nil(err)
            test.is_false(res.success)
            test.is_true(tostring(res.error):find("does not match", 1, true) ~= nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
