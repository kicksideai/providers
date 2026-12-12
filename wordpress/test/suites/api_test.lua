-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local api = require("api")
local base64 = require("base64")

local CONN = { component_id = "c1", mode = "credential", site_url = "https://example.com", username = "editor", application_password = "abcd efgh ijkl" }

local function define_tests()
    test.describe("wordpress api client", function()
        test.it("normalizes the site URL and strips a pasted REST path", function()
            test.eq(api.normalize_site_url("https://Example.COM/"), "https://example.com")
            test.eq(api.normalize_site_url("  https://example.com/blog/wp-json/wp/v2/ "), "https://example.com/blog")
            test.eq(api.normalize_site_url("https://example.com/wp-json"), "https://example.com")
        end)

        test.it("allows plain http to a loopback host only when the operator turns it on", function()
            api.allow_loopback_http = false
            local _, refused = api.normalize_site_url("http://localhost:8881")
            test.contains(tostring(refused), "https")
            test.is_nil((api.normalize_site_url("http://127.0.0.1:8881")))
            api.allow_loopback_http = true
            test.eq(api.normalize_site_url("http://localhost:8881"), "http://localhost:8881")
            local _, remote = api.normalize_site_url("http://example.com")
            test.contains(tostring(remote), "https")
            api.allow_loopback_http = nil
        end)

        test.it("refuses plain http, credentials in the URL and blanks", function()
            local _, err = api.normalize_site_url("http://example.com")
            test.contains(tostring(err), "https")
            test.is_nil((api.normalize_site_url("https://user:pw@example.com")))
            test.is_nil((api.normalize_site_url("https://example.com/?a=1")))
            test.is_nil((api.normalize_site_url("")))
            test.is_nil((api.normalize_site_url(nil)))
            test.is_nil((api.normalize_site_url("ftp://example.com")))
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

        test.it("maps WordPress errors and firewall answers", function()
            local message, code, kind = api.extract_error({ status_code = 401, body = '{"code":"invalid_username","message":"Unknown username."}' })
            test.eq(code, 401)
            test.eq(kind, "unauthorized")
            test.contains(message, "application password")
            test.contains(message, "invalid_username")
            message, _, kind = api.extract_error({ status_code = 403, body = "<html>blocked</html>" })
            test.eq(kind, "forbidden")
            test.contains(message, "firewall")
            message, _, kind = api.extract_error({ status_code = 403, body = '{"code":"rest_cannot_create","message":"Sorry, you are not allowed to create posts as this user."}' })
            test.contains(message, "rest_cannot_create")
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
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
