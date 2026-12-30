local test = require("test")
local base64 = require("base64")
local transport = require("transport")

local function define_tests()
    test.describe("Atlassian transport", function()
        test.it("keeps upstream diagnostics and redacts echoed credentials", function()
            local secret = "fixture/key"
            local encoded = "Zml4dHVyZS11c2VyOmZpeHR1cmUva2V5"
            local conn = {mode = "credential", deployment = "cloud", jira_base = "https://jira.example.test",
                confluence_base = "https://wiki.example.test", header = "Basic " .. encoded}
            local original = transport._http
            transport._http = {request = function(): (any, any)
                return {status_code = 400, body = string.format([=[{"errorMessages":["Issue summary required fixture/key"],"echo":"%s","context":{"field":"summary"}}]=], encoded),
                    headers = {["X-Request-Id"] = "report-42", ["X-Echo"] = encoded}}, nil
            end}
            local result, request_err = transport.get(conn, "https://jira.example.test/issues")
            transport._http = {request = function(_, url): (any, any)
                return nil, errors.new({kind = errors.TIMEOUT, retryable = true, details = {credential = encoded, phase = "dial"},
                    message = "connection timed out at " .. url .. "?key=fixture%2Fkey; credential=" .. encoded})
            end}
            local missing, failure = transport.get(conn, "https://jira.example.test/issues")
            transport._http = original
            test.is_nil(request_err)
            test.is_false(result.success)
            test.eq(result.status_code, 400)
            test.contains(result.error, "Issue summary required")
            test.is_nil((result.error:find(secret, 1, true)))
            test.eq(result.data.context.field, "summary")
            test.eq(result.data.echo, "[redacted]")
            test.is_nil(missing)
            test.is_true(errors.is(failure, errors.TIMEOUT))
            test.is_true(failure:retryable())
            test.contains(tostring(failure), "connection timed out at https://")
            test.contains(tostring(failure), "?key=[redacted]")
            test.is_nil((tostring(failure):find(encoded, 1, true)))
            test.eq(failure:details().phase, "dial")
            test.eq(failure:details().credential, "[redacted]")
        end)

        test.it("extracts Jira errorMessages[]", function()
            local body = '{"errorMessages":["Issue does not exist"],"errors":{}}'
            local msg, code = transport.extract_error({ status_code = 404, body = body })
            test.eq(msg, "Issue does not exist")
            test.eq(code, 404)
        end)

        test.it("extracts a Jira field errors{} map", function()
            local body = '{"errorMessages":[],"errors":{"summary":"is required"}}'
            local msg = transport.extract_error({ status_code = 400, body = body })
            test.is_true(msg:find("summary: is required") ~= nil, "got: " .. msg)
        end)

        test.it("extracts a Confluence/gateway message", function()
            local msg, code = transport.extract_error({ status_code = 403, body = '{"message":"No access"}' })
            test.eq(msg, "No access")
            test.eq(code, 403)
        end)

        test.it("keeps a raw non-JSON error body as sent", function()
            local msg, code = transport.extract_error({ status_code = 500, body = "boom" })
            test.eq(msg, "boom")
            test.eq(code, 500)
        end)

        test.it("fails on a non-JSON success answer", function()
            local conn = { mode = "credential", deployment = "server", jira_base = "http://jira", confluence_base = "http://wiki",
                header = "Bearer tok" }
            local original = transport._http
            transport._http = { request = function(): (any, any) return { status_code = 200, body = "<html>login</html>", headers = {} }, nil end }
            local result = transport.get(conn, "http://jira/myself")
            transport._http = original
            test.is_false(result.success)
            test.contains(result.error, "invalid JSON")
        end)

        test.it("accepts a followed redirect and leaves time and size limits to the platform", function()
            local conn = { mode = "credential", deployment = "server", jira_base = "http://jira", confluence_base = "http://wiki",
                header = "Bearer tok" }
            local original = transport._http
            local seen: any = nil
            transport._http = { request = function(_method: string, _url: string, options: any): (any, any)
                seen = options
                return { status_code = 200, url = "https://jira.example.test/myself", body = '{"ok":true}', headers = {} }, nil
            end }
            local result = transport.get(conn, "http://jira/myself")
            transport._http = original
            test.is_true(result.success)
            test.is_true(result.data.ok)
            test.is_nil(seen.timeout)
            test.is_nil(seen.max_response_body)
        end)

        test.it("builds a Cloud Basic header (email:api_token)", function()
            local header, deployment, err = transport.credential_header({
                site_url = "https://acme.atlassian.net", email = "e@x.com", api_token = "tok",
            })
            test.is_nil(err)
            test.eq(deployment, "cloud")
            test.eq(header, "Basic " .. base64.encode("e@x.com:tok"))
        end)

        test.it("builds a Server Bearer header (PAT)", function()
            local header, deployment, err = transport.credential_header({
                site_url = "https://jira.acme.com", personal_access_token = "pat-123",
            })
            test.is_nil(err)
            test.eq(deployment, "server")
            test.eq(header, "Bearer pat-123")
        end)

        test.it("authorizes a self-managed server over plain http", function()
            local header, deployment, err = transport.credential_header({
                site_url = "http://jira.internal:8080", personal_access_token = "pat-123",
            })
            test.is_nil(err)
            test.eq(deployment, "server")
            test.eq(header, "Bearer pat-123")
        end)

        test.it("honours an explicit deployment override", function()
            local _, deployment = transport.credential_header({
                site_url = "https://jira.acme.com", deployment = "cloud", email = "e@x.com", api_token = "t",
            })
            test.eq(deployment, "cloud")
        end)

        test.it("errors on missing credentials", function()
            local _, _, e1 = transport.credential_header({ site_url = "https://acme.atlassian.net" })
            test.not_nil(e1)
            local _, _, e2 = transport.credential_header({ site_url = "https://jira.acme.com", deployment = "server" })
            test.not_nil(e2)
            local _, _, e3 = transport.credential_header({})
            test.not_nil(e3)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
