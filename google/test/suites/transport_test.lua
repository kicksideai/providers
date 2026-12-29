local test = require("test")
local transport = require("transport")

local function define_tests()
    test.describe("Google transport", function()
        test.it("percent-encodes reserved characters in a segment", function()
            test.eq(transport.encode_segment("a b"), "a%20b")
            test.eq(transport.encode_segment("mimeType='x'"), "mimeType%3D%27x%27")
            test.eq(transport.encode_segment("Sheet1!A1:C10"), "Sheet1%21A1%3AC10")
        end)

        test.it("leaves unreserved characters untouched", function()
            test.eq(transport.encode_segment("aZ0-_.~"), "aZ0-_.~")
        end)

        test.it("builds a query string with encoded values", function()
            test.eq(transport.build_url("https://x/y"), "https://x/y")
            test.eq(transport.build_url("https://x/y", { q = "a b" }), "https://x/y?q=a%20b")
        end)

        test.it("extracts a Google JSON error message", function()
            local body = '{"error":{"code":403,"message":"Insufficient Permission"}}'
            local msg, code = transport.extract_error({ status_code = 403, body = body })
            test.eq(msg, "Insufficient Permission")
            test.eq(code, 403)
        end)

        test.it("suppresses raw non-JSON, HTML, XML, and 5xx error bodies and redacts credentials in extract_error", function()
            local raw = "upstream proxy failure: internal stack trace at /srv/secret"
            local message, status, data = transport.extract_error({ status_code = 502, body = raw })
            test.eq(message, "Google API rejected request (HTTP 502)")
            test.eq(status, 502)
            test.is_nil(data)

            local xml = "<?xml version='1.0'?><Error><Message>Internal stack</Message></Error>"
            local xml_msg, xml_status, xml_data = transport.extract_error({ status_code = 500, body = xml })
            test.eq(xml_msg, "Google API rejected request (HTTP 500)")
            test.eq(xml_status, 500)
            test.is_nil(xml_data)

            local html = "<!DOCTYPE html><html><body><h1>502 Bad Gateway</h1><p>" .. string.rep("leak ", 500) .. "</p></body></html>"
            local html_msg, html_status, html_data = transport.extract_error({ status_code = 502, body = html })
            test.eq(html_msg, "Google API rejected request (HTTP 502)")
            test.eq(html_status, 502)
            test.is_nil(html_data)

            local json_500 = '{"debug":"stack trace","code":500}'
            local j500_msg, j500_status, j500_data = transport.extract_error({ status_code = 500, body = json_500 })
            test.eq(j500_msg, "Google API rejected request (HTTP 500)")
            test.eq(j500_status, 500)
            test.is_nil(j500_data)

            local json_message, _, json_data = transport.extract_error({ status_code = 404, body = '{"error":{"code":404,"message":"File not found"}}' })
            test.eq(json_message, "File not found")
            test.eq(json_data.error.code, 404)

            local huge_msg = '{"error":{"code":400,"message":"' .. string.rep("detail ", 300) .. '"}}'
            local capped_msg = transport.extract_error({ status_code = 400, body = huge_msg })
            test.is_true(#capped_msg < #huge_msg)
            test.contains(capped_msg, "... [truncated]")

            local leaky = '{"error":{"code":401,"message":"Rejected Bearer ya29.secret-token-xyz and access_token=tok123&refresh_token=ref789&client_secret=sec456"}}'
            local clean_msg, _, clean_data = transport.extract_error({ status_code = 401, body = leaky })
            test.is_nil((clean_msg:find("ya29.secret-token-xyz", 1, true)))
            test.is_nil((clean_msg:find("tok123", 1, true)))
            test.is_nil((clean_msg:find("ref789", 1, true)))
            test.is_nil((clean_msg:find("sec456", 1, true)))
            test.contains(clean_msg, "[redacted]")
            test.is_nil((clean_data.error.message:find("ya29.secret-token-xyz", 1, true)))
            test.is_nil((clean_data.error.message:find("ref789", 1, true)))
        end)

        test.it("validates and percent-encodes URL path segments", function()
            local ok_seg, ok_err = transport.path_segment("abc-123_XYZ", "id")
            test.is_nil(ok_err)
            test.eq(ok_seg, "abc-123_XYZ")

            local holiday, holiday_err = transport.path_segment("en.usa#holiday@group.v.calendar.google.com", "calendar_id", { allow_hash = true })
            test.is_nil(holiday_err)
            test.eq(holiday, "en.usa%23holiday%40group.v.calendar.google.com")

            for _, bad in ipairs({ "", ".", "..", "a..b", "a/b", "a\\b", "a?b", "a#b", "a\nb", "a\rb", "a\0b" }) do
                local seg, err = transport.path_segment(bad, "id")
                test.is_nil(seg)
                test.not_nil(err)
            end
        end)

        test.it("merges custom headers without allowing Authorization override, propagates timeout, and scrubs developer-token & extra_secrets preserving error kinds and details", function()
            local fake_conn = {
                get_access_token = function()
                    return { success = true, access_token = "ya29.real-oauth-token" }, nil
                end,
            }

            -- Custom headers merged, Authorization override ignored, timeout propagated
            local echo_res, echo_err = transport.request_json(fake_conn, "GET", "https://transport-ads-fixture.example/echo", nil, nil, {
                timeout = "45s",
                headers = {
                    ["Authorization"] = "Bearer spoofed-auth-should-be-ignored",
                    ["developer-token"] = "my-secret-dev-token-999",
                    ["login-customer-id"] = "9876543210",
                },
                redact_secrets = { "my-secret-dev-token-999" },
            })
            test.is_nil(echo_err)
            test.is_true(echo_res.success)
            test.eq(echo_res.data.authorization, "Bearer ya29.real-oauth-token")
            test.eq(echo_res.data.developer_token, "my-secret-dev-token-999")
            test.eq(echo_res.data.login_customer_id, "9876543210")
            test.eq(echo_res.data.timeout, "45s")

            -- HTTP 4xx JSON error scrubs raw, URL-encoded (%2F/%2B/%3D), and JSON-escaped (\/) developer_token
            local tricky_dev = "dev/aaa+bbb=ccc"
            local tricky_enc = "dev%2Faaa%2Bbbb%3Dccc"
            local tricky_lower_enc = "dev%2faaa%2bbbb%3dccc"
            local tricky_esc = "dev\\/aaa+bbb=ccc"
            local http_res, http_err = transport.request_json(fake_conn, "GET", "https://transport-ads-fixture.example/http-403", nil, nil, {
                headers = { ["developer-token"] = tricky_dev },
                redact_secrets = { tricky_dev },
            })
            test.is_nil(http_err)
            test.eq(http_res.success, false)
            test.eq(http_res.status_code, 403)
            for _, variant in ipairs({ tricky_dev, tricky_enc, tricky_esc }) do
                test.is_nil(http_res.error:find(variant, 1, true), "HTTP error leaked variant: " .. variant)
                test.is_nil(http_res.data.error.message:find(variant, 1, true), "HTTP data leaked variant: " .. variant)
            end
            test.contains(http_res.error, "[redacted]")

            -- Transport request_err preserves errors.TIMEOUT, retryable=true, and retry_after_ms while scrubbing raw, URL-encoded, and JSON-escaped variants
            local to_res, to_err = transport.request_json(fake_conn, "GET", "https://transport-ads-fixture.example/err-timeout", nil, nil, {
                headers = { ["developer-token"] = tricky_dev },
                redact_secrets = { tricky_dev },
            })
            test.is_nil(to_res)
            test.not_nil(to_err)
            test.is_true(errors.is(to_err, errors.TIMEOUT), "must preserve errors.TIMEOUT, got: " .. tostring(to_err:kind()))
            test.eq(to_err:retryable(), true)
            local to_det = to_err:details()
            test.eq(to_det.retry_after_ms, 1500)
            for _, variant in ipairs({ tricky_dev, tricky_enc, tricky_esc }) do
                test.is_nil(tostring(to_err):find(variant, 1, true), "TIMEOUT error message leaked variant: " .. variant)
            end
            test.eq(to_det.leaked_raw, "[redacted]")
            test.eq(to_det.leaked_enc, "[redacted]")
            test.eq(to_det.leaked_esc, "[redacted]")

            -- Transport request_err preserves errors.RATE_LIMITED and details.retry_after_ms while scrubbing raw and lower-hex URL-encoded variants
            local rl_res, rl_err = transport.request_json(fake_conn, "GET", "https://transport-ads-fixture.example/err-ratelimit", nil, nil, {
                headers = { ["developer-token"] = tricky_dev },
                redact_secrets = { tricky_dev },
            })
            test.is_nil(rl_res)
            test.not_nil(rl_err)
            test.is_true(errors.is(rl_err, errors.RATE_LIMITED), "must preserve errors.RATE_LIMITED, got: " .. tostring(rl_err:kind()))
            test.eq(rl_err:retryable(), true)
            local rl_raw_pos = tostring(rl_err):find(tricky_dev, 1, true)
            local rl_enc_pos = tostring(rl_err):find(tricky_lower_enc, 1, true)
            test.is_nil(rl_raw_pos)
            test.is_nil(rl_enc_pos)
            local rl_det = rl_err:details()
            test.eq(rl_det.retry_after_ms, 4200)
            test.eq(rl_det.secret_ref, "[redacted]")

            -- Direct extract_error developer-token regex scrubbing without extra_secrets
            local sample_dev = "dev" .. "-aaaa-1111"
            local dev_msg = transport.extract_error({
                status_code = 400,
                body = '{"error":{"message":"Header developer-token: ' .. sample_dev .. ' rejected"}}',
            })
            local dev_pos = dev_msg:find(sample_dev, 1, true)
            test.is_nil(dev_pos)
            test.contains(dev_msg, "[redacted]")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)

local function run(options)
    return run_cases(options)
end

return { run = run }
