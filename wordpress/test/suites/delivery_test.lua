-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local approval = require("approval")
local api = require("api")
-- Fixtures substitute network and capacity together. Registered component tests
-- continue to exercise the platform owner and database.
api._capacity = {invoke = function(_, operation) return operation() end}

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

local function request(review_required: boolean?): any
    local service = assert(component.get_service())
    local id, key = uuid.v4(), uuid.v4()
    local record = service:register({component_id = id, impl_id = "kickside.wordpress.connection:wordpress_connection",
        meta = {provider = "wordpress", class = "connection"}, private_context = {
            site_url = "https://www.example.com", username = "fixture", application_password = uuid.v4(), review_required = review_required,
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
                test.eq(replay.result, "noop")
                test.is_nil(replay.replayed)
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

        test.it("creates one destination across distinct delivery keys for the same identity", function()
            local req, calls = request(), 0
            fixture(function()
                calls = calls + 1
                return {status_code = 201, body = '{"id":80,"status":"draft","modified_gmt":"2026-12-11T00:00:00"}'}
            end, function()
                local first = delivery.draft(req)
                req.idempotency_key = uuid.v4()
                local next_delivery = delivery.draft(req)
                test.eq(first.result, "created")
                test.eq(next_delivery.result, "noop")
                test.eq(next_delivery.dest_ref.id, first.dest_ref.id)
                test.is_nil(next_delivery.replayed)
                test.eq(calls, 1)
            end)
        end)

        test.it("requires the exact actor-bound approved Inbox payload before dispatch", function()
            local req, calls = request(true), 0
            local review_id = "workflow-decision:fixture:approved"
            local args = {connection_id = req.config.connection_id, proposal_id = req.identity_key,
                idempotency_key = req.idempotency_key, payload = req.input, review_id = review_id}
            local actor = "6d0f9b52-4f0e-4c41-9a43-3f1b8a2c7e15"
            local item = {id = review_id, source_id = review_id, item_type = "flow_decision", status = "rejected",
                action = "reject", resolved_by = actor, form = {wordpress = {actor = actor,
                    connection_id = args.connection_id, operation = "editor", payload = {
                        origin = "tool:" .. actor, identity_key = args.proposal_id,
                        idempotency_key = args.idempotency_key, input = args.payload,
                    }}}}
            local read = approval._read
            approval._read = function() return item end
            fixture(function()
                calls = calls + 1
                return {status_code = 201, body = '{"id":81,"status":"draft","modified_gmt":"2026-12-11T00:00:00"}'}
            end, function()
                test.eq(delivery.tool(args, "editor").error.code, "permission_denied")
                item.status, item.action = "approved", "approve"
                item.resolved_by = "different-user"
                test.eq(delivery.tool(args, "editor").error.code, "permission_denied")
                item.resolved_by = actor
                item.form.wordpress.connection_id = "different-connection"
                test.eq(delivery.tool(args, "editor").error.code, "permission_denied")
                item.form.wordpress.connection_id = args.connection_id
                item.form.wordpress.operation = "publish"
                test.eq(delivery.tool(args, "editor").error.code, "permission_denied")
                item.form.wordpress.operation = "editor"
                local input = args.payload
                args.payload = {title = "Changed after review", content = input.content}
                test.eq(delivery.tool(args, "editor").error.code, "permission_denied")
                test.eq(calls, 0)
                args.payload = input
                test.eq(delivery.tool(args, "editor").result, "created")
                test.eq(delivery.tool(args, "editor").result, "noop")
                test.eq(calls, 1)
            end)
            approval._read = read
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
                test.eq(first.error.code, "effect_pending")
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
