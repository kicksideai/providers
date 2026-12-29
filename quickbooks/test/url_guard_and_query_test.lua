-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive unit tests for QuickBooks URL/SSRF guard (strict Intuit
-- HTTPS:443 pinning aligned with provider_http_egress_policy, private/metadata/
-- octal/shorthand/hex IPv4 & RFC 4291 IPv6 rejection), QBO v3 query builder
-- (dotted SELECT rejection, second-precision WHERE timestamps, calendar date
-- validation, decimal-safe numbers without scientific notation, boolean IN,
-- SQL injection rejection), and secret/token/5xx redaction.

local test = require("test")
local url_guard = require("url_guard")
local qbo_query = require("qbo_query")

local REALM_ID = "1234567890123456"

local function define_tests()
    test.describe("quickbooks url_guard SSRF, strict Intuit origin pinning, and validators", function()
        test.it("pins production and sandbox origins strictly to Intuit HTTPS:443 with zero non-Intuit escape", function()
            local prod_orig, p_err = url_guard.resolve_api_origin("production")
            test.is_nil(p_err)
            test.eq(prod_orig, "https://quickbooks.api.intuit.com")

            local sb_orig, s_err = url_guard.resolve_api_origin("sandbox")
            test.is_nil(s_err)
            test.eq(sb_orig, "https://sandbox-quickbooks.api.intuit.com")

            local u1, u1_err = url_guard.build_api_url(prod_orig :: string, REALM_ID, "companyinfo/" .. REALM_ID, "minorversion=75", "production")
            test.is_nil(u1_err)
            test.eq(u1, "https://quickbooks.api.intuit.com/v3/company/" .. REALM_ID .. "/companyinfo/" .. REALM_ID .. "?minorversion=75")

            local u2, u2_err = url_guard.build_api_url(sb_orig :: string, REALM_ID, "query", "minorversion=75", "sandbox")
            test.is_nil(u2_err)
            test.eq(u2, "https://sandbox-quickbooks.api.intuit.com/v3/company/" .. REALM_ID .. "/query?minorversion=75")

            -- Cross-environment mismatch rejected
            local _, xenv_err = url_guard.validate_api_url("https://sandbox-quickbooks.api.intuit.com/v3/company/" .. REALM_ID .. "/query", "production", REALM_ID)
            test.not_nil(xenv_err)

            local bad_urls = {
                "http://quickbooks.api.intuit.com/v3/company/" .. REALM_ID .. "/query",
                "https://quickbooks.api.intuit.com" .. ":8443" .. "/v3/company/" .. REALM_ID .. "/query",
                "https://quickbooks.api.intuit.com./v3/company/" .. REALM_ID .. "/query",
                "https://quickbooks.api.intuit.com.evil.example/v3/company/" .. REALM_ID .. "/query",
                "https://proxy.example.com/v3/company/" .. REALM_ID .. "/query",
                "https://user:pass@quickbooks.api.intuit.com/v3/company/" .. REALM_ID .. "/query",
                "https://quickbooks.api.intuit.com/v3/company/" .. REALM_ID .. "/query#frag",
                "https://quickbooks.api.intuit.com/v3/company/" .. REALM_ID .. "/../other/query",
                "https://quickbooks.api.intuit.com/v3/company/" .. REALM_ID .. "/%2e%2e/other/query",
                "https://quickbooks.api.intuit.com/v3/company/" .. REALM_ID .. "/a%2fb",
                "https://quickbooks.api.intuit.com/v3/company/9999999999/query",
                "https://quickbooks.api.intuit.com/v3/other/query",
            }
            for _, bad in ipairs(bad_urls) do
                local _, err = url_guard.validate_api_url(bad, "production", REALM_ID)
                test.not_nil(err, "expected reject for " .. bad)
            end
        end)

        test.it("blocks private, loopback, CGNAT, metadata, non-canonical IPv4, malformed/private RFC 4291 IPv6, and trailing-dot hosts", function()
            local blocked_hosts = {
                "127.0.0.1",
                "localhost",
                "sub.localhost",
                "service.local",
                "internal.internal",
                "10.0.0.1",
                "172.16.5.10",
                "192.168.1.50",
                "100.64.0.1",
                "100.100.100.200",
                "169.254.169.254",
                "metadata.google.internal",
                "metadata.azure.internal",
                "metadata.goog",
                "instance-data",
                "0177.0.0.1",
                "127.1",
                "0x7f000001",
                "2130706433",
                "2852039166",
                "[::1]",
                "[::]",
                "[fd00:ec2::254]",
                "[fc00::1]",
                "[fe80::1]",
                "[::ffff:169.254.169.254]",
                "[::ffff:a9fe:a9fe]",
                "[::ffff:100.100.100.200]",
                "[::ffff:6464:64c8]",
                "[::ffff:127.0.0.1]",
                "[::ffff:10.0.0.1]",
                "[64:ff9b::169.254.169.254]",
                "[64:ff9b::a9fe:a9fe]",
                "[not::valid::ipv6]",
                "quickbooks.api.intuit.com.",
            }
            for _, h in ipairs(blocked_hosts) do
                test.is_true(url_guard.is_private_or_blocked_host(h), "expected blocked host: " .. h)
            end
            test.is_false(url_guard.is_private_or_blocked_host("quickbooks.api.intuit.com"))
            test.is_false(url_guard.is_private_or_blocked_host("sandbox-quickbooks.api.intuit.com"))
        end)

        test.it("validates realm_id, minor_version, max_invoice_amount, calendar dates, emails, and redaction", function()
            test.eq(assert(url_guard.validate_realm_id("1234567890")), "1234567890")
            local _, bad_rid = url_guard.validate_realm_id("123")
            test.not_nil(bad_rid)
            local _, alpha_rid = url_guard.validate_realm_id("1234abcd")
            test.not_nil(alpha_rid)

            test.eq(assert(url_guard.validate_minor_version(nil)), "75")
            test.eq(assert(url_guard.validate_minor_version("73")), "73")
            local _, bad_mv = url_guard.validate_minor_version("75;drop")
            test.not_nil(bad_mv)

            test.eq(assert(url_guard.validate_max_invoice_amount("5000.50")), 5000.50)
            local _, bad_cap1 = url_guard.validate_max_invoice_amount("0")
            test.not_nil(bad_cap1)
            local _, bad_cap2 = url_guard.validate_max_invoice_amount("-100")
            test.not_nil(bad_cap2)
            local _, bad_cap3 = url_guard.validate_max_invoice_amount("12.345")
            test.not_nil(bad_cap3)

            test.eq(assert(url_guard.validate_access_mode("read_only")), "read_only")
            test.eq(assert(url_guard.validate_access_mode("read_write")), "read_write")
            local _, bad_am = url_guard.validate_access_mode("admin")
            test.not_nil(bad_am)

            test.eq(assert(url_guard.validate_timeout_seconds("30")), 30)
            test.eq(assert(url_guard.validate_timeout_seconds("5")), 5)
            test.eq(assert(url_guard.validate_timeout_seconds("120")), 120)
            local _, bad_to1 = url_guard.validate_timeout_seconds("abc")
            test.not_nil(bad_to1)
            local _, bad_to2 = url_guard.validate_timeout_seconds("0")
            test.not_nil(bad_to2)
            local _, bad_to3 = url_guard.validate_timeout_seconds("999")
            test.not_nil(bad_to3)
            local _, bad_to4 = url_guard.validate_timeout_seconds(30)
            test.not_nil(bad_to4)

            test.eq(assert(url_guard.validate_date("2024-02-29", "d")), "2024-02-29")
            local _, non_leap = url_guard.validate_date("2026-02-29", "d")
            test.not_nil(non_leap)
            local _, feb31 = url_guard.validate_date("2026-02-31", "d")
            test.not_nil(feb31)

            test.eq(assert(url_guard.validate_email("billing@acme.example", "send_to")), "billing@acme.example")
            local _, crlf_email = url_guard.validate_email("billing@acme.example\r\nBcc: evil@attacker.example", "send_to")
            test.not_nil(crlf_email)

            local synthetic_jwt = table.concat({ "eyJ", "header123", ".", "payload456", ".", "sig789" })
            local raw = "Authorization: Bearer tok_secret_a1 Basic Y2xpZW50OnNlY3JldA== access_token=abc12345 refresh_token=ref98765 client_secret=sec54321 " .. synthetic_jwt
            local redacted = url_guard.redact(raw, { "tok_secret_a1", "ref98765", "sec54321" })
            test.is_true(redacted:find("tok_secret_a1", 1, true) == nil)
            test.is_true(redacted:find("ref98765", 1, true) == nil)
            test.is_true(redacted:find("sec54321", 1, true) == nil)
            test.is_true(redacted:find("Y2xpZW50OnNlY3JldA==", 1, true) == nil)
            test.is_true(redacted:find(synthetic_jwt, 1, true) == nil)

            local msg5, det5 = url_guard.redact_5xx_error(502)
            test.is_true(msg5:find("502", 1, true) ~= nil)
            test.eq(det5, "[REDACTED 5xx response body]")
        end)
    end)

    test.describe("quickbooks qbo_query v3 grammar & injection-safe builder", function()
        test.it("builds valid queries with second-precision WHERE timestamps, decimal-safe numbers, boolean IN, and strict escaping", function()
            local q, err = qbo_query.build({
                entity = "Customer",
                filters = {
                    { field = "Active", op = "IN", value = { true, false } },
                    { field = "DisplayName", op = "LIKE", value = "%O'Reilly \\ Co%" },
                    { field = "MetaData.LastUpdatedTime", op = ">=", value = "2026-12-01T00:00:00.123456789Z" },
                },
                order_by = { field = "MetaData.LastUpdatedTime", dir = "ASC" },
                start_position = 1,
                max_results = 250,
            })
            test.is_nil(err)
            test.eq(
                q,
                "SELECT * FROM Customer WHERE Active IN (true, false) AND DisplayName LIKE '%O\\'Reilly \\\\ Co%' AND MetaData.LastUpdatedTime >= '2026-12-01T00:00:00Z' ORDERBY MetaData.LastUpdatedTime ASC STARTPOSITION 1 MAXRESULTS 250"
            )

            -- Tiny decimal formatted without scientific notation ("0.00001", NOT "1e-05")
            local qn, qn_err = qbo_query.build({
                entity = "Invoice",
                filters = {
                    { field = "Balance", op = ">=", value = 0.00001 },
                },
            })
            test.is_nil(qn_err)
            test.is_true((qn :: string):find("Balance >= 0.00001", 1, true) ~= nil)
            test.is_true((qn :: string):find("e%-", 1, false) == nil)

            -- Top-level SELECT fields allowed
            local qt, qt_err = qbo_query.build({
                entity = "Invoice",
                select_fields = { "Id", "SyncToken" },
                order_by = { field = "Id", dir = "ASC" },
            })
            test.is_nil(qt_err)
            test.eq(qt, "SELECT Id, SyncToken FROM Invoice ORDERBY Id ASC STARTPOSITION 1 MAXRESULTS 100")
        end)

        test.it("rejects dotted SELECT fields (Fault 4000), invalid calendar dates, raw SQL injection, disallowed entities/fields/operators, and bad pagination", function()
            -- Dotted SELECT field rejected (QBO API v3 returns Fault 4000)
            local _, dot_sel = qbo_query.build({
                entity = "Invoice",
                select_fields = { "Id", "MetaData.LastUpdatedTime" },
            })
            test.not_nil(dot_sel)

            -- Invalid calendar dates rejected (2026-02-31, 2026-02-29)
            local _, bad_cal1 = qbo_query.build({
                entity = "Invoice",
                filters = { { field = "TxnDate", op = ">=", value = "2026-02-31" } },
            })
            test.not_nil(bad_cal1)
            local _, bad_cal2 = qbo_query.build({
                entity = "Invoice",
                filters = { { field = "MetaData.LastUpdatedTime", op = ">=", value = "2026-02-30T10:00:00Z" } },
            })
            test.not_nil(bad_cal2)

            -- Raw query/sql/where keys forbidden
            local _, raw_sql = qbo_query.build({ entity = "Customer", query = "SELECT * FROM Customer" })
            test.not_nil(raw_sql)
            local _, raw_where = qbo_query.build({ entity = "Customer", where = "1=1" })
            test.not_nil(raw_where)

            -- Disallowed entity / SQL injection in entity name
            local _, bad_ent1 = qbo_query.build({ entity = "Employee" })
            test.not_nil(bad_ent1)
            local _, bad_ent2 = qbo_query.build({ entity = "Customer WHERE 1=1 --" })
            test.not_nil(bad_ent2)

            -- Disallowed field
            local _, bad_field = qbo_query.build({
                entity = "Invoice",
                filters = { { field = "PrivateNote; DROP TABLE", op = "=", value = "x" } },
            })
            test.not_nil(bad_field)

            -- IN on non-boolean field rejected; arbitrary operators rejected
            local _, bad_in = qbo_query.build({
                entity = "Invoice",
                filters = { { field = "DocNumber", op = "IN", value = "('1','2')" } },
            })
            test.not_nil(bad_in)
            local _, bad_op = qbo_query.build({
                entity = "Invoice",
                filters = { { field = "DocNumber", op = "= '1' OR 1=", value = "1" } },
            })
            test.not_nil(bad_op)

            -- LIKE on non-string field rejected; >= on boolean rejected
            local _, bad_like = qbo_query.build({
                entity = "Invoice",
                filters = { { field = "TotalAmt", op = "LIKE", value = "10%" } },
            })
            test.not_nil(bad_like)
            local _, bad_bool = qbo_query.build({
                entity = "Customer",
                filters = { { field = "Active", op = ">=", value = true } },
            })
            test.not_nil(bad_bool)

            -- Control character injection & non-numeric ID injection rejected
            local _, bad_ctrl = qbo_query.build({
                entity = "Customer",
                filters = { { field = "DisplayName", op = "=", value = "Acme\nOR 1=1" } },
            })
            test.not_nil(bad_ctrl)
            local _, bad_id = qbo_query.build({
                entity = "Invoice",
                filters = { { field = "CustomerRef", op = "=", value = "1' OR '1'='1" } },
            })
            test.not_nil(bad_id)

            -- Out-of-bounds pagination rejected
            local _, bad_max = qbo_query.build({ entity = "Invoice", max_results = 1001 })
            test.not_nil(bad_max)
            local _, bad_start = qbo_query.build({ entity = "Invoice", start_position = 0 })
            test.not_nil(bad_start)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
