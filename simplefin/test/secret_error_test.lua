-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local json = require("json")
local client = require("client")
local fixture = require("fixture")
local rotation = require("rotation")
return {run = test.run_cases(function()
    test.describe("SimpleFIN external credential errors", function()
        test.it("keeps a dial failure's access URL out of the rotation response", function()
            fixture.transport_error = true
            rotation.handler()
            fixture.transport_error = nil
            test.eq(fixture.status, 400)
            test.contains(fixture.body, "timeout")
            test.is_nil(fixture.body:find(fixture.secret, 1, true), "SimpleFIN rotation contained the access URL")
        end)
        test.it("keeps an echoed access URL out of connection results and rotation HTTP responses", function()
            for _, result in ipairs({assert(client.claim("https://bridge.example/claim")),
                assert(client.accounts(fixture.connection))}) do
                test.is_false(result.success)
                test.eq(result.status_code, 500)
                test.eq(result.code, "provider_error")
                test.eq(result.error, "SimpleFIN request failed with status 500")
                test.is_true(assert(json.encode(result)):find("upstream-body-sentinel", 1, true) == nil)
                test.is_true(assert(json.encode(result)):find(fixture.secret, 1, true) == nil)
            end
            rotation.handler()
            test.eq(fixture.status, 400)
            test.is_true(fixture.body:find(fixture.secret, 1, true) == nil)
            test.is_true(fixture.body:find("simplefin-external-error-sentinel", 1, true) == nil)
            test.contains(fixture.body, "status 500")
            test.eq(fixture.persisted or 0, 0, "failed rotation probe must never overwrite persisted credentials")
        end)
        test.it("rejects cross-origin redirects on claim and accounts requests", function()
            fixture.redirect_url = "https://attacker.example/steal"
            local _, claim_err = client.claim("https://bridge.example/simplefin/claim/ABC123")
            local _, acct_err = client.accounts(fixture.connection)
            fixture.redirect_url = nil
            test.not_nil(claim_err)
            test.is_true(errors.is(claim_err, errors.PERMISSION_DENIED))
            test.not_nil(acct_err)
            test.is_true(errors.is(acct_err, errors.PERMISSION_DENIED))
        end)
    end)
end)}
