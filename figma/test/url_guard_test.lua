-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive unit tests for kickside.figma.client:url_guard:
-- RFC 3986 ^([^/%?#]+)(.*)$ authority split, HTTPS:443 api.figma.com pinning,
-- non-canonical IPv4, private/mapped/NAT64 IPv6, metadata host blocking,
-- path traversal rejection, all Figma validators, and prose-safe redaction.

local test = require("test")
local url_guard = require("url_guard")

local function define_tests()
    test.describe("figma url_guard, SSRF pinning, validators, and prose-safe redaction", function()
        test.it("allows strictly HTTPS:443 api.figma.com/v1/* and /v2/* URLs", function()
            local u1, e1 = url_guard.validate_api_url("https://api.figma.com/v1/me")
            test.is_nil(e1)
            test.eq(u1, "https://api.figma.com/v1/me")

            local u2, e2 = url_guard.validate_api_url("https://api.figma.com:443/v2/webhooks?team_id=123")
            test.is_nil(e2)
            test.eq(u2, "https://api.figma.com/v2/webhooks?team_id=123")

            local u3, e3 = url_guard.build_api_url("/v1/files/abc123XYZ/comments", "as_md=true")
            test.is_nil(e3)
            test.eq(u3, "https://api.figma.com/v1/files/abc123XYZ/comments?as_md=true")
        end)

        test.it("rejects RFC 3986 query/fragment authority tricks, non-443 ports, plain HTTP, foreign hosts, traversal, and metadata/private IPs", function()
            local bad_urls = {
                "",
                "http://api.figma.com/v1/me",
                "https://api.figma.com:8443/v1/me",
                "https://api.figma.com./v1/me",
                "https://api.figma.com?v1/me",
                "https://api.figma.com#v1/me",
                "https://api.figma.com/v3/me",
                "https://api.figma.com/",
                "https://api.figma.com/v1/../v2/me",
                "https://api.figma.com/v1/%2e%2e/me",
                "https://api.figma.com/v1//me",
                "https://api.figma.com/v1/me\\evil",
                "https://user:pass@api.figma.com/v1/me",
                "https://api.figma.com.evil.com/v1/me",
                "https://www.figma.com/v1/me",
                "https://169.254.169.254/v1/me",
                "https://169.254.169.254?v1/me",
                "https://100.100.100.200/v1/me",
                "https://2852039166/v1/me",
                "https://0xa9fea9fe/v1/me",
                "https://0177.0.0.1/v1/me",
                "https://127.1/v1/me",
                "https://[::ffff:169.254.169.254]/v1/me",
                "https://[::ffff:a9fe:a9fe]/v1/me",
                "https://[64:ff9b::169.254.169.254]/v1/me",
                "https://[fd00:ec2::254]/v1/me",
                "https://[fe80::1]/v1/me",
                "https://metadata.google.internal/v1/me",
            }
            for _, u in ipairs(bad_urls) do
                local ok_u, err = url_guard.validate_api_url(u)
                test.is_nil(ok_u, "must reject: " .. u)
                test.is_true(errors.is(err, errors.INVALID), "expected INVALID for " .. u)
            end

            -- Direct host checks for non-canonical IPv4 & RFC 4291 IPv6
            local blocked_hosts = {
                "127.0.0.1", "10.0.0.1", "172.16.0.1", "192.168.1.1", "100.64.0.1",
                "169.254.169.254", "100.100.100.200", "2130706433", "0x7f000001",
                "127.1", "0177.0.0.1", "[::1]", "[::]", "[::ffff:127.0.0.1]",
                "[::ffff:6464:64c8]", "[64:ff9b::10.0.0.1]", "[fc00::1]",
                "[fe80::1]", "[::bad::ipv6]", "localhost", "foo.internal", "api.figma.com.",
            }
            for _, h in ipairs(blocked_hosts) do
                test.is_true(url_guard.is_private_or_blocked_host(h), "host should be blocked: " .. h)
            end
            test.is_false(url_guard.is_private_or_blocked_host("api.figma.com"))
        end)

        test.it("validates Figma identifiers, allowlists, bounds, and settings strictly", function()
            local fk, fk_err = url_guard.validate_file_key("AbC123_def-456")
            test.is_nil(fk_err)
            test.eq(fk, "AbC123_def-456")
            test.is_nil((url_guard.validate_file_key("ab")))
            test.is_nil((url_guard.validate_file_key("abc/def")))
            test.is_nil((url_guard.validate_file_key("abc..def")))

            local tid, tid_err = url_guard.validate_team_id("1234567890")
            test.is_nil(tid_err)
            test.eq(tid, "1234567890")
            test.is_nil((url_guard.validate_team_id("team_abc")))

            local pid, pid_err = url_guard.validate_project_id("987654")
            test.is_nil(pid_err)
            test.eq(pid, "987654")
            test.is_nil((url_guard.validate_project_id("")))

            local nids, nids_err = url_guard.validate_node_ids({ "0:1", "12:345", "I12:34;56:78", "0:1" })
            test.is_nil(nids_err)
            test.eq(#nids, 3)
            test.is_nil((url_guard.validate_node_ids({})))
            test.is_nil((url_guard.validate_node_ids({ "bad/node" })))

            local allow, a_err = url_guard.validate_allowed_file_keys(" fileA123 , fileB456,fileA123 ")
            test.is_nil(a_err)
            test.eq(#allow.list, 2)
            test.is_true(allow.set["fileA123"])
            test.is_true(allow.set["fileB456"])
            local _, bad_allow = url_guard.validate_allowed_file_keys("fileA123,,fileB456")
            test.not_nil(bad_allow)

            test.eq((url_guard.validate_timeout_seconds("30")), 30)
            test.eq((url_guard.validate_timeout_seconds("5")), 5)
            test.eq((url_guard.validate_timeout_seconds("120")), 120)
            test.is_nil((url_guard.validate_timeout_seconds("4")))
            test.is_nil((url_guard.validate_timeout_seconds("121")))
            test.is_nil((url_guard.validate_timeout_seconds(30)))

            test.eq((url_guard.validate_depth(nil, 2)), 2)
            test.eq((url_guard.validate_depth(6, 2)), 6)
            test.is_nil((url_guard.validate_depth(0, 2)))
            test.is_nil((url_guard.validate_depth(7, 2)))

            test.eq((url_guard.validate_image_format("SVG")), "svg")
            test.is_nil((url_guard.validate_image_format("bmp")))
            test.eq((url_guard.validate_image_scale(2.5)), 2.5)
            test.is_nil((url_guard.validate_image_scale(5)))

            test.eq((url_guard.validate_webhook_passcode("my-passcode-123")), "my-passcode-123")
            test.is_nil((url_guard.validate_webhook_passcode(string.rep("a", 101))))
            test.is_nil((url_guard.validate_webhook_passcode("bad\npass")))
        end)

        test.it("redacts Figma tokens, headers, passcodes, and JWTs while preserving normal prose", function()
            local pat = "figd_ABC123secretTokenXYZ"
            local oauth_tok = "figu_OAUTH987secretToken"
            local jwt = table.concat({ "eyJ" .. "hbGciOiJIUzI1NiJ9", "eyJ" .. "zdWIiOiIxMjM0NTYifQ", "sigVALUE123" }, ".")
            local sample = "Failed with X-Figma-Token: " .. pat
                .. " and Authorization: Bearer " .. oauth_tok
                .. ' {"passcode":"top-secret-99","access_token":"tok-abc"} ' .. jwt
            local out = url_guard.redact(sample, { "custom-secret-val" })
            test.is_true(out:find(pat, 1, true) == nil)
            test.is_true(out:find(oauth_tok, 1, true) == nil)
            test.is_true(out:find("top-secret-99", 1, true) == nil)
            test.is_true(out:find("tok-abc", 1, true) == nil)
            test.is_true(out:find(jwt, 1, true) == nil)

            -- Prose-safe: normal English sentences mentioning "passcode" or "access_token" stay readable
            local prose = "Figma webhook passcode is required when verifying deliveries."
            test.eq(url_guard.redact(prose), prose)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
