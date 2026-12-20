local test = require("test")
local registry = require("registry")
local transport = require("transport")
local function connection(failure: string?, connection_state: string?): (any, any)
    local state_name = connection_state or "connected"
    local state: any = { reads = 0, refreshes = 0 }
    local conn = {}
    function conn:get_access_token(request: any): (any?, any?)
        state.reads = state.reads + 1
        if request and request.rejected_access_token then
            state.refreshes = state.refreshes + 1
            test.eq(request.rejected_access_token, "old")
            if failure then return { success = false, error = failure }, nil end
            return { success = true, access_token = "fresh", token_type = "Bearer" }, nil
        end
        return { success = true, access_token = "old", token_type = "Bearer" }, nil
    end
    function conn:get_info(_request: any): (any?, any?)
        return { component_id = "google-token-fixture", connection_state = state_name }, nil
    end
    return conn, state
end
local function endpoint(mode: string): string
    local entry, err = registry.get("app:token_retry_server")
    test.is_nil(err)
    test.not_nil(entry)
    local port = tostring(entry.data.addr):match(":(%d+)$")
    test.not_nil(port)
    return "http://127.0.0.1:" .. port .. "/test/" .. mode
end
local function define_tests()
    test.describe("Google API 401 refresh", function()
        test.it("refreshes through the OAuth connection and retries a rejected GET once", function()
            local conn, state = connection()
            local result = transport.get(conn, endpoint("success"))
            test.is_true(result.success, tostring(result.error))
            test.is_true(result.data.authenticated)
            test.eq(state.refreshes, 1); test.eq(state.reads, 2)
        end)
        test.it("applies the same single refresh to raw responses and writes", function()
            local conn, state = connection()
            local result = transport.get_raw(conn, endpoint("raw"))
            test.is_true(result.success); test.eq(result.data.text, "exported")
            test.eq(state.refreshes, 1)
            conn, state = connection()
            result = transport.post(conn, endpoint("success"), { message = "hello" })
            test.is_true(result.success); test.eq(result.data.method, "POST")
            test.eq(state.refreshes, 1)
        end)
        test.it("returns a second 401 without another refresh or retry", function()
            local conn, state = connection()
            local result = transport.get(conn, endpoint("always-unauthorized"))
            test.is_false(result.success); test.eq(result.status_code, 401)
            test.eq(state.refreshes, 1); test.eq(state.reads, 2)
        end)
        test.it("keeps a refresh failure visible and does not replay the API request", function()
            local conn, state = connection("refresh temporarily unavailable")
            local result, err = transport.get(conn, endpoint("success"))
            test.is_nil(result)
            test.is_true(errors.is(err, errors.UNAVAILABLE))
            test.contains(err:message(), "refresh temporarily unavailable")
            test.eq(state.refreshes, 1); test.eq(state.reads, 2)
        end)
        test.it("asks for a reconnect when the rejected token cannot be refreshed and the connection needs one", function()
            local conn, state = connection("Rejected token refresh failed: invalid_grant", "needs_reauth")
            local result, err = transport.get(conn, endpoint("success"))
            test.is_nil(result)
            test.is_true(errors.is(err, errors.PERMISSION_DENIED))
            test.contains(err:message(), "reconnect the Google account")
            test.eq(state.refreshes, 1); test.eq(state.reads, 2)
        end)
        test.it("asks for a reconnect when an expired token cannot be refreshed and the connection needs one", function()
            local conn: any = {}
            function conn:get_access_token(_request: any): (any?, any?)
                return { success = false, is_expired = true, error = "Token expired and refresh failed: invalid_grant" }, nil
            end
            function conn:get_info(_request: any): (any?, any?)
                return { component_id = "google-token-fixture", connection_state = "needs_reauth" }, nil
            end
            local result, err = transport.get(conn, endpoint("success"))
            test.is_nil(result)
            test.is_true(errors.is(err, errors.PERMISSION_DENIED))
            test.contains(err:message(), "reconnect the Google account")
        end)
        test.it("returns a visible transport error when the retried request fails on the network", function()
            local conn, state = connection()
            local result, err = transport.get(conn, endpoint("retry-network-error"))
            test.is_nil(result)
            test.not_nil(err:kind())
            test.contains(err:message(), "unexpected EOF")
            test.eq(state.refreshes, 1); test.eq(state.reads, 2)
        end)
        test.it("does not refresh a permission failure", function()
            local conn, state = connection()
            local result = transport.get(conn, endpoint("forbidden"))
            test.is_false(result.success); test.eq(result.status_code, 403)
            test.is_nil(result.error_kind)
            test.is_nil(result.retry_after_ms)
            test.eq(state.refreshes, 0); test.eq(state.reads, 1)
        end)
        test.it("preserves retry timing for Google quota responses on JSON and raw reads", function()
            local conn, state = connection()
            local reads = {
                {transport.get, "quota-user"},
                {transport.get_raw, "quota-project"},
            }
            for _, read in ipairs(reads) do
                local result = assert(read[1](conn, endpoint(read[2])))
                test.is_false(result.success)
                test.eq(result.status_code, 403)
                test.eq(result.error_kind, "rate_limited")
                test.eq(result.retry_after_ms, 3000)
            end
            test.eq(state.refreshes, 0)
            test.eq(state.reads, 2)
        end)
    end)
end
return { run = test.run_cases(define_tests) }
