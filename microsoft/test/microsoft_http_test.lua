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
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
