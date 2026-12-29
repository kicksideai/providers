-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Unit tests for kickside.supabase.client:url_guard covering project_ref,
-- SQL identifiers, PostgREST filters/order/select, Storage bucket/path,
-- Edge Function slugs, RFC 4291 IPv6 + non-canonical numeric IPv4 + metadata
-- SSRF defenses, strict endpoint_api err:kind() handling, and secret redaction.

local test = require("test")
local url_guard = require("url_guard")

local function define_tests()
    test.describe("supabase url_guard", function()
        test.it("validates project_ref strictly", function()
            local ok, err = url_guard.validate_project_ref("abcdefghijklmnopqrst")
            test.is_nil(err)
            test.eq(ok, "abcdefghijklmnopqrst")

            local ok2, err2 = url_guard.validate_project_ref("my-proj-01")
            test.is_nil(err2)
            test.eq(ok2, "my-proj-01")

            for _, bad in ipairs({
                "",
                "ab",
                "-abc",
                "abc-",
                "ABCdef",
                "bad.ref",
                "bad/ref",
                "bad_ref",
                string.rep("a", 64),
            }) do
                local v, e = url_guard.validate_project_ref(bad)
                test.is_nil(v, "expected reject for project_ref: " .. bad)
                test.not_nil(e)
            end
            local v_num, e_num = url_guard.validate_project_ref(12345)
            test.is_nil(v_num)
            test.not_nil(e_num)
        end)

        test.it("validates SQL identifiers, Storage buckets, object paths, and Edge Function slugs", function()
            test.eq(url_guard.validate_identifier("orders_v2", "table"), "orders_v2")
            test.eq(url_guard.validate_identifier("_private", "table"), "_private")
            for _, bad in ipairs({ "", "1bad", "a-b", "a.b", "a/b", "a;drop", "a b", string.rep("x", 64) }) do
                local v, e = url_guard.validate_identifier(bad, "table")
                test.is_nil(v, "expected reject identifier: " .. bad)
                test.not_nil(e)
            end

            test.eq(url_guard.validate_bucket("public-assets.v1", "bucket"), "public-assets.v1")
            for _, bad in ipairs({ "", "-bad", ".bad", "a..b", "a/b", "a\\b", "bad?x=1", "bad#frag" }) do
                local v, e = url_guard.validate_bucket(bad, "bucket")
                test.is_nil(v, "expected reject bucket: " .. bad)
                test.not_nil(e)
            end

            test.eq(url_guard.validate_object_path("2026/invoices/inv-01.pdf", "path", false), "2026/invoices/inv-01.pdf")
            test.eq(url_guard.validate_object_path("", "prefix", true), "")
            for _, bad in ipairs({
                "",
                "/leading.txt",
                "trailing/",
                "a//b.txt",
                "../secret.txt",
                "a/../b.txt",
                "./file.txt",
                "a/%2e%2e/b",
                "a/%2fb",
                "a\\b.txt",
                "file.txt?token=1",
                "file.txt#frag",
                "line1\nline2",
            }) do
                local v, e = url_guard.validate_object_path(bad, "path", false)
                test.is_nil(v, "expected reject object_path: " .. bad)
                test.not_nil(e)
            end

            test.eq(url_guard.validate_function_name("send-welcome_v2"), "send-welcome_v2")
            for _, bad in ipairs({ "", "-bad", "a/b", "a..b", "fn?x=1", "fn name" }) do
                local v, e = url_guard.validate_function_name(bad)
                test.is_nil(v, "expected reject function_name: " .. bad)
                test.not_nil(e)
            end
        end)

        test.it("validates PostgREST select, order, and filter expressions and blocks injection", function()
            test.eq(url_guard.validate_select_expr(nil), "*")
            test.eq(url_guard.validate_select_expr("id,name,profile:profiles(id,email)"), "id,name,profile:profiles(id,email)")
            for _, bad in ipairs({ "id;drop table users", "id&limit=9999", "id?x=1", "id#frag", "id--comment", "id(unclosed", "id)extra", "id\nfoo" }) do
                local v, e = url_guard.validate_select_expr(bad)
                test.is_nil(v, "expected reject select: " .. bad)
                test.not_nil(e)
            end

            -- Extract embedded PostgREST join relations
            local rels0, rerr0 = url_guard.extract_select_relations("id,name,meta->>title")
            test.is_nil(rerr0)
            test.eq(#rels0, 0)

            local rels1, rerr1 = url_guard.extract_select_relations("*,customers(*)")
            test.is_nil(rerr1)
            test.eq(#rels1, 1)
            test.eq(rels1[1], "customers")

            local rels2, rerr2 = url_guard.extract_select_relations("id,p:profiles!fk_user!inner(email,org:organizations!left(name)),...audit_meta(actor)")
            test.is_nil(rerr2)
            test.eq(#rels2, 3)
            test.eq(rels2[1], "profiles")
            test.eq(rels2[2], "organizations")
            test.eq(rels2[3], "audit_meta")

            for _, bad_rel in ipairs({ "id,(customers(id))", "id,()", "id,a:b:c(id)", "id,foo::text(id)", "id,bad.rel(id)" }) do
                local rv, re = url_guard.extract_select_relations(bad_rel)
                test.is_nil(rv, "expected reject embedded select: " .. bad_rel)
                test.not_nil(re)
            end

            -- Schema-qualified allowlist entry validation
            test.eq(url_guard.validate_table_allowlist_entry("orders", "allowed_tables"), "orders")
            test.eq(url_guard.validate_table_allowlist_entry("internal.audit", "allowed_tables"), "internal.audit")
            for _, bad_ae in ipairs({ "", ".orders", "public.", "a.b.c", "public.1bad" }) do
                local av, ae = url_guard.validate_table_allowlist_entry(bad_ae, "allowed_tables")
                test.is_nil(av, "expected reject allowlist entry: " .. bad_ae)
                test.not_nil(ae)
            end

            test.eq(url_guard.validate_order_expr("updated_at.desc.nullslast,id.asc"), "updated_at.desc.nullslast,id.asc")
            for _, bad in ipairs({ "1bad.asc", "id.sideways", "id.asc.desc", "id,,name", "id;drop" }) do
                local v, e = url_guard.validate_order_expr(bad)
                test.is_nil(v, "expected reject order: " .. bad)
                test.not_nil(e)
            end

            for _, good in ipairs({
                "eq.active",
                "neq.0",
                "gte.2026-01-01T00:00:00Z",
                "ilike.*acme*",
                "is.null",
                "not.is.null",
                "in.(open,pending)",
                "not.in.(deleted,archived)",
                "fts(english).postgres",
            }) do
                local v, e = url_guard.validate_postgrest_filter_value(good, "status")
                test.is_nil(e, "expected valid filter: " .. good)
                test.eq(v, good)
            end

            for _, bad in ipairs({
                "",
                "active",
                "eq.",
                "bogus.123",
                "is.maybe",
                "in.open,pending",
                "eq.val\r\nX-Injected: 1",
                "not.",
            }) do
                local v, e = url_guard.validate_postgrest_filter_value(bad, "status")
                test.is_nil(v, "expected reject filter: " .. bad)
                test.not_nil(e)
            end
        end)

        test.it("parses CSV allowlists fail-closed", function()
            local set0, list0, err0 = url_guard.parse_allowlist(nil, url_guard.validate_identifier, "allowed_tables")
            test.is_nil(err0)
            test.eq(#list0, 0)
            test.is_nil(next(set0))

            local set1, list1, err1 = url_guard.parse_allowlist("orders, customers, orders", url_guard.validate_identifier, "allowed_tables")
            test.is_nil(err1)
            test.eq(#list1, 2)
            test.eq(list1[1], "customers")
            test.eq(list1[2], "orders")
            test.is_true(set1.orders)

            local _, _, err_non_str = url_guard.parse_allowlist({ "orders" }, url_guard.validate_identifier, "allowed_tables")
            test.not_nil(err_non_str)
            local _, _, err_bad = url_guard.parse_allowlist("orders, bad-table!", url_guard.validate_identifier, "allowed_tables")
            test.not_nil(err_bad)
            local _, _, err_commas = url_guard.parse_allowlist(",,,", url_guard.validate_identifier, "allowed_tables")
            test.not_nil(err_commas)
        end)

        test.it("blocks cloud metadata hosts, non-canonical IPv4, and RFC 4291 IPv6 SSRF variants", function()
            for _, blocked in ipairs({
                "169.254.169.254",
                "169.254.170.2",
                "100.100.100.200",
                "metadata.google.internal",
                "metadata.google.internal.",
                "metadata.azure.internal",
                "metadata.goog",
                "instance-data",
                "2130706433",
                "2852039166",
                "0x7f000001",
                "0xa9fea9fe",
                "127.1",
                "0177.0.0.1",
                "0251.254.169.254",
                "[::ffff:169.254.169.254]",
                "[::ffff:a9fe:a9fe]",
                "[0:0:0:0:0:ffff:a9fe:a9fe]",
                "[::ffff:100.100.100.200]",
                "[::ffff:6464:64c8]",
                "[::169.254.169.254]",
                "[64:ff9b::169.254.169.254]",
                "[64:ff9b::a9fe:a9fe]",
                "[64:ff9b:1::169.254.169.254]",
                "[fd00:ec2::254]",
                "[fe80::1]",
                "[febf::1]",
                "[::ffff::1]", -- malformed double "::"
                "[gggg::1]", -- malformed hex
            }) do
                test.is_true(url_guard.is_metadata_host(blocked), "expected metadata/blocked host: " .. blocked)
            end
            test.is_false(url_guard.is_metadata_host("myproj123.supabase.co"))
            test.is_false(url_guard.is_metadata_host("[2001:db8::1]"))
        end)

        test.it("pins production HTTPS:443 URLs strictly to <project_ref>.supabase.co and the 4 API prefixes", function()
            local saved = url_guard._endpoints
            url_guard._endpoints = nil

            for _, good in ipairs({
                "https://myproj123.supabase.co/rest/v1/",
                "https://myproj123.supabase.co:443/rest/v1/orders?select=id",
                "https://myproj123.supabase.co/storage/v1/bucket",
                "https://myproj123.supabase.co/auth/v1/admin/users?page=1",
                "https://myproj123.supabase.co/functions/v1/send-email",
            }) do
                local v, e = url_guard.validate_url(good)
                test.is_nil(e, "expected valid URL: " .. good)
                test.not_nil(v)
            end

            for _, bad in ipairs({
                "http://myproj123.supabase.co/rest/v1/orders",
                "https://myproj123.supabase.co:8443/rest/v1/orders",
                "https://myproj123.supabase.co./rest/v1/orders",
                "https://myproj123.supabase.co/admin/secret",
                "https://myproj123.supabase.co/rest/v1/../admin",
                "https://myproj123.supabase.co/rest/v1/%2e%2e/admin",
                "https://user:pass@myproj123.supabase.co/rest/v1/orders",
                "https://myproj123.supabase.co/rest/v1/orders#frag",
                "https://evil.example.com/rest/v1/orders",
                "https://myproj123.supabase.co.evil.com/rest/v1/orders",
                "https://ab.supabase.co/rest/v1/orders",
                "https://169.254.169.254/rest/v1/orders",
                "https://100.100.100.200/rest/v1/orders",
            }) do
                local v, e = url_guard.validate_url(bad)
                test.is_nil(v, "expected reject URL: " .. bad)
                test.not_nil(e)
            end

            local v_xproj, e_xproj = url_guard.validate_url("https://otherproj.supabase.co/storage/v1/object/sign/a/b", "myproj123")
            test.is_nil(v_xproj)
            test.not_nil(e_xproj)

            url_guard._endpoints = saved
        end)

        test.it("never falls back to public origin when endpoints.get fails with PERMISSION_DENIED", function()
            local saved = url_guard._endpoints

            -- NOT_FOUND falls back cleanly to https://<project_ref>.supabase.co
            url_guard._endpoints = {
                get = function()
                    return nil, errors.new({ kind = errors.NOT_FOUND, message = "endpoint descriptor is missing" })
                end,
            }
            local origin_ok, err_ok = url_guard.resolve_origin("myproj123")
            test.is_nil(err_ok)
            test.eq(origin_ok, "https://myproj123.supabase.co")

            -- PERMISSION_DENIED must NEVER fall back
            url_guard._endpoints = {
                get = function()
                    return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "not allowed to read endpoint descriptor" })
                end,
            }
            local origin_denied, err_denied = url_guard.resolve_origin("myproj123")
            test.is_nil(origin_denied)
            test.not_nil(err_denied)
            test.is_true(errors.is(err_denied, errors.PERMISSION_DENIED))

            -- Valid local override passes; metadata override fails closed
            url_guard._endpoints = {
                get = function() return "http://127.0.0.1:19999", nil end,
            }
            local ov_ok, ov_err = url_guard.resolve_origin("myproj123")
            test.is_nil(ov_err)
            test.eq(ov_ok, "http://127.0.0.1:19999")

            url_guard._endpoints = {
                get = function() return "https://100.100.100.200", nil end,
            }
            local ov_bad, ov_bad_err = url_guard.resolve_origin("myproj123")
            test.is_nil(ov_bad)
            test.not_nil(ov_bad_err)

            url_guard._endpoints = saved
        end)

        test.it("redacts API keys, JSON-quoted apikey/api_key, Bearer headers, JWT-shaped tokens, and 5xx bodies", function()
            local fake_jwt = "eyJ" .. "hbGciOiJub25lIn0." .. "eyJzdWIiOiIxMjMifQ." .. "test_sig_part"
            local sample = 'apikey: sb-demo-key Authorization: Bearer sb-demo-key token=' .. fake_jwt
                .. ' api_key=my_secret_val {"apikey":"json-secret-1","api_key": "json-secret-2"}'
            local redacted = url_guard.redact(sample, { "sb-demo-key" })
            test.is_true(redacted:find("sb-demo-key", 1, true) == nil)
            test.is_true(redacted:find("my_secret_val", 1, true) == nil)
            test.is_true(redacted:find("json-secret-1", 1, true) == nil)
            test.is_true(redacted:find("json-secret-2", 1, true) == nil)
            test.is_true(redacted:find("test_sig_part", 1, true) == nil)
            test.is_true(redacted:find("[REDACTED_JWT]", 1, true) ~= nil)

            local msg5, det5 = url_guard.redact_5xx_error(503)
            test.is_true(msg5:find("HTTP 503", 1, true) ~= nil)
            test.eq(det5, "[REDACTED 5xx response body]")
        end)
    end)
end

return { run = test.run_cases(define_tests) }
