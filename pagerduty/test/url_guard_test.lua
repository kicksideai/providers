-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Unit tests for PagerDuty URL guard: strict https://api.pagerduty.com pinning,
-- canonical RFC 4291 8-hextet IPv6 & non-canonical numeric IPv4 & trailing-dot checks,
-- metadata IP blocking on endpoint_api override, ID/email validators, and redaction.

local test = require("test")
local url_guard = require("url_guard")

local function with_override(origin: string?, fn: () -> ())
    local orig = url_guard._endpoints
    url_guard._endpoints = {
        get = function() return origin end,
    }
    local ok, err = pcall(fn)
    url_guard._endpoints = orig
    if not ok then error(err) end
end

local function define_tests()
    test.describe("pagerduty url_guard", function()
        test.it("pins production strictly to https://api.pagerduty.com and https://api.eu.pagerduty.com on port 443", function()
            local u1, e1 = url_guard.validate_url("https://api.pagerduty.com/incidents?limit=25")
            test.is_nil(e1)
            test.eq(u1, "https://api.pagerduty.com/incidents?limit=25")

            local u2, e2 = url_guard.validate_url("https://api.pagerduty.com:443/abilities")
            test.is_nil(e2)
            test.eq(u2, "https://api.pagerduty.com/abilities")

            local u3, e3 = url_guard.validate_url("https://api.eu.pagerduty.com/incidents?limit=25")
            test.is_nil(e3)
            test.eq(u3, "https://api.eu.pagerduty.com/incidents?limit=25")

            local u4, e4 = url_guard.validate_url("https://api.eu.pagerduty.com:443/abilities")
            test.is_nil(e4)
            test.eq(u4, "https://api.eu.pagerduty.com/abilities")

            local r_us, o_us, err_us = url_guard.validate_region(nil)
            test.is_nil(err_us)
            test.eq(r_us, "us")
            test.eq(o_us, "https://api.pagerduty.com")

            local r_eu, o_eu, err_eu = url_guard.validate_region("eu")
            test.is_nil(err_eu)
            test.eq(r_eu, "eu")
            test.eq(o_eu, "https://api.eu.pagerduty.com")

            local r_bad, _, err_bad = url_guard.validate_region("ap")
            test.is_nil(r_bad)
            test.not_nil(err_bad)

            for _, bad in ipairs({
                "http://api.pagerduty.com/incidents",
                "https://api.pagerduty.com:8443/incidents",
                "https://api.pagerduty.com./incidents",
                "https://api.eu.pagerduty.com./incidents",
                "https://api.uk.pagerduty.com/incidents",
                "https://events.pagerduty.com/v2/enqueue",
                "https://evil.pagerduty.com/incidents",
                "https://api.pagerduty.com.evil.com/incidents",
                "https://user:pass@api.pagerduty.com/incidents",
                "https://api.pagerduty.com/incidents#frag",
                "https://api.pagerduty.com/incidents\\evil",
                "https://api.pagerduty.com/incidents/../abilities",
                "https://api.pagerduty.com/incidents/%2e%2e/abilities",
                "https://api.pagerduty.com/incidents/%2f/abilities",
                "https://api.pagerduty.com//incidents",
                "https://169.254.169.254/latest/meta-data/",
                "https://100.100.100.200/latest/meta-data/",
            }) do
                local out, err = url_guard.validate_url(bad)
                test.is_nil(out, "expected rejection for " .. bad)
                test.not_nil(err, "expected error for " .. bad)
            end
        end)

        test.it("blocks RFC 4291 metadata IPv6, non-canonical numeric IPv4, and trailing dots on endpoint_api override", function()
            for _, bad_host in ipairs({
                "169.254.169.254",
                "169.254.169.254.",
                "100.100.100.200",
                "100.100.100.200.",
                "metadata.google.internal",
                "metadata.google.internal.",
                "metadata.azure.internal",
                "metadata.goog",
                "instance-data",
                "2852039166",
                "0xa9fea9fe",
                "0177.0.0.1",
                "127.1",
                "[fd00:ec2::254]",
                "[fe80::1]",
                "[::ffff:169.254.169.254]",
                "[::ffff:a9fe:a9fe]",
                "[0:0:0:0:0:ffff:a9fe:a9fe]",
                "[::ffff:100.100.100.200]",
                "[::ffff:6464:64c8]",
                "[::169.254.169.254]",
                "[64:ff9b::169.254.169.254]",
                "[64:ff9b::a9fe:a9fe]",
                "[64:ff9b:1::100.100.100.200]",
                "[2001:db8::1::2]",
                "[1:2:3:4:5:6:7:8:9]",
            }) do
                test.is_true(url_guard.is_metadata_host(bad_host), "expected metadata/non-canonical block: " .. bad_host)
            end

            -- Safe local mock override is permitted when configured via endpoint_api
            with_override("http://127.0.0.1:18080", function()
                local orig, o_err = url_guard.resolve_origin()
                test.is_nil(o_err)
                test.eq(orig, "http://127.0.0.1:18080")
                local built, b_err = url_guard.build_api_url(orig :: string, "/incidents", "limit=10")
                test.is_nil(b_err)
                test.eq(built, "http://127.0.0.1:18080/incidents?limit=10")
            end)

            -- Malicious overrides are rejected fail-closed
            for _, bad_ov in ipairs({
                "http://169.254.169.254",
                "http://100.100.100.200",
                "http://[::ffff:6464:64c8]",
                "http://[64:ff9b::a9fe:a9fe]",
                "http://127.1:8080",
                "http://0x7f000001:8080",
                "http://127.0.0.1.:8080",
                "http://user:pass@127.0.0.1:8080",
                "http://127.0.0.1:8080/subpath",
                "ftp://127.0.0.1:8080",
            }) do
                with_override(bad_ov, function()
                    local orig, o_err = url_guard.resolve_origin()
                    test.is_nil(orig, "override must fail: " .. bad_ov)
                    test.not_nil(o_err, "override error expected: " .. bad_ov)
                end)
            end
        end)

        test.it("validates PagerDuty IDs, emails, and redacts tokens and 5xx bodies", function()
            local id, ie = url_guard.validate_id("P1234AB", "service_id")
            test.is_nil(ie)
            test.eq(id, "P1234AB")

            for _, bad_id in ipairs({ "", "../etc", "P123/notes", "P123?x=1", "P123 456" }) do
                local out, err = url_guard.validate_id(bad_id, "id")
                test.is_nil(out, "bad id: " .. bad_id)
                test.not_nil(err)
            end

            local em, ee = url_guard.validate_email("oncall-bot@acme.example.com", "from_email")
            test.is_nil(ee)
            test.eq(em, "oncall-bot@acme.example.com")

            for _, bad_em in ipairs({ "", "no-at", "bad@localhost", "a\r\nb@acme.com", "a b@acme.com", ".a@acme.com", "a@b..com" }) do
                local out, err = url_guard.validate_email(bad_em, "from_email")
                test.is_nil(out, "bad email: " .. bad_em)
                test.not_nil(err)
            end

            local redacted = url_guard.redact(
                "Authorization: Token token=pd-demo-tok and Bearer demo-bearer and secret wh-demo-sec",
                { "pd-demo-tok", "wh-demo-sec" }
            )
            test.is_true(redacted:find("pd-demo-tok", 1, true) == nil)
            test.is_true(redacted:find("demo-bearer", 1, true) == nil)
            test.is_true(redacted:find("wh-demo-sec", 1, true) == nil)
            test.is_true(redacted:find("[REDACTED]", 1, true) ~= nil)

            local msg, det = url_guard.redact_5xx_error(503)
            test.is_true(msg:find("503", 1, true) ~= nil)
            test.eq(det, "[REDACTED 5xx response body]")
        end)
    end)
end

return { run = test.run_cases(define_tests) }
