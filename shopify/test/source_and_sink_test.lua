-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Tests for all 4 kickside.data:pullable Shopify automation sources
-- (orders, products, inventory_levels, sales_summary), reconcile.pull_keys,
-- ambient component_id precedence & mismatch checks, monotonic source_version,
-- empty-page retry_after_ms=250, DataError error.retry_after_ms, fail-closed
-- 2xx protection against reconcile wipes, output_schema parity, and the
-- kickside.data:writable PIM product_catalog_sink.

local test = require("test")
local json = require("json")
local registry = require("registry")
local api = require("api")
local capacity_http = require("capacity_http")
local service = require("service")
local url_guard = require("url_guard")
local pull_core = require("pull_core")
local sink = require("product_catalog_sink")

-- In-memory stand-in for the connection's shared capacity floor.
local function memory_capacity(): any
    local windows: { [string]: error } = {}
    return capacity_http.new({
        owner = {
            invoke = function(cid: any, op: any)
                if windows[cid] then return nil, windows[cid] end
                return op()
            end,
            record = function(cid: any, failure: error)
                windows[cid] = failure
                return 1, nil
            end,
        },
    })
end

local function with_mocks(cfg: { [string]: any }, handler: (string, string, any) -> (any?, error?), fn: () -> ())
    local orig_cmp = service._component
    local orig_http = api._http
    local orig_capacity = api._capacity
    api._capacity = memory_capacity()
    service._component = {
        ACCESS = { READ = 1, WRITE = 2 },
        get_runtime_context = function(_id: string, _mask: number): (any?, error?)
            return cfg, nil
        end,
    }
    api._http = {
        request = function(method: string, url: string, opts: any): (any?, error?)
            return handler(method, url, opts)
        end,
    }
    local ok, err = pcall(fn)
    service._component = orig_cmp
    api._http = orig_http
    api._capacity = orig_capacity
    if not ok then error(err) end
end

local function json_reply(status: number, body_tbl: any, headers: { [string]: string }?): any
    return { status_code = status, body = json.encode(body_tbl), headers = headers or {} }
end

local function assert_payload_matches_schema(port_id: string, payload: { [string]: any })
    local port = assert(registry.get(port_id), port_id)
    local schema = assert(json.decode(port.data.output_schema), "invalid output_schema on " .. port_id)
    local props = assert(schema.properties)
    for k, _ in pairs(payload) do
        test.is_true(props[k] ~= nil, port_id .. " payload key missing from output_schema: " .. tostring(k))
    end
    for _, req_key in ipairs(schema.required or {}) do
        test.is_true(payload[req_key] ~= nil, port_id .. " payload missing required key: " .. tostring(req_key))
    end
end

local function define_tests()
    test.describe("shopify automation sources and product_catalog_sink", function()
        test.it("registers all 4 pullable automation ports (no invented meta.class, wc-schema-form secondary fields) and writable sink", function()
            for _, name in ipairs({ "orders", "products", "inventory_levels", "sales_summary" }) do
                local port = assert(registry.get("kickside.shopify.source:" .. name), name)
                test.eq(port.meta.type, "kickside.automation.port")
                test.eq(port.data.config_schema.connection_id.picker, "kickside-connection-trait-picker")
                test.eq(port.data.config_schema.connection_id.role, "primary")
                for key, field in pairs(port.data.config_schema) do
                    if key ~= "connection_id" then
                        test.eq(field.picker, "wc-schema-form", name .. "." .. key)
                        test.is_true(type(field.title) == "string" and #field.title > 0, name .. "." .. key .. " missing title")
                    end
                end

                local binding = assert(registry.get("kickside.shopify.source:" .. name .. "_source"), name .. "_source")
                test.eq(binding.meta.provider, "shopify")
                test.is_nil(binding.meta.class)
            end

            local sink_port = assert(registry.get("kickside.shopify.sink:product_catalog"))
            test.eq(sink_port.meta.type, "kickside.automation.port")
            local sink_out_schema = assert(json.decode(sink_port.data.output_schema))
            local code_enum = sink_out_schema.properties.error.properties.code.enum
            test.is_true(type(code_enum) == "table" and #code_enum == 16)
            for _, c in ipairs(code_enum) do
                test.is_true(c ~= "invalid_response", "invalid_response must not appear in closed DataError.code enum")
            end
            local sink_binding = assert(registry.get("kickside.shopify.sink:product_catalog_sink"))
            test.eq(sink_binding.meta.provider, "shopify")
        end)

        test.it("pulls orders, products, inventory_levels, sales_summary with canonical items/dedup_key/source_version/output_schema parity", function()
            local cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = "shpat_sourceToken123456",
                access_mode = "read_only",
            }
            with_mocks(cfg, function(_method: string, url: string, _opts: any)
                if url:find("/orders.json", 1, true) then
                    return json_reply(200, {
                        orders = {
                            {
                                id = 3001,
                                name = "#1001",
                                currency = "USD",
                                total_price = "100.00",
                                financial_status = "paid",
                                updated_at = "2025-01-20T12:00:00Z",
                                line_items = { { quantity = 2 } },
                            },
                            {
                                id = 3002,
                                name = "#1002",
                                currency = "CAD",
                                total_price = "60.00",
                                financial_status = "paid",
                                line_items = { { quantity = 1 } },
                            },
                        },
                    }, {
                        Link = '<https://acme-store.myshopify.com/admin/api/2025-01/orders.json?limit=100&page_info=ordPage2>; rel="next"',
                    }), nil
                elseif url:find("/products.json", 1, true) then
                    return json_reply(200, {
                        products = {
                            { id = 5001, title = "Alpine Pack", status = "active", updated_at = "2025-01-19T08:00:00Z", variants = {} },
                        },
                    }), nil
                elseif url:find("/locations.json", 1, true) then
                    return json_reply(200, { locations = { { id = 7001, name = "Warehouse A" } } }), nil
                elseif url:find("/inventory_levels.json", 1, true) then
                    return json_reply(200, {
                        inventory_levels = {
                            { location_id = 7001, inventory_item_id = 9001, available = 8, updated_at = "2025-01-21T09:30:00Z" },
                            { location_id = 7001, inventory_item_id = 9002, available = 0 },
                        },
                    }), nil
                end
                return json_reply(404, {}), nil
            end, function()
                local o_page, o_err = pull_core.pull("orders", { config = { connection_id = "conn-1" }, limit = 100 })
                test.is_nil(o_err)
                test.is_true(o_page.success)
                test.eq(#o_page.items, 2)
                test.eq(o_page.items[1].item_key, "shopify:orders:3001")
                test.eq(o_page.items[1].dedup_key, "shopify:orders:3001:2025-01-20T12:00:00Z")
                test.eq(o_page.items[1].source_version, "2025-01-20T12:00:00Z")
                test.eq(o_page.items[1].op, "upsert")
                -- Order without updated_at must NOT emit a non-monotonic source_version
                test.is_nil(o_page.items[2].source_version)
                test.is_true(o_page.has_more)
                test.eq(o_page.next_cursor.page_info, "ordPage2")
                assert_payload_matches_schema("kickside.shopify.source:orders", o_page.items[1].payload)

                local p_page, p_err = pull_core.pull("products", { config = { connection_id = "conn-1" } })
                test.is_nil(p_err)
                test.is_true(p_page.success)
                test.eq(#p_page.items, 1)
                test.eq(p_page.items[1].source_version, "2025-01-19T08:00:00Z")
                test.is_false(p_page.has_more)
                assert_payload_matches_schema("kickside.shopify.source:products", p_page.items[1].payload)

                local i_page, ip_err = pull_core.pull("inventory_levels", { config = { connection_id = "conn-1" } })
                test.is_nil(ip_err)
                test.is_true(i_page.success)
                test.eq(#i_page.items, 2)
                test.eq(i_page.items[1].item_key, "shopify:inventory_levels:7001:9001")
                test.eq(i_page.items[1].source_version, "2025-01-21T09:30:00Z")
                test.is_nil(i_page.items[2].source_version)
                assert_payload_matches_schema("kickside.shopify.source:inventory_levels", i_page.items[1].payload)

                local s_page, s_err = pull_core.pull("sales_summary", { config = { connection_id = "conn-1", max_pages = 1 } })
                test.is_nil(s_err)
                test.is_true(s_page.success)
                test.eq(#s_page.items, 2)
                test.eq(s_page.items[1].item_key, "shopify:sales_summary:CAD")
                test.eq(s_page.items[1].payload.net_sales, 60)
                test.is_true(s_page.items[1].payload.truncated)
                test.is_nil(s_page.items[1].source_version)
                test.eq(s_page.items[2].item_key, "shopify:sales_summary:USD")
                test.eq(s_page.items[2].payload.net_sales, 100)
                test.is_true(s_page.items[2].payload.truncated)
                assert_payload_matches_schema("kickside.shopify.source:sales_summary", s_page.items[1].payload)
            end)

            -- Complete (non-truncated) sales_summary emits truncated = false, and tax/discount changes update dedup_key
            local tax_amount = "3.00"
            local discount_amount = "2.00"
            with_mocks(cfg, function(_method: string, url: string)
                if url:find("/orders.json", 1, true) then
                    return json_reply(200, {
                        orders = {
                            {
                                id = 3010,
                                currency = "USD",
                                total_price = "42.50",
                                total_discounts = discount_amount,
                                total_tax = tax_amount,
                                financial_status = "paid",
                                line_items = { { quantity = 1 } },
                            },
                        },
                    }), nil
                end
                return json_reply(404, {}), nil
            end, function()
                local complete_s, c_err = pull_core.pull("sales_summary", { config = { connection_id = "conn-1", max_pages = 2 } })
                test.is_nil(c_err)
                test.is_true(complete_s.success)
                test.eq(#complete_s.items, 1)
                test.is_false(complete_s.items[1].payload.truncated)
                assert_payload_matches_schema("kickside.shopify.source:sales_summary", complete_s.items[1].payload)

                local first_dedup = complete_s.items[1].dedup_key
                tax_amount = "4.50"
                discount_amount = "5.00"
                local updated_s, u_err = pull_core.pull("sales_summary", { config = { connection_id = "conn-1", max_pages = 2 } })
                test.is_nil(u_err)
                test.is_true(updated_s.success)
                test.is_true(updated_s.items[1].dedup_key ~= first_dedup, "tax/discount-only change must update dedup_key")
            end)
        end)

        test.it("enforces ambient component_id precedence, empty-page retry_after_ms=250, DataError retry_after_ms, and fail-closed pull_keys", function()
            local cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = "shpat_edgeToken123456",
                access_mode = "read_only",
            }
            -- Ambient deps.component_id mismatch -> permission_denied with zero HTTP calls
            with_mocks(cfg, function() error("must not call HTTP on mismatch") end, function()
                local mis = pull_core.pull("orders", { config = { connection_id = "conn-b" } }, { component_id = "conn-a" })
                test.is_false(mis.success)
                test.eq(mis.error.code, "permission_denied")
            end)

            -- Empty page with has_more=true -> top-level retry_after_ms = 250
            with_mocks(cfg, function()
                return json_reply(200, { orders = {}, products = {} }, {
                    Link = '<https://acme-store.myshopify.com/admin/api/2025-01/orders.json?limit=100&page_info=nextPage99>; rel="next"',
                }), nil
            end, function()
                local page = pull_core.pull("orders", { config = { connection_id = "conn-1" } })
                test.is_true(page.success)
                test.eq(#page.items, 0)
                test.is_true(page.has_more)
                test.eq(page.retry_after_ms, 250)

                local keys_page = pull_core.pull_keys("products", { config = { connection_id = "conn-1" } })
                test.is_true(keys_page.success)
                test.eq(#keys_page.keys, 0)
                test.is_true(keys_page.has_more)
                test.eq(keys_page.retry_after_ms, 250)
            end)

            -- Rate limit 429 -> error.retry_after_ms populated inside DataError
            with_mocks(cfg, function()
                return { status_code = 429, body = '{"errors":"Exceeded 2 calls per second"}', headers = { ["Retry-After"] = "2" } }, nil
            end, function()
                local page = pull_core.pull("orders", { config = { connection_id = "conn-1" } })
                test.is_false(page.success)
                test.eq(page.error.code, "rate_limited")
                test.is_true(page.error.retriable)
                test.eq(page.error.retry_after_ms, 2000)
            end)

            -- Empty 200 / wrong-shape JSON must FAIL CLOSED on pull_keys with canonical closed enum provider_unavailable
            with_mocks(cfg, function()
                return { status_code = 200, body = "", headers = {} }, nil
            end, function()
                local k_err = pull_core.pull_keys("products", { config = { connection_id = "conn-1" } })
                test.is_false(k_err.success)
                test.eq(k_err.error.code, "provider_unavailable")
                test.is_true(k_err.error.retriable)
                test.is_nil(k_err.keys)
            end)
        end)

        test.it("product_catalog_sink validates origin, allows optional identity_key, preserves 64-bit IDs, maps closed DataError.code, and enforces read_write", function()
            local ID_64 = "820982911946154508"
            local ID_64_CORRUPT = "820982911946154496"
            local ro_cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = "shpat_roSinkToken1234",
                access_mode = "read_only",
            }
            with_mocks(ro_cfg, function()
                error("read_only or mismatched sink must never make HTTP calls")
            end, function()
                -- Missing origin rejected with invalid_request
                local no_origin, no_err = sink.write({
                    idempotency_key = "sync-no-origin",
                    sink_op = "upsert",
                    config = { connection_id = "conn-ro" },
                    input = { title = "Missing Origin" },
                })
                test.is_nil(no_err)
                test.is_false(no_origin.success)
                test.eq(no_origin.error.code, "invalid_request")
                test.is_true(tostring(no_origin.error.message):find("origin", 1, true) ~= nil)

                -- Mismatched origin vs automation_ref.id rejected with invalid_request
                local bad_ref = sink.write({
                    idempotency_key = "sync-bad-ref",
                    origin = "auto-a",
                    automation_ref = { id = "auto-b" },
                    sink_op = "upsert",
                    config = { connection_id = "conn-ro" },
                    input = { title = "Mismatched Ref" },
                })
                test.is_false(bad_ref.success)
                test.eq(bad_ref.error.code, "invalid_request")

                -- Ambient component_id mismatch rejected with permission_denied
                local mis = sink.write({
                    idempotency_key = "sync-run-000",
                    origin = "automation-pim-sync",
                    sink_op = "upsert",
                    config = { connection_id = "conn-other" },
                    input = { title = "Mismatched" },
                }, { component_id = "conn-bound" })
                test.is_false(mis.success)
                test.eq(mis.error.code, "permission_denied")

                -- read_only refused even when identity_key is omitted
                local _, ro_err = sink.write({
                    idempotency_key = "sync-run-001",
                    origin = "automation-pim-sync",
                    sink_op = "upsert",
                    config = { connection_id = "conn-ro" },
                    input = { title = "Blocked Product" },
                })
                test.not_nil(ro_err)
                test.is_true(errors.is(ro_err, errors.PERMISSION_DENIED))
            end)

            -- Broken connection / endpoint_api config MUST map to invalid_config (scope=connection), NOT invalid_request (scope=item)
            for _, bad_case in ipairs({
                {
                    name = "blank access_token",
                    cfg = { shop_domain = "acme-store.myshopify.com", access_token = "", access_mode = "read_write" },
                },
                {
                    name = "invalid shop_domain",
                    cfg = { shop_domain = "evil.example.com", access_token = "test-token-rw-01", access_mode = "read_write" },
                },
                {
                    name = "invalid api_version",
                    cfg = { shop_domain = "acme-store.myshopify.com", access_token = "test-token-rw-01", api_version = "unstable", access_mode = "read_write" },
                },
            }) do
                with_mocks(bad_case.cfg, function()
                    error("broken connection config must never make HTTP calls")
                end, function()
                    local res, err = sink.write({
                        idempotency_key = "sync-broken-cfg",
                        origin = "automation-pim-sync",
                        sink_op = "upsert",
                        config = { connection_id = "conn-broken" },
                        input = { title = "Valid Item" },
                    })
                    test.is_nil(err, bad_case.name)
                    test.is_false(res.success, bad_case.name)
                    test.eq(res.error.code, "invalid_config", bad_case.name)
                    test.is_false(res.error.retriable, bad_case.name)
                    test.eq(res.error.scope, "connection", bad_case.name)
                end)
            end

            -- Malformed endpoint_api override MUST also map to invalid_config (scope=connection)
            do
                local orig_ep = url_guard._endpoints
                url_guard._endpoints = {
                    get = function() return "http://remote.example.com" end,
                }
                local ok, run_err = pcall(function()
                    with_mocks({
                        shop_domain = "acme-store.myshopify.com",
                        access_token = "test-token-rw-01",
                        access_mode = "read_write",
                    }, function()
                        error("malformed endpoint_api must never make HTTP calls")
                    end, function()
                        local res, err = sink.write({
                            idempotency_key = "sync-broken-ep",
                            origin = "automation-pim-sync",
                            sink_op = "upsert",
                            config = { connection_id = "conn-rw" },
                            input = { title = "Valid Item" },
                        })
                        test.is_nil(err)
                        test.is_false(res.success)
                        test.eq(res.error.code, "invalid_config")
                        test.is_false(res.error.retriable)
                        test.eq(res.error.scope, "connection")
                    end)
                end)
                url_guard._endpoints = orig_ep
                if not ok then error(run_err) end
            end

            local rw_cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = "shpat_rwSinkToken1234",
                access_mode = "read_write",
            }
            -- Empty 200 maps to canonical closed DataError.code = provider_unavailable
            with_mocks(rw_cfg, function()
                return { status_code = 200, body = "", headers = {} }, nil
            end, function()
                local empty_res, empty_err = sink.write({
                    idempotency_key = "sync-empty-200",
                    origin = "automation-pim-sync",
                    sink_op = "upsert",
                    config = { connection_id = "conn-rw" },
                    input = { title = "Empty Upstream" },
                })
                test.is_nil(empty_err)
                test.is_false(empty_res.success)
                test.eq(empty_res.error.code, "provider_unavailable")
                test.is_true(empty_res.error.retriable)
            end)

            local calls: { string } = {}
            local raw_put_bodies: { string } = {}
            with_mocks(rw_cfg, function(method: string, url: string, opts: any)
                calls[#calls + 1] = method .. " " .. url
                local payload = opts.body and json.decode(opts.body) or {}
                if method == "POST" and url:find("/products.json", 1, true) then
                    return json_reply(201, {
                        product = { id = ID_64, title = payload.product.title, updated_at = "2025-01-20T01:00:00Z" },
                    }), nil
                elseif method == "PUT" and url:find("/products/" .. ID_64 .. ".json", 1, true) then
                    raw_put_bodies[#raw_put_bodies + 1] = opts.body
                    return json_reply(200, {
                        product = {
                            id = ID_64,
                            title = payload.product.title or "Trail Jacket",
                            status = payload.product.status or "active",
                            updated_at = "2025-01-20T02:00:00Z",
                        },
                    }), nil
                end
                return json_reply(404, {}), nil
            end, function()
                local bad_res, bad_err = sink.write({ sink_op = "upsert", input = { title = "No keys" } })
                test.is_nil(bad_err)
                test.is_false(bad_res.success)
                test.eq(bad_res.error.code, "invalid_request")

                -- Create WITHOUT identity_key (optional by contract!) and valid origin
                local created, c_err = sink.write({
                    idempotency_key = "sync-create-55",
                    origin = "automation-pim-sync",
                    automation_ref = { id = "automation-pim-sync" },
                    sink_op = "upsert",
                    config = { connection_id = "conn-rw" },
                    input = { title = "Trail Jacket", vendor = "Acme", status = "draft" },
                })
                test.is_nil(c_err)
                test.is_true(created.success)
                test.eq(created.result, "created")
                test.eq(created.dest_ref.object_type, "product")
                test.eq(created.dest_ref.object_id, ID_64)
                test.eq(created.dest_version, "2025-01-20T01:00:00Z")

                -- Update via 64-bit dest_ref (identity_key omitted)
                local updated, u_err = sink.write({
                    idempotency_key = "sync-update-55",
                    origin = "automation-pim-sync",
                    sink_op = "upsert",
                    config = { connection_id = "conn-rw" },
                    dest_ref = { object_type = "product", object_id = ID_64 },
                    input = { title = "Trail Jacket v2", status = "active" },
                })
                test.is_nil(u_err)
                test.is_true(updated.success)
                test.eq(updated.result, "updated")
                test.eq(updated.dest_version, "2025-01-20T02:00:00Z")

                -- Invalid dest_ref.object_id MUST return invalid_request with 0 HTTP calls (never fall through to create_product)
                for _, bad_ref_id in ipairs({ "bad", { bad = true } } :: { any }) do
                    local inv_ref, inv_ref_err = sink.write({
                        idempotency_key = "sync-invalid-ref",
                        origin = "automation-pim-sync",
                        sink_op = "upsert",
                        config = { connection_id = "conn-rw" },
                        dest_ref = { object_type = "product", object_id = bad_ref_id },
                        input = { title = "Should Not Create" },
                    })
                    test.is_nil(inv_ref_err)
                    test.is_false(inv_ref.success)
                    test.eq(inv_ref.error.code, "invalid_request")
                    test.eq(inv_ref.error.scope, "item")
                end

                -- Item validation errors from service.create_product / service.update_product MUST return structured DataError
                local missing_title, mt_err = sink.write({
                    idempotency_key = "sync-missing-title",
                    origin = "automation-pim-sync",
                    sink_op = "upsert",
                    config = { connection_id = "conn-rw" },
                    input = { vendor = "Acme" },
                })
                test.is_nil(mt_err)
                test.is_false(missing_title.success)
                test.eq(missing_title.error.code, "invalid_request")
                test.is_false(missing_title.error.retriable)
                test.eq(missing_title.error.scope, "item")

                local empty_upd, eu_err = sink.write({
                    idempotency_key = "sync-empty-update",
                    origin = "automation-pim-sync",
                    sink_op = "upsert",
                    config = { connection_id = "conn-rw" },
                    dest_ref = { object_type = "product", object_id = ID_64 },
                    input = {},
                })
                test.is_nil(eu_err)
                test.is_false(empty_upd.success)
                test.eq(empty_upd.error.code, "invalid_request")
                test.is_false(empty_upd.error.retriable)
                test.eq(empty_upd.error.scope, "item")

                local bad_status, bs_err = sink.write({
                    idempotency_key = "sync-bad-status",
                    origin = "automation-pim-sync",
                    sink_op = "upsert",
                    config = { connection_id = "conn-rw" },
                    input = { title = "Bad Status Product", status = "bogus" },
                })
                test.is_nil(bs_err)
                test.is_false(bad_status.success)
                test.eq(bad_status.error.code, "invalid_request")
                test.is_false(bad_status.error.retriable)
                test.eq(bad_status.error.scope, "item")

                -- Update via exact 64-bit lua.LInteger dest_ref.object_id (decoded from JSON)
                local decoded_int64 = assert(json.decode('{"id":820982911946154508}'))
                local updated_num, un_err = sink.write({
                    idempotency_key = "sync-update-int64-55",
                    origin = "automation-pim-sync",
                    sink_op = "upsert",
                    config = { connection_id = "conn-rw" },
                    dest_ref = { object_type = "product", object_id = decoded_int64.id },
                    input = { title = "Trail Jacket Int64", status = "active" },
                })
                test.is_nil(un_err)
                test.is_true(updated_num.success)
                test.eq(updated_num.result, "updated")
                test.eq(updated_num.dest_ref.object_id, ID_64)

                -- Archive on delete with 64-bit dest_ref
                local deleted, d_err = sink.write({
                    identity_key = "pim-item-55",
                    idempotency_key = "sync-delete-55",
                    origin = "automation-pim-sync",
                    sink_op = "delete",
                    config = { connection_id = "conn-rw" },
                    dest_ref = { object_type = "product", object_id = ID_64 },
                    input = {},
                })
                test.is_nil(d_err)
                test.is_true(deleted.success)
                test.eq(deleted.result, "deleted")
                test.eq(deleted.dest_ref.object_id, ID_64)
            end)
            test.eq(#calls, 4)
            test.eq(#raw_put_bodies, 3)
            for _, body in ipairs(raw_put_bodies) do
                test.is_true(body:find('"id":' .. ID_64, 1, true) ~= nil, body)
                test.is_nil(body:find(ID_64_CORRUPT, 1, true))
            end
        end)

        local store_cfg = {
            shop_domain = "acme-store.myshopify.com",
            access_token = "shpat_conformance123456",
            access_mode = "read_write",
        }

        test.it("declares no cleanup listing where Shopify hides older orders", function()
            for _, name in ipairs({ "orders", "sales_summary" }) do
                local port = assert(registry.get("kickside.shopify.source:" .. name))
                test.is_nil(port.data.reconcile, name)
                test.is_nil(registry.get("kickside.shopify.source:pull_" .. name .. "_keys"), name)
            end
        end)

        test.it("lists products and inventory levels for reconcile without filters", function()
            local urls: { string } = {}
            with_mocks(store_cfg, function(_method: string, url: string, _opts: any)
                urls[#urls + 1] = url
                if url:find("/products.json", 1, true) then return json_reply(200, { products = {} }), nil end
                if url:find("/locations.json", 1, true) then return json_reply(200, { locations = { { id = 7001 }, { id = 7002 } } }), nil end
                return json_reply(200, { inventory_levels = {} }), nil
            end, function()
                pull_core.pull_keys("products", { config = {
                    connection_id = "conn-1", status = "active", vendor = "Acme", product_type = "Toy",
                    updated_at_min = "2026-01-01T00:00:00Z",
                } })
                pull_core.pull_keys("inventory_levels", { config = {
                    connection_id = "conn-1", location_ids = "7001", inventory_item_ids = "9001",
                    updated_at_min = "2026-01-01T00:00:00Z",
                } })
            end)
            test.is_true(urls[1]:find("/products.json?limit=100", 1, true) ~= nil)
            test.is_nil((urls[1]:find("&", 1, true)))
            test.is_true(urls[#urls]:find("location_ids=7001%2C7002", 1, true) ~= nil)
            test.is_nil((urls[#urls]:find("inventory_item_ids", 1, true)))
            test.is_nil((urls[#urls]:find("updated_at_min", 1, true)))
        end)

        test.it("reads inventory levels of every location beyond the 50 Shopify accepts per request", function()
            local locations: { any } = {}
            for i = 1, 120 do locations[#locations + 1] = { id = 7000 + i } end
            local requested: { [string]: boolean } = {}
            with_mocks(store_cfg, function(_method: string, url: string, _opts: any)
                if url:find("/locations.json", 1, true) then return json_reply(200, { locations = locations }), nil end
                local page_info = url:match("page_info=([^&]+)")
                if page_info then
                    return json_reply(200, { inventory_levels = {} }), nil
                end
                local ids = assert(url:match("location_ids=([^&]+)"))
                local count = 0
                for id in ids:gsub("%%2C", ","):gmatch("[^,]+") do
                    requested[id] = true
                    count = count + 1
                end
                test.is_true(count <= 50)
                local headers: { [string]: string }? = nil
                if ids:find("7001", 1, true) then
                    headers = { Link = '<https://acme-store.myshopify.com/admin/api/2026-10/inventory_levels.json?limit=100&page_info=second>; rel="next"' }
                end
                return json_reply(200, { inventory_levels = {} }, headers), nil
            end, function()
                local cursor: any = nil
                local pages = 0
                repeat
                    local page = pull_core.pull("inventory_levels", { cursor = cursor, config = { connection_id = "conn-1" } })
                    test.is_true(page.success)
                    cursor = page.next_cursor
                    pages = pages + 1
                until page.has_more ~= true or pages > 10
                test.eq(pages, 4)
            end)
            local total = 0
            for _ in pairs(requested) do total = total + 1 end
            test.eq(total, 120)
        end)

        test.it("discovers collections past the first page", function()
            with_mocks(store_cfg, function(_method: string, url: string, _opts: any)
                if url:find("/custom_collections.json", 1, true) then
                    if url:find("page_info=next2", 1, true) then
                        return json_reply(200, { custom_collections = { { id = 52, title = "Second" } } }), nil
                    end
                    return json_reply(200, { custom_collections = { { id = 51, title = "First" } } }, {
                        Link = '<https://acme-store.myshopify.com/admin/api/2026-10/custom_collections.json?limit=250&page_info=next2>; rel="next"',
                    }), nil
                end
                return json_reply(200, { smart_collections = {} }), nil
            end, function()
                local res = assert(service.discover_resources("conn-1", { type = "collection" }))
                test.eq(#res.resources, 2)
            end)
        end)

        test.it("reports an unanswered stock or product write as not retryable", function()
            local reply: any = nil
            with_mocks(store_cfg, function(method: string, _url: string, _opts: any)
                test.eq(method, "POST")
                if reply then return reply, nil end
                return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "connection reset" })
            end, function()
                local writes = {
                    function() return service.adjust_inventory("conn-1", { location_id = "7001", inventory_item_id = "9001", available_adjustment = 5, confirm = true }) end,
                    function() return service.create_product("conn-1", { title = "Widget" }) end,
                    function() return service.create_fulfillment("conn-1", { fulfillment_order_id = "5001" }) end,
                }
                for _, write in ipairs(writes) do
                    reply = nil
                    local _, err = write()
                    test.not_nil(err)
                    test.is_false((err :: any):retryable())
                    for _, answer in ipairs({
                        { status_code = 502, body = "bad gateway", headers = {} },
                        { status_code = 201, body = "", headers = {} },
                        json_reply(201, {}),
                    }) do
                        reply = answer
                        local res = assert(write())
                        test.is_false(res.success)
                        test.is_false(res.retryable)
                    end
                end

                -- The at-most-once sink keeps an unanswered create as possibly sent.
                reply = nil
                local out, err = sink.write({
                    origin = "auto-1", idempotency_key = "idem-unanswered", sink_op = "upsert",
                    config = { connection_id = "conn-1" }, input = { title = "Widget" },
                })
                test.is_nil(err)
                test.is_false(out.success)
                test.eq(out.error.code, "provider_unavailable")
                test.is_true(out.error.retriable)
            end)
        end)

        test.it("rejects the cancel reason Shopify does not accept", function()
            local calls = 0
            with_mocks(store_cfg, function(_method: string, _url: string, _opts: any)
                calls = calls + 1
                return json_reply(200, { order = { id = 3001, currency = "USD" } }), nil
            end, function()
                local _, err = service.cancel_order("conn-1", { order_id = "3001", reason = "staff", confirm = true, idempotency_key = "cancel-staff-1" })
                test.not_nil(err)
                test.is_true(errors.is(err, errors.INVALID))
            end)
            test.eq(calls, 0)
        end)

        test.it("records a 429 window in the shared connection capacity", function()
            local calls = 0
            with_mocks(store_cfg, function(_method: string, _url: string, _opts: any)
                calls = calls + 1
                return json_reply(429, { errors = "Exceeded 2 calls per second" }, { ["Retry-After"] = "30" }), nil
            end, function()
                local request = { config = { connection_id = "conn-capacity-1" } }
                local first = pull_core.pull("products", request)
                test.eq(first.error.code, "rate_limited")
                local second, err = pull_core.pull("products", request)
                test.is_nil(second)
                test.is_true(errors.is(err, errors.RATE_LIMITED))
                test.eq((err :: any):details().scope, "capacity")
            end)
            test.eq(calls, 1)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
