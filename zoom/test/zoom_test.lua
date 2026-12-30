-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive unit & integration tests for kickside.zoom.client:api & service:
-- OAuth integration with real kickside.settings:settings, foreign-provider &
-- needs_reauth/disabled rejection, transient DB/Raft error propagation,
-- corrupted manual access_token fail-closed (never falling through to OAuth),
-- zero public_meta trust, fail-closed missing/mismatched reply.url & 3xx refusal,
-- 5xx suppression, malformed 2xx JSON fail-closed, 204 No Content for PATCH/DELETE,
-- Retry-After / X-RateLimit-Retry-After / X-RateLimit-Reset parsing,
-- test_connection omitting webhook_configured on OAuth, paginated discover_resources
-- preserving 401/403/404 errors, all 8 read & 4 write operations, and
-- allowed_host_domains enforcement.

local test = require("test")
local contract = require("contract")
local json = require("json")
local api = require("api")
local service = require("service")

local ACCESS_TOKEN = "zoom-test-access-token-01"
local OAUTH_SETTINGS_NS = "kickside.zoom.oauth"

local function open_real_settings()
    local def = assert(contract.get("kickside.settings:settings"))
    return assert((def :: any):open())
end

local function stub_capacity_wrap(op: any, _id_fn: any)
    return op
end

local function mock_component_snapshot(cfg: { [string]: any }, extra: { meta?: { [string]: any }, oauth?: any, open_err?: error }?)
    local ex = extra or {}
    return {
        ACCESS = { READ = 1, WRITE = 2 },
        get_runtime_context = function(_id: string, _mask: number)
            local copy: { [string]: any } = {}
            for k, v in pairs(cfg) do copy[k] = v end
            return copy, nil
        end,
        open = function(_id: string, _mask: number, contract_id: string)
            if ex.open_err then return nil, ex.open_err end
            if contract_id == "kickside.oauth:oauth_connection_contract" and ex.oauth then
                return ex.oauth, nil
            end
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "oauth contract not available" })
        end,
    }
end

local function define_tests()
    test.describe("zoom OAuth trust boundary, transport hardening, discovery, and service operations", function()
        test.it("integrates OAuth with real settings, single-retry 401 refresh, foreign-provider/needs_reauth/disabled rejection, transient error propagation, and zero public_meta trust", function()
            local saved_http = api._http
            local saved_cap = api._capacity_wrap
            local saved_cmp = service._component
            api._capacity_wrap = stub_capacity_wrap

            local settings_inst = open_real_settings()
            local keys_to_set = {
                access_mode = "read_write",
                allowed_host_domains = "acme.com, partner.org",
                default_user_id = "me",
                timeout_seconds = "30",
            }
            local ok_run, run_err = pcall(function()
                for k, v in pairs(keys_to_set) do
                    local sr, serr = settings_inst:set({ namespace = OAUTH_SETTINGS_NS, key = k, value = v })
                    test.is_nil(serr, k)
                    test.is_true(sr and sr.success, tostring(sr and sr.error))
                end

                local persisted_token = "zoom-oauth-gen-1"
                local refresh_count = 0
                local last_rejected: string? = nil
                local function make_oauth(info_fn: any)
                    return {
                        get_info = info_fn or function()
                            return { provider = "zoom", connection_state = "connected" }, nil
                        end,
                        get_access_token = function(_self: any, req: any)
                            if type(req) == "table" and req.rejected_access_token == persisted_token then
                                refresh_count = refresh_count + 1
                                last_rejected = req.rejected_access_token
                                persisted_token = "zoom-oauth-gen-" .. tostring(refresh_count + 1)
                            end
                            return { success = true, access_token = persisted_token, is_expired = false }, nil
                        end,
                    }
                end

                service._component = mock_component_snapshot(
                    { component_id = "conn-oauth-1" },
                    { oauth = make_oauth(nil) }
                )

                local seen_auth: { string } = {}
                api._http = {
                    request = function(_m: string, url: string, opts: any)
                        seen_auth[#seen_auth + 1] = opts.headers["Authorization"]
                        if opts.headers["Authorization"] == "Bearer zoom-oauth-gen-1" then
                            return { status_code = 401, url = url, body = '{"code":124,"message":"Invalid access token."}' }, nil
                        end
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"id":"u1","first_name":"Ada","last_name":"Lovelace","email":"ada@acme.com","account_id":"acc1","type":2,"status":"active"}',
                        }, nil
                    end,
                }

                -- Test OAuth test_connection: refreshes once AND OMITS webhook_configured!
                local tc, tc_err = service.test_connection("conn-oauth-1")
                test.is_nil(tc_err)
                test.is_true(tc.success)
                test.eq(tc.details.user_id, "u1")
                test.eq(tc.details.auth_mode, "oauth")
                test.eq(tc.details.access_mode, "read_write")
                test.eq(tc.details.allowed_host_domains_count, 2)
                test.is_nil(tc.details.webhook_configured, "OAuth test_connection MUST omit webhook_configured")
                test.eq(refresh_count, 1)
                test.eq(last_rejected, "zoom-oauth-gen-1")
                test.eq(#seen_auth, 2)

                -- Foreign provider rejection via opened:get_info({})
                service._component = mock_component_snapshot(
                    { component_id = "conn-foreign" },
                    { oauth = make_oauth(function() return { provider = "google", connection_state = "connected" }, nil end) }
                )
                local _, fp_err = service.get_user("conn-foreign", {})
                test.is_true(errors.is(fp_err, errors.INVALID))

                -- needs_reauth & disabled rejection
                for _, bad_state in ipairs({ "needs_reauth", "disabled" }) do
                    service._component = mock_component_snapshot(
                        { component_id = "conn-" .. bad_state },
                        { oauth = make_oauth(function() return { provider = "zoom", connection_state = bad_state }, nil end) }
                    )
                    local _, st_err = service.get_user("conn-" .. bad_state, {})
                    test.is_true(errors.is(st_err, errors.PERMISSION_DENIED), bad_state)
                    local det = st_err and st_err:details()
                    test.eq(type(det) == "table" and det.code or nil, "needs_reauth", bad_state)
                end

                -- Transient DB/Raft error propagation (UNAVAILABLE/TIMEOUT/INTERNAL) without masking!
                for _, kind in ipairs({ errors.UNAVAILABLE, errors.TIMEOUT, errors.INTERNAL }) do
                    service._component = mock_component_snapshot(
                        { component_id = "conn-tr" },
                        {
                            oauth = make_oauth(function()
                                return nil, errors.new({ kind = kind, message = "transient raft blip", retryable = true })
                            end),
                        }
                    )
                    local _, tr_err = service.get_user("conn-tr", {})
                    test.is_true(errors.is(tr_err, errors.UNAVAILABLE), "transient error must not mask into PERMISSION_DENIED")
                end

                -- Corrupted / whitespace-only manual access_token fails closed (INVALID) & NEVER falls through to OAuth!
                local oauth_opened = false
                service._component = {
                    ACCESS = { READ = 1, WRITE = 2 },
                    get_runtime_context = function() return { access_token = "   \t  " }, nil end,
                    open = function()
                        oauth_opened = true
                        return make_oauth(nil), nil
                    end,
                }
                local _, corrupt_err = service.get_user("conn-corrupt", {})
                test.is_true(errors.is(corrupt_err, errors.INVALID))
                test.is_false(oauth_opened, "whitespace manual access_token must NEVER fall through to OAuth")

                -- Attacker public_meta cannot override private_context read_only on manual connection
                service._component = mock_component_snapshot(
                    {
                        access_token = ACCESS_TOKEN,
                        access_mode = "read_only",
                        webhook_secret_token = "whsec_manual_01",
                    },
                    {
                        meta = { access_mode = "read_write", allowed_host_domains = "" },
                    }
                )
                local mtc, mtc_err = service.test_connection("conn-manual")
                test.is_nil(mtc_err)
                test.is_true(mtc.success)
                test.eq(mtc.details.auth_mode, "manual")
                test.is_true(mtc.details.webhook_configured, "manual test_connection reports webhook_configured")
                local _, ro_err = service.create_meeting("conn-manual", { topic = "Blocked", confirm = true })
                test.is_true(errors.is(ro_err, errors.PERMISSION_DENIED))
            end)

            for k, _ in pairs(keys_to_set) do
                settings_inst:unset({ namespace = OAUTH_SETTINGS_NS, key = k })
            end
            api._http = saved_http
            api._capacity_wrap = saved_cap
            service._component = saved_cmp
            if not ok_run then error(run_err) end
        end)

        test.it("enforces fail-closed reply.url (missing, origin mismatch, path mismatch), 3xx refusal, 5xx suppression, malformed 2xx JSON, and rate-limit headers", function()
            local saved_http = api._http
            local saved_cap = api._capacity_wrap
            local saved_now = api._now_epoch
            api._capacity_wrap = stub_capacity_wrap
            api._now_epoch = function() return 1700000000 end

            local conn = { component_id = "c1", access_token = ACCESS_TOKEN, timeout_seconds = 30 }

            local ok_run, run_err = pcall(function()
                -- Missing / whitespace reply.url fails closed
                for _, bad_url in ipairs({ nil, "", "   " }) do
                    api._http = {
                        request = function() return { status_code = 200, url = bad_url, body = '{"id":"u1"}' }, nil end,
                    }
                    local _, e = api.get_user(conn, "me")
                    test.is_true(errors.is(e, errors.PERMISSION_DENIED))
                end

                -- Cross-origin redirect fails closed
                api._http = {
                    request = function() return { status_code = 200, url = "https://evil.example/v2/users/me", body = '{"id":"u1"}' }, nil end,
                }
                local _, orig_err = api.get_user(conn, "me")
                test.is_true(errors.is(orig_err, errors.PERMISSION_DENIED))

                -- Same-origin path-mismatch redirect fails closed
                api._http = {
                    request = function() return { status_code = 200, url = "https://api.zoom.us/v2/other/endpoint", body = '{"id":"u1"}' }, nil end,
                }
                local _, path_err = api.get_user(conn, "me")
                test.is_true(errors.is(path_err, errors.PERMISSION_DENIED))

                -- 3xx refusal
                api._http = {
                    request = function(_m: string, url: string) return { status_code = 302, url = url, body = "" }, nil end,
                }
                local _, redir_err = api.get_user(conn, "me")
                test.is_true(errors.is(redir_err, errors.PERMISSION_DENIED))

                -- 5xx complete body suppression
                api._http = {
                    request = function(_m: string, url: string)
                        return { status_code = 503, url = url, body = "<html>SECRET INTERNAL STACK TRACE</html>" }, nil
                    end,
                }
                local r503, e503 = api.get_user(conn, "me")
                test.is_nil(e503)
                test.is_false(r503.success)
                test.eq(r503.status_code, 503)
                test.is_true(tostring(r503.error):find("STACK TRACE", 1, true) == nil)
                test.eq(r503.details, "[REDACTED 5xx response body]")

                -- Malformed 2xx JSON fails closed
                api._http = {
                    request = function(_m: string, url: string) return { status_code = 200, url = url, body = "{not-json" }, nil end,
                }
                local rbad, ebad = api.get_user(conn, "me")
                test.is_nil(ebad)
                test.is_false(rbad.success)
                test.eq(rbad.error_kind, "invalid_response")

                -- Rate limit header parsing: Retry-After, X-RateLimit-Retry-After, X-RateLimit-Reset
                test.eq(api.parse_retry_after_ms({ ["Retry-After"] = "7" }), 7000)
                test.eq(api.parse_retry_after_ms({ ["X-RateLimit-Retry-After"] = "12" }), 12000)
                test.eq(api.parse_retry_after_ms({ ["X-RateLimit-Reset"] = "1700000045" }), 45000)
            end)

            api._http = saved_http
            api._capacity_wrap = saved_cap
            api._now_epoch = saved_now
            if not ok_run then error(run_err) end
        end)

        test.it("supports all 8 read methods, 4 write methods with allowed_host_domains enforcement, and paginated discover_resources preserving 401/403/404", function()
            local saved_http = api._http
            local saved_cap = api._capacity_wrap
            local saved_cmp = service._component
            api._capacity_wrap = stub_capacity_wrap

            service._component = mock_component_snapshot({
                access_token = ACCESS_TOKEN,
                access_mode = "read_write",
                allowed_host_domains = "acme.com",
                default_user_id = "me",
                timeout_seconds = "30",
            })

            local seen_requests: { { method: string, url: string, body: any } } = {}
            api._http = {
                request = function(method: string, url: string, opts: any)
                    seen_requests[#seen_requests + 1] = { method = method, url = url, body = opts.body }
                    if method == "GET" and url:find("/v2/users/me$", 1) then
                        return { status_code = 200, url = url, body = '{"id":"u1","first_name":"Ada","last_name":"Lovelace","email":"ada@acme.com","status":"active"}' }, nil
                    elseif method == "GET" and url:find("/v2/users%?", 1) then
                        return { status_code = 200, url = url, body = '{"users":[{"id":"u1","first_name":"Ada","last_name":"Lovelace","email":"ada@acme.com","status":"active"}],"total_records":1,"next_page_token":""}' }, nil
                    elseif method == "GET" and url:find("/v2/users/me/meetings", 1, true) then
                        return { status_code = 200, url = url, body = '{"meetings":[{"id":81234567890,"uuid":"uuid-m1","host_id":"u1","topic":"Sprint Review","type":2,"start_time":"2026-06-01T15:00:00Z","duration":45,"timezone":"UTC"}],"total_records":1,"next_page_token":""}' }, nil
                    elseif method == "GET" and url:find("/v2/meetings/81234567890/recordings", 1, true) then
                        return { status_code = 200, url = url, body = '{"id":81234567890,"uuid":"uuid-m1","topic":"Sprint Review","recording_files":[{"id":"rf1","file_type":"MP4","recording_type":"shared_screen_with_speaker_view","status":"completed","file_size":1024},{"id":"rf2","file_type":"TRANSCRIPT","recording_type":"audio_transcript","status":"completed","file_size":256}]}' }, nil
                    elseif method == "GET" and url:find("/v2/meetings/81234567890$", 1) then
                        return { status_code = 200, url = url, body = '{"id":81234567890,"uuid":"uuid-m1","host_id":"u1","host_email":"ada@acme.com","topic":"Sprint Review","type":2,"start_time":"2026-06-01T15:00:00Z","duration":45}' }, nil
                    elseif method == "GET" and url:find("/v2/meetings/89999999999$", 1) then
                        return { status_code = 200, url = url, body = '{"id":89999999999,"uuid":"uuid-ext","host_id":"u2","host_email":"ext@other.org","topic":"External"}' }, nil
                    elseif method == "GET" and url:find("/v2/users/me/recordings", 1, true) then
                        return { status_code = 200, url = url, body = '{"from":"2026-05-01","to":"2026-05-30","meetings":[{"id":81234567890,"uuid":"uuid-m1","topic":"Sprint Review","start_time":"2026-05-15T10:00:00Z","recording_files":[{"id":"rf2","file_type":"TRANSCRIPT","recording_type":"audio_transcript","status":"completed"}]}],"next_page_token":""}' }, nil
                    elseif method == "GET" and url:find("/v2/past_meetings/", 1, true) then
                        return { status_code = 200, url = url, body = '{"participants":[{"id":"p1","name":"Grace","user_email":"grace@acme.com","duration":42}],"total_records":1,"next_page_token":""}' }, nil
                    elseif method == "GET" and url:find("/v2/users/me/webinars", 1, true) then
                        return { status_code = 200, url = url, body = '{"webinars":[{"id":91234567890,"topic":"Q2 Town Hall","type":5,"start_time":"2026-06-15T16:00:00Z","duration":60}],"total_records":1,"next_page_token":""}' }, nil
                    elseif method == "POST" and url:find("/v2/users/me/meetings", 1, true) then
                        return { status_code = 201, url = url, body = '{"id":81234567891,"uuid":"uuid-new","host_id":"u1","host_email":"ada@acme.com","topic":"Kickoff","type":2,"start_time":"2026-06-02T10:00:00Z","duration":30,"join_url":"https://zoom.us/j/81234567891"}' }, nil
                    elseif method == "PATCH" and url:find("/v2/meetings/81234567890", 1, true) then
                        return { status_code = 204, url = url, body = "" }, nil
                    elseif method == "DELETE" and url:find("/v2/meetings/81234567890", 1, true) then
                        return { status_code = 204, url = url, body = "" }, nil
                    elseif method == "POST" and url:find("/v2/meetings/81234567890/registrants", 1, true) then
                        return { status_code = 201, url = url, body = '{"registrant_id":"reg_01","id":81234567890,"topic":"Sprint Review","join_url":"https://zoom.us/w/81234567890"}' }, nil
                    end
                    return { status_code = 404, url = url, body = '{"code":3001,"message":"Not found"}' }, nil
                end,
            }

            local ok_run, run_err = pcall(function()
                -- 8 read methods
                local u, ue = service.get_user("c1", {})
                test.is_nil(ue); test.is_true(u.success); test.eq(u.user.email, "ada@acme.com")

                local lu, lue = service.list_users("c1", { status = "active" })
                test.is_nil(lue); test.is_true(lu.success); test.eq(lu.count, 1)

                local lm, lme = service.list_meetings("c1", { type = "upcoming" })
                test.is_nil(lme); test.is_true(lm.success); test.eq(lm.meetings[1].id, "81234567890")

                local gm, gme = service.get_meeting("c1", { meeting_id = "81234567890" })
                test.is_nil(gme); test.is_true(gm.success); test.eq(gm.meeting.topic, "Sprint Review")

                local lr, lre = service.list_recordings("c1", { from = "2026-05-01", to = "2026-05-30" })
                test.is_nil(lre); test.is_true(lr.success); test.is_true(lr.recordings[1].has_transcript)
                -- 31 inclusive calendar days (delta = 30 > MAX_RECORDING_WINDOW_DAYS = 29) rejected cleanly
                local _, over30_err = service.list_recordings("c1", { from = "2026-05-01", to = "2026-05-31" })
                test.is_true(errors.is(over30_err, errors.INVALID))
                local _, multi_month_err = service.list_recordings("c1", { from = "2026-01-01", to = "2026-03-01" })
                test.is_true(errors.is(multi_month_err, errors.INVALID))

                local gr, gre = service.get_recording("c1", { meeting_id = "81234567890" })
                test.is_nil(gre); test.is_true(gr.success); test.eq(#gr.recording.recording_files, 2); test.eq(#gr.recording.transcript_files, 1)

                -- Double-encoded UUID for past participants
                local pp, ppe = service.list_past_participants("c1", { meeting_id = "/abc//def==" })
                test.is_nil(ppe); test.is_true(pp.success); test.eq(pp.participants[1].name, "Grace")
                test.is_true(seen_requests[#seen_requests].url:find("%252Fabc%252F%252Fdef%253D%253D", 1, true) ~= nil)

                local lw, lwe = service.list_webinars("c1", {})
                test.is_nil(lwe); test.is_true(lw.success); test.eq(lw.webinars[1].id, "91234567890")

                -- discover_resources returns selectable users + meetings
                local disc, derr = service.discover_resources("c1", {})
                test.is_nil(derr); test.is_true(disc.success); test.eq(#disc.resources, 2)
                test.eq(disc.resources[1].type, "zoom_user"); test.is_true(disc.resources[1].selectable)
                test.eq(disc.resources[2].type, "zoom_meeting"); test.is_true(disc.resources[2].selectable)

                -- 4 write methods (happy paths)
                local cm, cme = service.create_meeting("c1", {
                    topic = "Kickoff",
                    start_time = "2026-06-02T10:00:00Z",
                    duration = 30,
                    settings = { waiting_room = true, alternative_hosts = "bob@acme.com" },
                    confirm = true,
                })
                test.is_nil(cme); test.is_true(cm.success); test.eq(cm.meeting.id, "81234567891")

                local um, ume = service.update_meeting("c1", { meeting_id = "81234567890", topic = "Updated", confirm = true })
                test.is_nil(ume); test.is_true(um.success); test.is_true(um.updated)

                local dm, dme = service.delete_meeting("c1", { meeting_id = "81234567890", confirm = true })
                test.is_nil(dme); test.is_true(dm.success); test.is_true(dm.deleted)

                local ar, are = service.add_meeting_registrant("c1", {
                    meeting_id = "81234567890",
                    email = "carol@acme.com",
                    first_name = "Carol",
                    confirm = true,
                })
                test.is_nil(are); test.is_true(ar.success); test.eq(ar.registrant.registrant_id, "reg_01")

                -- allowed_host_domains enforcement blocks disallowed host, alternative_hosts, meeting host, registrant email,
                -- AND registering an allowed-domain email onto an externally hosted meeting!
                local _, dom_host_err = service.create_meeting("c1", { user_id = "mallory@evil.com", topic = "Nope", confirm = true })
                test.is_true(errors.is(dom_host_err, errors.PERMISSION_DENIED))
                local _, dom_alt_err = service.create_meeting("c1", { topic = "Nope", settings = { alternative_hosts = "mallory@evil.com" }, confirm = true })
                test.is_true(errors.is(dom_alt_err, errors.PERMISSION_DENIED))
                local _, dom_upd_err = service.update_meeting("c1", { meeting_id = "89999999999", topic = "Nope", confirm = true })
                test.is_true(errors.is(dom_upd_err, errors.PERMISSION_DENIED))
                local _, dom_del_err = service.delete_meeting("c1", { meeting_id = "89999999999", confirm = true })
                test.is_true(errors.is(dom_del_err, errors.PERMISSION_DENIED))
                local _, dom_reg_err = service.add_meeting_registrant("c1", { meeting_id = "81234567890", email = "mallory@evil.com", first_name = "M", confirm = true })
                test.is_true(errors.is(dom_reg_err, errors.PERMISSION_DENIED))
                -- Allowed registrant email (alice@acme.com) targeting an externally hosted meeting (ext@other.org) MUST fail closed with PERMISSION_DENIED!
                local _, dom_ext_mtg_reg_err = service.add_meeting_registrant("c1", { meeting_id = "89999999999", email = "alice@acme.com", first_name = "Alice", confirm = true })
                test.is_true(errors.is(dom_ext_mtg_reg_err, errors.PERMISSION_DENIED))

                -- discover_resources({}) falls back cleanly to GET /v2/users/me + meetings when GET /v2/users
                -- returns HTTP 403 (user-managed OAuth token without user:read:list_users:admin), while
                -- explicit type="zoom_user" STILL fails closed with 403!
                api._http = {
                    request = function(method: string, url: string)
                        if method == "GET" and url:find("/v2/users%?", 1) then
                            return { status_code = 403, url = url, body = '{"code":4711,"message":"Invalid access token, does not contain scopes:[user:read:list_users:admin]."}' }, nil
                        elseif method == "GET" and url:find("/v2/users/me$", 1) then
                            return { status_code = 200, url = url, body = '{"id":"u1","first_name":"Ada","last_name":"Lovelace","email":"ada@acme.com","status":"active"}' }, nil
                        elseif method == "GET" and url:find("/v2/users/me/meetings", 1, true) then
                            return { status_code = 200, url = url, body = '{"meetings":[{"id":81234567890,"uuid":"uuid-m1","host_id":"u1","topic":"Sprint Review","type":2,"start_time":"2026-06-01T15:00:00Z","duration":45}],"next_page_token":""}' }, nil
                        end
                        return { status_code = 404, url = url, body = '{"code":3001,"message":"Not found"}' }, nil
                    end,
                }
                local fb_disc, fb_err = service.discover_resources("c1", {})
                test.is_nil(fb_err)
                test.is_true(fb_disc.success, "default discover_resources({}) must fall back to /users/me + meetings on /users 403")
                test.eq(#fb_disc.resources, 2)
                test.eq(fb_disc.resources[1].type, "zoom_user")
                test.eq(fb_disc.resources[1].id, "user:u1")
                test.eq(fb_disc.resources[2].type, "zoom_meeting")
                test.eq(fb_disc.resources[2].id, "meeting:81234567890")

                -- Explicit type="zoom_user" STILL fails closed with 403!
                local exp_disc, exp_err = service.discover_resources("c1", { type = "zoom_user" })
                test.is_nil(exp_err)
                test.is_false(exp_disc.success)
                test.eq(exp_disc.status_code, 403)
                test.is_false(exp_disc.retryable)

                -- discover_resources preserves non-retryable 401/403/404 upstream errors (never falls back on 401/404)!
                for _, code in ipairs({ 401, 403, 404 }) do
                    api._http = {
                        request = function(_m: string, url: string)
                            return { status_code = code, url = url, body = '{"code":' .. tostring(code) .. ',"message":"Denied"}' }, nil
                        end,
                    }
                    local dr, de = service.discover_resources("c1", {})
                    test.is_nil(de)
                    test.is_false(dr.success)
                    test.eq(dr.status_code, code)
                    test.is_false(dr.retryable)
                end
            end)

            api._http = saved_http
            api._capacity_wrap = saved_cap
            service._component = saved_cmp
            if not ok_run then error(run_err) end
        end)
        test.it("keeps false meeting settings and reports a write that may have happened as non-retryable", function()
            local saved_http, saved_cap, saved_cmp = api._http, api._capacity_wrap, service._component
            api._capacity_wrap = stub_capacity_wrap
            service._component = mock_component_snapshot({ access_token = ACCESS_TOKEN, access_mode = "read_write" })
            local function answer(fn: (string, string) -> (any?, error?))
                api._http = { request = fn }
            end

            answer(function(_method, url)
                return { status_code = 200, url = url, body = '{"id":81234567890,"settings":{"waiting_room":false,"join_before_host":false,"mute_upon_entry":false}}' }, nil
            end)
            local got = service.get_meeting("c1", { meeting_id = "81234567890" })
            local conn = { access_token = ACCESS_TOKEN, timeout_seconds = 30 }

            answer(function()
                return nil, errors.new({ kind = errors.TIMEOUT, message = "request timed out" })
            end)
            local _, post_err = api.create_meeting(conn, "me", { topic = "t" })
            local _, get_err = api.get_meeting(conn, "81234567890")

            answer(function(_method, url)
                return { status_code = 502, url = url, body = "" }, nil
            end)
            local bad_gateway = api.create_meeting(conn, "me", { topic = "t" })

            answer(function(_method, url)
                return { status_code = 201, url = url, body = "" }, nil
            end)
            local empty = api.create_meeting(conn, "me", { topic = "t" })

            answer(function(_method, url)
                return { status_code = 201, url = url, body = "{}" }, nil
            end)
            local shapeless = service.create_meeting("c1", { topic = "t", confirm = true })

            api._http, api._capacity_wrap, service._component = saved_http, saved_cap, saved_cmp

            test.eq(got.meeting.settings.waiting_room, false)
            test.eq(got.meeting.settings.join_before_host, false)
            test.eq(got.meeting.settings.mute_upon_entry, false)
            test.eq(post_err:retryable(), false)
            test.eq(get_err:retryable(), true)
            test.eq(bad_gateway.retryable, false)
            test.eq(empty.retryable, false)
            test.eq(shapeless.retryable, false)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
