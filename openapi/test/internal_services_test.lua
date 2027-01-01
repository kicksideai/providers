-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The administrator setting for internal services, through the functions a member calls.

local test = require("test")
local component = require("component")
local contract = require("contract")
local funcs = require("funcs")
local security = require("security")
local uuid = require("uuid")

local NAMESPACE = "kickside.openapi"
local KEY = "allow_internal_services"
local INTERNAL = "http://127.0.0.1:19129/internal-api"
local HINT = "An administrator can allow internal services in Settings"
local READ = "kickside.openapi.traits:read_tool"
local SPEC = '{"openapi":"3.0.3","info":{"title":"Stock","version":"1.0"},"paths":{"/items":{"get":{"operationId":"listItems","responses":{"200":{}}}}}}'

local function settings(): any
    return assert(assert(contract.get("kickside.settings:settings")):open())
end

local function allow(value: boolean)
    local res = assert(settings():set({ namespace = NAMESPACE, key = KEY, value = value }))
    test.is_true(res.success, tostring(res.error))
end

local function connection(context: any): string
    local id = uuid.v4()
    context.auth_mode = "none"
    local res = assert(component.get_service()):register({
        component_id = id,
        impl_id = "kickside.openapi.connection:connection",
        meta = { class = "connection", provider = "openapi", title = "Stock" },
        private_context = context,
    })
    test.is_true(res.success, tostring(res.error))
    return id
end

-- A member has the module, component, database and outbound HTTP access of an installation,
-- and no private address access.
local function member(context: any?, extra: string?): any
    local policies = {}
    if extra then policies[1] = assert(security.policy(extra)) end
    for _, id in ipairs({
        "kickside.openapi.security:module_access",
        "kickside.component.security:module_access",
        "kickside.component.security:module_runtime",
        "app:member_database",
        "app:member_http_request",
    }) do
        policies[#policies + 1] = assert(security.policy(id))
    end
    local scope = assert(security.new_scope(policies))
    local actor = assert(security.actor())
    test.eq(scope:evaluate(actor, "http_client.private_ip", "127.0.0.1"), "undefined")
    local executor = funcs.new():with_actor(security.new_actor(actor:id(), {})):with_scope(scope):with_context(context or {})
    return {
        -- The stub makes the call inside the member's scope, so the right to call the target is checked too.
        call = function(_: any, target: string, args: any): (any?, error?)
            return executor:call("app:scope_dispatch_stub", { target = target, args = args })
        end,
    }
end

-- The full access of an administrator includes private addresses.
local function full_access(): any
    return funcs.new():with_actor(assert(security.actor())):with_scope(assert(security.new_scope({ assert(security.policy("app:user")) })))
end

-- The text a person reads, from a tool answer or an error.
local function refusal(res: any, err: any): string
    test.is_true(err ~= nil or (type(res) == "table" and res.success == false), "the call is refused")
    return tostring(err or res.error)
end

local function define_tests()
    test.describe("openapi internal services", function()
        test.after_each(function()
            settings():unset({ namespace = NAMESPACE, key = KEY })
        end)

        test.it("is off until an administrator turns it on, and applies at once in both directions", function()
            local id = connection({ base_url = INTERNAL, spec_url = INTERNAL .. "/openapi.json" })
            local args = { connection_id = id, operation_id = "listItems" }

            local value = assert(settings():get({ namespace = NAMESPACE, key = KEY }))
            test.is_true(value.success, tostring(value.error))
            test.eq(value.value, false)
            local off, off_err = member():call(READ, args)
            test.is_true(refusal(off, off_err):find(HINT, 1, true) ~= nil, refusal(off, off_err))

            allow(true)
            local on, on_err = member():call(READ, args)
            test.is_nil(on_err, tostring(on_err))
            test.is_true(on.success, tostring(on.error))
            test.eq(on.data.path, "items")

            allow(false)
            local again, again_err = member():call(READ, args)
            test.is_true(refusal(again, again_err):find(HINT, 1, true) ~= nil)
        end)

        test.it("serves every function of the connection when it is on", function()
            local id = connection({ base_url = INTERNAL, spec_url = INTERNAL .. "/openapi.json" })
            allow(true)
            for name, args in pairs({
                list_operations_tool = {},
                describe_operation_tool = { operation_id = "listItems" },
                read_tool = { operation_id = "listItems" },
                write_tool = { operation_id = "createItem", body = { name = "bolt" } },
            }) do
                args.connection_id = id
                local res, err = member():call("kickside.openapi.traits:" .. name, args)
                test.is_nil(err, name .. ": " .. tostring(err))
                test.is_true(res.success, name .. ": " .. tostring(res.error))
            end
            for _, name in ipairs({ "test_connection", "discover_resources" }) do
                local res, err = member({ component_id = id }):call("kickside.openapi.connection:" .. name, {})
                test.is_nil(err, name .. ": " .. tostring(err))
                test.is_true(res.success, name)
            end
        end)

        -- The test application sets this address as the endpoint override, so the URL check accepts the name
        -- and only the address it resolves to can decide.
        test.it("decides a name that resolves to a private address by the setting, also with full access", function()
            local id = connection({ base_url = "https://localhost:9/resolved", spec_json = SPEC })
            local args = { connection_id = id, operation_id = "listItems" }
            for _, caller in ipairs({ member(), full_access() }) do
                local _, off_err = caller:call(READ, args)
                test.is_true(errors.is(off_err, errors.PERMISSION_DENIED), tostring(off_err))
                test.is_true(tostring(off_err):find(HINT, 1, true) ~= nil, tostring(off_err))
            end

            allow(true)
            local _, on_err = member():call(READ, args)
            test.is_true(errors.is(on_err, errors.UNAVAILABLE), tostring(on_err))
            test.is_true(tostring(on_err):find("connect", 1, true) ~= nil, tostring(on_err))
        end)

        test.it("refuses link-local and metadata addresses in both cases", function()
            local id = connection({ base_url = "http://169.254.169.254/latest", spec_json = SPEC })
            local args = { connection_id = id, operation_id = "listItems" }
            refusal(full_access():call(READ, args))
            allow(true)
            for _, caller in ipairs({ member(), full_access() }) do
                local _, err = caller:call(READ, args)
                test.is_true(errors.is(err, errors.PERMISSION_DENIED), tostring(err))
            end
        end)

        test.it("follows redirects inside the service and refuses a redirect to a metadata address", function()
            local id = connection({ base_url = INTERNAL, spec_url = INTERNAL .. "/openapi.json" })
            allow(true)
            local moved, moved_err = member():call(READ, { connection_id = id, operation_id = "moved" })
            test.is_nil(moved_err, tostring(moved_err))
            test.eq(moved.data.path, "items")
            local _, redirect_err = member():call(READ, { connection_id = id, operation_id = "metadata" })
            test.is_true(errors.is(redirect_err, errors.PERMISSION_DENIED), tostring(redirect_err))
        end)

        test.it("can be changed by an administrator only", function()
            local res, err = member(nil, "kickside.settings.security:module_access")
                :call("kickside.settings:set", { namespace = NAMESPACE, key = KEY, value = true })
            test.is_nil(err, tostring(err))
            test.eq(res.success, false)
            test.eq(res.error, "admin settings write access is required")
            test.eq(assert(settings():get({ namespace = NAMESPACE, key = KEY })).value, false)
            for _, id in ipairs({ "kickside.openapi.client:execute", "kickside.openapi.client:execute_internal" }) do
                local _, call_err = member():call(id, {})
                test.is_true(errors.is(call_err, errors.PERMISSION_DENIED), id .. ": " .. tostring(call_err))
            end
        end)
    end)
end

return { run = test.run_cases(define_tests) }
