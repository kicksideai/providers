local test = require("test")
local api = require("api")
local data_error = require("data_error")

-- respond runs one viewer request against a scripted response, with the
-- client clock fixed at now when given.
local function respond(response: any, now: integer?): any
    local old_http, old_now = api._http, api._now
    api._http = { request = function(): (any, any) return response, nil end }
    if now then api._now = function(): integer return now :: integer end end
    local ok, result = pcall(api.viewer, { mode = "credential", token = "pat" })
    api._http, api._now = old_http, old_now
    if not ok then error(result) end
    return result
end

local function define_tests()
    test.describe("github api", function()
        test.it("keeps upstream diagnostics and redacts echoed credentials", function()
            local secret = "fixture/key"
            local conn = {mode = "credential", token = secret}
            local original = api._http
            api._http = {request = function(): (any, any)
                return {status_code = 422, body = string.format([=[{"message":"Validation failed: title is too long fixture/key","echo":"%s","errors":[{"field":"title"}]}]=], secret),
                    headers = {["X-Request-Id"] = "report-42", ["X-Echo"] = secret}}, nil
            end}
            local result, request_err = api.viewer(conn)
            api._http = {request = function(_, url): (any, any)
                return nil, errors.new({kind = errors.TIMEOUT, retryable = true, details = {credential = secret, phase = "dial"},
                    message = "connection timed out at " .. url .. "?key=fixture%2Fkey; credential=" .. secret})
            end}
            local missing, failure = api.viewer(conn)
            api._http = original
            test.is_nil(request_err)
            test.is_false(result.success)
            test.eq(result.status_code, 422)
            test.contains(result.error, "Validation failed: title is too long")
            test.is_nil((result.error:find(secret, 1, true)))
            test.eq(result.data.errors[1].field, "title")
            test.eq(result.data.echo, "[redacted]")
            test.eq(result.headers["X-Request-Id"], "report-42")
            test.eq(result.headers["X-Echo"], "[redacted]")
            test.is_nil(missing)
            test.is_true(errors.is(failure, errors.TIMEOUT))
            test.is_true(failure:retryable())
            test.contains(tostring(failure), "connection timed out at https://")
            test.contains(tostring(failure), "?key=[redacted]")
            test.is_nil((tostring(failure):find(secret, 1, true)))
            test.eq(failure:details().phase, "dial")
            test.eq(failure:details().credential, "[redacted]")
        end)

        test.it("encodes path segments and query parameters", function()
            test.eq(api.encode_segment("a b/c"), "a%20b%2Fc")
            test.eq(api.encode_path("dir/a b.lua"), "dir/a%20b.lua")
            local url = api.build_url("/repos/o/r/issues", { since = "2026-01-01T00:00:00Z", state = "all" })
            test.contains(url, "since=2026-01-01T00%3A00%3A00Z")
            test.contains(url, "state=all")
        end)

        test.it("declares GitHub REST headers", function()
            local h = api.headers("tok")
            test.eq(h.Authorization, "Bearer tok")
            test.eq(h.Accept, "application/vnd.github+json")
            test.eq(h["X-GitHub-Api-Version"], "2022-11-28")
        end)

        test.it("builds authorization for credential and OAuth connections", function()
            local auth, err = api.authorization({ mode = "credential", token = "pat" })
            test.is_nil(err)
            test.eq(auth, "Bearer pat")

            auth, err = api.authorization({ mode = "credential", header = "token app-installation" })
            test.is_nil(err)
            test.eq(auth, "token app-installation")

            auth, err = api.authorization({
                mode = "oauth",
                oauth_conn = {
                    get_access_token = function(_self: any): any
                        return { success = true, access_token = "oauth-token" }, nil
                    end,
                },
            })
            test.is_nil(err)
            test.eq(auth, "Bearer oauth-token")
        end)

        test.it("surfaces OAuth token failures loudly", function()
            local auth, err = api.authorization({
                mode = "oauth",
                oauth_conn = {
                    get_access_token = function(_self: any): any
                        return { success = false, error = "denied" }, nil
                    end,
                    get_info = function(_self: any): any
                        return { connection_state = "connected" }, nil
                    end,
                },
            })
            test.is_nil(auth)
            test.is_true(errors.is(err, errors.UNAVAILABLE))
            test.eq(err:message(), "denied")

            auth, err = api.authorization({
                mode = "oauth",
                oauth_conn = {
                    get_access_token = function(_self: any): any
                        return { success = true, access_token = "tok", is_expired = true }, nil
                    end,
                },
            })
            test.is_nil(auth)
            test.is_true(errors.is(err, errors.PERMISSION_DENIED))
            test.ok(tostring(err):find("expired") ~= nil)
        end)

        test.it("asks for a reconnect when the OAuth connection needs one", function()
            local function oauth(state: string): any
                return {
                    get_access_token = function(_self: any): any
                        return { success = false, is_expired = true, error = "Token expired and refresh failed: invalid_grant" }, nil
                    end,
                    get_info = function(_self: any): any
                        return { connection_state = state }, nil
                    end,
                }
            end
            local auth, err = api.authorization({ mode = "oauth", oauth_conn = oauth("needs_reauth") })
            test.is_nil(auth)
            test.is_true(errors.is(err, errors.PERMISSION_DENIED))
            test.contains(err:message(), "reconnect the GitHub account")

            auth, err = api.authorization({ mode = "oauth", oauth_conn = oauth("connected") })
            test.is_nil(auth)
            test.is_true(errors.is(err, errors.UNAVAILABLE))
            test.eq(err:message(), "Token expired and refresh failed: invalid_grant")
        end)

        test.it("reads the next page from the Link header", function()
            test.is_true(api.has_next_page({
                Link = '<https://api.github.com/user/repos?page=3>; rel="next", <https://api.github.com/user/repos?page=9>; rel="last"',
            }))
            test.is_true(api.has_next_page({
                link = '<https://api.github.com/user/repos?page=2>; rel="next"',
            }))
            test.is_true(api.has_next_page({
                Link = { '<https://api.github.com/user/repos?page=2>; rel="next"' },
            }))
            test.is_true(api.has_next_page({
                Link = '<https://api.github.com/user/repos?page=1>; rel="prev", <https://api.github.com/user/repos?page=1>; rel="first"',
            }) == false)
            test.is_true(api.has_next_page({}) == false)
            test.is_true(api.has_next_page(nil) == false)
        end)

        test.it("lists the repositories the connection can access with response headers", function()
            local old_http = api._http
            local seen: any = {}
            api._http = {
                request = function(method: string, url: string, opts: any): (any, any)
                    seen.method, seen.url, seen.opts = method, url, opts
                    return {
                        status_code = 200,
                        body = '[{"full_name":"octo/one"}]',
                        headers = { Link = '<https://api.github.com/user/repos?page=2>; rel="next"' },
                    }, nil
                end,
            }
            local result = api.list_repositories({ mode = "credential", token = "pat" }, { per_page = 50, page = 1 })
            api._http = old_http

            test.is_true(result.success)
            test.eq(result.data[1].full_name, "octo/one")
            test.is_true(api.has_next_page(result.headers))
            test.eq(seen.method, "GET")
            test.contains(seen.url, "https://api.github.com/user/repos?")
            test.contains(seen.url, "per_page=50")
            test.contains(seen.url, "page=1")
            test.contains(seen.url, "affiliation=owner%2Ccollaborator%2Corganization_member")
            test.contains(seen.url, "sort=full_name")
            test.eq(seen.opts.headers.Authorization, "Bearer pat")
        end)

        test.it("extracts GitHub API error messages", function()
            local msg, code, kind = api.extract_error({ status_code = 422, body = "{\"message\":\"Validation Failed\"}" })
            test.eq(msg, "Validation Failed")
            test.eq(code, 422)
            test.eq(kind, "request_failed")

            msg, code, kind = api.extract_error({ status_code = 403, body = "{}" })
            test.ok(msg:find("forbidden") ~= nil)
            test.is_nil((msg:find("rate limit")))
            test.eq(code, 403)
            test.eq(kind, "forbidden")
        end)

        test.it("returns status and headers on a failed request", function()
            local result = respond({
                status_code = 404,
                body = '{"message":"Not Found"}',
                headers = { ["X-Ratelimit-Remaining"] = "4999", ["X-Github-Request-Id"] = "abc" },
            })
            test.is_false(result.success)
            test.eq(result.status_code, 404)
            test.eq(result.error_kind, "not_found")
            test.eq(result.headers["X-Github-Request-Id"], "abc")
            test.eq(result.headers["X-Ratelimit-Remaining"], "4999")
            test.eq(result.data.message, "Not Found")
            test.is_nil(result.retry_after_ms)
        end)

        test.it("reports a 403 permission error as forbidden", function()
            local result = respond({
                status_code = 403,
                body = '{"message":"Resource not accessible by personal access token"}',
                headers = { ["X-Ratelimit-Remaining"] = "4998", ["X-Ratelimit-Reset"] = "1900000000" },
            })
            test.is_false(result.success)
            test.eq(result.status_code, 403)
            test.eq(result.error_kind, "forbidden")
            test.contains(result.error, "Resource not accessible by personal access token")
            test.is_nil(result.retry_after_ms)
            test.eq(result.headers["X-Ratelimit-Remaining"], "4998")
        end)

        test.it("reports an exhausted primary rate limit as rate_limited until the reset", function()
            local result = respond({
                status_code = 403,
                body = '{"message":"API rate limit exceeded for user ID 1."}',
                headers = {
                    ["X-Ratelimit-Remaining"] = "0",
                    ["X-Ratelimit-Reset"] = "1700000090",
                    ["X-Ratelimit-Resource"] = "core",
                },
            }, 1700000000)
            test.eq(result.status_code, 403)
            test.eq(result.error_kind, "rate_limited")
            test.eq(result.retry_after_ms, 90000)
            test.contains(result.error, "API rate limit exceeded")
            test.eq(result.headers["X-Ratelimit-Resource"], "core")
        end)

        test.it("clamps a primary rate limit reset in the past to zero", function()
            local result = respond({
                status_code = 429,
                body = "",
                headers = { ["x-ratelimit-remaining"] = "0", ["x-ratelimit-reset"] = "1699999990" },
            }, 1700000000)
            test.eq(result.error_kind, "rate_limited")
            test.eq(result.retry_after_ms, 0)
        end)

        test.it("reports a secondary rate limit with retry-after as rate_limited", function()
            local result = respond({
                status_code = 403,
                body = '{"message":"You have exceeded a secondary rate limit. Please wait a few minutes before you try again."}',
                headers = { ["Retry-After"] = "60", ["X-Ratelimit-Remaining"] = "4000" },
            }, 1700000000)
            test.eq(result.error_kind, "rate_limited")
            test.eq(result.retry_after_ms, 60000)
            test.contains(result.error, "secondary rate limit")
        end)

        test.it("waits the documented minute on a secondary rate limit named only by the body", function()
            local result = respond({
                status_code = 403,
                body = '{"message":"You have exceeded a secondary rate limit. Please wait a few minutes before you try again."}',
                headers = {},
            })
            test.eq(result.error_kind, "rate_limited")
            test.eq(result.retry_after_ms, 60000)

            local failure = data_error.from_result(result, "list GitHub issues")
            test.eq(failure.error.code, "rate_limited")
            test.eq(failure.retry_after_ms, 60000)
        end)

        test.it("waits the documented minute on a 429 with no wait header", function()
            local result = respond({ status_code = 429, body = "", headers = { ["X-Ratelimit-Remaining"] = "12" } })
            test.eq(result.error_kind, "rate_limited")
            test.eq(result.retry_after_ms, 60000)
        end)

        test.it("reports a 429 as rate_limited", function()
            local result = respond({ status_code = 429, body = "", headers = { ["retry-after"] = "5" } })
            test.eq(result.error_kind, "rate_limited")
            test.eq(result.retry_after_ms, 5000)
        end)

        test.it("fails a request that cannot be sent or authorized with a typed error", function()
            local old_http = api._http
            api._http = { request = function(): (any, any)
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "dial tcp: refused" })
            end }
            local result, err = api.request({ mode = "credential", token = "pat" }, "GET", "/user")
            api._http = old_http
            test.is_nil(result)
            test.is_true(errors.is(err, errors.UNAVAILABLE))
            test.contains(tostring(err), "dial tcp: refused")

            result, err = api.request({ mode = "credential" }, "GET", "/user")
            test.is_nil(result)
            test.is_true(errors.is(err, errors.INVALID))
        end)

        test.it("maps a rate-limited 403 onto a retriable rate_limited data error", function()
            local failure = data_error.from_result({
                success = false,
                error = "rate limited",
                status_code = 403,
                error_kind = "rate_limited",
                retry_after_ms = 60000,
            }, "list GitHub issues")
            test.eq(failure.error.code, "rate_limited")
            test.is_true(failure.error.retriable)
            test.eq(failure.retry_after_ms, 60000)

            failure = data_error.from_result({
                success = false, error = "forbidden", status_code = 403, error_kind = "forbidden",
            }, "list GitHub issues")
            test.eq(failure.error.code, "permission_denied")
        end)

        test.it("enforces timeout, max_response_body, and omits Content-Type on GET", function()
            local old_http = api._http
            local seen_get: any = nil
            local seen_post: any = nil
            api._http = {
                request = function(method: string, _url: string, opts: any): (any, any)
                    if method == "GET" then seen_get = opts else seen_post = opts end
                    return { status_code = 200, body = '{"ok":true}', headers = {} }, nil
                end,
            }
            local r1, e1 = api.request({ mode = "credential", token = "pat" }, "GET", "/user")
            local r2, e2 = api.request({ mode = "credential", token = "pat" }, "POST", "/repos/o/r/issues", { title = "hi" })
            api._http = old_http
            test.is_nil(e1)
            test.is_true(r1.success)
            test.eq(seen_get.timeout, "30s")
            test.eq(seen_get.max_response_body, api.MAX_RESPONSE_BYTES)
            test.is_nil(seen_get.headers["Content-Type"])
            test.is_nil(e2)
            test.is_true(r2.success)
            test.eq(seen_post.headers["Content-Type"], "application/json")
            test.eq(seen_post.timeout, "30s")
            test.eq(seen_post.max_response_body, api.MAX_RESPONSE_BYTES)

            local r3, e3 = api.request({ mode = "credential", token = "pat", deadline = "2000-01-01T00:00:00Z" }, "GET", "/user")
            test.is_nil(r3)
            test.is_true(errors.is(e3, errors.TIMEOUT))
        end)

        test.it("suppresses raw 5xx/non-JSON bodies, redacts sensitive 2xx headers, fails closed on non-JSON 2xx, and blocks 3xx", function()
            local secret = "ghp_super_secret_token_999"
            local old_http = api._http
            api._http = {
                request = function(): (any, any)
                    return {
                        status_code = 502,
                        body = "<html><body>Internal Proxy Error secret=" .. secret .. "</body></html>",
                        headers = { ["Set-Cookie"] = "sid=abc", ["X-Echo"] = secret },
                    }, nil
                end,
            }
            local r502 = api.viewer({ mode = "credential", token = secret })
            test.is_false(r502.success)
            test.eq(r502.status_code, 502)
            test.eq(r502.error_kind, "server_error")
            test.is_nil((r502.error:find("Internal Proxy Error", 1, true)))
            test.is_nil((r502.error:find(secret, 1, true)))
            test.is_nil(r502.data)
            test.eq(r502.headers["Set-Cookie"], "[redacted]")
            test.eq(r502.headers["X-Echo"], "[redacted]")

            api._http = {
                request = function(): (any, any)
                    return {
                        status_code = 200,
                        url = "https://api.github.com:443/user",
                        body = '{"login":"octo"}',
                        headers = {
                            ["Set-Cookie"] = "session=xyz",
                            ["Authorization"] = "Bearer " .. secret,
                            ["X-Custom-Token"] = "tok123",
                            ["X-Echo"] = secret,
                            ["X-Request-Id"] = "req-1",
                        },
                    }, nil
                end,
            }
            local r200 = api.viewer({ mode = "credential", token = secret })
            test.is_true(r200.success)
            test.eq(r200.headers["Set-Cookie"], "[redacted]")
            test.eq(r200.headers["Authorization"], "[redacted]")
            test.eq(r200.headers["X-Custom-Token"], "[redacted]")
            test.eq(r200.headers["X-Echo"], "[redacted]")
            test.eq(r200.headers["X-Request-Id"], "req-1")

            api._http = {
                request = function(): (any, any)
                    return { status_code = 200, body = "<html>not json</html>", headers = {} }, nil
                end,
            }
            local rbad = api.viewer({ mode = "credential", token = secret })
            test.is_false(rbad.success)
            test.eq(rbad.error_kind, "invalid_response")
            test.is_nil(rbad.data)

            api._http = {
                request = function(): (any, any)
                    return { status_code = 302, body = "", headers = { Location = "https://evil.example/steal" } }, nil
                end,
            }
            local r302 = api.viewer({ mode = "credential", token = secret })
            test.is_false(r302.success)
            test.eq(r302.status_code, 302)
            test.contains(r302.error, "redirects are not permitted")

            -- Post-response cross-origin followed redirect (HTTP 200 with foreign response.url) is rejected.
            api._http = {
                request = function(): (any, any)
                    return { status_code = 200, url = "https://evil.example/user", body = '{"login":"spoof"}', headers = {} }, nil
                end,
            }
            local r_cross = api.viewer({ mode = "credential", token = secret })
            test.is_false(r_cross.success)
            test.contains(r_cross.error, "different origin")

            api._http = {
                request = function(): (any, any)
                    return { status_code = 200, url = "http://api.github.com/user", body = '{"login":"downgrade"}', headers = {} }, nil
                end,
            }
            local r_down = api.viewer({ mode = "credential", token = secret })
            api._http = old_http
            test.is_false(r_down.success)
            test.contains(r_down.error, "different origin")

            -- Encodes query keys as well as values.
            test.contains(api.build_url("/repos/o/r/issues", { ["a&b"] = "c=d" }), "a%26b=c%3Dd")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
