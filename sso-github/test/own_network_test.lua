-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Completes a sign-in with a GitHub server on a private address, under the
-- network access the sign-in flow passes to the connector.
local test = require("test")
local funcs = require("funcs")
local registry = require("registry")
local security = require("security")

local COMPLETE = "kickside.sso.providers.github:sso_connector_complete"

local function complete(path, policies)
    local port = assert(tostring(assert(registry.get("app:gateway")).data.addr):match(":(%d+)$"))
    local base = "http://127.0.0.1:" .. port .. path
    local scope = {}
    for _, id in ipairs(policies) do scope[#scope + 1] = assert(security.policy(id)) end
    return funcs.new()
        :with_actor(security.new_actor("sso-sign-in", {}))
        :with_scope(assert(security.new_scope(scope)))
        :call(COMPLETE, {
            name = "github",
            client_id = "fixture-client",
            client_secret = "fixture-secret",
            endpoints = {
                authorize = base .. "/authorize",
                token = base .. "/exchange",
                userinfo = base .. "/userinfo",
                emails = base .. "/emails",
            },
        }, { code = "fixture-code", redirect_uri = "https://app.test/callback" })
end

local FIXTURE = "/api/public/fixture"

local run = test.run_cases(function()
    test.describe("GitHub server on a private address", function()
        test.it("completes a sign-in with the network access of the sign-in flow", function()
            local result, err = complete(FIXTURE, { "app:sign_in_http", "app:sign_in_private_network" })
            test.is_nil(err, tostring(err))
            test.is_nil(result.error, tostring(result.error))
            test.eq(result.identity.subject, "42")
            test.eq(result.identity.email, "user@company.test")
            test.is_true(result.identity.email_verified)
        end)

        test.it("reaches a private address only with the permission of the caller", function()
            local result, err = complete(FIXTURE, { "app:sign_in_http" })
            test.is_nil(err, tostring(err))
            test.is_nil(result.identity)
            test.eq(result.error, "token exchange request failed")
        end)

        test.it("keeps the published deny_private_provider entry without attaching it", function()
            local id = "kickside.sso.providers.github:deny_private_provider"
            test.eq(assert(registry.get(id)).kind, "security.policy")
            for _, name in ipairs({ "sso_connector_authorize", "sso_connector_complete" }) do
                local entry = assert(registry.get("kickside.sso.providers.github:" .. name))
                for _, policy in ipairs(entry.data.security.policies) do test.neq(policy, id, name) end
            end
        end)

        test.it("sends no credentials over plain HTTP", function()
            local result, err = complete("/api/public/plain", { "app:sign_in_http", "app:sign_in_private_network" })
            test.is_nil(err, tostring(err))
            test.is_nil(result.identity)
            test.eq(result.error, "token exchange request failed")
        end)
    end)
end)

return { run = run }
