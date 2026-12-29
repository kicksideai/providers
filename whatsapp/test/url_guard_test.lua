-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive SSRF, IPv4/IPv6, override, E.164, prefix allowlist, media URL,
-- api_version, and redaction unit tests for kickside.whatsapp.client:url_guard.

local test = require("test")
local url_guard = require("url_guard")

local function define_tests()
    test.describe("whatsapp url_guard", function()
        test.it("pins official origin strictly to https://graph.facebook.com(:443)?/v<major>.<minor>/", function()
            local saved_ep = url_guard._endpoints
            url_guard._endpoints = nil

            local ok1, e1 = url_guard.validate_url("https://graph.facebook.com/v22.0/106540352242922/messages")
            test.is_nil(e1)
            test.eq(ok1, "https://graph.facebook.com/v22.0/106540352242922/messages")

            local ok2, e2 = url_guard.validate_url("https://graph.facebook.com:443/v21.0/102290129340398/message_templates?limit=50")
            test.is_nil(e2)
            test.eq(ok2, "https://graph.facebook.com/v21.0/102290129340398/message_templates?limit=50")

            local bad_urls = {
                "http://graph.facebook.com/v22.0/123",
                "https://graph.facebook.com:8443/v22.0/123",
                "https://graph.facebook.com./v22.0/123",
                "https://graph.facebook.com.evil.com/v22.0/123",
                "https://evil.example.com/v22.0/123",
                "https://user:pass@graph.facebook.com/v22.0/123",
                "https://graph.facebook.com/v22.0/123#frag",
                "https://graph.facebook.com/v22.0/../v19.0/123",
                "https://graph.facebook.com/v22.0/%2e%2e/123",
                "https://graph.facebook.com/v22.0/%2f/123",
                "https://graph.facebook.com/v22.0/foo//bar",
                "https://graph.facebook.com/v22/123",
                "https://graph.facebook.com/me",
                "https://169.254.169.254/v22.0/latest/meta-data",
                "https://100.100.100.200/v22.0/latest/meta-data",
                "https://[::ffff:169.254.169.254]/v22.0/latest",
                "https://[fd00:ec2::254]/v22.0/latest",
            }
            for _, u in ipairs(bad_urls) do
                local out, err = url_guard.validate_url(u)
                test.is_nil(out, "expected reject for " .. u)
                test.not_nil(err, "expected error for " .. u)
            end

            url_guard._endpoints = saved_ep
        end)

        test.it("strictly validates endpoint_api override (HTTPS, non-private, non-metadata, no octal/hex/shorthand/IPv6 bypass, no PERMISSION_DENIED fallback)", function()
            local saved_ep = url_guard._endpoints

            -- Valid public HTTPS override (default 443 and explicit :443)
            url_guard._endpoints = {
                get = function() return "https://wa-proxy.example.com", nil end,
            }
            local ov, ov_err = url_guard.resolve_origin()
            test.is_nil(ov_err)
            test.eq(ov, "https://wa-proxy.example.com")
            local built, b_err = url_guard.build_api_url(ov :: string, "/v22.0/12345/messages")
            test.is_nil(b_err)
            test.eq(built, "https://wa-proxy.example.com/v22.0/12345/messages")

            url_guard._endpoints = {
                get = function() return "https://wa-proxy.example.com:443", nil end,
            }
            local ov443, ov443_err = url_guard.resolve_origin()
            test.is_nil(ov443_err)
            -- Explicit :443 normalized so override matches normalized reply.url without :443
            test.eq(ov443, "https://wa-proxy.example.com")
            local match_no_port, mnp_err = url_guard.validate_url("https://wa-proxy.example.com/v22.0/12345/messages")
            test.is_nil(mnp_err)
            test.eq(match_no_port, "https://wa-proxy.example.com/v22.0/12345/messages")
            local match_with_port, mwp_err = url_guard.validate_url("https://wa-proxy.example.com:443/v22.0/12345/messages")
            test.is_nil(mwp_err)
            test.eq(match_with_port, "https://wa-proxy.example.com/v22.0/12345/messages")

            -- Blocked overrides
            local bad_overrides = {
                "http://wa-proxy.example.com",             -- plain HTTP rejected
                "https://wa-proxy.example.com:8443",       -- non-443 port rejected
                "https://wa-proxy.example.com.",           -- trailing dot
                "https://user@wa-proxy.example.com",       -- userinfo
                "https://wa-proxy.example.com#frag",       -- fragment
                "https://wa-proxy.example.com/path",       -- path in origin
                "https://localhost",                       -- loopback name
                "https://api.internal",                    -- .internal
                "https://redis",                           -- single-label internal host
                "https://127.0.0.1",                       -- IPv4 loopback
                "https://10.0.0.5",                        -- RFC1918
                "https://172.16.0.1",                      -- RFC1918
                "https://192.168.1.1",                     -- RFC1918
                "https://169.254.169.254",                 -- AWS IMDS
                "https://100.100.100.200",                 -- Alibaba IMDS
                "https://100.64.0.1",                      -- CGNAT
                "https://0177.0.0.1",                      -- octal IPv4
                "https://127.1",                           -- shorthand IPv4
                "https://2130706433",                      -- decimal integer IPv4
                "https://0x7f000001",                      -- hex IPv4
                "https://[::1]",                           -- IPv6 loopback
                "https://[::ffff:127.0.0.1]",              -- IPv4-mapped loopback
                "https://[::ffff:169.254.169.254]",        -- IPv4-mapped IMDS
                "https://[::ffff:a9fe:a9fe]",              -- IPv4-mapped hex IMDS
                "https://[64:ff9b::169.254.169.254]",      -- NAT64 IMDS
                "https://[::ffff:0:169.254.169.254]",      -- RFC 2765 IPv4-translated IMDS
                "https://[::ffff:0:10.0.0.1]",             -- RFC 2765 IPv4-translated RFC1918
                "https://[2002:a9fe:a9fe::1]",             -- 6to4 IMDS (169.254.169.254)
                "https://[2002:7f00:0001::1]",             -- 6to4 loopback (127.0.0.1)
                "https://[2001:0000:4136:e378:8000:63bf:5601:5601]", -- Teredo XOR-obfuscated IMDS (0xffff-0x5601=0xa9fe)
                "https://[2001:0000:a9fe:a9fe::1]",        -- Teredo server IMDS
                "https://[fe80::1]",                       -- link-local IPv6
                "https://[fd00:ec2::254]",                 -- AWS IPv6 IMDS
                "https://[fc00::1]",                       -- ULA IPv6
                "https://metadata.google.internal",        -- GCP metadata
                "https://[bad::ipv6::syntax]",             -- malformed IPv6
            }
            for _, bad in ipairs(bad_overrides) do
                url_guard._endpoints = {
                    get = function() return bad, nil end,
                }
                local res, err = url_guard.resolve_origin()
                test.is_nil(res, "expected override reject for " .. bad)
                test.not_nil(err, "expected override error for " .. bad)
            end

            -- PERMISSION_DENIED on endpoints.get MUST NOT silently fall back to public Graph API
            url_guard._endpoints = {
                get = function()
                    return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "denied" })
                end,
            }
            local pd_res, pd_err = url_guard.resolve_origin()
            test.is_nil(pd_res)
            test.not_nil(pd_err)
            test.is_true(errors.is(pd_err, errors.PERMISSION_DENIED))

            -- NOT_FOUND on endpoints.get safely falls back to DEFAULT_ORIGIN
            url_guard._endpoints = {
                get = function()
                    return nil, errors.new({ kind = errors.NOT_FOUND, message = "missing" })
                end,
            }
            local nf_res, nf_err = url_guard.resolve_origin()
            test.is_nil(nf_err)
            test.eq(nf_res, url_guard.DEFAULT_ORIGIN)

            url_guard._endpoints = saved_ep
        end)

        test.it("validates public media links and rejects SSRF targets", function()
            local ok_u, ok_e = url_guard.validate_public_media_url("https://cdn.example.com/assets/invoice.pdf")
            test.is_nil(ok_e)
            test.eq(ok_u, "https://cdn.example.com/assets/invoice.pdf")

            local bad_media = {
                "http://cdn.example.com/a.jpg",
                "https://cdn.example.com:8443/a.jpg",
                "https://cdn.example.com./a.jpg",
                "https://user:pw@cdn.example.com/a.jpg",
                "https://cdn.example.com/a.jpg#x",
                "https://cdn.example.com/../secret.pdf",
                "https://169.254.169.254/latest/meta-data",
                "https://10.0.0.1/internal.png",
                "https://0177.0.0.1/img.png",
                "https://[::ffff:10.0.0.1]/img.png",
                "https://localhost/img.png",
                -- Query-before-slash SSRF bypass payloads (must split authority on [/?#])
                "https://127.0.0.1?a=1",
                "https://10.0.0.1?a=1",
                "https://192.168.1.1?a=1",
                "https://100.100.100.200?a=1",
                "https://metadata.google.internal?computeMetadata/v1/",
                "https://metadata.azure.internal?a=1",
                "https://0177.0.0.1?a=1",
                "https://127.0.0.1.?a=1",
                "https://api.internal?a=1",
                "https://localhost?x=a.b",
                "https://redis?x=a.b",
                "https://2130706433?x=a.b",
            }
            for _, u in ipairs(bad_media) do
                local out, err = url_guard.validate_public_media_url(u)
                test.is_nil(out, "expected media reject for " .. u)
                test.not_nil(err, "expected media error for " .. u)
            end
        end)

        test.it("validates E.164 phone numbers, recipient prefix allowlists, api_version, numeric IDs, and redaction", function()
            local e1, e1_err = url_guard.validate_e164("+14155550199")
            test.is_nil(e1_err)
            test.eq(e1, "14155550199")

            local e2, e2_err = url_guard.validate_e164("447700900123")
            test.is_nil(e2_err)
            test.eq(e2, "447700900123")

            for _, bad in ipairs({ "", "01234567", "12345", "+1-415-555-0199", "14155550199123456", "abc1234567" }) do
                local out, err = url_guard.validate_e164(bad)
                test.is_nil(out, "expected E.164 reject for " .. bad)
                test.not_nil(err)
            end

            local prefixes, p_err = url_guard.parse_recipient_prefixes("+1415, 447700900")
            test.is_nil(p_err)
            test.eq(#prefixes, 2)
            test.is_true(url_guard.recipient_is_allowed("14155550199", prefixes))
            test.is_true(url_guard.recipient_is_allowed("447700900123", prefixes))
            test.is_false(url_guard.recipient_is_allowed("12125550199", prefixes))

            local _, bad_pref_err = url_guard.parse_recipient_prefixes("1415, bad!")
            test.not_nil(bad_pref_err)

            local v_def, vd_err = url_guard.validate_api_version(nil)
            test.is_nil(vd_err)
            test.eq(v_def, "v22.0")
            local v_ok, vo_err = url_guard.validate_api_version("v21.0")
            test.is_nil(vo_err)
            test.eq(v_ok, "v21.0")
            for _, bv in ipairs({ "22.0", "v22", "v22.0/extra", "../v22.0", "v22.0.1" }) do
                local out, err = url_guard.validate_api_version(bv)
                test.is_nil(out, "expected version reject for " .. bv)
                test.not_nil(err)
            end

            local redacted = url_guard.redact(
                "Authorization: Bearer EAAGm0PX4ZCpsBA12345 access_token=tok_secret_xyz app_secret=app_sec_999",
                { "tok_secret_xyz", "app_sec_999" }
            )
            test.is_true(redacted:find("EAAGm0PX4ZCpsBA12345", 1, true) == nil)
            test.is_true(redacted:find("tok_secret_xyz", 1, true) == nil)
            test.is_true(redacted:find("app_sec_999", 1, true) == nil)

            local msg5, det5 = url_guard.redact_5xx_error(502)
            test.is_true(msg5:find("502", 1, true) ~= nil)
            test.eq(det5, "[REDACTED 5xx response body]")
        end)
    end)
end

return { run = test.run_cases(define_tests) }
