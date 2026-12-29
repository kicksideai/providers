-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive unit tests for kickside.asana.client:url_guard and timestamp.

local test = require("test")
local url_guard = require("url_guard")
local timestamp = require("timestamp")

local function define_tests()
    test.describe("asana url_guard and timestamp", function()
        test.it("allows pinned HTTPS:443 app.asana.com /api/1.0/ URLs and rejects all other origins/ports/paths", function()
            local ok1, err1 = url_guard.validate_url("https://app.asana.com/api/1.0/workspaces")
            test.is_nil(err1)
            test.eq(ok1, "https://app.asana.com/api/1.0/workspaces")

            local ok2, err2 = url_guard.validate_url("https://app.asana.com:443/api/1.0/tasks/1200001?opt_fields=gid,name")
            test.is_nil(err2)
            test.eq(ok2, "https://app.asana.com/api/1.0/tasks/1200001?opt_fields=gid,name")

            local bad_urls = {
                "http://app.asana.com/api/1.0/workspaces",
                "https://app.asana.com:8443/api/1.0/workspaces",
                "https://app.asana.com/api/2.0/workspaces",
                "https://app.asana.com/-/oauth_token",
                "https://app.asana.com/api/1.0/",
                "https://app.asana.com.evil.example/api/1.0/workspaces",
                "https://user:pass@app.asana.com/api/1.0/workspaces",
                "https://app.asana.com/api/1.0/tasks/../secrets",
                "https://app.asana.com/api/1.0/tasks/%2e%2e/secrets",
                "https://app.asana.com/api/1.0/tasks#frag",
                "https://app.asana.com/api/1.0/tasks\\evil",
                "https://127.0.0.1/api/1.0/workspaces",
                "https://169.254.169.254/api/1.0/workspaces",
                "https://[fd00:ec2::254]/api/1.0/workspaces",
                "https://localhost/api/1.0/workspaces",
            }
            for _, u in ipairs(bad_urls) do
                local res, err = url_guard.validate_url(u)
                test.is_nil(res, "must reject: " .. u)
                test.not_nil(err, "must error on: " .. u)
            end
        end)

        test.it("blocks non-canonical IPv4, CGNAT, IMDS, and RFC 4291/6to4/Teredo/SIIT/NAT64 IPv6 literals", function()
            local blocked_hosts = {
                "127.0.0.1",
                "2130706433",
                "0x7f000001",
                "0177.0.0.1",
                "10.0.0.1",
                "100.64.0.1",
                "100.100.100.200",
                "169.254.169.254",
                "172.16.0.1",
                "192.168.1.1",
                "0.0.0.0",
                "224.0.0.1",
                "[::1]",
                "[::]",
                "[fe80::1]",
                "[fe80::1%eth0]",
                "[fd00:ec2::254]",
                "[::ffff:169.254.169.254]",
                "[::ffff:0:169.254.169.254]",
                "[64:ff9b::169.254.169.254]",
                "[64:ff9b:1::1]",
                "[2002:a9fe:a9fe::1]",
                "[2001:0000::1]",
                "metadata.google.internal",
                "metadata.azure.internal",
                "api.localhost",
                "svc.internal",
            }
            for _, h in ipairs(blocked_hosts) do
                test.is_true(url_guard.is_blocked_host(h), "host must be blocked: " .. h)
            end
            test.is_false(url_guard.is_blocked_host("app.asana.com"))
        end)

        test.it("checks same_origin_and_path parity strictly", function()
            test.is_true(url_guard.same_origin_and_path(
                "https://app.asana.com/api/1.0/tasks/123?opt_fields=gid",
                "https://app.asana.com:443/api/1.0/tasks/123?opt_fields=gid,name"
            ))
            test.is_false(url_guard.same_origin_and_path(
                "https://app.asana.com/api/1.0/tasks/123",
                "https://app.asana.com/api/1.0/tasks/456"
            ))
            test.is_false(url_guard.same_origin_and_path(
                "https://app.asana.com/api/1.0/tasks/123",
                "https://evil.example/api/1.0/tasks/123"
            ))
        end)

        test.it("validates Asana numeric GIDs, allowlists, timeout_seconds, ISO dates, redaction, and RFC3339NANO timestamps", function()
            local g, ge = url_guard.validate_gid("12001234567890", "task_gid")
            test.is_nil(ge)
            test.eq(g, "12001234567890")

            for _, bad in ipairs({ "", "   ", "abc", "123/456", "123-456", "../123", "me" }) do
                local res, err = url_guard.validate_gid(bad, "gid")
                test.is_nil(res)
                test.not_nil(err)
            end

            local al, ale = url_guard.parse_gid_allowlist(" 111, 222 ,333 ", "allowed_workspace_gids")
            test.is_nil(ale)
            test.is_true(al["111"])
            test.is_true(al["222"])
            test.is_true(al["333"])
            test.is_nil(al["444"])

            local bad_al, bad_ale = url_guard.parse_gid_allowlist("111,not-a-gid", "allowed_workspace_gids")
            test.is_nil(bad_al)
            test.not_nil(bad_ale)

            -- No silent clamping on timeout_seconds
            test.eq(assert(url_guard.validate_timeout_seconds("30")), 30)
            test.eq(assert(url_guard.validate_timeout_seconds(120)), 120)
            local _, err_low = url_guard.validate_timeout_seconds("4")
            test.not_nil(err_low)
            local _, err_high = url_guard.validate_timeout_seconds("121")
            test.not_nil(err_high)

            -- Calendar date check
            test.eq(assert(url_guard.validate_iso_date("2026-02-28", "due_on")), "2026-02-28")
            local _, bad_feb = url_guard.validate_iso_date("2026-02-29", "due_on")
            test.not_nil(bad_feb)

            -- Secret redaction without mutating normal English
            local redacted = url_guard.redact(
                "Auth failed Bearer secret-bearer-token-9999 with my-secret-pat-12345 and normal text",
                { "my-secret-pat-12345" }
            )
            test.is_true(redacted:find("secret-bearer-token-9999", 1, true) == nil)
            test.is_true(redacted:find("my-secret-pat-12345", 1, true) == nil)
            test.is_true(redacted:find("normal text", 1, true) ~= nil)

            -- Fixed-width UTC RFC3339NANO timestamp parsing
            local ts = assert(timestamp.parse("2026-05-01T10:20:30.25Z"))
            test.eq(ts.rfc3339, "2026-05-01T10:20:30Z")
            test.eq(ts.rfc3339nano, "2026-05-01T10:20:30.250000000Z")
        end)
    end)
end

return { run = test.run_cases(define_tests) }
