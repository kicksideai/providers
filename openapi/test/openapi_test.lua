-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- End-to-end mocked tests for kickside/openapi read/write split, auth modes,
-- secret redaction, redirect guards, header protections, and response caps.

local test = require("test")
local json = require("json")
local base64 = require("base64")
local http = require("http")
local service = require("service")

local SPEC = json.encode({
    openapi = "3.0.3",
    info = { title = "Mock Store API", version = "1.0.0" },
    paths = {
        ["/orders"] = {
            get = { operationId = "listOrders", summary = "List orders", tags = { "orders" }, responses = { ["200"] = {} } },
            post = { operationId = "createOrder", summary = "Create order", tags = { "orders" }, responses = { ["201"] = {} } },
        },
        ["/orders/{id}"] = {
            get = { operationId = "getOrder", summary = "Get order", tags = { "orders" }, responses = { ["200"] = {} } },
            delete = { operationId = "deleteOrder", summary = "Delete order", tags = { "orders" }, responses = { ["204"] = {} } },
        },
    },
})

local function with_mocks(cfg: any, responder: (string, string, any) -> (any?, error?), fn: () -> ())
    local orig_cmp = service._component
    local orig_http = http._http
    local seen_access: { number } = {}
    service._component = {
        ACCESS = orig_cmp.ACCESS,
        get_runtime_context = function(_id: string, access: number)
            seen_access[#seen_access + 1] = access
            if type(cfg) == "function" then return cfg(access) end
            return cfg, nil
        end,
    }
    http._http = {
        request = function(method: string, url: string, opts: any)
            return responder(method, url, opts)
        end,
    }
    local ok, err = pcall(fn, seen_access)
    service._component = orig_cmp
    http._http = orig_http
    if not ok then error(err) end
end

local function define_tests()
    test.describe("openapi service execution", function()
        test.it("lists, describes, tests connection, and discovers operations", function()
            local cfg = { base_url = "https://api.store.example/v1", auth_mode = "none", spec_json = SPEC }
            with_mocks(cfg, function() return nil, nil end, function()
                local tc, tc_err = service.test_connection("conn-1")
                test.is_nil(tc_err)
                test.is_true(tc.success)
                test.eq(tc.operation_count, 4)

                local ls, ls_err = service.list_operations("conn-1", { kind = "read" })
                test.is_nil(ls_err)
                test.eq(ls.total, 2)

                local desc, d_err = service.describe_operation("conn-1", { operation_id = "createOrder" })
                test.is_nil(d_err)
                test.eq(desc.operation.method, "POST")

                local disc, dr_err = service.discover_resources("conn-1", { limit = 2 })
                test.is_nil(dr_err)
                test.eq(#disc.resources, 2)
                test.is_true(disc.has_more)
                test.eq(disc.resources[1].type, "openapi_operation")
            end)
        end)

        test.it("enforces strict read/write split and component WRITE access", function()
            local cfg = { base_url = "https://api.store.example/v1", auth_mode = "bearer", auth_secret = "tok-super-secret", spec_json = SPEC }
            local called = {}
            with_mocks(cfg, function(method, url, opts)
                called[#called + 1] = { method = method, url = url, headers = opts.headers, body = opts.body }
                return { status_code = 200, headers = { ["Content-Type"] = "application/json" }, body = '{"ok":true}' }, nil
            end, function(seen_access)
                local r, r_err = service.read("conn-1", { operation_id = "getOrder", path_params = { id = "42" }, query = { full = "1" } })
                test.is_nil(r_err)
                test.is_true(r.success)
                test.eq(called[1].method, "GET")
                test.eq(called[1].url, "https://api.store.example/v1/orders/42?full=1")
                test.eq(called[1].headers.Authorization, "Bearer tok-super-secret")

                local denied, d_err = service.read("conn-1", { operation_id = "createOrder" })
                test.is_nil(denied)
                test.not_nil(d_err)
                test.eq(d_err:kind(), errors.PERMISSION_DENIED)

                local denied_del, del_err = service.read("conn-1", { operation_id = "deleteOrder", path_params = { id = "42" } })
                test.is_nil(denied_del)
                test.eq(del_err:kind(), errors.PERMISSION_DENIED)

                local w_bad, wb_err = service.write("conn-1", { operation_id = "listOrders" })
                test.is_nil(w_bad)
                test.eq(wb_err:kind(), errors.INVALID)

                local w, w_err = service.write("conn-1", { operation_id = "createOrder", body = { sku = "A1", qty = 2 } })
                test.is_nil(w_err)
                test.is_true(w.success)
                test.eq(called[2].method, "POST")
                test.eq(called[2].body, '{"qty":2,"sku":"A1"}')
                -- verify write asked for WRITE access mask
                local saw_write = false
                for _, mask in ipairs(seen_access) do
                    if mask == service._component.ACCESS.WRITE then saw_write = true end
                end
                test.is_true(saw_write)
            end)
        end)

        test.it("supports api_key_header, api_key_query, and basic auth without leaking secrets", function()
            local h_cfg = { base_url = "https://api.store.example", auth_mode = "api_key_header", api_key_name = "X-Api-Key", auth_secret = "k-secret-9999", spec_json = SPEC }
            with_mocks(h_cfg, function(_m, _u, opts)
                test.eq(opts.headers["X-Api-Key"], "k-secret-9999")
                return { status_code = 500, headers = { ["Content-Type"] = "text/plain" }, body = "boom k-secret-9999 leaked" }, nil
            end, function()
                local res, err = service.read("conn-1", { operation_id = "listOrders" })
                test.is_nil(err)
                test.is_false(res.success)
                test.is_true(res.body:find("k-secret-9999", 1, true) == nil)
                test.is_true(res.body:find("[REDACTED]", 1, true) ~= nil)
            end)

            local q_cfg = { base_url = "https://api.store.example", auth_mode = "api_key_query", api_key_name = "api_key", auth_secret = "q-secret-8888", spec_json = SPEC }
            with_mocks(q_cfg, function(_m, url, _o)
                test.is_true(url:find("api_key=q%-secret%-8888") ~= nil)
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "dial failed with q-secret-8888" })
            end, function()
                local res, err = service.read("conn-1", { operation_id = "listOrders" })
                test.is_nil(res)
                test.not_nil(err)
                test.is_true(tostring(err):find("q-secret-8888", 1, true) == nil)
            end)

            local b_cfg = { base_url = "https://api.store.example", auth_mode = "basic", auth_username = "alice", auth_secret = "pw-7777", spec_json = SPEC }
            with_mocks(b_cfg, function(_m, _u, opts)
                test.eq(opts.headers.Authorization, "Basic " .. base64.encode("alice:pw-7777"))
                return { status_code = 200, headers = { ["Content-Type"] = "application/json" }, body = "[]" }, nil
            end, function()
                local res, err = service.read("conn-1", { operation_id = "listOrders" })
                test.is_nil(err)
                test.is_true(res.success)
            end)
        end)

        test.it("blocks forbidden header overrides, cross-origin redirects, and caps oversized bodies", function()
            local cfg = { base_url = "https://api.store.example", auth_mode = "bearer", auth_secret = "tok-xyz", spec_json = SPEC }
            with_mocks(cfg, function()
                return { status_code = 302, headers = { Location = "https://evil.example/steal" }, body = "" }, nil
            end, function()
                local h_res, h_err = service.read("conn-1", { operation_id = "listOrders", headers = { Authorization = "Bearer spoof" } })
                test.is_nil(h_res)
                test.eq(h_err:kind(), errors.INVALID)

                local r_res, r_err = service.read("conn-1", { operation_id = "listOrders" })
                test.is_nil(r_res)
                test.eq(r_err:kind(), errors.INVALID)
            end)

            with_mocks(cfg, function()
                return { status_code = 200, headers = { ["Content-Type"] = "text/plain" }, body = string.rep("x", http.MAX_RESPONSE_BYTES + 20) }, nil
            end, function()
                local res, err = service.read("conn-1", { operation_id = "listOrders" })
                test.is_nil(err)
                test.is_true(res.truncated)
                test.eq(#res.body, http.MAX_RESPONSE_BYTES)
            end)
        end)

        test.it("fetches spec_url over HTTPS using SSRF guard", function()
            local cfg = { base_url = "https://api.store.example", auth_mode = "none", spec_url = "https://api.store.example/openapi.json" }
            with_mocks(cfg, function(method, url)
                test.eq(method, "GET")
                test.eq(url, "https://api.store.example/openapi.json")
                return { status_code = 200, headers = { ["Content-Type"] = "application/json" }, body = SPEC }, nil
            end, function()
                local tc, err = service.test_connection("conn-1")
                test.is_nil(err)
                test.is_true(tc.success)
                test.eq(tc.operation_count, 4)
            end)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
