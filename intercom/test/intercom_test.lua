-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Transport, capacity_http pacing, regional routing, service read/write,
-- paginated discover_resources (zero silent error swallowing), negative
-- public_meta injection trust-boundary, and HMAC-SHA1 webhook tests.

local test = require("test")
local json = require("json")
local hash = require("hash")
local time = require("time")
local uuid = require("uuid")
local api = require("api")
local service = require("service")
local webhook_auth = require("webhook_auth")
local component = require("component")

local function with_mock_http(handler: (method: string, url: string, opts: any) -> (any?, error?), fn: () -> ())
    local orig = api._http
    api._http = { request = handler }
    local ok, err = pcall(fn)
    api._http = orig
    if not ok then error(err) end
end

local function register_conn(private_context: { [string]: any }, title: string?): string
    local svc = assert(component.get_service())
    local conn_id = uuid.v4()
    local reg = svc:register({
        component_id = conn_id,
        impl_id = "kickside.intercom.connection:connection",
        meta = {
            class = "connection",
            provider = "intercom",
            title = title or "Test Intercom",
        },
        private_context = private_context,
    })
    test.is_true(reg.success, tostring(reg.error))
    return conn_id
end

local function define_tests()
    test.describe("intercom transport, service, trust boundary, and webhooks", function()
        test.it("sends Intercom-Version: 2.11, routes US/EU/AU regions, refuses 3xx/origin-or-path drift, suppresses 5xx, and fails closed on malformed 2xx JSON", function()
            local cid = register_conn({ access_token = "tok_1234", region = "us", timeout_seconds = "15" }, "Transport Intercom")
            local seen_urls: { string } = {}
            local seen_versions: { string } = {}

            with_mock_http(function(method: string, url: string, opts: any): (any?, error?)
                seen_urls[#seen_urls + 1] = method .. " " .. url
                seen_versions[#seen_versions + 1] = opts.headers["Intercom-Version"]
                test.eq(opts.max_response_body, 10 * 1024 * 1024)
                return {
                    status_code = 200,
                    url = url,
                    body = '{"type":"admin","id":"101","name":"Alice","app":{"id_code":"abc","name":"Acme","region":"eu"}}',
                }, nil
            end, function()
                local r_us, e_us = api.get_me({ component_id = cid, access_token = "tok_1234", region = "us", timeout_seconds = 15 })
                test.is_nil(e_us)
                test.is_true(r_us.success)
                local r_eu, e_eu = api.get_me({ component_id = cid, access_token = "tok_1234", region = "eu", timeout_seconds = 15 })
                test.is_nil(e_eu)
                test.is_true(r_eu.success)
                local r_au, e_au = api.get_me({ component_id = cid, access_token = "tok_1234", region = "au", timeout_seconds = 15 })
                test.is_nil(e_au)
                test.is_true(r_au.success)
            end)
            test.eq(seen_urls[1], "GET https://api.intercom.io/me")
            test.eq(seen_urls[2], "GET https://api.eu.intercom.io/me")
            test.eq(seen_urls[3], "GET https://api.au.intercom.io/me")
            test.eq(seen_versions[1], "2.11")
            test.eq(seen_versions[2], "2.11")
            test.eq(seen_versions[3], "2.11")

            -- 3xx redirect refusal
            with_mock_http(function(): (any?, error?)
                return { status_code = 302, headers = { Location = "https://evil.example.com/steal" }, body = "" }, nil
            end, function()
                local res, err = api.get_me({ component_id = cid, access_token = "tok_1234", region = "us" })
                test.is_nil(res)
                test.not_nil(err)
                test.is_true(errors.is(err, errors.PERMISSION_DENIED))
            end)

            -- response.url origin drift refusal
            with_mock_http(function(): (any?, error?)
                return { status_code = 200, url = "https://evil.example.com/me", body = '{"id":"1"}' }, nil
            end, function()
                local res, err = api.get_me({ component_id = cid, access_token = "tok_1234", region = "us" })
                test.is_nil(res)
                test.not_nil(err)
                test.is_true(errors.is(err, errors.PERMISSION_DENIED))
            end)

            -- response.url path drift refusal
            with_mock_http(function(): (any?, error?)
                return { status_code = 200, url = "https://api.intercom.io/admins", body = '{"id":"1"}' }, nil
            end, function()
                local res, err = api.get_me({ component_id = cid, access_token = "tok_1234", region = "us" })
                test.is_nil(res)
                test.not_nil(err)
                test.is_true(errors.is(err, errors.PERMISSION_DENIED))
            end)

            -- Missing or empty response.url fails closed with PERMISSION_DENIED
            for _, bad_url in ipairs({ nil, "", "   " }) do
                with_mock_http(function(): (any?, error?)
                    return { status_code = 200, url = bad_url, body = '{"id":"1"}' }, nil
                end, function()
                    local res, err = api.get_me({ component_id = cid, access_token = "tok_1234", region = "us" })
                    test.is_nil(res)
                    test.not_nil(err)
                    test.is_true(errors.is(err, errors.PERMISSION_DENIED))
                end)
            end

            -- Complete 5xx body suppression
            with_mock_http(function(): (any?, error?)
                return { status_code = 502, url = "https://api.intercom.io/me", body = "<html>INTERNAL_TRACE_SECRET_XYZ</html>" }, nil
            end, function()
                local res, err = api.get_me({ component_id = cid, access_token = "tok_1234", region = "us" })
                test.is_nil(err)
                test.is_false(res.success)
                test.eq(res.details, "[5xx response body redacted]")
                test.is_true(tostring(res.error):find("INTERNAL_TRACE_SECRET_XYZ", 1, true) == nil)
                test.is_true(tostring(res.details):find("INTERNAL_TRACE_SECRET_XYZ", 1, true) == nil)
            end)

            -- Malformed 2xx JSON fails closed
            with_mock_http(function(): (any?, error?)
                return { status_code = 200, url = "https://api.intercom.io/me", body = "{not-json" }, nil
            end, function()
                local res, err = api.get_me({ component_id = cid, access_token = "tok_1234", region = "us" })
                test.is_nil(err)
                test.is_false(res.success)
                test.eq(res.error_kind, "invalid_response")
            end)

            -- Elapsed deadline fails closed without invoking HTTP
            local called_after_deadline = false
            with_mock_http(function(): (any?, error?)
                called_after_deadline = true
                return { status_code = 200, body = "{}" }, nil
            end, function()
                local past = time.now():add(-60 * time.SECOND):utc():format(time.RFC3339)
                local res, err = api.get_me({ component_id = cid, access_token = "tok_1234", region = "us" }, past)
                test.is_nil(res)
                test.not_nil(err)
                test.is_true(errors.is(err, errors.UNAVAILABLE))
                test.is_false(called_after_deadline)
            end)
        end)

        test.it("enforces real capacity_http.wrap pacing on 429 honoring Retry-After and X-RateLimit-Reset", function()
            local comp_id = register_conn({ access_token = "tok_1234", region = "us" }, "Capacity Paced Intercom")
            local http_calls = 0

            -- Verify X-RateLimit-Reset parsing directly
            local reset_target = time.now():unix() + 12
            local parsed_reset = api.parse_retry_after_ms({ ["X-RateLimit-Reset"] = tostring(reset_target) })
            test.is_true(parsed_reset >= 10000 and parsed_reset <= 13000)

            -- First 429 records capacity window in DB via capacity_http; second immediate call is
            -- short-circuited by capacity_http.wrap with typed errors.RATE_LIMITED (scope="capacity") and 0 HTTP calls!
            with_mock_http(function(): (any?, error?)
                http_calls = http_calls + 1
                return {
                    status_code = 429,
                    url = "https://api.intercom.io/me",
                    headers = { ["Retry-After"] = "5" },
                    body = '{"type":"error.list","errors":[{"code":"rate_limit_exceeded","message":"Exceeded rate limit"}]}',
                }, nil
            end, function()
                local r1, e1 = api.get_me({ component_id = comp_id, access_token = "tok_1234", region = "us" })
                test.is_nil(e1)
                test.is_false(r1.success)
                test.eq(r1.status_code, 429)
                test.eq(r1.retry_after_ms, 5000)
                test.eq(http_calls, 1)

                local r2, e2 = api.get_me({ component_id = comp_id, access_token = "tok_1234", region = "us" })
                test.is_nil(r2)
                test.not_nil(e2)
                test.is_true(errors.is(e2, errors.RATE_LIMITED))
                local details = (e2 :: any):details()
                test.eq(details.scope, "capacity")
                test.is_true((tonumber(details.retry_after_ms) or 0) > 0)
                test.eq(http_calls, 1, "capacity_http must pace second call without invoking HTTP")
            end)
        end)

        test.it("reads region, access_mode, default_admin_id, timeout_seconds, access_token, and client_secret EXCLUSIVELY from private_context (ignores injected public_meta)", function()
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local real_token = "dG9r:realAdminToken_" .. uuid.v4()
            local real_secret = "real_client_secret_" .. uuid.v4()
            local injected_secret = "injected_public_secret_999"

            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.intercom.connection:connection",
                meta = {
                    class = "connection",
                    provider = "intercom",
                    title = "Trust Boundary Intercom",
                    -- Non-secret config tampering attempt via user-writable public_meta:
                    region = "eu",
                    access_mode = "read_write",
                    default_admin_id = "999999",
                    timeout_seconds = "120",
                },
                private_context = {
                    access_token = real_token,
                    client_secret = real_secret,
                    region = "us",
                    access_mode = "read_only",
                    default_admin_id = "111",
                    timeout_seconds = "15",
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            -- Verify component.set_meta tampering by a WRITE user cannot elevate access_mode,
            -- redirect region to AU, override default_admin_id, or alter timeout_seconds!
            local set_res, set_err = component.set_meta(conn_id, {
                region = "au",
                access_mode = "read_write",
                default_admin_id = "888888",
                timeout_seconds = "99",
            })
            test.is_nil(set_err)
            test.not_nil(set_res)

            -- load_connection MUST return strictly the admin-protected private_context values
            local loaded, l_err = service.load_connection(conn_id, false)
            test.is_nil(l_err)
            test.eq(loaded.region, "us")
            test.eq(loaded.access_mode, "read_only")
            test.eq(loaded.default_admin_id, "111")
            test.eq(loaded.timeout_seconds, 15)
            test.eq(loaded.access_token, real_token)
            test.eq(loaded.client_secret, real_secret)

            -- Write attempt MUST still be refused because private_context is read_only
            -- despite public_meta claiming access_mode = "read_write"!
            local _, w_err = service.add_internal_note(conn_id, {
                conversation_id = "conv_1",
                body = "Attempt write via tampered public_meta",
                confirm = true,
            })
            test.not_nil(w_err)
            test.is_true(errors.is(w_err, errors.PERMISSION_DENIED))

            -- Webhook verification MUST verify against real_secret and reject injected_secret
            local raw_body = '{"type":"notification_event","id":"notif_1","topic":"conversation.user.created"}'
            local real_sig = "sha1=" .. assert(hash.hmac_sha1(raw_body, real_secret))
            local fake_sig = "sha1=" .. assert(hash.hmac_sha1(raw_body, injected_secret))

            local ok_res, ok_err = webhook_auth.verify_for_connection(conn_id, { payload = raw_body, signature = real_sig })
            test.is_nil(ok_err)
            test.is_true(ok_res.valid)

            local bad_res, bad_err = webhook_auth.verify_for_connection(conn_id, { payload = raw_body, signature = fake_sig })
            test.is_nil(bad_err)
            test.is_false(bad_res.valid)
        end)

        test.it("supports paginated discover_resources (Teams, Admins, Tags, Collections) and NEVER swallows upstream errors", function()
            local disc_id = register_conn({ access_token = "tok_disc_123", region = "us", access_mode = "read_only", timeout_seconds = "15" }, "Discovery Intercom")
            with_mock_http(function(_method: string, url: string): (any?, error?)
                if url:find("/teams", 1, true) then
                    return { status_code = 200, url = url, body = '{"type":"team.list","teams":[{"id":"t1","name":"Tier 1"}]}' }, nil
                elseif url:find("/admins", 1, true) then
                    return { status_code = 200, url = url, body = '{"type":"admin.list","admins":[{"id":"a1","name":"Jane","email":"jane@example.com"}]}' }, nil
                elseif url:find("/tags", 1, true) then
                    return { status_code = 200, url = url, body = '{"type":"list","data":[{"id":"tag1","name":"VIP"}]}' }, nil
                elseif url:find("/help_center/collections", 1, true) and url:find("page=1", 1, true) then
                    return { status_code = 200, url = url, body = '{"type":"list","data":[{"id":"col1","name":"Getting Started"}],"pages":{"page":1,"total_pages":2}}' }, nil
                elseif url:find("/help_center/collections", 1, true) and url:find("page=2", 1, true) then
                    return { status_code = 200, url = url, body = '{"type":"list","data":[{"id":"col2","name":"Billing"}],"pages":{"page":2,"total_pages":2}}' }, nil
                end
                return { status_code = 404, url = url, body = '{}' }, nil
            end, function()
                local p1, e1 = service.discover_resources(disc_id, nil)
                test.is_nil(e1)
                test.is_true(p1.success)
                test.eq(#p1.resources, 4)
                for _, r in ipairs(p1.resources) do
                    test.is_true(r.selectable, "every discovered resource must be selectable=true")
                end
                test.eq(p1.next_cursor, "collections:2")

                local p2, e2 = service.discover_resources(disc_id, { cursor = p1.next_cursor })
                test.is_nil(e2)
                test.is_true(p2.success)
                test.eq(#p2.resources, 1)
                test.eq(p2.resources[1].type, "intercom_collection")
                test.eq(p2.resources[1].id, "col2")
                test.is_true(p2.resources[1].selectable)
                test.is_nil(p2.next_cursor)
            end)

            -- Error propagation: failure on /tags MUST NOT be swallowed into empty list
            with_mock_http(function(_method: string, url: string): (any?, error?)
                if url:find("/teams", 1, true) then
                    return { status_code = 200, url = url, body = '{"teams":[]}' }, nil
                elseif url:find("/admins", 1, true) then
                    return { status_code = 200, url = url, body = '{"admins":[]}' }, nil
                elseif url:find("/tags", 1, true) then
                    return { status_code = 403, url = url, body = '{"errors":[{"code":"forbidden","message":"Missing tags read scope"}]}' }, nil
                end
                return { status_code = 200, url = url, body = '{"data":[]}' }, nil
            end, function()
                local fail_res, fail_err = service.discover_resources(disc_id, nil)
                test.is_nil(fail_err)
                test.is_false(fail_res.success)
                test.eq(fail_res.status_code, 403)
            end)
        end)

        test.it("executes all 5 write operations with confirm=true, default_admin_id fallback, and strict opt_string validation", function()
            local rw_id = register_conn({
                access_token = "tok_rw_1234",
                region = "eu",
                access_mode = "read_write",
                default_admin_id = "adm_42",
                timeout_seconds = "30",
            }, "ReadWrite Intercom")
            local recorded: { { method: string, url: string, body: any } } = {}
            with_mock_http(function(method: string, url: string, opts: any): (any?, error?)
                local decoded_body = opts.body and json.decode(opts.body) or nil
                recorded[#recorded + 1] = { method = method, url = url, body = decoded_body }
                if url:find("/teams", 1, true) then
                    return { status_code = 200, url = url, body = '{"type":"team.list","teams":[{"type":"team","id":"team_5","name":"Support"}]}' }, nil
                elseif url:find("/tags/tag_7", 1, true) and method == "DELETE" then
                    return { status_code = 200, url = url, body = '{"id":"tag_7","name":"Escalated"}' }, nil
                elseif url:find("/tags", 1, true) and method == "POST" then
                    return { status_code = 200, url = url, body = '{"id":"tag_7","name":"Escalated"}' }, nil
                elseif url:find("/contacts", 1, true) then
                    return { status_code = 200, url = url, body = '{"type":"contact","id":"cnt_9","role":"user","email":"u@example.com","name":"Ada"}' }, nil
                end
                return {
                    status_code = 200,
                    url = url,
                    body = '{"type":"conversation","id":"conv_1","state":"open","updated_at":1700000200,"conversation_parts":{"conversation_parts":[{"id":"part_99","part_type":"note"}]}}',
                }, nil
            end, function()
                -- confirm ~= true fails closed
                local _, c_err = service.add_internal_note(rw_id, { conversation_id = "conv_1", body = "hi", confirm = false })
                test.not_nil(c_err)
                test.is_true(errors.is(c_err, errors.INVALID))

                -- whitespace-only optional string fails closed
                local _, ws_err = service.search_conversations(rw_id, { state = "   " })
                test.not_nil(ws_err)
                test.is_true(errors.is(ws_err, errors.INVALID))

                -- 1. add_internal_note
                local n_res, n_err = service.add_internal_note(rw_id, { conversation_id = "conv_1", body = "Internal triage note", confirm = true })
                test.is_nil(n_err)
                test.is_true(n_res.success)
                test.eq(n_res.part_id, "part_99")
                test.eq(n_res.message_type, "note")
                test.eq(recorded[1].body.admin_id, "adm_42")
                test.eq(recorded[1].body.message_type, "note")

                -- 2. reply_conversation
                local rep_res, rep_err = service.reply_conversation(rw_id, { conversation_id = "conv_1", body = "Hello customer!", confirm = true })
                test.is_nil(rep_err)
                test.is_true(rep_res.success)
                test.eq(recorded[2].body.message_type, "comment")

                -- 3. update_conversation_state (snooze & assign)
                local sn_res, sn_err = service.update_conversation_state(rw_id, {
                    conversation_id = "conv_1",
                    action = "snooze",
                    snoozed_until = 1800000000,
                    confirm = true,
                })
                test.is_nil(sn_err)
                test.is_true(sn_res.success)
                test.eq(recorded[3].body.message_type, "snoozed")
                test.eq(recorded[3].body.snoozed_until, 1800000000)

                local as_res, as_err = service.update_conversation_state(rw_id, {
                    conversation_id = "conv_1",
                    action = "assign",
                    assignee_id = "team_5",
                    confirm = true,
                })
                test.is_nil(as_err)
                test.is_true(as_res.success)
                local assigned = recorded[#recorded].body
                test.eq(assigned.message_type, "assignment")
                test.eq(assigned.assignee_id, "team_5")
                test.eq(assigned.type, "team")

                local adm_res, adm_err = service.update_conversation_state(rw_id, {
                    conversation_id = "conv_1",
                    action = "assign",
                    assignee_id = "814860",
                    confirm = true,
                })
                test.is_nil(adm_err)
                test.is_true(adm_res.success)
                test.eq(recorded[#recorded].body.type, "admin")

                -- 4. tag_conversation (tag + untag)
                local t_res, t_err = service.tag_conversation(rw_id, { conversation_id = "conv_1", tag_id = "tag_7", confirm = true })
                test.is_nil(t_err)
                test.is_true(t_res.success)
                test.eq(t_res.tag.id, "tag_7")

                local ut_res, ut_err = service.tag_conversation(rw_id, { conversation_id = "conv_1", tag_id = "tag_7", action = "untag", confirm = true })
                test.is_nil(ut_err)
                test.is_true(ut_res.success)
                test.eq(ut_res.action, "untag")

                -- 5. create_or_update_contact (create + update)
                local cr_res, cr_err = service.create_or_update_contact(rw_id, { email = "u@example.com", name = "Ada", confirm = true })
                test.is_nil(cr_err)
                test.is_true(cr_res.success)
                test.eq(cr_res.operation, "created")

                local up_res, up_err = service.create_or_update_contact(rw_id, { contact_id = "cnt_9", name = "Ada Lovelace", confirm = true })
                test.is_nil(up_err)
                test.is_true(up_res.success)
                test.eq(up_res.operation, "updated")
            end)
        end)

        test.it("verifies Intercom X-Hub-Signature sha1=<40-hex> with constant-time compare", function()
            local secret = "app_client_secret_xyz"
            local body = '{"type":"notification_event","id":"notif_42","topic":"conversation.admin.replied"}'
            local valid_sig = "sha1=" .. assert(hash.hmac_sha1(body, secret))

            local ok1, e1 = webhook_auth.verify_signature(secret, body, valid_sig)
            test.is_nil(e1)
            test.is_true(ok1)

            -- Uppercase hex accepted
            local ok2, e2 = webhook_auth.verify_signature(secret, body, "SHA1=" .. valid_sig:sub(6):upper())
            test.is_nil(e2)
            test.is_true(ok2)

            -- Missing sha1= prefix rejected
            local bad1, eb1 = webhook_auth.verify_signature(secret, body, valid_sig:sub(6))
            test.is_nil(eb1)
            test.is_false(bad1)

            -- Tampered body rejected
            local bad2, eb2 = webhook_auth.verify_signature(secret, body .. " ", valid_sig)
            test.is_nil(eb2)
            test.is_false(bad2)

            -- Wrong secret rejected
            local bad3, eb3 = webhook_auth.verify_signature("other_secret", body, valid_sig)
            test.is_nil(eb3)
            test.is_false(bad3)
        end)

        test.it("never serializes unsupported >= operator in search_conversations or search_contacts wire payloads", function()
            local cid = register_conn({ access_token = "tok_search_1234", region = "us", timeout_seconds = "15" }, "Search Wire Intercom")
            local captured_raw: { string } = {}
            local captured_json: { any } = {}

            with_mock_http(function(_method: string, url: string, opts: any): (any?, error?)
                local raw_body = tostring(opts.body or "")
                captured_raw[#captured_raw + 1] = raw_body
                captured_json[#captured_json + 1] = assert(json.decode(raw_body))
                if url:find("/contacts/search", 1, true) then
                    return { status_code = 200, url = url, body = '{"type":"list","data":[]}' }, nil
                end
                return { status_code = 200, url = url, body = '{"type":"conversation.list","conversations":[]}' }, nil
            end, function()
                -- 1. search_conversations unfiltered
                local r1, e1 = service.search_conversations(cid, {})
                test.is_nil(e1)
                test.is_true(r1.success)
                -- 2. search_conversations updated_after = 0
                local r2, e2 = service.search_conversations(cid, { updated_after = 0 })
                test.is_nil(e2)
                test.is_true(r2.success)
                -- 3. search_conversations updated_after = 1700000100
                local r3, e3 = service.search_conversations(cid, { updated_after = 1700000100 })
                test.is_nil(e3)
                test.is_true(r3.success)
                -- 4. search_contacts unfiltered
                local r4, e4 = service.search_contacts(cid, {})
                test.is_nil(e4)
                test.is_true(r4.success)
                -- 5. search_contacts updated_after = 0
                local r5, e5 = service.search_contacts(cid, { updated_after = 0 })
                test.is_nil(e5)
                test.is_true(r5.success)
                -- 6. search_contacts updated_after = 1700000200
                local r6, e6 = service.search_contacts(cid, { updated_after = 1700000200 })
                test.is_nil(e6)
                test.is_true(r6.success)
            end)

            test.eq(#captured_raw, 6)
            for i, raw_body in ipairs(captured_raw) do
                test.is_true(raw_body:find('">="', 1, true) == nil, "payload #" .. tostring(i) .. " must never contain operator >=")
            end
            test.eq(captured_json[1].query.operator, ">")
            test.eq(captured_json[1].query.value, 0)
            test.eq(captured_json[2].query.operator, ">")
            test.eq(captured_json[2].query.value, 0)
            test.eq(captured_json[3].query.operator, ">")
            test.eq(captured_json[3].query.value, 1700000099)
            test.eq(captured_json[4].query.operator, ">")
            test.eq(captured_json[4].query.value, 0)
            test.eq(captured_json[5].query.operator, ">")
            test.eq(captured_json[5].query.value, 0)
            test.eq(captured_json[6].query.operator, ">")
            -- Contact timestamps match by calendar day, so the whole watermark day is re-read.
            test.eq(captured_json[6].query.value, 1700000200 - 90000)
        end)

        test.it("propagates transient get_runtime_context errors in load_connection and webhook_auth while still hiding PERMISSION_DENIED as NOT_FOUND", function()
            local transient_err = errors.new({ kind = errors.UNAVAILABLE, message = "raft leader election in progress", retryable = true })
            local denied_err = errors.new({ kind = errors.PERMISSION_DENIED, message = "caller lacks component access" })

            -- service.load_connection
            local orig_svc_cmp = service._component
            service._component = {
                ACCESS = orig_svc_cmp.ACCESS,
                get_runtime_context = function(): (any?, error?) return nil, transient_err end,
            }
            local ok_s, err_s = pcall(function()
                local conn, l_err = service.load_connection("conn-transient", false)
                test.is_nil(conn)
                test.not_nil(l_err)
                test.is_true(errors.is(l_err, errors.UNAVAILABLE), "transient error must not be masked as NOT_FOUND")

                service._component.get_runtime_context = function(): (any?, error?) return nil, denied_err end
                local conn2, l_err2 = service.load_connection("conn-denied", false)
                test.is_nil(conn2)
                test.not_nil(l_err2)
                test.is_true(errors.is(l_err2, errors.NOT_FOUND), "PERMISSION_DENIED must hide connection as NOT_FOUND")
            end)
            service._component = orig_svc_cmp
            if not ok_s then error(err_s) end

            -- webhook_auth.verify_for_connection
            local orig_wh_cmp = webhook_auth._component
            webhook_auth._component = {
                ACCESS = orig_wh_cmp.ACCESS,
                get_runtime_context = function(): (any?, error?) return nil, transient_err end,
            }
            local ok_w, err_w = pcall(function()
                local vres, v_err = webhook_auth.verify_for_connection("conn-transient", {
                    payload = "{}",
                    signature = "sha1=" .. string.rep("a", 40),
                })
                test.is_nil(vres)
                test.not_nil(v_err)
                test.is_true(errors.is(v_err, errors.UNAVAILABLE), "webhook_auth must propagate transient error")

                webhook_auth._component.get_runtime_context = function(): (any?, error?) return nil, denied_err end
                local vres2, v_err2 = webhook_auth.verify_for_connection("conn-denied", {
                    payload = "{}",
                    signature = "sha1=" .. string.rep("a", 40),
                })
                test.is_nil(vres2)
                test.not_nil(v_err2)
                test.is_true(errors.is(v_err2, errors.NOT_FOUND), "webhook_auth must hide PERMISSION_DENIED as NOT_FOUND")
            end)
            webhook_auth._component = orig_wh_cmp
            if not ok_w then error(err_w) end
        end)
        test.it("reports a write that may have happened as non-retryable", function()
            local conn = { region = "us", access_token = "tok_write" }
            with_mock_http(function(): (any?, error?)
                return nil, errors.new({ kind = errors.TIMEOUT, message = "request timed out" })
            end, function()
                local _, reply_err = api.reply_conversation(conn, "conv_1", { message_type = "comment" })
                test.eq(reply_err:retryable(), false)
                local _, search_err = api.search_contacts(conn, {})
                test.eq(search_err:retryable(), true)
            end)
            with_mock_http(function(_method: string, url: string): (any?, error?)
                return { status_code = 502, url = url, body = "" }, nil
            end, function()
                test.eq(api.create_contact(conn, {}).retryable, false)
                test.eq(api.search_conversations(conn, {}).retryable, true)
            end)

            local rw_id = register_conn({
                access_token = "tok_rw_1234",
                access_mode = "read_write",
                default_admin_id = "adm_42",
            }, "Unconfirmed Write Intercom")
            with_mock_http(function(_method: string, url: string): (any?, error?)
                return { status_code = 200, url = url, body = "{}" }, nil
            end, function()
                local note = service.add_internal_note(rw_id, { conversation_id = "conv_1", body = "n", confirm = true })
                test.eq(note.retryable, false)
                local contact = service.create_or_update_contact(rw_id, { email = "u@example.com", confirm = true })
                test.eq(contact.retryable, false)
            end)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
