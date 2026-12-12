-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local content = require("content")
local api = require("api")
local json = require("json")

local CONN = { component_id = "c1", mode = "credential", site_url = "https://example.com", username = "editor", application_password = "secret-pass" }

local POST = {
    id = 42, type = "post", slug = "ai-agents", status = "publish", link = "https://example.com/ai-agents/",
    date = "2026-11-01T10:00:00", modified = "2026-11-20T10:00:00",
    title = { rendered = "AI Agents &#8211; A Guide" },
    excerpt = { rendered = "<p>Short &amp; sweet.</p>" },
    content = { rendered = "<h2>Why</h2><p>Agents read <strong>documents</strong>.</p><script>alert(1)</script><p>Two&nbsp;words.</p>" },
    categories = { 5 }, tags = {},
}

-- fixture runs fn against a fake WordPress. routes maps "METHOD path" (the
-- URL path after the wp/v2 base, query removed) to {status, body, headers}.
local function fixture(routes: any, fn: any)
    local previous_http, previous_transport = api._http, content._transport
    local calls = {}
    api._http = { request = function(method: string, url: string, options: any): (any, any)
        calls[#calls + 1] = { method = method, url = url, options = options, body = options.body and json.decode(options.body) or nil }
        local path = url:gsub("^https://example%.com/wp%-json/wp/v2", ""):gsub("%?.*$", "")
        local route = routes[method .. " " .. path]
        if not route then return { status_code = 404, headers = {}, body = '{"code":"rest_no_route","message":"No route"}' }, nil end
        return { status_code = route.status or 200, headers = route.headers or {}, body = type(route.body) == "string" and route.body or json.encode(route.body) }, nil
    end }
    content._transport = { connect = function() return CONN, nil end, request = api.request_json, next_page = api.next_page }
    local ok, err = pcall(fn, calls)
    api._http, content._transport = previous_http, previous_transport
    if not ok then error(err) end
end

local function define_tests()
    test.describe("wordpress reader", function()
        test.it("lists published posts with paging and shaped rows", function()
            fixture({ ["GET /posts"] = { body = { POST }, headers = { ["X-WP-TotalPages"] = "4" } } }, function(calls)
                local result = content.read({ action = "list_posts", search = "agents", limit = 10 })
                test.is_true(result.success)
                test.eq(result.next_page, "2")
                test.eq(result.data[1].title, "AI Agents \226\128\147 A Guide")
                test.eq(result.data[1].excerpt, "Short & sweet.")
                test.is_nil(result.data[1].content)
                test.contains(calls[1].url, "status=publish")
                test.contains(calls[1].url, "search=agents")
                test.contains(calls[1].url, "per_page=10")
                test.eq(calls[1].options.headers.Authorization:sub(1, 6), "Basic ")
            end)
        end)

        test.it("gets a post as plain text with a word count, or as html", function()
            fixture({ ["GET /posts/42"] = { body = POST } }, function()
                local result = content.read({ action = "get_post", id = 42 })
                test.is_true(result.success)
                test.eq(result.data.content, "Why\nAgents read documents.\nTwo words.")
                test.eq(result.data.word_count, 6)
                local html = content.read({ action = "get_post", id = 42, format = "html" })
                test.contains(html.data.content, "<strong>documents</strong>")
            end)
        end)

        test.it("gets a page by slug and reports a missing slug", function()
            fixture({ ["GET /pages"] = { body = { POST } } }, function(calls)
                test.eq(content.read({ action = "get_page", slug = "ai-agents" }).data.id, 42)
                test.contains(calls[1].url, "slug=ai-agents")
            end)
            fixture({ ["GET /pages"] = { body = {} } }, function()
                local missing = content.read({ action = "get_page", slug = "nope" })
                test.is_false(missing.success)
            end)
        end)

        test.it("lists categories and identifies the connected user", function()
            fixture({
                ["GET /categories"] = { body = { { id = 5, name = "AI", slug = "ai", count = 12 } } },
                ["GET /users/me"] = { body = { id = 3, name = "Editor", roles = { "contributor" } } },
            }, function(calls)
                test.eq(content.read({ action = "list_categories" }).data[1].name, "AI")
                test.eq(content.read({ action = "viewer" }).data.roles[1], "contributor")
                test.contains(calls[2].url, "context=edit")
            end)
        end)

        test.it("rejects bad arguments and writes before any HTTP call", function()
            fixture({}, function(calls)
                test.is_false(content.read({ action = "create_draft" }).success)
                test.is_false(content.read({ action = "get_post" }).success)
                test.is_false(content.read({ action = "get_post", id = "abc" }).success)
                test.is_false(content.read({ action = "list_posts", status = "trash" }).success)
                test.is_false(content.read({ action = "list_posts", limit = 500 }).success)
                test.is_false(content.read({ action = "list_posts", format = "pdf" }).success)
                test.eq(#calls, 0)
            end)
        end)

        test.it("returns WordPress errors as domain errors", function()
            fixture({ ["GET /posts/9"] = { status = 401, body = { code = "rest_not_logged_in", message = "You are not currently logged in." } } }, function()
                local result = content.read({ action = "get_post", id = 9 })
                test.is_false(result.success)
                test.contains(result.error, "application password")
            end)
        end)
    end)

    test.describe("wordpress draft writer", function()
        test.it("creates a draft and forces the draft status", function()
            fixture({ ["POST /posts"] = { status = 201, body = { id = 77, status = "draft", link = "https://example.com/?p=77", title = { rendered = "New" } } } }, function(calls)
                local result = content.write({ action = "create_draft", payload = { title = "New", content = "<p>Body</p>", categories = { 5 } } })
                test.is_true(result.success)
                test.eq(result.data.id, 77)
                test.eq(result.data.edit_link, "https://example.com/wp-admin/post.php?post=77&action=edit")
                test.eq(calls[1].method, "POST")
                test.eq(calls[1].body.status, "draft")
                test.eq(calls[1].body.categories[1], 5)
            end)
        end)

        test.it("marks a refresh draft with its source post", function()
            fixture({ ["POST /posts"] = { status = 201, body = { id = 78, status = "draft" } } }, function(calls)
                test.is_true(content.write({ action = "create_draft", payload = { title = "Guide", content = "<p>x</p>", refreshes_post_id = 42 } }).success)
                test.eq(calls[1].body.title, "[Refresh 42] Guide")
                test.contains(calls[1].body.content, "post 42")
                test.is_nil(calls[1].body.refreshes_post_id)
            end)
        end)

        test.it("refuses status, publish and unknown fields before any HTTP call", function()
            fixture({}, function(calls)
                test.is_false(content.write({ action = "create_draft", payload = { title = "x", content = "y", status = "publish" } }).success)
                test.is_false(content.write({ action = "create_draft", payload = { title = "x", content = "y", date = "2026-01-01" } }).success)
                test.is_false(content.write({ action = "publish", id = 42, payload = {} }).success)
                test.is_false(content.write({ action = "create_draft", payload = { title = "x" } }).success)
                test.is_false(content.write({ action = "create_draft", payload = { title = "x", content = "y", tags = { "ai" } } }).success)
                test.is_false(content.write({ action = "update_draft", payload = { title = "x" } }).success)
                test.is_false(content.write({ action = "update_draft", id = 42, payload = {} }).success)
                test.eq(#calls, 0)
            end)
        end)

        test.it("updates a draft but refuses a published post", function()
            fixture({
                ["GET /posts/77"] = { body = { id = 77, status = "draft" } },
                ["POST /posts/77"] = { body = { id = 77, status = "draft" } },
                ["GET /posts/42"] = { body = { id = 42, status = "publish" } },
            }, function(calls)
                test.is_true(content.write({ action = "update_draft", id = 77, payload = { title = "Better" } }).success)
                test.eq(calls[2].method, "POST")
                test.eq(calls[2].body.status, "draft")
                test.eq(calls[2].body.title, "Better")
                local refused = content.write({ action = "update_draft", id = 42, payload = { title = "Better" } })
                test.is_false(refused.success)
                test.contains(refused.error, "publish")
                test.eq(#calls, 3)
            end)
        end)

        test.it("keeps a pending-review post pending", function()
            fixture({
                ["GET /posts/80"] = { body = { id = 80, status = "pending" } },
                ["POST /posts/80"] = { body = { id = 80, status = "pending" } },
            }, function(calls)
                test.is_true(content.write({ action = "update_draft", id = 80, payload = { content = "<p>v2</p>" } }).success)
                test.eq(calls[2].body.status, "pending")
            end)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
