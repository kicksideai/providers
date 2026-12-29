-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict subdomain, HTTPS:443 *.zendesk.com/api/v2/... origin allowlist,
-- metadata/Alibaba-CGNAT/octal-IPv4/trailing-dot SSRF guards, numeric ID,
-- allowed_group_ids parsing, and Basic Auth redaction tests.

local test = require("test")
local base64 = require("base64")
local url_guard = require("url_guard")

local function define_tests()
    test.describe("zendesk url_guard", function()
        test.it("validates subdomains strictly against ^[a-z0-9][a-z0-9-]*$", function()
            local ok1, e1 = url_guard.validate_subdomain("acme")
            test.is_nil(e1)
            test.eq(ok1, "acme")

            local ok2, e2 = url_guard.validate_subdomain("acme-support-2")
            test.is_nil(e2)
            test.eq(ok2, "acme-support-2")

            local bad_subs = {
                "",
                "-leading",
                "Acme",
                "acme.zendesk.com",
                "acme.",
                "acme/evil",
                "acme@evil",
                "acme_under",
                "acme space",
                string.rep("a", 64),
            }
            for _, bad in ipairs(bad_subs) do
                local out, err = url_guard.validate_subdomain(bad)
                test.is_nil(out, "must reject subdomain: " .. bad)
                test.not_nil(err)
                test.eq(err:kind(), errors.INVALID)
            end
        end)

        test.it("allows only HTTPS:443 on https://<subdomain>.zendesk.com/api/v2/...", function()
            local u1, e1 = url_guard.validate_url("https://acme.zendesk.com/api/v2/users/me.json", "acme")
            test.is_nil(e1)
            test.eq(u1, "https://acme.zendesk.com/api/v2/users/me.json")

            local u2, e2 = url_guard.validate_url("https://acme.zendesk.com:443/api/v2/tickets.json?sort=id", "acme")
            test.is_nil(e2)
            test.eq(u2, "https://acme.zendesk.com/api/v2/tickets.json?sort=id")

            local u3, e3 = url_guard.build_api_url("acme-eu", "/api/v2/groups.json", "page%5Bsize%5D=50")
            test.is_nil(e3)
            test.eq(u3, "https://acme-eu.zendesk.com/api/v2/groups.json?page%5Bsize%5D=50")
        end)

        test.it("rejects plain HTTP, non-443, non-/api/v2/, trailing dot, octal IPv4, Alibaba CGNAT/metadata, userinfo, and traversal", function()
            local bad_urls = {
                "http://acme.zendesk.com/api/v2/users/me.json",
                "https://acme.zendesk.com:8443/api/v2/users/me.json",
                "https://acme.zendesk.com./api/v2/users/me.json",
                "https://acme.zendesk.com/hc/en-us/articles",
                "https://acme.zendesk.com/api/v2/",
                "https://acme.zendesk.com/admin/settings",
                "https://zendesk.com/api/v2/users/me.json",
                "https://a.b.zendesk.com/api/v2/users/me.json",
                "https://acme.zendesk.com.evil.example/api/v2/users/me.json",
                "https://169.254.169.254/api/v2/tickets.json",
                "https://100.100.100.200/api/v2/tickets.json",
                "https://[::ffff:100.100.100.200]/api/v2/tickets.json",
                "https://[::ffff:6464:64c8]/api/v2/tickets.json",
                "https://0177.0.0.1/api/v2/tickets.json",
                "https://127.0.0.1/api/v2/tickets.json",
                "https://metadata.google.internal/api/v2/tickets.json",
                "https://user:pass@acme.zendesk.com/api/v2/tickets.json",
                "https://acme.zendesk.com/api/v2/tickets/../secret",
                "https://acme.zendesk.com/api/v2/tickets/%2e%2e/secret",
                "https://acme.zendesk.com/api/v2/tickets/%2fsecret",
                "https://acme.zendesk.com/api/v2//tickets.json",
                "https://acme.zendesk.com/api/v2/tickets.json#frag",
                "https://acme.zendesk.com\\api\\v2\\tickets.json",
                "",
            }
            for _, bad in ipairs(bad_urls) do
                local out, err = url_guard.validate_url(bad, "acme")
                test.is_nil(out, "must reject: " .. bad)
                test.not_nil(err, "must error for: " .. bad)
                test.eq(err:kind(), errors.INVALID)
            end

            -- Cross-subdomain mismatch must be rejected
            local mismatch, m_err = url_guard.validate_url("https://other.zendesk.com/api/v2/tickets.json", "acme")
            test.is_nil(mismatch)
            test.not_nil(m_err)
            test.eq(m_err:kind(), errors.INVALID)
        end)

        test.it("validates numeric IDs and parses allowed_group_ids strictly", function()
            local id, err = url_guard.validate_numeric_id(12345, "ticket_id")
            test.is_nil(err)
            test.eq(id, "12345")

            for _, bad in ipairs({ "", "0", "-5", "12abc", "../1", "12/34", 0, -1, 1.5 }) do
                local out, ierr = url_guard.validate_numeric_id(bad, "ticket_id")
                test.is_nil(out)
                test.not_nil(ierr)
            end

            local empty, e_err = url_guard.parse_allowed_group_ids("  ")
            test.is_nil(e_err)
            test.is_nil(empty)

            local parsed, p_err = url_guard.parse_allowed_group_ids(" 2002, 1001 , 2002 ")
            test.is_nil(p_err)
            test.is_true(parsed.set["1001"])
            test.is_true(parsed.set["2002"])
            test.eq(#parsed.list, 2)
            test.eq(parsed.list[1], "1001")
            test.eq(parsed.list[2], "2002")

            local bad_g, bg_err = url_guard.parse_allowed_group_ids("1001,notanumber")
            test.is_nil(bad_g)
            test.not_nil(bg_err)
            test.eq(bg_err:kind(), errors.INVALID)
        end)

        test.it("redacts raw API token, email/token credential, and Base64 Basic Auth header", function()
            local tok = "zd_secret_tok_99887766"
            local raw_cred = "bot@acme.com/token:" .. tok
            local b64 = base64.encode(raw_cred)
            local msg = "failed Authorization: Basic " .. b64 .. " raw=" .. raw_cred .. " tok=" .. tok
            local clean = url_guard.redact(msg, { tok, raw_cred, b64 })
            test.is_true(clean:find(tok, 1, true) == nil)
            test.is_true(clean:find(raw_cred, 1, true) == nil)
            test.is_true(clean:find(b64, 1, true) == nil)
            test.is_true(clean:find("Basic [REDACTED]", 1, true) ~= nil)
        end)

        test.it("honors explicit endpoint_api override for mock HTTP while enforcing /api/v2/, traversal, octal, and metadata guards", function()
            local saved = url_guard._endpoints
            url_guard._endpoints = {
                get = function() return "http://127.0.0.1:9999/provider-origins/zendesk/" end,
            }
            local ok, err = pcall(function()
                local origin, o_err = url_guard.api_origin("acme")
                test.is_nil(o_err)
                test.eq(origin, "http://127.0.0.1:9999/provider-origins/zendesk")

                local u, u_err = url_guard.build_api_url("acme", "/api/v2/users/me.json")
                test.is_nil(u_err)
                test.eq(u, "http://127.0.0.1:9999/provider-origins/zendesk/api/v2/users/me.json")

                local non_api, na_err = url_guard.validate_url("http://127.0.0.1:9999/provider-origins/zendesk/admin", "acme")
                test.is_nil(non_api)
                test.not_nil(na_err)

                local trav, t_err = url_guard.validate_url("http://127.0.0.1:9999/provider-origins/zendesk/api/v2/../secret", "acme")
                test.is_nil(trav)
                test.not_nil(t_err)

                local foreign, f_err = url_guard.validate_url("http://evil.example/api/v2/users/me.json", "acme")
                test.is_nil(foreign)
                test.not_nil(f_err)

                local meta, meta_err = url_guard.validate_url("http://100.100.100.200/api/v2/users/me.json", "acme")
                test.is_nil(meta)
                test.not_nil(meta_err)
            end)
            url_guard._endpoints = saved
            if not ok then error(err) end

            -- Missing endpoint descriptor falls back to default origin;
            -- PERMISSION_DENIED and invalid/unexpected endpoint lookup errors propagate fail-closed!
            url_guard._endpoints = {
                get = function() error("Endpoint descriptor is missing: kickside.zendesk:endpoints") end,
            }
            local ok2, err2 = pcall(function()
                local origin, o_err = url_guard.api_origin("acme")
                test.is_nil(o_err)
                test.eq(origin, "https://acme.zendesk.com")
            end)
            url_guard._endpoints = saved
            if not ok2 then error(err2) end

            url_guard._endpoints = {
                get = function() return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "permission denied: key not found in policy" }) end,
            }
            local ok2b, err2b = pcall(function()
                local origin, o_err = url_guard.api_origin("acme")
                test.is_nil(origin)
                test.not_nil(o_err)
                test.is_true(errors.is(o_err, errors.PERMISSION_DENIED))

                local validated, v_err = url_guard.validate_url("https://acme.zendesk.com/api/v2/users/me.json", "acme")
                test.is_nil(validated)
                test.not_nil(v_err)
                test.is_true(errors.is(v_err, errors.PERMISSION_DENIED))
            end)
            url_guard._endpoints = saved
            if not ok2b then error(err2b) end

            url_guard._endpoints = {
                get = function() error("Endpoint URL is invalid: kickside.zendesk:endpoints.api") end,
            }
            local ok3, err3 = pcall(function()
                local origin, o_err = url_guard.api_origin("acme")
                test.is_nil(origin)
                test.not_nil(o_err)

                local validated, v_err = url_guard.validate_url("https://acme.zendesk.com/api/v2/users/me.json", "acme")
                test.is_nil(validated)
                test.not_nil(v_err)
            end)
            url_guard._endpoints = saved
            if not ok3 then error(err3) end
        end)
    end)
end

return { run = test.run_cases(define_tests) }
