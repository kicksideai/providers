local test = require("test")
local output = require("output")

local function define_tests()
    test.describe("PhantomBuster output redaction", function()
        test.it("redacts credential-shaped keys recursively", function()
            local decoded: any = output.sanitize({
                apiKey = "secret",
                nested = {
                    refresh_token = "token",
                    normal = "visible",
                },
            })
            test.eq(decoded.apiKey, "[redacted]")
            test.eq(decoded.nested.refresh_token, "[redacted]")
            test.eq(decoded.nested.normal, "visible")
        end)

        test.it("scrubs bearer and api-key substrings inside container output strings", function()
            local decoded: any = output.sanitize({
                output = "Header Authorization: Bearer tok_secret_123 and X-Phantombuster-Key: pb_live_999 api_key=abc123",
            })
            test.is_nil((decoded.output:find("tok_secret_123", 1, true)))
            test.is_nil((decoded.output:find("pb_live_999", 1, true)))
            test.is_nil((decoded.output:find("abc123", 1, true)))
            test.contains(decoded.output, "[redacted]")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
