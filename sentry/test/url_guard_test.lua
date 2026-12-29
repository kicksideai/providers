-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict HTTPS:443 sentry.io / *.sentry.io origin allowlist, cloud metadata
-- host/IP blocking (including 100.100.100.200 and ::ffff:100.100.100.200),
-- slug/ID/release validation, token redaction, and 5xx body redaction tests.

local test = require("test")
local url_guard = require("url_guard")

local function define_tests()
    test.describe("sentry url_guard", function()
        test.it("allows HTTPS:443 on sentry.io and *.sentry.io regional origins", function()
            local ok_urls = {
                { "https://sentry.io/api/0/organizations/acme/", "https://sentry.io/api/0/organizations/acme/" },
                { "https://us.sentry.io/api/0/organizations/acme/issues/", "https://us.sentry.io/api/0/organizations/acme/issues/" },
                { "https://de.sentry.io:443/api/0/organizations/acme/releases/", "https://de.sentry.io/api/0/organizations/acme/releases/" },
                { "https://acme-corp.sentry.io/api/0/organizations/acme/", "https://acme-corp.sentry.io/api/0/organizations/acme/" },
            }
            for _, pair in ipairs(ok_urls) do
                local out, err = url_guard.validate_url(pair[1])
                test.is_nil(err, pair[1])
                test.eq(out, pair[2])
            end

            local r1, e1 = url_guard.validate_region_url("https://de.sentry.io/")
            test.is_nil(e1)
            test.eq(r1, "https://de.sentry.io")

            local r_def, e_def = url_guard.validate_region_url("")
            test.is_nil(e_def)
            test.eq(r_def, "https://sentry.io")

            local built, b_err = url_guard.build_api_url("https://us.sentry.io", "/api/0/organizations/acme/issues/", "query=is%3Aunresolved")
            test.is_nil(b_err)
            test.eq(built, "https://us.sentry.io/api/0/organizations/acme/issues/?query=is%3Aunresolved")
        end)

        test.it("rejects plain HTTP, wrong ports, lookalike/foreign hosts, metadata IPs (incl. 100.100.100.200), userinfo, fragments, and traversal", function()
            local bad_urls = {
                "http://sentry.io/api/0/organizations/acme/",
                "https://sentry.io:8443/api/0/organizations/acme/",
                "https://evil-sentry.io/api/0/organizations/acme/",
                "https://sentry.io.evil.com/api/0/organizations/acme/",
                "https://.sentry.io/api/0/organizations/acme/",
                "https://-bad.sentry.io/api/0/organizations/acme/",
                "https://a..b.sentry.io/api/0/organizations/acme/",
                "https://169.254.169.254/latest/meta-data",
                "https://100.100.100.200/latest/meta-data",
                "http://100.100.100.200/latest/meta-data",
                "https://[::ffff:100.100.100.200]/latest/meta-data",
                "https://[::ffff:6464:64c8]/latest/meta-data",
                "https://[fd00:ec2::254]/latest/meta-data",
                "https://metadata.google.internal/computeMetadata/v1/",
                "https://127.0.0.1/api/0/organizations/acme/",
                "https://user:pass@sentry.io/api/0/organizations/acme/",
                "https://sentry.io/api/0/organizations/acme/../secret",
                "https://sentry.io/api/0/organizations/acme/%2e%2e/secret",
                "https://sentry.io/api/0/organizations/acme/#frag",
                "https://sentry.io\\api\\0\\organizations",
                "",
            }
            for _, bad in ipairs(bad_urls) do
                local out, err = url_guard.validate_url(bad)
                test.is_nil(out, "must reject: " .. bad)
                test.not_nil(err, "must return error for: " .. bad)
                test.eq(err:kind(), errors.INVALID)
            end

            local bad_region, br_err = url_guard.validate_region_url("https://sentry.io/extra")
            test.is_nil(bad_region)
            test.not_nil(br_err)
        end)

        test.it("validates slugs, IDs, release versions, and external HTTPS URLs strictly", function()
            local s, s_err = url_guard.validate_slug("backend-api_v2", "project")
            test.is_nil(s_err)
            test.eq(s, "backend-api_v2")

            for _, bad in ipairs({ "", "../evil", "proj/sub", "proj?a=1", "proj with space" }) do
                local out, err = url_guard.validate_slug(bad, "project")
                test.is_nil(out, bad)
                test.not_nil(err)
            end

            local id, id_err = url_guard.validate_id("1234567890", "issue_id")
            test.is_nil(id_err)
            test.eq(id, "1234567890")

            for _, bad in ipairs({ "", "../1", "12/34", "12#34", string.rep("9", 65) }) do
                local out, err = url_guard.validate_id(bad, "issue_id")
                test.is_nil(out, bad)
                test.not_nil(err)
            end

            local ver, v_err = url_guard.validate_release_version("backend@2026.12.29+sha1234")
            test.is_nil(v_err)
            test.eq(ver, "backend@2026.12.29+sha1234")

            local scoped_ver, sv_err = url_guard.validate_release_version("org/service@1.2.3")
            test.is_nil(sv_err)
            test.eq(scoped_ver, "org/service@1.2.3")

            -- Encoded slash allowed ONLY when allow_encoded_slash = true (deploy release versions)
            local enc = url_guard.encode_component(scoped_ver)
            local dep_url, dep_err = url_guard.build_api_url(
                "https://sentry.io",
                "/api/0/organizations/acme/releases/" .. enc .. "/deploys/",
                nil,
                { allow_encoded_slash = true }
            )
            test.is_nil(dep_err)
            test.eq(dep_url, "https://sentry.io/api/0/organizations/acme/releases/org%2Fservice%401.2.3/deploys/")

            -- Without allow_encoded_slash, %2F is still rejected
            local no_slash, ns_err = url_guard.build_api_url(
                "https://sentry.io",
                "/api/0/organizations/acme/releases/" .. enc .. "/deploys/"
            )
            test.is_nil(no_slash)
            test.not_nil(ns_err)

            for _, bad_v in ipairs({ "v1/../secret", "org/../service@1.2.3", "/leading@1.0", "trailing/@1.0/", "a//b@1.0" }) do
                local bv, bv_err = url_guard.validate_release_version(bad_v)
                test.is_nil(bv, bad_v)
                test.not_nil(bv_err, bad_v)
            end

            local ext, ext_err = url_guard.validate_external_https_url("https://ci.example.com/deploys/42", "deploy url")
            test.is_nil(ext_err)
            test.eq(ext, "https://ci.example.com/deploys/42")

            -- Public DNS hostnames starting with fc/fd and valid ports/global IPv6 must NOT be falsely rejected
            for _, good in ipairs({
                "https://fd-ci.example.com/deploy/1",
                "https://fc.example.com/build/42",
                "https://fe80-cdn.example.com/release",
                "https://ci.example.com:8443/deploy/9",
                "https://[2606:4700:4700::1111]/deploy",
            }) do
                local ok_ext, ok_err = url_guard.validate_external_https_url(good, "deploy url")
                test.is_nil(ok_err, good)
                test.eq(ok_ext, good)
            end

            for _, bad in ipairs({
                "http://ci.example.com/deploys/42",
                "https://ci.example.com:99999/deploy",
                "https://ci.example.com:0/deploy",
                "https://ci.example.com:abc/deploy",
                "https://ci.example.com:/deploy",
                "https://100.100.100.200/latest/meta-data",
                "https://169.254.169.254/latest/meta-data",
                "https://127.0.0.1/deploy",
                "https://localhost/deploy",
                "https://localhost./deploy",
                "https://localhost?x=1",
                "https://metadata.google.internal?x=1",
                "https://metadata.google.internal./x",
                "https://metadata.azure.internal#x",
                "https://metadata.azure.internal./x",
                "https://[::1]?x=1",
                "https://172.16.0.1?x=1",
                "https://10.0.0.1/deploy",
                "https://192.168.1.5/deploy",
                "https://172.16.0.1/deploy",
                "https://[::1]/deploy",
                "https://[::]/deploy",
                "https://[fc::1]/deploy",
                "https://[fd::1]/deploy",
                "https://[fc1::1]/deploy",
                "https://[fc00::1]/deploy",
                "https://[fd12::1]/deploy",
                "https://[fe80::1]/deploy",
                "https://[fe90::1]/deploy",
                "https://[febf::1]/deploy",
                "https://[ff02::1]/deploy",
                "https://[0000:0000:0000:0000:0000:0000:0000:0001]/deploy",
                "https://[0000:0000:0000:0000:0000:ffff:7f00:0001]/deploy",
                "https://[0::ffff:7f00:1]/deploy",
                "https://[64:ff9b:0:0:0:0:7f00:0001]/deploy",
                "https://[::ffff:127.0.0.1]/deploy",
                "https://[::ffff:10.0.0.1]/deploy",
                "https://[::ffff:192.168.1.1]/deploy",
                "https://[::ffff:7f00:1]/deploy",
                "https://[::ffff:a00:1]/deploy",
                "https://[::ffff:c0a8:101]/deploy",
                "https://[::a9fe:a9fe]/deploy",
                "https://[::6464:64c8]/deploy",
                "https://[64:ff9b::a9fe:a9fe]/deploy",
                "https://[64:ff9b::6464:64c8]/deploy",
                "https://[0:0:0:0:0:ffff:6464:64c8]/deploy",
                "https://[bad::ipv6::addr]/deploy",
                "https://2130706433/deploy",
                "https://0x7f000001/deploy",
                "https://0xa9fea9fe/deploy",
                "https://2852039166/deploy",
                "https://0251.0376.0251.0376/deploy",
                "https://1684301000/deploy",
                "https://0x646464c8/deploy",
                "https://127.1/deploy",
                "https://0177.0.0.1/deploy",
            }) do
                local bad_ext, be_err = url_guard.validate_external_https_url(bad, "deploy url")
                test.is_nil(bad_ext, bad)
                test.not_nil(be_err, bad)
            end
        end)

        test.it("redacts Sentry tokens, explicit secrets, Bearer headers, and 5xx upstream bodies", function()
            local fake_tok = "sntrys_" .. "test0000FAKE1234567890abcdef"
            local fake_user_tok = "sntryu_" .. "user9999FAKEabcdef123456"
            local webhook_sec = "whsec_superSecretClientValue9876"
            local raw = "upstream error BEARER " .. fake_tok .. " alt=" .. fake_user_tok .. " sec=" .. webhook_sec .. " BeArEr mytoken123"
            local clean = url_guard.redact(raw, { fake_tok, webhook_sec })
            test.is_true(clean:find(fake_tok, 1, true) == nil)
            test.is_true(clean:find(fake_user_tok, 1, true) == nil)
            test.is_true(clean:find(webhook_sec, 1, true) == nil)
            test.is_true(clean:find("mytoken123", 1, true) == nil)
            test.is_true(clean:find("[REDACTED]", 1, true) ~= nil)

            local msg, details = url_guard.redact_5xx_error(502)
            test.is_true(msg:find("502", 1, true) ~= nil)
            test.is_true(details:find("REDACTED", 1, true) ~= nil)
        end)

        test.it("honors explicit endpoint_api override while still blocking traversal, userinfo, and metadata hosts", function()
            local saved = url_guard._endpoints
            url_guard._endpoints = {
                get = function() return "http://127.0.0.1:9998/mock-sentry/" end,
            }
            local ok, err = pcall(function()
                local origin, o_err = url_guard.resolve_origin("https://de.sentry.io")
                test.is_nil(o_err)
                test.eq(origin, "http://127.0.0.1:9998/mock-sentry")
                local u, u_err = url_guard.build_api_url(origin, "/api/0/organizations/acme/issues/")
                test.is_nil(u_err)
                test.eq(u, "http://127.0.0.1:9998/mock-sentry/api/0/organizations/acme/issues/")
                local bad, b_err = url_guard.validate_url("http://127.0.0.1:9998/mock-sentry/api/0/../secret")
                test.is_nil(bad)
                test.not_nil(b_err)
                local foreign, f_err = url_guard.validate_url("http://evil.example/api/0/organizations/acme/")
                test.is_nil(foreign)
                test.not_nil(f_err)
            end)
            url_guard._endpoints = saved
            if not ok then error(err) end

            -- Even if endpoint_api override points to a metadata IP (canonical or obfuscated), userinfo, or fragment, resolve_origin refuses it.
            for _, bad_ov in ipairs({
                "http://100.100.100.200",
                "http://0xa9fea9fe",
                "http://2852039166",
                "http://0251.0376.0251.0376",
                "http://1684301000",
                "http://0x646464c8",
                "http://[64:ff9b::6464:64c8]",
                "http://[0000:0000:0000:0000:0000:ffff:a9fe:a9fe]",
                "http://[fe90::1]",
                "http://user:pass@127.0.0.1:9998/mock",
                "http://127.0.0.1:9998/mock#frag",
            }) do
                url_guard._endpoints = {
                    get = function() return bad_ov end,
                }
                local ok2, err2 = pcall(function()
                    local ro, ro_err = url_guard.resolve_origin("https://sentry.io")
                    test.is_nil(ro, bad_ov)
                    test.not_nil(ro_err, bad_ov)
                end)
                url_guard._endpoints = saved
                if not ok2 then error(err2) end
            end
        end)
    end)
end

return { run = test.run_cases(define_tests) }
