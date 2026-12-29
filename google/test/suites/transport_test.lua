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
    end)
end

local run_cases = test.run_cases(define_tests)

local function run(options)
    return run_cases(options)
end

return { run = run }
