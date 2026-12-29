-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive SSRF, RFC 3986 authority, subdomain allowlist, IPv4/IPv6/metadata,
-- strict CRM input validator, and timestamp parser tests for kickside/pipedrive.

local test = require("test")
local url_guard = require("url_guard")
local timestamp = require("timestamp")

local function define_tests()
    test.describe("pipedrive url_guard & timestamp", function()
        test.it("validates strict Pipedrive subdomains and rejects oauth, hyphens, multi-label, and foreign hosts", function()
            local o1, h1, e1 = url_guard.validate_company_domain("acme-sales")
            test.is_nil(e1)
            test.eq(o1, "https://acme-sales.pipedrive.com")
            test.eq(h1, "acme-sales.pipedrive.com")

            local o2, h2, e2 = url_guard.validate_company_domain("a")
            test.is_nil(e2)
            test.eq(o2, "https://a.pipedrive.com")
            test.eq(h2, "a.pipedrive.com")

            local o3, h3, e3 = url_guard.validate_company_domain("https://northwind.pipedrive.com:443/")
            test.is_nil(e3)
            test.eq(o3, "https://northwind.pipedrive.com")
            test.eq(h3, "northwind.pipedrive.com")

            local o4, h4, e4 = url_guard.validate_company_domain("api.pipedrive.com")
            test.is_nil(e4)
            test.eq(o4, "https://api.pipedrive.com")
            test.eq(h4, "api.pipedrive.com")

            local bad_domains = {
                "",
                "   ",
                "-leading",
                "trailing-",
                "oauth",
                "oauth.pipedrive.com",
                "https://oauth.pipedrive.com",
                "a.b.pipedrive.com",
                "https://evil.example.com",
                "https://acme.pipedrive.com.evil.com",
                "http://acme.pipedrive.com",
                "https://acme.pipedrive.com:8443",
                "https://acme.pipedrive.com/api/v2/deals",
                "https://user:pass@acme.pipedrive.com",
                string.rep("a", 64),
            }
            for _, d in ipairs(bad_domains) do
                local _, _, err = url_guard.validate_company_domain(d)
                test.not_nil(err, "expected rejection for domain: " .. tostring(d))
            end
        end)

        test.it("allows HTTPS:443 pipedrive /api/v1/ and /api/v2/ URLs and blocks SSRF, traversal, and non-canonical IPs", function()
            local u1, e1 = url_guard.build_url("https://acme.pipedrive.com", "/api/v2/deals", "limit=100")
            test.is_nil(e1)
            test.eq(u1, "https://acme.pipedrive.com/api/v2/deals?limit=100")

            local u2, e2 = url_guard.validate_url("https://api.pipedrive.com:443/api/v1/users/me")
            test.is_nil(e2)
            test.eq(u2, "https://api.pipedrive.com/api/v1/users/me")

            local bad_urls = {
                "http://api.pipedrive.com/api/v2/deals",
                "https://acme.pipedrive.com:8443/api/v2/deals",
                "https://api.pipedrive.com/v2/deals",
                "https://api.pipedrive.com/api/v2/../v1/users",
                "https://api.pipedrive.com/api/v2/%2e%2e/users",
                "https://user:pass@api.pipedrive.com/api/v2/deals",
                "https://api.pipedrive.com/api/v2/deals#frag",
                "https://oauth.pipedrive.com/api/v2/deals",
                "https://127.0.0.1/api/v2/deals",
                "https://169.254.169.254/api/v2/deals",
                "https://2852039166/api/v2/deals",
                "https://0177.0.0.1/api/v2/deals",
                "https://0x7f000001/api/v2/deals",
                "https://100.100.100.200/api/v2/deals",
                "https://[::1]/api/v2/deals",
                "https://[fd00:ec2::254]/api/v2/deals",
                "https://[fe80::1]/api/v2/deals",
                "https://[::ffff:169.254.169.254]/api/v2/deals",
                "https://[64:ff9b::169.254.169.254]/api/v2/deals",
                "https://[2002:a9fe:a9fe::1]/api/v2/deals",
                "https://[2001:0::1]/api/v2/deals",
                "https://metadata.google.internal/api/v2/deals",
                "https://evil.example/api/v2/deals",
            }
            for _, raw in ipairs(bad_urls) do
                local _, err = url_guard.validate_url(raw)
                test.not_nil(err, "expected SSRF/URL rejection for: " .. raw)
            end

            -- Direct IPv4/IPv6 blocker unit checks
            test.is_true(url_guard.is_blocked_host("127.0.0.1"))
            test.is_true(url_guard.is_blocked_host("10.0.0.1"))
            test.is_true(url_guard.is_blocked_host("172.16.0.1"))
            test.is_true(url_guard.is_blocked_host("192.168.1.1"))
            test.is_true(url_guard.is_blocked_host("100.64.0.1"))
            test.is_true(url_guard.is_blocked_host("169.254.169.254"))
            test.is_true(url_guard.is_blocked_host("0x7f.0.0.1"))
            test.is_true(url_guard.is_blocked_host("0177.0.0.1"))
            test.is_true(url_guard.is_blocked_host("::1"))
            test.is_true(url_guard.is_blocked_host("[::ffff:127.0.0.1]"))
            test.is_true(url_guard.is_blocked_host("[fe80::1%eth0]"))
            test.is_true(url_guard.is_blocked_host("[fd00:ec2::254]"))
            test.is_true(url_guard.is_blocked_host("[64:ff9b:1::1]"))
            test.is_true(url_guard.is_blocked_host("[::ffff:0:127.0.0.1]"))
            test.is_false(url_guard.is_blocked_host("api.pipedrive.com"))
        end)

        test.it("checks origin and path parity and strict input validators", function()
            test.is_true(url_guard.same_origin_and_path(
                "https://acme.pipedrive.com/api/v2/deals?limit=10",
                "https://acme.pipedrive.com:443/api/v2/deals?limit=10"
            ))
            test.is_false(url_guard.same_origin_and_path(
                "https://acme.pipedrive.com/api/v2/deals",
                "https://other.pipedrive.com/api/v2/deals"
            ))
            test.is_false(url_guard.same_origin_and_path(
                "https://acme.pipedrive.com/api/v2/deals",
                "https://acme.pipedrive.com/api/v2/persons"
            ))

            -- Positive integer ID validation
            local id_ok, id_err = url_guard.validate_positive_int(42, "deal_id")
            test.is_nil(id_err)
            test.eq(id_ok, 42)
            local _, err0 = url_guard.validate_positive_int(0, "deal_id")
            test.not_nil(err0)
            local _, err_neg = url_guard.validate_positive_int(-5, "deal_id")
            test.not_nil(err_neg)
            local _, err_flt = url_guard.validate_positive_int(1.5, "deal_id")
            test.not_nil(err_flt)
            local _, err_str = url_guard.validate_positive_int("012", "deal_id")
            test.not_nil(err_str)

            -- timeout_seconds: NO silent clamping
            local t1, te1 = url_guard.validate_timeout_seconds("30", 30)
            test.is_nil(te1)
            test.eq(t1, 30)
            local _, te_low = url_guard.validate_timeout_seconds("4", 30)
            test.not_nil(te_low)
            local _, te_high = url_guard.validate_timeout_seconds("121", 30)
            test.not_nil(te_high)

            -- allowed_pipeline_ids parser
            local pset, perr = url_guard.parse_pipeline_id_list("1, 3, 1, 7", "allowed_pipeline_ids")
            test.is_nil(perr)
            test.is_true(pset[1])
            test.is_true(pset[3])
            test.is_true(pset[7])
            test.is_nil(pset[2])
            local _, bad_plist = url_guard.parse_pipeline_id_list("1, -2", "allowed_pipeline_ids")
            test.not_nil(bad_plist)

            -- ISO date & HH:MM & currency
            local d_ok, d_err = url_guard.validate_iso_date("2026-02-28", "due_date")
            test.is_nil(d_err)
            test.eq(d_ok, "2026-02-28")
            local _, d_bad = url_guard.validate_iso_date("2026-02-29", "due_date")
            test.not_nil(d_bad)

            local hm_ok, hm_err = url_guard.validate_hhmm("14:30", "due_time")
            test.is_nil(hm_err)
            test.eq(hm_ok, "14:30")
            local _, hm_bad = url_guard.validate_hhmm("25:00", "due_time")
            test.not_nil(hm_bad)

            local cur_ok, cur_err = url_guard.validate_currency_code("eur", "currency")
            test.is_nil(cur_err)
            test.eq(cur_ok, "EUR")
        end)

        test.it("parses RFC3339, offset RFC3339NANO, and Pipedrive legacy SQL timestamps deterministically", function()
            local p1 = timestamp.parse("2026-04-10T15:30:45Z")
            test.not_nil(p1)
            test.eq(p1.rfc3339, "2026-04-10T15:30:45Z")
            test.eq(p1.rfc3339nano, "2026-04-10T15:30:45.000000000Z")

            local p2 = timestamp.parse("2026-04-10T17:30:45.25+02:00")
            test.not_nil(p2)
            test.eq(p2.rfc3339, "2026-04-10T15:30:45Z")
            test.eq(p2.rfc3339nano, "2026-04-10T15:30:45.250000000Z")

            local p3 = timestamp.parse("2026-04-10 15:30:45")
            test.not_nil(p3)
            test.eq(p3.rfc3339, "2026-04-10T15:30:45Z")
            test.eq(p3.rfc3339nano, "2026-04-10T15:30:45.000000000Z")

            test.is_nil(timestamp.parse("not-a-timestamp"))
        end)
    end)
end

return { run = test.run_cases(define_tests) }
