-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local api = require("api")
-- Fixtures substitute network and capacity together. Registered component tests
-- continue to exercise the platform owner and database.
api._capacity = {invoke = function(_, operation) return operation() end}

local json = require("json")
local source = require("source")
local snapshot = require("snapshot")
local test = require("test")
local time = require("time")
local transport = require("transport")

type HttpReply = {status_code: integer, body: string, headers: {[string]: string}?}
type Handler = (string, string) -> HttpReply

local function post(id: integer, status: string, modified: string)
    return {id = id, status = status, type = "post", modified_gmt = modified, title = {rendered = "Example"},
        content = {rendered = "<p>First version</p>", protected = false}, link = "https://example.com/post"}
end

local function page(rows: unknown, count: integer, pages: integer): HttpReply
    return {status_code = 200, body = json.encode(rows), headers = {["X-WP-Total"] = tostring(count), ["X-WP-TotalPages"] = tostring(pages)}}
end

local function fixture(handler: Handler, run: () -> ())
    local old_http, old_component = api._http, transport._component
    transport._component = {ACCESS = {READ = 1}, get_runtime_context = function()
        return {site_url = "https://example.com", username = "fixture", application_password = "fixture secret"}
    end}
    api._http = {request = function(method: string, url: string): HttpReply
        local path = assert(url:match("/wp%-json/wp/v2([^?]+)"), "Expected a WordPress REST path")
        if path == "/users/me" then return {status_code = 200, body = '{"id":7}'} end
        if method == "OPTIONS" then return {status_code = 200, body = '{"endpoints":[{"args":{"modified_after":{},"modified_before":{}}}]}'} end
        return handler(path, url)
    end}
    local ok, err = pcall(run)
    api._http, transport._component = old_http, old_component
    if not ok then error(err) end
end

local function define_tests()
    test.describe("WordPress source cursors", function()
        test.it("drains timestamp ties over all pages, revisits overlap and emits trash deletes", function()
            local modified = time.now():utc():format("2006-01-02T15:04:05")
            local row, peer = post(20, "publish", modified), post(21, "publish", modified)
            fixture(function(_path: string, url: string): HttpReply
                if url:find("status=trash", 1, true) then return page({post(22, "trash", modified)}, 1, 1) end
                if url:find("page=2", 1, true) then return page({peer}, 2, 2) end
                return page({row}, 2, 2)
            end, function()
                local config = {connection_id = "fixture"}
                local first = source.pull_posts({config = config, limit = 1})
                test.is_true(first.success)
                test.eq(#first.items, 1)
                test.eq(first.items[1].payload.source_version, first.items[1].source_version)
                local next_page = source.pull_posts({config = config, limit = 1, cursor = first.next_cursor})
                test.eq(next_page.items[1].item_key, "https://example.com#post:21")
                local trash = source.pull_posts({config = config, limit = 1, cursor = next_page.next_cursor})
                test.eq(trash.items[1].op, "delete")
                test.is_false(trash.has_more)
                row.content.rendered = "Same second changed"
                local delta = source.pull_posts({config = config, limit = 1, cursor = trash.next_cursor})
                test.eq(delta.items[1].item_key, first.items[1].item_key)
                test.is_true(delta.items[1].source_version ~= first.items[1].source_version)
            end)
        end)

        test.it("reconciles only a full stable key set and refuses to finish a shifted page", function()
            local config = {connection_id = "fixture"}
            local answer = page({post(20, "publish", "2026-01-01T00:00:00")}, 1, 1)
            fixture(function(_path: string, _url: string): HttpReply return answer end, function()
                local initial = source.post_keys({config = config, limit = 1})
                local first = source.post_keys({config = config, limit = 1, cursor = initial.next_cursor})
                test.is_true(first.has_more)
                test.eq(first.keys[1], "https://example.com#post:20")
                answer = page({post(21, "publish", "2026-01-01T00:00:00")}, 1, 1)
                local unstable = source.post_keys({config = config, limit = 1, cursor = first.next_cursor})
                test.is_true(unstable.has_more)
                test.eq(#unstable.keys, 0)
                local pass = source.post_keys({config = config, limit = 1, cursor = unstable.next_cursor})
                local stable = source.post_keys({config = config, limit = 1, cursor = pass.next_cursor})
                test.is_false(stable.has_more)
                test.eq(stable.keys[1], "https://example.com#post:21")
            end)
        end)

        test.it("delays an empty continuing page after filtering a protected custom post", function()
            fixture(function(path: string, url: string): HttpReply
                if path == "/types/wp_block" then
                    return {status_code = 200, body = '{"slug":"wp_block","rest_base":"blocks","rest_namespace":"wp/v2"}'}
                end
                local second_page = url:find("page=2", 1, true) ~= nil
                local row = post(second_page and 21 or 20, "publish", "2026-12-11T00:00:00")
                row.type, row.content.protected = "wp_block", not second_page
                return page({row}, 2, 2)
            end, function()
                local config = {connection_id = "fixture", post_type = "wp_block"}
                local result = snapshot.pull_custom_posts({config = config, limit = 1})
                test.is_true(result.success)
                test.is_true(result.has_more)
                test.eq(#result.items, 0)
                test.eq(result.retry_after_ms, 1000)
                local next_page = snapshot.pull_custom_posts({config = config, limit = 1, cursor = result.next_cursor})
                test.eq(next_page.items[1].payload.source_version, next_page.items[1].source_version)
            end)
        end)

        test.it("honors Retry-After and keeps raw response errors out of delivery", function()
            fixture(function(_path: string, _url: string): HttpReply
                return {status_code = 429, body = "fixture secret", headers = {["Retry-After"] = "9"}}
            end, function()
                local result = source.pull_posts({config = {connection_id = "fixture"}, limit = 1})
                test.is_false(result.success)
                test.eq(result.error.code, "rate_limited")
                test.eq(result.retry_after_ms, 9000)
                test.is_false(result.error.message:find("fixture secret", 1, true) ~= nil)
            end)
        end)

        test.it("does not advance watermark on unexpected trash 400 errors while handling 403 and rest_invalid_param", function()
            local modified = time.now():utc():format("2006-01-02T15:04:05")
            local row = post(30, "publish", modified)
            fixture(function(_path: string, url: string): HttpReply
                if url:find("status=trash", 1, true) then
                    return { status_code = 400, body = '{"code":"rest_malformed_query","message":"Broken query"}' }
                end
                return page({row}, 1, 1)
            end, function()
                local config = {connection_id = "fixture"}
                local first = source.pull_posts({config = config, limit = 1})
                test.is_true(first.success)
                local trash_bad = source.pull_posts({config = config, limit = 1, cursor = first.next_cursor})
                test.is_false(trash_bad.success, "unexpected 400 during trash scan must fail instead of advancing watermark")
            end)

            fixture(function(_path: string, url: string): HttpReply
                if url:find("status=trash", 1, true) then
                    return { status_code = 400, body = '{"code":"rest_invalid_param","message":"Invalid status"}' }
                end
                return page({row}, 1, 1)
            end, function()
                local config = {connection_id = "fixture"}
                local first = source.pull_posts({config = config, limit = 1})
                local trash_ok = source.pull_posts({config = config, limit = 1, cursor = first.next_cursor})
                test.is_true(trash_ok.success)
                test.is_false(trash_ok.has_more)
            end)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return {run = function(options) return run_cases(options) end}
