-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Unit tests for strict shop_domain validation, HTTPS:443 *.myshopify.com/admin/api/*
-- SSRF guard (including Alibaba CGNAT 100.100.100.200, octal IPv4, trailing dots,
-- userinfo, backslashes, traversal), endpoint_api override hardening, numeric ID
-- validation, and secret redaction.

local test = require("test")
local url_guard = require("url_guard")

local function define_tests()
    test.describe("shopify url_guard", function()
        test.it("validates shop_domain strictly against ^[a-z0-9][a-z0-9-]*\\.myshopify\\.com$", function()
            for _, good in ipairs({
                "acme.myshopify.com",
                "a.myshopify.com",
                "my-store-42.myshopify.com",
                "01shop.myshopify.com",
            }) do
                local out, err = url_guard.validate_shop_domain(good)
                test.is_nil(err, good)
                test.eq(out, good)
            end

            for _, bad in ipairs({
                "",
                "myshopify.com",
                ".myshopify.com",
                "acme.myshopify.com.",
                "-bad.myshopify.com",
                "bad-.myshopify.com",
                "ACME.myshopify.com",
                "a.b.myshopify.com",
                "acme_store.myshopify.com",
                "acme.myshopify.com.evil.com",
                "https://acme.myshopify.com",
                "acme.myshopify.com/admin",
                "acme.myshopify.com:443",
                "169.254.169.254",
                "100.100.100.200",
                "0177.0.0.1",
                "localhost",
                "shop.example.com",
                string.rep("a", 64) .. ".myshopify.com",
            }) do
                local out, err = url_guard.validate_shop_domain(bad)
                test.is_nil(out, "expected rejection for: " .. tostring(bad))
                test.not_nil(err, "expected error for: " .. tostring(bad))
            end
        end)

        test.it("validates api_version strictly as YYYY-MM and defaults to 2025-01", function()
            local def_v, def_err = url_guard.validate_api_version(nil)
            test.is_nil(def_err)
            test.eq(def_v, "2025-01")

            local ok_v, ok_err = url_guard.validate_api_version("2025-04")
            test.is_nil(ok_err)
            test.eq(ok_v, "2025-04")

            for _, bad in ipairs({ "2025-13", "2025-00", "2019-01", "unstable", "../2025-01", "2025-1" }) do
                local out, err = url_guard.validate_api_version(bad)
                test.is_nil(out, bad)
                test.not_nil(err, bad)
            end
        end)

        test.it("enforces HTTPS:443 *.myshopify.com/admin/api/* and rejects SSRF, metadata, octal IPs, trailing dots, and traversal", function()
            local ok_u, ok_err = url_guard.validate_url("https://acme-store.myshopify.com/admin/api/2025-01/shop.json")
            test.is_nil(ok_err)
            test.eq(ok_u, "https://acme-store.myshopify.com/admin/api/2025-01/shop.json")

            local port443, p_err = url_guard.validate_url("https://acme-store.myshopify.com:443/admin/api/2025-01/shop.json")
            test.is_nil(p_err)
            test.eq(port443, "https://acme-store.myshopify.com/admin/api/2025-01/shop.json")

            for _, bad in ipairs({
                "http://acme-store.myshopify.com/admin/api/2025-01/shop.json",
                "https://acme-store.myshopify.com:8443/admin/api/2025-01/shop.json",
                "https://acme-store.myshopify.com:80/admin/api/2025-01/shop.json",
                "https://acme-store.myshopify.com./admin/api/2025-01/shop.json",
                "https://acme-store.myshopify.com/products.json",
                "https://acme-store.myshopify.com/admin/oauth/authorize",
                "https://user:pass@acme-store.myshopify.com/admin/api/2025-01/shop.json",
                "https://acme-store.myshopify.com/admin/api/2025-01/shop.json#frag",
                "https://acme-store.myshopify.com/admin/api/2025-01/../orders.json",
                "https://acme-store.myshopify.com/admin/api/2025-01/%2e%2e/orders.json",
                "https://acme-store.myshopify.com/admin/api/2025-01/%2forders.json",
                "https://acme-store.myshopify.com/admin/api/2025-01//orders.json",
                "https://acme-store.myshopify.com\\admin/api/2025-01/shop.json",
                "https://169.254.169.254/admin/api/2025-01/shop.json",
                "https://100.100.100.200/admin/api/2025-01/shop.json",
                "https://[::ffff:100.100.100.200]/admin/api/2025-01/shop.json",
                "https://0177.0.0.1/admin/api/2025-01/shop.json",
                "https://127.0.0.1/admin/api/2025-01/shop.json",
                "https://acme.myshopify.com.evil.com/admin/api/2025-01/shop.json",
                "https://myshopify.com/admin/api/2025-01/shop.json",
                "https://acme-store.myshopify.com/admin/api/2025-01/shop.json\r\nX-Evil: 1",
            }) do
                local out, err = url_guard.validate_url(bad)
                test.is_nil(out, "expected rejection for: " .. bad)
                test.not_nil(err, "expected error for: " .. bad)
            end
        end)

        test.it("hardens endpoint_api override for mock HTTP while rejecting metadata, octal IPv4, non-loopback HTTP, and non-admin paths", function()
            local orig = url_guard._endpoints

            -- Valid HTTPS override
            url_guard._endpoints = {
                get = function(_entry: string, _key: string): string
                    return "https://mock-shopify.internal:8443"
                end,
            }
            local built, b_err = url_guard.build_admin_url("acme-store.myshopify.com", "2025-01", "/shop.json", nil)
            test.is_nil(b_err)
            test.eq(built, "https://mock-shopify.internal:8443/admin/api/2025-01/shop.json")

            local _, trav_err = url_guard.validate_url("https://mock-shopify.internal:8443/admin/api/2025-01/../secret")
            test.not_nil(trav_err)
            local _, non_admin_err = url_guard.validate_url("https://mock-shopify.internal:8443/other/path")
            test.not_nil(non_admin_err)
            local _, other_err = url_guard.validate_url("https://evil.example.com/admin/api/2025-01/shop.json")
            test.not_nil(other_err)

            -- Valid loopback HTTP override
            url_guard._endpoints = {
                get = function() return "http://127.0.0.1:19999" end,
            }
            local lb, lb_err = url_guard.build_admin_url("acme-store.myshopify.com", "2025-01", "/shop.json", nil)
            test.is_nil(lb_err)
            test.eq(lb, "http://127.0.0.1:19999/admin/api/2025-01/shop.json")

            -- Disallowed overrides: metadata, octal IP, non-loopback plain HTTP, trailing dot
            for _, bad_base in ipairs({
                "https://100.100.100.200",
                "https://[::ffff:100.100.100.200]",
                "https://169.254.169.254",
                "http://0177.0.0.1:8080",
                "http://remote.example.com",
                "https://mock.internal.",
            }) do
                url_guard._endpoints = {
                    get = function() return bad_base end,
                }
                local res, err = url_guard.build_admin_url("acme-store.myshopify.com", "2025-01", "/shop.json", nil)
                test.is_nil(res, "expected override rejection for: " .. bad_base)
                test.not_nil(err, "expected override error for: " .. bad_base)
            end

            -- Explicit INVALID / unexpected endpoint_api errors MUST propagate (never fall back silently)
            url_guard._endpoints = {
                get = function()
                    return nil, errors.new({ kind = errors.INVALID, message = "bad host override" })
                end,
            }
            local inv_built, inv_b_err = url_guard.build_admin_url("acme-store.myshopify.com", "2025-01", "/shop.json", nil)
            test.is_nil(inv_built)
            test.not_nil(inv_b_err)
            test.is_true(errors.is(inv_b_err, errors.INVALID))

            local inv_val, inv_v_err = url_guard.validate_url("https://acme-store.myshopify.com/admin/api/2025-01/shop.json")
            test.is_nil(inv_val)
            test.not_nil(inv_v_err)
            test.is_true(errors.is(inv_v_err, errors.INVALID))

            url_guard._endpoints = {
                get = function() error("malformed endpoint config") end,
            }
            local thr_built, thr_err = url_guard.build_admin_url("acme-store.myshopify.com", "2025-01", "/shop.json", nil)
            test.is_nil(thr_built)
            test.not_nil(thr_err)
            test.is_true(errors.is(thr_err, errors.INVALID))

            -- NOT_FOUND cleanly falls back to default https://{shop_domain}
            url_guard._endpoints = {
                get = function()
                    return nil, errors.new({ kind = errors.NOT_FOUND, message = "missing" })
                end,
            }
            local fb_built, fb_err = url_guard.build_admin_url("acme-store.myshopify.com", "2025-01", "/shop.json", nil)
            test.is_nil(fb_err)
            test.eq(fb_built, "https://acme-store.myshopify.com/admin/api/2025-01/shop.json")

            url_guard._endpoints = orig
        end)

        test.it("validates numeric Shopify IDs, ID lists, and idempotency keys strictly", function()
            local id, err = url_guard.validate_numeric_id("820982911946154508", "order_id")
            test.is_nil(err)
            test.eq(id, "820982911946154508")

            local n_id, n_err = url_guard.validate_numeric_id(12345, "order_id")
            test.is_nil(n_err)
            test.eq(n_id, "12345")

            for _, bad in ipairs({ "", "0", "-1", "abc", "123/../456", "123?x=1", "0123" }) do
                local out, b_err = url_guard.validate_numeric_id(bad, "order_id")
                test.is_nil(out, tostring(bad))
                test.not_nil(b_err, tostring(bad))
            end

            local csv, c_err = url_guard.validate_id_list({ "101", 202, "303" }, "location_ids", 50)
            test.is_nil(c_err)
            test.eq(csv, "101,202,303")

            local k, k_err = url_guard.validate_idempotency_key("refund-order-9001-attempt-1")
            test.is_nil(k_err)
            test.eq(k, "refund-order-9001-attempt-1")

            local _, short_err = url_guard.validate_idempotency_key("short")
            test.not_nil(short_err)
            local _, ws_err = url_guard.validate_idempotency_key("has space inside key")
            test.not_nil(ws_err)
        end)

        test.it("redacts X-Shopify-Access-Token, Shopify token prefixes, Bearer tokens, and exact secrets", function()
            local secret = "shpat_superSecretToken123456"
            local wh = "shpss_webhookSecretValue789"
            local raw = "Failed header X-Shopify-Access-Token: " .. secret .. " and shpca_other999 and Bearer tok_xyz and " .. wh
            local safe = url_guard.redact(raw, { secret, wh })
            test.is_true(safe:find(secret, 1, true) == nil)
            test.is_true(safe:find(wh, 1, true) == nil)
            test.is_true(safe:find("shpca_other999", 1, true) == nil)
            test.is_true(safe:find("tok_xyz", 1, true) == nil)
            test.is_true(safe:find("%[REDACTED%]") ~= nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
