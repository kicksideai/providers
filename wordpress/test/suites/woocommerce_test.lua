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

        test.it("discovers WooCommerce collections only when /wp-json/ advertises wc/v3 and projects commerce account traits", function()
            local id = register_conn({})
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
        end)

        test.it("syncs wc_products, wc_orders, and wc_customers with bounded cursors, tie handling, and reconcile keys", function()
            local id = register_conn({})
            local modified = "2026-04-01T12:00:00"
            local prod1 = { id = 11, name = "Alpha", status = "publish", price = "10.00", date_modified_gmt = modified }
            local prod2 = { id = 12, name = "Beta", status = "publish", price = "20.00", date_modified_gmt = modified }
            local prod3 = { id = 13, name = "Old", status = "trash", price = "5.00", date_modified_gmt = modified }
            local cust1 = { id = 77, email = "ada@example.test", first_name = "Ada", billing = { city = "London" }, date_created_gmt = "2026-01-01T00:00:00", date_modified_gmt = "2026-04-01T00:00:00" }

            with_http(function(_method, url, _opts)
                local path = assert(url:match("/wp%-json/wc/v3([^?]+)"))
                if path == "/products" then
                    if url:find("orderby=id", 1, true) then
                        -- Reconcile keys sweep: no modified_after.
                        test.is_nil(url:find("modified_after=", 1, true))
                        return { status_code = 200, headers = { ["X-WP-TotalPages"] = "1" }, body = json.encode({ prod1, prod2, prod3 }) }
                    end
                    if url:find("page=2", 1, true) then
                        return { status_code = 200, headers = { ["X-WP-TotalPages"] = "2" }, body = json.encode({ prod2, prod3 }) }
                    end
                    return { status_code = 200, headers = { ["X-WP-TotalPages"] = "2" }, body = json.encode({ prod1 }) }
                elseif path == "/orders" then
                    return {
                        status_code = 200,
                        headers = { ["X-WP-TotalPages"] = "1" },
                        body = json.encode({ { id = 501, status = "processing", total = "30.00", date_modified_gmt = modified } }),
                    }
                elseif path == "/customers" then
                    -- Customers endpoint MUST NOT receive modified_after.
                    test.is_nil(url:find("modified_after=", 1, true))
                    test.contains(url, "orderby=id")
                    return { status_code = 200, headers = { ["X-WP-TotalPages"] = "1" }, body = json.encode({ cust1 }) }
                end
                return { status_code = 404, body = "{}" }
            end, function()
                -- Products incremental pull across 2 pages with same-second ties + trash delete.
                local p1 = wc_source.pull_wc_products({ config = { connection_id = id }, limit = 1 })
                test.is_true(p1.success)
                test.is_true(p1.has_more)
                test.eq(#p1.items, 1)
                test.eq(p1.items[1].item_key, "https://shop.example.com#wc_product:11")
                test.eq(p1.items[1].op, "upsert")

                local p2 = wc_source.pull_wc_products({ config = { connection_id = id }, limit = 1, cursor = p1.next_cursor })
                test.is_true(p2.success)
                test.is_false(p2.has_more)
                test.eq(#p2.items, 2)
                test.eq(p2.items[1].item_key, "https://shop.example.com#wc_product:12")
                test.eq(p2.items[2].item_key, "https://shop.example.com#wc_product:13")
                test.eq(p2.items[2].op, "delete")

                -- Re-pulling unchanged same-second records emits 0 items.
                local p3 = wc_source.pull_wc_products({ config = { connection_id = id }, limit = 1, cursor = p2.next_cursor })
                test.is_true(p3.success)
                test.eq(#p3.items, 0)

                -- Same-second edit changes source_version and re-emits prod1!
                prod1.price = "15.00"
                local p4 = wc_source.pull_wc_products({ config = { connection_id = id }, limit = 1, cursor = p2.next_cursor })
                test.eq(#p4.items, 1)
                test.is_true(p4.items[1].source_version ~= p1.items[1].source_version)

                -- Cursor size is strictly bounded well below 256 KiB.
                local encoded_cursor = json.encode(p2.next_cursor)
                test.is_true(#encoded_cursor < 256 * 1024)

                -- Reconcile excludes trashed product 13.
                local keys = wc_source.wc_products_keys({ config = { connection_id = id }, limit = 10 })
                test.is_true(keys.success)
                test.is_false(keys.has_more)
                test.eq(#keys.keys, 2)

                -- Orders pull + reconcile.
                local o1 = wc_source.pull_wc_orders({ config = { connection_id = id }, limit = 10 })
                test.is_true(o1.success)
                test.eq(o1.items[1].item_key, "https://shop.example.com#wc_order:501")
                local ok_keys = wc_source.wc_orders_keys({ config = { connection_id = id }, limit = 10 })
                test.eq(ok_keys.keys[1], "https://shop.example.com#wc_order:501")

                -- Customers pull + deterministic version change + reconcile.
                local c1 = wc_source.pull_wc_customers({ config = { connection_id = id }, limit = 10 })
                test.is_true(c1.success)
                test.eq(c1.items[1].item_key, "https://shop.example.com#wc_customer:77")
                cust1.billing.city = "Cambridge"
                local c2 = wc_source.pull_wc_customers({ config = { connection_id = id }, limit = 10 })
                test.is_true(c2.items[1].source_version ~= c1.items[1].source_version)
                local ck = wc_source.wc_customers_keys({ config = { connection_id = id }, limit = 10 })
                test.eq(ck.keys[1], "https://shop.example.com#wc_customer:77")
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
