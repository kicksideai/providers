-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local component = require("component")
local contract = require("contract")
local funcs = require("funcs")
local json = require("json")
local sql = require("sql")
local test = require("test")
local uuid = require("uuid")

local BINDING = "kickside.wordpress.connection:wordpress_connection"

local function contains_secret(response: unknown, secret: string): boolean
    local encoded = json.encode(response)
    return type(encoded) == "string" and encoded:find(secret, 1, true) ~= nil
end

local function register(url: string, secret: string): (string, {[string]: unknown})
    local service = assert(component.get_service())
    local id = uuid.v4()
    local response = service:register({component_id = id, impl_id = BINDING,
        meta = {class = "connection", provider = "wordpress", title = "WordPress contract fixture"},
        private_context = {site_url = url, username = "fixture", application_password = secret}})
    test.is_true(response.success)
    test.is_false(contains_secret(response, secret))
    return id, service
end

local function define_tests()
    test.describe("WordPress registered contracts", function()
        test.it("persists credentials only as authenticated ciphertext and omits them from public service and tool results", function()
            local secret = uuid.v4() .. uuid.v4()
            local id, service = register("http://127.0.0.1:1", secret)
            local db = assert(sql.get("app:db"))
            local rows = db:query([[SELECT private_context, encrypted_secrets FROM kickside_components WHERE component_id = $1]], {id})
            db:release()
            test.eq(#rows, 1)
            test.is_true(type(rows[1].encrypted_secrets) == "string" and #rows[1].encrypted_secrets > #secret)
            test.is_false(rows[1].encrypted_secrets:find(secret, 1, true) ~= nil)
            local private = json.decode(rows[1].private_context)
            test.is_true(private.application_password.set)
            test.is_false(rows[1].private_context:find(secret, 1, true) ~= nil)
            test.eq(private.site_url, "http://127.0.0.1:1")
            local other = register("http://127.0.0.1:1", secret)
            local comparison_db = assert(sql.get("app:db"))
            local comparison = comparison_db:query("SELECT encrypted_secrets FROM kickside_components WHERE component_id=$1", {other})
            comparison_db:release()
            test.is_true(comparison[1].encrypted_secrets ~= rows[1].encrypted_secrets)
            test.is_false(contains_secret(service:get({component_id = id}), secret))
            local instance = assert(component.open(id, component.ACCESS.READ, "kickside.connection:connection"))
            test.is_false(contains_secret(instance:get_status({}), secret))
            local result, err = instance:test_connection({})
            test.is_true(err ~= nil or result.success == false)
            test.is_false(tostring(err):find(secret, 1, true) ~= nil)
            test.is_false(contains_secret(result, secret))
            local builder = assert(funcs.new():with_context({connection_id = id}))
            local output, tool_err = builder:call("kickside.wordpress.traits:content_read", {action = "list"})
            test.is_false(contains_secret(output, secret))
            test.is_false(tostring(tool_err):find(secret, 1, true) ~= nil)
        end)

        test.it("refuses a mismatched writing origin through the real writable binding", function()
            local id = register("https://example.com", uuid.v4())
            local writable = assert(contract.get("kickside.data:writable"))
            local instance = assert(writable:with_context({component_id = id}):open("kickside.wordpress.sink:draft_sink"))
            local result, err = instance:write({origin = "wrong", automation_ref = {id = "automation"}, sink_op = "upsert",
                input = {title = "A title", content = "A body"}, identity_key = "record", idempotency_key = "delivery"})
            test.is_true(err ~= nil or result.success == false)
            local message = err and tostring(err) or result.error.message
            test.contains(message, "origin")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return {run = function(options) return run_cases(options) end}
