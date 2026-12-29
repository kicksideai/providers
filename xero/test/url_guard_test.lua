-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Unit tests for url_guard (RFC 3986 authority split, HTTPS:443 pinning,
-- non-canonical IPv4, RFC 4291 / 6to4 / Teredo / SIIT / NAT64 IPv6, metadata
-- blocking, strict opt_string/timeout_seconds, redaction) and Xero timestamp
-- parsing (/Date(...)/ + ISO-8601 -> fixed-width UTC RFC3339NANO).

local test = require("test")
local url_guard = require("url_guard")
local timestamp = require("timestamp")

local function define_tests()
    test.describe("xero url_guard and timestamp", function()
        test.it("allows pinned HTTPS:443 api.xero.com /connections and /api.xro/2.0/ URLs", function()
            local u1, e1 = url_guard.validate_url("https://api.xero.com/connections")
            test.is_nil(e1)
            test.eq(u1, "https://api.xero.com/connections")

            local u2, e2 = url_guard.validate_url("https://api.xero.com:443/api.xro/2.0/Invoices?page=1")
            test.is_nil(e2)
            test.eq(u2, "https://api.xero.com/api.xro/2.0/Invoices?page=1")

            local u3, e3 = url_guard.build_url("/api.xro/2.0/Organisation")
            test.is_nil(e3)
            test.eq(u3, "https://api.xero.com/api.xro/2.0/Organisation")
        end)

        test.it("rejects non-HTTPS, non-443, foreign hosts, disallowed paths, userinfo, traversal, and RFC 3986 authority smuggling", function()
            local bad_urls = {
                "http://api.xero.com/api.xro/2.0/Invoices",
                "https://api.xero.com:8443/api.xro/2.0/Invoices",
                "https://api.xero.com/other/endpoint",
                "https://api.xero.com/",
                "https://api.xero.com.evil.example/api.xro/2.0/Invoices",
                "https://user:pass@api.xero.com/api.xro/2.0/Invoices",
                "https://api.xero.com?@evil.example/api.xro/2.0/Invoices",
                "https://api.xero.com#evil.example",
                "https://api.xero.com/api.xro/2.0/../connections",
                "https://api.xero.com/api.xro/2.0/%2e%2e/secret",
                "https://api.xero.com/api.xro/2.0/Invoices\\evil",
            }
            for _, raw in ipairs(bad_urls) do
                local u, err = url_guard.validate_url(raw)
                test.is_nil(u, "must reject " .. raw)
                test.not_nil(err, "expected error for " .. raw)
            end
        end)

        test.it("blocks non-canonical IPv4, RFC 4291 / 6to4 / Teredo / SIIT / NAT64 IPv6, and cloud metadata hosts", function()
            local blocked_hosts = {
                "localhost",
                "sub.localhost",
                "printer.local",
                "service.internal",
                "metadata.google.internal",
                "metadata.goog",
                "metadata.azure.internal",
                "instance-data",
                -- Canonical and non-canonical IPv4
                "127.0.0.1",
                "127.1",
                "2130706433",
                "0177.0.0.1",
                "0x7f.0.0.1",
                "0x7f000001",
                "169.254.169.254",
                "0251.0376.0251.0376",
                "100.100.100.200",
                "10.0.0.1",
                "172.16.0.1",
                "192.168.1.1",
                "0.0.0.0",
                -- IPv6 RFC 4291 / 6to4 / Teredo / SIIT / NAT64 / ULA / Link-local
                "[::1]",
                "[::]",
                "[fe80::1]",
                "[fe80::1%eth0]",
                "[fd00:ec2::254]",
                "[fc00::1]",
                "[::ffff:169.254.169.254]",
                "[::ffff:7f00:1]",
                "[0:0:0:0:0:ffff:a9fe:a9fe]",
                "[::169.254.169.254]",
                "[::ffff:0:169.254.169.254]",
                "[64:ff9b::169.254.169.254]",
                "[64:ff9b:1::1]",
                "[2002:a9fe:a9fe::1]",
                "[2001:0000:4136:e378:8000:63bf:3fff:fdd2]",
                "[ff02::1]",
            }
            for _, host in ipairs(blocked_hosts) do
                test.is_true(url_guard.is_blocked_host(host), "must block host: " .. host)
            end
            test.is_false(url_guard.is_blocked_host("api.xero.com"))
        end)

        test.it("verifies same_origin_and_path parity strictly", function()
            test.is_true(url_guard.same_origin_and_path(
                "https://api.xero.com/api.xro/2.0/Invoices?page=1",
                "https://api.xero.com:443/api.xro/2.0/Invoices?page=1"
            ))
            test.is_false(url_guard.same_origin_and_path(
                "https://api.xero.com/api.xro/2.0/Invoices",
                "https://api.xero.com/api.xro/2.0/Contacts"
            ))
            test.is_false(url_guard.same_origin_and_path(
                "https://api.xero.com/api.xro/2.0/Invoices",
                "https://evil.example/api.xro/2.0/Invoices"
            ))
        end)

        test.it("enforces strict opt_string and timeout_seconds without silent dropping or clamping", function()
            local v0, e0 = url_guard.opt_string(nil, "reference")
            test.is_nil(v0)
            test.is_nil(e0)

            local v1, e1 = url_guard.opt_string("  INV-100  ", "reference")
            test.eq(v1, "INV-100")
            test.is_nil(e1)

            for _, bad in ipairs({ "", "   ", 123, true, {} }) do
                local v, err = url_guard.opt_string(bad, "reference")
                test.is_nil(v)
                test.not_nil(err, "opt_string must reject non-string or blank input")
            end

            local t_ok, te_ok = url_guard.validate_timeout_seconds("45")
            test.eq(t_ok, 45)
            test.is_nil(te_ok)

            for _, bad_t in ipairs({ 0, 4, 121, -10, 15.5, "4", "121", "abc", "15.5", true, {} }) do
                local t, err = url_guard.validate_timeout_seconds(bad_t)
                test.is_nil(t, "timeout_seconds must reject " .. tostring(bad_t))
                test.not_nil(err)
            end
        end)

        test.it("redacts Bearer, Basic, JWTs, and explicit secrets without corrupting plain English words", function()
            local sample_jwt = "eyJ0ZXN0IjoxfQ.eyJ0ZXN0IjoyfQ.testSigValue0001"
            local sample_secret = "test-secret-value-9999"
            local input = "Invoice payment failed with Bearer " .. sample_secret .. " and token " .. sample_jwt .. " for account status active"
            local redacted = url_guard.redact(input, { sample_secret, "act" })
            test.is_true(redacted:find(sample_secret, 1, true) == nil)
            test.is_true(redacted:find(sample_jwt, 1, true) == nil)
            test.is_true(redacted:find("Bearer [REDACTED]", 1, true) ~= nil)
            test.is_true(redacted:find("[REDACTED_JWT]", 1, true) ~= nil)
            -- Plain English words including short substring "act" must remain intact.
            test.is_true(redacted:find("Invoice payment failed", 1, true) ~= nil)
            test.is_true(redacted:find("account status active", 1, true) ~= nil)
        end)

        test.it("parses Xero /Date(ms+0000)/ and ISO-8601 into fixed-width UTC RFC3339NANO", function()
            local p1 = assert(timestamp.parse("/Date(1700000000123+0000)/"))
            test.eq(p1.sec, 1700000000)
            test.eq(p1.nsec, 123000000)
            test.eq(p1.rfc3339nano, "2023-11-14T22:13:20.123000000Z")

            local p2 = assert(timestamp.parse("/Date(1700000000000)/"))
            test.eq(p2.sec, 1700000000)
            test.eq(p2.nsec, 0)
            test.eq(p2.rfc3339nano, "2023-11-14T22:13:20.000000000Z")
            test.is_true(p1.rfc3339nano > p2.rfc3339nano)

            local p3 = assert(timestamp.parse("2025-03-01T08:15:30.5Z"))
            test.eq(p3.rfc3339nano, "2025-03-01T08:15:30.500000000Z")

            local p4 = assert(timestamp.parse("2025-03-01T08:15:30"))
            test.eq(p4.rfc3339nano, "2025-03-01T08:15:30.000000000Z")

            local ims = timestamp.format_if_modified_since(1700000000)
            test.eq(ims, "Tue, 14 Nov 2023 22:13:20 GMT")

            test.is_nil(timestamp.parse("not-a-date"))
        end)

        test.it("still enforces HTTPS:443, SSRF blocking, and allowed paths when endpoint_api is overridden", function()
            local orig_ep = url_guard._endpoints

            -- Plain HTTP override must be rejected
            url_guard._endpoints = { get = function() return "http://proxy.example.com" end }
            local u_http, e_http = url_guard.validate_url("http://proxy.example.com/api.xro/2.0/Invoices")
            test.is_nil(u_http)
            test.not_nil(e_http)

            -- Non-443 port override must be rejected
            url_guard._endpoints = { get = function() return "https://proxy.example.com:8443" end }
            local u_port, e_port = url_guard.validate_url("https://proxy.example.com:8443/api.xro/2.0/Invoices")
            test.is_nil(u_port)
            test.not_nil(e_port)

            -- Private/metadata IP override must be rejected
            url_guard._endpoints = { get = function() return "https://169.254.169.254" end }
            local u_meta, e_meta = url_guard.validate_url("https://169.254.169.254/api.xro/2.0/Invoices")
            test.is_nil(u_meta)
            test.not_nil(e_meta)

            -- Valid HTTPS:443 public override succeeds on allowed path and fails on disallowed path
            url_guard._endpoints = { get = function() return "https://xero-sandbox.example.com" end }
            local u_ok, e_ok = url_guard.validate_url("https://xero-sandbox.example.com/api.xro/2.0/Invoices")
            test.is_nil(e_ok)
            test.eq(u_ok, "https://xero-sandbox.example.com/api.xro/2.0/Invoices")
            local u_badpath, e_badpath = url_guard.validate_url("https://xero-sandbox.example.com/other/secret")
            test.is_nil(u_badpath)
            test.not_nil(e_badpath)

            url_guard._endpoints = orig_ep
        end)
    end)
end

return { run = test.run_cases(define_tests) }
