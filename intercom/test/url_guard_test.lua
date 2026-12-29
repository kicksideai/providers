-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Unit tests for Intercom SSRF guard, RFC 3986 authority parsing, regional
-- HTTPS:443 pinning, non-canonical IPv4 & IPv6/metadata blocking, strict
-- timeout/opt_string validation, and prose-safe secret/Bearer/JWT redaction.

local test = require("test")
local url_guard = require("url_guard")

local function define_tests()
    test.describe("intercom url_guard", function()
        test.it("accepts official US, EU, and AU HTTPS:443 Intercom origins and enforces region parity", function()
            local u1, e1 = url_guard.validate_url("https://api.intercom.io/me", "us")
            test.is_nil(e1)
            test.eq(u1, "https://api.intercom.io/me")

            local u2, e2 = url_guard.validate_url("https://api.eu.intercom.io:443/conversations/search", "eu")
            test.is_nil(e2)
            test.eq(u2, "https://api.eu.intercom.io/conversations/search")

            local u3, e3 = url_guard.validate_url("https://api.au.intercom.io/articles?page=2", "au")
            test.is_nil(e3)
            test.eq(u3, "https://api.au.intercom.io/articles?page=2")

            -- Cross-region mismatch must fail closed
            local u_bad, e_bad = url_guard.validate_url("https://api.eu.intercom.io/me", "us")
            test.is_nil(u_bad)
            test.not_nil(e_bad)
        end)

        test.it("enforces RFC 3986 authority parsing and blocks plain HTTP, non-443 ports, userinfo, and traversal", function()
            local bad_urls = {
                "http://api.intercom.io/me",
                "https://api.intercom.io:8443/me",
                "https://api.intercom.io:80/me",
                "https://api.intercom.io:/me",
                "https://user:pass@api.intercom.io/me",
                "https://api.intercom.io@evil.example.com/me",
                "https://api.intercom.io.evil.example.com/me",
                "https://api.intercom.io./me",
                "https://evil.example.com/me",
                "https://api.intercom.io/me#frag",
                "https://api.intercom.io/conversations/../me",
                "https://api.intercom.io/conversations/%2e%2e/me",
                "https://api.intercom.io/conversations/%2fme",
                "https://api.intercom.io/conversations\\me",
                "https://api.intercom.io/me\r\nX-Injected: 1",
                "https://api.intercom.io?evil=1@other.com",
            }
            for _, raw in ipairs(bad_urls) do
                local out, err = url_guard.validate_url(raw)
                test.is_nil(out, "expected reject for " .. raw)
                test.not_nil(err, "expected error for " .. raw)
            end
        end)

        test.it("blocks non-canonical IPv4, RFC 4291 / 6to4 / Teredo / SIIT / NAT64 IPv6, and cloud metadata hosts", function()
            local blocked_hosts = {
                -- Standard & non-canonical IPv4
                "127.0.0.1",
                "169.254.169.254",
                "2130706433",           -- decimal 127.0.0.1
                "2852039166",           -- decimal 169.254.169.254
                "0x7f000001",           -- hex 127.0.0.1
                "0x7f.0.0.1",           -- mixed hex
                "0177.0.0.1",           -- octal
                "127.1",                -- shorthand 2-part
                "169.254.1",            -- shorthand 3-part
                -- IPv6 literals (loopback, unspecified, link-local, ULA, IPv4-mapped, 6to4, Teredo, SIIT, NAT64)
                "[::1]",
                "[::]",
                "[fe80::1]",
                "[fd00:ec2::254]",
                "[::ffff:169.254.169.254]",
                "[::ffff:a9fe:a9fe]",
                "[0:0:0:0:0:ffff:169.254.169.254]",
                "[::169.254.169.254]",
                "[2002:a9fe:a9fe::1]",         -- 6to4
                "[2001:0000:4136:e378::1]",    -- Teredo
                "[::ffff:0:169.254.169.254]",  -- SIIT
                "[64:ff9b::169.254.169.254]",  -- NAT64 well-known prefix
                "[64:ff9b:1::1]",              -- NAT64 local-use prefix
                -- Cloud metadata & local hostnames
                "localhost",
                "localhost.",
                "sub.localhost",
                "metadata.google.internal",
                "metadata.goog",
                "metadata.azure.internal",
                "instance-data",
                "service.internal",
                "printer.local",
            }
            for _, h in ipairs(blocked_hosts) do
                test.is_true(url_guard.is_blocked_host(h), "expected is_blocked_host=true for " .. h)
                local out, err = url_guard.validate_url("https://" .. h .. "/latest/meta-data")
                test.is_nil(out, "expected validate_url reject for " .. h)
                test.not_nil(err)
            end
            test.is_false(url_guard.is_blocked_host("api.intercom.io"))
            test.is_false(url_guard.is_blocked_host("api.eu.intercom.io"))
            test.is_false(url_guard.is_blocked_host("api.au.intercom.io"))
        end)

        test.it("checks exact origin and path parity for response.url", function()
            test.is_true(url_guard.same_origin_and_path(
                "https://api.intercom.io/conversations?per_page=20",
                "https://api.intercom.io:443/conversations?per_page=20"
            ))
            test.is_false(url_guard.same_origin_and_path(
                "https://api.intercom.io/conversations",
                "https://api.eu.intercom.io/conversations"
            ))
            test.is_false(url_guard.same_origin_and_path(
                "https://api.intercom.io/conversations",
                "https://api.intercom.io/admins"
            ))
        end)

        test.it("strictly validates timeout_seconds (5..120) without silent clamping", function()
            local d, de = url_guard.validate_timeout_seconds(nil)
            test.is_nil(de)
            test.eq(d, 15)

            local t5, e5 = url_guard.validate_timeout_seconds("5")
            test.is_nil(e5)
            test.eq(t5, 5)

            local t120, e120 = url_guard.validate_timeout_seconds("120")
            test.is_nil(e120)
            test.eq(t120, 120)

            for _, bad in ipairs({ "4", "0", "-5", "121", "999", "15.5", "15s", "abc", 4, 121, 12.5, true }) do
                local v, err = url_guard.validate_timeout_seconds(bad)
                test.is_nil(v, "expected fail-closed for timeout_seconds=" .. tostring(bad))
                test.not_nil(err)
            end
        end)

        test.it("enforces strict opt_string validation (never silently dropping non-string or whitespace-only inputs)", function()
            local n, ne = url_guard.opt_string(nil, "state")
            test.is_nil(n)
            test.is_nil(ne)

            local ok, oke = url_guard.opt_string("  open  ", "state")
            test.is_nil(oke)
            test.eq(ok, "open")

            for _, bad in ipairs({ "", "   ", "\t\n", 123, true, {} }) do
                local v, err = url_guard.opt_string(bad, "state")
                test.is_nil(v)
                test.not_nil(err)
            end
        end)

        test.it("redacts explicit secrets, Bearer tokens, JWTs, and dG9r tokens without corrupting plain English prose", function()
            local sentinel = table.concat({ "ic", "test", "sentinel", "0001" }, "_")
            local jwt_hdr = "eyJ" .. "hbGciOiJIUzI1NiJ9"
            local jwt_pay = "eyJ" .. "zdWIiOiIxMjM0NTYifQ"
            local jwt_sig = "sig" .. "natureValue12345"
            local jwt = table.concat({ jwt_hdr, jwt_pay, jwt_sig }, ".")
            local ic_tok = "dG9r:" .. table.concat({ "abc", "123", "XYZ" }, "")
            local raw = "Auth failed: Bearer " .. "sampleBearerVal" .. " with " .. sentinel .. " and " .. jwt .. " and " .. ic_tok
            local cleaned = url_guard.redact(raw, { sentinel })

            test.is_true(cleaned:find(sentinel, 1, true) == nil)
            test.is_true(cleaned:find("sampleBearerVal", 1, true) == nil)
            test.is_true(cleaned:find(jwt_hdr, 1, true) == nil)
            test.is_true(cleaned:find("abc123XYZ", 1, true) == nil)
            test.is_true(cleaned:find("Bearer [REDACTED]", 1, true) ~= nil)
            test.is_true(cleaned:find("[REDACTED_JWT]", 1, true) ~= nil)

            local prose = "Customer asked for a billing refund for invoice 4021 on Monday morning."
            test.eq(url_guard.redact(prose, { sentinel }), prose)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
