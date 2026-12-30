local test = require("test")
local api = require("api")
local connection_impl = require("connection_impl")
local transport = require("transport")
local base = require("base")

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

        test.it("reads redirected and large answers, keeps raw output and leaves caller query tables alone", function()
            local conn = { api_key = "pb-secret" }
            local original = api._http
            local captured_opts: any = nil
            api._http = { request = function(_method, _url, opts): (any, any)
                captured_opts = opts
                return { status_code = 200, url = "https://api.phantombuster.com/api/v2/agents/fetch-output", body = '{"ok":true}' }, nil
            end }
            local caller_query = { fromOutputPos = 10 }
            local ok_res, ok_err = api.get_agent_output(conn, "agent-1", caller_query)
            test.is_nil(ok_err)
            test.is_true(ok_res.success)
            test.is_nil(captured_opts.timeout)
            test.is_nil(captured_opts.max_response_body)
            test.is_nil(caller_query.id, "get_agent_output must not mutate caller query table")

            local container_query = { mode = "json" }
            local c_res, c_err = api.get_container(conn, "container-1", container_query)
            test.is_nil(c_err)
            test.is_true(c_res.success)
            test.is_nil(container_query.id, "get_container must not mutate caller query table")

            api._http = { request = function(): (any, any)
                return { status_code = 200, url = "https://files.internal/orgs", body = '{"name":"org"}' }, nil
            end }
            local moved, moved_err = api.get(conn, "/api/v2/orgs/fetch")
            test.is_nil(moved_err)
            test.eq(moved.data.name, "org")

            api._http = { request = function(): (any, any)
                return { status_code = 200, body = "<html>not json</html>" }, nil
            end }
            local bad_json, bad_json_err = api.get(conn, "/api/v2/orgs/fetch")
            test.is_nil(bad_json_err)
            test.is_false(bad_json.success)
            test.eq(bad_json.status_code, 200)

            api._http = { request = function(): (any, any)
                return { status_code = 200, body = "line 1\nline 2" }, nil
            end }
            local raw_out, raw_err = api.get_container_output(conn, "c-1", "raw")
            test.is_nil(raw_err)
            test.is_true(raw_out.success)
            test.eq(raw_out.data, "line 1\nline 2")

            api._http = { request = function(): (any, any)
                return { status_code = 502, body = "<html>upstream internal stacktrace</html>" }, nil
            end }
            local err502, err502_err = api.get(conn, "/api/v2/orgs/fetch")
            api._http = original
            test.is_nil(err502_err)
            test.is_false(err502.success)
            test.eq(err502.status_code, 502)
            test.eq(err502.data, "<html>upstream internal stacktrace</html>")
            test.eq(err502.error, "<html>upstream internal stacktrace</html>")
        end)

        test.it("discover_resources marks agents selectable and reports what the service sent on failure", function()
            local orig_connect = transport.connect
            local orig_list = transport.list_agents
            local orig_cid = base.component_id
            base.component_id = function(): (string?, error?) return "conn-1", nil end
            transport.connect = function(): (any, any) return { api_key = "pb-secret" }, nil end
            transport.list_agents = function(): (any, any)
                return { success = true, data = { agents = { { id = "ag-1", name = "Scraper", scriptName = "s.js", launchType = "manual" } } } }, nil
            end
            local res, err = connection_impl.discover_resources({})
            test.is_nil(err)
            test.is_true(res.success)
            test.eq(#res.resources, 1)
            test.eq(res.resources[1].id, "ag-1")
            test.eq(res.resources[1].selectable, true)

            transport.list_agents = function(): (any, any)
                return { success = false, error = "PhantomBuster service error (HTTP 502)", status_code = 502, data = { raw = "upstream detail" } }, nil
            end
            local failed, ferr = connection_impl.discover_resources({})
            transport.connect = orig_connect
            transport.list_agents = orig_list
            base.component_id = orig_cid
            test.is_nil(ferr)
            test.is_false(failed.success)
            test.eq(failed.status_code, 502)
            test.eq(failed.details.raw, "upstream detail")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
