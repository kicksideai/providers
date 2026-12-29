-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Tests for kickside.supabase.source (supabase_table_rows pullable source +
-- reconcile.pull_keys) and kickside.supabase.sink (supabase_table_sink writable
-- sink with idempotent upsert, single-row delete, origin/identity_key, and
-- connection invalid_config vs item invalid_request error distinction).

local test = require("test")
local json = require("json")
local registry = require("registry")
local pull_core = require("pull_core")
local table_sink = require("table_sink")
local service = require("service")
local api = require("api")
local url_guard = require("url_guard")
local capacity_http = require("capacity_http")

local PROJECT_REF = "demoproj01"
local TEST_KEY = "sb-source-sink-key"

local function stub_capacity()
    return capacity_http.new({
        owner = {
            invoke = function(_cid: any, op: any) return op() end,
            record = function() return true, nil end,
        },
    })
end

local function url_decode(s: string): string
    return (s:gsub("%%(%x%x)", function(hex: string): string
        return string.char(tonumber(hex, 16) :: number)
    end))
end

local function mock_component_with(cfg: { [string]: any })
    return {
        ACCESS = { READ = 1, WRITE = 2 },
        get_runtime_context = function(_id: string, _mask: number)
            return cfg, nil
        end,
    }
end

local function define_tests()
    test.describe("supabase pullable source and writable sink", function()
        test.it("declares valid automation ports, pullable source, and writable sink metadata", function()
            local src_port = assert(registry.get("kickside.supabase.source:supabase_table_rows"))
            test.eq(src_port.meta.type, "kickside.automation.port")
            test.eq(src_port.data.binding, "kickside.supabase.source:supabase_table_rows_source")
            test.eq(src_port.data.reconcile.pull_keys, "kickside.supabase.source:pull_table_rows_keys")

            local sink_binding = assert(registry.get("kickside.supabase.sink:supabase_table_sink"))
            test.eq(sink_binding.meta.delivery, "at_least_once")
            test.eq(sink_binding.meta.input_shape, "record")

            local sink_port = assert(registry.get("kickside.supabase.sink:supabase_table"))
            test.eq(sink_port.meta.type, "kickside.automation.port")
            test.eq(sink_port.data.binding, "kickside.supabase.sink:supabase_table_sink")
            test.not_nil(sink_port.data.operations.upsert)
            test.not_nil(sink_port.data.operations.delete)
            test.is_false(sink_port.data.operations.delete.requires_dest_ref)
        end)

        test.it("pulls table rows with composite (updated_at, id) keyset pagination, exact 64-bit IDs, and strict RFC3339 backfill_since", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            local saved_ep = url_guard._endpoints
            url_guard._endpoints = nil
            api._capacity = stub_capacity()

            service._component = mock_component_with({
                project_ref = PROJECT_REF,
                api_key = TEST_KEY,
                default_schema = "public",
                access_mode = "read_only",
                allowed_tables = "orders",
            })

            local seen_urls: { string } = {}
            local page_num = 0
            api._http = {
                request = function(_m: string, url: string)
                    seen_urls[#seen_urls + 1] = url
                    page_num = page_num + 1
                    if page_num == 1 then
                        -- Return limit+1 (3 rows) with two rows sharing the same updated_at timestamp
                        return {
                            status_code = 200,
                            url = url,
                            body = '['
                                .. '{"id":9007199254740993,"updated_at":"2026-12-29T01:00:00Z","total":10},'
                                .. '{"id":9007199254740994,"updated_at":"2026-12-29T01:00:00Z","total":20},'
                                .. '{"id":9007199254740995,"updated_at":"2026-12-29T02:00:00Z","total":30}'
                                .. ']',
                        }, nil
                    else
                        return {
                            status_code = 200,
                            url = url,
                            body = '[{"id":9007199254740995,"updated_at":"2026-12-29T02:00:00Z","total":30}]',
                        }, nil
                    end
                end,
            }

            -- Rejects invalid backfill_since and identical id_column == updated_at_column
            local bad_bf, bad_bf_err = pull_core.pull_table_rows({
                cursor = nil,
                config = { connection_id = "c1", table = "orders", backfill_since = "not-a-timestamp" },
            })
            test.is_nil(bad_bf_err)
            test.is_false(bad_bf.success)
            test.eq(bad_bf.error.code, "invalid_config")

            local same_col, same_col_err = pull_core.pull_table_rows_keys({
                cursor = nil,
                config = { connection_id = "c1", table = "orders", id_column = "id", updated_at_column = "id" },
            })
            test.is_nil(same_col_err)
            test.is_false(same_col.success)
            test.eq(same_col.error.code, "invalid_config")

            -- Page 1 with backfill_since
            local p1, p1_err = pull_core.pull_table_rows({
                cursor = nil,
                limit = 2,
                config = {
                    connection_id = "c1",
                    table = "orders",
                    backfill_since = "2026-12-29T00:00:00Z",
                },
            })
            test.is_nil(p1_err)
            test.is_true(p1.success)
            test.is_true(p1.has_more)
            test.eq(#p1.items, 2)
            test.eq(p1.items[1].item_key, "supabase:public:orders:9007199254740993")
            test.eq(p1.items[1].payload.id, "9007199254740993")
            test.eq(p1.items[2].item_key, "supabase:public:orders:9007199254740994")
            test.eq(p1.next_cursor.updated_at, "2026-12-29T01:00:00Z")
            test.eq(p1.next_cursor.id, "9007199254740994")
            test.is_true(seen_urls[1]:find("order=updated_at.asc%2Cid.asc", 1, true) ~= nil)
            test.is_true(seen_urls[1]:find("updated_at=gte.", 1, true) ~= nil)

            -- Page 2 uses exact composite keyset or=(...) cursor
            local p2, p2_err = pull_core.pull_table_rows({
                cursor = p1.next_cursor,
                limit = 2,
                config = {
                    connection_id = "c1",
                    table = "orders",
                    select = "total",
                    backfill_since = "2026-12-29T00:00:00Z",
                },
            })
            test.is_nil(p2_err)
            test.is_true(p2.success)
            test.is_false(p2.has_more)
            test.eq(#p2.items, 1)
            test.eq(p2.items[1].payload.id, "9007199254740995")
            local raw_or = seen_urls[2]:match("[?&]or=([^&]+)")
            test.not_nil(raw_or)
            test.eq(
                url_decode(raw_or :: string),
                '(updated_at.gt."2026-12-29T01:00:00Z",and(updated_at.eq."2026-12-29T01:00:00Z",id.gt.9007199254740994))'
            )
            -- Partial config.select ("total") automatically appends id & updated_at for parity with pull_table_rows_keys
            local raw_sel = seen_urls[2]:match("[?&]select=([^&]+)")
            test.not_nil(raw_sel)
            test.eq(url_decode(raw_sel :: string), "total,id,updated_at")

            -- Reconcile pull_keys ordered strictly by immutable id_column ascending
            local k_urls: { string } = {}
            local k_page = 0
            api._http = {
                request = function(_m: string, url: string)
                    k_urls[#k_urls + 1] = url
                    k_page = k_page + 1
                    if k_page == 1 then
                        return {
                            status_code = 200,
                            url = url,
                            body = '['
                                .. '{"id":9007199254740993,"updated_at":"2026-12-29T01:00:00Z"},'
                                .. '{"id":9007199254740994,"updated_at":"2026-12-29T01:00:00Z"}'
                                .. ']',
                        }, nil
                    end
                    return {
                        status_code = 200,
                        url = url,
                        body = '[{"id":9007199254740994,"updated_at":"2026-12-29T01:00:00Z"}]',
                    }, nil
                end,
            }
            local k1, k1_err = pull_core.pull_table_rows_keys({
                cursor = nil,
                limit = 1,
                config = { connection_id = "c1", table = "orders", backfill_since = "2026-12-29T00:00:00Z" },
            })
            test.is_nil(k1_err)
            test.is_true(k1.success)
            test.is_true(k1.has_more)
            test.eq(#k1.keys, 1)
            test.eq(k1.keys[1].item_key, "supabase:public:orders:9007199254740993")
            test.eq(k1.next_cursor.last_id, "9007199254740993")
            test.is_true(k_urls[1]:find("order=id.asc", 1, true) ~= nil)

            local k2, k2_err = pull_core.pull_table_rows_keys({
                cursor = k1.next_cursor,
                limit = 1,
                config = { connection_id = "c1", table = "orders", backfill_since = "2026-12-29T00:00:00Z" },
            })
            test.is_nil(k2_err)
            test.is_true(k2.success)
            test.is_false(k2.has_more)
            test.eq(k2.keys[1].item_key, "supabase:public:orders:9007199254740994")
            test.is_true(k_urls[2]:find("id=gt.9007199254740993", 1, true) ~= nil)

            -- Disallowed table denied
            local _, dis_err = pull_core.pull_table_rows({
                cursor = nil,
                config = { connection_id = "c1", table = "forbidden_tbl" },
            })
            test.is_true(errors.is(dis_err, errors.PERMISSION_DENIED))

            -- Disallowed embedded join in source config.select denied
            local _, emb_src_err = pull_core.pull_table_rows({
                cursor = nil,
                config = { connection_id = "c1", table = "orders", select = "*,customers(*)" },
            })
            test.is_true(errors.is(emb_src_err, errors.PERMISSION_DENIED))

            -- Cross-schema bypass denied when allowed_tables only permits default_schema.orders
            local _, xsch_src_err = pull_core.pull_table_rows({
                cursor = nil,
                config = { connection_id = "c1", table = "orders", schema = "internal" },
            })
            test.is_true(errors.is(xsch_src_err, errors.PERMISSION_DENIED))

            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
            url_guard._endpoints = saved_ep
        end)

        test.it("enforces writable sink origin, upsert/delete idempotency, allowed_tables, and invalid_config vs invalid_request", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            local saved_ep = url_guard._endpoints
            url_guard._endpoints = nil
            api._capacity = stub_capacity()

            -- 1. Missing origin rejected by writable_sink.origin
            local no_orig = table_sink.write({
                config = { connection_id = "c1", table = "orders" },
                sink_op = "upsert",
                input = { id = "1", name = "A" },
                idempotency_key = "idem-1",
            })
            test.is_false(no_orig.success)
            test.eq(no_orig.error.code, "invalid_request")
            test.eq(no_orig.error.scope, "item")

            -- 2. Mismatched automation_ref.id vs origin rejected
            local bad_orig = table_sink.write({
                origin = "auto-a",
                automation_ref = { kind = "automation", id = "auto-b", revision = 1 },
                config = { connection_id = "c1", table = "orders" },
                sink_op = "upsert",
                input = { id = "1", name = "A" },
                idempotency_key = "idem-1",
            })
            test.is_false(bad_orig.success)
            test.eq(bad_orig.error.code, "invalid_request")

            -- 3. Broken connection config (invalid project_ref) -> invalid_config scope="connection", NOT item invalid_request!
            service._component = mock_component_with({
                project_ref = "BAD_REF!",
                api_key = TEST_KEY,
                access_mode = "read_write",
            })
            local bad_conn = table_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1", table = "orders" },
                sink_op = "upsert",
                input = { ["bad-col!"] = "x" }, -- even with bad item, connection error wins!
                idempotency_key = "idem-2",
            })
            test.is_false(bad_conn.success)
            test.eq(bad_conn.error.code, "invalid_config")
            test.eq(bad_conn.error.scope, "connection")

            -- 4. Valid connection + bad item column -> invalid_request scope="item"
            service._component = mock_component_with({
                project_ref = PROJECT_REF,
                api_key = TEST_KEY,
                default_schema = "public",
                access_mode = "read_write",
                allowed_tables = "orders",
            })
            local bad_item = table_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1", table = "orders" },
                sink_op = "upsert",
                input = { ["bad-col!"] = "x" },
                idempotency_key = "idem-3",
            })
            test.is_false(bad_item.success)
            test.eq(bad_item.error.code, "invalid_request")
            test.eq(bad_item.error.scope, "item")

            -- 5. Idempotent upsert using identity_key + single-row delete
            local calls: { any } = {}
            api._http = {
                request = function(method: string, url: string, opts: any)
                    calls[#calls + 1] = { method = method, url = url, opts = opts }
                    if method == "POST" then
                        return {
                            status_code = 201,
                            url = url,
                            body = '[{"ext_id":"rec-99","title":"Hello","updated_at":"2026-12-29T05:00:00Z"}]',
                        }, nil
                    elseif method == "DELETE" then
                        return { status_code = 200, url = url, body = '[]' }, nil
                    end
                    return { status_code = 404, url = url, body = '{}' }, nil
                end,
            }

            local up_res, up_err = table_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1", table = "orders", id_column = "ext_id" },
                sink_op = "upsert",
                input = { title = "Hello" },
                idempotency_key = "idem-4",
                identity_key = "rec-99",
            })
            test.is_nil(up_err)
            test.is_true(up_res.success)
            test.eq(up_res.result, "created")
            test.eq(up_res.dest_ref.id, "rec-99")
            test.eq(up_res.dest_ref.id_column, "ext_id")
            test.eq(up_res.dest_version, "2026-12-29T05:00:00Z")
            test.is_true(calls[1].url:find("on_conflict=ext_id", 1, true) ~= nil)
            test.eq(calls[1].opts.headers["Prefer"], "resolution=merge-duplicates,return=representation")
            local sent_rows = json.decode(calls[1].opts.body)
            test.eq(sent_rows[1].ext_id, "rec-99")

            -- Documented { id, record } shape unwraps record and merges id into id_column
            local id_rec_res, id_rec_err = table_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1", table = "orders", id_column = "ext_id" },
                sink_op = "upsert",
                input = { id = "123", record = { title = "Alice" } },
                idempotency_key = "idem-4b",
            })
            test.is_nil(id_rec_err)
            test.is_true(id_rec_res.success)
            local sent_id_rec = json.decode(calls[#calls].opts.body)
            test.eq(sent_id_rec[1].ext_id, "123")
            test.eq(sent_id_rec[1].title, "Alice")
            test.is_nil(sent_id_rec[1].record)

            -- Direct supabase_table_rows source payload wired into supabase_table_sink unwraps record cleanly
            local src_env_res, src_env_err = table_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1", table = "orders", id_column = "ext_id" },
                sink_op = "upsert",
                input = {
                    provider = "supabase",
                    schema = "public",
                    table = "orders",
                    id_column = "ext_id",
                    updated_at_column = "updated_at",
                    id = "rec-99",
                    updated_at = "2026-12-29T05:00:00Z",
                    record = { ext_id = "rec-99", title = "From Source" },
                },
                idempotency_key = "idem-4c",
            })
            test.is_nil(src_env_err)
            test.is_true(src_env_res.success)
            local sent_src_env = json.decode(calls[#calls].opts.body)
            test.eq(sent_src_env[1].ext_id, "rec-99")
            test.eq(sent_src_env[1].title, "From Source")
            test.is_nil(sent_src_env[1].provider)

            -- Delete by dest_ref.id (PostgREST 200 [] when row already absent -> idempotent success)
            local del_res, del_err = table_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1", table = "orders", id_column = "ext_id" },
                sink_op = "delete",
                input = {},
                dest_ref = up_res.dest_ref,
                idempotency_key = "idem-5",
            })
            test.is_nil(del_err)
            test.is_true(del_res.success)
            test.eq(del_res.result, "deleted")
            test.eq(del_res.dest_ref.id, "rec-99")
            test.is_true(calls[#calls].url:find("ext_id=eq.rec-99", 1, true) ~= nil)

            -- PostgREST HTTP 404 on delete (missing table/schema/route) MUST fail with not_found (scope="flow"), NOT silent success
            local saved_req = api._http.request
            api._http = {
                request = function(_m: string, url: string)
                    return {
                        status_code = 404,
                        url = url,
                        body = '{"code":"PGRST205","message":"Could not find the table public.orders"}',
                    }, nil
                end,
            }
            local del_404, del_404_err = table_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1", table = "orders", id_column = "ext_id" },
                sink_op = "delete",
                input = {},
                dest_ref = up_res.dest_ref,
                idempotency_key = "idem-5b",
            })
            test.is_nil(del_404_err)
            test.is_false(del_404.success)
            test.eq(del_404.error.code, "not_found")
            test.eq(del_404.error.scope, "flow")
            api._http = { request = saved_req }

            -- Disallowed table refused with PERMISSION_DENIED
            local _, dis_sink_err = table_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1", table = "secret_tbl" },
                sink_op = "upsert",
                input = { id = "1" },
                idempotency_key = "idem-6",
            })
            test.is_true(errors.is(dis_sink_err, errors.PERMISSION_DENIED))

            -- read_only connection refused with PERMISSION_DENIED
            service._component = mock_component_with({
                project_ref = PROJECT_REF,
                api_key = TEST_KEY,
                access_mode = "read_only",
            })
            local _, ro_sink_err = table_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1", table = "orders" },
                sink_op = "upsert",
                input = { id = "1" },
                idempotency_key = "idem-7",
            })
            test.is_true(errors.is(ro_sink_err, errors.PERMISSION_DENIED))

            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
            url_guard._endpoints = saved_ep
        end)
    end)
end

return { run = test.run_cases(define_tests) }
