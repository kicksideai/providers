-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local json = require("json")
local test = require("test")
local http = require("http")
local graph = require("graph")
local service = require("service")

local function mock_comp(token: string?)
    local calls = { read = 0, write = 0 }
    return {
        ACCESS = { READ = 1, WRITE = 2 },
        query = function(_filter)
            return { { component_id = "ms-conn-1", meta = { provider = "microsoft", class = "connection" } } }
        end,
        get_runtime_context = function(id, mask)
            test.eq(id, "ms-conn-1")
            if mask == 2 then calls.write = calls.write + 1 else calls.read = calls.read + 1 end
            if not token then return nil, "denied" end
            return { component_id = id, access_token = token }, nil
        end,
    }, calls
end

local function define_tests()
    test.describe("Microsoft Graph HTTP security and validation", function()
        test.it("pins HTTPS Graph origin and rejects SSRF/traversal/userinfo/HTTP", function()
            local ok, err = http.validate_url("https://graph.microsoft.com/v1.0/me")
            test.is_nil(err)
            test.not_nil(ok)

            for _, bad in ipairs({
                "http://graph.microsoft.com/v1.0/me",
                "https://169.254.169.254/latest/meta-data",
                "https://evil.example.com/v1.0/me",
                "https://user:pass@graph.microsoft.com/v1.0/me",
                "https://graph.microsoft.com/v1.0/../../admin",
                "https://graph.microsoft.com/v1.0/me\r\nX-Injected: 1",
            }) do
                local res, berr = http.validate_url(bad)
                test.is_nil(res, "should reject " .. bad)
                test.not_nil(berr, "expected error for " .. bad)
            end

            -- Sovereign cloud override works when explicitly configured.
            local gov_ok, gov_err = http.validate_url("https://graph.microsoft.us/v1.0/me", "https://graph.microsoft.us/v1.0")
            test.is_nil(gov_err)
            test.not_nil(gov_ok)

            -- Overridden endpoints.api still rejects plain HTTP and private/loopback hosts when not host-configured.
            for _, bad_base in ipairs({
                "http://graph.example.com/v1.0",
                "https://127.0.0.1/v1.0",
                "https://127.1/v1.0",
                "https://2130706433/v1.0",
                "https://0x7f000001/v1.0",
                "https://0177.0.0.1/v1.0",
                "https://localhost:8443/v1.0",
                "https://localhost./v1.0",
                "https://svc.internal./v1.0",
                "https://graph.microsoft.com\\@127.0.0.1/v1.0",
                "https://10.0.0.5/v1.0",
                "https://172.16.0.1/v1.0",
                "https://192.168.1.10/v1.0",
                "https://169.254.169.254/v1.0",
                "https://[::1]/v1.0",
                "https://[0:0:0:0:0:0:0:1]/v1.0",
                "https://[0:0:0:0:0:ffff:127.0.0.1]/v1.0",
            }) do
                local bad_target = bad_base .. "/me"
                local res, berr = http.validate_url(bad_target, bad_base)
                test.is_nil(res, "should reject overridden base " .. bad_base)
                test.not_nil(berr, "expected error for overridden base " .. bad_base)
            end

            -- Host-configured kickside.microsoft:endpoint_api allows requests pinned to that origin
            -- while still rejecting foreign origins and path traversal.
            http._endpoint_api_override = "http://127.0.0.1:18440/provider-origins/microsoft/v1.0"
            local host_ok, host_err = http.build_url("/me", nil, nil)
            test.is_nil(host_err)
            test.eq(host_ok, "http://127.0.0.1:18440/provider-origins/microsoft/v1.0/me")
            local foreign_ok, foreign_err = http.validate_url("http://10.0.0.1/provider-origins/microsoft/v1.0/me")
            test.is_nil(foreign_ok)
            test.not_nil(foreign_err)
            local trav_ok, trav_err = http.validate_url("http://127.0.0.1:18440/provider-origins/microsoft/v1.0/../../admin")
            test.is_nil(trav_ok)
            test.not_nil(trav_err)
            http._endpoint_api_override = nil
        end)

        test.it("validates Entra tenant identifiers strictly", function()
            for _, valid in ipairs({
                "common", "organizations", "consumers",
                "contoso.onmicrosoft.com",
                "12345678-1234-1234-1234-1234567890ab",
            }) do
                local t, err = http.validate_tenant(valid)
                test.is_nil(err, "expected valid tenant: " .. valid)
                test.not_nil(t)
            end
            for _, bad in ipairs({
                "common/../../evil",
                "tenant?foo=bar",
                "bad tenant",
                "a..b.com",
            }) do
                local t, err = http.validate_tenant(bad)
                test.is_nil(t, "should reject tenant: " .. bad)
                test.not_nil(err)
            end
        end)

        test.it("redacts bearer tokens and classifies Graph HTTP errors", function()
            local secret = "super-secret-graph-token-xyz"
            local redacted = http.redact("failed Authorization: Bearer " .. secret .. " token=" .. secret, secret)
            local found_secret = redacted:find(secret, 1, true)
            test.is_nil(found_secret)

            local e401 = http.error_from_response(401, json.encode({ error = { code = "InvalidAuthenticationToken", message = "bad " .. secret } }), secret)
            test.eq(e401:details().code, "needs_reauth")
            local leaked = e401:message():find(secret, 1, true)
            test.is_nil(leaked)

            local e410 = http.error_from_response(410, json.encode({ error = { code = "SyncStateNotFound", message = "expired" } }), secret)
            test.eq(e410:details().code, "cursor_expired")

            local e429 = http.error_from_response(429, json.encode({ error = { code = "TooManyRequests", message = "slow down" } }), secret, { ["Retry-After"] = "7" })
            test.eq(e429:details().code, "rate_limited")
            test.eq(e429:details().retry_after_ms, 7000)
            test.is_true(e429:retryable())
        end)

        test.it("escapes OData strings and dispatches Mail, Calendar, and OneDrive actions", function()
            test.eq(graph.escape_odata_string("O'Brien"), "O''Brien")
            local seen: { { method: string, url: string, body: string? } } = {}
            local fake_http = {
                request = function(method, url, opts)
                    test.eq(opts.headers.Authorization, "Bearer ms-tok-123")
                    seen[#seen + 1] = { method = method, url = url, body = opts.body }
                    if url:find("/sendMail", 1, true) then return { status_code = 202, body = "" } end
                    if url:find("/me/events", 1, true) and method == "POST" then
                        return { status_code = 201, body = json.encode({ id = "evt-1", subject = "Standup" }) }
                    end
                    if url:find("/me/drive/root/search", 1, true) then
                        return { status_code = 200, body = json.encode({ value = { { id = "drv-1", name = "Roadmap.docx" } } }) }
                    end
                    if url:find("/me/calendars", 1, true) then
                        return { status_code = 200, body = json.encode({ value = { { id = "cal-1", name = "Calendar" } } }) }
                    end
                    return { status_code = 200, body = json.encode({ id = "u-1", mail = "ada@contoso.com" }) }
                end,
            }
            local comp, calls = mock_comp("ms-tok-123")
            local svc = service.new({ component = comp, http = fake_http })

            local prof = assert(svc.run("get_profile", {}, "ms-conn-1", false, nil))
            test.is_true(prof.success)
            local cals = assert(svc.run("list_calendars", {}, "ms-conn-1", false, nil))
            test.is_true(cals.success)
            local drv = assert(svc.run("search_drive", { query = "O'Brien plan" }, "ms-conn-1", false, nil))
            test.is_true(drv.success)
            test.is_true(seen[3].url:find("O%27%27Brien", 1, true) ~= nil)

            -- Write actions use WRITE mask.
            local sent = assert(svc.run("send_mail", {
                to = { "grace@contoso.com" },
                subject = "Hello",
                body = "Hi Grace",
            }, "ms-conn-1", true, nil))
            test.is_true(sent.success)
            local evt = assert(svc.run("create_event", {
                subject = "Standup",
                start_time = "2026-04-01T09:00:00",
                end_time = "2026-04-01T09:30:00",
                attendees = { "grace@contoso.com" },
            }, "ms-conn-1", true, nil))
            test.is_true(evt.success)
            test.eq(calls.read, 3)
            test.eq(calls.write, 2)

            -- Read tool cannot dispatch a write action.
            local _, bad_err = svc.run("send_mail", {}, "ms-conn-1", false, nil)
            test.not_nil(bad_err)
        end)

        test.it("redacts access token if transport fails", function()
            local secret = "tok-leak-check-999"
            local comp = mock_comp(secret)
            local svc = service.new({
                component = comp,
                http = {
                    request = function()
                        return nil, "dial error with Bearer " .. secret
                    end,
                },
            })
            local res = assert(svc.run("get_profile", {}, "ms-conn-1", false, nil))
            test.is_false(res.success)
            local leaked = tostring(res.error):find(secret, 1, true)
            test.is_nil(leaked)
        end)

        test.it("resolves OAuth tokens via oauth_connection_contract and rejects ambiguous multi-connection selection", function()
            local opened_contract: string? = nil
            local oauth_token_resp: any = { success = true, access_token = "oauth-tok-42", is_expired = false }
            local oauth_comp = {
                ACCESS = { READ = 1, WRITE = 2 },
                query = function()
                    return {
                        { component_id = "ms-oauth-1", meta = { provider = "microsoft", class = "connection" } },
                    }
                end,
                get_runtime_context = function()
                    return { component_id = "ms-oauth-1" }, nil
                end,
                open = function(_id, _mask, contract_id)
                    opened_contract = contract_id
                    return {
                        get_access_token = function()
                            return oauth_token_resp, nil
                        end,
                    }, nil
                end,
            }
            local seen_auth: string? = nil
            local svc = service.new({
                component = oauth_comp,
                http = {
                    request = function(_method, _url, opts)
                        seen_auth = opts.headers.Authorization
                        return { status_code = 200, body = json.encode({ id = "u1", mail = "ada@contoso.com" }) }
                    end,
                },
            })
            local res, err = svc.run("get_profile", {}, nil, false, nil)
            test.is_nil(err)
            test.is_true(res.success)
            test.eq(opened_contract, "kickside.oauth:oauth_connection_contract")
            test.eq(seen_auth, "Bearer oauth-tok-42")

            -- Expired OAuth token fails cleanly with needs_reauth.
            oauth_token_resp = { success = true, access_token = "old-tok", is_expired = true }
            local exp_res, exp_err = svc.run("get_profile", {}, "ms-oauth-1", false, nil)
            test.is_nil(exp_res)
            test.not_nil(exp_err)
            test.eq(exp_err:details().code, "needs_reauth")

            -- Multiple connections without explicit connection_id fail with ambiguity error.
            local multi_comp = {
                ACCESS = { READ = 1, WRITE = 2 },
                query = function()
                    return {
                        { component_id = "ms-1", meta = { provider = "microsoft", class = "connection" } },
                        { component_id = "ms-2", meta = { provider = "microsoft", class = "connection" } },
                    }
                end,
                get_runtime_context = function() return nil, "should not be called" end,
            }
            local multi_svc = service.new({ component = multi_comp })
            local m_res, m_err = multi_svc.run("get_profile", {}, nil, false, nil)
            test.is_nil(m_res)
            test.not_nil(m_err)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
