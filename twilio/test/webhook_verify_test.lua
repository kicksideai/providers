-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Unit tests for kickside.twilio.client:webhook_verify verifying constant-time
-- X-Twilio-Signature HMAC-SHA1 computation and validation against Twilio's
-- official documentation test vector.

local test = require("test")
local webhook_verify = require("webhook_verify")

local function define_tests()
    test.describe("twilio webhook_verify (X-Twilio-Signature HMAC-SHA1)", function()
        test.it("matches Twilio official documentation HMAC-SHA1 test vector exactly", function()
            -- Official Twilio Request Validation documentation test vector:
            -- Auth Token: "12345"
            -- URL: "https://mycompany.com/myapp.php?foo=1&bar=2"
            -- Params: CallSid, Caller, Digits, From, To (unsorted map order)
            -- Expected X-Twilio-Signature: "RSOYDt4T1cUTdK1PDd93/VVr8B8="
            local url = "https://mycompany.com/myapp.php?foo=1&bar=2"
            local params = {
                To = "+18005551212",
                Digits = "1234",
                CallSid = "CA1234567890ABCDE",
                From = "+14158675309",
                Caller = "+14158675309",
            }
            local auth_token = "12345"
            local expected_sig = "RSOYDt4T1cUTdK1PDd93/VVr8B8="

            local computed, c_err = webhook_verify.compute_signature(url, params, auth_token)
            test.is_nil(c_err)
            test.eq(computed, expected_sig)

            local ok, v_err = webhook_verify.verify_signature(url, params, expected_sig, auth_token)
            test.is_nil(v_err)
            test.is_true(ok)

            -- Trims surrounding whitespace on header safely
            local ok_ws, ws_err = webhook_verify.verify_signature(url, params, "  " .. expected_sig .. "  ", auth_token)
            test.is_nil(ws_err)
            test.is_true(ok_ws)
        end)

        test.it("rejects tampered parameters, tampered URL, wrong signature, and wrong auth token", function()
            local url = "https://mycompany.com/myapp.php?foo=1&bar=2"
            local params = {
                CallSid = "CA1234567890ABCDE",
                Caller = "+14158675309",
                Digits = "1234",
                From = "+14158675309",
                To = "+18005551212",
            }
            local expected_sig = "RSOYDt4T1cUTdK1PDd93/VVr8B8="

            -- Wrong signature
            local ok1, e1 = webhook_verify.verify_signature(url, params, "AAAAAt4T1cUTdK1PDd93/VVr8B8=", "12345")
            test.is_nil(e1)
            test.is_false(ok1)

            -- Tampered form param
            local tampered = {
                CallSid = "CA1234567890ABCDE",
                Caller = "+14158675309",
                Digits = "9999",
                From = "+14158675309",
                To = "+18005551212",
            }
            local ok2, e2 = webhook_verify.verify_signature(url, tampered, expected_sig, "12345")
            test.is_nil(e2)
            test.is_false(ok2)

            -- Tampered URL
            local ok3, e3 = webhook_verify.verify_signature("https://mycompany.com/myapp.php?foo=1&bar=3", params, expected_sig, "12345")
            test.is_nil(e3)
            test.is_false(ok3)

            -- Wrong auth token
            local ok4, e4 = webhook_verify.verify_signature(url, params, expected_sig, "wrong-token")
            test.is_nil(e4)
            test.is_false(ok4)

            -- Missing/empty signature header returns false without error
            local ok5, e5 = webhook_verify.verify_signature(url, params, "", "12345")
            test.is_nil(e5)
            test.is_false(ok5)
            local ok6, e6 = webhook_verify.verify_signature(url, params, nil, "12345")
            test.is_nil(e6)
            test.is_false(ok6)
        end)

        test.it("supports GET/empty-params webhooks and rejects invalid inputs cleanly", function()
            local url = "https://hooks.example.com/twilio/inbound?bodySHA256=abc123"
            local sig, s_err = webhook_verify.compute_signature(url, nil, "demo-auth-secret")
            test.is_nil(s_err)
            test.not_nil(sig)

            local ok, v_err = webhook_verify.verify_signature(url, {}, sig, "demo-auth-secret")
            test.is_nil(v_err)
            test.is_true(ok)

            -- Invalid inputs return errors.INVALID
            local _, err_tok = webhook_verify.verify_signature(url, {}, sig, "")
            test.not_nil(err_tok)
            test.is_true(errors.is(err_tok, errors.INVALID))

            local _, err_url = webhook_verify.verify_signature("", {}, sig, "demo-auth-secret")
            test.not_nil(err_url)
            test.is_true(errors.is(err_url, errors.INVALID))

            -- Non-array table values & nested tables inside params MUST fail closed with errors.INVALID
            local _, err_map = webhook_verify.compute_signature(url, { Bad = { nested = "nope" } }, "demo-auth-secret")
            test.not_nil(err_map)
            test.is_true(errors.is(err_map, errors.INVALID))
            local _, err_nested = webhook_verify.compute_signature(url, { Bad = { { "deep" } } }, "demo-auth-secret")
            test.not_nil(err_nested)
            test.is_true(errors.is(err_nested, errors.INVALID))

            -- Valid scalar array multi-value param succeeds deterministically
            local mv_sig, mv_err = webhook_verify.compute_signature(url, { Tag = { "b", "a" } }, "demo-auth-secret")
            test.is_nil(mv_err)
            test.not_nil(mv_sig)
            local mv_ok = assert(webhook_verify.verify_signature(url, { Tag = { "a", "b" } }, mv_sig, "demo-auth-secret"))
            test.is_true(mv_ok)

            -- Constant-time eq helper checks
            test.is_true(webhook_verify.constant_time_eq("abc123", "abc123"))
            test.is_false(webhook_verify.constant_time_eq("abc123", "abc124"))
            test.is_false(webhook_verify.constant_time_eq("abc", "abcd"))
            test.is_false(webhook_verify.constant_time_eq("", ""))
        end)
    end)
end

return { run = test.run_cases(define_tests) }
