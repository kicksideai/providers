-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local api = require("api")
-- Fixtures substitute network and capacity together. Registered component tests
-- continue to exercise the platform owner and database.
api._capacity = {invoke = function(_, operation) return operation() end}

local base64 = require("base64")

local CONN = { component_id = "c1", mode = "credential", site_url = "https://example.com", username = "editor", application_password = "abcd efgh ijkl" }

local function define_tests()
    test.describe("wordpress api client", function()
        test.it("normalizes the site URL and strips a pasted REST path", function()
            test.eq(api.normalize_site_url("https://Example.COM/"), "https://example.com")
            test.eq(api.normalize_site_url("  https://example.com/blog/wp-json/wp/v2/ "), "https://example.com/blog")
            test.eq(api.normalize_site_url("https://example.com/wp-json"), "https://example.com")
        end)

        test.it("has no production loopback override", function()
            for _, url in ipairs({"http://localhost:8881", "http://127.0.0.1:8881"}) do
                test.is_nil((api.normalize_site_url(url)))
            end
            test.eq(api.normalize_site_url("https://127.0.0.1:8881"), "https://127.0.0.1:8881")
        end)

        test.it("bounds HTTP requests and omits upstream error headers and body", function()
            local previous = api._http
            local calls = 0
            api._http = {request = function(_, _, options)
                calls = calls + 1
                test.eq(options.timeout, "10000ms")
                test.eq(options.max_response_body, 4194304)
                return {status_code = 302, headers = {Location = "http://example.com/"}, body = CONN.application_password}
            end}
            local found = api.get(CONN, "/users/me")
            api._http = previous
            test.eq(calls, 1)
            test.eq(found.status_code, 302)
            test.is_false(found.success)
            test.is_nil(found.headers)
            test.is_false(found.error:find(CONN.application_password, 1, true) ~= nil)
        end)

        test.it("preserves transport causes and redacts Basic credentials", function()
            local previous = api._http
            api._http = {request = function(_, _, options)
                return nil, errors.new({kind = errors.TIMEOUT, retryable = true,
                    message = "handshake stalled with " .. options.headers.Authorization,
                    details = {code = "fixture_timeout", password = CONN.application_password}})
            end}
            local result, err = api.get(CONN, "/posts")
            api._http = previous
            test.is_nil(result)
            test.eq(err:kind(), errors.TIMEOUT)
            test.is_true(err:retryable())
            test.contains(tostring(err), "handshake stalled with Basic [redacted]")
            test.eq(err:details().code, "fixture_timeout")
            test.eq(err:details().password, "[redacted]")
        end)

        test.it("honors an expired round deadline before any outbound request", function()
            local previous = api._http
            api._http = {request = function() error("Expired deadline dispatched") end}
            local _, err = api.request_json(CONN, "GET", "/posts", nil, nil, "2000-01-01T00:00:00Z")
            api._http = previous
            test.contains(tostring(err), "deadline elapsed")
        end)

        test.it("refuses plain http, credentials in the URL and blanks", function()
            local _, err = api.normalize_site_url("http://example.com")
            test.contains(tostring(err), "HTTPS")
            test.is_nil((api.normalize_site_url("https://user:pw@example.com")))
            test.is_nil((api.normalize_site_url("https://example.com/?a=1")))
            test.is_nil((api.normalize_site_url("")))
            test.is_nil((api.normalize_site_url(nil)))
            test.is_nil((api.normalize_site_url("ftp://example.com")))
        end)

        test.it("rejects ambiguous hosts and traversal without echoing the input", function()
            for _, url in ipairs({
                "https://example.com:/blog", "https://example.com/blog/../secret",
                "https://example.com/blog/%2e%2e/secret",
                "https://example..com/", "sensitive-input",
            }) do
                local site, err = api.normalize_site_url(url)
                test.is_nil(site)
                test.is_false(tostring(err):find(url, 1, true) ~= nil)
            end
        end)

        test.it("sends HTTP Basic auth from the username and application password", function()
            local headers = api.headers(CONN)
            test.eq(headers.Authorization, "Basic " .. base64.encode("editor:abcd efgh ijkl"))
            test.eq(headers.Accept, "application/json")
            -- Site firewalls (e.g. on spiralscout.com) block Go's default User-Agent; keep ours explicit.
            test.eq(headers["User-Agent"], "kickside-wordpress-provider")
            local _, err = api.headers({ component_id = "c1", mode = "credential", site_url = "https://example.com", username = "", application_password = "x" })
            test.not_nil(err)
        end)

        test.it("builds sorted, encoded query strings on the wp/v2 base", function()
            test.eq(api.build_url(CONN, "/posts", { search = "ai agents", page = 2 }), "https://example.com/wp-json/wp/v2/posts?page=2&search=ai%20agents")
            test.eq(api.build_url(CONN, "/posts", nil), "https://example.com/wp-json/wp/v2/posts")
        end)

        test.it("rejects credential material in an encoded query before dispatch", function()
            local previous = api._http
            local calls = 0
            api._http = {request = function() calls = calls + 1 end}
            local password_response, password_err = api.get(CONN, "/posts", {search = CONN.application_password})
            local encoded = base64.encode(CONN.username .. ":" .. CONN.application_password)
            local encoded_response, encoded_err = api.get(CONN, "/posts", {search = encoded})
            api._http = previous
            test.is_nil(password_response)
            test.is_nil(encoded_response)
            test.contains(tostring(password_err), "URL contains credential material")
            test.contains(tostring(encoded_err), "URL contains credential material")
            test.eq(calls, 0)
            test.is_nil(api.link(CONN, CONN.site_url .. "/abcd+efgh+ijkl.png"))
            test.is_nil(api.link(CONN, CONN.site_url .. "/abcd%20efgh%20ijkl.png"))
        end)

        test.it("maps WordPress errors and firewall answers", function()
            local message, code, kind = api.extract_error({ status_code = 401, body = '{"code":"invalid_username","message":"Unknown username."}' })
            test.eq(code, 401)
            test.eq(kind, "unauthorized")
            test.contains(message, "application password")
            test.is_false(message:find("invalid_username", 1, true) ~= nil)
            message, _, kind = api.extract_error({ status_code = 403, body = "<html>blocked</html>" })
            test.eq(kind, "forbidden")
            test.contains(message, "firewall")
            message, _, kind = api.extract_error({ status_code = 403, body = '{"code":"rest_cannot_create","message":"Sorry, you are not allowed to create posts as this user."}' })
            test.is_false(message:find("rest_cannot_create", 1, true) ~= nil)
            _, _, kind = api.extract_error({ status_code = 503, body = "" })
            test.eq(kind, "server_error")
        end)

        test.it("reports a non-JSON success body as a failed result", function()
            local previous = api._http
            api._http = { request = function() return { status_code = 200, headers = {}, body = "<html>challenge</html>" }, nil end }
            local result = api.get(CONN, "/posts", nil)
            api._http = previous
            test.is_false(result.success)
            test.eq(result.error_kind, "invalid_response")
            test.contains(result.error, "firewall")
        end)

        test.it("pages with X-WP-TotalPages", function()
            test.eq(api.next_page({ ["X-WP-TotalPages"] = "3" }, 1), "2")
            test.is_nil(api.next_page({ ["x-wp-totalpages"] = "3" }, 3))
            test.is_nil(api.next_page({}, 1))
        end)

        test.it("carries Retry-After on a rate-limited answer", function()
            local previous = api._http
            api._http = { request = function() return { status_code = 429, headers = { ["Retry-After"] = "7" }, body = "" }, nil end }
            local result = api.get(CONN, "/posts", nil)
            api._http = previous
            test.eq(result.error_kind, "rate_limited")
            test.eq(result.retry_after_ms, 7000)
        end)

        test.it("normalizes mixed-case and whitespace-padded Content-Type on download", function()
            local previous = api._http
            api._http = { request = function()
                return { status_code = 200, headers = { ["Content-Type"] = "  Image/JPEG ; charset=binary" }, body = "JPGDATA" }, nil
            end }
            local dl, err = api.download("https://cdn.example.com/photo.jpg", 1024, nil)
            api._http = previous
            test.is_nil(err)
            test.not_nil(dl)
            test.eq(dl.content_type, "image/jpeg")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
