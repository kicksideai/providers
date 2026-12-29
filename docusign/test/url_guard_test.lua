-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive URL guard, SSRF, regional base_uri, RFC 3986 authority split,
-- IPv4/IPv6/metadata blocking, strict opt_string, email, timeout_seconds,
-- allowed_recipient_domains, and secret/Bearer/JWT redaction tests.

local test = require("test")
local url_guard = require("url_guard")

local function define_tests()
    test.describe("docusign url_guard & input validation", function()
        test.it("validates regional DocuSign base_uri and rejects non-443, paths, userinfo, and foreign hosts", function()
            local ok1, err1 = url_guard.validate_base_uri("https://na1.docusign.net")
            test.is_nil(err1)
            test.eq(ok1, "https://na1.docusign.net")

            local ok2, err2 = url_guard.validate_base_uri("https://EU.DOCUSIGN.NET:443")
            test.is_nil(err2)
            test.eq(ok2, "https://eu.docusign.net")

            local ok3, err3 = url_guard.validate_base_uri("https://demo.docusign.net")
            test.is_nil(err3)
            test.eq(ok3, "https://demo.docusign.net")

            local bad_uris = {
                "http://na1.docusign.net",
                "https://na1.docusign.net:8443",
                "https://na1.docusign.net/restapi",
                "https://na1.docusign.net?foo=bar",
                "https://na1.docusign.net#frag",
                "https://user:pass@na1.docusign.net",
                "https://na1.docusign.net@evil.com",
                "https://na1.docusign.net.evil.com",
                "https://-bad.docusign.net",
                "https://bad-.docusign.net",
                "https://sub.na1.docusign.net",
                "https://docusign.net",
                "https://account.docusign.com",
                "https://169.254.169.254",
                "https://127.0.0.1",
                "https://[::1]",
                "https://[fd00:ec2::254]",
            }
            for _, u in ipairs(bad_uris) do
                local v, e = url_guard.validate_base_uri(u)
                test.is_nil(v, "expected reject for base_uri: " .. u)
                test.not_nil(e)
            end
        end)

        test.it("blocks non-canonical IPv4, RFC 4291 / 6to4 / Teredo / SIIT / NAT64 IPv6, and cloud metadata hosts", function()
            local blocked = {
                "127.0.0.1",
                "2130706433",
                "0177.0.0.1",
                "0x7f000001",
                "0x7f.0.0.1",
                "127.1",
                "169.254.169.254",
                "100.100.100.200",
                "metadata.google.internal",
                "metadata.azure.internal",
                "metadata.goog",
                "instance-data",
                "localhost",
                "foo.localhost",
                "svc.internal",
                "[::1]",
                "[::ffff:127.0.0.1]",
                "[::ffff:0:169.254.169.254]",
                "[2002:7f00:0001::1]",
                "[2001:0:4136:e378:8000:63bf:3fff:fdd2]",
                "[64:ff9b::169.254.169.254]",
                "[64:ff9b:1::127.0.0.1]",
                "[fe80::1]",
                "[fd00:ec2::254]",
            }
            for _, host in ipairs(blocked) do
                test.is_true(url_guard.is_blocked_host(host), "host must be blocked: " .. host)
                local url = "https://" .. host .. "/restapi/v2.1/accounts/acc-1/envelopes"
                local v, e = url_guard.validate_url(url)
                test.is_nil(v, "URL must be rejected: " .. url)
                test.not_nil(e)
            end
        end)

        test.it("validates RFC 3986 authority split, userinfo URLs, account URLs, and response.url origin+path parity", function()
            local ui_prod, e1 = url_guard.validate_url("https://account.docusign.com/oauth/userinfo")
            test.is_nil(e1)
            test.eq(ui_prod, "https://account.docusign.com/oauth/userinfo")

            local ui_demo, e2 = url_guard.validate_url("https://account-d.docusign.com:443/oauth/userinfo")
            test.is_nil(e2)
            test.eq(ui_demo, "https://account-d.docusign.com/oauth/userinfo")

            local bad_ui, e3 = url_guard.validate_url("https://account.docusign.com/oauth/token")
            test.is_nil(bad_ui)
            test.not_nil(e3)

            local acct_url, e4 = url_guard.build_account_url("https://na2.docusign.net", "acc-123", "/envelopes", "count=10")
            test.is_nil(e4)
            test.eq(acct_url, "https://na2.docusign.net/restapi/v2.1/accounts/acc-123/envelopes?count=10")

            local trav, e5 = url_guard.build_account_url("https://na2.docusign.net", "acc-123", "/../other", nil)
            test.is_nil(trav)
            test.not_nil(e5)

            local enc_trav, e6 = url_guard.validate_url("https://na2.docusign.net/restapi/v2.1/accounts/acc-1/%2e%2e/secret")
            test.is_nil(enc_trav)
            test.not_nil(e6)

            -- response.url parity: same origin + exact path matches; missing/empty/whitespace, different origin, or path fails
            test.is_true(url_guard.response_url_matches(
                "https://na2.docusign.net/restapi/v2.1/accounts/acc-1/envelopes?count=10",
                "https://na2.docusign.net:443/restapi/v2.1/accounts/acc-1/envelopes?count=10"
            ))
            test.is_false(url_guard.response_url_matches(
                "https://na2.docusign.net/restapi/v2.1/accounts/acc-1/envelopes",
                nil
            ))
            test.is_false(url_guard.response_url_matches(
                "https://na2.docusign.net/restapi/v2.1/accounts/acc-1/envelopes",
                ""
            ))
            test.is_false(url_guard.response_url_matches(
                "https://na2.docusign.net/restapi/v2.1/accounts/acc-1/envelopes",
                "   "
            ))
            test.is_false(url_guard.response_url_matches(
                "https://na2.docusign.net/restapi/v2.1/accounts/acc-1/envelopes",
                "https://evil.example.com/restapi/v2.1/accounts/acc-1/envelopes"
            ))
            test.is_false(url_guard.response_url_matches(
                "https://na2.docusign.net/restapi/v2.1/accounts/acc-1/envelopes",
                "https://na2.docusign.net/restapi/v2.1/accounts/acc-other/envelopes"
            ))
        end)

        test.it("enforces strict opt_string, validate_email, validate_timeout_seconds, and parse_allowed_recipient_domains", function()
            -- opt_string: nil -> nil; non-string or whitespace -> INVALID
            local v_nil, e_nil = url_guard.opt_string(nil, "search_text")
            test.is_nil(v_nil)
            test.is_nil(e_nil)

            local v_num, e_num = url_guard.opt_string(12345, "search_text")
            test.is_nil(v_num)
            test.is_true(errors.is(e_num, errors.INVALID))

            local v_ws, e_ws = url_guard.opt_string("   \t  ", "search_text")
            test.is_nil(v_ws)
            test.is_true(errors.is(e_ws, errors.INVALID))

            local v_ok, e_ok = url_guard.opt_string("  NDA Template  ", "search_text")
            test.is_nil(e_ok)
            test.eq(v_ok, "NDA Template")

            -- validate_email: strict header-injection & delimiter refusal
            local em, dom, em_err = url_guard.validate_email("Alice.Smith@ACME.COM", "email")
            test.is_nil(em_err)
            test.eq(em, "Alice.Smith@acme.com")
            test.eq(dom, "acme.com")

            for _, bad_email in ipairs({
                "alice@acme.com\r\nBcc: evil@attacker.io",
                "alice@acme.com\nbcc@evil.io",
                "alice@acme.com,bob@evil.io",
                "alice@acme.com;bob@evil.io",
                "Alice <alice@acme.com>",
                "alice @acme.com",
                "alice@localhost",
                "not-an-email",
                "",
            }) do
                local res_e, _, err_e = url_guard.validate_email(bad_email, "email")
                test.is_nil(res_e, "expected email rejection: " .. bad_email)
                test.is_true(errors.is(err_e, errors.INVALID))
            end

            -- validate_timeout_seconds: fail closed, NO silent clamping
            local t_def, te_def = url_guard.validate_timeout_seconds(nil)
            test.is_nil(te_def)
            test.eq(t_def, 15)

            local t_ok, te_ok = url_guard.validate_timeout_seconds("30")
            test.is_nil(te_ok)
            test.eq(t_ok, 30)

            for _, bad_to in ipairs({ 4, 121, 0, -5, 15.5, "4", "121", "15s", "abc", true }) do
                local tv, te = url_guard.validate_timeout_seconds(bad_to)
                test.is_nil(tv, "timeout_seconds must fail closed for: " .. tostring(bad_to))
                test.is_true(errors.is(te, errors.INVALID))
            end

            -- parse_allowed_recipient_domains
            local doms, d_err = url_guard.parse_allowed_recipient_domains("Acme.com, partners.acme.com")
            test.is_nil(d_err)
            test.is_true(doms["acme.com"])
            test.is_true(doms["partners.acme.com"])

            local bad_doms, bd_err = url_guard.parse_allowed_recipient_domains("acme.com, , bad")
            test.is_nil(bad_doms)
            test.is_true(errors.is(bd_err, errors.INVALID))
        end)

        test.it("redacts secrets, Bearer tokens, JWTs, and Connect signatures without corrupting English prose", function()
            local prose = "The envelope was sent to the signer and completed successfully without errors."
            test.eq(url_guard.redact(prose, { "ds_secret_value_1234" }), prose)

            local jwt = table.concat({ "eyJ" .. "hbGciOiJSUzI1NiJ9", "eyJ" .. "zdWIiOiJ1c2VyLTEifQ", "sigPayload999" }, ".")
            local dirty = "Auth failed: Bearer tok_live_987654321 and jwt " .. jwt
                .. " with key mySecretHmacKey99 and X-DocuSign-Signature-1: AbCdEf1234=="
            local clean = url_guard.redact(dirty, { "mySecretHmacKey99" })
            test.is_true(clean:find("tok_live_987654321", 1, true) == nil)
            test.is_true(clean:find(jwt, 1, true) == nil)
            test.is_true(clean:find("mySecretHmacKey99", 1, true) == nil)
            test.is_true(clean:find("AbCdEf1234==", 1, true) == nil)
            test.is_true(clean:find("Bearer [REDACTED]", 1, true) ~= nil)
            test.is_true(clean:find("[REDACTED_JWT]", 1, true) ~= nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
