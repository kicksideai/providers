-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive unit & service tests for kickside.twilio.client (api + service):
-- Auth Token vs API Key SID+Secret Basic Auth, test_connection, discover_resources
-- with discovery_envelope.build, all 7 read ops, all 4 write ops, E.164 recipient
-- allowlists, OTP code redaction, redirect/cross-origin/malformed-JSON/5xx guards,
-- and capacity_http 429 + Retry-After handling.

local test = require("test")
local base64 = require("base64")
local json = require("json")
local uuid = require("uuid")
local component = require("component")
local api = require("api")
local service = require("service")
local url_guard = require("url_guard")
local capacity_http = require("capacity_http")
local discovery_envelope = require("discovery_envelope")

local TEST_ACCT = "AC" .. string.rep("1234", 8)
local TEST_SK = "SK" .. string.rep("abcd", 8)
local TEST_SM = "SM" .. string.rep("5678", 8)
local TEST_CA = "CA" .. string.rep("90ab", 8)
local TEST_MG = "MG" .. string.rep("cdef", 8)
local TEST_VA = "VA" .. string.rep("2468", 8)
local TEST_PN = "PN" .. string.rep("1357", 8)

local function stub_capacity()
    return capacity_http.new({
        owner = {
            invoke = function(_cid: any, op: any) return op() end,
            record = function() return true, nil end,
        },
    })
end

local function mock_component_with(cfg: { [string]: any })
    return {
        ACCESS = { READ = 1, WRITE = 2 },
        get_runtime_context = function(_id: string, _mask: number)
            return cfg, nil
        end,
    }
end

local function define_tests()
    test.describe("twilio api and service", function()
        test.it("authenticates via Account SID + Auth Token OR API Key SID + Secret and validates test_connection", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            local saved_ep = url_guard._endpoints
            url_guard._endpoints = nil
            api._capacity = stub_capacity()

            -- 1. API Key SID + Secret Basic Auth
            local seen_auth = ""
            service._component = mock_component_with({
                account_sid = TEST_ACCT,
                api_key_sid = TEST_SK,
                api_key_secret = "demo-api-key-secret",
                access_mode = "read_only",
            })
            api._http = {
                request = function(method: string, url: string, opts: any)
                    seen_auth = opts.headers["Authorization"]
                    test.eq(method, "GET")
                    test.eq(opts.max_response_body, 10 * 1024 * 1024)
                    if seen_auth == "Basic " .. base64.encode(TEST_ACCT .. ":demo-auth-token") then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({ sid = TEST_ACCT, friendly_name = "Acme Prod", status = "active", type = "Full" }),
                        }, nil
                    end
                    -- Standard API keys are refused the /Accounts resource.
                    if url ~= "https://api.twilio.com/2010-04-01/Accounts/" .. TEST_ACCT .. "/Messages.json?PageSize=1" then
                        return { status_code = 401, url = url, body = '{"code":20003,"message":"Authenticate","status":401}' }, nil
                    end
                    return { status_code = 200, url = url, body = '{"messages":[],"page_size":1,"next_page_uri":null}' }, nil
                end,
            }
            local tc, tc_err = service.test_connection("c1")
            test.is_nil(tc_err)
            test.is_true(tc.success)
            test.eq(tc.details.account_sid, TEST_ACCT)
            test.eq(tc.details.auth_method, "api_key")
            test.eq(seen_auth, "Basic " .. base64.encode(TEST_SK .. ":demo-api-key-secret"))

            -- 2. Account SID + Auth Token Basic Auth
            service._component = mock_component_with({
                account_sid = TEST_ACCT,
                auth_token = "demo-auth-token",
                access_mode = "read_only",
            })
            local tc2, tc2_err = service.test_connection("c1")
            test.is_nil(tc2_err)
            test.is_true(tc2.success)
            test.eq(tc2.details.auth_method, "auth_token")
            test.eq(seen_auth, "Basic " .. base64.encode(TEST_ACCT .. ":demo-auth-token"))

            -- 3. Stray api_key_secret without api_key_sid fails closed
            service._component = mock_component_with({
                account_sid = TEST_ACCT,
                auth_token = "demo-auth-token",
                api_key_secret = "stray-secret",
            })
            local _, stray_err = service.test_connection("c1")
            test.not_nil(stray_err)
            test.is_true(errors.is(stray_err, errors.INVALID))

            -- 4. Closed account fails test_connection
            service._component = mock_component_with({
                account_sid = TEST_ACCT,
                auth_token = "demo-auth-token",
            })
            api._http = {
                request = function(_m: string, url: string)
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({ sid = TEST_ACCT, status = "closed" }),
                    }, nil
                end,
            }
            local tc_closed, c_err = service.test_connection("c1")
            test.is_nil(c_err)
            test.is_false(tc_closed.success)

            -- 5. Mismatched Account SID fails test_connection
            api._http = {
                request = function(_m: string, url: string)
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({ sid = "AC" .. string.rep("ffff", 8), status = "active" }),
                    }, nil
                end,
            }
            local tc_mis, m_err = service.test_connection("c1")
            test.is_nil(m_err)
            test.is_false(tc_mis.success)

            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
            url_guard._endpoints = saved_ep
        end)

        test.it("discovers Incoming Phone Numbers and Verify v2 Services with selectable=true, pagination, and error propagation", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            local saved_ep = url_guard._endpoints
            url_guard._endpoints = nil
            api._capacity = stub_capacity()

            service._component = mock_component_with({
                account_sid = TEST_ACCT,
                auth_token = "demo-auth-token",
                access_mode = "read_write",
            })

            api._http = {
                request = function(_m: string, url: string)
                    if url:find("IncomingPhoneNumbers.json", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                incoming_phone_numbers = {
                                    {
                                        sid = TEST_PN,
                                        phone_number = "+14155552671",
                                        friendly_name = "Support Line",
                                        capabilities = { sms = true, mms = true, voice = true },
                                    },
                                },
                            }),
                        }, nil
                    elseif url:find("verify.twilio.com/v2/Services", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                services = {
                                    {
                                        sid = TEST_VA,
                                        friendly_name = "Login OTP",
                                        code_length = 6,
                                        lookup_enabled = true,
                                    },
                                },
                            }),
                        }, nil
                    end
                    return { status_code = 404, url = url, body = "{}" }, nil
                end,
            }

            -- Page 1 (limit=1)
            local p1, p1_err = service.discover_resources("c1", { limit = 1 })
            test.is_nil(p1_err)
            test.is_true(p1.success)
            test.eq(#p1.resources, 1)
            test.eq(p1.resources[1].type, "twilio_phone_number")
            test.is_true(p1.resources[1].selectable)
            test.eq(p1.next_cursor, "o=1")

            -- Validates cleanly with platform discovery_envelope.build
            local env = discovery_envelope.build("c1", p1)
            test.is_true(env.success)
            test.eq(#env.items, 1)
            test.is_true(env.items[1].selectable)
            test.eq(env.next_cursor, "o=1")

            -- Page 2
            local p2, p2_err = service.discover_resources("c1", { limit = 1, cursor = p1.next_cursor })
            test.is_nil(p2_err)
            test.is_true(p2.success)
            test.eq(#p2.resources, 1)
            test.eq(p2.resources[1].type, "twilio_verify_service")
            test.is_true(p2.resources[1].selectable)
            test.is_nil(p2.next_cursor)

            -- Auth failure propagates cleanly
            api._http = {
                request = function(_m: string, url: string)
                    return { status_code = 401, url = url, body = '{"code":20003,"message":"Authenticate"}' }, nil
                end,
            }
            local d_fail, df_err = service.discover_resources("c1", {})
            test.is_nil(df_err)
            test.is_false(d_fail.success)
            test.is_true(tostring(d_fail.error):find("401", 1, true) ~= nil)

            -- Partial 403 on Verify Services MUST propagate cleanly (never silently swallowed!)
            api._http = {
                request = function(_m: string, url: string)
                    if url:find("IncomingPhoneNumbers.json", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({ incoming_phone_numbers = { { sid = TEST_PN, phone_number = "+14155552671" } } }),
                        }, nil
                    end
                    return { status_code = 403, url = url, body = '{"code":20003,"message":"Forbidden Verify"}' }, nil
                end,
            }
            local d_partial_403, dp_err = service.discover_resources("c1", {})
            test.is_nil(dp_err)
            test.is_false(d_partial_403.success)
            test.is_true(tostring(d_partial_403.error):find("403", 1, true) ~= nil)

            -- Multi-page Twilio pagination > 100 items (120 phone numbers across 2 pages + 2 Verify pages)
            local pn_page1 = {}
            for i = 1, 100 do
                pn_page1[i] = { sid = string.format("PN%032x", i), phone_number = string.format("+1415555%04d", i), friendly_name = "Num " .. tostring(i) }
            end
            local pn_page2 = {}
            for i = 101, 120 do
                pn_page2[#pn_page2 + 1] = { sid = string.format("PN%032x", i), phone_number = string.format("+1415555%04d", i), friendly_name = "Num " .. tostring(i) }
            end
            api._http = {
                request = function(_m: string, url: string)
                    if url:find("IncomingPhoneNumbers.json", 1, true) then
                        if url:find("Page=1", 1, true) then
                            return { status_code = 200, url = url, body = json.encode({ incoming_phone_numbers = pn_page2, next_page_uri = nil }) }, nil
                        end
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                incoming_phone_numbers = pn_page1,
                                next_page_uri = "/2010-04-01/Accounts/" .. TEST_ACCT .. "/IncomingPhoneNumbers.json?PageSize=100&Page=1",
                            }),
                        }, nil
                    elseif url:find("/v2/Services", 1, true) then
                        if url:find("Page=1", 1, true) then
                            return {
                                status_code = 200,
                                url = url,
                                body = json.encode({
                                    services = { { sid = "VA" .. string.rep("0002", 8), friendly_name = "Verify 2" } },
                                    meta = { next_page_url = nil },
                                }),
                            }, nil
                        end
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                services = { { sid = "VA" .. string.rep("0001", 8), friendly_name = "Verify 1" } },
                                meta = { next_page_url = "https://verify.twilio.com/v2/Services?PageSize=100&Page=1" },
                            }),
                        }, nil
                    end
                    return { status_code = 404, url = url, body = "{}" }, nil
                end,
            }
            local big_disc, bd_err = service.discover_resources("c1", { limit = 500 })
            test.is_nil(bd_err)
            test.is_true(big_disc.success)
            test.eq(#big_disc.resources, 122)
            test.is_nil(big_disc.next_cursor)

            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
            url_guard._endpoints = saved_ep
        end)

        test.it("enforces read_write mode, recipient allowlists, OTP redaction, and executes all read & write ops", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            local saved_ep = url_guard._endpoints
            url_guard._endpoints = nil
            api._capacity = stub_capacity()

            service._component = mock_component_with({
                account_sid = TEST_ACCT,
                auth_token = "demo-auth-token",
                from_number = "+14155550100",
                verify_service_sid = TEST_VA,
                access_mode = "read_write",
                allowed_recipient_prefixes = "+1415, +4420",
            })

            local calls: { any } = {}
            api._http = {
                request = function(method: string, url: string, opts: any)
                    calls[#calls + 1] = { method = method, url = url, opts = opts }
                    if url:find("/Messages.json", 1, true) and method == "POST" then
                        return {
                            status_code = 201,
                            url = url,
                            body = json.encode({
                                sid = TEST_SM,
                                account_sid = TEST_ACCT,
                                to = "+14155552671",
                                from = "+14155550100",
                                body = "Hello Twilio",
                                status = "queued",
                            }),
                        }, nil
                    elseif url:find("/Messages/" .. TEST_SM .. ".json", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({ sid = TEST_SM, account_sid = TEST_ACCT, status = "delivered" }),
                        }, nil
                    elseif url:find("/Verifications", 1, true) then
                        return {
                            status_code = 201,
                            url = url,
                            body = json.encode({
                                sid = "VE" .. string.rep("aa11", 8),
                                service_sid = TEST_VA,
                                to = "+14155552671",
                                channel = "sms",
                                status = "pending",
                                valid = false,
                            }),
                        }, nil
                    elseif url:find("/VerificationCheck", 1, true) then
                        return {
                            status_code = 400,
                            url = url,
                            body = '{"code":60200,"message":"Invalid Code 987654 for +14155552671"}',
                        }, nil
                    elseif url:find("/Calls/" .. TEST_CA .. ".json", 1, true) and method == "POST" then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                sid = TEST_CA,
                                account_sid = TEST_ACCT,
                                status = "canceled",
                            }),
                        }, nil
                    elseif url:find("/Calls/" .. TEST_CA .. ".json", 1, true) and method == "GET" then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({ sid = TEST_CA, account_sid = TEST_ACCT, status = "ringing" }),
                        }, nil
                    end
                    return { status_code = 404, url = url, body = "{}" }, nil
                end,
            }

            -- send_sms allowed recipient succeeds with form-encoded body
            local sms, sms_err = service.send_sms("c1", {
                to = "+14155552671",
                body = "Hello Twilio",
                status_callback = "https://hooks.example.com/twilio/cb",
                confirm = true,
            })
            test.is_nil(sms_err)
            test.is_true(sms.success)
            test.eq(sms.message.sid, TEST_SM)
            test.eq(calls[1].opts.headers["Content-Type"], "application/x-www-form-urlencoded")
            test.is_true(calls[1].opts.body:find("To=%2B14155552671", 1, true) ~= nil)
            test.is_true(calls[1].opts.body:find("From=%2B14155550100", 1, true) ~= nil)

            -- send_sms disallowed recipient prefix refused with PERMISSION_DENIED
            local _, dis_err = service.send_sms("c1", {
                to = "+12125550199",
                body = "Blocked",
                confirm = true,
            })
            test.not_nil(dis_err)
            test.is_true(errors.is(dis_err, errors.PERMISSION_DENIED))

            -- send_sms body > 1600 rejected
            local _, big_err = service.send_sms("c1", {
                to = "+14155552671",
                body = string.rep("x", 1601),
                confirm = true,
            })
            test.not_nil(big_err)
            test.is_true(errors.is(big_err, errors.INVALID))

            -- send_sms private status_callback rejected
            local _, cb_err = service.send_sms("c1", {
                to = "+14155552671",
                body = "Hi",
                status_callback = "https://127.0.0.1/internal",
                confirm = true,
            })
            test.not_nil(cb_err)
            test.is_true(errors.is(cb_err, errors.INVALID))

            -- send_sms with both from and messaging_service_sid rejected
            local _, both_err = service.send_sms("c1", {
                to = "+14155552671",
                body = "Hi",
                from = "+14155550100",
                messaging_service_sid = TEST_MG,
                confirm = true,
            })
            test.not_nil(both_err)
            test.is_true(errors.is(both_err, errors.INVALID))

            -- start_verification SMS succeeds; email channel fails closed while E.164 allowlist is active
            local ver, ver_err = service.start_verification("c1", {
                to = "+14155552671",
                channel = "sms",
                confirm = true,
            })
            test.is_nil(ver_err)
            test.is_true(ver.success)
            test.eq(ver.verification.status, "pending")

            local _, email_denied = service.start_verification("c1", {
                to = "alice@example.com",
                channel = "email",
                confirm = true,
            })
            test.not_nil(email_denied)
            test.is_true(errors.is(email_denied, errors.PERMISSION_DENIED))

            -- check_verification redacts OTP code from upstream error message & details!
            local chk, chk_err = service.check_verification("c1", {
                to = "+14155552671",
                code = "987654",
                confirm = true,
            })
            test.is_nil(chk_err)
            test.is_false(chk.success)
            test.is_true(tostring(chk.error):find("987654", 1, true) == nil, "OTP code leaked in error: " .. tostring(chk.error))
            test.is_true(tostring(chk.details):find("987654", 1, true) == nil, "OTP code leaked in details: " .. tostring(chk.details))

            -- cancel_call succeeds
            local can, can_err = service.cancel_call("c1", {
                call_sid = TEST_CA,
                status = "canceled",
                confirm = true,
            })
            test.is_nil(can_err)
            test.is_true(can.success)
            test.eq(can.call.status, "canceled")

            -- get_message & get_call reads succeed
            local gm = assert(service.get_message("c1", { message_sid = TEST_SM }))
            test.is_true(gm.success)
            test.eq(gm.message.status, "delivered")

            local gc = assert(service.get_call("c1", { call_sid = TEST_CA }))
            test.is_true(gc.success)
            test.eq(gc.call.status, "ringing")

            -- Non-string filter/sender/status overrides MUST fail closed with errors.INVALID (never silently dropped)
            local _, ns_to = service.list_messages("c1", { to = 12345 })
            test.is_true(errors.is(ns_to, errors.INVALID))
            local _, ns_st = service.list_calls("c1", { status = true })
            test.is_true(errors.is(ns_st, errors.INVALID))
            local _, ns_fn = service.list_phone_numbers("c1", { friendly_name = 999 })
            test.is_true(errors.is(ns_fn, errors.INVALID))
            local _, ns_from = service.send_sms("c1", { to = "+14155552671", body = "Hi", from = 12345, confirm = true })
            test.is_true(errors.is(ns_from, errors.INVALID))
            local _, ns_cb = service.send_sms("c1", { to = "+14155552671", body = "Hi", status_callback = 12345, confirm = true })
            test.is_true(errors.is(ns_cb, errors.INVALID))
            local _, ns_cc = service.cancel_call("c1", { call_sid = TEST_CA, status = 123, confirm = true })
            test.is_true(errors.is(ns_cc, errors.INVALID))
            local _, ns_disc = service.discover_resources("c1", { type = 42 })
            test.is_true(errors.is(ns_disc, errors.INVALID))

            -- Exact wire query string verification for Twilio date filters (DateSent>= -> DateSent%3E=, NEVER DateSent%3E%3D=)
            local wire_urls: { string } = {}
            api._http = {
                request = function(_m: string, url: string)
                    wire_urls[#wire_urls + 1] = url
                    if url:find("/Messages.json", 1, true) then
                        return { status_code = 200, url = url, body = '{"messages":[]}' }, nil
                    elseif url:find("/Calls.json", 1, true) then
                        return { status_code = 200, url = url, body = '{"calls":[]}' }, nil
                    elseif url:find("/IncomingPhoneNumbers.json", 1, true) then
                        return { status_code = 200, url = url, body = '{"incoming_phone_numbers":[]}' }, nil
                    elseif url:find("/v2/Services", 1, true) then
                        return { status_code = 200, url = url, body = '{"services":[]}' }, nil
                    end
                    return { status_code = 404, url = url, body = "{}" }, nil
                end,
            }
            assert(service.list_messages("c1", { date_sent_after = "2026-12-28", date_sent_before = "2026-12-29" }))
            test.is_true(wire_urls[1]:find("DateSent%3E=2026-12-28", 1, true) ~= nil, wire_urls[1])
            test.is_true(wire_urls[1]:find("DateSent%3C=2026-12-29", 1, true) ~= nil, wire_urls[1])
            test.is_true(wire_urls[1]:find("DateSent%3E%3D=", 1, true) == nil)
            test.is_true(wire_urls[1]:find("DateSent%3C%3D=", 1, true) == nil)

            assert(service.list_calls("c1", { start_time_after = "2026-12-28T00:00:00Z", start_time_before = "2026-12-29T00:00:00Z" }))
            test.is_true(wire_urls[2]:find("StartTime%3E=2026-12-28", 1, true) ~= nil, wire_urls[2])
            test.is_true(wire_urls[2]:find("StartTime%3C=2026-12-29", 1, true) ~= nil, wire_urls[2])
            test.is_true(wire_urls[2]:find("StartTime%3E%3D=", 1, true) == nil)
            test.is_true(wire_urls[2]:find("StartTime%3C%3D=", 1, true) == nil)

            -- Pagination cursors on list_phone_numbers (next_page_uri) & list_verify_services (next_page_url)
            local pn_cursor = "/2010-04-01/Accounts/" .. TEST_ACCT .. "/IncomingPhoneNumbers.json?PageSize=50&Page=1"
            assert(service.list_phone_numbers("c1", { next_page_uri = pn_cursor }))
            test.eq(wire_urls[3], "https://api.twilio.com" .. pn_cursor)
            local _, bad_pn_cur = service.list_phone_numbers("c1", { next_page_uri = "/2010-04-01/Accounts/" .. TEST_ACCT .. "/Messages.json?Page=1" })
            test.is_true(errors.is(bad_pn_cur, errors.INVALID))

            local ver_cursor = "https://verify.twilio.com/v2/Services?PageSize=50&Page=1"
            assert(service.list_verify_services("c1", { next_page_url = ver_cursor }))
            test.eq(wire_urls[4], ver_cursor)
            local _, bad_ver_cur = service.list_verify_services("c1", { next_page_url = "https://evil.example.com/v2/Services?Page=1" })
            test.is_true(errors.is(bad_ver_cur, errors.INVALID))

            -- Malformed non-string next_page_uri in API response fails closed with invalid_response
            api._http = {
                request = function(_m: string, url: string)
                    return { status_code = 200, url = url, body = '{"messages":[],"next_page_uri":12345}' }, nil
                end,
            }
            local bad_npu, bnp_err = service.list_messages("c1", {})
            test.is_nil(bnp_err)
            test.is_false(bad_npu.success)
            test.eq(bad_npu.error_kind, "invalid_response")

            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
            url_guard._endpoints = saved_ep
        end)

        test.it("rejects redirects, cross-origin response.url, malformed 2xx JSON, suppresses 5xx bodies, and handles 429 Retry-After", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            local saved_ep = url_guard._endpoints
            url_guard._endpoints = nil
            api._capacity = stub_capacity()

            service._component = mock_component_with({
                account_sid = TEST_ACCT,
                auth_token = "secret-tok-777",
                access_mode = "read_only",
            })

            -- 1. Cross-origin response.url rejected
            api._http = {
                request = function()
                    return { status_code = 200, url = "https://evil.example.com/2010-04-01/x", body = "{}" }, nil
                end,
            }
            local _, xorig_err = service.get_account("c1")
            test.not_nil(xorig_err)
            test.is_true(errors.is(xorig_err, errors.PERMISSION_DENIED))

            -- 2. Missing response.url rejected
            api._http = {
                request = function()
                    return { status_code = 200, url = "", body = "{}" }, nil
                end,
            }
            local _, no_url_err = service.get_account("c1")
            test.not_nil(no_url_err)
            test.is_true(errors.is(no_url_err, errors.PERMISSION_DENIED))

            -- 3. 3xx redirect rejected
            api._http = {
                request = function(_m: string, url: string)
                    return { status_code = 302, url = url, body = "" }, nil
                end,
            }
            local _, redir_err = service.get_account("c1")
            test.not_nil(redir_err)
            test.is_true(errors.is(redir_err, errors.PERMISSION_DENIED))

            -- 4. Malformed 2xx JSON fails closed
            api._http = {
                request = function(_m: string, url: string)
                    return { status_code = 200, url = url, body = "<html>not json</html>" }, nil
                end,
            }
            local bad2xx, b2_err = service.get_account("c1")
            test.is_nil(b2_err)
            test.is_false(bad2xx.success)
            test.eq(bad2xx.error_kind, "invalid_response")

            -- 5. 5xx body completely suppressed
            api._http = {
                request = function(_m: string, url: string)
                    return { status_code = 502, url = url, body = "INTERNAL STACK TRACE secret-tok-777" }, nil
                end,
            }
            local res502, err502 = service.get_account("c1")
            test.is_nil(err502)
            test.is_false(res502.success)
            test.eq(res502.details, "[REDACTED 5xx response body]")
            test.is_true(tostring(res502.error):find("STACK TRACE", 1, true) == nil)
            test.is_true(tostring(res502.error):find("secret-tok-777", 1, true) == nil)

            -- 6. 429 Retry-After parsing (numeric + invalid fallback via pcall)
            api._http = {
                request = function(_m: string, url: string)
                    return {
                        status_code = 429,
                        url = url,
                        headers = { ["Retry-After"] = "7" },
                        body = '{"code":20429,"message":"Too Many Requests"}',
                    }, nil
                end,
            }
            local res429, err429 = service.get_account("c1")
            test.is_nil(err429)
            test.is_false(res429.success)
            test.eq(res429.error_kind, "rate_limited")
            test.eq(res429.retry_after_ms, 7000)

            test.eq(api.parse_retry_after_ms({ ["Retry-After"] = "not-a-date" }), 1000)

            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
            url_guard._endpoints = saved_ep
        end)

        test.it("exercises real capacity_http.wrap end-to-end (429 records floor -> subsequent call returns connection_capacity_wait without hitting HTTP)", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            local saved_ep = url_guard._endpoints
            url_guard._endpoints = nil
            api._capacity = nil -- use real capacity_http.wrap!
            service._component = component

            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            test.is_true(svc:register({
                component_id = conn_id,
                impl_id = "kickside.twilio.connection:connection",
                meta = { class = "connection", provider = "twilio", title = "Capacity Test Twilio" },
                private_context = {
                    account_sid = TEST_ACCT,
                    auth_token = "demo-cap-token",
                    access_mode = "read_only",
                },
            }).success)

            local http_hits = 0
            api._http = {
                request = function(_m: string, url: string)
                    http_hits = http_hits + 1
                    return {
                        status_code = 429,
                        url = url,
                        headers = { ["Retry-After"] = "10" },
                        body = '{"code":20429,"message":"Too Many Requests"}',
                    }, nil
                end,
            }

            -- First call hits HTTP 429 and records retry floor on the live component
            local first_res, first_err = service.get_account(conn_id)
            test.is_nil(first_err)
            test.is_false(first_res.success)
            test.eq(first_res.error_kind, "rate_limited")
            test.eq(http_hits, 1)

            -- Immediate second call is blocked by real capacity_http.wrap WITHOUT hitting HTTP!
            local second_res, second_err = service.get_account(conn_id)
            test.is_nil(second_res)
            test.not_nil(second_err)
            test.eq(http_hits, 1)
            test.is_true(errors.is(second_err, errors.RATE_LIMITED))
            local det = (second_err :: any):details()
            test.eq(det.code, "connection_capacity_wait")
            test.eq(det.scope, "capacity")
            test.is_true(type(det.retry_at_ms) == "number" and det.retry_at_ms > 0)

            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
            url_guard._endpoints = saved_ep
        end)
        test.it("counts the SMS body limit in characters and reports a write that may have happened as non-retryable", function()
            local saved_http, saved_cap, saved_cmp, saved_ep = api._http, api._capacity, service._component, url_guard._endpoints
            url_guard._endpoints = nil
            api._capacity = stub_capacity()
            local cfg = {
                account_sid = TEST_ACCT,
                auth_token = "demo-auth-token",
                access_mode = "read_write",
                from_number = "+14155550100",
            }
            service._component = mock_component_with(cfg)
            local function answer(status: number?, body: string?)
                api._http = {
                    request = function(_m: string, url: string)
                        if not status then
                            return nil, errors.new({ kind = errors.TIMEOUT, message = "request timed out" })
                        end
                        return { status_code = status, url = url, body = body }, nil
                    end,
                }
            end
            local function send(body: string): (any, any)
                return service.send_sms("c1", { to = "+14155550199", body = body, confirm = true })
            end

            answer(201, json.encode({ sid = TEST_SM, status = "queued" }))
            local sent, sent_err = send(string.rep("é", 1600))
            local _, long_err = send(string.rep("é", 1601))

            local conn = { account_sid = TEST_ACCT, auth_token = "demo-auth-token", auth_method = "auth_token" }
            answer(nil, nil)
            local _, post_err = api.send_sms(conn, { { "To", "+14155550199" } })
            local _, get_err = api.get_account(conn)
            answer(502, "")
            local bad_gateway = send("hi")
            answer(201, "")
            local empty = send("hi")
            answer(201, "{}")
            local shapeless = send("hi")
            api._http, api._capacity, service._component, url_guard._endpoints = saved_http, saved_cap, saved_cmp, saved_ep

            test.is_nil(sent_err)
            test.is_true(sent.success)
            test.is_true(errors.is(long_err, errors.INVALID))
            test.eq(post_err:retryable(), false)
            test.eq(get_err:retryable(), true)
            test.eq(bad_gateway.retryable, false)
            test.eq(empty.retryable, false)
            test.eq(shapeless.retryable, false)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
