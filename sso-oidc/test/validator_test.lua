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

        test.it("accepts valid HTTPS public OIDC issuers", function()
            for _, good in ipairs({
                "https://issuer.example.test",
                "https://login.example.com/oauth2/default",
                "https://auth.example.org:8443/realms/main",
                "https://fda.gov/oauth",
                "https://fcc.gov/oidc",
            }) do
                local result = set("issuer", good)
                test.is_true(result.success, good .. ": " .. tostring(result.error))
            end
        end)

        test.it("rejects plaintext, private/metadata/shorthand IP, userinfo, query/fragment, and control-char issuers", function()
            for _, bad in ipairs({
                "http://issuer.example.test",
                "HTTP://issuer.example.test",
                "ftp://issuer.example.test",
                "https://user:pass@issuer.example.test",
                "https://issuer.example.test?foo=bar",
                "https://issuer.example.test#frag",
                "https://issuer.example.test/a/../b",
                "https://issuer.example.test/a/%2e%2e/b",
                "https://issuer.example.test/a/%2E%2E/b",
                "https://issuer.example.test/a/.%2e/b",
                "https://issuer.example.test/a/%5c/b",
                "https://issuer.example.test\r\nX-Inject: 1",
                "https://issuer.example.test /path",
                "https://localhost",
                "https://localhost.",
                "https://sub.localhost",
                "https://metadata.google.internal",
                "https://127.0.0.1",
                "https://169.254.169.254",
                "https://10.0.0.1",
                "https://172.16.0.1",
                "https://192.168.1.1",
                "https://100.64.0.1",
                "https://100.100.100.200",
                "https://168.63.129.16",
                "https://0177.0.0.1",
                "https://2130706433",
                "https://0x7f000001",
                "https://127.1",
                "https://[::1]",
                "https://[::]",
                "https://[fe80::1]",
                "https://[fc00::1]",
                "https://[fd00:ec2::254]",
                "https://[::ffff:127.0.0.1]",
                "https://[::ffff:169.254.169.254]",
                "https://[64:ff9b::127.0.0.1]",
                "https://[2002:a9fe:a9fe::1]",
            }) do
                local result = set("issuer", bad)
                test.is_false(result.success, "expected rejection for issuer: " .. bad)
                test.not_nil(result.error)
            end
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
