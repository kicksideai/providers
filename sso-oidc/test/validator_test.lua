-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local registry = require("registry")
local contract = require("contract")
local security = require("security")

local NS = "kickside.sso.providers.oidc"

-- The provider's enable gate runs as the validate_func of its enabled setting:
-- every case writes through the settings contract the way an operator does.
local function define_tests()
    test.describe("Provider descriptor", function()
        test.it("publishes its seed bindings and settings namespace", function()
            local d = registry.get("kickside.sso.providers.oidc:provider").data
            test.eq(d.settings_ns, "kickside.sso.providers.oidc")
            test.not_nil(d.seed_env)
            test.eq(d.seed_env.client_id, "kickside.sso.env:oidc_client_id")
            test.eq(d.seed_env.client_secret, "kickside.sso.env:oidc_client_secret")
            test.eq(d.seed_env.issuer, "kickside.sso.env:oidc_issuer")
        end)
    end)
    test.describe("Unverified email setting", function()
        test.it("warns an administrator while it is on", function()
            local setting = registry.get("kickside.sso.providers.oidc:allow_unverified_email").data
            test.contains(setting.description, "an address that is not theirs")
            test.eq(table.concat(setting.schema.notice.when, " "), "true")
            test.eq(setting.schema.notice.text, "People can sign in with unconfirmed addresses.")
        end)
    end)
    test.describe("oidc enable gate", function()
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

        test.it("refuses enabling without an issuer", function()
            set("client_id", "client-abc")
            set("client_secret", "secret-xyz")
            set("issuer", "")
            local result = set("enabled", true)
            test.is_false(result.success)
            test.contains(result.error, "issuer")
        end)

        test.it("permits enabling once credentials and the issuer are set", function()
            set("client_id", "client-abc")
            set("client_secret", "secret-xyz")
            set("issuer", "https://issuer.example.test")
            test.is_true(set("enabled", true).success)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
