local test = require("test")
local api = require("api")

local function define_tests()
    test.describe("PhantomBuster API client", function()
        test.it("keeps upstream diagnostics and redacts echoed credentials", function()
            local secret = "fixture/key"
            local conn = {api_key = secret}
            local original = api._http
            api._http = {request = function(): (any, any)
                return {status_code = 400, body = string.format([=[{"errorMessage":"Invalid agent fixture/key","echo":"%s","requestId":"xyz"}]=], secret),
                    headers = {["X-Request-Id"] = "report-42", ["X-Echo"] = secret}}, nil
            end}
            local result, request_err = api.get(conn, "/api/v2/orgs/fetch")
            api._http = {request = function(_, url): (any, any)
                return nil, errors.new({kind = errors.TIMEOUT, retryable = true, details = {credential = secret, phase = "dial"},
                    message = "connection timed out at " .. url .. "?key=fixture%2Fkey; credential=" .. secret})
            end}
            local missing, failure = api.get(conn, "/api/v2/orgs/fetch")
            api._http = original
            test.is_nil(request_err)
            test.is_false(result.success)
            test.eq(result.status_code, 400)
            test.contains(result.error, "Invalid agent")
            test.is_nil((result.error:find(secret, 1, true)))
            test.eq(result.data.requestId, "xyz")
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

        test.it("builds authenticated headers without leaking alternate keys", function()
            local headers = api.headers("pb-key")
            test.eq(headers["X-Phantombuster-Key"], "pb-key")
            test.eq(headers["Accept"], "application/json")
        end)

        test.it("encodes query parameters", function()
            local url = api.build_url("/api/v2/agents/fetch", { id = "agent 1" })
            test.is_true(url:find("id=agent%%201") ~= nil, url)
        end)

        test.it("extracts common provider errors", function()
            local msg, code = api.extract_error({ status_code = 401, body = "" })
            test.eq(msg, "unauthorized")
            test.eq(code, 401)

            msg, code = api.extract_error({ status_code = 500, body = '{"message":"boom"}' })
            test.eq(msg, "boom")
            test.eq(code, 500)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
