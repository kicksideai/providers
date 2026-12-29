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

        test.it("suppresses raw 5xx and non-JSON upstream bodies", function()
            local msg, code, data = transport.extract_error({ status_code = 500, body = "<html>boom secret</html>" })
            test.eq(msg, "Atlassian server error (HTTP 500)")
            test.eq(code, 500)
            test.is_nil(data)

            local msg4, code4, data4 = transport.extract_error({ status_code = 400, body = "<html>raw html</html>" })
            test.eq(msg4, "Atlassian request failed (HTTP 400)")
            test.eq(code4, 400)
            test.is_nil(data4)
        end)

        test.it("enforces timeout/max_response_body, omits Content-Type on GET, fails closed on non-JSON 2xx, blocks 3xx, and survives bad Retry-After", function()
            local conn = { mode = "credential", deployment = "cloud", jira_base = "https://jira.example.test",
                confluence_base = "https://wiki.example.test", header = "Bearer tok" }
            local original = transport._http
            local seen_get: any = nil
            local seen_post: any = nil
            transport._http = {
                request = function(method: string, _url: string, opts: any): (any, any)
                    if method == "GET" then seen_get = opts else seen_post = opts end
                    return { status_code = 200, body = '{"ok":true}', headers = {} }, nil
                end,
            }
            local r_get = transport.get(conn, "https://jira.example.test/myself")
            local r_post = transport.post(conn, "https://jira.example.test/issue", { fields = {} })
            test.is_true(r_get.success)
            test.eq(seen_get.timeout, transport.DEFAULT_TIMEOUT)
            test.eq(seen_get.max_response_body, transport.MAX_RESPONSE_BYTES)
            test.is_nil(seen_get.headers["Content-Type"])
            test.is_true(r_post.success)
            test.eq(seen_post.headers["Content-Type"], "application/json")

            transport._http = {
                request = function(): (any, any) return { status_code = 200, body = "<html>login</html>", headers = {} }, nil end,
            }
            local bad_json = transport.get(conn, "https://jira.example.test/myself")
            test.is_false(bad_json.success)
            test.contains(bad_json.error, "invalid JSON")

            transport._http = {
                request = function(): (any, any) return { status_code = 302, body = "", headers = { Location = "https://evil.example/" } }, nil end,
            }
            local redir = transport.get(conn, "https://jira.example.test/myself")
            test.is_false(redir.success)
            test.contains(redir.error, "redirects are not permitted")

            transport._http = {
                request = function(): (any, any) return { status_code = 429, body = "", headers = { ["Retry-After"] = "not-a-date-or-number" } }, nil end,
            }
            local rate_limited = transport.get(conn, "https://jira.example.test/myself")
            transport._http = original
            test.is_false(rate_limited.success)
            test.eq(rate_limited.status_code, 429)
            test.eq(rate_limited.retry_after_ms, 60000)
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

        test.it("honours an explicit deployment override", function()
            local _, deployment = transport.credential_header({
                site_url = "https://jira.acme.com", deployment = "cloud", email = "e@x.com", api_token = "t",
            })
            test.eq(deployment, "cloud")
        end)

        test.it("errors on missing credentials or unsafe site_url", function()
            local _, _, e1 = transport.credential_header({ site_url = "https://acme.atlassian.net" })
            test.not_nil(e1)
            local _, _, e2 = transport.credential_header({ site_url = "https://jira.acme.com", deployment = "server" })
            test.not_nil(e2)
            local _, _, e3 = transport.credential_header({})
            test.not_nil(e3)
            local _, _, e4 = transport.credential_header({ site_url = "http://acme.atlassian.net", email = "e@x.com", api_token = "t" })
            test.not_nil(e4)
            local _, _, e5 = transport.credential_header({ site_url = "https://169.254.169.254", deployment = "server", personal_access_token = "p" })
            test.not_nil(e5)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
