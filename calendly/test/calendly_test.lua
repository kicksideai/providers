-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Transport and service tests for kickside/calendly:
--   - Fail-closed reply.url (missing, empty, whitespace, cross-origin, path mismatch) & 3xx refusal
--   - 5xx complete body suppression & malformed 2xx JSON fail-closed
--   - Retry-After & X-RateLimit-Reset parsing (delta + Unix epoch)
--   - Single 401 OAuth refresh retry (rejected_access_token)
--   - Manual PAT corrupted/whitespace access_token fail-closed (NEVER falls through to OAuth)
--   - OAuth opened:get_info({}) verification (provider mismatch, needs_reauth, disabled, transient errors)
--   - test_connection omits webhook_configured on OAuth connections
--   - discover_resources pagination + preserving non-retryable 401/403/404 errors
--   - All 8 read operations + 3 write operations + allowed_invitee_domains enforcement.

local test = require("test")
local funcs = require("funcs")
local json = require("json")
local api = require("api")
local service = require("service")
local pull_core = require("pull_core")

local function with_mocks(http_fn: any, comp_mock: any, contract_mock: any, fn: () -> ())
    local orig_http = api._http
    local orig_req = api._request
    local orig_comp = service._component
    local orig_contract = service._contract
    if http_fn then api._http = { request = http_fn } end
    if comp_mock then
        service._component = comp_mock
        api._request = api._send_raw
    end
    if contract_mock then service._contract = contract_mock end
    local ok, err = pcall(fn)
    api._http = orig_http
    api._request = orig_req
    service._component = orig_comp
    service._contract = orig_contract
    if not ok then error(err) end
end

local function make_comp_mock(rctx: any, open_fn: any?)
    return {
        ACCESS = { READ = 1, WRITE = 2 },
        get_runtime_context = function(_id: string, _mask: number)
            return rctx, nil
        end,
        open = open_fn,
    }
end

local function make_settings_contract_mock(values: { [string]: any })
    return {
        get = function(_id: string)
            return {
                open = function(_self: any)
                    return {
                        get_namespace = function(_s: any, _args: any)
                            return { success = true, values = values }, nil
                        end,
                    }, nil
                end,
            }, nil
        end,
    }
end

local function define_tests()
    test.describe("calendly transport and service behavior", function()
        test.it("fails closed on missing/empty/whitespace/cross-origin/path-changed reply.url and 3xx redirects", function()
            local conn = { access_token = "cal-pat-123", timeout_seconds = 30 }

            local bad_replies = {
                { status_code = 200, body = '{"resource":{}}' },
                { status_code = 200, url = "", body = '{"resource":{}}' },
                { status_code = 200, url = "   ", body = '{"resource":{}}' },
                { status_code = 200, url = "https://evil.example.com/users/me", body = '{"resource":{}}' },
                { status_code = 200, url = "https://api.calendly.com/other/path", body = '{"resource":{}}' },
                { status_code = 302, url = "https://api.calendly.com/users/me", body = "" },
            }
            for idx, rep in ipairs(bad_replies) do
                with_mocks(function() return rep, nil end, nil, nil, function()
                    local res, err = api.get_current_user(conn)
                    test.is_nil(res, "case " .. tostring(idx) .. " must fail")
                    test.is_true(errors.is(err, errors.PERMISSION_DENIED), "case " .. tostring(idx) .. " must return PERMISSION_DENIED")
                end)
            end
        end)

        test.it("suppresses 5xx bodies completely, fails closed on malformed 2xx JSON, and honors Retry-After / X-RateLimit-Reset", function()
            local conn = { access_token = "cal-pat-secret-999", timeout_seconds = 30 }

            with_mocks(function(_m: string, url: string)
                return { status_code = 502, url = url, body = "<html>Internal Secret Stacktrace cal-pat-secret-999</html>" }, nil
            end, nil, nil, function()
                local res, err = api.get_current_user(conn)
                test.is_nil(err)
                test.is_false(res.success)
                test.eq(res.status_code, 502)
                test.is_true(res.retryable)
                test.is_true(tostring(res.error):find("Stacktrace", 1, true) == nil)
                test.is_true(tostring(res.details):find("Stacktrace", 1, true) == nil)
                test.eq(res.details, "[REDACTED 5xx response body]")
            end)

            for _, bad_body in ipairs({ "", "   ", "[1,2,3]", "{broken-json" }) do
                with_mocks(function(_m: string, url: string)
                    return { status_code = 200, url = url, body = bad_body }, nil
                end, nil, nil, function()
                    local res, err = api.get_current_user(conn)
                    test.is_nil(err)
                    test.is_false(res.success)
                    test.eq(res.error_kind, "invalid_response")
                    test.is_true(res.retryable)
                end)
            end

            -- Retry-After and X-RateLimit-Reset (delta & Unix epoch), including malformed Retry-After fallback
            test.eq(api.parse_retry_after_ms({ ["Retry-After"] = "7" }), 7000)
            test.eq(api.parse_retry_after_ms({ ["X-RateLimit-Reset"] = "12" }), 12000)
            test.eq(api.parse_retry_after_ms({ ["X-RateLimit-Reset"] = "1800000015" }, 1800000000), 15000)
            test.eq(api.parse_retry_after_ms({ ["Retry-After"] = "not-a-valid-date", ["X-RateLimit-Reset"] = "14" }), 14000)
            test.eq(api.parse_retry_after_ms({ ["Retry-After"] = "not-a-valid-date" }), api.DEFAULT_RATE_LIMIT_MS)

            with_mocks(function(_m: string, url: string)
                return {
                    status_code = 429,
                    url = url,
                    headers = { ["X-RateLimit-Reset"] = "9" },
                    body = '{"title":"Too Many Requests","message":"Rate limit exceeded"}',
                }, nil
            end, nil, nil, function()
                local res, err = api.get_current_user(conn)
                test.is_nil(err)
                test.is_false(res.success)
                test.eq(res.status_code, 429)
                test.eq(res.error_kind, "rate_limited")
                test.eq(res.retry_after_ms, 9000)
            end)
        end)

        test.it("performs a single 401 OAuth refresh retry via rejected_access_token", function()
            local calls = 0
            local rejected_seen: string? = nil
            local oauth_mock = {
                get_access_token = function(_self: any, req: any)
                    if req and req.rejected_access_token then
                        rejected_seen = req.rejected_access_token
                        return { success = true, access_token = "cal-oauth-fresh-tok" }, nil
                    end
                    return { success = true, access_token = "cal-oauth-stale-tok" }, nil
                end,
            }
            local conn = { oauth = oauth_mock, is_oauth = true, timeout_seconds = 30 }

            with_mocks(function(_m: string, url: string, opts: any)
                calls = calls + 1
                if calls == 1 then
                    test.eq(opts.headers["Authorization"], "Bearer cal-oauth-stale-tok")
                    return { status_code = 401, url = url, body = '{"title":"Unauthenticated","message":"Expired"}' }, nil
                end
                test.eq(opts.headers["Authorization"], "Bearer cal-oauth-fresh-tok")
                return {
                    status_code = 200,
                    url = url,
                    body = '{"resource":{"uri":"https://api.calendly.com/users/U-1","name":"Jane"}}',
                }, nil
            end, nil, nil, function()
                local res, err = api.get_current_user(conn)
                test.is_nil(err)
                test.is_true(res and res.success)
                test.eq(calls, 2)
                test.eq(rejected_seen, "cal-oauth-stale-tok")
            end)
        end)

        test.it("fails closed on corrupted manual access_token and enforces OAuth get_info provider/state/transient checks", function()
            -- Whitespace-only manual access_token MUST fail closed with INVALID, never calling cmp.open!
            local open_called = false
            local bad_pat_comp = make_comp_mock({ access_token = "   " }, function()
                open_called = true
                return nil, nil
            end)
            with_mocks(nil, bad_pat_comp, nil, function()
                local res, err = service.get_current_user("conn-pat-bad")
                test.is_nil(res)
                test.is_true(errors.is(err, errors.INVALID))
                test.is_false(open_called)
            end)

            -- Foreign OAuth provider rejected
            local foreign_comp = make_comp_mock({}, function()
                return {
                    get_info = function() return { provider = "quickbooks", connection_state = "connected" }, nil end,
                }, nil
            end)
            with_mocks(nil, foreign_comp, make_settings_contract_mock({}), function()
                local res, err = service.get_current_user("conn-foreign")
                test.is_nil(res)
                test.is_true(errors.is(err, errors.INVALID))
            end)

            -- needs_reauth and disabled rejected with PERMISSION_DENIED + code=needs_reauth
            for _, st in ipairs({ "needs_reauth", "disabled" }) do
                local st_comp = make_comp_mock({}, function()
                    return {
                        get_info = function() return { provider = "calendly", connection_state = st }, nil end,
                    }, nil
                end)
                with_mocks(nil, st_comp, make_settings_contract_mock({}), function()
                    local res, err = service.get_current_user("conn-" .. st)
                    test.is_nil(res)
                    test.is_true(errors.is(err, errors.PERMISSION_DENIED))
                    local det = err and err:details() or {}
                    test.eq(det.code, "needs_reauth")
                end)
            end

            -- Transient DB/Raft UNAVAILABLE/TIMEOUT/INTERNAL propagates cleanly as UNAVAILABLE retryable=true
            for _, kind in ipairs({ errors.UNAVAILABLE, errors.TIMEOUT, errors.INTERNAL }) do
                local tr_comp = make_comp_mock({}, function()
                    return {
                        get_info = function() return nil, errors.new({ kind = kind, message = "transient db error" }) end,
                    }, nil
                end)
                with_mocks(nil, tr_comp, make_settings_contract_mock({}), function()
                    local res, err = service.get_current_user("conn-transient")
                    test.is_nil(res)
                    test.is_true(errors.is(err, errors.UNAVAILABLE))
                    test.eq(err and err:retryable(), true)
                end)
            end
        end)

        test.it("omits webhook_configured on OAuth test_connection, preserves 401/403/404 in discover_resources, and exercises reads + writes + allowed_invitee_domains", function()
            local me_body = assert(json.encode({
                resource = {
                    uri = "https://api.calendly.com/users/U-1",
                    name = "Alice Host",
                    slug = "alice",
                    email = "alice@acme.com",
                    timezone = "UTC",
                    current_organization = "https://api.calendly.com/organizations/ORG-1",
                },
            }))

            -- OAuth test_connection omits webhook_configured
            local oauth_comp = make_comp_mock({}, function()
                return {
                    get_info = function() return { provider = "calendly", connection_state = "connected" }, nil end,
                    get_access_token = function() return { success = true, access_token = "cal-oauth-tok" }, nil end,
                }, nil
            end)
            with_mocks(function(_m: string, url: string)
                return { status_code = 200, url = url, body = me_body }, nil
            end, oauth_comp, make_settings_contract_mock({ access_mode = "read_only", timeout_seconds = "30" }), function()
                local res, err = service.test_connection("conn-oauth")
                test.is_nil(err)
                test.is_true(res and res.success)
                test.eq(res.details.auth_mode, "oauth2")
                test.is_nil(res.details.webhook_configured)
            end)

            -- Manual PAT test_connection reports webhook_configured boolean
            local pat_comp = make_comp_mock({
                access_token = "cal-pat-1",
                webhook_signing_key = "wh-secret-1",
                access_mode = "read_write",
                allowed_invitee_domains = "acme.com,partner.org",
            })
            with_mocks(function(_m: string, url: string)
                return { status_code = 200, url = url, body = me_body }, nil
            end, pat_comp, nil, function()
                local res, err = service.test_connection("conn-pat")
                test.is_nil(err)
                test.is_true(res and res.success)
                test.eq(res.details.auth_mode, "personal_access_token")
                test.eq(res.details.webhook_configured, true)
            end)

            -- discover_resources preserves non-retryable 401/403/404 errors
            for _, st in ipairs({ 401, 403, 404 }) do
                with_mocks(function(_m: string, url: string)
                    return { status_code = st, url = url, body = '{"title":"Error","message":"denied"}' }, nil
                end, pat_comp, nil, function()
                    local res, err = service.discover_resources("conn-pat", {})
                    test.is_nil(err)
                    test.is_false(res.success)
                    test.eq(res.status_code, st)
                    test.eq(res.retryable, false)
                end)
            end

            -- Full happy-path: discover_resources + reads + writes + allowed_invitee_domains guardrail
            local mock_router = function(method: string, url: string)
                if url:find("/users/me", 1, true) then
                    return { status_code = 200, url = url, body = me_body }, nil
                elseif url:find("/event_types/ET-1", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"resource":{"uri":"https://api.calendly.com/event_types/ET-1","name":"30m Demo","active":true,"duration":30}}',
                    }, nil
                elseif url:find("/event_types?", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"collection":[{"uri":"https://api.calendly.com/event_types/ET-1","name":"30m Demo","active":true,"duration":30}],"pagination":{"count":1,"next_page_token":"pt-2"}}',
                    }, nil
                elseif url:find("/scheduled_events/EV-1/invitees", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"collection":[{"uri":"https://api.calendly.com/scheduled_events/EV-1/invitees/INV-1","email":"lead@acme.com","name":"Lead","status":"active"}],"pagination":{"count":1}}',
                    }, nil
                elseif url:find("/scheduled_events/EV-1/cancellation", 1, true) and method == "POST" then
                    return {
                        status_code = 201,
                        url = url,
                        body = '{"resource":{"canceled_by":"Alice","reason":"Rescheduled","canceler_type":"host","created_at":"2026-04-01T12:00:00Z"}}',
                    }, nil
                elseif url:find("/scheduled_events/EV-1", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"resource":{"uri":"https://api.calendly.com/scheduled_events/EV-1","name":"Demo","status":"active","start_time":"2026-04-02T15:00:00Z","end_time":"2026-04-02T15:30:00Z"}}',
                    }, nil
                elseif url:find("/scheduled_events?", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"collection":[{"uri":"https://api.calendly.com/scheduled_events/EV-1","name":"Demo","status":"active","start_time":"2026-04-02T15:00:00Z","end_time":"2026-04-02T15:30:00Z"}],"pagination":{"count":1}}',
                    }, nil
                elseif url:find("/event_type_available_times?", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"collection":[{"status":"available","invitees_remaining":1,"start_time":"2026-04-03T14:00:00Z","scheduling_url":"https://calendly.com/alice/30m"}]}',
                    }, nil
                elseif url:find("/organization_memberships?", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"collection":[{"uri":"https://api.calendly.com/organization_memberships/M-1","role":"owner","organization":"https://api.calendly.com/organizations/ORG-1","user":{"uri":"https://api.calendly.com/users/U-1","name":"Alice"}}],"pagination":{"count":1}}',
                    }, nil
                elseif url:find("/scheduling_links", 1, true) and method == "POST" then
                    return {
                        status_code = 201,
                        url = url,
                        body = '{"resource":{"booking_url":"https://calendly.com/d/one-time-xyz","owner":"https://api.calendly.com/event_types/ET-1","owner_type":"EventType"}}',
                    }, nil
                elseif url:find("/invitee_no_shows", 1, true) and method == "POST" then
                    return {
                        status_code = 201,
                        url = url,
                        body = '{"resource":{"uri":"https://api.calendly.com/invitee_no_shows/NS-1","invitee":"https://api.calendly.com/scheduled_events/EV-1/invitees/INV-1","created_at":"2026-04-02T16:00:00Z"}}',
                    }, nil
                end
                return { status_code = 404, url = url, body = '{"title":"Not Found"}' }, nil
            end

            with_mocks(mock_router, pat_comp, nil, function()
                local disc, d_err = service.discover_resources("conn-pat", {})
                test.is_nil(d_err)
                test.is_true(disc and disc.success)
                test.eq(#disc.resources, 3)
                test.eq(disc.next_cursor, "et=pt-2")
                for _, r in ipairs(disc.resources) do test.is_true(r.selectable) end

                local ets, _ = service.list_event_types("conn-pat", {})
                test.is_true(ets and ets.success and ets.count == 1)
                local et, _ = service.get_event_type("conn-pat", { event_type = "ET-1" })
                test.is_true(et and et.success and et.event_type.name == "30m Demo")
                local evs, _ = service.list_scheduled_events("conn-pat", { status = "active" })
                test.is_true(evs and evs.success and evs.count == 1)
                local ev, _ = service.get_scheduled_event("conn-pat", { event = "EV-1" })
                test.is_true(ev and ev.success and ev.event.uuid == "EV-1")
                local invs, _ = service.list_event_invitees("conn-pat", { event = "EV-1" })
                test.is_true(invs and invs.success and invs.count == 1)
                local times, _ = service.list_available_times("conn-pat", {
                    event_type = "ET-1",
                    start_time = "2026-04-03T00:00:00Z",
                    end_time = "2026-04-05T00:00:00Z",
                })
                test.is_true(times and times.success and times.count == 1)
                local mems, _ = service.list_organization_memberships("conn-pat", {})
                test.is_true(mems and mems.success and mems.count == 1)

                -- allowed_invitee_domains enforcement: omitted email denied, disallowed domain denied, allowed domain succeeds
                local _, miss_email_err = service.create_scheduling_link("conn-pat", {
                    event_type = "ET-1",
                    confirm = true,
                })
                test.is_true(errors.is(miss_email_err, errors.PERMISSION_DENIED))

                local _, bad_dom_err = service.create_scheduling_link("conn-pat", {
                    event_type = "ET-1",
                    invitee_email = "prospect@untrusted.io",
                    confirm = true,
                })
                test.is_true(errors.is(bad_dom_err, errors.PERMISSION_DENIED))

                local sl, sl_err = service.create_scheduling_link("conn-pat", {
                    event_type = "ET-1",
                    invitee_email = "prospect@acme.com",
                    confirm = true,
                })
                test.is_nil(sl_err)
                test.is_true(sl and sl.success)
                test.eq(sl.scheduling_link.booking_url, "https://calendly.com/d/one-time-xyz")

                local cancel_res, cancel_err = service.cancel_event("conn-pat", {
                    event = "EV-1",
                    reason = "Rescheduled",
                    confirm = true,
                })
                test.is_nil(cancel_err)
                test.is_true(cancel_res and cancel_res.success)
                test.eq(cancel_res.cancellation.reason, "Rescheduled")

                local ns_res, ns_err = service.mark_invitee_no_show("conn-pat", {
                    invitee = "https://api.calendly.com/scheduled_events/EV-1/invitees/INV-1",
                    confirm = true,
                })
                test.is_nil(ns_err)
                test.is_true(ns_res and ns_res.success)
                test.eq(ns_res.no_show.uri, "https://api.calendly.com/invitee_no_shows/NS-1")
            end)
        end)

        test.it("checks auth/ACL before confirm on writes and normalizes routing_form_submission.created without misattributing invitee fields", function()
            -- Read-only connection fails PERMISSION_DENIED even when confirm is omitted/false (auth checked before confirm)
            local ro_comp = make_comp_mock({ access_token = "cal-pat-ro", access_mode = "read_only" })
            with_mocks(nil, ro_comp, nil, function()
                local _, e1 = service.create_scheduling_link("conn-ro", { event_type = "ET-1", confirm = false })
                test.is_true(errors.is(e1, errors.PERMISSION_DENIED))
                local _, e2 = service.cancel_event("conn-ro", { event = "EV-1", confirm = false })
                test.is_true(errors.is(e2, errors.PERMISSION_DENIED))
                local _, e3 = service.mark_invitee_no_show("conn-ro", {
                    invitee = "https://api.calendly.com/scheduled_events/EV-1/invitees/INV-1",
                    confirm = false,
                })
                test.is_true(errors.is(e3, errors.PERMISSION_DENIED))
            end)

            -- routing_form_submission.created populates submission_uri/submission_uuid/routing_form_uri, NOT invitee_uri
            local rf_payload = assert(json.encode({
                event = "routing_form_submission.created",
                created_at = "2026-04-01T11:00:00Z",
                created_by = "https://api.calendly.com/users/U-1",
                payload = {
                    uri = "https://api.calendly.com/routing_form_submissions/SUB-99",
                    routing_form = "https://api.calendly.com/routing_forms/RF-42",
                    submitter = "https://api.calendly.com/scheduled_events/EV-1/invitees/INV-5",
                    result = { type = "event_type" },
                    questions_and_answers = {
                        { question = "Company size", answer = "500+" },
                    },
                    tracking = { utm_source = "organic" },
                },
            }))
            local rf_res, rf_err = funcs.call("kickside.calendly.connection:normalize_webhook_payload", { payload = rf_payload })
            test.is_nil(rf_err)
            test.is_true(rf_res and rf_res.success)
            local wh = rf_res.webhook
            test.eq(wh.event, "routing_form_submission.created")
            test.eq(wh.submission_uri, "https://api.calendly.com/routing_form_submissions/SUB-99")
            test.eq(wh.submission_uuid, "SUB-99")
            test.eq(wh.routing_form_uri, "https://api.calendly.com/routing_forms/RF-42")
            test.eq(wh.routing_form_uuid, "RF-42")
            test.eq(wh.result_type, "event_type")
            test.eq(wh.questions_count, 1)
            test.is_nil(wh.invitee_uri)
            test.is_nil(wh.invitee_uuid)
        end)

        test.it("marks post-2xx empty, malformed, missing-resource, and owner/owner_type mismatch POST mutations non-retryable", function()
            local rw_comp = make_comp_mock({ access_token = "cal-pat-rw-post", access_mode = "read_write" })

            -- POST empty, non-object, malformed JSON, and missing resource MUST return retryable=false
            for _, bad_body in ipairs({ "", "[1,2]", "{broken", "{}" }) do
                with_mocks(function(_m: string, url: string)
                    return { status_code = 201, url = url, body = bad_body }, nil
                end, rw_comp, nil, function()
                    local r1, e1 = service.create_scheduling_link("conn-rw", { event_type = "ET-1", confirm = true })
                    test.is_nil(e1)
                    test.is_false(r1.success)
                    test.eq(r1.error_kind, "invalid_response")
                    test.eq(r1.retryable, false)

                    local r2, e2 = service.cancel_event("conn-rw", { event = "EV-1", confirm = true })
                    test.is_nil(e2)
                    test.is_false(r2.success)
                    test.eq(r2.error_kind, "invalid_response")
                    test.eq(r2.retryable, false)

                    local r3, e3 = service.mark_invitee_no_show("conn-rw", {
                        invitee = "https://api.calendly.com/scheduled_events/EV-1/invitees/INV-1",
                        confirm = true,
                    })
                    test.is_nil(e3)
                    test.is_false(r3.success)
                    test.eq(r3.error_kind, "invalid_response")
                    test.eq(r3.retryable, false)
                end)
            end

            -- Non-empty malformed or mismatched resource.owner / resource.owner_type MUST fail with invalid_response, retryable=false
            local bad_owner_payloads = {
                '{"resource":{"booking_url":"https://calendly.com/d/xyz","owner":"not-a-uri","owner_type":"EventType"}}',
                '{"resource":{"booking_url":"https://calendly.com/d/xyz","owner":"https://api.calendly.com/event_types/ET-OTHER","owner_type":"EventType"}}',
                '{"resource":{"booking_url":"https://calendly.com/d/xyz","owner":"https://api.calendly.com/event_types/ET-1","owner_type":"Organization"}}',
            }
            for _, payload in ipairs(bad_owner_payloads) do
                with_mocks(function(_m: string, url: string)
                    return { status_code = 201, url = url, body = payload }, nil
                end, rw_comp, nil, function()
                    local r, e = service.create_scheduling_link("conn-rw", { event_type = "ET-1", confirm = true })
                    test.is_nil(e)
                    test.is_false(r.success)
                    test.eq(r.error_kind, "invalid_response")
                    test.eq(r.retryable, false)
                end)
            end
        end)
        test.it("lists the caller's own events by default and keeps an explicitly requested user", function()
            local me = "https://api.calendly.com/users/U-1"
            local org = "https://api.calendly.com/organizations/ORG-1"
            local seen: { string } = {}
            local http = function(_m: string, url: string)
                if url:find("/users/me", 1, true) then
                    return { status_code = 200, url = url, body = json.encode({
                        resource = { uri = me, current_organization = org },
                    }) }, nil
                end
                seen[#seen + 1] = url
                return { status_code = 200, url = url, body = '{"collection":[],"pagination":{"count":0}}' }, nil
            end
            with_mocks(http, make_comp_mock({ access_token = "cal-pat-member" }), nil, function()
                local own, own_err = service.list_scheduled_events("conn-1", {})
                test.is_nil(own_err)
                test.eq(own.scope_uri, me)
                test.is_nil((seen[#seen]:find("organization=", 1, true)))

                local types, types_err = service.list_event_types("conn-1", {})
                test.is_nil(types_err)
                test.eq(types.scope_uri, me)

                local other, other_err = service.list_scheduled_events("conn-1", {
                    organization = org,
                    user = "https://api.calendly.com/users/U-2",
                })
                test.is_nil(other_err)
                test.not_nil((seen[#seen]:find("organization=", 1, true)))
                test.not_nil(seen[#seen]:find("U%-2"), "requested user is sent")
                test.eq(other.scope_uri, "https://api.calendly.com/users/U-2")
            end)
        end)

        test.it("lists every event, event type and invitee for reconcile regardless of source filters", function()
            local event_args: { any } = {}
            local type_args: any = nil
            local svc = {
                list_scheduled_events = function(_cid: string, args: any)
                    event_args[#event_args + 1] = args
                    return { success = true, scope_uri = "https://api.calendly.com/users/U-1", events = {}, pagination = {} }, nil
                end,
                list_event_types = function(_cid: string, args: any)
                    type_args = args
                    return { success = true, scope_uri = "https://api.calendly.com/users/U-1", event_types = {}, pagination = {} }, nil
                end,
            }
            local config = {
                connection_id = "conn-1",
                status = "active",
                active = true,
                min_start_time = "2026-01-01T00:00:00Z",
                max_start_time = "2026-02-01T00:00:00Z",
            }
            local _, e1 = pull_core.pull_scheduled_events_keys({ config = config }, { service = svc })
            local _, e2 = pull_core.pull_invitees_keys({ config = config }, { service = svc })
            local _, e3 = pull_core.pull_event_types_keys({ config = config }, { service = svc })
            test.is_nil(e1)
            test.is_nil(e2)
            test.is_nil(e3)
            test.eq(#event_args, 2)
            for _, args in ipairs(event_args) do
                test.is_nil(args.min_start_time)
                test.is_nil(args.max_start_time)
                test.is_nil(args.status)
            end
            test.is_nil(type_args.active)
        end)

        test.it("reports a write that may have happened as non-retryable", function()
            local conn = { access_token = "cal-pat-write" }
            with_mocks(function()
                return nil, errors.new({ kind = errors.TIMEOUT, message = "request timed out" })
            end, nil, nil, function()
                local _, post_err = api.create_scheduling_link(conn, { max_event_count = 1 })
                test.eq(post_err:retryable(), false)
                local _, get_err = api.get_current_user(conn)
                test.eq(get_err:retryable(), true)
            end)
            with_mocks(function(_m: string, url: string)
                return { status_code = 502, url = url, body = "bad gateway" }, nil
            end, nil, nil, function()
                local res = api.create_scheduling_link(conn, { max_event_count = 1 })
                test.eq(res.retryable, false)
            end)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
