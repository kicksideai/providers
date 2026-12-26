-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- SSRF and Microsoft Bot Framework origin allowlist tests.

local test = require("test")
local url_guard = require("url_guard")

local function define_tests()
    test.describe("teams url_guard", function()
        test.it("accepts canonical Microsoft Bot Framework HTTPS origins", function()
            local u1, e1 = url_guard.validate_service_url("https://smba.trafficmanager.net/amer/")
            test.is_nil(e1)
            test.eq(u1, "https://smba.trafficmanager.net/amer")

            local u2, e2 = url_guard.validate_service_url("https://api.botframework.com/")
            test.is_nil(e2)
            test.eq(u2, "https://api.botframework.com")

            local u3, e3 = url_guard.validate_service_url("https://us-east.botframework.com:443/v3")
            test.is_nil(e3)
            test.eq(u3, "https://us-east.botframework.com/v3")
        end)

        test.it("blocks non-Microsoft hosts, plain HTTP, non-443 ports, IPs, metadata, and traversal", function()
            local bad = {
                "http://smba.trafficmanager.net/amer",
                "https://smba.trafficmanager.net:8443/amer",
                "https://evil.example.com/amer",
                "https://smba.trafficmanager.net.evil.example/amer",
                "https://example-customer.trafficmanager.net/amer",
                "https://attacker.trafficmanager.net/v3",
                "https://user:pass@smba.trafficmanager.net/amer",
                "https://127.0.0.1/amer",
                "https://169.254.169.254/latest/meta-data",
                "https://10.0.0.1/amer",
                "https://[::1]/amer",
                "https://localhost/amer",
                "https://service.internal/amer",
                "https://smba.trafficmanager.net/amer/../evil",
                "https://smba.trafficmanager.net/amer/%2e%2e/evil",
                "https://smba.trafficmanager.net/amer?q=1",
                "https://smba.trafficmanager.net/amer#frag",
                "",
            }
            for _, raw in ipairs(bad) do
                local u, err = url_guard.validate_service_url(raw)
                test.is_nil(u, raw)
                test.not_nil(err, raw)
            end
        end)

        test.it("validates Entra tenant_id and path IDs strictly", function()
            local tok, t_err = url_guard.token_url("botframework.com")
            test.is_nil(t_err)
            test.eq(tok, "https://login.microsoftonline.com/botframework.com/oauth2/v2.0/token")

            local bad_t, bt_err = url_guard.token_url("../evil")
            test.is_nil(bad_t)
            test.not_nil(bt_err)

            local cid, c_err = url_guard.validate_path_id("19:abc_123@thread.tacv2", "conversation_id")
            test.is_nil(c_err)
            test.eq(cid, "19:abc_123@thread.tacv2")

            for _, bad_id in ipairs({ "", "..", "a/b", "a%2fb", "a\\b", "a?b=1" }) do
                local p, pe = url_guard.validate_path_id(bad_id, "conversation_id")
                test.is_nil(p, bad_id)
                test.not_nil(pe, bad_id)
            end
        end)

        test.it("honors explicit endpoint_api and endpoint_token overrides while rejecting traversal", function()
            local saved = url_guard._endpoints
            url_guard._endpoints = {
                get = function(_entry, key)
                    if key == "api" then return "http://127.0.0.1:9999/provider-origins/teams/" end
                    if key == "token" then return "http://127.0.0.1:9999/provider-origins/teams/" end
                    return nil
                end,
            }
            local ok, err = pcall(function()
                test.eq(url_guard.default_service_url(), "http://127.0.0.1:9999/provider-origins/teams")
                local svc, s_err = url_guard.validate_service_url("http://127.0.0.1:9999/provider-origins/teams/")
                test.is_nil(s_err)
                test.eq(svc, "http://127.0.0.1:9999/provider-origins/teams")
                local tok, t_err = url_guard.token_url("botframework.com")
                test.is_nil(t_err)
                test.eq(tok, "http://127.0.0.1:9999/provider-origins/teams/botframework.com/oauth2/v2.0/token")
                local bad, b_err = url_guard.validate_service_url("http://127.0.0.1:9999/provider-origins/teams/../secret")
                test.is_nil(bad)
                test.not_nil(b_err)
                test.is_true(url_guard.same_origin("https://smba.trafficmanager.net/amer", "https://smba.trafficmanager.net:443/emea"))
                test.is_false(url_guard.same_origin("https://smba.trafficmanager.net/amer", "https://api.botframework.com/amer"))
            end)
            url_guard._endpoints = saved
            if not ok then error(err) end
        end)
    end)
end

return { run = test.run_cases(define_tests) }
