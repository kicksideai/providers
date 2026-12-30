-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive unit tests for kickside.datadog.client:url_guard:
-- strict site allowlist, canonical RFC 4291 8-hextet IPv6 parser, non-canonical
-- numeric IPv4 + trailing-dot DNS rejection, cloud metadata blocking, strict
-- is_missing_endpoint_error (PERMISSION_DENIED never falls back), exact 64-bit
-- integer ID preservation, fail-closed non-string allowed_tags, and redaction.

local test = require("test")
local url_guard = require("url_guard")

local function define_tests()
    test.describe("datadog url_guard", function()
        test.it("accepts all 9 official Datadog sites and rejects arbitrary or malformed sites", function()
            local expected = {
                ["datadoghq.com"] = "https://api.datadoghq.com",
                ["us3.datadoghq.com"] = "https://api.us3.datadoghq.com",
                ["us5.datadoghq.com"] = "https://api.us5.datadoghq.com",
                ["datadoghq.eu"] = "https://api.datadoghq.eu",
                ["ap1.datadoghq.com"] = "https://api.ap1.datadoghq.com",
                ["ddog-gov.com"] = "https://api.ddog-gov.com",
                ["ap2.datadoghq.com"] = "https://api.ap2.datadoghq.com",
                ["uk1.datadoghq.com"] = "https://api.uk1.datadoghq.com",
                ["us2.ddog-gov.com"] = "https://api.us2.ddog-gov.com",
            }
            for site, origin in pairs(expected) do
                local s, o, err = url_guard.validate_site(site)
                test.is_nil(err, site)
                test.eq(s, site)
                test.eq(o, origin)
            end

            -- Default when nil or blank
            local ds, do_, derr = url_guard.validate_site(nil)
            test.is_nil(derr)
            test.eq(ds, "datadoghq.com")
            test.eq(do_, "https://api.datadoghq.com")

            for _, bad in ipairs({
                "evil.datadoghq.com",
                "us3.datadoghq.eu",
                "datadoghq.com.",
                "https://api.datadoghq.com",
                "169.254.169.254",
                "100.100.100.200",
                "api.datadoghq.com",
            }) do
                local s, _, err = url_guard.validate_site(bad)
                test.is_nil(s, bad)
                test.not_nil(err, bad)
            end

            -- Non-string site fails closed
            local s2, _, err2 = url_guard.validate_site(123)
            test.is_nil(s2)
            test.not_nil(err2)
        end)

        test.it("enforces HTTPS:443, /api/v1/ or /api/v2/ prefix, and blocks traversal, userinfo, and metadata hosts", function()
            local ok1, e1 = url_guard.build_api_url("https://api.datadoghq.com", "/api/v1/validate")
            test.is_nil(e1)
            test.eq(ok1, "https://api.datadoghq.com/api/v1/validate")

            local ok2, e2 = url_guard.build_api_url("https://api.ddog-gov.com", "/api/v2/logs/events/search")
            test.is_nil(e2)
            test.eq(ok2, "https://api.ddog-gov.com/api/v2/logs/events/search")

            local bad_urls = {
                "http://api.datadoghq.com/api/v1/validate",
                "https://api.datadoghq.com:8443/api/v1/validate",
                "https://api.datadoghq.com./api/v1/validate",
                "https://user:pass@api.datadoghq.com/api/v1/validate",
                "https://api.datadoghq.com/api/v1/monitor/../../etc/passwd",
                "https://api.datadoghq.com/api/v1/monitor/%2e%2e/secret",
                "https://api.datadoghq.com/api/v1/monitor/%2f/secret",
                "https://api.datadoghq.com/api/v1/monitor\\evil",
                "https://api.datadoghq.com/not-api/v1/validate",
                "https://evil.com/api/v1/validate",
                "https://169.254.169.254/api/v1/validate",
                "https://100.100.100.200/api/v1/validate",
                "https://[fd00:ec2::254]/api/v1/validate",
                "https://[::ffff:169.254.169.254]/api/v1/validate",
                "https://[::ffff:100.100.100.200]/api/v1/validate",
                "https://[::ffff:6464:64c8]/api/v1/validate",
                "https://metadata.google.internal/api/v1/validate",
            }
            for _, u in ipairs(bad_urls) do
                local v, err = url_guard.validate_url(u)
                test.is_nil(v, u)
                test.not_nil(err, u)
            end
        end)

        test.it("parses RFC 4291 8-hextet IPv6 and blocks metadata, mapped IPv6, NAT64, and non-canonical numeric IPv4", function()
            local h = url_guard.parse_ipv6_hextets("::ffff:169.254.169.254")
            test.not_nil(h)
            test.eq(#h, 8)
            test.eq(h[6], 0xffff)
            test.eq(h[7], 0xa9fe)
            test.eq(h[8], 0xa9fe)

            test.is_nil(url_guard.parse_ipv6_hextets("2001::db8::1"))
            test.is_nil(url_guard.parse_ipv6_hextets("1:2:3"))

            local blocked_hosts = {
                "169.254.169.254",
                "100.100.100.200",
                "metadata.google.internal",
                "metadata.google.internal.",
                "metadata.azure.internal",
                "metadata.goog",
                "instance-data",
                "[fd00:ec2::254]",
                "[fe80::1]",
                "[::ffff:169.254.169.254]",
                "[::ffff:a9fe:a9fe]",
                "[::ffff:100.100.100.200]",
                "[::ffff:6464:64c8]",
                "[64:ff9b::169.254.169.254]",
                "[64:ff9b::100.100.100.200]",
                "[0:0:0:0:0:ffff:a9fe:a9fe]",
                "2852039166",
                "0xa9fea9fe",
                "0177.0.0.1",
                "127.1",
                "[bad::ipv6::host]",
            }
            for _, host in ipairs(blocked_hosts) do
                test.is_true(url_guard.is_metadata_host(host), "must block " .. host)
            end
            test.is_false(url_guard.is_metadata_host("api.datadoghq.com"))
            test.is_false(url_guard.is_metadata_host("127.0.0.1"))
        end)

        test.it("fails closed on endpoint_api PERMISSION_DENIED and rejects unsafe endpoint overrides", function()
            local orig = url_guard._endpoints
            local ok, run_err = pcall(function()
                -- PERMISSION_DENIED must NEVER fall back to public origin!
                url_guard._endpoints = {
                    get = function()
                        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "registry access denied" })
                    end,
                }
                local origin, err = url_guard.resolve_origin("datadoghq.com")
                test.is_nil(origin)
                test.not_nil(err)
                test.is_true(errors.is(err, errors.PERMISSION_DENIED))

                -- NOT_FOUND falls back cleanly to validated Datadog site origin
                url_guard._endpoints = {
                    get = function()
                        return nil, errors.new({ kind = errors.NOT_FOUND, message = "endpoint descriptor is missing" })
                    end,
                }
                local fb_origin, fb_err = url_guard.resolve_origin("datadoghq.eu")
                test.is_nil(fb_err)
                test.eq(fb_origin, "https://api.datadoghq.eu")

                -- Rejects trailing dot, non-canonical IPv4, malformed IPv6, and metadata host overrides
                for _, bad_ep in ipairs({
                    "https://api.datadoghq.com.",
                    "http://0177.0.0.1:8080",
                    "http://2130706433:8080",
                    "http://169.254.169.254",
                    "http://100.100.100.200",
                    "http://[::ffff:6464:64c8]",
                    "http://[bad::ipv6::addr]:8080",
                }) do
                    url_guard._endpoints = { get = function() return bad_ep, nil end }
                    local o, e = url_guard.resolve_origin("datadoghq.com")
                    test.is_nil(o, bad_ep)
                    test.not_nil(e, bad_ep)
                end

                -- Valid local mock override works
                url_guard._endpoints = { get = function() return "http://127.0.0.1:19999", nil end }
                local mock_o, mock_e = url_guard.resolve_origin("datadoghq.com")
                test.is_nil(mock_e)
                test.eq(mock_o, "http://127.0.0.1:19999")
            end)
            url_guard._endpoints = orig
            if not ok then error(run_err) end
        end)

        test.it("preserves exact 64-bit integer IDs and fails closed on non-string allowed_tags", function()
            local big_id = "9007199254740993"
            local v1, e1 = url_guard.validate_int64_id(big_id, "monitor_id")
            test.is_nil(e1)
            test.eq(v1, big_id)

            local v2, e2 = url_guard.validate_int64_id(123456789, "monitor_id")
            test.is_nil(e2)
            test.eq(v2, "123456789")

            for _, bad_id in ipairs({ "0", "-5", "abc", "12.34", "9223372036854775808", "", "123/456" }) do
                local v, err = url_guard.validate_int64_id(bad_id, "monitor_id")
                test.is_nil(v, bad_id)
                test.not_nil(err, bad_id)
            end
            local v_float, e_float = url_guard.validate_int64_id(12.5, "monitor_id")
            test.is_nil(v_float)
            test.not_nil(e_float)

            -- allowed_tags: valid CSV string
            local parsed, p_err = url_guard.parse_allowed_tags("Env:Prod, team:payments , env:prod")
            test.is_nil(p_err)
            test.is_true(parsed.has_allowlist)
            test.eq(#parsed.list, 2)
            test.is_true(parsed.set["env:prod"])
            test.is_true(parsed.set["team:payments"])

            -- allowed_tags: nil / empty = unrestricted
            local empty_p, ep_err = url_guard.parse_allowed_tags("")
            test.is_nil(ep_err)
            test.is_false(empty_p.has_allowlist)

            -- allowed_tags: non-string MUST fail closed!
            for _, bad_tags in ipairs({ 123, true, { "env:prod" } }) do
                local p, err = url_guard.parse_allowed_tags(bad_tags)
                test.is_nil(p)
                test.not_nil(err)
                test.is_true(errors.is(err, errors.INVALID))
            end

            -- allowed_tags: wildcard / injection fails closed
            local wp, werr = url_guard.parse_allowed_tags("env:*")
            test.is_nil(wp)
            test.not_nil(werr)
        end)

        test.it("redacts DD-API-KEY, DD-APPLICATION-KEY, caller secrets, and 5xx bodies", function()
            local raw = "DD-API-KEY: test-dd-api-key DD-APPLICATION-KEY=test-dd-app-key api_key=foo app_key=bar"
            local redacted = url_guard.redact(raw, { "test-dd-api-key", "test-dd-app-key" })
            test.is_nil(redacted:find("test-dd-api-key", 1, true))
            test.is_nil(redacted:find("test-dd-app-key", 1, true))
            test.is_nil(redacted:find("api_key=foo", 1, true))
            test.is_nil(redacted:find("app_key=bar", 1, true))

            local msg, det = url_guard.redact_5xx_error(502)
            test.is_true(msg:find("502", 1, true) ~= nil)
            test.eq(det, "[REDACTED 5xx response body]")
        end)
    end)
end

return { run = test.run_cases(define_tests) }
