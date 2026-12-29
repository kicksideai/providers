-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local component = require("component")
local funcs = require("funcs")
local json = require("json")
local registry = require("registry")
local security = require("security")
local test = require("test")
local uuid = require("uuid")

local NS = "kickside.linear"
local PROVIDER = "linear"
local READ_TOOL = NS .. ".traits:read_tool"
local WRITE_TOOL = NS .. ".traits:write_tool"
local READ_ACTION = "get_viewer"
local READ_PARAMS = {}
local WRITE_ACTION = "create_issue"
local WRITE_PARAMS = { input = { teamId = "team-fixture", title = "Denied" } }

local function contains_secret(value: unknown, secret: string): boolean
    if value == nil then return false end
    local text = type(value) == "string" and value or tostring(json.encode(value))
    return text:find(secret, 1, true) ~= nil
end

local function scope(): any
    return assert(security.new_scope({ assert(security.policy("app:user")) }))
end

local function actor(prefix: string): any
    return assert(security.new_actor(prefix .. "-" .. uuid.v7(), {}))
end

local function has_item(list: any, expected: string): boolean
    for _, item in ipairs(list or {}) do
        if item == expected then return true end
    end
    return false
end

local function call_as(who: any?, tool_id: string, connection_id: string?, args: any): (any, any?)
    local builder = funcs.new()
    if who then
        builder = builder:with_actor(who):with_scope(scope())
    end
    if connection_id ~= nil then
        builder = builder:with_context({ connection_id = connection_id })
    end
    return builder:call(tool_id, args)
end

local function define_tests()
    test.describe("Linear tool auth and trait boundaries", function()
        test.it("declares reader/writer trait metadata, scopes, security policies, and write approval", function()
            local reader = assert(registry.get(NS .. ".traits:reader"))
            local writer = assert(registry.get(NS .. ".traits:writer"))
            test.eq(reader.meta.type, "agent.trait")
            test.eq(writer.meta.type, "agent.trait")
            test.is_true(reader.meta.public)
            test.is_true(writer.meta.public)
            test.eq(reader.meta.provider, PROVIDER)
            test.eq(writer.meta.provider, PROVIDER)
            test.eq(reader.data.tools[1], READ_TOOL)
            test.eq(writer.data.tools[1], WRITE_TOOL)
            test.is_false(reader.meta.context_schema.additionalProperties)
            test.is_false(writer.meta.context_schema.additionalProperties)

            local read_entry = assert(registry.get(READ_TOOL))
            local write_entry = assert(registry.get(WRITE_TOOL))
            test.is_true(has_item(read_entry.meta.mcp.required_scopes, "state.read"))
            test.is_true(has_item(write_entry.meta.mcp.required_scopes, "state.write"))
            test.is_true(type(write_entry.meta.approval) == "table" and write_entry.meta.approval.required == true)
            test.is_true(has_item(read_entry.data.security.policies, NS .. ".security:secret_context_dispatch"))
            test.is_true(has_item(read_entry.data.security.policies, NS .. ".security:secret_context_read"))
            test.is_true(has_item(read_entry.data.security.policies, NS .. ".security:deny_private_http"))
            test.is_true(has_item(read_entry.data.security.policies, NS .. ".security:deny_plain_http"))
            test.is_true(has_item(read_entry.data.security.policies, NS .. ".security:deny_metadata_http"))
            test.is_true(has_item(write_entry.data.security.policies, NS .. ".security:secret_context_dispatch"))
            test.is_true(has_item(write_entry.data.security.policies, NS .. ".security:secret_context_read"))
            test.is_true(has_item(write_entry.data.security.policies, NS .. ".security:deny_private_http"))
            test.is_true(has_item(write_entry.data.security.policies, NS .. ".security:deny_plain_http"))
            test.is_true(has_item(write_entry.data.security.policies, NS .. ".security:deny_metadata_http"))
        end)

        test.it("validates arguments and rejects injected connection_id on read_tool and write_tool", function()
            local user = actor(PROVIDER .. "-arg")
            for _, tool_id in ipairs({ READ_TOOL, WRITE_TOOL }) do
                local missing_action, err1 = call_as(user, tool_id, nil, {})
                test.is_nil(err1)
                test.is_false(missing_action.success)
                test.contains(missing_action.error, "action is required")

                local missing_params, err2 = call_as(user, tool_id, nil, { action = READ_ACTION })
                test.is_nil(err2)
                test.is_false(missing_params.success)
                test.contains(missing_params.error, "params object is required")

                local injected, err3 = call_as(user, tool_id, nil, {
                    action = READ_ACTION, params = READ_PARAMS, connection_id = "foreign-conn",
                })
                test.is_nil(err3)
                test.is_false(injected.success)
                test.contains(injected.error, "Unexpected argument: connection_id")
            end
        end)

        test.it("rejects write actions through read_tool before resolving credentials", function()
            local user = actor(PROVIDER .. "-rw")
            local out, err = call_as(user, READ_TOOL, nil, { action = WRITE_ACTION, params = WRITE_PARAMS })
            test.is_nil(err)
            test.is_false(out.success)
        end)

        test.it("fails closed without actor, without connection_id, or with an unknown connection_id", function()
            local anon_read, anon_read_err = call_as(nil, READ_TOOL, "00000000-0000-4000-8000-000000000099", {
                action = READ_ACTION, params = READ_PARAMS,
            })
            test.is_true(anon_read_err ~= nil or (type(anon_read) == "table" and anon_read.success == false))

            local anon_write, anon_write_err = call_as(nil, WRITE_TOOL, "00000000-0000-4000-8000-000000000099", {
                action = WRITE_ACTION, params = WRITE_PARAMS,
            })
            test.is_true(anon_write_err ~= nil or (type(anon_write) == "table" and anon_write.success == false))

            local user = actor(PROVIDER .. "-no-conn")
            local no_conn_r, no_conn_r_err = call_as(user, READ_TOOL, nil, { action = READ_ACTION, params = READ_PARAMS })
            test.is_true(no_conn_r_err ~= nil or (type(no_conn_r) == "table" and no_conn_r.success == false))

            local no_conn_w, no_conn_w_err = call_as(user, WRITE_TOOL, nil, { action = WRITE_ACTION, params = WRITE_PARAMS })
            test.is_true(no_conn_w_err ~= nil or (type(no_conn_w) == "table" and no_conn_w.success == false))

            local missing_id = uuid.v4()
            local miss_r, miss_r_err = call_as(user, READ_TOOL, missing_id, { action = READ_ACTION, params = READ_PARAMS })
            test.is_true(miss_r_err ~= nil or (type(miss_r) == "table" and miss_r.success == false))
            local miss_w, miss_w_err = call_as(user, WRITE_TOOL, missing_id, { action = WRITE_ACTION, params = WRITE_PARAMS })
            test.is_true(miss_w_err ~= nil or (type(miss_w) == "table" and miss_w.success == false))
        end)

        test.it("denies a foreign actor access to another user's connection without leaking secrets", function()
            local secret = "lin-api-" .. uuid.v4()
            local service = assert(component.get_service())
            local conn_id = uuid.v4()
            local reg = service:register({
                component_id = conn_id,
                impl_id = NS .. ".connection:connection",
                meta = { class = "connection", provider = PROVIDER, title = "Owner Linear" },
                private_context = { api_key = secret },
            })
            test.is_true(reg.success, tostring(reg.error))
            test.is_false(contains_secret(reg, secret))

            local foreign = actor(PROVIDER .. "-foreign")
            local r_out, r_err = call_as(foreign, READ_TOOL, conn_id, { action = READ_ACTION, params = READ_PARAMS })
            test.is_true(r_err ~= nil or (type(r_out) == "table" and r_out.success == false))
            test.is_false(contains_secret(r_out, secret))
            test.is_false(contains_secret(r_err, secret))

            local w_out, w_err = call_as(foreign, WRITE_TOOL, conn_id, { action = WRITE_ACTION, params = WRITE_PARAMS })
            test.is_true(w_err ~= nil or (type(w_out) == "table" and w_out.success == false))
            test.is_false(contains_secret(w_out, secret))
            test.is_false(contains_secret(w_err, secret))
        end)
    end)
end

return { run = test.run_cases(define_tests) }
