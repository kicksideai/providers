local test = require("test")
local output = require("output")

local function define_tests()
    test.describe("Fireflies output redaction", function()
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

        test.it("scrubs bearer and api_key token substrings inside string values", function()
            local decoded: any = output.sanitize({
                note = "Authorization: Bearer super-secret-jwt.token/123 and api_key=ff_secret_999",
            })
            test.is_nil((decoded.note:find("super-secret-jwt", 1, true)))
            test.is_nil((decoded.note:find("ff_secret_999", 1, true)))
            test.contains(decoded.note, "[redacted]")
        end)

        test.it("keeps source transcript prefixes on UTF-8 boundaries", function()
            test.eq(output.safe_prefix("éx", 1), "é")
            test.eq(output.safe_prefix("éx", 2), "é")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
