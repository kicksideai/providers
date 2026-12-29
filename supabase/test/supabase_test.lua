-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive unit/integration tests for kickside.supabase.client:api and
-- kickside.supabase.client:service covering PostgREST, Storage, Auth Admin,
-- Edge Functions, OpenAPI discovery, allowlists, read-only refusal, 64-bit IDs,
-- capacity_http + Retry-After, redirect/5xx/malformed-2xx defenses, and PII stripping.

local test = require("test")
local json = require("json")
local api = require("api")
local service = require("service")
local url_guard = require("url_guard")
local capacity_http = require("capacity_http")

local PROJECT_REF = "demoproj01"
local BASE_ORIGIN = "https://" .. PROJECT_REF .. ".supabase.co"
local TEST_KEY = "sb-test-anon-key"

local function stub_capacity(on_record: ((any, any) -> ())?)
    return capacity_http.new({
        owner = {
            invoke = function(_cid: any, op: any) return op() end,
            record = function(cid: any, err_obj: any)
                if on_record then on_record(cid, err_obj) end
                return true, nil
            end,
        },
    })
end

local function mock_component_with(cfg: { [string]: any })
    local loads = 0
    return {
        ACCESS = { READ = 1, WRITE = 2 },
        get_runtime_context = function(_id: string, _mask: number)
            loads = loads + 1
            return cfg, nil
        end,
        load_count = function() return loads end,
    }
end

local function define_tests()
    test.describe("supabase api transport and service", function()
        test.it("preserves exact 64-bit integer IDs and api.empty_array() in JSON serialization", function()
            local big_id = "9007199254740993"
            local encoded, err = api.encode_json_body({
                id = api.int64(big_id),
                tags = api.empty_array(),
                nested = { count = 42 },
            })
            test.is_nil(err)
            test.eq(encoded, '{"id":9007199254740993,"nested":{"count":42},"tags":[]}')

            local parsed = json.decode('{"id":9007199254740993}')
            test.eq(api.id_to_string(parsed.id), "9007199254740993")
        end)

        test.it("enforces headers, redirects, missing reply.url, 5xx redaction, malformed 2xx, and 429 capacity_http", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_ep = url_guard._endpoints
            url_guard._endpoints = nil

            local recorded_caps = 0
            api._capacity = stub_capacity(function(_cid: any, err_obj: any)
                if errors.is(err_obj, errors.RATE_LIMITED) then
                    recorded_caps = recorded_caps + 1
                end
            end)

            local conn = {
                component_id = "comp-1",
                project_ref = PROJECT_REF,
                api_key = TEST_KEY,
                default_schema = "analytics",
                timeout_seconds = 15,
            }

            -- 1. Sends apikey + Bearer + Accept-Profile for non-public schema + explicit schema="public" override + parses Content-Range
            local last_req: any = nil
            api._http = {
                request = function(method: string, url: string, opts: any)
                    last_req = { method = method, url = url, opts = opts }
                    return {
                        status_code = 200,
                        url = url,
                        headers = { ["Content-Range"] = "0-0/42" },
                        body = '[{"id":1}]',
                    }, nil
                end,
            }
            local res, err = api.select_rows(conn, "orders", { select = "id", limit = 10 })
            test.is_nil(err)
            test.is_true(res.success)
            test.eq(res.total_count, 42)
            test.eq(last_req.opts.headers["apikey"], TEST_KEY)
            test.eq(last_req.opts.headers["Authorization"], "Bearer " .. TEST_KEY)
            test.eq(last_req.opts.headers["Accept-Profile"], "analytics")
            test.eq(last_req.opts.headers["Prefer"], "count=exact")

            -- Explicit schema="public" override emits Accept-Profile: public
            local res_pub, err_pub = api.select_rows(conn, "orders", { schema = "public", select = "id" })
            test.is_nil(err_pub)
            test.is_true(res_pub.success)
            test.eq(last_req.opts.headers["Accept-Profile"], "public")

            -- 2. Missing reply.url fails closed with PERMISSION_DENIED
            api._http = {
                request = function(_m: string, _u: string)
                    return { status_code = 200, url = "", body = "[]" }, nil
                end,
            }
            local r_no_url, e_no_url = api.select_rows(conn, "orders", {})
            test.is_nil(r_no_url)
            test.is_true(errors.is(e_no_url, errors.PERMISSION_DENIED))

            -- 3. Cross-origin redirect fails closed with PERMISSION_DENIED
            api._http = {
                request = function(_m: string, _u: string)
                    return { status_code = 200, url = "https://evil.example.com/rest/v1/orders", body = "[]" }, nil
                end,
            }
            local r_xorig, e_xorig = api.select_rows(conn, "orders", {})
            test.is_nil(r_xorig)
            test.is_true(errors.is(e_xorig, errors.PERMISSION_DENIED))

            -- 4. 3xx redirect refused
            api._http = {
                request = function(_m: string, url: string)
                    return { status_code = 302, url = url, body = "" }, nil
                end,
            }
            local r_302, e_302 = api.select_rows(conn, "orders", {})
            test.is_nil(r_302)
            test.is_true(errors.is(e_302, errors.PERMISSION_DENIED))

            -- 5. 5xx body redacted completely
            api._http = {
                request = function(_m: string, url: string)
                    return { status_code = 502, url = url, body = "<html>INTERNAL STACK TRACE " .. TEST_KEY .. "</html>" }, nil
                end,
            }
            local r_502, e_502 = api.select_rows(conn, "orders", {})
            test.is_nil(e_502)
            test.is_false(r_502.success)
            test.eq(r_502.details, "[REDACTED 5xx response body]")
            test.is_true(tostring(r_502.error):find("INTERNAL STACK", 1, true) == nil)

            -- 6. Empty HTTP 200 fails closed; HTTP 204 void RPC succeeds on any_json while 204 on array fails closed
            api._http = {
                request = function(_m: string, url: string)
                    return { status_code = 200, url = url, body = "" }, nil
                end,
            }
            local r_empty, _ = api.select_rows(conn, "orders", {})
            test.is_false(r_empty.success)
            test.eq(r_empty.error_kind, "invalid_response")

            local r_empty_rpc_200, _ = api.call_rpc_readonly(conn, "void_fn", {})
            test.is_false(r_empty_rpc_200.success)
            test.eq(r_empty_rpc_200.error_kind, "invalid_response")

            api._http = {
                request = function(_m: string, url: string)
                    return { status_code = 204, url = url, body = "" }, nil
                end,
            }
            local r_204_rpc, e_204_rpc = api.call_rpc(conn, "void_fn", {})
            test.is_nil(e_204_rpc)
            test.is_true(r_204_rpc.success)
            test.eq(r_204_rpc.status_code, 204)
            test.is_nil(r_204_rpc.data)

            local r_204_ro, e_204_ro = api.call_rpc_readonly(conn, "void_fn", {})
            test.is_nil(e_204_ro)
            test.is_true(r_204_ro.success)
            test.eq(r_204_ro.status_code, 204)

            local r_204_arr, _ = api.select_rows(conn, "orders", {})
            test.is_false(r_204_arr.success)
            test.eq(r_204_arr.error_kind, "invalid_response")

            api._http = {
                request = function(_m: string, url: string)
                    return { status_code = 200, url = url, body = '{"not":"array"}' }, nil
                end,
            }
            local r_shape, _ = api.select_rows(conn, "orders", {})
            test.is_false(r_shape.success)
            test.eq(r_shape.error_kind, "invalid_response")

            -- 7. 429 Retry-After clamped and recorded via capacity_http
            api._http = {
                request = function(_m: string, url: string)
                    return {
                        status_code = 429,
                        url = url,
                        headers = { ["Retry-After"] = "99999999" },
                        body = '{"message":"too many requests"}',
                    }, nil
                end,
            }
            local r_429, e_429 = api.select_rows(conn, "orders", {})
            test.is_nil(e_429)
            test.is_false(r_429.success)
            test.eq(r_429.error_kind, "rate_limited")
            test.eq(r_429.retry_after_ms, api.MAX_RETRY_AFTER_MS)
            test.eq(recorded_caps, 1)

            api._http = saved_http
            api._capacity = saved_cap
            url_guard._endpoints = saved_ep
        end)

        test.it("runs test_connection and lossless paginated discover_resources with 403 graceful degradation", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            local saved_ep = url_guard._endpoints
            url_guard._endpoints = nil
            api._capacity = stub_capacity()

            local spec_json = json.encode({
                swagger = "2.0",
                paths = {
                    ["/"] = {},
                    ["/orders"] = { get = {}, post = {}, patch = {}, delete = {} },
                    ["/customers"] = { get = {} },
                    ["/internal_secrets"] = { get = {} },
                    ["/rpc/get_totals"] = { get = {}, post = {} },
                },
                definitions = {
                    orders = {
                        description = "Customer orders",
                        required = { "id" },
                        properties = {
                            id = { type = "integer", format = "bigint" },
                            status = { type = "string" },
                        },
                    },
                    customers = { properties = { id = { type = "string" } } },
                    internal_secrets = { properties = { id = { type = "string" } } },
                },
            })

            local buckets_status = 200
            local buckets_body = json.encode({
                { id = "invoices", name = "invoices", public = false },
                { id = "public-assets", name = "public-assets", public = true },
                { id = "private-vault", name = "private-vault", public = false },
            })

            api._http = {
                request = function(_m: string, url: string)
                    if url == BASE_ORIGIN .. "/rest/v1/" then
                        return { status_code = 200, url = url, body = spec_json }, nil
                    elseif url == BASE_ORIGIN .. "/storage/v1/bucket" then
                        return { status_code = buckets_status, url = url, body = buckets_body }, nil
                    end
                    return { status_code = 404, url = url, body = '{"message":"not found"}' }, nil
                end,
            }

            local mock_cmp = mock_component_with({
                project_ref = PROJECT_REF,
                api_key = TEST_KEY,
                default_schema = "public",
                access_mode = "read_only",
                allowed_tables = "orders, customers, get_totals",
                allowed_buckets = "invoices, public-assets",
                timeout_seconds = "15",
            })
            service._component = mock_cmp

            local tc, tc_err = service.test_connection("conn-1")
            test.is_nil(tc_err)
            test.is_true(tc.success)
            test.eq(tc.details.project_ref, PROJECT_REF)
            test.eq(tc.details.api_origin, BASE_ORIGIN)
            test.eq(tc.details.schema, "public")
            test.eq(tc.details.tables_count, 3)
            test.eq(tc.details.rpcs_count, 1)

            -- Discover page 1 (limit=2) -> customers, orders (internal_secrets filtered out!)
            local loads_before = mock_cmp.load_count()
            local d1, d1_err = service.discover_resources("conn-1", { limit = 2 })
            test.is_nil(d1_err)
            test.is_true(d1.success)
            test.eq(mock_cmp.load_count() - loads_before, 1) -- single load_connection!
            test.eq(#d1.resources, 2)
            test.eq(d1.resources[1].type, "supabase_table")
            test.eq(d1.resources[1].key, "customers")
            test.eq(d1.resources[2].key, "orders")
            test.eq(d1.next_cursor, "o=2")

            -- Discover page 2 -> invoices, public-assets (private-vault filtered out!)
            local d2, d2_err = service.discover_resources("conn-1", { limit = 2, cursor = d1.next_cursor })
            test.is_nil(d2_err)
            test.is_true(d2.success)
            test.eq(#d2.resources, 2)
            test.eq(d2.resources[1].type, "supabase_bucket")
            test.eq(d2.resources[1].id, "invoices")
            test.eq(d2.resources[2].id, "public-assets")
            test.is_nil(d2.next_cursor)

            -- Graceful degradation on Storage 403 when type is unspecified
            buckets_status = 403
            buckets_body = '{"message":"forbidden"}'
            local d_deg, deg_err = service.discover_resources("conn-1", {})
            test.is_nil(deg_err)
            test.is_true(d_deg.success)
            test.eq(#d_deg.resources, 2) -- tables still returned

            -- Explicit type="supabase_bucket" must NOT swallow 403
            local d_exp, exp_err = service.discover_resources("conn-1", { type = "supabase_bucket" })
            test.is_nil(exp_err)
            test.is_false(d_exp.success)

            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
            url_guard._endpoints = saved_ep
        end)

        test.it("executes all 7 read ops, enforces allowlists, and strips sensitive Auth Admin fields", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            local saved_ep = url_guard._endpoints
            url_guard._endpoints = nil
            api._capacity = stub_capacity()

            api._http = {
                request = function(method: string, url: string, opts: any)
                    if method == "GET" and url == BASE_ORIGIN .. "/rest/v1/" then
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"swagger":"2.0","paths":{"/orders":{"get":{}},"/secret_tbl":{"get":{}},"/rpc/sum_orders":{"get":{}}},"definitions":{"orders":{"properties":{"id":{"type":"integer"}}}}}',
                        }, nil
                    elseif method == "GET" and url:find("/rest/v1/orders", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            headers = { ["Content-Range"] = "0-0/1" },
                            body = '[{"id":9007199254740993,"status":"open"}]',
                        }, nil
                    elseif method == "GET" and url:find("/rest/v1/rpc/sum_orders", 1, true) then
                        return { status_code = 200, url = url, body = '{"total":500}' }, nil
                    elseif method == "GET" and url == BASE_ORIGIN .. "/storage/v1/bucket" then
                        return { status_code = 200, url = url, body = '[{"id":"invoices","name":"invoices","public":false},{"id":"blocked","name":"blocked","public":false}]' }, nil
                    elseif method == "POST" and url == BASE_ORIGIN .. "/storage/v1/object/list/invoices" then
                        return { status_code = 200, url = url, body = '[{"id":"obj-1","name":"2026.pdf","metadata":{"size":1024,"mimetype":"application/pdf"}}]' }, nil
                    elseif method == "POST" and url == BASE_ORIGIN .. "/storage/v1/object/sign/invoices/2026/inv.pdf" then
                        local req_body = json.decode(opts.body)
                        test.eq(req_body.expiresIn, 600)
                        return { status_code = 200, url = url, body = '{"signedURL":"/object/sign/invoices/2026/inv.pdf?token=abc"}' }, nil
                    elseif method == "GET" and url:find("/auth/v1/admin/users", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                total = 1,
                                users = {
                                    {
                                        id = "usr-1",
                                        email = "alice@acme.com",
                                        role = "authenticated",
                                        encrypted_password = "bcrypt-secret-hash",
                                        confirmation_token = "conf-tok-123",
                                        recovery_token = "rec-tok-456",
                                        email_change_token_new = "ect-789",
                                        email_change_token_current = "ect-000",
                                        user_metadata = {
                                            display_name = "Alice",
                                            api_token = "should-be-stripped",
                                            d1 = { d2 = { d3 = { d4 = { d5 = { d6 = { d7 = { d8 = { d9 = { secret_leaf = "must-not-leak" } } } } } } } } },
                                        },
                                    },
                                },
                            }),
                        }, nil
                    end
                    return { status_code = 404, url = url, body = '{"message":"unhandled"}' }, nil
                end,
            }

            service._component = mock_component_with({
                project_ref = PROJECT_REF,
                api_key = TEST_KEY,
                access_mode = "read_only",
                allowed_tables = "orders, sum_orders",
                allowed_buckets = "invoices",
            })

            local lt, lt_err = service.list_tables("c1", {})
            test.is_nil(lt_err)
            test.eq(#lt.tables, 1)
            test.eq(lt.tables[1].name, "orders")
            test.eq(#lt.rpcs, 1)
            test.eq(lt.rpcs[1].name, "sum_orders")

            local sr, sr_err = service.select_rows("c1", { table = "orders", filters = { status = "eq.open" }, limit = 10 })
            test.is_nil(sr_err)
            test.eq(sr.total_count, 1)
            test.eq(api.id_to_string(sr.rows[1].id), "9007199254740993")

            -- Disallowed table denied
            local _, bad_tbl_err = service.select_rows("c1", { table = "secret_tbl" })
            test.is_true(errors.is(bad_tbl_err, errors.PERMISSION_DENIED))

            -- Reserved PostgREST query modifiers rejected as filter column keys on select_rows
            for _, reserved in ipairs({ "select", "SELECT", "order", "limit", "offset", "or", "and", "not", "columns", "on_conflict" }) do
                local _, res_f_err = service.select_rows("c1", {
                    table = "orders",
                    filters = { [reserved] = "eq.1" },
                })
                test.not_nil(res_f_err, "expected reject reserved filter column: " .. reserved)
                test.is_true(errors.is(res_f_err, errors.INVALID))
            end

            -- Embedded resource joins must satisfy allowed_tables
            local _, emb_err1 = service.select_rows("c1", { table = "orders", select = "*,customers(*)" })
            test.is_true(errors.is(emb_err1, errors.PERMISSION_DENIED))
            local _, emb_err2 = service.select_rows("c1", { table = "orders", select = "id,p:profiles!inner(email)" })
            test.is_true(errors.is(emb_err2, errors.PERMISSION_DENIED))

            -- Schema-qualified allowlist: unqualified "orders" binds strictly to default_schema ("public")
            local _, xschema_err = service.select_rows("c1", { table = "orders", schema = "internal" })
            test.is_true(errors.is(xschema_err, errors.PERMISSION_DENIED))

            -- Explicit schema.table + allowed embedded relation succeeds
            service._component = mock_component_with({
                project_ref = PROJECT_REF,
                api_key = TEST_KEY,
                default_schema = "public",
                access_mode = "read_only",
                allowed_tables = "orders, customers, internal.orders, sum_orders",
                allowed_buckets = "invoices",
            })
            local sr_emb, sr_emb_err = service.select_rows("c1", { table = "orders", select = "id,c:customers!inner(email)" })
            test.is_nil(sr_emb_err)
            test.is_true(sr_emb.success)
            local sr_int, sr_int_err = service.select_rows("c1", { table = "orders", schema = "internal" })
            test.is_nil(sr_int_err)
            test.is_true(sr_int.success)
            test.eq(sr_int.schema, "internal")

            local rpc, rpc_err = service.call_rpc_readonly("c1", { function_name = "sum_orders", params = { year = 2026 } })
            test.is_nil(rpc_err)
            test.eq(rpc.result.total, 500)

            -- Reserved PostgREST query modifiers are rejected on GET call_rpc_readonly
            for _, reserved in ipairs({ "select", "SELECT", "order", "limit", "offset", "or", "and", "not", "columns", "on_conflict" }) do
                local _, res_err = service.call_rpc_readonly("c1", {
                    function_name = "sum_orders",
                    params = { [reserved] = "*,secret_tbl(*)" },
                })
                test.not_nil(res_err, "expected reject reserved GET RPC param: " .. reserved)
                test.is_true(errors.is(res_err, errors.INVALID))
            end

            local _, bad_rpc_err = service.call_rpc_readonly("c1", { function_name = "drop_all" })
            test.is_true(errors.is(bad_rpc_err, errors.PERMISSION_DENIED))

            local lb, lb_err = service.list_buckets("c1", {})
            test.is_nil(lb_err)
            test.eq(#lb.buckets, 1)
            test.eq(lb.buckets[1].id, "invoices")

            local lo, lo_err = service.list_objects("c1", { bucket = "invoices", prefix = "2026" })
            test.is_nil(lo_err)
            test.eq(#lo.objects, 1)
            test.eq(lo.objects[1].size, 1024)

            local _, bad_bkt_err = service.list_objects("c1", { bucket = "blocked" })
            test.is_true(errors.is(bad_bkt_err, errors.PERMISSION_DENIED))

            local su, su_err = service.create_signed_url("c1", { bucket = "invoices", path = "2026/inv.pdf", expires_in = 600 })
            test.is_nil(su_err)
            test.eq(su.signed_url, BASE_ORIGIN .. "/storage/v1/object/sign/invoices/2026/inv.pdf?token=abc")

            -- Hostile signedURL values from upstream fail closed as invalid_response across all branches
            local saved_req = api._http.request
            for _, hostile in ipairs({
                "//evil.example/x",
                "/object/sign/../../admin",
                "/storage/v1/object/sign/../../admin",
                "/object/sign/invoices/inv.pdf#frag",
                "https://otherproj.supabase.co/storage/v1/object/sign/invoices/inv.pdf",
                "https://" .. PROJECT_REF .. ".supabase.co/rest/v1/orders",
                "/object/sign/other-bucket/secret.pdf?token=abc",
            }) do
                api._http = {
                    request = function(_m: string, url: string)
                        return { status_code = 200, url = url, body = json.encode({ signedURL = hostile }) }, nil
                    end,
                }
                local bad_su, bad_su_err = service.create_signed_url("c1", { bucket = "invoices", path = "2026/inv.pdf", expires_in = 60 })
                test.is_nil(bad_su_err, "hostile signedURL should return invalid_response: " .. hostile)
                test.is_false(bad_su.success, "expected failure for hostile signedURL: " .. hostile)
                test.eq(bad_su.error_kind, "invalid_response")
            end
            api._http = { request = saved_req }

            local _, bad_exp_err = service.create_signed_url("c1", { bucket = "invoices", path = "2026/inv.pdf", expires_in = 999999 })
            test.is_true(errors.is(bad_exp_err, errors.INVALID))

            local au, au_err = service.list_auth_users("c1", { page = 1, per_page = 10 })
            test.is_nil(au_err)
            test.eq(#au.users, 1)
            local u = au.users[1]
            test.eq(u.email, "alice@acme.com")
            test.is_nil(u.encrypted_password)
            test.is_nil(u.confirmation_token)
            test.is_nil(u.recovery_token)
            test.is_nil(u.email_change_token_new)
            test.is_nil(u.email_change_token_current)
            test.eq(u.user_metadata.display_name, "Alice")
            test.is_nil(u.user_metadata.api_token)
            -- Depth > 8 metadata fails closed (never leaks raw nested secrets)
            local deep_node = u.user_metadata.d1.d2.d3.d4.d5.d6.d7.d8.d9
            test.eq(deep_node, "[REDACTED_DEPTH]")
            test.is_true(json.encode(u):find("must-not-leak", 1, true) == nil)

            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
            url_guard._endpoints = saved_ep
        end)

        test.it("enforces read_only refusal, non-empty filters, confirm=true, and allowlists across all 6 write ops", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            local saved_ep = url_guard._endpoints
            url_guard._endpoints = nil
            api._capacity = stub_capacity()

            local calls: { any } = {}
            api._http = {
                request = function(method: string, url: string, opts: any)
                    calls[#calls + 1] = { method = method, url = url, opts = opts }
                    if method == "POST" and url:find("/rest/v1/orders", 1, true) then
                        return { status_code = 201, url = url, body = '[{"id":10,"status":"new"}]' }, nil
                    elseif method == "PATCH" and url:find("/rest/v1/orders", 1, true) then
                        return { status_code = 200, url = url, body = '[{"id":10,"status":"paid"}]' }, nil
                    elseif method == "DELETE" and url:find("/rest/v1/orders", 1, true) then
                        return { status_code = 200, url = url, body = '[{"id":10}]' }, nil
                    elseif method == "POST" and url:find("/rest/v1/rpc/recalc_order", 1, true) then
                        return { status_code = 200, url = url, body = '{"ok":true}' }, nil
                    elseif method == "POST" and url:find("/rest/v1/rpc/notify_void", 1, true) then
                        return { status_code = 204, url = url, body = "" }, nil
                    elseif method == "POST" and url == BASE_ORIGIN .. "/functions/v1/sync-hook" then
                        return { status_code = 200, url = url, headers = { ["Content-Type"] = "application/json" }, body = '{"accepted":true}' }, nil
                    elseif method == "DELETE" and url == BASE_ORIGIN .. "/storage/v1/object/invoices" then
                        return { status_code = 200, url = url, body = '[{"name":"2026/old.pdf"}]' }, nil
                    end
                    return { status_code = 404, url = url, body = '{"message":"unhandled"}' }, nil
                end,
            }

            -- 1. read_only connection refuses writes
            service._component = mock_component_with({
                project_ref = PROJECT_REF,
                api_key = TEST_KEY,
                access_mode = "read_only",
            })
            local _, ro_err = service.insert_rows("c1", { table = "orders", rows = { { status = "new" } } })
            test.is_true(errors.is(ro_err, errors.PERMISSION_DENIED))

            -- 2. Non-string allowed_tables / allowed_buckets fail closed
            service._component = mock_component_with({
                project_ref = PROJECT_REF,
                api_key = TEST_KEY,
                access_mode = "read_write",
                allowed_tables = { "orders" },
            })
            local _, ns_err = service.list_tables("c1", {})
            test.is_true(errors.is(ns_err, errors.INVALID))

            -- 3. Valid read_write connection with allowlists
            service._component = mock_component_with({
                project_ref = PROJECT_REF,
                api_key = TEST_KEY,
                access_mode = "read_write",
                allowed_tables = "orders, recalc_order, notify_void",
                allowed_buckets = "invoices",
            })

            -- Upsert=false with on_conflict fails closed with INVALID
            local _, bad_upsert_err = service.insert_rows("c1", {
                table = "orders",
                rows = { { id = 10, status = "new" } },
                upsert = false,
                on_conflict = "id",
            })
            test.is_true(errors.is(bad_upsert_err, errors.INVALID))

            -- Upsert with on_conflict
            local ins, ins_err = service.insert_rows("c1", {
                table = "orders",
                rows = { { id = 10, status = "new" } },
                upsert = true,
                on_conflict = "id",
            })
            test.is_nil(ins_err)
            test.is_true(ins.success)
            test.eq(calls[#calls].opts.headers["Prefer"], "resolution=merge-duplicates,return=representation")
            test.is_true(calls[#calls].url:find("on_conflict=id", 1, true) ~= nil)

            -- Update refuses missing/empty filters, reserved filter keys, and missing confirm
            local _, u_no_confirm = service.update_rows("c1", { table = "orders", filters = { id = "eq.10" }, values = { status = "paid" } })
            test.is_true(errors.is(u_no_confirm, errors.INVALID))
            local _, u_empty_filt = service.update_rows("c1", { table = "orders", filters = {}, values = { status = "paid" }, confirm = true })
            test.is_true(errors.is(u_empty_filt, errors.INVALID))
            local _, u_res_filt = service.update_rows("c1", { table = "orders", filters = { ["or"] = "eq.1" }, values = { status = "paid" }, confirm = true })
            test.is_true(errors.is(u_res_filt, errors.INVALID))
            local upd, upd_err = service.update_rows("c1", { table = "orders", filters = { id = "eq.10" }, values = { status = "paid" }, confirm = true })
            test.is_nil(upd_err)
            test.eq(upd.count, 1)

            -- Delete refuses empty filters, reserved filter keys, and missing confirm
            local _, d_empty_filt = service.delete_rows("c1", { table = "orders", filters = {}, confirm = true })
            test.is_true(errors.is(d_empty_filt, errors.INVALID))
            local _, d_res_filt = service.delete_rows("c1", { table = "orders", filters = { select = "eq.1" }, confirm = true })
            test.is_true(errors.is(d_res_filt, errors.INVALID))
            local del, del_err = service.delete_rows("c1", { table = "orders", filters = { id = "eq.10" }, confirm = true })
            test.is_nil(del_err)
            test.eq(del.count, 1)

            -- Mutating RPC enforces allowed_tables & confirm
            local _, rpc_bad = service.call_rpc("c1", { function_name = "other_fn", confirm = true })
            test.is_true(errors.is(rpc_bad, errors.PERMISSION_DENIED))
            local rpc_ok, rpc_err = service.call_rpc("c1", { function_name = "recalc_order", params = { order_id = 10 }, confirm = true })
            test.is_nil(rpc_err)
            test.is_true(rpc_ok.result.ok)
            local rpc_void, rpc_void_err = service.call_rpc("c1", { function_name = "notify_void", confirm = true })
            test.is_nil(rpc_void_err)
            test.is_true(rpc_void.success)
            test.is_nil(rpc_void.result)

            -- Edge Function refuses overriding Authorization/apikey/forwarding/hop-by-hop headers and deduplicates Content-Type case-insensitively
            for _, blocked_hdr in ipairs({
                "Authorization", "apikey", "X-Forwarded-Proto", "X-Forwarded-Port",
                "Forwarded", "X-Real-IP", "Via", "Upgrade", "Keep-Alive", "Trailer", "TE",
            }) do
                local _, ef_hdr_err = service.invoke_edge_function("c1", {
                    function_name = "sync-hook",
                    headers = { [blocked_hdr] = "forged" },
                    confirm = true,
                })
                test.is_true(errors.is(ef_hdr_err, errors.INVALID), "expected blocked Edge header: " .. blocked_hdr)
            end
            local ef_ok, ef_err = service.invoke_edge_function("c1", {
                function_name = "sync-hook",
                body = { event = "order.paid" },
                headers = { ["X-Trace-Id"] = "trace-1", ["content-type"] = "text/plain" },
                confirm = true,
            })
            test.is_nil(ef_err)
            test.is_true(ef_ok.data.accepted)
            test.is_nil(calls[#calls].opts.headers["content-type"])
            test.eq(calls[#calls].opts.headers["Content-Type"], "application/json")

            -- Edge Function preserves boolean false body (does not coerce to {})
            local ef_false, ef_false_err = service.invoke_edge_function("c1", {
                function_name = "sync-hook",
                body = false,
                confirm = true,
            })
            test.is_nil(ef_false_err)
            test.is_true(ef_false.success)
            test.eq(calls[#calls].opts.body, "false")

            -- Delete objects enforces allowed_buckets, traversal-free paths, confirm
            local _, dob_trav = service.delete_objects("c1", { bucket = "invoices", paths = { "../escape.pdf" }, confirm = true })
            test.is_true(errors.is(dob_trav, errors.INVALID))
            local dob_ok, dob_err = service.delete_objects("c1", { bucket = "invoices", paths = { "2026/old.pdf" }, confirm = true })
            test.is_nil(dob_err)
            test.eq(dob_ok.count, 1)

            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
            url_guard._endpoints = saved_ep
        end)
    end)
end

return { run = test.run_cases(define_tests) }
