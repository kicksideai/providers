-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict origin allowlist, ID validation, and API key/token redaction tests.

local test = require("test")
local url_guard = require("url_guard")

local function define_tests()
    test.describe("runpod url_guard", function()
        test.it("allows only HTTPS:443 on api.runpod.io", function()
            local ok_url, err = url_guard.validate_url("https://api.runpod.io/v2/pods")
            test.is_nil(err)
            test.eq(ok_url, "https://api.runpod.io/v2/pods")

            local gql_url, g_err = url_guard.validate_url("https://api.runpod.io:443/graphql")
            test.is_nil(g_err)
            test.eq(gql_url, "https://api.runpod.io/graphql")

            local rest_url, r_err = url_guard.build_rest_url("/pods", "cursor=abc123")
            test.is_nil(r_err)
            test.eq(rest_url, "https://api.runpod.io/v2/pods?cursor=abc123")
        end)

        test.it("rejects plain HTTP, wrong ports, foreign hosts, metadata IPs, userinfo, and traversal", function()
            local bad_urls = {
                "http://api.runpod.io/v2/pods",
                "https://api.runpod.io:8443/v2/pods",
                "https://rest.runpod.io/v1/pods",
                "https://evil.example.com/v2/pods",
                "https://169.254.169.254/latest/meta-data",
                "https://127.0.0.1/v2/pods",
                "https://user:pass@api.runpod.io/v2/pods",
                "https://api.runpod.io/v2/pods/../secret",
                "https://api.runpod.io/v2/pods/%2e%2e/secret",
                "https://api.runpod.io/v2/pods#frag",
                "https://api.runpod.io\\v2\\pods",
                "",
            }
            for _, bad in ipairs(bad_urls) do
                local out, err = url_guard.validate_url(bad)
                test.is_nil(out, "must reject: " .. bad)
                test.not_nil(err, "must return error for: " .. bad)
                test.eq(err:kind(), errors.INVALID)
            end
        end)

        test.it("validates resource IDs strictly as [A-Za-z0-9_-]{1,64}", function()
            local ok_id, err = url_guard.validate_id("pod_abc-123_XYZ", "pod_id")
            test.is_nil(err)
            test.eq(ok_id, "pod_abc-123_XYZ")

            local bad_ids = {
                "",
                "../admin",
                "pod/123",
                "pod?x=1",
                "pod#frag",
                "pod with space",
                "pod%2f123",
                string.rep("a", 65),
            }
            for _, bad in ipairs(bad_ids) do
                local out, id_err = url_guard.validate_id(bad, "pod_id")
                test.is_nil(out, "must reject id: " .. bad)
                test.not_nil(id_err)
                test.eq(id_err:kind(), errors.INVALID)
            end
        end)

        test.it("redacts explicit API keys, rpa_* tokens, and Bearer values", function()
            local fake_key = "rpa_" .. "test0000FAKE1234567890"
            local custom_key = "custom-secret-" .. "99887766"
            local raw = "auth failed: Bearer " .. fake_key .. " and key=" .. custom_key .. " extra=rpa_anotherFAKEtoken99"
            local clean = url_guard.redact(raw, { custom_key })
            test.is_true(clean:find(fake_key, 1, true) == nil)
            test.is_true(clean:find(custom_key, 1, true) == nil)
            test.is_true(clean:find("rpa_anotherFAKEtoken99", 1, true) == nil)
            test.is_true(clean:find("[REDACTED]", 1, true) ~= nil)
        end)

        test.it("honors explicit endpoint_api override while preserving traversal rejection", function()
            local saved = url_guard._endpoints
            url_guard._endpoints = {
                get = function() return "http://127.0.0.1:9999/provider-origins/runpod/" end,
            }
            local ok, err = pcall(function()
                test.eq(url_guard.api_origin(), "http://127.0.0.1:9999/provider-origins/runpod")
                local u, u_err = url_guard.build_rest_url("/pods")
                test.is_nil(u_err)
                test.eq(u, "http://127.0.0.1:9999/provider-origins/runpod/v2/pods")
                test.eq(url_guard.graphql_url(), "http://127.0.0.1:9999/provider-origins/runpod/graphql")
                local bad, b_err = url_guard.validate_url("http://127.0.0.1:9999/provider-origins/runpod/v2/../secret")
                test.is_nil(bad)
                test.not_nil(b_err)
                local foreign, f_err = url_guard.validate_url("http://evil.example/v2/pods")
                test.is_nil(foreign)
                test.not_nil(f_err)
            end)
            url_guard._endpoints = saved
            if not ok then error(err) end
        end)
    end)
end

return { run = test.run_cases(define_tests) }
