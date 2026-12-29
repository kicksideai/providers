-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict HTTPS:443 origin allowlist, identifier/bucket/DNS validation,
-- allowlist parsing, strict endpoint_api override validation, and API token redaction tests.

local test = require("test")
local url_guard = require("url_guard")

local function define_tests()
    test.describe("cloudflare url_guard", function()
        test.it("allows only HTTPS:443 on api.cloudflare.com under /client/v4", function()
            local ok_url, err = url_guard.validate_url("https://api.cloudflare.com/client/v4/user/tokens/verify")
            test.is_nil(err)
            test.eq(ok_url, "https://api.cloudflare.com/client/v4/user/tokens/verify")

            local port_url, p_err = url_guard.validate_url("https://api.cloudflare.com:443/client/v4/zones")
            test.is_nil(p_err)
            test.eq(port_url, "https://api.cloudflare.com/client/v4/zones")

            local built, b_err = url_guard.build_url("/zones", "page=1&per_page=20")
            test.is_nil(b_err)
            test.eq(built, "https://api.cloudflare.com/client/v4/zones?page=1&per_page=20")
        end)

        test.it("rejects plain HTTP, wrong ports, foreign hosts, non-v4 paths, metadata IPs, userinfo, and traversal", function()
            local bad_urls = {
                "http://api.cloudflare.com/client/v4/zones",
                "https://api.cloudflare.com:8443/client/v4/zones",
                "https://api.cloudflare.com/other/path",
                "https://evil.example.com/client/v4/zones",
                "https://169.254.169.254/latest/meta-data",
                "https://127.0.0.1/client/v4/zones",
                "https://user:pass@api.cloudflare.com/client/v4/zones",
                "https://api.cloudflare.com/client/v4/zones/../secret",
                "https://api.cloudflare.com/client/v4/zones/%2e%2e/secret",
                "https://api.cloudflare.com/client/v4/zones/%2fsecret",
                "https://api.cloudflare.com/client/v4/zones#frag",
                "https://api.cloudflare.com\\client\\v4\\zones",
                "",
            }
            for _, bad in ipairs(bad_urls) do
                local out, err = url_guard.validate_url(bad)
                test.is_nil(out, "must reject: " .. bad)
                test.not_nil(err, "must return error for: " .. bad)
                test.eq(err:kind(), errors.INVALID)
            end
        end)

        test.it("validates 32-hex account_id and zone_id strictly", function()
            local aid, err = url_guard.validate_account_id("023E105F4ECEF8AD9CA31A8372D0C353")
            test.is_nil(err)
            test.eq(aid, "023e105f4ecef8ad9ca31a8372d0c353")

            local zid, zerr = url_guard.validate_zone_id("abcdef0123456789abcdef0123456789")
            test.is_nil(zerr)
            test.eq(zid, "abcdef0123456789abcdef0123456789")

            local bad_ids = {
                "",
                "short",
                "../023e105f4ecef8ad9ca31a8372d0c35",
                "023e105f4ecef8ad9ca31a8372d0c35g",
                "023e105f4ecef8ad9ca31a8372d0c353/extra",
                "023e105f4ecef8ad9ca31a8372d0c353?a=1",
            }
            for _, bad in ipairs(bad_ids) do
                local out, id_err = url_guard.validate_account_id(bad)
                test.is_nil(out, "must reject account_id: " .. bad)
                test.not_nil(id_err)
                test.eq(id_err:kind(), errors.INVALID)
            end
        end)

        test.it("validates R2 bucket names and DNS record types, names (including '@' apex), and IDs strictly", function()
            local b, berr = url_guard.validate_bucket_name("ml-datasets-2026")
            test.is_nil(berr)
            test.eq(b, "ml-datasets-2026")

            local bad_buckets = {
                "",
                "ab",
                "-leading-dash",
                "trailing-dash-",
                "UpperCase",
                "has.dot",
                "../escape",
                "bucket/sub",
                "bucket%2fsub",
                string.rep("a", 64),
            }
            for _, bad in ipairs(bad_buckets) do
                local out, err = url_guard.validate_bucket_name(bad)
                test.is_nil(out, "must reject bucket: " .. bad)
                test.not_nil(err)
                test.eq(err:kind(), errors.INVALID)
            end

            local dt, dterr = url_guard.validate_dns_record_type("cname")
            test.is_nil(dterr)
            test.eq(dt, "CNAME")
            local bad_dt, bad_dterr = url_guard.validate_dns_record_type("EVIL_TYPE")
            test.is_nil(bad_dt)
            test.not_nil(bad_dterr)

            -- '@' apex shorthand accepted; embedded '@' or whitespace rejected
            local apex, aerr = url_guard.validate_dns_name("@")
            test.is_nil(aerr)
            test.eq(apex, "@")
            local apex_trimmed, aerr2 = url_guard.validate_dns_name("  @  ")
            test.is_nil(aerr2)
            test.eq(apex_trimmed, "@")
            local sub, serr = url_guard.validate_dns_name("api.example.com")
            test.is_nil(serr)
            test.eq(sub, "api.example.com")
            for _, bad_name in ipairs({ "", "user@example.com", "bad name.com", "bad/name.com" }) do
                local out, nerr = url_guard.validate_dns_name(bad_name)
                test.is_nil(out, "must reject dns name: " .. bad_name)
                test.not_nil(nerr)
            end

            local rid, rerr = url_guard.validate_record_id("rec_0123456789-abcdef")
            test.is_nil(rerr)
            test.eq(rid, "rec_0123456789-abcdef")
            local bad_rid, bad_rerr = url_guard.validate_record_id("../other")
            test.is_nil(bad_rid)
            test.not_nil(bad_rerr)
        end)

        test.it("parses zone_allowlist and bucket_allowlist and rejects malformed entries", function()
            local zl, zerr = url_guard.parse_zone_allowlist("023E105F4ECEF8AD9CA31A8372D0C353, Example.COM")
            test.is_nil(zerr)
            test.eq(zl.count, 2)
            test.is_true(zl.ids["023e105f4ecef8ad9ca31a8372d0c353"])
            test.is_true(zl.names["example.com"])
            test.is_true(zl.has_names)

            local bad_zl, bad_zerr = url_guard.parse_zone_allowlist("not_a_domain_or_id")
            test.is_nil(bad_zl)
            test.not_nil(bad_zerr)

            local bl, berr = url_guard.parse_bucket_allowlist("ml-datasets, model-checkpoints")
            test.is_nil(berr)
            test.eq(bl.count, 2)
            test.is_true(bl.set["ml-datasets"])
            test.is_true(bl.set["model-checkpoints"])

            local bad_bl, bad_berr = url_guard.parse_bucket_allowlist("bad/bucket")
            test.is_nil(bad_bl)
            test.not_nil(bad_berr)
        end)

        test.it("redacts explicit API tokens, Bearer values, and auth headers", function()
            local fake_tok = "cf_test_SECRET_0000111122223333"
            local raw = "error: Bearer " .. fake_tok .. " and token=" .. fake_tok .. " X-Auth-Key: rawkey999"
            local clean = url_guard.redact(raw, { fake_tok })
            test.is_true(clean:find(fake_tok, 1, true) == nil)
            test.is_true(clean:find("rawkey999", 1, true) == nil)
            test.is_true(clean:find("[REDACTED]", 1, true) ~= nil)
        end)

        test.it("strictly validates endpoint_api overrides (loopback HTTP or HTTPS only, no metadata/userinfo/traversal)", function()
            local saved = url_guard._endpoints
            local function with_override(base: string, fn: () -> ())
                url_guard._endpoints = { get = function() return base end }
                local ok, err = pcall(fn)
                url_guard._endpoints = saved
                if not ok then error(err) end
            end

            -- Valid loopback HTTP mock stub
            with_override("http://127.0.0.1:9998/provider-origins/cloudflare/client/v4/", function()
                test.eq(url_guard.api_base(), "http://127.0.0.1:9998/provider-origins/cloudflare/client/v4")
                local u, u_err = url_guard.build_url("/zones")
                test.is_nil(u_err)
                test.eq(u, "http://127.0.0.1:9998/provider-origins/cloudflare/client/v4/zones")

                local bad, b_err = url_guard.validate_url("http://127.0.0.1:9998/provider-origins/cloudflare/client/v4/../secret")
                test.is_nil(bad)
                test.not_nil(b_err)

                local foreign, f_err = url_guard.validate_url("http://evil.example/client/v4/zones")
                test.is_nil(foreign)
                test.not_nil(f_err)
            end)

            -- Valid non-loopback HTTPS override
            with_override("https://mock.cloudflare.test/client/v4", function()
                local u, u_err = url_guard.build_url("/zones")
                test.is_nil(u_err)
                test.eq(u, "https://mock.cloudflare.test/client/v4/zones")
            end)

            -- Disallowed overrides MUST be rejected even when target matches configured prefix
            local bad_overrides = {
                "http://evil.example/client/v4",
                "https://100.100.100.200/latest/meta-data",
                "https://[::ffff:100.100.100.200]/latest/meta-data",
                "https://169.254.169.254/latest/meta-data",
                "https://metadata.google.internal/computeMetadata/v1",
                "https://[fd00:ec2::254]/latest",
                "https://user:pass@mock.cloudflare.test/client/v4",
                "ftp://127.0.0.1:9998/client/v4",
                "http://127.0.0.1:9998/client/v4#frag",
                "http://127.0.0.1:9998/client/v4/../admin",
            }
            for _, ov in ipairs(bad_overrides) do
                with_override(ov, function()
                    local u, u_err = url_guard.build_url("/zones")
                    test.is_nil(u, "must reject unsafe endpoint_api override: " .. ov)
                    test.not_nil(u_err, "must return error for unsafe override: " .. ov)
                    test.eq(u_err:kind(), errors.INVALID)
                end)
            end
        end)
    end)
end

return { run = test.run_cases(define_tests) }
