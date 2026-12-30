-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive unit tests for kickside/pagerduty HTTP transport, capacity_http
-- Retry-After, api.empty_array(), service reads/writes, allowed_service_ids
-- enforcement, read_only refusal, From: email enforcement, confirm: true guardrails,
-- lossless paginated discover_resources, and Webhooks v3 multi-key HMAC rotation.

local test = require("test")
local json = require("json")
local hash = require("hash")
local api = require("api")
local service = require("service")
local webhook = require("webhook")
local capacity_http = require("capacity_http")

local function with_mocks(cfg: { [string]: any }, http_fn: (string, string, any) -> (any?, error?), body_fn: () -> ())
    local orig_comp = service._component
    local orig_http = api._http
    local orig_cap = api._capacity

    service._component = {
        ACCESS = { READ = 1, WRITE = 2 },
        get_runtime_context = function(cid: string, _req: number)
            if cid == "conn-pd-1" then
                return cfg, nil
            end
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "not found" })
        end,
    }
    api._http = { request = http_fn }
    api._capacity = capacity_http.new({
        owner = {
            invoke = function(_cid: any, op: any) return op() end,
            record = function() return true, nil end,
        },
    })

    local ok, err = pcall(body_fn)
    service._component = orig_comp
    api._http = orig_http
    api._capacity = orig_cap
    if not ok then error(err) end
end

local function ok_reply(url: string, body_tbl: any): { [string]: any }
    return {
        status_code = 200,
        url = url,
        headers = { ["Content-Type"] = "application/json" },
        body = assert(json.encode(body_tbl)),
    }
end

local function define_tests()
    test.describe("pagerduty transport, service, discovery, writes, and webhooks", function()
        test.it("encodes api.empty_array() as [] and rejects 3xx, missing reply.url, cross-origin redirects, and malformed 2xx JSON", function()
            local enc, e_err = api.encode_json_body({ items = api.empty_array(), meta = {} })
            test.is_nil(e_err)
            test.eq(enc, '{"items":[],"meta":{}}')

            -- Retry-After numeric, RFC1123, clamping, and invalid fallback
            test.eq(api.parse_retry_after_ms({ ["Retry-After"] = "7" }), 7000)
            test.eq(api.parse_retry_after_ms({ ["retry-after"] = "9999999" }), api.MAX_RETRY_AFTER_MS)
            test.eq(api.parse_retry_after_ms({ ["Retry-After"] = "not-a-date" }), api.DEFAULT_RATE_LIMIT_MS)

            local cfg = { api_token = "test-pd-token", access_mode = "read_only" }

            -- Missing reply.url fails closed
            with_mocks(cfg, function()
                return { status_code = 200, body = '{"abilities":[]}' }, nil
            end, function()
                local res, err = service.test_connection("conn-pd-1")
                test.is_nil(res)
                test.not_nil(err)
                test.is_true(errors.is(err, errors.PERMISSION_DENIED))
            end)

            -- Cross-origin reply.url fails closed
            with_mocks(cfg, function()
                return { status_code = 200, url = "https://evil.example.com/abilities", body = '{"abilities":[]}' }, nil
            end, function()
                local res, err = service.test_connection("conn-pd-1")
                test.is_nil(res)
                test.not_nil(err)
                test.is_true(errors.is(err, errors.PERMISSION_DENIED))
            end)

            -- 302 redirect fails closed
            with_mocks(cfg, function(_m, url)
                return { status_code = 302, url = url, body = "" }, nil
            end, function()
                local res, err = service.test_connection("conn-pd-1")
                test.is_nil(res)
                test.not_nil(err)
                test.is_true(errors.is(err, errors.PERMISSION_DENIED))
            end)

            -- 5xx body is completely redacted
            with_mocks(cfg, function(_m, url)
                return { status_code = 502, url = url, body = "<html>INTERNAL STACK TRACE test-pd-token</html>" }, nil
            end, function()
                local res, err = service.list_services("conn-pd-1")
                test.is_nil(err)
                test.is_false(res.success)
                test.eq(res.status_code, 502)
                test.eq(res.details, "[REDACTED 5xx response body]")
                test.is_true(tostring(res.error):find("STACK TRACE", 1, true) == nil)
            end)

            -- Empty or malformed 2xx JSON fails closed
            for _, bad_body in ipairs({ "", "   ", "not-json", "[1,2,3]" }) do
                with_mocks(cfg, function(_m, url)
                    return { status_code = 200, url = url, body = bad_body }, nil
                end, function()
                    local res, err = service.list_services("conn-pd-1")
                    test.is_nil(err)
                    test.is_false(res.success)
                    test.eq(res.error_kind, "invalid_response")
                end)
            end
        end)

        test.it("waits for the documented ratelimit-reset seconds after a 429", function()
            with_mocks({ api_token = "test-pd-token", access_mode = "read_only" }, function(_method, url)
                return { status_code = 429, url = url, headers = { ["ratelimit-limit"] = "960", ["ratelimit-remaining"] = "0", ["ratelimit-reset"] = "20" }, body = '{"error":{"message":"Rate Limit Exceeded","code":2020}}' }, nil
            end, function()
                local res = assert(api.get_abilities({ api_token = "test-pd-token" }))
                test.eq(res.retry_after_ms, 20000)
            end)
        end)

        test.it("never retries a write the server may have applied", function()
            local cfg = { api_token = "test-pd-token", from_email = "a@example.com", access_mode = "read_write" }
            local args = { incident_id = "INC1", content = "Note" }
            with_mocks(cfg, function(_method, url)
                return { status_code = 502, url = url, body = "" }, nil
            end, function()
                test.is_false(assert(service.add_incident_note("conn-pd-1", args)).retryable)
                test.is_true(assert(service.list_users("conn-pd-1", {})).retryable)
            end)
            for _, body in ipairs({ "", "<html></html>", "[]", "{}" }) do
                with_mocks(cfg, function(_method, url)
                    return { status_code = 201, url = url, body = body }, nil
                end, function()
                    local res = assert(service.add_incident_note("conn-pd-1", args))
                    test.is_false(res.success, body)
                    test.is_false(res.retryable, body)
                end)
            end
            with_mocks(cfg, function()
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "connection reset" })
            end, function()
                local _, w_err = service.add_incident_note("conn-pd-1", args)
                test.is_false(w_err:retryable())
                local _, r_err = service.list_users("conn-pd-1", {})
                test.is_true(r_err:retryable())
            end)
        end)

        test.it("verifies test_connection via GET /abilities with Token auth and Accept v2 header", function()
            local seen_auth: string? = nil
            local seen_accept: string? = nil
            local seen_url: string? = nil

            with_mocks({
                api_token = "test-pd-token-1",
                access_mode = "read_write",
                from_email = "",
            }, function(method, url, opts)
                test.eq(method, "GET")
                seen_url = url
                seen_auth = opts.headers["Authorization"]
                seen_accept = opts.headers["Accept"]
                return ok_reply(url, { abilities = { "teams", "read_only_users" } }), nil
            end, function()
                local res, err = service.test_connection("conn-pd-1")
                test.is_nil(err)
                test.is_true(res.success)
                test.eq(seen_url, "https://api.pagerduty.com/abilities")
                test.eq(seen_auth, "Token token=test-pd-token-1")
                test.eq(seen_accept, "application/vnd.pagerduty+json;version=2")
                test.eq(res.details.api_origin, "https://api.pagerduty.com")
                test.eq(res.details.region, "us")
                test.eq(res.details.abilities_count, 2)
                test.eq(#res.warnings, 1)
                test.eq(res.warnings[1].reason, "missing_default_from_email")
            end)

            -- EU region routes to https://api.eu.pagerduty.com and reports resolved api_origin
            with_mocks({
                api_token = "test-pd-token-eu",
                region = "eu",
                access_mode = "read_only",
            }, function(method, url)
                test.eq(method, "GET")
                test.eq(url, "https://api.eu.pagerduty.com/abilities")
                return ok_reply(url, { abilities = { "teams" } }), nil
            end, function()
                local res, err = service.test_connection("conn-pd-1")
                test.is_nil(err)
                test.is_true(res.success)
                test.eq(res.details.api_origin, "https://api.eu.pagerduty.com")
                test.eq(res.details.region, "eu")
            end)
        end)

        test.it("fails closed on non-string allowed_service_ids and on offset + limit > 10000 across list and discovery", function()
            -- Non-string allowed_service_ids must fail closed (never silently disable allowlist)
            for _, bad_allow in ipairs({ { "PSVC1" }, 12345, true }) do
                with_mocks({
                    api_token = "test-pd-token-bad",
                    allowed_service_ids = bad_allow,
                    access_mode = "read_only",
                }, function()
                    error("HTTP must not be called when allowed_service_ids is malformed")
                end, function()
                    local res, err = service.list_incidents("conn-pd-1", {})
                    test.is_nil(res)
                    test.not_nil(err)
                    test.is_true(errors.is(err, errors.INVALID))
                end)
            end

            -- Pagination window > 10000 fails closed BEFORE HTTP
            local cfg = { api_token = "test-pd-token-pg", access_mode = "read_only" }
            with_mocks(cfg, function()
                error("HTTP must not be called when offset + limit > 10000")
            end, function()
                local _, e1 = service.list_incidents("conn-pd-1", { offset = 9950, limit = 100 })
                test.is_true(errors.is(e1, errors.INVALID))
                local _, e2 = service.list_incidents("conn-pd-1", { offset = 10000, limit = 25 })
                test.is_true(errors.is(e2, errors.INVALID))
                local _, e3 = service.list_oncalls("conn-pd-1", { offset = 9990, limit = 25 })
                test.is_true(errors.is(e3, errors.INVALID))
                local _, e4 = service.list_services("conn-pd-1", { offset = 10000, limit = 10 })
                test.is_true(errors.is(e4, errors.INVALID))
                local _, e_le = service.list_log_entries("conn-pd-1", { offset = 9950, limit = 100 })
                test.is_true(errors.is(e_le, errors.INVALID))

                -- date_range='all' combined with since fails closed
                local _, e5 = service.list_incidents("conn-pd-1", { date_range = "all", since = "2026-12-28T00:00:00Z" })
                test.is_true(errors.is(e5, errors.INVALID))

                -- discover_resources cursor at offset >= 10000 fails closed
                local d1, de1 = service.discover_resources("conn-pd-1", { cursor = "k=1:o=10000:s=0" })
                test.is_nil(de1)
                test.is_false(d1.success)
                test.is_true(tostring(d1.error):find("pagination_limit_exceeded", 1, true) ~= nil)
            end)

            -- discover_resources fails closed when upstream sets more=true at offset 9950 + 50 rows = 10000
            with_mocks(cfg, function(_m, url)
                test.is_true(url:find("limit=50", 1, true) ~= nil)
                local rows: { any } = {}
                for i = 1, 50 do
                    rows[i] = { id = "PS" .. tostring(i), name = "Svc " .. tostring(i) }
                end
                return ok_reply(url, { services = rows, more = true }), nil
            end, function()
                local d2, de2 = service.discover_resources("conn-pd-1", { type = "pagerduty_service", cursor = "k=1:o=9950:s=0" })
                test.is_nil(de2)
                test.is_false(d2.success)
                test.is_true(tostring(d2.error):find("pagination_limit_exceeded", 1, true) ~= nil)
            end)

            -- Verifies list_log_entries sends is_overview=true, include[]=incidents, and enforces allowed_service_ids
            with_mocks({
                api_token = "test-pd-token-le",
                access_mode = "read_only",
                allowed_service_ids = "PSVC1",
            }, function(method, url)
                test.eq(method, "GET")
                test.is_true(url:find("/log_entries?", 1, true) ~= nil)
                test.is_true(url:find("is_overview=true", 1, true) ~= nil)
                test.is_true(url:find("include%5B%5D=incidents", 1, true) ~= nil)
                return ok_reply(url, {
                    log_entries = {
                        {
                            id = "LE1",
                            type = "resolve_log_entry",
                            created_at = "2026-12-28T10:20:00Z",
                            incident = { id = "INC1", title = "Allowed", status = "resolved", urgency = "high", service = { id = "PSVC1", summary = "Payments" } },
                        },
                        {
                            id = "LE2",
                            type = "resolve_log_entry",
                            created_at = "2026-12-28T10:21:00Z",
                            incident = { id = "INC_OTHER", title = "Blocked", status = "resolved", urgency = "high", service = { id = "PSVC_OTHER", summary = "Other" } },
                        },
                        {
                            id = "LE3",
                            type = "acknowledge_log_entry",
                            created_at = "2026-12-28T10:22:00Z",
                            incident = { id = "INC_STUB", type = "incident_reference" },
                        },
                    },
                    limit = 25,
                    offset = 0,
                    more = false,
                }), nil
            end, function()
                local le_res, le_err = service.list_log_entries("conn-pd-1", { since = "2026-12-28T10:15:00Z" })
                test.is_nil(le_err)
                test.is_true(le_res.success)
                test.eq(#le_res.log_entries, 1)
                test.eq(le_res.log_entries[1].incident.id, "INC1")
                test.eq(le_res.log_entries[1].incident.status, "resolved")
            end)
        end)

        test.it("enforces allowed_service_ids across list_incidents, get_incident, list_incident_notes, list_services, and writes", function()
            local cfg = {
                api_token = "test-pd-token-2",
                from_email = "oncall@acme.com",
                access_mode = "read_write",
                allowed_service_ids = "PSVC1, PSVC2",
            }
            local calls = 0
            with_mocks(cfg, function(method, url, _opts)
                calls = calls + 1
                if method == "GET" and url:find("/incidents?", 1, true) then
                    -- Verify allowlist service_ids[] were injected automatically
                    test.is_true(url:find("PSVC1", 1, true) ~= nil)
                    test.is_true(url:find("PSVC2", 1, true) ~= nil)
                    return ok_reply(url, {
                        incidents = {
                            { id = "INC1", incident_number = 1, title = "Allowed", status = "triggered", urgency = "high", service = { id = "PSVC1", summary = "Payments" } },
                            { id = "INC_LEAK", incident_number = 2, title = "Disallowed", status = "triggered", urgency = "high", service = { id = "PSVC_OTHER", summary = "Secret" } },
                        },
                        limit = 25, offset = 0, more = false,
                    }), nil
                elseif method == "GET" and url == "https://api.pagerduty.com/incidents/INC_FORBID" then
                    return ok_reply(url, {
                        incident = { id = "INC_FORBID", title = "Other", status = "triggered", urgency = "high", service = { id = "PSVC_OTHER", summary = "Other" } },
                    }), nil
                elseif method == "GET" and url == "https://api.pagerduty.com/incidents/INC1" then
                    return ok_reply(url, {
                        incident = { id = "INC1", title = "Allowed", status = "triggered", urgency = "high", service = { id = "PSVC1", summary = "Payments" } },
                    }), nil
                elseif method == "GET" and url == "https://api.pagerduty.com/incidents/INC1/notes" then
                    return ok_reply(url, {
                        notes = { { id = "N1", content = "Investigating", created_at = "2026-12-28T01:00:00Z" } },
                    }), nil
                elseif method == "GET" and url:find("/incidents/INC1/log_entries", 1, true) then
                    return ok_reply(url, {
                        log_entries = { { id = "L1", type = "trigger_log_entry", summary = "Triggered" } },
                    }), nil
                elseif method == "GET" and url:find("/services", 1, true) then
                    return ok_reply(url, {
                        services = {
                            { id = "PSVC1", name = "Payments" },
                            { id = "PSVC_OTHER", name = "Forbidden" },
                        },
                        more = false,
                    }), nil
                end
                error("unexpected HTTP call: " .. method .. " " .. url)
            end, function()
                -- Explicit forbidden service_ids in list_incidents fails BEFORE HTTP
                local before = calls
                local _, f_err = service.list_incidents("conn-pd-1", { service_ids = { "PSVC_OTHER" } })
                test.not_nil(f_err)
                test.is_true(errors.is(f_err, errors.PERMISSION_DENIED))
                test.eq(calls, before)

                -- Unscoped list_incidents injects allowlist AND post-filters any extra rows
                local list_res, l_err = service.list_incidents("conn-pd-1", {})
                test.is_nil(l_err)
                test.is_true(list_res.success)
                test.eq(#list_res.incidents, 1)
                test.eq(list_res.incidents[1].id, "INC1")

                -- get_incident on forbidden service fails closed without fetching notes/log_entries
                local _, gi_err = service.get_incident("conn-pd-1", { incident_id = "INC_FORBID" })
                test.not_nil(gi_err)
                test.is_true(errors.is(gi_err, errors.PERMISSION_DENIED))

                -- get_incident on allowed service returns incident + notes + log_entries
                local gi_res, gi_ok_err = service.get_incident("conn-pd-1", { incident_id = "INC1" })
                test.is_nil(gi_ok_err)
                test.is_true(gi_res.success)
                test.eq(#gi_res.notes, 1)
                test.eq(#gi_res.log_entries, 1)

                -- list_incident_notes on forbidden service fails closed
                local _, ln_err = service.list_incident_notes("conn-pd-1", { incident_id = "INC_FORBID" })
                test.not_nil(ln_err)
                test.is_true(errors.is(ln_err, errors.PERMISSION_DENIED))

                -- list_services filters to allowed_service_ids
                local svcs, s_err = service.list_services("conn-pd-1", {})
                test.is_nil(s_err)
                test.eq(#svcs.services, 1)
                test.eq(svcs.services[1].id, "PSVC1")

                -- trigger_incident on forbidden service fails BEFORE HTTP
                local b2 = calls
                local _, tr_err = service.trigger_incident("conn-pd-1", { service_id = "PSVC_OTHER", title = "Test" })
                test.not_nil(tr_err)
                test.is_true(errors.is(tr_err, errors.PERMISSION_DENIED))
                test.eq(calls, b2)

                -- create_maintenance_window rejects if ANY service_id is outside allowlist
                local b3 = calls
                local _, mw_err = service.create_maintenance_window("conn-pd-1", {
                    service_ids = { "PSVC1", "PSVC_OTHER" },
                    start_time = "2026-12-29T01:00:00Z",
                    end_time = "2026-12-29T02:00:00Z",
                    description = "DB upgrade",
                    confirm = true,
                })
                test.not_nil(mw_err)
                test.is_true(errors.is(mw_err, errors.PERMISSION_DENIED))
                test.eq(calls, b3)
            end)
        end)

        test.it("executes all 6 write operations with From header, read_only refusal, and confirm: true guardrails", function()
            -- read_only connection refuses writes before any HTTP call
            with_mocks({ api_token = "test-pd-token-ro", from_email = "a@acme.com", access_mode = "read_only" }, function()
                error("HTTP must not be called in read_only mode")
            end, function()
                local _, e1 = service.trigger_incident("conn-pd-1", { service_id = "PSVC1", title = "Down" })
                test.is_true(errors.is(e1, errors.PERMISSION_DENIED))
                local _, e2 = service.acknowledge_incident("conn-pd-1", { incident_id = "INC1" })
                test.is_true(errors.is(e2, errors.PERMISSION_DENIED))
                local _, e3 = service.add_incident_note("conn-pd-1", { incident_id = "INC1", content = "Note" })
                test.is_true(errors.is(e3, errors.PERMISSION_DENIED))
            end)

            -- Missing From email fails with INVALID
            with_mocks({ api_token = "test-pd-token-rw", access_mode = "read_write" }, function()
                error("HTTP must not be called without From email")
            end, function()
                local _, fe = service.acknowledge_incident("conn-pd-1", { incident_id = "INC1" })
                test.is_true(errors.is(fe, errors.INVALID))
            end)

            -- Happy path for all 6 writes + confirm: true enforcement
            local seen_requests: { { method: string, url: string, from: string?, body: any } } = {}
            with_mocks({
                api_token = "test-pd-token-rw",
                from_email = "default-responder@acme.com",
                access_mode = "read_write",
            }, function(method, url, opts)
                local decoded = opts.body and assert(json.decode(opts.body)) or nil
                seen_requests[#seen_requests + 1] = { method = method, url = url, from = opts.headers["From"], body = decoded }
                if method == "POST" and url == "https://api.pagerduty.com/incidents" then
                    return ok_reply(url, { incident = { id = "INC_NEW", title = decoded.incident.title, status = "triggered", urgency = "high", incident_key = decoded.incident.incident_key, service = { id = "PSVC1", summary = "Payments" } } }), nil
                elseif method == "PUT" and url == "https://api.pagerduty.com/incidents/INC_NEW" then
                    return ok_reply(url, { incident = { id = "INC_NEW", title = "Outage", status = decoded.incident.status or "acknowledged", urgency = "high", service = { id = "PSVC1", summary = "Payments" } } }), nil
                elseif method == "POST" and url == "https://api.pagerduty.com/incidents/INC_NEW/notes" then
                    return ok_reply(url, { note = { id = "NOTE1", content = decoded.note.content } }), nil
                elseif method == "POST" and url == "https://api.pagerduty.com/maintenance_windows" then
                    return ok_reply(url, { maintenance_window = { id = "MW1", description = decoded.maintenance_window.description, start_time = decoded.maintenance_window.start_time, end_time = decoded.maintenance_window.end_time } }), nil
                end
                error("unexpected write: " .. method .. " " .. url)
            end, function()
                -- confirm: true enforced on resolve, reassign, create_maintenance_window
                local _, r_no = service.resolve_incident("conn-pd-1", { incident_id = "INC_NEW" })
                test.is_true(errors.is(r_no, errors.INVALID))
                local _, ra_no = service.reassign_incident("conn-pd-1", { incident_id = "INC_NEW", assignee_ids = { "PUSR1" } })
                test.is_true(errors.is(ra_no, errors.INVALID))
                local _, mw_no = service.create_maintenance_window("conn-pd-1", {
                    service_ids = { "PSVC1" }, start_time = "2026-12-29T01:00:00Z", end_time = "2026-12-29T02:00:00Z", description = "Upgrade",
                })
                test.is_true(errors.is(mw_no, errors.INVALID))
                test.eq(#seen_requests, 0)

                -- 1. trigger_incident
                local tr = assert(service.trigger_incident("conn-pd-1", {
                    service_id = "PSVC1", title = "DB down", urgency = "high", body = "Connection refused", incident_key = "sentry-9001",
                }))
                test.is_true(tr.success)
                test.eq(tr.incident.id, "INC_NEW")
                test.eq(seen_requests[1].from, "default-responder@acme.com")
                test.eq(seen_requests[1].body.incident.incident_key, "sentry-9001")

                -- 2. acknowledge_incident (with per-call from_email override)
                local ak = assert(service.acknowledge_incident("conn-pd-1", {
                    incident_id = "INC_NEW", from_email = "alice@acme.com",
                }))
                test.is_true(ak.success)
                test.eq(seen_requests[2].from, "alice@acme.com")
                test.eq(seen_requests[2].body.incident.status, "acknowledged")

                -- 3. add_incident_note
                local nt = assert(service.add_incident_note("conn-pd-1", { incident_id = "INC_NEW", content = "Mitigating" }))
                test.is_true(nt.success)
                test.eq(nt.note.content, "Mitigating")

                -- 4. reassign_incident
                local ra = assert(service.reassign_incident("conn-pd-1", {
                    incident_id = "INC_NEW", assignee_ids = { "PUSR2" }, confirm = true,
                }))
                test.is_true(ra.success)
                test.eq(seen_requests[4].body.incident.assignments[1].assignee.id, "PUSR2")

                -- 5. resolve_incident with resolution note
                local rs = assert(service.resolve_incident("conn-pd-1", {
                    incident_id = "INC_NEW", resolution = "Rolled back v2.1", confirm = true,
                }))
                test.is_true(rs.success)
                test.eq(seen_requests[5].body.incident.status, "resolved")
                test.eq(seen_requests[5].body.incident.resolution, "Rolled back v2.1")

                -- 6. create_maintenance_window
                local mw = assert(service.create_maintenance_window("conn-pd-1", {
                    service_ids = { "PSVC1" },
                    start_time = "2026-12-29T01:00:00Z",
                    end_time = "2026-12-29T02:00:00Z",
                    description = "Planned failover",
                    confirm = true,
                }))
                test.is_true(mw.success)
                test.eq(mw.maintenance_window.id, "MW1")
            end)
        end)

        test.it("performs lossless paginated discover_resources across services, escalation_policies, and schedules with mid-page skip", function()
            local cfg = {
                api_token = "test-pd-token-disc",
                access_mode = "read_only",
                allowed_service_ids = "PSVC1, PSVC2, PSVC3",
            }
            with_mocks(cfg, function(_m, url)
                if url:find("/services", 1, true) then
                    return ok_reply(url, {
                        services = {
                            { id = "PSVC1", name = "Payments API" },
                            { id = "PSVC_SKIP", name = "Unallowed API" },
                            { id = "PSVC2", name = "Billing API" },
                            { id = "PSVC3", name = "Orders API" },
                        },
                        more = false,
                    }), nil
                elseif url:find("/escalation_policies", 1, true) then
                    return ok_reply(url, {
                        escalation_policies = {
                            { id = "PEP1", name = "Core On-Call" },
                        },
                        more = false,
                    }), nil
                elseif url:find("/schedules", 1, true) then
                    return ok_reply(url, {
                        schedules = {
                            { id = "PSCH1", name = "Primary Rotation", time_zone = "UTC" },
                        },
                        more = false,
                    }), nil
                end
                error("unexpected discovery url: " .. url)
            end, function()
                -- Walk all 5 allowed resources with limit=2 and verify ZERO lost items and clean termination
                local all_ids: { string } = {}
                local cursor: string? = nil
                local pages = 0
                repeat
                    pages = pages + 1
                    local res, err = service.discover_resources("conn-pd-1", { limit = 2, cursor = cursor })
                    test.is_nil(err)
                    test.is_true(res.success)
                    for _, r in ipairs(res.resources) do
                        all_ids[#all_ids + 1] = r.type .. ":" .. r.id
                    end
                    cursor = res.next_cursor
                until cursor == nil or pages > 10

                test.eq(#all_ids, 5)
                test.eq(all_ids[1], "pagerduty_service:PSVC1")
                test.eq(all_ids[2], "pagerduty_service:PSVC2")
                test.eq(all_ids[3], "pagerduty_service:PSVC3")
                test.eq(all_ids[4], "pagerduty_escalation_policy:PEP1")
                test.eq(all_ids[5], "pagerduty_schedule:PSCH1")
            end)

            -- Fail closed on non-403 error in discover_resources
            with_mocks(cfg, function(_m, url)
                return { status_code = 500, url = url, body = "boom" }, nil
            end, function()
                local res, err = service.discover_resources("conn-pd-1", {})
                test.is_nil(err)
                test.is_false(res.success)
            end)
        end)

        test.it("verifies PagerDuty Webhooks v3 comma-separated v1=<hex> signatures supporting key rotation", function()
            local secret = "pd-webhook-signing-secret"
            local body = '{"event":{"event_type":"incident.triggered","data":{"id":"INC1"}}}'
            local good_hex = assert(hash.hmac_sha256(body, secret))
            local stale_hex = assert(hash.hmac_sha256(body, "old-rotated-secret"))

            -- Single valid v1 signature
            local ok1, e1 = webhook.verify_signature(body, "v1=" .. good_hex, secret)
            test.is_nil(e1)
            test.is_true(ok1)

            -- Rotated multi-key header (stale key first, active key second)
            local ok2, e2 = webhook.verify_signature(body, "v1=" .. stale_hex .. ", v1=" .. string.upper(good_hex), secret)
            test.is_nil(e2)
            test.is_true(ok2)

            -- Tampered body or wrong version fails cleanly
            local ok3, e3 = webhook.verify_signature(body .. " ", "v1=" .. good_hex, secret)
            test.is_nil(e3)
            test.is_false(ok3)

            local ok4, e4 = webhook.verify_signature(body, "v2=" .. good_hex, secret)
            test.is_nil(e4)
            test.is_false(ok4)

            local ok5, e5 = webhook.verify_signature(body, "v1=not-hex", secret)
            test.is_nil(e5)
            test.is_false(ok5)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
