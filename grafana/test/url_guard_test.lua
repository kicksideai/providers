-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive SSRF, HTTPS:443 origin pinning, non-canonical IPv4/IPv6/IMDS
-- blocking, UID/option validator, and secret redaction tests for kickside/grafana.

local test = require("test")
local url_guard = require("url_guard")

local function define_tests()
    test.describe("grafana url_guard SSRF, origin pinning, validators, and redaction", function()
        test.it("accepts valid HTTPS:443 Grafana Cloud and self-hosted URLs with optional clean subpath", function()
            local u1, e1 = url_guard.validate_base_url("https://myorg.grafana.net")
            test.is_nil(e1)
            test.eq(u1, "https://myorg.grafana.net")

            local u2, e2 = url_guard.validate_base_url("https://OPS.Example.COM:443/grafana/")
            test.is_nil(e2)
            test.eq(u2, "https://ops.example.com/grafana")

            local built, b_err = url_guard.build_url("https://ops.example.com/grafana", "/api/dashboards/uid/abc-1", "limit=10")
            test.is_nil(b_err)
            test.eq(built, "https://ops.example.com/grafana/api/dashboards/uid/abc-1?limit=10")

            test.is_true(url_guard.same_origin_and_path(
                "https://myorg.grafana.net/api/org?x=1",
                "https://myorg.grafana.net:443/api/org"
            ))
            test.is_false(url_guard.same_origin_and_path(
                "https://myorg.grafana.net/api/org",
                "https://evil.example.com/api/org"
            ))
            test.is_false(url_guard.same_origin_and_path(
                "https://myorg.grafana.net/api/org",
                "https://myorg.grafana.net/api/other"
            ))
        end)

        test.it("rejects plain HTTP, non-443 ports, userinfo, traversal, IPv4/IPv6/CGNAT/IMDS, and local/internal hosts", function()
            local bad_bases = {
                "http://myorg.grafana.net",
                "https://myorg.grafana.net:3000",
                "https://myorg.grafana.net:8443",
                "https://myorg.grafana.net:0443",
                "https://myorg.grafana.net:00443",
                "https://user:pass@myorg.grafana.net",
                "https://myorg.grafana.net/grafana#frag",
                "https://myorg.grafana.net/grafana?x=1",
                "https://myorg.grafana.net/grafana/../secret",
                "https://myorg.grafana.net/grafana/%2e%2e/secret",
                "https://myorg.grafana.net.",
                "https://localhost",
                "https://grafana.local",
                "https://grafana.internal",
                "https://sub.localhost",
                "https://metadata.google.internal",
                "https://metadata.azure.internal",
                "https://metadata.goog",
                "https://instance-data",
                "https://127.0.0.1",
                "https://10.0.0.5",
                "https://172.16.0.10",
                "https://192.168.1.10",
                "https://100.64.0.1",
                "https://169.254.169.254",
                "https://8.8.8.8",
                "https://127.1",
                "https://2130706433",
                "https://0x7f000001",
                "https://0177.0.0.1",
                "https://[::1]",
                "https://[fe80::1]",
                "https://[fd00:ec2::254]",
                "https://[::ffff:169.254.169.254]",
                "https://[64:ff9b::169.254.169.254]",
                "https://[2002:7f00:0001::]",
                "https://singlelabel",
            }
            for _, candidate in ipairs(bad_bases) do
                local out, err = url_guard.validate_base_url(candidate)
                test.is_nil(out, "expected rejection for base_url: " .. candidate)
                test.not_nil(err, "expected error for base_url: " .. candidate)
            end

            -- Reject leading-zero port in origin_of & validate_url as well
            test.is_nil(url_guard.origin_of("https://myorg.grafana.net:0443/api/org"))
            local _, lz_url_err = url_guard.validate_url("https://myorg.grafana.net:0443/api/org", "https://myorg.grafana.net")
            test.not_nil(lz_url_err)

            -- Reject cross-origin and non-/api/ outbound URLs
            local _, cross_err = url_guard.validate_url("https://other.grafana.net/api/org", "https://myorg.grafana.net")
            test.not_nil(cross_err)
            local _, non_api_err = url_guard.validate_url("https://myorg.grafana.net/login", "https://myorg.grafana.net")
            test.not_nil(non_api_err)
            local _, bad_path_err = url_guard.build_url("https://myorg.grafana.net", "/api/dashboards/../admin")
            test.not_nil(bad_path_err)
            local _, proto_rel_err = url_guard.build_url("https://myorg.grafana.net", "//evil.example/api/org")
            test.not_nil(proto_rel_err)
        end)

        test.it("validates UIDs, CSV lists, org_id, timeout, query range, and silence duration strictly", function()
            local uid, u_err = url_guard.validate_uid("prom-main_01", "datasource_uid")
            test.is_nil(u_err)
            test.eq(uid, "prom-main_01")

            local _, bad_uid = url_guard.validate_uid("../etc/passwd", "datasource_uid")
            test.not_nil(bad_uid)
            local _, bad_uid2 = url_guard.validate_uid("has space", "datasource_uid")
            test.not_nil(bad_uid2)

            local list, l_err = url_guard.parse_uid_list("b-ds, a-ds, b-ds", "allowed_datasource_uids")
            test.is_nil(l_err)
            test.eq(#list, 2)
            test.eq(list[1], "a-ds")
            test.eq(list[2], "b-ds")

            local _, bad_list = url_guard.parse_uid_list("good-ds, ,other", "allowed_datasource_uids")
            test.not_nil(bad_list)

            local oid, o_err = url_guard.validate_org_id("42")
            test.is_nil(o_err)
            test.eq(oid, "42")
            local _, bad_oid = url_guard.validate_org_id("0")
            test.not_nil(bad_oid)

            local to, to_err = url_guard.validate_timeout_seconds("30", 15)
            test.is_nil(to_err)
            test.eq(to, 30)
            local _, bad_to = url_guard.validate_timeout_seconds("999", 15)
            test.not_nil(bad_to)

            local qr, qr_err = url_guard.validate_max_query_range_seconds("3600", 86400)
            test.is_nil(qr_err)
            test.eq(qr, 3600)
            local _, bad_qr = url_guard.validate_max_query_range_seconds("30", 86400)
            test.not_nil(bad_qr)

            local sd, sd_err = url_guard.validate_max_silence_duration_seconds("7200", 86400)
            test.is_nil(sd_err)
            test.eq(sd, 7200)
            local _, bad_sd = url_guard.validate_max_silence_duration_seconds("9999999", 86400)
            test.not_nil(bad_sd)
        end)

        test.it("redacts glsa_, glc_, Bearer, JWT, and explicit secrets without corrupting prose", function()
            local fake_sa = "glsa" .. "_sample0001_deadbeef"
            local fake_cloud = "glc" .. "_sample0002_cafebabe"
            local fake_wh = "whsec_unit_test_secret_9876"
            local fake_jwt = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjMifQ.signature123"
            local raw = "Failed calling Grafana with Bearer tok_abc123 token=" .. fake_sa
                .. " cloud=" .. fake_cloud .. " wh=" .. fake_wh .. " jwt=" .. fake_jwt
            local cleaned = url_guard.redact(raw, { fake_sa, fake_wh })
            test.is_true(cleaned:find(fake_sa, 1, true) == nil)
            test.is_true(cleaned:find(fake_cloud, 1, true) == nil)
            test.is_true(cleaned:find(fake_wh, 1, true) == nil)
            test.is_true(cleaned:find(fake_jwt, 1, true) == nil)
            test.is_true(cleaned:find("tok_abc123", 1, true) == nil)
            test.is_true(cleaned:find("Failed calling Grafana", 1, true) ~= nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
