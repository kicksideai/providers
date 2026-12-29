-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Unit tests for kickside.twilio.client:url_guard covering E.164 numbers,
-- E.164 recipient prefix allowlists, Twilio SIDs, strict HTTPS:443 origin/path
-- pinning, endpoint overrides, SSRF/octal/shorthand/hex IPv4, RFC 4291 IPv6,
-- trailing dots, userinfo/fragments/traversal, next_page_uri pinning,
-- public HTTPS status_callback validation, and secret/Basic/OTP/5xx redaction.

local test = require("test")
local url_guard = require("url_guard")

local TEST_ACCT = "AC" .. string.rep("a1b2", 8)
local OTHER_ACCT = "AC" .. string.rep("f0e1", 8)
local TEST_SK = "SK" .. string.rep("12cd", 8)
local TEST_SM = "SM" .. string.rep("34ef", 8)
local TEST_MM = "MM" .. string.rep("56ab", 8)
local TEST_CA = "CA" .. string.rep("7890", 8)
local TEST_MG = "MG" .. string.rep("abcd", 8)
local TEST_VA = "VA" .. string.rep("ef01", 8)
local TEST_PN = "PN" .. string.rep("2345", 8)

local function define_tests()
    test.describe("twilio url_guard", function()
        test.it("validates strict E.164 phone numbers and E.164 recipient prefix allowlists", function()
            local ok_num, err = url_guard.validate_e164("+14155552671", "to")
            test.is_nil(err)
            test.eq(ok_num, "+14155552671")

            local ok_uk, err2 = url_guard.validate_e164("+442071838750", "to")
            test.is_nil(err2)
            test.eq(ok_uk, "+442071838750")

            -- Valid 7-digit minimum E.164 (e.g. Solomon Islands +6771234) and 15-digit maximum E.164
            local ok_7, err7 = url_guard.validate_e164("+6771234", "to")
            test.is_nil(err7)
            test.eq(ok_7, "+6771234")

            local ok_15, err15 = url_guard.validate_e164("+123456789012345", "to")
            test.is_nil(err15)
            test.eq(ok_15, "+123456789012345")

            for _, bad in ipairs({
                "",
                "14155552671",      -- missing leading +
                "+0123456789",      -- leading 0 after +
                "+123456",          -- too short (<7 digits)
                "+1234567890123456", -- too long (>15 digits)
                "+1415-555-2671",   -- hyphens
                "+1415 555 2671",   -- spaces
                "sip:alice@example.com",
            }) do
                local v, b_err = url_guard.validate_e164(bad, "to")
                test.is_nil(v, "should reject " .. bad)
                test.not_nil(b_err, "should error on " .. bad)
            end

            local prefixes, p_err = url_guard.parse_recipient_allowlist("+1415, +4420, +1415")
            test.is_nil(p_err)
            test.eq(#prefixes, 2)
            test.eq(prefixes[1], "+1415")
            test.eq(prefixes[2], "+4420")
            test.is_true(url_guard.recipient_matches_allowlist("+14155552671", prefixes))
            test.is_true(url_guard.recipient_matches_allowlist("+442071838750", prefixes))
            test.is_false(url_guard.recipient_matches_allowlist("+12125550100", prefixes))
            test.is_false(url_guard.recipient_matches_allowlist("+33142685300", prefixes))

            -- Empty allowlist allows any valid E.164
            local empty, e_err = url_guard.parse_recipient_allowlist("")
            test.is_nil(e_err)
            test.eq(#empty, 0)
            test.is_true(url_guard.recipient_matches_allowlist("+33142685300", empty))

            -- Malformed allowlist entries fail closed
            local _, bad_allow = url_guard.parse_recipient_allowlist("+1415, 4420")
            test.not_nil(bad_allow)
            local _, bad_type = url_guard.parse_recipient_allowlist(12345)
            test.not_nil(bad_type)
        end)

        test.it("validates Twilio SIDs strictly by prefix and 32-hex length", function()
            test.eq(assert(url_guard.validate_account_sid(TEST_ACCT)), TEST_ACCT)
            test.eq(assert(url_guard.validate_api_key_sid(TEST_SK)), TEST_SK)
            test.eq(assert(url_guard.validate_message_sid(TEST_SM)), TEST_SM)
            test.eq(assert(url_guard.validate_message_sid(TEST_MM)), TEST_MM)
            test.eq(assert(url_guard.validate_call_sid(TEST_CA)), TEST_CA)
            test.eq(assert(url_guard.validate_messaging_service_sid(TEST_MG)), TEST_MG)
            test.eq(assert(url_guard.validate_verify_service_sid(TEST_VA)), TEST_VA)
            test.eq(assert(url_guard.validate_phone_number_sid(TEST_PN)), TEST_PN)

            -- Wrong prefixes, wrong lengths, non-hex chars rejected
            local _, e1 = url_guard.validate_account_sid(TEST_SK)
            test.not_nil(e1)
            local _, e2 = url_guard.validate_message_sid(TEST_CA)
            test.not_nil(e2)
            local _, e3 = url_guard.validate_call_sid("CA" .. string.rep("g", 32))
            test.not_nil(e3)
            local _, e4 = url_guard.validate_verify_service_sid("VA1234")
            test.not_nil(e4)
        end)

        test.it("pins api.twilio.com/2010-04-01/ and verify.twilio.com/v2/ strictly and rejects SSRF bypasses", function()
            local saved_ep = url_guard._endpoints
            url_guard._endpoints = nil

            local ok_api, err_api = url_guard.validate_api_url("https://api.twilio.com/2010-04-01/Accounts/" .. TEST_ACCT .. ".json")
            test.is_nil(err_api)
            test.eq(ok_api, "https://api.twilio.com/2010-04-01/Accounts/" .. TEST_ACCT .. ".json")

            local ok_api_443, err_443 = url_guard.validate_api_url("https://api.twilio.com:443/2010-04-01/Accounts/" .. TEST_ACCT .. "/Messages.json")
            test.is_nil(err_443)
            test.eq(ok_api_443, "https://api.twilio.com/2010-04-01/Accounts/" .. TEST_ACCT .. "/Messages.json")

            local ok_ver, err_ver = url_guard.validate_verify_url("https://verify.twilio.com/v2/Services/" .. TEST_VA .. "/Verifications")
            test.is_nil(err_ver)
            test.eq(ok_ver, "https://verify.twilio.com/v2/Services/" .. TEST_VA .. "/Verifications")

            for _, bad_url in ipairs({
                "http://api.twilio.com/2010-04-01/Accounts/" .. TEST_ACCT .. ".json",
                "https://api.twilio.com:8443/2010-04-01/Accounts/" .. TEST_ACCT .. ".json",
                "https://api.twilio.com./2010-04-01/Accounts/" .. TEST_ACCT .. ".json",
                "https://api.twilio.com.evil.com/2010-04-01/Accounts/" .. TEST_ACCT .. ".json",
                "https://user:pass@api.twilio.com/2010-04-01/Accounts/" .. TEST_ACCT .. ".json",
                "https://api.twilio.com/2010-04-01/Accounts/../secret",
                "https://api.twilio.com/2010-04-01/Accounts/%2e%2e/secret",
                "https://api.twilio.com/2010-04-01/Accounts/" .. TEST_ACCT .. ".json#frag",
                "https://api.twilio.com/v2/Services",
                "https://169.254.169.254/2010-04-01/latest",
                "https://100.100.100.200/2010-04-01/latest",
                "https://[::ffff:169.254.169.254]/2010-04-01/latest",
                "https://metadata.google.internal/2010-04-01/latest",
            }) do
                local u, b_err = url_guard.validate_api_url(bad_url)
                test.is_nil(u, "should reject " .. bad_url)
                test.not_nil(b_err, "should error on " .. bad_url)
            end

            -- Verify URL refuses api.twilio.com and wrong path prefix
            local _, v_bad1 = url_guard.validate_verify_url("https://api.twilio.com/v2/Services")
            test.not_nil(v_bad1)
            local _, v_bad2 = url_guard.validate_verify_url("https://verify.twilio.com/v1/Services")
            test.not_nil(v_bad2)

            url_guard._endpoints = saved_ep
        end)

        test.it("blocks private, metadata, octal/shorthand/hex IPv4, malformed/private IPv6, and trailing dots on overrides and status_callback", function()
            local saved_ep = url_guard._endpoints

            -- Valid public HTTPS callback & override
            local ok_cb, cb_err = url_guard.validate_public_https_url("https://hooks.example.com/twilio/status?env=prod")
            test.is_nil(cb_err)
            test.eq(ok_cb, "https://hooks.example.com/twilio/status?env=prod")

            local ok_ov, ov_err = url_guard.validate_override_origin("https://twilio-proxy.example.com")
            test.is_nil(ov_err)
            test.eq(ok_ov, "https://twilio-proxy.example.com")

            for _, bad_target in ipairs({
                "http://hooks.example.com/twilio/status",        -- plain HTTP
                "https://127.0.0.1/status",                      -- loopback
                "https://10.0.0.5/status",                       -- RFC1918
                "https://172.16.0.1/status",                     -- RFC1918
                "https://192.168.1.1/status",                    -- RFC1918
                "https://169.254.169.254/latest/meta-data",      -- AWS IMDS
                "https://100.100.100.200/latest/meta-data",      -- Alibaba IMDS
                "https://0177.0.0.1/status",                     -- octal IPv4
                "https://127.1/status",                          -- shorthand IPv4
                "https://0x7f000001/status",                     -- hex IPv4
                "https://2130706433/status",                     -- integer IPv4
                "https://[::1]/status",                          -- IPv6 loopback
                "https://[fe80::1]/status",                      -- IPv6 link-local
                "https://[fd00:ec2::254]/status",                -- AWS IPv6 IMDS
                "https://[::ffff:127.0.0.1]/status",             -- IPv4-mapped IPv6
                "https://[::ffff:169.254.169.254]/status",       -- IPv4-mapped IMDS
                "https://[64:ff9b::169.254.169.254]/status",     -- NAT64 IMDS
                "https://[2002:a9fe:a9fe::1]/status",            -- RFC 3056 6to4
                "https://[::ffff:0:169.254.169.254]/status",     -- RFC 2765 SIIT
                "https://[2001:0000:4136:e378::1]/status",       -- RFC 4380 Teredo
                "https://[2001:db8::1]/status",                  -- documentation IPv6
                "https://[not-valid::ipv6::1]/status",           -- malformed IPv6
                "https://localhost/status",                      -- localhost
                "https://api.internal/status",                   -- .internal
                "https://metadata.google.internal/status",       -- GCP metadata
                "https://hooks.example.com./status",             -- trailing dot
                "https://user:pass@hooks.example.com/status",    -- userinfo
                "https://hooks.example.com/status#frag",         -- fragment
                "https://hooks.example.com/twilio/../secret",    -- traversal
                "https://hooks.example.com/twilio/%2e%2e/x",     -- encoded traversal
            }) do
                local cb, e1 = url_guard.validate_public_https_url(bad_target)
                test.is_nil(cb, "status_callback should reject " .. bad_target)
                test.not_nil(e1)
            end

            -- PERMISSION_DENIED on endpoints.get MUST fail closed (never fall back to api.twilio.com)
            url_guard._endpoints = {
                get = function(_entry: string, _key: string)
                    return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "denied endpoint read" })
                end,
            }
            local origin, p_err = url_guard.resolve_api_origin()
            test.is_nil(origin)
            test.not_nil(p_err)
            test.is_true(errors.is(p_err, errors.PERMISSION_DENIED))

            -- NOT_FOUND on endpoints.get falls back cleanly to official origin
            url_guard._endpoints = {
                get = function(_entry: string, _key: string)
                    return nil, errors.new({ kind = errors.NOT_FOUND, message = "not found" })
                end,
            }
            local def_origin, n_err = url_guard.resolve_api_origin()
            test.is_nil(n_err)
            test.eq(def_origin, "https://api.twilio.com")

            url_guard._endpoints = saved_ep
        end)

        test.it("pins next_page_uri strictly to /2010-04-01/Accounts/<account_sid>/<Resource>.json and redacts secrets", function()
            local valid_next = "/2010-04-01/Accounts/" .. TEST_ACCT .. "/Messages.json?PageSize=50&Page=1&PageToken=PA123"
            local pinned, err = url_guard.validate_next_page_uri(valid_next, TEST_ACCT, "Messages")
            test.is_nil(err)
            test.eq(pinned, valid_next)

            local valid_v_next, vn_err = url_guard.validate_verify_next_page_url("https://verify.twilio.com/v2/Services?PageSize=50&Page=1")
            test.is_nil(vn_err)
            test.eq(valid_v_next, "/v2/Services?PageSize=50&Page=1")
            local _, vn_bad1 = url_guard.validate_verify_next_page_url("https://evil.example.com/v2/Services?Page=1")
            test.not_nil(vn_bad1)
            local _, vn_bad2 = url_guard.validate_verify_next_page_url("https://verify.twilio.com/v2/Other?Page=1")
            test.not_nil(vn_bad2)

            for _, bad_uri in ipairs({
                "https://api.twilio.com/2010-04-01/Accounts/" .. TEST_ACCT .. "/Messages.json",
                "/2010-04-01/Accounts/" .. OTHER_ACCT .. "/Messages.json?Page=1",
                "/2010-04-01/Accounts/" .. TEST_ACCT .. "/Calls.json?Page=1",
                "/2010-04-01/Accounts/" .. TEST_ACCT .. "/../Other/Messages.json",
                "//evil.example.com/2010-04-01/Accounts/" .. TEST_ACCT .. "/Messages.json",
                "/2010-04-01/Accounts/" .. TEST_ACCT .. "/Messages.json#frag",
            }) do
                local p, b_err = url_guard.validate_next_page_uri(bad_uri, TEST_ACCT, "Messages")
                test.is_nil(p, "should reject next_page_uri " .. bad_uri)
                test.not_nil(b_err)
            end

            local redacted = url_guard.redact(
                "Authorization: Basic dXNlcjpwYXNz failed with tok-secret-999 and otp 482910",
                { "tok-secret-999", "482910" }
            )
            test.is_true(redacted:find("dXNlcjpwYXNz", 1, true) == nil)
            test.is_true(redacted:find("tok-secret-999", 1, true) == nil)
            test.is_true(redacted:find("482910", 1, true) == nil)

            -- Bare Basic/Bearer redaction preserves plain English error text while redacting real tokens
            test.eq(url_guard.redact("Basic account cannot send SMS"), "Basic account cannot send SMS")
            test.eq(url_guard.redact("Basic authentication required"), "Basic authentication required")
            test.eq(url_guard.redact("Bearer token expired"), "Bearer token expired")
            local bare_b64 = url_guard.redact("rejected Basic dXNlcjpwYXNz and Basic QUMxMjM0NTY3ODkwMTIzNDU2Nzg5MDEyMzQ1Njc4OTA6c2VjcmV0")
            test.is_true(bare_b64:find("dXNlcjpwYXNz", 1, true) == nil)
            test.is_true(bare_b64:find("QUMxMjM0", 1, true) == nil)
            local bare_bearer = url_guard.redact("rejected Bearer eyJhbGciOiJIUzI1NiJ9.payload.sig")
            test.is_true(bare_bearer:find("eyJhbGci", 1, true) == nil)

            local msg500, det500 = url_guard.redact_5xx_error(503)
            test.is_true(msg500:find("503", 1, true) ~= nil)
            test.eq(det500, "[REDACTED 5xx response body]")
        end)
    end)
end

return { run = test.run_cases(define_tests) }
