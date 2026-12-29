-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local registry = require("registry")
local security = require("security")
local function define_tests()
    test.describe("Provider descriptor", function()
        test.it("publishes its seed bindings and settings namespace", function()
            local d = registry.get("kickside.sso.providers.github:provider").data
            test.eq(d.settings_ns, "kickside.sso.providers.github")
            test.not_nil(d.seed_env)
            test.eq(d.seed_env.client_id, "kickside.sso.env:github_client_id")
            test.eq(d.seed_env.client_secret, "kickside.sso.env:github_client_secret")
            test.eq(d.connector.pkce, false)
            local auth_entry = registry.get(d.connector.authorize)
            test.eq(auth_entry.kind, "function.lua")
            local auth_mods = auth_entry.data and auth_entry.data.modules or {}
            test.eq(#auth_mods, 0)
            test.eq(registry.get(d.connector.complete).kind, "function.lua")
        end)

        test.it("attaches private-IP and plaintext-HTTP deny policies to connector functions", function()
            for _, id in ipairs({
                "kickside.sso.providers.github:sso_connector_authorize",
                "kickside.sso.providers.github:sso_connector_complete",
            }) do
                local entry = registry.get(id)
                test.not_nil(entry, id)
                local policies = entry.data and entry.data.security and entry.data.security.policies or {}
                local has_priv, has_plain = false, false
                for _, p in ipairs(policies) do
                    if p == "kickside.sso.providers.github:deny_private_provider" then has_priv = true end
                    if p == "kickside.sso.providers.github:deny_plaintext_provider" then has_plain = true end
                end
                test.is_true(has_priv, id .. " missing deny_private_provider")
                test.is_true(has_plain, id .. " missing deny_plaintext_provider")
            end
            local actor = security.new_actor("sso-github-test", {})
            local priv_policy, priv_err = security.policy("kickside.sso.providers.github:deny_private_provider")
            test.is_nil(priv_err)
            test.eq(priv_policy:evaluate(actor, "http_client.private_ip", "*"), "deny")
            local plain_policy, plain_err = security.policy("kickside.sso.providers.github:deny_plaintext_provider")
            test.is_nil(plain_err)
            test.eq(plain_policy:evaluate(actor, "http_client.request", "http://127.0.0.1/token"), "deny")
        end)
    end)
    test.describe("Instance endpoints", function()
        test.it("declares official defaults through namespace requirements", function()
            local r = registry.get("kickside.sso.providers.github:endpoint_authorize")
            test.not_nil(r)
            test.eq(r.data.default, "https://github.com/login/oauth/authorize")
            test.is_true(#r.data.targets > 0)
            local r = registry.get("kickside.sso.providers.github:endpoint_token")
            test.not_nil(r)
            test.eq(r.data.default, "https://github.com/login/oauth/access_token")
            test.is_true(#r.data.targets > 0)
            local r = registry.get("kickside.sso.providers.github:endpoint_userinfo")
            test.not_nil(r)
            test.eq(r.data.default, "https://api.github.com/user")
            test.is_true(#r.data.targets > 0)
            local r = registry.get("kickside.sso.providers.github:endpoint_emails")
            test.not_nil(r)
            test.eq(r.data.default, "https://api.github.com/user/emails")
            test.is_true(#r.data.targets > 0)
        end)
    end)
end
local cases = test.run_cases(define_tests)
return { run = function(options) return cases(options) end }
