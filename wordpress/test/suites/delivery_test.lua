-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local api = require("api")
local component = require("component")
local delivery = require("delivery")
local funcs = require("funcs")
local json = require("json")
local test = require("test")
local uuid = require("uuid")

local function fixture(handler: any, run: any)
    local prior = api._http
    api._http = {request_no_redirect = function(method: string, url: string, options: any)
        local path = url:match("/wp%-json/wp/v2([^?]+)")
        if path == "/users/me" then
            return {status_code = 200, body = '{"id":5,"capabilities":{"edit_posts":true}}'}
        elseif path == "/types/post" then
            return {status_code = 200, body = '{"slug":"post","rest_base":"posts","capabilities":{"create_posts":"edit_posts"}}'}
        end
        return handler(method, path, options)
    end}
    local ok, err = pcall(run)
    api._http = prior
    if not ok then error(err) end
end

local function request(): any
    local service = assert(component.get_service())
    local id, key = uuid.v4(), uuid.v4()
    local record = service:register({component_id = id, impl_id = "kickside.wordpress.connection:wordpress_connection",
        meta = {provider = "wordpress", class = "connection"}, private_context = {
            site_url = "https://www.example.com", username = "fixture", application_password = uuid.v4(),
        }})
    test.is_true(record.success)
    return {origin = "fixture", sink_op = "upsert", identity_key = key, idempotency_key = key,
        config = {connection_id = id}, input = {title = "Review draft", content = "<script>Text</script>"}}
end

local function define_tests()
    test.describe("WordPress durable delivery", function()
        test.it("reserves and commits one draft, replays it, and refuses changed input and foreign refs", function()
            local req = request()
            local calls = 0
            fixture(function(method, path, options)
                calls = calls + 1
                test.eq(method, "POST")
                test.eq(path, "/posts")
                local body = json.decode(options.body)
                test.eq(body.status, "draft")
                test.eq(body.content, "&lt;script&gt;Text&lt;/script&gt;")
                return {status_code = 201, body = '{"id":77,"status":"draft","modified_gmt":"2026-12-11T00:00:00"}'}
            end, function()
                local first = delivery.draft(req)
                test.is_true(first.success, tostring(first.error and first.error.message))
                test.eq(first.dest_ref.id, 77)
                local replay = delivery.draft(req)
                test.is_true(replay.replayed)
                test.eq(replay.dest_ref.id, 77)
                req.input.title = "Different text"
                local changed = delivery.draft(req)
                test.is_false(changed.success)
                test.contains(changed.error.message, "different input")
                req.dest_ref = {site = "https://elsewhere.example.com", origin = req.origin, component_id = req.config.connection_id}
                test.is_false(delivery.draft(req).success)
                test.eq(calls, 1)
            end)
        end)

        test.it("uses the configured connection for a tool projected into a Workflow", function()
            local req = request()
            local caller = assert(funcs.new():with_context({component_id = uuid.v4()}))
            local value, err = caller:call("app.suites:call_delivery_tool", {
                connection_id = req.config.connection_id, proposal_id = req.identity_key,
                idempotency_key = req.idempotency_key, payload = req.input,
            })
            test.is_nil(err)
            test.is_true(value.success, tostring(value.error and value.error.message))
            test.eq(value.dest_ref.id, 79)
        end)

        test.it("records an uncertain POST before sending and never repeats it", function()
            local req = request()
            local calls = 0
            fixture(function()
                calls = calls + 1
                return nil, errors.new({kind = errors.UNAVAILABLE, message = "upstream disconnected"})
            end, function()
                local first = delivery.draft(req)
                test.eq(first.error.code, "destination_receipt_uncertain")
                local replay = delivery.draft(req)
                test.is_false(replay.success)
                test.contains(replay.error.message, "uncertain")
                test.eq(calls, 1)
            end)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return {
    run = function(options) return run_cases(options) end,
    call_tool = function(args: any): any
        local result
        fixture(function(method, path)
            test.eq(method, "POST")
            test.eq(path, "/posts")
            return {status_code = 201, body = '{"id":79,"status":"draft","modified_gmt":"2026-12-11T00:00:00"}'}
        end, function()
            result = delivery.tool(args, "editor")
        end)
        return result
    end,
}
