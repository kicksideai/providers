local test = require("test")
local contract = require("contract")
local security = require("security")

local NS = "kickside.sso.providers.microsoft"

-- The provider's enable gate runs as the validate_func of its enabled setting:
-- every case writes through the settings contract the way an operator does.
local function define_tests()
    test.describe("microsoft enable gate", function()
        local settings = contract.get("kickside.settings:settings")
            :with_actor(security.new_actor("sso-admin", {}))
            :with_scope(security.new_scope({ security.policy("app:admin_scope") }))
            :open()
        local function set(key: string, value: any): any
            return settings:set({ namespace = NS, key = key, value = value })
        end

        test.it("allows disabling without credentials", function()
            set("client_id", "")
            set("client_secret", "")
            test.is_true(set("enabled", false).success)
        end)

        test.it("refuses enabling without client credentials", function()
            set("client_id", "")
            set("client_secret", "")
            local result = set("enabled", true)
            test.is_false(result.success)
            test.not_nil(result.error)
        end)

        test.it("permits enabling once credentials are set", function()
            set("client_id", "client-abc")
            set("client_secret", "secret-xyz")
            test.is_true(set("enabled", true).success)
        end)

        test.it("accepts reserved multi-tenant tokens, tenant GUIDs, and verified DNS domains", function()
            for _, good in ipairs({
                "common",
                "organizations",
                "consumers",
                "12345678-1234-1234-1234-123456789abc",
                "contoso.onmicrosoft.com",
                "example.com",
            }) do
                local result = set("tenant", good)
                test.is_true(result.success, good .. ": " .. tostring(result.error))
            end
        end)

        test.it("rejects traversal, URL injection, control chars, and invalid tenant values", function()
            for _, bad in ipairs({
                "",
                "../common",
                "common/../../evil",
                "tenant/extra",
                "tenant?foo=bar",
                "tenant#frag",
                "user@contoso.com",
                "tenant\\path",
                "tenant with spaces",
                "tenant\r\ninjected",
                "localhost",
                "127.0.0.1",
                "169.254.169.254",
                "singlelabel",
            }) do
                local result = set("tenant", bad)
                test.is_false(result.success, "expected rejection for tenant: " .. bad)
                test.not_nil(result.error)
            end
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
