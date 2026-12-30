-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local connection = require("connection")
local api = require("api")
-- Fixtures substitute network and capacity together. Registered component tests
-- continue to exercise the platform owner and database.
api._capacity = {invoke = function(_, operation) return operation() end}

local json = require("json")

local CONN = {component_id = "c1", mode = "credential", site_url = "https://example.com/subsite", username = "editor",
    application_password = "fixture secret"}

type Reply = {status: integer?, body: unknown, headers: {[string]: string}?}

local function fixture(responses: {[string]: Reply}, fn: () -> ())
    local old_base, old_transport, old_http = connection._base, connection._transport, api._http
    connection._base = {component_id = function() return "c1" end}
    connection._transport = {connect = function() return CONN end, request = api.request_json, next_page = api.next_page}
    api._http = {request = function(_method: string, url: string, options: {headers: {[string]: string}})
        test.eq(options.headers.Authorization, "Basic ZWRpdG9yOmZpeHR1cmUgc2VjcmV0")
        local path = url:match("/wp%-json/wp/v2([^?]+)") or url:match("/wp%-json/")
        if (path == "/types" or path == "/taxonomies") and url:find("_fields=", 1, true) then
            return {status_code = 200, body = "{}"}
        end
        local row = path and responses[path]
        if not row then return {status_code = 404, body = "{}"} end
        return {status_code = row.status or 200, body = json.encode(row.body), headers = row.headers or {}}
    end}
    local ok, err = pcall(fn)
    connection._base, connection._transport, api._http = old_base, old_transport, old_http
    if not ok then error(err) end
end

local VIEWER = {body = {id = 3, name = "Editor", email = "private@example.test", roles = {"editor"},
    capabilities = {edit_posts = true, publish_posts = true, edit_pages = false}, password = "fixture secret"}}

local function define_tests()
    test.describe("wordpress connection methods", function()
        test.it("authenticates and returns projected roles and capabilities", function()
            fixture({["/users/me"] = VIEWER}, function()
                local status = assert(connection.test_connection({}), "Expected a connection status")
                test.is_true(status.success)
                test.eq(status.account.roles[1], "editor")
                test.is_true(status.account.capabilities.publish_posts)
                test.is_true(status.account.traits.publisher)
                test.is_nil(rawget(status.account, "email"))
                test.is_nil(rawget(status.account, "password"))
            end)
            fixture({["/users/me"] = {status = 401, body = {message = "fixture secret"}}}, function()
                local status, err = connection.test_connection({})
                test.is_nil(status)
                test.is_true(errors.is(err, errors.PERMISSION_DENIED))
                test.is_false(tostring(err):find(CONN.application_password, 1, true) ~= nil)
            end)
        end)

        for _, case in ipairs({
            {code = "rest_not_logged_in", message = "WordPress did not accept the application password for editor on "
                .. "https://example.com/subsite; create one under Users > editor > Application Passwords on this site and paste it here."},
            {code = "invalid_username", message = "WordPress rejected the application password"},
            {code = "incorrect_password", message = "WordPress rejected the application password"},
            {code = "application_passwords_disabled", message = "WordPress rejected the application password"},
        }) do
            test.it("handles a WordPress 401 with code " .. case.code, function()
                fixture({["/users/me"] = {status = 401, body = {
                    code = case.code, message = "Localized error with fixture secret", data = {status = 401},
                }}}, function()
                    local status, err = connection.test_connection({})
                    local failure = assert(err, "Expected a connection error")
                    test.is_nil(status)
                    test.is_true(errors.is(failure, errors.PERMISSION_DENIED))
                    test.eq(failure:message(), case.message)
                    test.eq(failure:details().provider_code, case.code)
                end)
            end)
        end

        test.it("ignores authentication codes in the message or in a non-string code field", function()
            fixture({["/users/me"] = {status = 401, body = {
                code = {"rest_not_logged_in"}, message = "rest_not_logged_in",
            }}}, function()
                local status, err = connection.test_connection({})
                local failure = assert(err, "Expected a connection error")
                test.is_nil(status)
                test.eq(failure:message(), "WordPress rejected the application password")
                test.is_nil(failure:details().provider_code)
            end)
        end)

        test.it("keeps account throttling and outages distinct from permission denial", function()
            for _, case in ipairs({{429, errors.RATE_LIMITED}, {503, errors.UNAVAILABLE}}) do
                fixture({["/users/me"] = {status = case[1], body = {}}}, function()
                    local value, err = connection.test_connection({})
                    test.is_nil(value)
                    test.is_true(errors.is(err, case[2]), tostring(err))
                end)
            end
        end)

        test.it("omits reflected route credentials from the discovery envelope", function()
            fixture({
                ["/users/me"] = VIEWER,
                ["/types"] = {body = {}},
                ["/taxonomies"] = {body = {
                    safe = {name = "Safe", rest_base = "fixturesecret"},
                    tag = {name = "Tags", rest_base = "tags"},
                }},
            }, function()
                local result = assert(connection.discover_resources({parent_id = CONN.site_url .. "#site"}),
                    "Expected site discovery results")
                test.is_nil(rawget(result, "account"))
                local resource = assert(assert(result.resources)[1], "Expected a site resource")
                local account = assert(assert(resource.metadata).account, "Expected account metadata")
                test.eq(account.roles[1], "editor")
                local encoded = json.encode(result)
                test.is_false(encoded:find("fixturesecret", 1, true) ~= nil)
            end)
        end)

        test.it("lists the site resources when the site restricts its REST index", function()
            for _, status in ipairs({401, 403}) do
                fixture({
                    ["/wp-json/"] = {status = status, body = {code = "rest_forbidden"}},
                    ["/users/me"] = VIEWER,
                    ["/types"] = {body = {}},
                    ["/taxonomies"] = {body = {}},
                }, function()
                    local site, err = connection.discover_resources({parent_id = CONN.site_url .. "#site"})
                    test.is_nil(err)
                    test.eq(assert(site, "Expected site discovery results").resources[1].id, CONN.site_url .. "#authors")
                end)
            end
        end)

        test.it("discovers site-qualified resources and keeps author responses private", function()
            fixture({
                ["/users/me"] = VIEWER,
                ["/types"] = {body = {post = {name = "Posts", rest_base = "posts"}, page = {name = "Pages", rest_base = "pages"}}},
                ["/taxonomies"] = {body = {category = {name = "Categories", rest_base = "categories"}}},
                ["/taxonomies/category"] = {body = {rest_base = "categories"}},
                ["/categories"] = {body = {{id = 2, name = "Books"}}, headers = {["X-WP-TotalPages"] = "2"}},
                ["/users"] = {body = {{id = 3, name = "Editor", email = "private@example.test"}}},
            }, function()
                local root = connection.discover_resources({})
                test.eq(root.resources[1].id, CONN.site_url .. "#site")
                test.eq(root.resources[1].metadata.account.roles[1], "editor")
                local site = connection.discover_resources({parent_id = root.resources[1].id})
                test.eq(#site.resources, 4)
                local terms = connection.discover_resources({parent_id = CONN.site_url .. "#taxonomy:category:categories"})
                test.eq(terms.resources[1].name, "Books")
                test.eq(terms.next_cursor, "2")
                local authors = assert(connection.discover_resources({parent_id = CONN.site_url .. "#authors"}),
                    "Expected author discovery results")
                local author = assert(assert(authors.resources)[1], "Expected an author resource")
                test.is_nil(rawget(author, "email"))
            end)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return {run = function(options) return run_cases(options) end}
