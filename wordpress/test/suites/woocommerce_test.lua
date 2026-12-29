-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local account = require("account")
local api = require("api")
local base64 = require("base64")
local component = require("component")
local connection = require("connection")
local contract = require("contract")
local funcs = require("funcs")
local hash = require("hash")
local json = require("json")
local output = require("output")
local registry = require("registry")
local security = require("security")
local sql = require("sql")
local test = require("test")
local transport = require("transport")
local uuid = require("uuid")
local wc_service = require("wc_service")
local wc_sink = require("wc_sink")
local wc_source = require("wc_source")
local wc_webhook = require("wc_webhook")

local BINDING = "kickside.wordpress.connection:wordpress_connection"
local ACTOR = "6d0f9b52-4f0e-4c41-9a43-3f1b8a2c7e15"

local WP_SECRET = "wp-app-pass-" .. uuid.v4()
local WC_KEY = "ck_" .. uuid.v4():gsub("%-", "")
local WC_SECRET = "cs_" .. uuid.v4():gsub("%-", "")
local WH_SECRET = "whsec_" .. uuid.v4():gsub("%-", "")

type ReqOpts = { headers: { [string]: string }, body: string?, timeout: string?, max_response_body: integer? }
type Reply = { status_code: integer, body: string, headers: { [string]: string }? }
type Handler = (string, string, ReqOpts) -> Reply

local function with_http(handler: Handler, run: () -> ())
    local old_http, old_cap = api._http, api._capacity
    api._capacity = { invoke = function(_, op) return op() end }
    api._http = {
        request = function(method: string, url: string, opts: ReqOpts): Reply
            return handler(method, url, opts)
        end,
    }
    local ok, err = pcall(run)
    api._http, api._capacity = old_http, old_cap
    if not ok then error(err) end
end

local function register_conn(overrides: { [string]: any }?): string
    local svc = assert(component.get_service())
    local id = uuid.v4()
    local priv: { [string]: any } = {
        site_url = "https://shop.example.com",
        username = "shopadmin",
        application_password = WP_SECRET,
    }
    if overrides then
        for k, v in pairs(overrides) do priv[k] = v end
    end
    local resp = svc:register({
        component_id = id,
        impl_id = BINDING,
        meta = { class = "connection", provider = "wordpress", title = "WooCommerce test fixture" },
        private_context = priv,
    })
    test.is_true(resp.success)
    return id
end

local function has_item(list: any, expected: string): boolean
    for _, item in ipairs(list or {}) do
        if item == expected then return true end
    end
    return false
end

local function sign_wc(secret: string, body: string): string
    local raw = assert(hash.hmac_sha256(body, secret, true))
    return assert(base64.encode(raw))
end

local function define_tests()
    test.describe("Consolidated WooCommerce REST API v3 on kickside/wordpress", function()

        test.it("strips /wp-json/wc/v3, validates WC credentials and wc_access_mode, and redacts all secrets", function()
            test.eq(api.normalize_site_url("https://Shop.Example.COM/store/wp-json/wc/v3/"), "https://shop.example.com/store")

            -- Half-configured consumer key without secret fails closed.
            local id_half = register_conn({ wc_consumer_key = WC_KEY })
            local conn_half, err_half = transport.connect(id_half)
            test.is_nil(conn_half)
            test.contains(tostring(err_half), "both be set together")

            -- Invalid wc_access_mode fails closed.
            local id_bad_mode = register_conn({ wc_access_mode = "admin_all" })
            local conn_bad, err_bad = transport.connect(id_bad_mode)
            test.is_nil(conn_bad)
            test.contains(tostring(err_bad), "wc_access_mode")

            -- Default wc_access_mode is read_only; wc_webhook_secret is NEVER loaded onto Conn.
            local id_full = register_conn({
                wc_consumer_key = WC_KEY,
                wc_consumer_secret = WC_SECRET,
                wc_webhook_secret = WH_SECRET,
            })
            local conn, conn_err = transport.connect(id_full)
            test.is_nil(conn_err)
            assert(conn)
            test.eq(conn.wc_access_mode, "read_only")
            test.eq(conn.wc_consumer_key, WC_KEY)
            test.eq(conn.wc_consumer_secret, WC_SECRET)
            test.is_nil((conn :: any).wc_webhook_secret)

            -- Auth precedence: wp/v2 ALWAYS uses WP application_password; wc/v3 uses ck/cs when present.
            local wp_hdrs = assert(api.headers(conn, false))
            test.eq(wp_hdrs.Authorization, "Basic " .. base64.encode("shopadmin:" .. WP_SECRET))
            local wc_hdrs = assert(api.headers(conn, true))
            test.eq(wc_hdrs.Authorization, "Basic " .. base64.encode(WC_KEY .. ":" .. WC_SECRET))

            -- Fallback to WP application_password when ck/cs omitted.
            local id_fallback = register_conn({})
            local conn_fb = assert(transport.connect(id_fallback))
            local wc_fb_hdrs = assert(api.headers(conn_fb, true))
            test.eq(wc_fb_hdrs.Authorization, "Basic " .. base64.encode("shopadmin:" .. WP_SECRET))

            -- Redactor strips WP secret, WC key, WC secret, and Base64 ck:cs.
            local redactor = output.redactor(conn)
            local b64_wc = base64.encode(WC_KEY .. ":" .. WC_SECRET)
            local sample = "leak " .. WP_SECRET .. " " .. WC_KEY .. " " .. WC_SECRET .. " " .. b64_wc
            local cleaned = redactor.text(sample)
            test.is_nil(cleaned:find(WP_SECRET, 1, true))
            test.is_nil(cleaned:find(WC_KEY, 1, true))
            test.is_nil(cleaned:find(WC_SECRET, 1, true))
            test.is_nil(cleaned:find(b64_wc, 1, true))

            -- Verify all 4 secrets are stored encrypted in DB and absent from plaintext private_context.
            local db = assert(sql.get("app:db"))
            local rows = db:query([[SELECT private_context, encrypted_secrets FROM kickside_components WHERE component_id = $1]], { id_full })
            db:release()
            test.eq(#rows, 1)
            for _, s in ipairs({ WP_SECRET, WC_KEY, WC_SECRET, WH_SECRET }) do
                test.is_nil(rows[1].private_context:find(s, 1, true))
                test.is_nil(rows[1].encrypted_secrets:find(s, 1, true))
            end
        end)

        test.it("discovers WooCommerce collections only when /wp-json/ advertises wc/v3, propagates namespace errors, and validates WC keys in test_connection", function()
            local id = register_conn({})
            local id_wc = register_conn({ wc_consumer_key = WC_KEY, wc_consumer_secret = WC_SECRET })
            local old_base = connection._base
            connection._base = { component_id = function() return id end }
            local ok, err = pcall(function()
                with_http(function(_method, url, _opts)
                    if url:find("/wp%-json/%?_fields=namespaces") then
                        return { status_code = 200, body = '{"namespaces":["wp/v2","wc/v3"]}' }
                    end
                    if url:find("/wp/v2/users/me", 1, true) then
                        return {
                            status_code = 200,
                            body = json.encode({
                                id = 5, name = "StoreMgr", slug = "storemgr",
                                roles = { "shop_manager" },
                                capabilities = { manage_woocommerce = true, edit_products = true },
                            }),
                        }
                    end
                    if url:find("/wp/v2/types", 1, true) or url:find("/wp/v2/taxonomies", 1, true) then
                        return { status_code = 200, body = "{}" }
                    end
                    return { status_code = 404, body = "{}" }
                end, function()
                    local conn = assert(transport.connect(id))
                    local acc = assert(account.get(conn))
                    test.is_true(acc.traits.commerce_reader)
                    test.is_true(acc.traits.commerce_manager)

                    local site = assert(connection.discover_resources({ parent_id = "https://shop.example.com#site" }))
                    local found_wc = false
                    for _, r in ipairs(site.resources or {}) do
                        if r.id == "https://shop.example.com#woocommerce" and r.type == "woocommerce_store" then
                            found_wc = true
                        end
                    end
                    test.is_true(found_wc)

                    local cols = assert(connection.discover_resources({ parent_id = "https://shop.example.com#woocommerce" }))
                    test.eq(#cols.resources, 4)
                end)

                -- Propagate 429 and 500 errors from /wp-json/?_fields=namespaces instead of swallowing.
                for _, err_case in ipairs({ { 429, errors.RATE_LIMITED }, { 500, errors.UNAVAILABLE } }) do
                    with_http(function(_method, url, _opts)
                        if url:find("/wp%-json/%?_fields=namespaces") then
                            return { status_code = err_case[1], body = "{}" }
                        end
                        if url:find("/wp/v2/users/me", 1, true) then
                            return { status_code = 200, body = '{"id":5,"name":"StoreMgr","slug":"storemgr","roles":[],"capabilities":{}}' }
                        end
                        return { status_code = 200, body = "{}" }
                    end, function()
                        local res, d_err = connection.discover_resources({ parent_id = "https://shop.example.com#site" })
                        test.is_nil(res)
                        test.is_true(errors.is(d_err, err_case[2]), "expected error propagation for HTTP " .. tostring(err_case[1]))
                    end)
                end

                -- Elapsed deadline on discover_resources propagates error.
                with_http(function()
                    error("expired deadline must not dispatch HTTP")
                end, function()
                    local res, dl_err = connection.discover_resources({ parent_id = "https://shop.example.com#site", deadline = "2000-01-01T00:00:00Z" })
                    test.is_nil(res)
                    test.not_nil(dl_err)
                end)

                -- test_connection validates configured wc_consumer_key/wc_consumer_secret.
                connection._base = { component_id = function() return id_wc end }
                local wc_expected_auth = "Basic " .. base64.encode(WC_KEY .. ":" .. WC_SECRET)
                with_http(function(_method, url, opts)
                    if url:find("/wp/v2/users/me", 1, true) then
                        return { status_code = 200, body = '{"id":5,"name":"StoreMgr","slug":"storemgr","roles":[],"capabilities":{}}' }
                    end
                    if url:find("/wp-json/wc/v3/products", 1, true) then
                        test.eq(opts.headers.Authorization, wc_expected_auth)
                        return { status_code = 200, body = '[{"id":1}]' }
                    end
                    return { status_code = 404, body = "{}" }
                end, function()
                    local res, t_err = connection.test_connection({})
                    test.is_nil(t_err)
                    test.is_true(res.success)
                    test.is_true(res.details.woocommerce_verified)
                end)

                with_http(function(_method, url, _opts)
                    if url:find("/wp/v2/users/me", 1, true) then
                        return { status_code = 200, body = '{"id":5,"name":"StoreMgr","slug":"storemgr","roles":[],"capabilities":{}}' }
                    end
                    if url:find("/wp-json/wc/v3/products", 1, true) then
                        return { status_code = 401, body = '{"code":"woocommerce_rest_cannot_view"}' }
                    end
                    return { status_code = 404, body = "{}" }
                end, function()
                    local res, t_err = connection.test_connection({})
                    test.is_nil(res)
                    test.is_true(errors.is(t_err, errors.PERMISSION_DENIED))
                end)
            end)
            connection._base = old_base
            if not ok then error(err) end
        end)

        test.it("executes all 9 WooCommerce read operations with strict validation and pagination", function()
            local id = register_conn({ wc_consumer_key = WC_KEY, wc_consumer_secret = WC_SECRET })
            local expected_auth = "Basic " .. base64.encode(WC_KEY .. ":" .. WC_SECRET)

            with_http(function(method, url, opts)
                test.eq(method, "GET")
                test.eq(opts.headers.Authorization, expected_auth)
                local path = assert(url:match("/wp%-json/wc/v3([^?]+)"), "Expected /wp-json/wc/v3 URL: " .. url)
                if path == "/products" then
                    test.contains(url, "dates_are_gmt=true")
                    test.contains(url, "modified_after=2026-01-01T00%3A00%3A00Z")
                    return {
                        status_code = 200,
                        headers = { ["X-WP-Total"] = "25", ["X-WP-TotalPages"] = "3" },
                        body = json.encode({ {
                            id = 101, name = "Widget", slug = "widget", type = "simple", status = "publish",
                            sku = "W-101", price = "19.99", regular_price = "19.99", sale_price = "",
                            permalink = "https://shop.example.com/product/widget",
                            stock_status = "instock", manage_stock = true, stock_quantity = 12,
                            categories = { { id = 4, name = "Gadgets", slug = "gadgets" } },
                            date_modified_gmt = "2026-01-02T10:00:00",
                        } }),
                    }
                elseif path == "/products/101" then
                    return { status_code = 200, body = '{"id":101,"name":"Widget","status":"publish","sku":"W-101","price":"19.99"}' }
                elseif path == "/products/101/variations" then
                    return {
                        status_code = 200,
                        headers = { ["X-WP-Total"] = "1", ["X-WP-TotalPages"] = "1" },
                        body = json.encode({ {
                            id = 201, sku = "W-101-L", status = "publish", price = "21.99",
                            stock_status = "instock", attributes = { { id = 1, name = "Size", option = "Large" } },
                        } }),
                    }
                elseif path == "/orders" then
                    test.contains(url, "status=processing")
                    return {
                        status_code = 200,
                        headers = { ["X-WP-Total"] = "1", ["X-WP-TotalPages"] = "1" },
                        body = json.encode({ {
                            id = 501, number = "501", status = "processing", currency = "USD", total = "39.98",
                            customer_id = 77,
                            line_items = { { id = 1, name = "Widget", product_id = 101, quantity = 2, total = "39.98" } },
                            billing = { first_name = "Ada", last_name = "Lovelace", email = "ada@example.test" },
                            date_modified_gmt = "2026-02-01T12:00:00",
                        } }),
                    }
                elseif path == "/orders/501" then
                    return { status_code = 200, body = '{"id":501,"number":"501","status":"processing","currency":"USD","total":"39.98"}' }
                elseif path == "/orders/501/notes" then
                    test.contains(url, "type=internal")
                    return { status_code = 200, body = json.encode({ { id = 9, author = "shopadmin", note = "Packed", customer_note = false, added_by_user = true } }) }
                elseif path == "/customers" then
                    test.contains(url, "orderby=registered_date")
                    return {
                        status_code = 200,
                        headers = { ["X-WP-Total"] = "1", ["X-WP-TotalPages"] = "1" },
                        body = json.encode({ { id = 77, email = "ada@example.test", first_name = "Ada", last_name = "Lovelace", role = "customer", is_paying_customer = true } }),
                    }
                elseif path == "/coupons" then
                    return {
                        status_code = 200,
                        headers = { ["X-WP-Total"] = "1", ["X-WP-TotalPages"] = "1" },
                        body = json.encode({ { id = 301, code = "save20", amount = "20", discount_type = "percent", usage_count = 3 } }),
                    }
                elseif path == "/reports/sales" then
                    test.contains(url, "date_min=2026-01-01")
                    test.contains(url, "date_max=2026-01-31")
                    return {
                        status_code = 200,
                        body = json.encode({ {
                            total_sales = "1250.50", net_sales = "1100.00", average_sales = "40.34",
                            total_orders = 14, total_items = 28, total_tax = "75.50", total_shipping = "75.00",
                            total_refunds = 1, total_discount = "50.00", totals_grouped_by = "day",
                            totals = { ["2026-01-01"] = { sales = "100.00", orders = 2, items = 4 } },
                        } }),
                    }
                end
                return { status_code = 404, body = "{}" }
            end, function()
                local prods = assert(wc_service.list_products({ connection_id = id, page = 1, limit = 10, modified_after = "2026-01-01T00:00:00Z" }))
                test.is_true(prods.success)
                test.eq(prods.total, 25)
                test.eq(prods.total_pages, 3)
                test.eq(prods.next_page, "2")
                test.eq(prods.data[1].sku, "W-101")
                test.not_nil(prods.data[1].version)

                local prod = assert(wc_service.get_product({ connection_id = id, id = 101 }))
                test.eq(prod.data.id, 101)

                local vars = assert(wc_service.list_product_variations({ connection_id = id, product_id = 101 }))
                test.eq(vars.data[1].id, 201)
                test.eq(vars.data[1].attributes[1].option, "Large")

                local orders = assert(wc_service.list_orders({ connection_id = id, status = "processing" }))
                test.eq(orders.data[1].id, 501)
                test.eq(orders.data[1].line_items[1].quantity, 2)

                local ord = assert(wc_service.get_order({ connection_id = id, id = 501 }))
                test.eq(ord.data.total, "39.98")

                local notes = assert(wc_service.list_order_notes({ connection_id = id, order_id = 501, type = "internal" }))
                test.eq(notes.data[1].note, "Packed")

                local custs = assert(wc_service.list_customers({ connection_id = id, orderby = "registered_date" }))
                test.eq(custs.data[1].email, "ada@example.test")

                local coups = assert(wc_service.list_coupons({ connection_id = id }))
                test.eq(coups.data[1].code, "save20")

                local rep = assert(wc_service.get_sales_report({ connection_id = id, date_min = "2026-01-01", date_max = "2026-01-31" }))
                test.eq(rep.data.total_sales, "1250.50")
                test.eq(rep.data.totals["2026-01-01"].orders, 2)

                -- Invalid inputs rejected before HTTP.
                local _, bad_id_err = wc_service.get_product({ connection_id = id, id = 0 })
                test.is_true(errors.is(bad_id_err, errors.INVALID))
                local _, bad_date_err = wc_service.get_sales_report({ connection_id = id, date_min = "2026-02-30" })
                test.is_true(errors.is(bad_date_err, errors.INVALID))
                local _, bad_range_err = wc_service.get_sales_report({ connection_id = id, date_min = "2026-05-01", date_max = "2026-04-01" })
                test.is_true(errors.is(bad_range_err, errors.INVALID))
            end)

            -- Reject non-array list objects, reject empty sales report [], and accept product status="trash".
            with_http(function(_method, url, _opts)
                local path = assert(url:match("/wp%-json/wc/v3([^?]+)"))
                if path == "/products" then
                    if url:find("status=trash", 1, true) then
                        return { status_code = 200, headers = { ["X-WP-Total"] = "0", ["X-WP-TotalPages"] = "0" }, body = "[]" }
                    end
                    return { status_code = 200, body = '{"unexpected":"object"}' }
                elseif path == "/reports/sales" then
                    return { status_code = 200, body = "[]" }
                end
                return { status_code = 404, body = "{}" }
            end, function()
                local trash_ok = assert(wc_service.list_products({ connection_id = id, status = "trash" }))
                test.is_true(trash_ok.success)
                test.eq(#trash_ok.data, 0)

                local bad_list = assert(wc_service.list_products({ connection_id = id }))
                test.is_false(bad_list.success)

                local empty_rep = assert(wc_service.get_sales_report({ connection_id = id }))
                test.is_false(empty_rep.success)
            end)
        end)

        test.it("enforces confirm=true, wc_access_mode=read_write, and non-retryable post-2xx errors on direct writes", function()
            local id_ro = register_conn({ wc_access_mode = "read_only" })
            local id_rw = register_conn({ wc_access_mode = "read_write" })
            local calls = 0

            with_http(function(method, url, opts)
                calls = calls + 1
                local path = assert(url:match("/wp%-json/wc/v3([^?]+)"))
                local decoded = opts.body and json.decode(opts.body) or {}
                if method == "POST" and path == "/products" then
                    test.eq(decoded.status, "draft")
                    test.eq(decoded.type, "simple")
                    if decoded.name == "AmbiguousProduct" then
                        return { status_code = 201, body = '{"status":"draft"}' } -- missing id!
                    end
                    if decoded.name == "NonJsonProduct" then
                        return { status_code = 201, body = "<html>proxy</html>" }
                    end
                    return { status_code = 201, body = json.encode({ id = 700, name = decoded.name, status = decoded.status, sku = decoded.sku }) }
                elseif method == "PUT" and path == "/products/700" then
                    return { status_code = 200, body = json.encode({ id = 700, name = "Updated Widget", status = "publish", regular_price = "29.99" }) }
                elseif method == "PUT" and path == "/orders/501" then
                    return { status_code = 200, body = json.encode({ id = 501, status = decoded.status }) }
                elseif method == "POST" and path == "/orders/501/notes" then
                    return { status_code = 201, body = json.encode({ id = 88, note = decoded.note, customer_note = decoded.customer_note }) }
                elseif method == "POST" and path == "/coupons" then
                    if decoded.code == "dupe" then
                        return { status_code = 400, body = '{"code":"woocommerce_rest_coupon_code_already_exists","message":"exists"}' }
                    end
                    return { status_code = 201, body = json.encode({ id = 900, code = decoded.code, amount = decoded.amount, discount_type = decoded.discount_type }) }
                end
                return { status_code = 404, body = "{}" }
            end, function()
                -- Missing confirm=true fails before HTTP.
                local _, no_confirm = wc_service.create_product({ connection_id = id_rw, name = "NoConfirm" })
                test.is_true(errors.is(no_confirm, errors.INVALID))
                test.eq(calls, 0)

                -- read_only connection fails closed with PERMISSION_DENIED before HTTP.
                local _, ro_err = wc_service.create_product({ connection_id = id_ro, confirm = true, name = "Blocked" })
                test.is_true(errors.is(ro_err, errors.PERMISSION_DENIED))
                test.eq(calls, 0)

                -- All 5 mutations succeed under read_write + confirm=true.
                local created = assert(wc_service.create_product({ connection_id = id_rw, confirm = true, name = "Starter Kit", sku = "SK-1", regular_price = "49.00" }))
                test.eq(created.data.id, 700)
                test.eq(created.data.status, "draft")

                local updated = assert(wc_service.update_product({ connection_id = id_rw, confirm = true, id = 700, status = "publish", regular_price = "29.99" }))
                test.eq(updated.data.status, "publish")

                local ord = assert(wc_service.update_order_status({ connection_id = id_rw, confirm = true, id = 501, status = "completed" }))
                test.eq(ord.data.status, "completed")
                local _, trash_err = wc_service.update_order_status({ connection_id = id_rw, confirm = true, id = 501, status = "trash" })
                test.is_true(errors.is(trash_err, errors.INVALID))

                local note = assert(wc_service.create_order_note({ connection_id = id_rw, confirm = true, order_id = 501, note = "Shipped via DHL", customer_note = true }))
                test.eq(note.data.id, 88)
                test.is_true(note.data.customer_note)

                local coup = assert(wc_service.create_coupon({ connection_id = id_rw, confirm = true, code = "SPRING15", discount_type = "percent", amount = "15" }))
                test.eq(coup.data.code, "spring15")
                local _, pct_err = wc_service.create_coupon({ connection_id = id_rw, confirm = true, code = "BADPCT", discount_type = "percent", amount = "150" })
                test.is_true(errors.is(pct_err, errors.INVALID))
                local _, dupe_err = wc_service.create_coupon({ connection_id = id_rw, confirm = true, code = "DUPE", amount = "10.00" })
                test.is_true(errors.is(dupe_err, errors.CONFLICT))

                -- Post-2xx ambiguous/malformed & non-JSON MUST be NON-RETRYABLE for direct callers!
                local _, amb_err = wc_service.create_product({ connection_id = id_rw, confirm = true, name = "AmbiguousProduct" })
                test.is_true(errors.is(amb_err, errors.UNAVAILABLE))
                test.eq(amb_err:retryable(), false)

                local _, nj_err = wc_service.create_product({ connection_id = id_rw, confirm = true, name = "NonJsonProduct" })
                test.is_true(errors.is(nj_err, errors.UNAVAILABLE))
                test.eq(nj_err:retryable(), false)
            end)
        end)

        test.it("verifies X-WC-Webhook-Signature with constant-time HMAC-SHA256, zero egress, and payload normalization", function()
            -- Assert zero HTTP egress policies on both webhook entries.
            for _, entry_id in ipairs({
                "kickside.wordpress.woocommerce:verify_wc_webhook_signature",
                "kickside.wordpress.traits:wc_verify_webhook",
            }) do
                local entry = assert(registry.get(entry_id), entry_id)
                local policies = entry.data.security.policies
                test.is_true(has_item(policies, "kickside.wordpress.security:secret_context_dispatch"), entry_id)
                test.is_true(has_item(policies, "kickside.wordpress.security:secret_context_read"), entry_id)
                test.is_false(has_item(policies, "kickside.wordpress.security:deny_private_http"), entry_id .. " must have zero HTTP egress")
                test.is_false(has_item(policies, "kickside.wordpress.security:deny_plain_http"), entry_id .. " must have zero HTTP egress")
            end

            local id = register_conn({ wc_webhook_secret = WH_SECRET })
            local raw_body = '{"id":501,"status":"completed","date_modified_gmt":"2026-03-01T10:00:00"}'
            local valid_sig = sign_wc(WH_SECRET, raw_body)
            local headers = {
                ["X-WC-Webhook-Topic"] = "order.updated",
                ["X-WC-Webhook-Delivery-ID"] = "deliv-42",
                ["X-WC-Webhook-ID"] = "7",
                ["X-WC-Webhook-Source"] = "https://shop.example.com/",
                ["X-WC-Webhook-Signature"] = valid_sig,
            }

            local res, err = wc_webhook.verify_wc_webhook_signature({
                connection_id = id, payload = raw_body, headers = headers, normalize = true,
            })
            test.is_nil(err)
            test.is_true(res.success)
            test.is_true(res.valid)
            test.eq(res.normalized.resource, "order")
            test.eq(res.normalized.event, "updated")
            test.eq(res.normalized.entity_id, 501)
            test.eq(res.normalized.delivery_id, "deliv-42")

            -- Tampered body fails verification.
            local tampered = assert(wc_webhook.verify_wc_webhook_signature({
                connection_id = id, payload = raw_body .. " ", signature = valid_sig,
            }))
            test.is_true(tampered.success)
            test.is_false(tampered.valid)

            -- Missing secret fails closed.
            local id_no_wh = register_conn({})
            local _, missing_err = wc_webhook.verify_wc_webhook_signature({
                connection_id = id_no_wh, payload = raw_body, signature = valid_sig,
            })
            test.is_true(errors.is(missing_err, errors.INVALID))

            -- Ping payload normalized cleanly.
            local ping = assert(wc_webhook.normalize_wc_webhook_payload({ payload = "webhook_id=42", headers = {} }))
            test.is_true(ping.is_ping)
            test.eq(ping.webhook_id, 42)

            -- Valid HMAC over malformed JSON surfaces normalization error when normalize=true.
            local bad_json = "{not-valid-json"
            local bad_json_sig = sign_wc(WH_SECRET, bad_json)
            local norm_res, norm_err = wc_webhook.verify_wc_webhook_signature({
                connection_id = id, payload = bad_json, signature = bad_json_sig, normalize = true,
            })
            test.is_nil(norm_res)
            test.is_true(errors.is(norm_err, errors.INVALID))
        end)

        test.it("syncs wc_products, wc_orders, and wc_customers with exclusive modified_after overlap, non-monotonic hash convergence, and 2-pass verified reconcile", function()
            local id = register_conn({})
            local modified = "2026-04-01T12:00:00"
            local modified_z = modified .. "Z"
            local prod1 = { id = 11, name = "Alpha", status = "publish", price = "10.00", date_modified_gmt = modified }
            local prod2 = { id = 12, name = "Beta", status = "publish", price = "20.00", date_modified_gmt = modified }
            local prod3 = { id = 13, name = "Old", status = "trash", price = "5.00", date_modified_gmt = modified }
            local prod4: any = nil
            local cust1 = { id = 77, email = "ada@example.test", first_name = "Ada", billing = { city = "London" }, date_created_gmt = "2026-01-01T00:00:00", date_modified_gmt = "2026-04-01T00:00:00" }

            local function decode_param(url: string, key: string): string?
                local raw = url:match("[?&]" .. key .. "=([^&]+)")
                if not raw then return nil end
                return (raw:gsub("%%(%x%x)", function(hex: string) return string.char(tonumber(hex, 16) :: number) end))
            end

            local function filter_by_status(rows: { any }, url: string): { any }
                local status_param = decode_param(url, "status") or "any"
                local out: { any } = {}
                for _, r in ipairs(rows) do
                    local st = tostring(r.status or "")
                    -- Strictly mirror WooCommerce WP_Query: `status=any` EXCLUDES `trash`!
                    if status_param == "any" then
                        if st ~= "trash" then out[#out + 1] = r end
                    elseif st == status_param then
                        out[#out + 1] = r
                    end
                end
                return out
            end

            local function filter_by_exclusive_modified_after(rows: { any }, url: string): { any }
                local ma = decode_param(url, "modified_after")
                if not ma then return rows end
                local out: { any } = {}
                for _, r in ipairs(rows) do
                    local ts = tostring(r.date_modified_gmt or "") .. "Z"
                    -- Strictly mirror WooCommerce WP_Date_Query exclusive `after` (>).
                    if ts > ma then
                        out[#out + 1] = r
                    end
                end
                return out
            end

            local function paged_reply(rows: { any }, url: string): Reply
                local page_num = tonumber(decode_param(url, "page")) or 1
                local per_page = tonumber(decode_param(url, "per_page")) or 20
                local total = #rows
                local total_pages = math.max(0, math.ceil(total / per_page))
                local slice: { any } = {}
                local start_i = (page_num - 1) * per_page + 1
                local end_i = math.min(total, start_i + per_page - 1)
                for i = start_i, end_i do
                    slice[#slice + 1] = rows[i]
                end
                return {
                    status_code = 200,
                    headers = { ["X-WP-Total"] = tostring(total), ["X-WP-TotalPages"] = tostring(total_pages) },
                    body = json.encode(slice),
                }
            end

            local function all_products(): { any }
                local list: { any } = { prod1, prod2, prod3 }
                if prod4 then list[#list + 1] = prod4 end
                return list
            end

            -- Helper to drain all pages + trash pass of an incremental sweep.
            local function drain_pull(pull_fn: (any) -> any, config: any, limit: integer, start_cursor: any): ({ any }, any)
                local collected: { any } = {}
                local cur = start_cursor
                for _ = 1, 10 do
                    local res = pull_fn({ config = config, limit = limit, cursor = cur })
                    test.is_true(res.success, tostring(res.error and res.error.message))
                    for _, item in ipairs(res.items or {}) do
                        collected[#collected + 1] = item
                    end
                    cur = res.next_cursor
                    if not res.has_more then return collected, cur end
                end
                error("pull sweep did not terminate within 10 pages")
            end

            with_http(function(_method, url, _opts)
                local path = assert(url:match("/wp%-json/wc/v3([^?]+)"))
                if path == "/products" then
                    local by_status = filter_by_status(all_products(), url)
                    if url:find("orderby=id", 1, true) then
                        test.is_nil((url:find("modified_after=", 1, true)))
                        return paged_reply(by_status, url)
                    end
                    return paged_reply(filter_by_exclusive_modified_after(by_status, url), url)
                elseif path == "/orders" then
                    local orders = {
                        { id = 501, status = "processing", total = "30.00", date_modified_gmt = modified },
                        { id = 502, status = "trash", total = "15.00", date_modified_gmt = modified },
                    }
                    local by_status = filter_by_status(orders, url)
                    if url:find("orderby=id", 1, true) then
                        return paged_reply(by_status, url)
                    end
                    return paged_reply(filter_by_exclusive_modified_after(by_status, url), url)
                elseif path == "/customers" then
                    test.is_nil((url:find("modified_after=", 1, true)))
                    test.contains(url, "orderby=id")
                    return paged_reply({ cust1 }, url)
                end
                return { status_code = 404, body = "{}" }
            end, function()
                -- 1) Initial 2-phase sweep (active `status=any` excludes trash, followed by explicit `status=trash` pass!).
                local p1 = wc_source.pull_wc_products({ config = { connection_id = id }, limit = 1 })
                test.is_true(p1.success)
                test.is_true(p1.has_more)
                test.eq(#p1.items, 1)
                test.eq(p1.items[1].item_key, "https://shop.example.com#wc_product:11")
                test.eq(p1.items[1].op, "upsert")

                local p2 = wc_source.pull_wc_products({ config = { connection_id = id }, limit = 1, cursor = p1.next_cursor })
                test.is_true(p2.success)
                test.is_true(p2.has_more) -- transitions to status=trash pass!
                test.eq(#p2.items, 1)
                test.eq(p2.items[1].item_key, "https://shop.example.com#wc_product:12")
                test.eq(p2.next_cursor.status, "trash")

                local p3 = wc_source.pull_wc_products({ config = { connection_id = id }, limit = 1, cursor = p2.next_cursor })
                test.is_true(p3.success)
                test.is_false(p3.has_more)
                test.eq(#p3.items, 1)
                test.eq(p3.items[1].item_key, "https://shop.example.com#wc_product:13")
                test.eq(p3.items[1].op, "delete")
                test.eq(p3.next_cursor.watermark, modified_z)

                -- Reject config.status == "trash" consistently on both pull and reconcile.
                local bad_pull = wc_source.pull_wc_products({ config = { connection_id = id, status = "trash" }, limit = 10 })
                test.is_false(bad_pull.success)
                test.eq(bad_pull.error.code, "invalid_config")
                local bad_rec = wc_source.wc_products_keys({ config = { connection_id = id, status = "trash" }, limit = 10 })
                test.is_false(bad_rec.success)
                test.eq(bad_rec.error.code, "invalid_config")

                -- 2) Finding 1 regression: a brand-new product modified later in the EXACT SAME SECOND
                --    as prev_wm MUST NOT be lost under strict exclusive `ts > modified_after`!
                prod4 = { id = 14, name = "SameSecondNew", status = "publish", price = "44.00", date_modified_gmt = modified }
                local s_a_items, s_a_cursor = drain_pull(wc_source.pull_wc_products, { connection_id = id }, 10, p3.next_cursor)
                test.eq(#s_a_items, 1)
                test.eq(s_a_items[1].item_key, "https://shop.example.com#wc_product:14")

                -- Re-pulling unchanged state emits 0 items across both active + trash passes.
                local s_empty_items, s_empty_cursor = drain_pull(wc_source.pull_wc_products, { connection_id = id }, 10, s_a_cursor)
                test.eq(#s_empty_items, 0)

                -- 3) Finding 2 regression: same-second edit that produces a LEXICOGRAPHICALLY SMALLER
                --    SHA-256 source_version MUST emit ONCE and then converge to 0 items (no infinite loop!).
                local v_before = p1.items[1].source_version
                local chosen_price: string? = nil
                local conn_local = assert(transport.connect(id))
                for n = 1, 200 do
                    local candidate = string.format("%.2f", 100 + n)
                    prod1.price = candidate
                    local proj = assert(wc_service.project_product(conn_local, prod1))
                    local cand_ver = modified_z .. ":" .. tostring(proj.version)
                    if cand_ver < v_before then
                        chosen_price = candidate
                        break
                    end
                end
                assert(chosen_price, "expected to find a same-second edit with lexicographically smaller hash")
                prod1.price = chosen_price

                local s_edit_items, s_edit_cursor = drain_pull(wc_source.pull_wc_products, { connection_id = id }, 10, s_empty_cursor)
                test.eq(#s_edit_items, 1)
                test.eq(s_edit_items[1].item_key, "https://shop.example.com#wc_product:11")
                test.is_true(s_edit_items[1].source_version < v_before)

                -- Immediately subsequent pull MUST emit 0 items (convergence proven!).
                local s_conv_items, s_conv_cursor = drain_pull(wc_source.pull_wc_products, { connection_id = id }, 10, s_edit_cursor)
                test.eq(#s_conv_items, 0)

                -- Cursor size is strictly bounded well below 256 KiB.
                local encoded_cursor = json.encode(s_conv_cursor)
                test.is_true(#encoded_cursor < 256 * 1024)

                -- 4) 2-pass verified reconcile for products (excludes trash id 13), orders (excludes trash id 502), and customers.
                local r0 = wc_source.wc_products_keys({ config = { connection_id = id }, limit = 10 })
                test.is_true(r0.success)
                test.is_true(r0.has_more) -- initial cursor reset
                local r1 = wc_source.wc_products_keys({ config = { connection_id = id }, limit = 10, cursor = r0.next_cursor })
                test.is_true(r1.success)
                test.is_true(r1.has_more) -- pass 1 -> pass 2
                test.eq(#r1.keys, 3)
                local r2 = wc_source.wc_products_keys({ config = { connection_id = id }, limit = 10, cursor = r1.next_cursor })
                test.is_true(r2.success)
                test.is_false(r2.has_more) -- pass 2 matches pass 1
                test.eq(#r2.keys, 3)

                -- Orders pull (active + trash delete) + 2-pass reconcile (live order 501 only).
                local o_items = drain_pull(wc_source.pull_wc_orders, { connection_id = id }, 10, nil)
                test.eq(#o_items, 2)
                test.eq(o_items[1].item_key, "https://shop.example.com#wc_order:501")
                test.eq(o_items[1].op, "upsert")
                test.eq(o_items[2].item_key, "https://shop.example.com#wc_order:502")
                test.eq(o_items[2].op, "delete")
                local ok0 = wc_source.wc_orders_keys({ config = { connection_id = id }, limit = 10 })
                local ok1 = wc_source.wc_orders_keys({ config = { connection_id = id }, limit = 10, cursor = ok0.next_cursor })
                local ok2 = wc_source.wc_orders_keys({ config = { connection_id = id }, limit = 10, cursor = ok1.next_cursor })
                test.is_false(ok2.has_more)
                test.eq(#ok2.keys, 1)
                test.eq(ok2.keys[1], "https://shop.example.com#wc_order:501")

                -- Customers pull + deterministic version change + 2-pass reconcile.
                local c1 = wc_source.pull_wc_customers({ config = { connection_id = id }, limit = 10 })
                test.is_true(c1.success)
                test.eq(c1.items[1].item_key, "https://shop.example.com#wc_customer:77")
                cust1.billing.city = "Cambridge"
                local c2 = wc_source.pull_wc_customers({ config = { connection_id = id }, limit = 10 })
                test.is_true(c2.items[1].source_version ~= c1.items[1].source_version)
                local ck0 = wc_source.wc_customers_keys({ config = { connection_id = id }, limit = 10 })
                local ck1 = wc_source.wc_customers_keys({ config = { connection_id = id }, limit = 10, cursor = ck0.next_cursor })
                local ck2 = wc_source.wc_customers_keys({ config = { connection_id = id }, limit = 10, cursor = ck1.next_cursor })
                test.is_false(ck2.has_more)
                test.eq(ck2.keys[1], "https://shop.example.com#wc_customer:77")
            end)

            -- 4b) Audit R2 regression: backfill_since watermark MUST NOT regress when
            --     OVERLAP_SECONDS returns a row inside [backfill_since - 60s, backfill_since),
            --     and 403 during trash pass gracefully finishes the sweep without error.
            local bf_since = "2026-04-01T12:00:00Z"
            local pre_bf_row = { id = 91, name = "PreBackfill", status = "publish", price = "5.00", date_modified_gmt = "2026-04-01T11:59:30" }
            with_http(function(_method, url, _opts)
                if url:find("status=trash", 1, true) then
                    return { status_code = 403, body = '{"code":"woocommerce_rest_cannot_view"}' }
                end
                local filtered = filter_by_exclusive_modified_after(filter_by_status({ pre_bf_row }, url), url)
                return paged_reply(filtered, url)
            end, function()
                local bf_items, bf_cursor = drain_pull(wc_source.pull_wc_products, {
                    connection_id = id,
                    backfill_since = bf_since,
                }, 10, nil)
                test.eq(#bf_items, 0)
                test.eq(bf_cursor.watermark, bf_since)
            end)

            -- 5) Finding 3 regression: mid-reconcile deletion/drift (X-WP-Total change,
            --    rest_post_invalid_page_number on page>1, pass-2 digest mismatch) MUST restart,
            --    and mid-reconcile filter (status/role) change MUST fail with invalid_config!
            local mode = "total_drift"
            with_http(function(_method, url, _opts)
                if mode == "total_drift" then
                    if url:find("page=2", 1, true) then
                        -- Total shrank from 2 to 1 mid-sweep!
                        return { status_code = 200, headers = { ["X-WP-Total"] = "1", ["X-WP-TotalPages"] = "1" }, body = json.encode({ prod2 }) }
                    end
                    return { status_code = 200, headers = { ["X-WP-Total"] = "2", ["X-WP-TotalPages"] = "2" }, body = json.encode({ prod1 }) }
                elseif mode == "invalid_page" then
                    if url:find("page=2", 1, true) then
                        return { status_code = 400, body = '{"code":"rest_post_invalid_page_number","message":"out of range"}' }
                    end
                    return { status_code = 200, headers = { ["X-WP-Total"] = "2", ["X-WP-TotalPages"] = "2" }, body = json.encode({ prod1 }) }
                elseif mode == "pass2_drift_p1" then
                    return { status_code = 200, headers = { ["X-WP-Total"] = "1", ["X-WP-TotalPages"] = "1" }, body = json.encode({ prod1 }) }
                elseif mode == "pass2_drift_p2" then
                    return { status_code = 200, headers = { ["X-WP-Total"] = "1", ["X-WP-TotalPages"] = "1" }, body = json.encode({ prod2 }) }
                end
                return { status_code = 404, body = "{}" }
            end, function()
                local cfg = { connection_id = id, status = "publish" }
                -- Total drift between page 1 and page 2 restarts reconcile!
                local i0 = wc_source.wc_products_keys({ config = cfg, limit = 1 })
                local i1 = wc_source.wc_products_keys({ config = cfg, limit = 1, cursor = i0.next_cursor })
                test.is_true(i1.has_more)
                test.eq(i1.next_cursor.page, 2)
                local i2 = wc_source.wc_products_keys({ config = cfg, limit = 1, cursor = i1.next_cursor })
                test.is_true(i2.has_more)
                test.eq(#i2.keys, 0)
                test.eq(i2.next_cursor.page, 1)
                test.eq(i2.next_cursor.pass, 1)

                -- rest_post_invalid_page_number on page > 1 restarts instead of completing!
                mode = "invalid_page"
                local j1 = wc_source.wc_products_keys({ config = cfg, limit = 1, cursor = i0.next_cursor })
                local j2 = wc_source.wc_products_keys({ config = cfg, limit = 1, cursor = j1.next_cursor })
                test.is_true(j2.has_more)
                test.eq(#j2.keys, 0)
                test.eq(j2.next_cursor.page, 1)

                -- Pass-2 key set mismatch restarts instead of completing!
                mode = "pass2_drift_p1"
                local k1 = wc_source.wc_products_keys({ config = cfg, limit = 1, cursor = i0.next_cursor })
                test.eq(k1.next_cursor.pass, 2)
                mode = "pass2_drift_p2"
                local k2 = wc_source.wc_products_keys({ config = cfg, limit = 1, cursor = k1.next_cursor })
                test.is_true(k2.has_more)
                test.eq(#k2.keys, 0)
                test.eq(k2.next_cursor.pass, 1)

                -- Mid-reconcile filter change (status: publish -> draft) fails with invalid_config!
                local scope_err = wc_source.wc_products_keys({
                    config = { connection_id = id, status = "draft" },
                    limit = 1,
                    cursor = i1.next_cursor,
                })
                test.is_false(scope_err.success)
                test.eq(scope_err.error.code, "invalid_config")

                -- Mid-reconcile customer role filter change fails with invalid_config!
                local c_init = wc_source.wc_customers_keys({ config = { connection_id = id, role = "customer" }, limit = 1 })
                local c_scope_err = wc_source.wc_customers_keys({
                    config = { connection_id = id, role = "all" },
                    limit = 1,
                    cursor = c_init.next_cursor,
                })
                test.is_false(c_scope_err.success)
                test.eq(c_scope_err.error.code, "invalid_config")
            end)
        end)

        test.it("enforces round/write.lua at_most_once semantics on wc_product_sink through the real writable contract", function()
            local id_ro = register_conn({ wc_access_mode = "read_only" })
            local id_rw = register_conn({ wc_access_mode = "read_write" })
            local writable = assert(contract.get("kickside.data:writable"))

            -- 1) Pre-send read_only refusal: permission_denied, retriable=false, scope="connection", 0 HTTP calls.
            local http_calls = 0
            with_http(function()
                http_calls = http_calls + 1
                return { status_code = 201, body = '{"id":1}' }
            end, function()
                local ro_inst = assert(writable:with_context({ component_id = id_ro }):open("kickside.wordpress.sink:wc_product_sink"))
                local ro_res = assert(ro_inst:write({
                    origin = "auto-1", automation_ref = { id = "auto-1" }, sink_op = "upsert",
                    config = { connection_id = id_ro }, input = { name = "Blocked" },
                    identity_key = "k1", idempotency_key = "d1",
                }))
                test.is_false(ro_res.success)
                test.eq(ro_res.error.code, "permission_denied")
                test.eq(ro_res.error.retriable, false)
                test.eq(ro_res.error.scope, "connection")
                test.eq(http_calls, 0)

                -- Mismatched origin rejected.
                local rw_inst = assert(writable:with_context({ component_id = id_rw }):open("kickside.wordpress.sink:wc_product_sink"))
                local bad_origin = assert(rw_inst:write({
                    origin = "wrong", automation_ref = { id = "auto-1" }, sink_op = "upsert",
                    config = { connection_id = id_rw }, input = { name = "X" },
                }))
                test.is_false(bad_origin.success)
            end)

            -- 2) Create, update, foreign dest_ref conflict, post-2xx UNCERTAIN, and 429 rate_limited via wc_sink.
            local created_ref: any = nil
            local created_ver: string? = nil

            with_http(function(method, url, opts)
                local path = assert(url:match("/wp%-json/wc/v3([^?]+)"))
                local body = opts.body and json.decode(opts.body) or {}
                if method == "POST" and path == "/products" then
                    if body.name == "Malformed2xx" then
                        return { status_code = 201, body = '{"status":"draft"}' }
                    elseif body.name == "NonJson2xx" then
                        return { status_code = 200, body = "<html>ok</html>" }
                    elseif body.name == "RateLimited" then
                        return { status_code = 429, headers = { ["Retry-After"] = "5" }, body = "{}" }
                    end
                    return {
                        status_code = 201,
                        body = json.encode({ id = 808, name = body.name, sku = body.sku, status = "draft", date_modified_gmt = "2026-04-02T00:00:00" }),
                    }
                elseif method == "PUT" and path == "/products/808" then
                    return {
                        status_code = 200,
                        body = json.encode({ id = 808, name = body.name or "Sink Prod", sku = body.sku, status = "publish", date_modified_gmt = "2026-04-02T01:00:00" }),
                    }
                end
                return { status_code = 404, body = "{}" }
            end, function()
                local created = assert(wc_sink.write({
                    origin = "auto-1", automation_ref = { id = "auto-1" }, sink_op = "upsert",
                    config = { connection_id = id_rw }, input = { name = "Sink Prod", sku = "SP-1", regular_price = "12.50" },
                    identity_key = "k1", idempotency_key = "d1",
                }))
                test.is_true(created.success, tostring(created.error and created.error.message))
                test.eq(created.result, "created")
                test.eq(created.dest_ref.entity, "wc_product")
                test.eq(created.dest_ref.id, 808)
                test.not_nil(created.dest_version)
                created_ref, created_ver = created.dest_ref, created.dest_version

                local updated = assert(wc_sink.write({
                    origin = "auto-1", automation_ref = { id = "auto-1" }, sink_op = "upsert",
                    config = { connection_id = id_rw }, input = { status = "publish" },
                    dest_ref = created_ref, dest_version = created_ver,
                    identity_key = "k1", idempotency_key = "d2",
                }))
                test.is_true(updated.success)
                test.eq(updated.result, "updated")
                test.eq(updated.dest_ref.status, "publish")

                -- Foreign dest_ref fails closed as conflict.
                local foreign = assert(wc_sink.write({
                    origin = "auto-1", automation_ref = { id = "auto-1" }, sink_op = "upsert",
                    config = { connection_id = id_rw }, input = { status = "publish" },
                    dest_ref = { entity = "wc_product", id = 808, site = "https://other.example.com", component_id = id_rw, origin = "auto-1" },
                }))
                test.is_false(foreign.success)
                test.eq(foreign.error.code, "conflict")
                test.eq(foreign.error.retriable, false)

                -- Post-2xx malformed & non-JSON -> provider_unavailable, retriable=true, scope="provider" (UNCERTAIN!).
                for _, name in ipairs({ "Malformed2xx", "NonJson2xx" }) do
                    local unc = assert(wc_sink.write({
                        origin = "auto-1", automation_ref = { id = "auto-1" }, sink_op = "upsert",
                        config = { connection_id = id_rw }, input = { name = name },
                    }))
                    test.is_false(unc.success)
                    test.eq(unc.error.code, "provider_unavailable")
                    test.eq(unc.error.retriable, true)
                    test.eq(unc.error.scope, "provider")
                end

                -- 429 preserves rate_limited + Retry-After.
                local rl = assert(wc_sink.write({
                    origin = "auto-1", automation_ref = { id = "auto-1" }, sink_op = "upsert",
                    config = { connection_id = id_rw }, input = { name = "RateLimited" },
                }))
                test.is_false(rl.success)
                test.eq(rl.error.code, "rate_limited")
                test.eq(rl.error.scope, "capacity")
                test.eq(rl.retry_after_ms, 5000)
            end)
        end)

        test.it("enforces live narrow-scope policies and closed schemas for all 15 WooCommerce tools with zero privilege escalation", function()
            local read_tools = {
                "wc_list_products", "wc_get_product", "wc_list_product_variations",
                "wc_list_orders", "wc_get_order", "wc_list_order_notes",
                "wc_list_customers", "wc_list_coupons", "wc_get_sales_report",
                "wc_verify_webhook",
            }
            local write_tools = {
                "wc_create_product", "wc_update_product", "wc_update_order_status",
                "wc_create_order_note", "wc_create_coupon",
            }

            for _, name in ipairs(read_tools) do
                local id = "kickside.wordpress.traits:" .. name
                local e = assert(registry.get(id), id)
                test.eq(e.meta.type, "tool", id)
                test.is_true(e.meta.public, id)
                local ischema, ierr = json.decode(tostring(e.meta.input_schema))
                test.is_nil(ierr, id)
                test.is_false(ischema.additionalProperties, id)
                local oschema, oerr = json.decode(tostring(e.meta.output_schema))
                test.is_nil(oerr, id)
                test.is_false(oschema.additionalProperties, id)
                test.is_true(has_item(e.meta.mcp.required_scopes, "state.read"), id)
                test.is_false(has_item(e.meta.mcp.required_scopes, "state.write"), id)
            end

            for _, name in ipairs(write_tools) do
                local id = "kickside.wordpress.traits:" .. name
                local e = assert(registry.get(id), id)
                test.eq(e.meta.type, "tool", id)
                test.is_true(e.meta.public, id)
                test.is_true(type(e.meta.approval) == "table" and e.meta.approval.required == true and e.meta.approval.approve_all == true, id)
                local ischema, ierr = json.decode(tostring(e.meta.input_schema))
                test.is_nil(ierr, id)
                test.is_false(ischema.additionalProperties, id)
                test.is_true(has_item(ischema.required, "confirm"), id .. " must require confirm")
                test.is_true(has_item(e.meta.mcp.required_scopes, "state.read"), id)
                test.is_true(has_item(e.meta.mcp.required_scopes, "state.write"), id)
            end

            -- Live narrow-scope dispatch verification.
            local conn_id = register_conn({ wc_webhook_secret = WH_SECRET })
            local actor = assert(security.new_actor(ACTOR, {}))
            local member = assert(security.policy("kickside.wordpress.security:module_access"))
            local comp_rt = assert(security.policy("app:member_component_runtime"))
            local reader_scope = assert(security.new_scope({
                member, comp_rt, assert(security.policy("kickside.wordpress.security:commerce_reader_tools")),
            }))
            local manager_scope = assert(security.new_scope({
                member, comp_rt,
                assert(security.policy("kickside.wordpress.security:commerce_manager_tools")),
                assert(security.policy("kickside.wordpress.security:commerce_writable_bindings")),
            }))

            -- commerce_reader CAN call wc_verify_webhook live under narrow scope, and is DENIED write tools & WP tools.
            local raw_body = '{"id":1}'
            local sig = sign_wc(WH_SECRET, raw_body)
            local ok_wh, ok_err = funcs.new():with_actor(actor):with_scope(reader_scope):call("app:member_call", {
                target = "kickside.wordpress.traits:wc_verify_webhook",
                args = { connection_id = conn_id, payload = raw_body, signature = sig },
            })
            test.is_nil(ok_err, tostring(ok_err))
            test.is_true(ok_wh.valid)

            for _, denied in ipairs({
                "kickside.wordpress.traits:wc_create_product",
                "kickside.wordpress.traits:wc_update_order_status",
                "kickside.wordpress.traits:wc_create_coupon",
                "kickside.wordpress.traits:write_tool",
                "kickside.wordpress.traits:settings_update",
                "kickside.wordpress.sink:wc_product_write",
            }) do
                local v, e = funcs.new():with_actor(actor):with_scope(reader_scope):call("app:member_call", {
                    target = denied, args = { connection_id = conn_id },
                })
                test.is_nil(v, "commerce_reader must not call " .. denied)
                test.is_true(errors.is(e, errors.PERMISSION_DENIED), denied .. ": " .. tostring(e))
            end

            -- commerce_manager is DENIED read tools and all WP tools.
            for _, denied in ipairs({
                "kickside.wordpress.traits:wc_list_products",
                "kickside.wordpress.traits:wc_verify_webhook",
                "kickside.wordpress.traits:read_tool",
                "kickside.wordpress.traits:write_tool",
                "kickside.wordpress.sink:draft_write",
            }) do
                local v, e = funcs.new():with_actor(actor):with_scope(manager_scope):call("app:member_call", {
                    target = denied, args = { connection_id = conn_id },
                })
                test.is_nil(v, "commerce_manager must not call " .. denied)
                test.is_true(errors.is(e, errors.PERMISSION_DENIED), denied .. ": " .. tostring(e))
            end

            -- Existing 5 WordPress grants are ALL DENIED every WooCommerce tool (zero privilege escalation!).
            for _, wp_grant in ipairs({ "reader", "editor", "publisher", "moderator", "administrator" }) do
                local wp_scope = assert(security.new_scope({
                    member, comp_rt, assert(security.policy("kickside.wordpress.security:" .. wp_grant .. "_tools")),
                }))
                for _, wc_tool in ipairs({
                    "kickside.wordpress.traits:wc_list_products",
                    "kickside.wordpress.traits:wc_create_product",
                    "kickside.wordpress.traits:wc_verify_webhook",
                }) do
                    local v, e = funcs.new():with_actor(actor):with_scope(wp_scope):call("app:member_call", {
                        target = wc_tool, args = { connection_id = conn_id },
                    })
                    test.is_nil(v, wp_grant .. " must not call " .. wc_tool)
                    test.is_true(errors.is(e, errors.PERMISSION_DENIED), wp_grant .. " -> " .. wc_tool)
                end
            end
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
