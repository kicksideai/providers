local test = require("test")
local api = require("api")
local connection_impl = require("connection_impl")
local fixture = require("fixture")

local function define_tests()
    test.describe("Fireflies API client", function()
        test.it("keeps upstream diagnostics and redacts echoed credentials", function()
            local secret = "fixture/key"
            local conn = {api_key = secret}
            local original = api._http
            api._http = {request = function(): (any, any)
                return {status_code = 200, body = string.format([=[{"errors":[{"message":"Transcript unavailable fixture/key","extensions":{"code":"NOT_FOUND"}}],"echo":"%s"}]=], secret),
                    headers = {["X-Request-Id"] = "report-42", ["X-Echo"] = secret}}, nil
            end}
            local result, request_err = api.get_user(conn)
            api._http = {request = function(_, url): (any, any)
                return nil, errors.new({kind = errors.TIMEOUT, retryable = true, details = {credential = secret, phase = "dial"},
                    message = "connection timed out at " .. url .. "?key=fixture%2Fkey; credential=" .. secret})
            end}
            local missing, failure = api.get_user(conn)
            api._http = original
            test.is_nil(request_err)
            test.is_false(result.success)
            test.eq(result.status_code, 200)
            test.contains(result.error, "Transcript unavailable")
            test.is_nil((result.error:find(secret, 1, true)))
            test.eq(result.data.errors[1].extensions.code, "NOT_FOUND")
            test.eq(result.data.echo, "[redacted]")
            test.is_nil(missing)
            test.is_true(errors.is(failure, errors.TIMEOUT))
            test.is_true(failure:retryable())
            test.contains(tostring(failure), "connection timed out at https://")
            test.contains(tostring(failure), "?key=[redacted]")
            test.is_nil((tostring(failure):find(secret, 1, true)))
            test.eq(failure:details().phase, "dial")
            test.eq(failure:details().credential, "[redacted]")
        end)

        test.it("builds authenticated headers", function()
            local headers = api.headers("ff-key")
            test.eq(headers["Authorization"], "Bearer ff-key")
            test.eq(headers["Content-Type"], "application/json")
        end)

        test.it("builds a graphql request body with query + variables", function()
            local body = api.build_body("{ user { name } }", { id = "x" })
            test.is_true(body:find("query", 1, true) ~= nil, body)
            test.is_true(body:find("variables", 1, true) ~= nil, body)
        end)

        test.it("extracts a graphql errors message", function()
            test.eq(api.graphql_error({ errors = { { message = "Invalid API key" } } }), "Invalid API key")
        end)

        test.it("returns nil when there are no graphql errors", function()
            test.eq(api.graphql_error({ data = { user = {} } }), nil)
        end)

        test.it("maps http 401 to unauthorized", function()
            local msg, code = api.extract_http_error({ status_code = 401, body = "" })
            test.is_true(msg:find("unauthorized", 1, true) ~= nil, msg)
            test.eq(code, 401)
        end)

        test.it("accepts a followed redirect and leaves time and size limits to the platform", function()
            local original = api._http
            local captured_opts: any = nil
            api._http = { request = function(_method, _url, opts): (any, any)
                captured_opts = opts
                return { status_code = 200, url = "https://files.example.test/graphql", body = '{"data":{"user":{"name":"Ada"}}}' }, nil
            end }
            local result, request_err = api.get_user({ api_key = "ff-test-key" })
            api._http = original
            test.is_nil(request_err)
            test.is_true(result.success)
            test.is_nil(captured_opts.timeout)
            test.is_nil(captured_opts.max_response_body)
        end)

        test.it("keeps a server error body as Fireflies sends it", function()
            local original = api._http
            api._http = { request = function(): (any, any)
                return { status_code = 502, body = "upstream unavailable" }, nil
            end }
            local result = api.get_user({ api_key = "ff-test-key" })
            api._http = original
            test.is_false(result.success)
            test.eq(result.error, "upstream unavailable")
            test.eq(result.data, "upstream unavailable")
        end)

        test.it("reads the status a GraphQL error names and the wait a rate limit asks for", function()
            local original = api._http
            local body = '{"errors":[{"message":"Too many requests","code":"too_many_requests",'
                .. '"extensions":{"code":"too_many_requests","status":429}}]}'
            local answers: { number } = {}
            for _, http_status in ipairs({ 200, 429 }) do
                api._http = { request = function(): (any, any)
                    return { status_code = http_status, headers = { ["Retry-After"] = "7" }, body = body }, nil
                end }
                local result = api.get_user({ api_key = "ff-test-key" })
                test.is_false(result.success)
                test.eq(result.status_code, 429)
                answers[#answers + 1] = result.retry_after_ms
            end
            api._http = original
            test.eq(answers[1], 7000)
            test.eq(answers[2], 7000)
        end)

        test.it("fails on a non-JSON success answer", function()
            local original = api._http
            api._http = { request = function(): (any, any)
                return { status_code = 200, body = "<html>not json</html>" }, nil
            end }
            local result = api.get_user({ api_key = "ff-test-key" })
            api._http = original
            test.is_false(result.success)
        end)

        test.it("discover_resources marks Fireflies transcripts selectable and returns failure details", function()
            local res, err = connection_impl.discover_resources({})
            test.is_nil(err)
            test.is_true(res.success)
            test.eq(#res.resources, 1)
            test.eq(res.resources[1].id, "meeting-1")
            test.eq(res.resources[1].selectable, true)

            fixture.rejection = { success = false, error = "upstream unavailable", status_code = 502, data = { raw = "detail" } }
            local failed, ferr = connection_impl.discover_resources({})
            fixture.rejection = nil
            test.is_nil(ferr)
            test.is_false(failed.success)
            test.eq(failed.status_code, 502)
            test.eq(failed.details.raw, "detail")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
