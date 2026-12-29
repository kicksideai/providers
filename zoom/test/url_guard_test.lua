-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Unit tests for kickside.zoom.client:url_guard (RFC 3986 authority split,
-- SSRF/metadata/non-canonical IPv4/IPv6 blocking, Zoom ID & UUID double-encoding,
-- domain allowlist, calendar date, timeout, access_mode, and prose-safe redaction).

local test = require("test")
local url_guard = require("url_guard")

local function define_tests()
    test.describe("zoom url_guard SSRF, validators, and prose-safe redaction", function()
        test.it("enforces strict HTTPS:443 api.zoom.us/v2/ origin & path pinning with RFC 3986 authority split", function()
            local ok_u, err = url_guard.validate_api_url("https://api.zoom.us/v2/users/me")
            test.is_nil(err)
            test.eq(ok_u, "https://api.zoom.us/v2/users/me")

            local ok_443, err443 = url_guard.validate_api_url("https://api.zoom.us:443/v2/users/me?status=active")
            test.is_nil(err443)
            test.eq(ok_443, "https://api.zoom.us/v2/users/me?status=active")

            local bad_urls = {
                "http://api.zoom.us/v2/users/me",
                "https://api.zoom.us:8443/v2/users/me",
                "https://api.zoom.us./v2/users/me",
                "https://api.zoom.us?evil=1",
                "https://api.zoom.us#frag",
                "https://api.zoom.us/v2/users/me#frag",
                "https://user:pass@api.zoom.us/v2/users/me",
                "https://api.zoom.us/v1/users/me",
                "https://api.zoom.us/v2/",
                "https://api.zoom.us/v2/../oauth/token",
                "https://api.zoom.us/v2/%2e%2e/oauth/token",
                "https://api.zoom.us/v2/users//me",
                "https://api.zoom.us.evil.com/v2/users/me",
                "https://169.254.169.254/v2/users/me",
                "https://100.100.100.200/v2/users/me",
                "https://127.0.0.1/v2/users/me",
                "https://0177.0.0.1/v2/users/me",
                "https://0x7f000001/v2/users/me",
                "https://2130706433/v2/users/me",
                "https://127.1/v2/users/me",
                "https://[::1]/v2/users/me",
                "https://[::ffff:169.254.169.254]/v2/users/me",
                "https://[::ffff:6464:64c8]/v2/users/me",
                "https://[fd00:ec2::254]/v2/users/me",
                "https://metadata.google.internal/v2/users/me",
            }
            for _, u in ipairs(bad_urls) do
                local r, e = url_guard.validate_api_url(u)
                test.is_nil(r, "must reject: " .. u)
                test.not_nil(e, "must error: " .. u)
            end
        end)

        test.it("validates Zoom user IDs, meeting IDs, double-encoded UUIDs, dates, domains, access_mode, and timeouts", function()
            test.eq((url_guard.validate_user_id("me")), "me")
            test.eq((url_guard.validate_user_id("usr_AbC-123")), "usr_AbC-123")
            test.eq((url_guard.validate_user_id("alice@acme.com")), "alice@acme.com")
            test.is_nil((url_guard.validate_user_id("../admin")))
            test.is_nil((url_guard.validate_user_id("alice@acme.com\r\nX-Inject: 1")))

            test.eq((url_guard.validate_numeric_meeting_id("81234567890")), "81234567890")
            test.eq((url_guard.validate_numeric_meeting_id(81234567890)), "81234567890")
            test.is_nil((url_guard.validate_numeric_meeting_id("123")))
            test.is_nil((url_guard.validate_numeric_meeting_id("abc12345")))

            -- Zoom UUID double-encoding for UUIDs starting with '/' or containing '//'
            test.eq((url_guard.validate_meeting_id_or_uuid("/abc//def==")), "/abc//def==")
            test.eq(url_guard.encode_meeting_path_id("/abc//def=="), "%252Fabc%252F%252Fdef%253D%253D")
            test.eq(url_guard.encode_meeting_path_id("abc+def=="), "abc%2Bdef%3D%3D")
            test.is_nil((url_guard.validate_meeting_id_or_uuid("..bad")))

            -- Calendar dates & leap years
            test.eq((url_guard.validate_date("2024-02-29", "from")), "2024-02-29")
            test.is_nil((url_guard.validate_date("2025-02-29", "from")))
            test.is_nil((url_guard.validate_date("2026-13-01", "from")))

            -- allowed_host_domains
            local doms, derr = url_guard.validate_allowed_host_domains("Acme.com, partner.org, acme.com")
            test.is_nil(derr)
            test.eq(#doms, 2)
            test.eq(doms[1], "acme.com")
            test.eq(doms[2], "partner.org")
            test.is_true(url_guard.is_email_domain_allowed("alice@ACME.com", doms))
            test.is_false(url_guard.is_email_domain_allowed("bob@evil.com", doms))
            test.is_true(url_guard.is_email_domain_allowed("anyone@example.com", {}))
            local bad_doms, bad_derr = url_guard.validate_allowed_host_domains("acme.com, ,bad..domain")
            test.is_nil(bad_doms)
            test.not_nil(bad_derr)

            -- access_mode & timeout_seconds
            test.eq((url_guard.validate_access_mode("read_only")), "read_only")
            test.eq((url_guard.validate_access_mode("read_write")), "read_write")
            test.is_nil((url_guard.validate_access_mode("admin")))
            test.eq((url_guard.validate_timeout_seconds("5")), 5)
            test.eq((url_guard.validate_timeout_seconds("120")), 120)
            test.is_nil((url_guard.validate_timeout_seconds("4")))
            test.is_nil((url_guard.validate_timeout_seconds("121")))
            test.is_nil((url_guard.validate_timeout_seconds("30.5")))
        end)

        test.it("redacts secrets and JWTs cleanly without corrupting normal prose, and suppresses 5xx bodies", function()
            local raw = 'Meeting scheduled. Authorization: Bearer topsecret123 access_token="tok_abc" webhook_secret_token=whsec_999 jwt=eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.sig123'
            local out = url_guard.redact(raw, { "custom-secret-val" })
            test.is_true(out:find("Meeting scheduled.", 1, true) == 1)
            test.is_true(out:find("topsecret123", 1, true) == nil)
            test.is_true(out:find("tok_abc", 1, true) == nil)
            test.is_true(out:find("whsec_999", 1, true) == nil)
            test.is_true(out:find("eyJhbGci", 1, true) == nil)

            local msg, det = url_guard.redact_5xx_error(502)
            test.eq(msg, "Zoom API error (HTTP 502): upstream server error")
            test.eq(det, "[REDACTED 5xx response body]")
        end)
    end)
end

return { run = test.run_cases(define_tests) }
