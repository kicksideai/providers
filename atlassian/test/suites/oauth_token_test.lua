-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local transport = require("transport")

-- An OAuth connection whose token read answers the given value; it names no
-- component, so no connection capacity state is involved.
local function oauth(answer: any): any
    local conn: any = {}
    function conn:get_access_token(_request: any): (any?, any?) return answer, nil end
    return { mode = "oauth", deployment = "cloud",
        jira_base = "", confluence_base = "", oauth_conn = conn }
end

local function define_tests()
    test.describe("Atlassian OAuth token failures", function()
        test.it("asks for a reconnect when the connection needs one", function()
            local result, err = transport.get(oauth({ success = false, is_expired = true, requires_reauth = true,
                error = "Token expired and refresh failed: invalid_grant" }), "https://api.atlassian.com/oauth/token/accessible-resources")
            test.is_nil(result)
            test.is_true(errors.is(err, errors.PERMISSION_DENIED))
            test.contains(err:message(), "reconnect the account")
        end)

        test.it("keeps a temporary token failure unavailable", function()
            local result, err = transport.get(oauth({ success = false, requires_reauth = false,
                error = "refresh temporarily unavailable" }), "https://api.atlassian.com/oauth/token/accessible-resources")
            test.is_nil(result)
            test.is_true(errors.is(err, errors.UNAVAILABLE))
            test.eq(err:message(), "refresh temporarily unavailable")
        end)
    end)
end

return { run = test.run_cases(define_tests) }
