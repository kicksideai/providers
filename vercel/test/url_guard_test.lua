-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict HTTPS:443 origin allowlist, identifier validation, project allowlist,
-- and token/secret redaction tests for kickside/vercel.

local test = require("test")
local url_guard = require("url_guard")

local function define_tests()
    test.describe("vercel url_guard", function()
        test.it("allows only HTTPS:443 on api.vercel.com", function()
            local ok_url, err = url_guard.validate_url("https://api.vercel.com/v9/projects")
            test.is_nil(err)
            test.eq(ok_url, "https://api.vercel.com/v9/projects")

            local port_url, p_err = url_guard.validate_url("https://api.vercel.com:443/v2/user")
            test.is_nil(p_err)
            test.eq(port_url, "https://api.vercel.com/v2/user")

            local built, b_err = url_guard.build_url("/v6/deployments", "limit=20&teamId=team_abc")
            test.is_nil(b_err)
            test.eq(built, "https://api.vercel.com/v6/deployments?limit=20&teamId=team_abc")
        end)

        test.it("rejects plain HTTP, non-443 ports, foreign hosts, metadata IPs, userinfo, fragments, and traversal", function()
            local bad_urls = {
                "http://api.vercel.com/v2/user",
                "https://api.vercel.com:8443/v2/user",
                "https://vercel.com/api/v2/user",
                "https://evil.example.com/v2/user",
                "https://169.254.169.254/latest/meta-data",
                "https://127.0.0.1/v2/user",
                "https://user:pass@api.vercel.com/v2/user",
                "https://api.vercel.com/v9/projects/../secret",
                "https://api.vercel.com/v9/projects/%2e%2e/secret",
                "https://api.vercel.com/v9/projects/%2f/secret",
                "https://api.vercel.com/v9/projects/%5c/secret",
                "https://api.vercel.com/v9/projects#frag",
                "https://api.vercel.com\\v9\\projects",
                "",
            }
            for _, bad in ipairs(bad_urls) do
                local out, err = url_guard.validate_url(bad)
                test.is_nil(out, "must reject: " .. bad)
                test.not_nil(err, "must error for: " .. bad)
                test.eq(err:kind(), errors.INVALID)
            end
        end)

        test.it("validates IDs, project refs, deployment refs, and env var keys strictly", function()
            local ok_id, id_err = url_guard.validate_id("team_abc-123_XYZ", "team_id")
            test.is_nil(id_err)
            test.eq(ok_id, "team_abc-123_XYZ")

            local ok_prj, prj_err = url_guard.validate_project_ref("my-web.app_01", "project_id")
            test.is_nil(prj_err)
            test.eq(ok_prj, "my-web.app_01")

            local ok_dep, dep_err = url_guard.validate_deployment_ref("my-app-abc123.vercel.app", "deployment_id")
            test.is_nil(dep_err)
            test.eq(ok_dep, "my-app-abc123.vercel.app")

            local ok_key, key_err = url_guard.validate_env_key("NEXT_PUBLIC_API_URL")
            test.is_nil(key_err)
            test.eq(ok_key, "NEXT_PUBLIC_API_URL")

            for _, bad in ipairs({ "", "../etc", "a/b", "a?b=1", "a#frag", "a..b", ".hidden" }) do
                local out, err = url_guard.validate_project_ref(bad, "project_id")
                test.is_nil(out, "must reject project_ref: " .. bad)
                test.not_nil(err)
            end

            for _, bad_key in ipairs({ "", "1INVALID", "BAD-KEY", "BAD KEY", "A=B" }) do
                local out, err = url_guard.validate_env_key(bad_key)
                test.is_nil(out, "must reject env key: " .. bad_key)
                test.not_nil(err)
            end
        end)

        test.it("parses allowed_project_ids and matches case-insensitively", function()
            test.is_nil(url_guard.parse_allowed_projects(""))
            test.is_nil(url_guard.parse_allowed_projects("   "))
            test.is_true(url_guard.project_allowed("prj_any", "any-name", nil))

            local set = url_guard.parse_allowed_projects("prj_Alpha1, Web-Prod , prj_Beta2")
            test.not_nil(set)
            test.is_true(url_guard.project_allowed("prj_alpha1", nil, set))
            test.is_true(url_guard.project_allowed("prj_other", "web-prod", set))
            test.is_false(url_guard.project_allowed("prj_forbidden", "other-app", set))
        end)

        test.it("redacts explicit secrets, Vercel tokens, and Bearer values", function()
            local fake_tok = "vcp_" .. "stubToken000011112222"
            local webhook_sec = "whsec_vercel_secret_998877"
            local raw = "upstream failed: Bearer " .. fake_tok .. " secret=" .. webhook_sec .. " extra=vck_otherToken99"
            local clean = url_guard.redact(raw, { fake_tok, webhook_sec })
            test.is_true(clean:find(fake_tok, 1, true) == nil)
            test.is_true(clean:find(webhook_sec, 1, true) == nil)
            test.is_true(clean:find("vck_otherToken99", 1, true) == nil)
            test.is_true(clean:find("[REDACTED]", 1, true) ~= nil)
        end)

        test.it("honors explicit endpoint_api override while preserving traversal and userinfo rejection", function()
            local saved = url_guard._endpoints
            url_guard._endpoints = {
                get = function() return "http://127.0.0.1:9999/provider-origins/vercel/" end,
            }
            local ok, err = pcall(function()
                test.eq(url_guard.api_origin(), "http://127.0.0.1:9999/provider-origins/vercel")
                local u, u_err = url_guard.build_url("/v9/projects", "limit=10")
                test.is_nil(u_err)
                test.eq(u, "http://127.0.0.1:9999/provider-origins/vercel/v9/projects?limit=10")
                local bad, b_err = url_guard.validate_url("http://127.0.0.1:9999/provider-origins/vercel/v9/../secret")
                test.is_nil(bad)
                test.not_nil(b_err)
                local foreign, f_err = url_guard.validate_url("http://evil.example/v9/projects")
                test.is_nil(foreign)
                test.not_nil(f_err)
            end)
            url_guard._endpoints = saved
            if not ok then error(err) end
        end)
    end)
end

return { run = test.run_cases(define_tests) }
