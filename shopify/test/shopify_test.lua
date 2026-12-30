-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive unit & integration tests for kickside/shopify client service:
-- all 16 contract methods, canonical test_connection details, single-load
-- discover_resources with type/q/limit & strict keys, fail-closed 2xx parsing,
-- redirect denial, transient error preservation, strict input type validation,
-- Link pagination, per-currency sales summary, read_only enforcement,
-- confirm=true + idempotency_key + max_refund_amount ceiling, 5xx redaction,
-- and constant-time Base64 HMAC-SHA256 (including RFC 4231 test vector).

local test = require("test")
local json = require("json")
local hash = require("hash")
local base64 = require("base64")
local api = require("api")
local capacity_http = require("capacity_http")
local service = require("service")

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

local function with_mocks(cfg: any, handler: (string, string, any) -> (any?, error?), fn: () -> (), cmp_err: error?)
    local orig_cmp = service._component
    local orig_http = api._http
    local orig_capacity = api._capacity
    api._capacity = memory_capacity()
    local load_calls = 0
    service._component = {
        ACCESS = { READ = 1, WRITE = 2 },
        get_runtime_context = function(_id: string, _mask: number): (any?, error?)
            load_calls = load_calls + 1
            if cmp_err then return nil, cmp_err end
            return cfg, nil
        end,
    }
    api._http = {
        request = function(method: string, url: string, opts: any): (any?, error?)
            return handler(method, url, opts)
        end,
    }
    local ok, err = pcall(fn, function(): number return load_calls end)
    service._component = orig_cmp
    api._http = orig_http
    api._capacity = orig_capacity
    if not ok then error(err) end
end

local function json_reply(status: number, body_tbl: any, headers: { [string]: string }?): any
    local encoded = body_tbl ~= nil and json.encode(body_tbl) or ""
    return { status_code = status, body = encoded, headers = headers or {} }
end

local function define_tests()
    test.describe("shopify client service and guardrails", function()
        test.it("runs test_connection (canonical details), get_shop, and discover_resources (single load, type/q/limit, strict keys)", function()
            local cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = "shpat_testToken1234567890",
                api_version = "2025-01",
                access_mode = "read_only",
                max_refund_amount = "500",
                timeout_seconds = "20",
            }
            local seen_urls: { string } = {}
            with_mocks(cfg, function(method: string, url: string, opts: any)
                seen_urls[#seen_urls + 1] = method .. " " .. url
                test.eq(opts.headers["X-Shopify-Access-Token"], cfg.access_token)
                if url:find("/shop.json", 1, true) then
                    return json_reply(200, {
                        shop = {
                            id = 1001,
                            name = "Acme Store",
                            domain = "acme.example.com",
                            myshopify_domain = "acme-store.myshopify.com",
                            currency = "USD",
                            plan_name = "shopify_plus",
                            iana_timezone = "America/New_York",
                        },
                    }), nil
                elseif url:find("/locations.json", 1, true) then
                    return json_reply(200, {
                        locations = {
                            { id = 7001, name = "Main Warehouse", active = true, country_code = "US" },
                        },
                    }), nil
                elseif url:find("/custom_collections.json", 1, true) then
                    return json_reply(200, {
                        custom_collections = {
                            { id = 8001, title = "Featured Gear", handle = "featured" },
                        },
                    }), nil
                elseif url:find("/smart_collections.json", 1, true) then
                    return json_reply(200, {
                        smart_collections = {
                            { id = 8002, title = "On Sale", handle = "on-sale" },
                        },
                    }), nil
                end
                return json_reply(404, { errors = "not found" }), nil
            end, function(get_loads)
                local tc, tc_err = service.test_connection("conn-1")
                test.is_nil(tc_err)
                test.is_true(tc.success)
                test.eq(type(tc.details), "table")
                test.eq(tc.details.shop.name, "Acme Store")
                test.eq(tc.details.shop.currency, "USD")
                test.eq(tc.details.access_mode, "read_only")
                test.eq(tc.details.max_refund_amount, 500)

                local sh, sh_err = service.get_shop("conn-1", {})
                test.is_nil(sh_err)
                test.eq(sh.shop.id, "1001")

                local before = get_loads()
                local disc, d_err = service.discover_resources("conn-1", {})
                test.is_nil(d_err)
                test.eq(get_loads() - before, 1, "discover_resources must load connection exactly once")
                test.is_true(disc.success)
                test.eq(#disc.resources, 3)
                test.eq(disc.resources[1].type, "shopify_location")
                test.eq(disc.resources[2].type, "shopify_collection")
                test.eq(disc.resources[3].collection_kind, "smart")

                local allowed_keys = { success = true, resources = true, next_cursor = true, error = true }
                for k, _ in pairs(disc) do
                    test.is_true(allowed_keys[k] == true, "undeclared discover_resources key: " .. tostring(k))
                end

                -- Filter by type, q, and limit
                local filtered, f_err = service.discover_resources("conn-1", { type = "collection", q = "featured", limit = 1 })
                test.is_nil(f_err)
                test.is_true(filtered.success)
                test.eq(#filtered.resources, 1)
                test.eq(filtered.resources[1].id, "8001")

                local unk, u_err = service.discover_resources("conn-1", { type = "nonexistent" })
                test.is_nil(u_err)
                test.is_true(unk.success)
                test.eq(#unk.resources, 0)
            end)
            test.eq(seen_urls[1], "GET https://acme-store.myshopify.com/admin/api/2025-01/shop.json")
        end)

        test.it("discover_resources handles partial 403 gracefully and fails cleanly when all probes fail", function()
            local cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = "shpat_discToken12345678",
                access_mode = "read_only",
            }
            -- Partial 403 (locations succeed, collections 403) -> success with locations
            with_mocks(cfg, function(_m: string, url: string)
                if url:find("/locations.json", 1, true) then
                    return json_reply(200, { locations = { { id = 7001, name = "HQ", active = true } } }), nil
                end
                return json_reply(403, { errors = "forbidden" }), nil
            end, function()
                local res, err = service.discover_resources("conn-1", {})
                test.is_nil(err)
                test.is_true(res.success)
                test.eq(#res.resources, 1)
            end)

            -- All probes 403 -> clean failure
            with_mocks(cfg, function()
                return json_reply(403, { errors = "forbidden" }), nil
            end, function()
                local res, err = service.discover_resources("conn-1", {})
                test.is_nil(err)
                test.is_false(res.success)
                test.is_true(tostring(res.error):find("403", 1, true) ~= nil)
            end)

            -- Locations 200 + collections 500 -> MUST fail closed (only 403 degrades gracefully)
            with_mocks(cfg, function(_method: string, url: string)
                if url:find("/locations.json", 1, true) then
                    return json_reply(200, { locations = { { id = 7001, name = "HQ", active = true } } }), nil
                end
                return json_reply(500, { errors = "internal server error" }), nil
            end, function()
                local res, err = service.discover_resources("conn-1", {})
                test.is_nil(err)
                test.is_false(res.success)
                test.not_nil(res.error)
            end)

            -- Malformed HTTP 200 /locations.json + healthy HTTP 200 collections -> MUST fail closed
            with_mocks(cfg, function(_method: string, url: string)
                if url:find("/locations.json", 1, true) then
                    return json_reply(200, { wrong_key = {} }), nil
                elseif url:find("/custom_collections.json", 1, true) then
                    return json_reply(200, { custom_collections = { { id = 9001, title = "Featured" } } }), nil
                elseif url:find("/smart_collections.json", 1, true) then
                    return json_reply(200, { smart_collections = {} }), nil
                end
                return json_reply(404, {}), nil
            end, function()
                local res, err = service.discover_resources("conn-1", {})
                test.is_nil(err)
                test.is_false(res.success)
                test.not_nil(res.error)
            end)
        end)

        test.it("fails closed on empty 200/204, malformed JSON, non-object JSON, wrong-shape JSON, and redirects", function()
            local cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = "test-token-fail-closed",
                access_mode = "read_only",
            }
            -- Empty 200 & 204
            for _, code in ipairs({ 200, 204 }) do
                with_mocks(cfg, function()
                    return { status_code = code, body = "", headers = {} }, nil
                end, function()
                    local res, err = service.list_orders("conn-1", {})
                    test.is_nil(err)
                    test.is_false(res.success)
                    test.eq(res.error_code, "invalid_response")
                    test.is_true(res.retryable)

                    local tc, tc_err = service.test_connection("conn-1")
                    test.is_nil(tc_err)
                    test.is_false(tc.success)
                end)
            end

            -- Malformed HTML 200 proxy page
            with_mocks(cfg, function()
                return { status_code = 200, body = "<html>maintenance</html>", headers = {} }, nil
            end, function()
                local res, err = service.list_products("conn-1", {})
                test.is_nil(err)
                test.is_false(res.success)
                test.eq(res.error_code, "invalid_response")
                test.is_true(res.retryable)
            end)

            -- JSON scalar ("null") 200
            with_mocks(cfg, function()
                return { status_code = 200, body = "null", headers = {} }, nil
            end, function()
                local res, err = service.get_shop("conn-1", {})
                test.is_nil(err)
                test.is_false(res.success)
                test.eq(res.error_code, "invalid_response")
                test.is_true(res.retryable)
            end)

            -- Wrong-shape JSON: orders is an object instead of an array, or missing key
            with_mocks(cfg, function()
                return json_reply(200, { orders = { unexpected = true } }), nil
            end, function()
                local res, err = service.list_orders("conn-1", {})
                test.is_nil(err)
                test.is_false(res.success)
                test.eq(res.error_code, "invalid_response")
                test.is_true(res.retryable)
            end)

            -- Wrong-shape single object: missing required id
            with_mocks(cfg, function()
                return json_reply(200, { product = { title = "Missing ID" } }), nil
            end, function()
                local res, err = service.get_product("conn-1", { product_id = "5001" })
                test.is_nil(err)
                test.is_false(res.success)
                test.eq(res.error_code, "invalid_response")
                test.is_true(res.retryable)
            end)

            -- 3xx redirect rejected with PERMISSION_DENIED
            with_mocks(cfg, function()
                return { status_code = 302, body = "", headers = { Location = "https://evil.example/steal" } }, nil
            end, function()
                local _, err = service.get_shop("conn-1", {})
                test.not_nil(err)
                test.is_true(errors.is(err, errors.PERMISSION_DENIED))
            end)

            -- Cross-origin reply.url rejected with PERMISSION_DENIED
            with_mocks(cfg, function()
                return { status_code = 200, url = "https://evil.example/admin/api/2025-01/shop.json", body = '{"shop":{"id":1}}', headers = {} }, nil
            end, function()
                local _, err = service.get_shop("conn-1", {})
                test.not_nil(err)
                test.is_true(errors.is(err, errors.PERMISSION_DENIED))
            end)
        end)

        test.it("preserves transient UNAVAILABLE/INTERNAL errors in load_connection while mapping PERMISSION_DENIED to NOT_FOUND", function()
            with_mocks(nil, function() error("must not call HTTP") end, function()
                local _, err = service.get_shop("conn-1", {})
                test.not_nil(err)
                test.is_true(errors.is(err, errors.UNAVAILABLE))
            end, errors.new({ kind = errors.UNAVAILABLE, message = "transient raft timeout" }))

            with_mocks(nil, function() error("must not call HTTP") end, function()
                local _, err = service.get_shop("conn-1", {})
                test.not_nil(err)
                test.is_true(errors.is(err, errors.NOT_FOUND))
            end, errors.new({ kind = errors.PERMISSION_DENIED, message = "no ACL" }))
        end)

        test.it("reads products, inventory levels (auto-locations), orders, customers, and Link pagination", function()
            local cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = "shpat_readToken99999999",
                access_mode = "read_only",
            }
            with_mocks(cfg, function(_method: string, url: string, _opts: any)
                if url:find("/products.json", 1, true) then
                    return json_reply(200, {
                        products = {
                            {
                                id = 5001,
                                title = "Trail Runner",
                                vendor = "Acme",
                                status = "active",
                                variants = { { id = 6001, sku = "TR-01", price = "120.00", inventory_item_id = 9001, inventory_quantity = 14 } },
                            },
                        },
                    }, {
                        Link = '<https://acme-store.myshopify.com/admin/api/2025-01/products.json?limit=50&page_info=nextCursorABC123>; rel="next"',
                    }), nil
                elseif url:find("/products/5001.json", 1, true) then
                    return json_reply(200, { product = { id = 5001, title = "Trail Runner", status = "active", variants = {} } }), nil
                elseif url:find("/locations.json", 1, true) then
                    return json_reply(200, { locations = { { id = 7001, name = "HQ" } } }), nil
                elseif url:find("/inventory_levels.json", 1, true) then
                    test.is_true(url:find("location_ids=7001", 1, true) ~= nil)
                    return json_reply(200, {
                        inventory_levels = {
                            { location_id = 7001, inventory_item_id = 9001, available = 14, updated_at = "2025-01-15T10:00:00Z" },
                        },
                    }), nil
                elseif url:find("/orders.json", 1, true) then
                    return json_reply(200, {
                        orders = {
                            { id = 3001, name = "#1001", currency = "USD", total_price = "120.00", financial_status = "paid" },
                        },
                    }), nil
                elseif url:find("/orders/3001.json", 1, true) then
                    return json_reply(200, {
                        order = { id = 3001, name = "#1001", currency = "USD", total_price = "120.00", financial_status = "paid", tags = "vip" },
                    }), nil
                elseif url:find("/customers/search.json", 1, true) then
                    return json_reply(200, {
                        customers = { { id = 4001, email = "alice@example.com", first_name = "Alice", orders_count = 3, total_spent = "360.00" } },
                    }), nil
                elseif url:find("/customers/4001.json", 1, true) then
                    return json_reply(200, {
                        customer = { id = 4001, email = "alice@example.com", first_name = "Alice" },
                    }), nil
                end
                return json_reply(404, { errors = "unexpected " .. url }), nil
            end, function()
                local prods, p_err = service.list_products("conn-1", { limit = 50, status = "active" })
                test.is_nil(p_err)
                test.eq(#prods.products, 1)
                test.eq(prods.products[1].id, "5001")
                test.eq(prods.next_page_info, "nextCursorABC123")

                local prod, gp_err = service.get_product("conn-1", { product_id = "5001" })
                test.is_nil(gp_err)
                test.eq(prod.product.title, "Trail Runner")

                local inv, i_err = service.list_inventory_levels("conn-1", {})
                test.is_nil(i_err)
                test.eq(#inv.inventory_levels, 1)
                test.eq(inv.inventory_levels[1].id, "7001:9001")
                test.eq(inv.inventory_levels[1].available, 14)

                local ords, o_err = service.list_orders("conn-1", { status = "any" })
                test.is_nil(o_err)
                test.eq(#ords.orders, 1)
                test.eq(ords.orders[1].name, "#1001")

                local ord, go_err = service.get_order("conn-1", { order_id = "3001" })
                test.is_nil(go_err)
                test.eq(ord.order.tags, "vip")

                local custs, c_err = service.list_customers("conn-1", { query = "alice@example.com" })
                test.is_nil(c_err)
                test.eq(#custs.customers, 1)
                test.eq(custs.customers[1].id, "4001")

                local cust, gc_err = service.get_customer("conn-1", { customer_id = "4001" })
                test.is_nil(gc_err)
                test.eq(cust.customer.email, "alice@example.com")
            end)
        end)

        test.it("rejects wrong-typed inputs strictly instead of silently dropping them", function()
            local cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = "shpat_typeCheck123456",
                access_mode = "read_write",
            }
            local http_calls = 0
            with_mocks(cfg, function()
                http_calls = http_calls + 1
                return json_reply(200, {}), nil
            end, function()
                local _, e1 = service.list_products("conn-rw", { limit = "bad" })
                local _, e2 = service.list_products("conn-rw", { vendor = 123 })
                local _, e3 = service.list_orders("conn-rw", { status = "bogus" })
                local _, e4 = service.update_product("conn-rw", { product_id = "5001", title = 123 })
                local _, e5 = service.update_product("conn-rw", { product_id = "5001", variants = { not_array = true } })
                local _, e6 = service.create_fulfillment("conn-rw", { fulfillment_order_id = "1", notify_customer = "yes" })
                local _, e7 = service.add_order_note_tags("conn-rw", { order_id = "3001", tags = 999 })
                local _, e8 = service.cancel_order("conn-rw", { order_id = "3001", restock = "yes", confirm = true, idempotency_key = "cancel-type-test-1" })
                local _, e9 = service.adjust_inventory("conn-rw", { location_id = "7001", inventory_item_id = "9001", available_adjustment = 5 })

                for idx, err in ipairs({ e1, e2, e3, e4, e5, e6, e7, e8, e9 }) do
                    test.not_nil(err, "expected INVALID for case #" .. tostring(idx))
                    test.is_true(errors.is(err, errors.INVALID), "expected INVALID kind for case #" .. tostring(idx))
                end
            end)
            test.eq(http_calls, 0)
        end)

        test.it("computes strictly per-currency sales summary without mixing USD and EUR", function()
            local cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = "shpat_salesToken123456",
                access_mode = "read_only",
            }
            with_mocks(cfg, function(_method: string, _url: string, _opts: any)
                return json_reply(200, {
                    orders = {
                        {
                            id = 1,
                            currency = "USD",
                            total_price = "100.00",
                            total_discounts = "10.00",
                            total_tax = "8.00",
                            financial_status = "partially_refunded",
                            line_items = { { quantity = 2 } },
                            refunds = {
                                {
                                    transactions = {
                                        { kind = "refund", status = "success", amount = "25.00", currency = "USD" },
                                        -- Cross-currency refund transaction MUST NEVER be summed into USD bucket
                                        { kind = "refund", status = "success", amount = "40.00", currency = "EUR" },
                                    },
                                },
                            },
                        },
                        {
                            id = 2,
                            currency = "USD",
                            total_price = "50.00",
                            total_discounts = "0.00",
                            total_tax = "4.00",
                            financial_status = "paid",
                            line_items = { { quantity = 1 } },
                            refunds = {},
                        },
                        {
                            id = 3,
                            currency = "USD",
                            total_price = "200.00",
                            financial_status = "voided",
                            cancelled_at = "2025-01-10T00:00:00Z",
                            line_items = { { quantity = 5 } },
                        },
                        {
                            id = 4,
                            currency = "EUR",
                            total_price = "80.50",
                            total_discounts = "5.50",
                            total_tax = "12.00",
                            financial_status = "paid",
                            line_items = { { quantity = 3 } },
                            refunds = {},
                        },
                    },
                }), nil
            end, function()
                local res, err = service.get_sales_summary("conn-1", {})
                test.is_nil(err)
                test.is_true(res.success)
                test.eq(res.total_orders, 4)
                test.eq(#res.currencies, 2)

                local eur = res.currencies[1]
                local usd = res.currencies[2]
                test.eq(eur.currency, "EUR")
                test.eq(eur.gross_sales, 80.5)
                test.eq(eur.net_sales, 80.5)
                test.eq(eur.units_sold, 3)

                test.eq(usd.currency, "USD")
                test.eq(usd.order_count, 3)
                test.eq(usd.paid_order_count, 2)
                test.eq(usd.cancelled_order_count, 1)
                test.eq(usd.gross_sales, 150)
                test.eq(usd.refunded_total, 25)
                test.eq(usd.net_sales, 125)
                test.eq(usd.average_order_value, 62.5)
                test.eq(usd.units_sold, 3)
            end)
        end)

        test.it("refuses all 6 write operations on read_only connections with zero HTTP calls", function()
            local cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = "shpat_roToken12345678",
                access_mode = "read_only",
            }
            local http_calls = 0
            with_mocks(cfg, function()
                http_calls = http_calls + 1
                return json_reply(200, {}), nil
            end, function()
                local _, e1 = service.update_product("conn-ro", { product_id = "1", title = "X" })
                local _, e2 = service.adjust_inventory("conn-ro", { location_id = "1", inventory_item_id = "2", available_adjustment = 5, confirm = true })
                local _, e3 = service.create_fulfillment("conn-ro", { fulfillment_order_id = "1" })
                local _, e4 = service.add_order_note_tags("conn-ro", { order_id = "1", note = "hi" })
                local _, e5 = service.cancel_order("conn-ro", { order_id = "1", confirm = true, idempotency_key = "cancel-key-0001" })
                local _, e6 = service.create_refund("conn-ro", { order_id = "1", amount = 10, confirm = true, idempotency_key = "refund-key-0001" })

                for _, err in ipairs({ e1, e2, e3, e4, e5, e6 }) do
                    test.not_nil(err)
                    test.is_true(errors.is(err, errors.PERMISSION_DENIED))
                end
            end)
            test.eq(http_calls, 0)
        end)

        test.it("executes update_product, adjust_inventory (confirm=true), create_fulfillment (auto lookup), and add_order_note_tags (merges tags)", function()
            local cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = "shpat_rwToken12345678",
                access_mode = "read_write",
            }
            local captured_bodies: { [string]: any } = {}
            with_mocks(cfg, function(method: string, url: string, opts: any)
                local decoded = opts.body and json.decode(opts.body) or nil
                if method == "PUT" and url:find("/products/5001.json", 1, true) then
                    captured_bodies.update_product = decoded
                    return json_reply(200, { product = { id = 5001, title = decoded.product.title, status = "active" } }), nil
                elseif method == "POST" and url:find("/inventory_levels/adjust.json", 1, true) then
                    captured_bodies.adjust_inventory = decoded
                    return json_reply(200, { inventory_level = { location_id = 7001, inventory_item_id = 9001, available = 19 } }), nil
                elseif method == "GET" and url:find("/orders/3001/fulfillment_orders.json", 1, true) then
                    return json_reply(200, { fulfillment_orders = { { id = 88001, status = "open" } } }), nil
                elseif method == "POST" and url:find("/fulfillments.json", 1, true) then
                    captured_bodies.create_fulfillment = decoded
                    return json_reply(201, { fulfillment = { id = 99001, status = "success" } }), nil
                elseif method == "GET" and url:find("/orders/3001.json", 1, true) then
                    return json_reply(200, { order = { id = 3001, tags = "vip, priority", note = "Existing note" } }), nil
                elseif method == "PUT" and url:find("/orders/3001.json", 1, true) then
                    captured_bodies.add_order_note_tags = decoded
                    return json_reply(200, { order = { id = 3001, tags = decoded.order.tags, note = decoded.order.note } }), nil
                end
                return json_reply(404, { errors = "unexpected " .. method .. " " .. url }), nil
            end, function()
                local u, u_err = service.update_product("conn-rw", { product_id = "5001", title = "Trail Runner Pro" })
                test.is_nil(u_err)
                test.eq(u.product.title, "Trail Runner Pro")

                local a, a_err = service.adjust_inventory("conn-rw", {
                    location_id = "7001",
                    inventory_item_id = "9001",
                    available_adjustment = 5,
                    confirm = true,
                })
                test.is_nil(a_err)
                test.eq(a.inventory_level.available, 19)

                local f, f_err = service.create_fulfillment("conn-rw", {
                    order_id = "3001",
                    tracking_number = "1Z999AA10123456784",
                    tracking_company = "UPS",
                    notify_customer = true,
                })
                test.is_nil(f_err)
                test.eq(f.fulfillment.id, 99001)
                test.eq(captured_bodies.create_fulfillment.fulfillment.line_items_by_fulfillment_order[1].fulfillment_order_id, 88001)

                local t, t_err = service.add_order_note_tags("conn-rw", {
                    order_id = "3001",
                    tags = { "priority", "shipped-express" },
                    note = "Packed by ops",
                    append_note = true,
                })
                test.is_nil(t_err)
                test.eq(t.order.tags, "vip, priority, shipped-express")
                test.eq(t.order.note, "Existing note\nPacked by ops")
            end)
        end)

        test.it("enforces confirm=true, idempotency_key, pre-flight REST dedup, currency parity, and max_refund_amount ceiling on cancel_order and create_refund", function()
            local cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = "shpat_rwRefundToken1234",
                access_mode = "read_write",
                max_refund_amount = "250",
            }
            local post_refunds_called = 0
            local post_cancel_called = 0
            local existing_refunds: { any } = {}
            local order_cancelled_at: string? = nil
            local captured_refund_note: string? = nil

            with_mocks(cfg, function(method: string, url: string, opts: any)
                -- Shopify Admin REST ignores HTTP Idempotency-Key; never send a fake header
                test.is_nil(opts.headers["Idempotency-Key"])
                if method == "GET" and url:find("/orders/3001/refunds.json", 1, true) then
                    return json_reply(200, { refunds = existing_refunds }), nil
                elseif method == "GET" and url:find("/orders/3001.json", 1, true) then
                    return json_reply(200, {
                        order = {
                            id = 3001,
                            currency = "USD",
                            cancelled_at = order_cancelled_at,
                            cancel_reason = order_cancelled_at and "customer" or nil,
                        },
                    }), nil
                elseif method == "POST" and url:find("/refunds/calculate.json", 1, true) then
                    return json_reply(200, {
                        refund = {
                            transactions = { { parent_id = 111, amount = "300.00", kind = "suggested_refund", gateway = "shopify_payments" } },
                        },
                    }), nil
                elseif method == "POST" and url:find("/refunds.json", 1, true) then
                    post_refunds_called = post_refunds_called + 1
                    local decoded = json.decode(opts.body)
                    captured_refund_note = decoded.refund.note
                    local created = { id = 77001, order_id = 3001, note = decoded.refund.note }
                    existing_refunds[#existing_refunds + 1] = created
                    return json_reply(201, { refund = created }), nil
                elseif method == "POST" and url:find("/cancel.json", 1, true) then
                    post_cancel_called = post_cancel_called + 1
                    order_cancelled_at = "2025-01-16T12:00:00Z"
                    return json_reply(200, { order = { id = 3001, currency = "USD", cancelled_at = order_cancelled_at, cancel_reason = "customer" } }), nil
                end
                return json_reply(404, {}), nil
            end, function()
                local _, no_conf = service.cancel_order("conn-rw", { order_id = "3001", confirm = false, idempotency_key = "cancel-order-3001-a" })
                test.not_nil(no_conf)
                test.is_true(errors.is(no_conf, errors.INVALID))

                local _, no_key = service.create_refund("conn-rw", { order_id = "3001", amount = 50, confirm = true })
                test.not_nil(no_key)
                test.is_true(errors.is(no_key, errors.INVALID))

                -- Cross-currency refund rejected against order.currency (USD vs EUR)
                local _, bad_cur = service.create_refund("conn-rw", {
                    order_id = "3001",
                    amount = 50,
                    currency = "EUR",
                    confirm = true,
                    idempotency_key = "refund-bad-currency-1",
                })
                test.not_nil(bad_cur)
                test.is_true(errors.is(bad_cur, errors.INVALID))
                test.is_true(tostring(bad_cur):find("currency", 1, true) ~= nil)

                -- Cross-currency cancel rejected against order.currency (USD vs EUR)
                local _, bad_can_cur = service.cancel_order("conn-rw", {
                    order_id = "3001",
                    amount = 50,
                    currency = "EUR",
                    confirm = true,
                    idempotency_key = "cancel-bad-currency-1",
                })
                test.not_nil(bad_can_cur)
                test.is_true(errors.is(bad_can_cur, errors.INVALID))
                test.eq(post_cancel_called, 0)

                local _, over_explicit = service.create_refund("conn-rw", {
                    order_id = "3001",
                    amount = 250.01,
                    confirm = true,
                    idempotency_key = "refund-over-limit-1",
                })
                test.not_nil(over_explicit)
                test.is_true(tostring(over_explicit):find("max_refund_amount", 1, true) ~= nil)

                local _, over_calc = service.create_refund("conn-rw", {
                    order_id = "3001",
                    refund_line_items = { { line_item_id = "555", quantity = 2 } },
                    confirm = true,
                    idempotency_key = "refund-over-calc-1",
                })
                test.not_nil(over_calc)
                test.is_true(tostring(over_calc):find("max_refund_amount", 1, true) ~= nil)
                test.eq(post_refunds_called, 0)

                -- First refund succeeds and tags note with [idempotency:<key>]
                local ref_ok, ref_err = service.create_refund("conn-rw", {
                    order_id = "3001",
                    amount = 125.50,
                    currency = "USD",
                    note = "Damaged item",
                    confirm = true,
                    idempotency_key = "refund-key-0001",
                })
                test.is_nil(ref_err)
                test.is_true(ref_ok.success)
                test.is_false(ref_ok.deduplicated)
                test.eq(ref_ok.refund.id, 77001)
                test.eq(ref_ok.refund_amount, "125.50")
                test.eq(captured_refund_note, "Damaged item [idempotency:refund-key-0001]")
                test.eq(post_refunds_called, 1)

                -- Retry with same idempotency_key hits pre-flight dedup (ZERO second POST!)
                local ref_retry, ref_retry_err = service.create_refund("conn-rw", {
                    order_id = "3001",
                    amount = 125.50,
                    currency = "USD",
                    note = "Damaged item",
                    confirm = true,
                    idempotency_key = "refund-key-0001",
                })
                test.is_nil(ref_retry_err)
                test.is_true(ref_retry.success)
                test.is_true(ref_retry.deduplicated)
                test.eq(ref_retry.refund.id, 77001)
                test.eq(post_refunds_called, 1)

                -- First cancel_order succeeds
                local can_ok, can_err = service.cancel_order("conn-rw", {
                    order_id = "3001",
                    reason = "customer",
                    restock = true,
                    confirm = true,
                    idempotency_key = "cancel-valid-3001-1",
                })
                test.is_nil(can_err)
                test.is_true(can_ok.success)
                test.is_false(can_ok.deduplicated)
                test.eq(can_ok.order.cancel_reason, "customer")
                test.eq(post_cancel_called, 1)

                -- Retry cancel_order on already-cancelled order hits pre-flight dedup (ZERO second POST!)
                local can_retry, can_retry_err = service.cancel_order("conn-rw", {
                    order_id = "3001",
                    reason = "customer",
                    restock = true,
                    confirm = true,
                    idempotency_key = "cancel-valid-3001-1",
                })
                test.is_nil(can_retry_err)
                test.is_true(can_retry.success)
                test.is_true(can_retry.already_cancelled)
                test.is_true(can_retry.deduplicated)
                test.eq(post_cancel_called, 1)
            end)
        end)

        test.it("preserves exact 64-bit Shopify IDs verbatim in outbound JSON without float64 corruption across all 5 mutation paths", function()
            local ID_64_A = "820982911946154508" -- float64 corrupts to 820982911946154496
            local ID_64_A_CORRUPT = "820982911946154496"
            local ID_64_B = "9007199254740993"   -- 2^53 + 1; float64 corrupts to 9007199254740992
            local ID_64_B_CORRUPT = "9007199254740992"

            local cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = "shpat_int64Token123456",
                access_mode = "read_write",
                max_refund_amount = "500",
            }
            local raw_bodies: { [string]: string } = {}
            with_mocks(cfg, function(method: string, url: string, opts: any)
                if method == "PUT" and url:find("/products/" .. ID_64_A .. ".json", 1, true) then
                    raw_bodies.update_product = opts.body
                    return json_reply(200, { product = { id = ID_64_A, title = "Int64 Product" } }), nil
                elseif method == "POST" and url:find("/inventory_levels/adjust.json", 1, true) then
                    raw_bodies.adjust_inventory = opts.body
                    return json_reply(200, { inventory_level = { location_id = ID_64_A, inventory_item_id = ID_64_B, available = 10 } }), nil
                elseif method == "POST" and url:find("/fulfillments.json", 1, true) then
                    raw_bodies.create_fulfillment = opts.body
                    return json_reply(201, { fulfillment = { id = ID_64_A, status = "success" } }), nil
                elseif method == "PUT" and url:find("/orders/" .. ID_64_A .. ".json", 1, true) then
                    raw_bodies.add_order_note_tags = opts.body
                    return json_reply(200, { order = { id = ID_64_A, note = "int64 ok", tags = "vip" } }), nil
                elseif method == "GET" and url:find("/orders/" .. ID_64_A .. "/refunds.json", 1, true) then
                    return json_reply(200, { refunds = {} }), nil
                elseif method == "GET" and url:find("/orders/" .. ID_64_A .. ".json", 1, true) then
                    return json_reply(200, { order = { id = ID_64_A, currency = "USD" } }), nil
                elseif method == "POST" and url:find("/refunds.json", 1, true) then
                    raw_bodies.create_refund = opts.body
                    return json_reply(201, { refund = { id = ID_64_B, order_id = ID_64_A } }), nil
                end
                return json_reply(404, { errors = "unexpected " .. method .. " " .. url }), nil
            end, function()
                local u, u_err = service.update_product("conn-rw", {
                    product_id = ID_64_A,
                    title = "Int64 Product",
                    variants = { { id = ID_64_B, price = "19.99" } },
                })
                test.is_nil(u_err)
                test.is_true(u.success)

                local a, a_err = service.adjust_inventory("conn-rw", {
                    location_id = ID_64_A,
                    inventory_item_id = ID_64_B,
                    available_adjustment = 3,
                    confirm = true,
                })
                test.is_nil(a_err)
                test.is_true(a.success)

                local f, f_err = service.create_fulfillment("conn-rw", {
                    fulfillment_order_id = ID_64_A,
                    fulfillment_order_line_items = { { id = ID_64_B, quantity = 1 } },
                })
                test.is_nil(f_err)
                test.is_true(f.success)

                local n, n_err = service.add_order_note_tags("conn-rw", {
                    order_id = ID_64_A,
                    note = "int64 ok",
                    tags = "vip",
                    replace_tags = true,
                })
                test.is_nil(n_err)
                test.is_true(n.success)

                local r, r_err = service.create_refund("conn-rw", {
                    order_id = ID_64_A,
                    amount = 25,
                    parent_id = ID_64_B,
                    confirm = true,
                    idempotency_key = "refund-key-0002",
                })
                test.is_nil(r_err)
                test.is_true(r.success)
            end)

            test.is_true(raw_bodies.update_product:find('"id":' .. ID_64_A, 1, true) ~= nil, raw_bodies.update_product)
            test.is_true(raw_bodies.update_product:find('"id":' .. ID_64_B, 1, true) ~= nil, raw_bodies.update_product)
            test.is_nil(raw_bodies.update_product:find(ID_64_A_CORRUPT, 1, true))
            test.is_nil(raw_bodies.update_product:find(ID_64_B_CORRUPT, 1, true))

            test.is_true(raw_bodies.adjust_inventory:find('"location_id":' .. ID_64_A, 1, true) ~= nil, raw_bodies.adjust_inventory)
            test.is_true(raw_bodies.adjust_inventory:find('"inventory_item_id":' .. ID_64_B, 1, true) ~= nil, raw_bodies.adjust_inventory)
            test.is_nil(raw_bodies.adjust_inventory:find(ID_64_A_CORRUPT, 1, true))
            test.is_nil(raw_bodies.adjust_inventory:find(ID_64_B_CORRUPT, 1, true))

            test.is_true(raw_bodies.create_fulfillment:find('"fulfillment_order_id":' .. ID_64_A, 1, true) ~= nil, raw_bodies.create_fulfillment)
            test.is_true(raw_bodies.create_fulfillment:find('"id":' .. ID_64_B, 1, true) ~= nil, raw_bodies.create_fulfillment)
            test.is_nil(raw_bodies.create_fulfillment:find(ID_64_A_CORRUPT, 1, true))
            test.is_nil(raw_bodies.create_fulfillment:find(ID_64_B_CORRUPT, 1, true))

            test.is_true(raw_bodies.add_order_note_tags:find('"id":' .. ID_64_A, 1, true) ~= nil, raw_bodies.add_order_note_tags)
            test.is_nil(raw_bodies.add_order_note_tags:find(ID_64_A_CORRUPT, 1, true))

            test.is_true(raw_bodies.create_refund:find('"parent_id":' .. ID_64_B, 1, true) ~= nil, raw_bodies.create_refund)
            test.is_nil(raw_bodies.create_refund:find(ID_64_B_CORRUPT, 1, true))
        end)

        test.it("accepts exact 64-bit lua.LInteger IDs from json.decode in create_fulfillment auto-lookup and list_inventory_levels auto-locations", function()
            local ID_64 = "820982911946154508"
            local ID_64_CORRUPT = "820982911946154496"
            local cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = "shpat_lint64Token12345",
                access_mode = "read_write",
            }
            local captured_fulfill_body: string? = nil
            local captured_inv_url: string? = nil

            with_mocks(cfg, function(method: string, url: string, opts: any)
                if method == "GET" and url:find("/orders/" .. ID_64 .. "/fulfillment_orders.json", 1, true) then
                    -- Raw unquoted 64-bit JSON integer decoded by json.decode into lua.LInteger
                    return {
                        status_code = 200,
                        body = '{"fulfillment_orders":[{"id":820982911946154508,"status":"open"}]}',
                        headers = {},
                    }, nil
                elseif method == "POST" and url:find("/fulfillments.json", 1, true) then
                    captured_fulfill_body = opts.body
                    return {
                        status_code = 201,
                        body = '{"fulfillment":{"id":820982911946154508,"status":"success"}}',
                        headers = {},
                    }, nil
                elseif method == "GET" and url:find("/locations.json", 1, true) then
                    return {
                        status_code = 200,
                        body = '{"locations":[{"id":820982911946154508,"name":"HQ"}]}',
                        headers = {},
                    }, nil
                elseif method == "GET" and url:find("/inventory_levels.json", 1, true) then
                    captured_inv_url = url
                    return {
                        status_code = 200,
                        body = '{"inventory_levels":[{"location_id":820982911946154508,"inventory_item_id":9007199254740993,"available":7}]}',
                        headers = {},
                    }, nil
                end
                return json_reply(404, { errors = "unexpected " .. method .. " " .. url }), nil
            end, function()
                local f, f_err = service.create_fulfillment("conn-rw", { order_id = ID_64 })
                test.is_nil(f_err)
                test.is_true(f.success)

                local inv, i_err = service.list_inventory_levels("conn-rw", {})
                test.is_nil(i_err)
                test.is_true(inv.success)
                test.eq(#inv.inventory_levels, 1)
                test.eq(inv.inventory_levels[1].location_id, ID_64)
            end)

            test.not_nil(captured_fulfill_body)
            test.is_true((captured_fulfill_body :: string):find('"fulfillment_order_id":' .. ID_64, 1, true) ~= nil, captured_fulfill_body)
            test.is_nil((captured_fulfill_body :: string):find(ID_64_CORRUPT, 1, true))
            test.not_nil(captured_inv_url)
            test.is_true((captured_inv_url :: string):find("location_ids=" .. ID_64, 1, true) ~= nil, captured_inv_url)
        end)

        test.it("never serializes empty arrays as {} and rejects empty fulfillment_order_line_items cleanly", function()
            local encoded, enc_err = api.encode_json_body({ items = api.empty_array() })
            test.is_nil(enc_err)
            test.eq(encoded, '{"items":[]}')

            local cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = "shpat_emptyArrToken123",
                access_mode = "read_write",
            }
            local captured_update_body: string? = nil
            with_mocks(cfg, function(method: string, url: string, opts: any)
                if method == "PUT" and url:find("/products/5001.json", 1, true) then
                    captured_update_body = opts.body
                    return json_reply(200, { product = { id = 5001, title = "Empty Variants" } }), nil
                end
                return json_reply(404, {}), nil
            end, function()
                local u, u_err = service.update_product("conn-rw", { product_id = "5001", variants = {} })
                test.is_nil(u_err)
                test.is_true(u.success)

                local _, bad_fo = service.create_fulfillment("conn-rw", {
                    fulfillment_order_id = "88001",
                    fulfillment_order_line_items = {},
                })
                test.not_nil(bad_fo)
                test.is_true(errors.is(bad_fo, errors.INVALID))
            end)

            test.not_nil(captured_update_body)
            test.is_true((captured_update_body :: string):find('"variants":[]', 1, true) ~= nil, captured_update_body)
            test.is_nil((captured_update_body :: string):find('"variants":{}', 1, true))
        end)

        test.it("paginates create_refund pre-flight dedup across percent-encoded Link cursors and checks calculated refund transaction currencies", function()
            local cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = "shpat_pageRefund123456",
                access_mode = "read_write",
                max_refund_amount = "500",
            }
            -- 1) 2-page dedup scan with percent-encoded Link page_info (%2B and %3D)
            local refund_gets = 0
            local refund_posts = 0
            with_mocks(cfg, function(method: string, url: string)
                if method == "GET" and url:find("/orders/3001/refunds.json", 1, true) then
                    refund_gets = refund_gets + 1
                    test.is_true(url:find("limit=250", 1, true) ~= nil, url)
                    if refund_gets == 1 then
                        return json_reply(200, {
                            refunds = { { id = 70001, note = "Earlier refund [idempotency:other-key-0001]" } },
                        }, {
                            Link = '<https://acme-store.myshopify.com/admin/api/2025-01/orders/3001/refunds.json?limit=250&page_info=pageTwo%2Btok%3D%3D>; rel="next"',
                        }), nil
                    end
                    test.is_true(url:find("page_info=pageTwo%2Btok%3D%3D", 1, true) ~= nil, url)
                    return json_reply(200, {
                        refunds = { { id = 70002, note = "Target [idempotency:refund-page2-hit-01]" } },
                    }), nil
                elseif method == "POST" and url:find("/refunds.json", 1, true) then
                    refund_posts = refund_posts + 1
                    return json_reply(201, { refund = { id = 70003 } }), nil
                end
                return json_reply(404, {}), nil
            end, function()
                local res, err = service.create_refund("conn-rw", {
                    order_id = "3001",
                    amount = 20,
                    confirm = true,
                    idempotency_key = "refund-page2-hit-01",
                })
                test.is_nil(err)
                test.is_true(res.success)
                test.is_true(res.deduplicated)
                test.eq(res.refund.id, 70002)
            end)
            test.eq(refund_gets, 2)
            test.eq(refund_posts, 0)

            -- 2) Calculated refund transaction currency mismatch fails closed before POST /refunds.json
            local calc_posts = 0
            with_mocks(cfg, function(method: string, url: string)
                if method == "GET" and url:find("/orders/3001/refunds.json", 1, true) then
                    return json_reply(200, { refunds = {} }), nil
                elseif method == "GET" and url:find("/orders/3001.json", 1, true) then
                    return json_reply(200, { order = { id = 3001, currency = "USD" } }), nil
                elseif method == "POST" and url:find("/refunds/calculate.json", 1, true) then
                    return json_reply(200, {
                        refund = {
                            transactions = { { parent_id = 111, amount = "40.00", currency = "EUR", kind = "suggested_refund" } },
                        },
                    }), nil
                elseif method == "POST" and url:find("/refunds.json", 1, true) then
                    calc_posts = calc_posts + 1
                    return json_reply(201, { refund = { id = 70009 } }), nil
                end
                return json_reply(404, {}), nil
            end, function()
                local _, cur_err = service.create_refund("conn-rw", {
                    order_id = "3001",
                    refund_line_items = { { line_item_id = "555", quantity = 1 } },
                    confirm = true,
                    idempotency_key = "refund-calc-cur-mismatch",
                })
                test.not_nil(cur_err)
                test.is_true(errors.is(cur_err, errors.INVALID))
                test.is_true(tostring(cur_err):find("currency", 1, true) ~= nil)
            end)
            test.eq(calc_posts, 0)
        end)

        test.it("fails closed on truncated create_refund dedup scans (>10 pages) and malformed calculate.json fields", function()
            local cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = "test-token-refund-1",
                access_mode = "read_write",
                max_refund_amount = "500",
            }

            -- 1) Truncated dedup scan (page 10 still has a next Link cursor) -> CONFLICT and 0 POSTs
            local page_gets = 0
            local post_calls = 0
            with_mocks(cfg, function(method: string, url: string)
                if method == "GET" and url:find("/orders/3001/refunds.json", 1, true) then
                    page_gets = page_gets + 1
                    return json_reply(200, {
                        refunds = { { id = 70000 + page_gets, note = "other [idempotency:other-key-" .. tostring(page_gets) .. "]" } },
                    }, {
                        Link = '<https://acme-store.myshopify.com/admin/api/2025-01/orders/3001/refunds.json?limit=250&page_info=nextCursor' .. tostring(page_gets) .. '>; rel="next"',
                    }), nil
                elseif method == "POST" and url:find("/refunds.json", 1, true) then
                    post_calls = post_calls + 1
                    return json_reply(201, { refund = { id = 99999 } }), nil
                end
                return json_reply(404, {}), nil
            end, function()
                local _, trunc_err = service.create_refund("conn-rw", {
                    order_id = "3001",
                    amount = 20,
                    confirm = true,
                    idempotency_key = "refund-trunc-scan-01",
                })
                test.not_nil(trunc_err)
                test.is_true(errors.is(trunc_err, errors.CONFLICT))
                test.is_true(tostring(trunc_err):find("deduplication scan limit", 1, true) ~= nil)
            end)
            test.eq(page_gets, 10)
            test.eq(post_calls, 0)

            -- 2) Malformed calculate.json payloads fail closed with invalid_response & 0 POST /refunds.json
            local malformed_cases: { { name: string, calc: any } } = {
                {
                    name = "invalid parent_id",
                    calc = {
                        refund = {
                            transactions = { { parent_id = "not-an-id", amount = "25.00", currency = "USD" } },
                        },
                    },
                },
                {
                    name = "non-string transaction currency",
                    calc = {
                        refund = {
                            transactions = { { parent_id = 111, amount = "25.00", currency = 123 } },
                        },
                    },
                },
                {
                    name = "non-string refund currency",
                    calc = {
                        refund = {
                            currency = { bad = true },
                            transactions = { { parent_id = 111, amount = "25.00" } },
                        },
                    },
                },
                {
                    name = "unparseable transaction amount",
                    calc = {
                        refund = {
                            transactions = { { parent_id = 111, amount = "abc", currency = "USD" } },
                        },
                    },
                },
                {
                    name = "negative transaction amount",
                    calc = {
                        refund = {
                            transactions = { { parent_id = 111, amount = "-5.00", currency = "USD" } },
                        },
                    },
                },
            }
            for idx, tc in ipairs(malformed_cases) do
                local bad_posts = 0
                with_mocks(cfg, function(method: string, url: string)
                    if method == "GET" and url:find("/orders/3001/refunds.json", 1, true) then
                        return json_reply(200, { refunds = {} }), nil
                    elseif method == "GET" and url:find("/orders/3001.json", 1, true) then
                        return json_reply(200, { order = { id = 3001, currency = "USD" } }), nil
                    elseif method == "POST" and url:find("/refunds/calculate.json", 1, true) then
                        return json_reply(200, tc.calc), nil
                    elseif method == "POST" and url:find("/refunds.json", 1, true) then
                        bad_posts = bad_posts + 1
                        return json_reply(201, { refund = { id = 99998 } }), nil
                    end
                    return json_reply(404, {}), nil
                end, function()
                    local res, err = service.create_refund("conn-rw", {
                        order_id = "3001",
                        refund_line_items = { { line_item_id = "555", quantity = 1 } },
                        confirm = true,
                        idempotency_key = "refund-calc-malformed-" .. tostring(idx),
                    })
                    test.is_nil(err, tc.name)
                    test.is_false(res.success, tc.name)
                    test.eq(res.error_code, "invalid_response", tc.name)
                    test.is_true(res.retryable, tc.name)
                end)
                test.eq(bad_posts, 0, tc.name)
            end
        end)

        test.it("rejects unsafe tracking_url schemes, non-refund transaction kinds, and rel=nextpage Link headers", function()
            -- Link header rel boundary: rel=nextpage MUST NOT match rel=next
            local bad_link = '<https://acme-store.myshopify.com/admin/api/2025-01/orders.json?page_info=bogusTok>; rel=nextpage'
            test.is_nil(api.parse_next_page_info(bad_link))
            local good_link = '<https://acme-store.myshopify.com/admin/api/2025-01/orders.json?page_info=goodTok>; rel=next'
            test.eq(api.parse_next_page_info(good_link), "goodTok")

            local cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = "test-token-tracking-1",
                access_mode = "read_write",
                max_refund_amount = "500",
            }
            local http_calls = 0
            local captured_fulfill_bodies: { string } = {}
            with_mocks(cfg, function(method: string, url: string, opts: any)
                http_calls = http_calls + 1
                if method == "POST" and url:find("/fulfillments.json", 1, true) then
                    captured_fulfill_bodies[#captured_fulfill_bodies + 1] = opts.body
                    return json_reply(201, { fulfillment = { id = 8801, status = "success" } }), nil
                end
                return json_reply(404, {}), nil
            end, function()
                for _, bad_url in ipairs({
                    "javascript:alert(1)",
                    "data:text/html,<script>alert(1)</script>",
                    "ftp://ups.com/track/123",
                    "https://user:pass@ups.com/track/123",
                    "https://ups.com/track/123 bad",
                    "https://ups.com\\evil",
                    "https://169.254.169.254/latest/meta-data",
                }) do
                    local _, tu_err = service.create_fulfillment("conn-rw", {
                        fulfillment_order_id = "88001",
                        tracking_number = "1Z999",
                        tracking_url = bad_url,
                    })
                    test.not_nil(tu_err, "expected rejection for tracking_url: " .. bad_url)
                    test.is_true(errors.is(tu_err, errors.INVALID), bad_url)
                end

                -- Invalid transaction kind on create_refund
                local _, kind_err = service.create_refund("conn-rw", {
                    order_id = "3001",
                    confirm = true,
                    idempotency_key = "refund-key-0003",
                    transactions = { { kind = "sale", amount = "10.00", currency = "USD" } },
                })
                test.not_nil(kind_err)
                test.is_true(errors.is(kind_err, errors.INVALID))
                test.eq(http_calls, 0)

                -- Valid https tracking_url succeeds
                local ok_f, ok_err = service.create_fulfillment("conn-rw", {
                    fulfillment_order_id = "88001",
                    tracking_number = "1Z999",
                    tracking_url = "https://www.ups.com/track?tracknum=1Z999",
                })
                test.is_nil(ok_err)
                test.is_true(ok_f.success)

                -- tracking_url without tracking_number MUST still populate tracking_info
                local url_only_f, uo_err = service.create_fulfillment("conn-rw", {
                    fulfillment_order_id = "88001",
                    tracking_url = "https://www.fedex.com/track/999",
                })
                test.is_nil(uo_err)
                test.is_true(url_only_f.success)
            end)
            test.eq(http_calls, 2)
            test.eq(#captured_fulfill_bodies, 2)
            local decoded_uo = assert(json.decode(captured_fulfill_bodies[2]))
            test.not_nil(decoded_uo.fulfillment.tracking_info)
            test.eq(decoded_uo.fulfillment.tracking_info.url, "https://www.fedex.com/track/999")
            test.is_nil(decoded_uo.fulfillment.tracking_info.number)
        end)

        test.it("enforces exact ISO currency minor-unit formatting and integer-minor ceiling checks on cancel_order and create_refund", function()
            -- 1) 0-decimal JPY: 1000 -> "1000", 1000.5 -> INVALID (both create_refund and cancel_order)
            local jpy_cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = "test-token-jpy-0001",
                access_mode = "read_write",
                max_refund_amount = "5000",
            }
            local jpy_refund_body: any = nil
            local jpy_cancel_body: any = nil
            with_mocks(jpy_cfg, function(method: string, url: string, opts: any)
                if method == "GET" and url:find("/orders/4001/refunds.json", 1, true) then
                    return json_reply(200, { refunds = {} }), nil
                elseif method == "GET" and url:find("/orders/4001.json", 1, true) then
                    return json_reply(200, { order = { id = 4001, currency = "JPY" } }), nil
                elseif method == "POST" and url:find("/orders/4001/refunds.json", 1, true) then
                    jpy_refund_body = json.decode(opts.body)
                    return json_reply(201, { refund = { id = 81001 } }), nil
                elseif method == "POST" and url:find("/orders/4001/cancel.json", 1, true) then
                    jpy_cancel_body = json.decode(opts.body)
                    return json_reply(200, { order = { id = 4001, currency = "JPY", cancelled_at = "2025-01-20T00:00:00Z" } }), nil
                end
                return json_reply(404, {}), nil
            end, function()
                local _, bad_jpy_ref = service.create_refund("conn-rw", {
                    order_id = "4001",
                    amount = 1000.5,
                    confirm = true,
                    idempotency_key = "refund-jpy-0001",
                })
                test.not_nil(bad_jpy_ref)
                test.is_true(errors.is(bad_jpy_ref, errors.INVALID))

                local _, bad_jpy_can = service.cancel_order("conn-rw", {
                    order_id = "4001",
                    amount = 1000.5,
                    confirm = true,
                    idempotency_key = "cancel-jpy-0001",
                })
                test.not_nil(bad_jpy_can)
                test.is_true(errors.is(bad_jpy_can, errors.INVALID))

                local ok_jpy_ref, r_err = service.create_refund("conn-rw", {
                    order_id = "4001",
                    amount = 1000,
                    confirm = true,
                    idempotency_key = "refund-jpy-0002",
                })
                test.is_nil(r_err)
                test.is_true(ok_jpy_ref.success)
                test.eq(ok_jpy_ref.refund_amount, "1000")

                local ok_jpy_can, c_err = service.cancel_order("conn-rw", {
                    order_id = "4001",
                    amount = 1000,
                    confirm = true,
                    idempotency_key = "cancel-jpy-0002",
                })
                test.is_nil(c_err)
                test.is_true(ok_jpy_can.success)
            end)
            test.eq(jpy_refund_body.refund.transactions[1].amount, "1000")
            test.eq(jpy_cancel_body.amount, "1000")

            -- 2) 3-decimal KWD: 12.345 -> "12.345", 12.3456 -> INVALID
            local kwd_cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = "test-token-kwd-0001",
                access_mode = "read_write",
                max_refund_amount = "50.000",
            }
            local kwd_refund_body: any = nil
            local kwd_cancel_body: any = nil
            with_mocks(kwd_cfg, function(method: string, url: string, opts: any)
                if method == "GET" and url:find("/orders/4002/refunds.json", 1, true) then
                    return json_reply(200, { refunds = {} }), nil
                elseif method == "GET" and url:find("/orders/4002.json", 1, true) then
                    return json_reply(200, { order = { id = 4002, currency = "KWD" } }), nil
                elseif method == "POST" and url:find("/orders/4002/refunds.json", 1, true) then
                    kwd_refund_body = json.decode(opts.body)
                    return json_reply(201, { refund = { id = 81002 } }), nil
                elseif method == "POST" and url:find("/orders/4002/cancel.json", 1, true) then
                    kwd_cancel_body = json.decode(opts.body)
                    return json_reply(200, { order = { id = 4002, currency = "KWD", cancelled_at = "2025-01-20T00:00:00Z" } }), nil
                end
                return json_reply(404, {}), nil
            end, function()
                local _, bad_kwd = service.create_refund("conn-rw", {
                    order_id = "4002",
                    amount = 12.3456,
                    confirm = true,
                    idempotency_key = "refund-kwd-0001",
                })
                test.not_nil(bad_kwd)
                test.is_true(errors.is(bad_kwd, errors.INVALID))

                local ok_kwd, kr_err = service.create_refund("conn-rw", {
                    order_id = "4002",
                    amount = 12.345,
                    confirm = true,
                    idempotency_key = "refund-kwd-0002",
                })
                test.is_nil(kr_err)
                test.is_true(ok_kwd.success)
                test.eq(ok_kwd.refund_amount, "12.345")

                local ok_kwd_can, kc_err = service.cancel_order("conn-rw", {
                    order_id = "4002",
                    amount = 12.345,
                    confirm = true,
                    idempotency_key = "cancel-kwd-0002",
                })
                test.is_nil(kc_err)
                test.is_true(ok_kwd_can.success)
            end)
            test.eq(kwd_refund_body.refund.transactions[1].amount, "12.345")
            test.eq(kwd_cancel_body.amount, "12.345")

            -- 3) Sub-cent USD (10.005 -> INVALID), exact integer-minor sum 0.10 + 0.20 == 0.30, and calculate mode refund_amount
            local usd_cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = "test-token-usd-0001",
                access_mode = "read_write",
                max_refund_amount = "0.30",
            }
            local usd_refund_body: any = nil
            with_mocks(usd_cfg, function(method: string, url: string, opts: any)
                if method == "GET" and url:find("/orders/4003/refunds.json", 1, true) then
                    return json_reply(200, { refunds = {} }), nil
                elseif method == "GET" and url:find("/orders/4003.json", 1, true) then
                    return json_reply(200, { order = { id = 4003, currency = "USD" } }), nil
                elseif method == "POST" and url:find("/orders/4003/refunds/calculate.json", 1, true) then
                    return json_reply(200, {
                        refund = {
                            transactions = { { parent_id = 111, amount = "0.25", currency = "USD", kind = "suggested_refund" } },
                        },
                    }), nil
                elseif method == "POST" and url:find("/orders/4003/refunds.json", 1, true) then
                    usd_refund_body = json.decode(opts.body)
                    return json_reply(201, { refund = { id = 81003 } }), nil
                end
                return json_reply(404, {}), nil
            end, function()
                local _, subcent_err = service.create_refund("conn-rw", {
                    order_id = "4003",
                    amount = 10.005,
                    confirm = true,
                    idempotency_key = "refund-usd-0001",
                })
                test.not_nil(subcent_err)
                test.is_true(errors.is(subcent_err, errors.INVALID))

                -- 0.10 + 0.20 in float64 is 0.30000000000000004 > 0.30; integer minor units must pass cleanly!
                local ok_sum, sum_err = service.create_refund("conn-rw", {
                    order_id = "4003",
                    confirm = true,
                    idempotency_key = "refund-usd-0002",
                    transactions = {
                        { amount = 0.10, currency = "USD" },
                        { amount = 0.20, currency = "USD" },
                    },
                })
                test.is_nil(sum_err)
                test.is_true(ok_sum.success)
                test.eq(ok_sum.refund_amount, "0.30")

                -- Calculate mode also populates exact formatted refund_amount
                local ok_calc, calc_err = service.create_refund("conn-rw", {
                    order_id = "4003",
                    refund_line_items = { { line_item_id = "555", quantity = 1 } },
                    confirm = true,
                    idempotency_key = "refund-usd-0003",
                })
                test.is_nil(calc_err)
                test.is_true(ok_calc.success)
                test.eq(ok_calc.refund_amount, "0.25")
            end)
            test.eq(usd_refund_body.refund.transactions[1].amount, "0.25")

            -- 4) Sub-minor max_refund_amount ceilings ("0.5" JPY, "0.004" USD, "1e-6" USD) MUST block refunds (never disable ceiling!)
            for _, cap_case in ipairs({
                { name = "0.5 JPY cap", cap = "0.5", currency = "JPY", amount = 1 },
                { name = "0.004 USD cap", cap = "0.004", currency = "USD", amount = 0.01 },
                { name = "1e-6 USD cap", cap = "1e-6", currency = "USD", amount = 0.01 },
            }) do
                local cap_posts = 0
                with_mocks({
                    shop_domain = "acme-store.myshopify.com",
                    access_token = "test-token-cap-0001",
                    access_mode = "read_write",
                    max_refund_amount = cap_case.cap,
                }, function(method: string, url: string)
                    if method == "GET" and url:find("/orders/4004/refunds.json", 1, true) then
                        return json_reply(200, { refunds = {} }), nil
                    elseif method == "GET" and url:find("/orders/4004.json", 1, true) then
                        return json_reply(200, { order = { id = 4004, currency = cap_case.currency } }), nil
                    elseif method == "POST" then
                        cap_posts = cap_posts + 1
                        return json_reply(201, { refund = { id = 81004 } }), nil
                    end
                    return json_reply(404, {}), nil
                end, function()
                    local _, cap_err = service.create_refund("conn-rw", {
                        order_id = "4004",
                        amount = cap_case.amount,
                        confirm = true,
                        idempotency_key = "refund-cap-0001",
                    })
                    test.not_nil(cap_err, cap_case.name)
                    test.is_true(errors.is(cap_err, errors.INVALID), cap_case.name)
                    test.is_true(tostring(cap_err):find("max_refund_amount", 1, true) ~= nil, cap_case.name)
                end)
                test.eq(cap_posts, 0, cap_case.name)
            end

            -- 5) Missing order.currency (when requested currency is nil) MUST fail closed with invalid_response
            local missing_cur_posts = 0
            with_mocks({
                shop_domain = "acme-store.myshopify.com",
                access_token = "test-token-nocur-01",
                access_mode = "read_write",
                max_refund_amount = "500",
            }, function(method: string, url: string)
                if method == "GET" and url:find("/orders/4005/refunds.json", 1, true) then
                    return json_reply(200, { refunds = {} }), nil
                elseif method == "GET" and url:find("/orders/4005.json", 1, true) then
                    return json_reply(200, { order = { id = 4005 } }), nil
                elseif method == "POST" then
                    missing_cur_posts = missing_cur_posts + 1
                    return json_reply(201, { refund = { id = 81005 } }), nil
                end
                return json_reply(404, {}), nil
            end, function()
                local ref_no_cur, rnc_err = service.create_refund("conn-rw", {
                    order_id = "4005",
                    amount = 10,
                    confirm = true,
                    idempotency_key = "refund-nocur-0001",
                })
                test.is_nil(rnc_err)
                test.is_false(ref_no_cur.success)
                test.eq(ref_no_cur.error_code, "invalid_response")

                local can_no_cur, cnc_err = service.cancel_order("conn-rw", {
                    order_id = "4005",
                    amount = 10,
                    confirm = true,
                    idempotency_key = "cancel-nocur-0001",
                })
                test.is_nil(cnc_err)
                test.is_false(can_no_cur.success)
                test.eq(can_no_cur.error_code, "invalid_response")
            end)
            test.eq(missing_cur_posts, 0)
        end)

        test.it("redacts 5xx upstream bodies and X-Shopify-Access-Token on error responses", function()
            local secret = "shpat_aaaaabbbbbccccc"
            local cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = secret,
                access_mode = "read_only",
            }
            with_mocks(cfg, function(_method: string, _url: string, _opts: any)
                return {
                    status_code = 502,
                    body = "<html>Internal stack trace leaking X-Shopify-Access-Token: " .. secret .. "</html>",
                    headers = { ["x-request-id"] = "req-502-abc", ["retry-after"] = "3" },
                }, nil
            end, function()
                local res, err = service.get_shop("conn-1", {})
                test.is_nil(err)
                test.is_false(res.success)
                test.eq(res.status_code, 502)
                test.is_true(res.retryable)
                test.eq(res.retry_after_ms, 3000)
                test.eq(res.details, "[5xx body redacted]")
                test.is_true(tostring(res.error):find("stack trace", 1, true) == nil)
                test.is_true(tostring(res.error):find(secret, 1, true) == nil)
            end)
        end)

        test.it("verifies Shopify X-Shopify-Hmac-Sha256 Base64 signatures in constant time (including RFC 4231 vector)", function()
            local wh_secret = "shpss_testWebhookSecret001"
            local cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = "shpat_hmacTestToken1234",
                webhook_secret = wh_secret,
                access_mode = "read_only",
            }
            local payload = '{"id":820982911946154508,"email":"jon@example.com","total_price":"199.00"}'
            local raw_mac = assert(hash.hmac_sha256(payload, wh_secret, true))
            local valid_b64 = assert(base64.encode(raw_mac))

            with_mocks(cfg, function()
                error("verify_webhook_hmac must never make outbound HTTP calls")
            end, function()
                local ok_res, ok_err = service.verify_webhook_hmac("conn-wh", {
                    payload = payload,
                    hmac_header = valid_b64,
                })
                test.is_nil(ok_err)
                test.is_true(ok_res.success)
                test.is_true(ok_res.valid)

                local bad_res, bad_err = service.verify_webhook_hmac("conn-wh", {
                    payload = payload .. " ",
                    hmac_header = valid_b64,
                })
                test.is_nil(bad_err)
                test.is_false(bad_res.valid)

                local short_res, short_err = service.verify_webhook_hmac("conn-wh", {
                    payload = payload,
                    hmac_header = "invalidbase64",
                })
                test.is_nil(short_err)
                test.is_false(short_res.valid)
            end)

            local rfc_cfg = {
                shop_domain = "acme-store.myshopify.com",
                access_token = "shpat_hmacTestToken1234",
                webhook_secret = "Jefe",
                access_mode = "read_only",
            }
            with_mocks(rfc_cfg, function()
                error("verify_webhook_hmac must never make outbound HTTP calls")
            end, function()
                local rfc_ok, rfc_err = service.verify_webhook_hmac("conn-rfc", {
                    payload = "what do ya want for nothing?",
                    hmac_header = "W9zBRr9gdU5qBCQmCJV1x1oAPwidJzmDnexYuWTsOEM=",
                })
                test.is_nil(rfc_err)
                test.is_true(rfc_ok.success)
                test.is_true(rfc_ok.valid)
            end)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
