-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Mocked end-to-end tests for Entra ID OAuth caching, Bot Framework REST calls,
-- READ/WRITE access enforcement, and secret/token redaction.

local test = require("test")
local json = require("json")
local auth = require("auth")
local api = require("api")
local service = require("service")

local function with_mocks(cfg: any, auth_fn: (string, string, any) -> (any?, error?), api_fn: (string, string, any) -> (any?, error?), fn: ({ number }) -> ())
    local orig_cmp = service._component
    local orig_auth_http = auth._http
    local orig_api_http = api._http
    local seen_access: { number } = {}
    auth.clear_cache()
    service._component = {
        ACCESS = orig_cmp.ACCESS,
        get_runtime_context = function(_id: string, access: number)
            seen_access[#seen_access + 1] = access
            return cfg, nil
        end,
        list_runtime_context = function()
            return {}, nil
        end,
    }
    auth._http = { request = auth_fn }
    api._http = { request = api_fn }
    local ok, err = pcall(fn, seen_access)
    service._component = orig_cmp
    auth._http = orig_auth_http
    api._http = orig_api_http
    auth.clear_cache()
    if not ok then error(err) end
end

local function define_tests()
    test.describe("teams OAuth and REST service", function()
        test.it("fetches and caches Entra ID client-credentials OAuth tokens", function()
            local cfg = {
                tenant_id = "botframework.com",
                app_id = "app-id-1",
                app_secret = "stub-app-" .. "secret",
                service_url = "https://smba.trafficmanager.net/amer/",
            }
            local oauth_calls = 0
            local sent = {}
            with_mocks(cfg, function(method, url, _opts)
                oauth_calls = oauth_calls + 1
                test.eq(method, "POST")
                test.eq(url, "https://login.microsoftonline.com/botframework.com/oauth2/v2.0/token")
                return { status_code = 200, body = json.encode({ access_token = "stub-bearer-" .. "one", expires_in = 3600 }) }, nil
            end, function(method, url, opts)
                sent[#sent + 1] = { method = method, url = url, auth = opts.headers.Authorization, body = opts.body }
                return { status_code = 200, body = json.encode({ id = "msg-42" }) }, nil
            end, function(seen_access)
                local tc, tc_err = service.test_connection("conn-1")
                test.is_nil(tc_err)
                test.is_true(tc.success)
                test.eq(oauth_calls, 1)

                local s1, s1_err = service.send_message("conn-1", {
                    conversation_id = "19:chan@thread.tacv2",
                    text = "Hello Teams!",
                    reply_to_id = "root-1",
                })
                test.is_nil(s1_err)
                test.is_true(s1.success)
                test.eq(s1.message_id, "msg-42")
                -- Token served from cache (still 1 OAuth call)
                test.eq(oauth_calls, 1)
                test.eq(sent[1].method, "POST")
                test.eq(sent[1].auth, "Bearer stub-bearer-one")
                test.is_true(sent[1].url:find("/v3/conversations/19%3Achan%40thread.tacv2/activities/root-1", 1, true) ~= nil)

                local saw_write = false
                for _, m in ipairs(seen_access) do
                    if m == service._component.ACCESS.WRITE then saw_write = true end
                end
                test.is_true(saw_write)
            end)
        end)

        test.it("lists conversations, reads members, updates messages, and redacts leaked secrets", function()
            local app_sec = "stub-sec-" .. "alpha"
            local tok_val = "stub-tok-" .. "beta"
            local cfg = {
                tenant_id = "tenant-1",
                app_id = "app-1",
                app_secret = app_sec,
                service_url = "https://smba.trafficmanager.net/emea",
            }
            with_mocks(cfg, function()
                return { status_code = 200, body = json.encode({ access_token = tok_val, expires_in = 3600 }) }, nil
            end, function(method, url)
                if method == "GET" and url:find("/members", 1, true) then
                    return { status_code = 200, body = json.encode({ { id = "u1", name = "Alice" } }) }, nil
                elseif method == "GET" then
                    return { status_code = 200, body = json.encode({ conversations = { { id = "c1", name = "General", isGroup = true } }, continuationToken = "next-1" }) }, nil
                elseif method == "PUT" then
                    return { status_code = 500, body = "boom " .. tok_val .. " and " .. app_sec }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected" })
            end, function()
                local ls, ls_err = service.list_conversations("conn-1", {})
                test.is_nil(ls_err)
                test.eq(#ls.conversations, 1)
                test.eq(ls.next_cursor, "next-1")

                local rd, rd_err = service.read_conversation("conn-1", { conversation_id = "c1" })
                test.is_nil(rd_err)
                test.eq(#rd.members, 1)

                local up, up_err = service.update_message("conn-1", { conversation_id = "c1", message_id = "m1", text = "edited" })
                test.is_nil(up_err)
                test.is_false(up.success)
                test.eq(up.status_code, 500)
                test.contains(tostring(up.details), "boom")
                test.is_nil((tostring(up.details):find(tok_val, 1, true)))
                test.is_nil((tostring(up.details):find(app_sec, 1, true)))
                test.is_nil((tostring(up.error):find(tok_val, 1, true)))
                test.is_nil((tostring(up.error):find(app_sec, 1, true)))
                test.is_nil((tostring(up.error):find("boom", 1, true)))
            end)
        end)

        test.it("updates a long message and redacts secrets in transport errors", function()
            local app_sec = "stub-sec-" .. "alpha"
            local tok_val = "stub-tok-" .. "beta"
            local cfg = {
                tenant_id = "tenant-1",
                app_id = "app-1",
                app_secret = app_sec,
                service_url = "https://smba.trafficmanager.net/emea",
            }
            local api_calls = 0
            with_mocks(cfg, function()
                return { status_code = 200, body = json.encode({ access_token = tok_val, expires_in = 3600 }) }, nil
            end, function()
                api_calls = api_calls + 1
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "dial failed " .. tok_val .. " " .. app_sec })
            end, function()
                local _, long_err = service.update_message("conn-1", {
                    conversation_id = "c1",
                    message_id = "m1",
                    text = string.rep("x", api.MAX_MESSAGE_LENGTH + 1),
                })
                test.not_nil(long_err)
                test.eq(long_err:kind(), errors.UNAVAILABLE, "Teams decides the message size")
                test.eq(api_calls, 1)

                local _, t_err = service.update_message("conn-1", {
                    conversation_id = "c1",
                    message_id = "m1",
                    text = "ok",
                })
                test.not_nil(t_err)
                test.is_nil((tostring(t_err):find(tok_val, 1, true)))
                test.is_nil((tostring(t_err):find(app_sec, 1, true)))
                test.not_nil((tostring(t_err):find("[REDACTED]", 1, true)))
            end)
        end)

        test.it("blocks outbound calls to non-Bot-Framework or mismatched-origin service_url without fetching tokens", function()
            local cfg = {
                tenant_id = "botframework.com",
                app_id = "app-1",
                app_secret = "sec-1234",
                service_url = "https://smba.trafficmanager.net/amer",
            }
            local auth_calls = 0
            local api_calls = 0
            with_mocks(cfg, function()
                auth_calls = auth_calls + 1
                return { status_code = 200, body = json.encode({ access_token = "tok-1", expires_in = 3600 }) }, nil
            end, function()
                api_calls = api_calls + 1
                return { status_code = 200, body = "{}" }, nil
            end, function()
                for _, bad_url in ipairs({
                    "https://evil.example.com",
                    "https://example-customer.trafficmanager.net/amer",
                    "https://api.botframework.com/amer",
                }) do
                    local r1, e1 = service.read_conversation("conn-1", { conversation_id = "c1", service_url = bad_url })
                    test.is_nil(r1, bad_url)
                    test.not_nil(e1, bad_url)
                    test.eq(e1:kind(), errors.INVALID)

                    local r2, e2 = service.send_message("conn-1", { conversation_id = "c1", text = "hi", service_url = bad_url })
                    test.is_nil(r2, bad_url)
                    test.not_nil(e2, bad_url)
                    test.eq(e2:kind(), errors.INVALID)

                    local r3, e3 = service.update_message("conn-1", { conversation_id = "c1", message_id = "m1", text = "hi", service_url = bad_url })
                    test.is_nil(r3, bad_url)
                    test.not_nil(e3, bad_url)
                    test.eq(e3:kind(), errors.INVALID)
                end
                test.eq(auth_calls, 0)
                test.eq(api_calls, 0)
            end)
        end)

        test.it("rejects HTTP 3xx and cross-origin redirected responses from Bot Framework API", function()
            local cfg = {
                tenant_id = "botframework.com",
                app_id = "app-1",
                app_secret = "sec-1234",
                service_url = "https://smba.trafficmanager.net/amer",
            }
            with_mocks(cfg, function()
                return { status_code = 200, body = json.encode({ access_token = "tok-1", expires_in = 3600 }) }, nil
            end, function()
                return { status_code = 302, body = "" }, nil
            end, function()
                local res, err = service.list_conversations("conn-1", {})
                test.is_nil(res)
                test.not_nil(err)
                test.eq(err:kind(), errors.PERMISSION_DENIED)
            end)
            with_mocks(cfg, function()
                return { status_code = 200, body = json.encode({ access_token = "tok-1", expires_in = 3600 }) }, nil
            end, function()
                return { status_code = 200, url = "https://evil.example.com/steal", body = "{}" }, nil
            end, function()
                local res, err = service.list_conversations("conn-1", {})
                test.is_nil(res)
                test.not_nil(err)
                test.eq(err:kind(), errors.PERMISSION_DENIED)
            end)
        end)

        test.it("rejects duplicate Teams app_id with HTTP 409 CONFLICT across paginated connections", function()
            local cfg = {
                tenant_id = "botframework.com",
                app_id = "App-Dup-1",
                app_secret = "sec-1234",
                service_url = "https://smba.trafficmanager.net/amer",
            }
            local auth_calls = 0
            local pages_seen = 0
            with_mocks(cfg, function()
                auth_calls = auth_calls + 1
                return { status_code = 200, body = json.encode({ access_token = "tok-1", expires_in = 3600 }) }, nil
            end, function()
                return { status_code = 200, body = "{}" }, nil
            end, function()
                service._component.list_runtime_context = function(filter: any)
                    pages_seen = pages_seen + 1
                    test.eq(filter.order_by.field, "component_id")
                    test.eq(filter.order_by.direction, "ASC")
                    local rows: { any } = {}
                    if not filter.after_component_id then
                        for i = 1, 100 do
                            rows[#rows + 1] = {
                                component_id = string.format("conn-%03d", i),
                                private_context = { app_id = "unique-" .. tostring(i) },
                            }
                        end
                    else
                        test.eq(filter.after_component_id, "conn-100")
                        rows[1] = {
                            component_id = "conn-101",
                            private_context = { app_id = "app-dup-1" },
                        }
                    end
                    return rows, nil
                end

                local tc, tc_err = service.test_connection("conn-new")
                test.is_nil(tc)
                test.not_nil(tc_err)
                test.is_true(errors.is(tc_err, errors.CONFLICT))
                test.eq(tc_err:details().status_code, 409)
                test.eq(pages_seen, 2)
                test.eq(auth_calls, 0)
            end)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
