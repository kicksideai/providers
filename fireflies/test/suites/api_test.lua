local test = require("test")
local api = require("api")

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
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
