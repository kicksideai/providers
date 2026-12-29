-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Tests for kickside.data:pullable PagerDuty automation sources (pagerduty_incidents,
-- pagerduty_oncalls) — including component_id precedence, req.deadline fallback,
-- strict RFC3339 backfill_since validation, UTC fixed-width source_version,
-- complete coverage for oncalls, stably sorted reconcile.pull_keys, DataError
-- retry_after_ms placement, and output_schema conformance — plus the composable
-- kickside.block/v1 block.escalate_or_triage_incident.

local test = require("test")
local json = require("json")
local registry = require("registry")
local funcs = require("funcs")
local pull_core = require("pull_core")
local escalate_block = require("escalate_block")
local service = require("service")
local api = require("api")
local capacity_http = require("capacity_http")

local function assert_matches_output_schema(port_id: string, payload: { [string]: any })
    local port = assert(registry.get(port_id), port_id)
    local schema = assert(json.decode(port.data.output_schema))
    for _, req_key in ipairs(schema.required or {}) do
        test.not_nil(payload[req_key], port_id .. " missing required payload key: " .. tostring(req_key))
    end
    for k, _ in pairs(payload) do
        test.not_nil(schema.properties[k], port_id .. " emitted undeclared payload key: " .. tostring(k))
    end
end

local function define_tests()
    test.describe("pagerduty pullable automation sources", function()
        test.it("registers pagerduty_incidents and pagerduty_oncalls automation ports and pullable bindings", function()
            local inc_port = assert(registry.get("kickside.pagerduty.source:pagerduty_incidents"))
            test.eq(inc_port.meta.type, "kickside.automation.port")
            test.eq(inc_port.data.binding, "kickside.pagerduty.source:pagerduty_incidents_source")
            test.eq(inc_port.data.reconcile.pull_keys, "kickside.pagerduty.source:pull_incidents_keys")

            local oc_port = assert(registry.get("kickside.pagerduty.source:pagerduty_oncalls"))
            test.eq(oc_port.meta.type, "kickside.automation.port")
            test.eq(oc_port.data.binding, "kickside.pagerduty.source:pagerduty_oncalls_source")
            test.eq(oc_port.data.reconcile.pull_keys, "kickside.pagerduty.source:pull_oncalls_keys")
        end)

        test.it("enforces ambient component_id precedence (deps > ctx > req > config) and req.deadline fallback", function()
            local seen_cid: string? = nil
            local seen_deadline: string? = nil
            local fake_service = {
                list_incidents = function(cid, _opts, deadline)
                    seen_cid = cid
                    seen_deadline = deadline
                    return { success = true, incidents = {}, raw_count = 0, more = false }, nil
                end,
            }

            pull_core.pull_incidents({
                config = { connection_id = "from-config" },
                deadline = "2026-12-30T00:00:00Z",
            }, { service = fake_service })
            test.eq(seen_cid, "from-config")
            test.eq(seen_deadline, "2026-12-30T00:00:00Z")

            pull_core.pull_incidents({
                component_id = "from-req",
                config = { connection_id = "from-config" },
            }, { service = fake_service })
            test.eq(seen_cid, "from-req")

            local orig_ctx = pull_core._ctx
            pull_core._ctx = {
                get = function(k: string)
                    if k == "component_id" then return "from-ctx" end
                    if k == "deadline" then return "2026-12-31T00:00:00Z" end
                    return nil
                end,
            }
            local ok_ctx, ctx_err = pcall(function()
                pull_core.pull_incidents({
                    component_id = "from-req",
                    config = { connection_id = "from-config" },
                }, { service = fake_service })
                test.eq(seen_cid, "from-ctx")
                test.eq(seen_deadline, "2026-12-31T00:00:00Z")

                pull_core.pull_incidents({
                    component_id = "from-req",
                    config = { connection_id = "from-config" },
                }, { component_id = "from-deps", service = fake_service })
                test.eq(seen_cid, "from-deps")
            end)
            pull_core._ctx = orig_ctx
            if not ok_ctx then error(ctx_err) end

            -- Cross-VM ambient ctx component_id overrides empty config.connection_id
            local page, call_err = funcs.new()
                :with_context({ component_id = "nonexistent-ctx-conn" })
                :call("kickside.pagerduty.source:pull_incidents", {
                    cursor = nil,
                    config = { connection_id = "" },
                })
            test.is_nil(call_err)
            test.is_false(page.success)
            test.eq(page.error.code, "not_found")
        end)

        test.it("backfills via date_range=all, deltas via /log_entries (catching older incident resolving), keeps exact pull_incidents_keys parity, and maps 400/422 non-retriable", function()
            local never_called = {
                list_incidents = function() error("must not call list_incidents") end,
                list_log_entries = function() error("must not call list_log_entries") end,
            }
            for _, bad in ipairs({ "not-a-date", "2026/12/28" }) do
                local res = assert(pull_core.pull_incidents({
                    config = { connection_id = "conn-1", backfill_since = bad },
                }, { service = never_called }))
                test.is_false(res.success)
                test.eq(res.error.code, "invalid_config")
                test.is_false(res.error.retriable)
            end

            -- Incident with created_at < backfill_since <= last_status_change_at MUST be included
            -- by BOTH pull_incidents backfill AND pull_incidents_keys (both send date_range="all", never `since`).
            local seen_backfill_opts: any = nil
            local seen_keys_opts: any = nil
            local seen_log_opts: any = nil
            local backfill_rows: { any } = {
                {
                    id = "INC_OLD",
                    incident_number = 10,
                    title = "Long-lived DB failover",
                    status = "acknowledged",
                    urgency = "high",
                    service = { id = "PSVC1", summary = "Payments API" },
                    escalation_policy = { id = "PEP1", summary = "Core On-Call" },
                    created_at = "2026-12-28T09:00:00Z",
                    last_status_change_at = "2026-12-28T10:15:00Z",
                },
                {
                    id = "INC_TOO_OLD",
                    incident_number = 5,
                    title = "Dormant pre-backfill incident",
                    status = "acknowledged",
                    urgency = "low",
                    service = { id = "PSVC1", summary = "Payments API" },
                    created_at = "2026-12-01T00:00:00Z",
                    last_status_change_at = "2026-12-01T01:00:00Z",
                },
                -- Malformed empty-id row must be skipped cleanly
                {
                    id = "",
                    title = "Corrupt incident row",
                    status = "triggered",
                    urgency = "low",
                    service = { id = "PSVC1", summary = "Payments API" },
                    created_at = "2026-12-28T10:00:00Z",
                },
            }

            local sync_service = {
                list_incidents = function(_cid, opts)
                    if not seen_backfill_opts then
                        seen_backfill_opts = opts
                    else
                        seen_keys_opts = opts
                    end
                    return { success = true, incidents = backfill_rows, raw_count = #backfill_rows, more = false }, nil
                end,
                list_log_entries = function(_cid, opts)
                    seen_log_opts = opts
                    return {
                        success = true,
                        raw_count = 3,
                        more = false,
                        log_entries = {
                            {
                                id = "LE_OLDER",
                                type = "acknowledge_log_entry",
                                created_at = "2026-12-28T10:16:00Z",
                                incident = {
                                    id = "INC_OLD",
                                    incident_number = 10,
                                    title = "Long-lived DB failover",
                                    status = "acknowledged",
                                    urgency = "high",
                                    service = { id = "PSVC1", summary = "Payments API" },
                                    created_at = "2026-12-28T09:00:00Z",
                                    last_status_change_at = "2026-12-28T10:16:00Z",
                                },
                            },
                            -- Same older incident transitions acknowledged -> resolved at 10:20 after cursor.since = 10:15!
                            {
                                id = "LE_RESOLVED",
                                type = "resolve_log_entry",
                                created_at = "2026-12-28T10:20:00Z",
                                incident = {
                                    id = "INC_OLD",
                                    incident_number = 10,
                                    title = "Long-lived DB failover",
                                    status = "resolved",
                                    urgency = "high",
                                    service = { id = "PSVC1", summary = "Payments API" },
                                    created_at = "2026-12-28T09:00:00Z",
                                    last_status_change_at = "2026-12-28T10:20:00Z",
                                },
                            },
                            {
                                id = "LE_EMPTY",
                                type = "trigger_log_entry",
                                created_at = "2026-12-28T10:18:00Z",
                                incident = { id = "", status = "triggered", service = { id = "PSVC1" } },
                            },
                        },
                    }, nil
                end,
            }

            local cfg = {
                connection_id = "conn-1",
                statuses = "triggered,acknowledged,resolved",
                backfill_since = "2026-12-28T10:00:00Z",
            }

            -- 1. Backfill pass uses date_range="all" (never `since`), pins started_at, emits INC_OLD, transitions to started_at - 60s
            local now_bf = "2026-12-28T10:30:00.000000000Z"
            local bf = assert(pull_core.pull_incidents({ cursor = nil, config = cfg }, {
                service = sync_service,
                now_utc = function() return now_bf end,
            }))
            test.is_true(bf.success)
            test.is_false(bf.has_more)
            test.eq(seen_backfill_opts.date_range, "all")
            test.is_nil(seen_backfill_opts.since)
            test.eq(#bf.items, 1)
            test.eq(bf.items[1].payload.id, "INC_OLD")
            test.eq(bf.items[1].source_version, "2026-12-28T10:15:00.000000000Z")
            assert_matches_output_schema("kickside.pagerduty.source:pagerduty_incidents", bf.items[1].payload)
            test.eq(bf.next_cursor.mode, "log_entries")
            test.eq(bf.next_cursor.since, "2026-12-28T10:29:00.000000000Z")

            -- 2. Reconcile pull_incidents_keys uses IDENTICAL date_range="all" + activity_norm >= backfill_since parity
            local kp = assert(pull_core.pull_incidents_keys({ cursor = nil, config = cfg }, { service = sync_service }))
            test.is_true(kp.success)
            test.eq(seen_keys_opts.date_range, "all")
            test.is_nil(seen_keys_opts.since)
            test.is_nil(kp.items)
            test.eq(#kp.keys, 1)
            test.eq(kp.keys[1].item_key, "pagerduty:incident:INC_OLD")

            -- 3. Incremental delta pass polls GET /log_entries?since=10:15&until=poll_until&is_overview=true&include[]=incidents
            --    and emits INC_OLD with status="resolved" (deduplicated to latest source_version 10:20)!
            local delta = assert(pull_core.pull_incidents({
                cursor = { mode = "log_entries", since = "2026-12-28T10:15:00Z" },
                config = cfg,
            }, {
                service = sync_service,
                now_utc = function() return "2026-12-28T10:20:00.000000000Z" end,
            }))
            test.is_true(delta.success)
            test.is_false(delta.has_more)
            test.is_true(seen_log_opts.is_overview == true)
            test.eq(seen_log_opts.include[1], "incidents")
            test.eq(seen_log_opts.since, "2026-12-28T10:15:00.000000000Z")
            test.eq(seen_log_opts["until"], "2026-12-28T10:20:00.000000000Z")
            test.eq(#delta.items, 1)
            test.eq(delta.items[1].payload.id, "INC_OLD")
            test.eq(delta.items[1].payload.status, "resolved")
            test.eq(delta.items[1].source_version, "2026-12-28T10:20:00.000000000Z")
            test.eq(delta.next_cursor.mode, "log_entries")
            test.eq(delta.next_cursor.since, "2026-12-28T10:19:00.000000000Z")

            -- 4. Fail closed when offset + limit > 10000 in pull_incidents and pull_incidents_keys
            local over1 = assert(pull_core.pull_incidents({ cursor = { mode = "log_entries", since = "2026-12-28T10:15:00Z", offset = 10000 }, config = cfg, limit = 50 }, { service = never_called }))
            test.is_false(over1.success)
            test.eq(over1.error.code, "provider_error")
            test.is_false(over1.error.retriable)

            local over2 = assert(pull_core.pull_incidents_keys({ cursor = { offset = 9980 }, config = cfg, limit = 50 }, { service = never_called }))
            test.is_false(over2.success)
            test.eq(over2.error.code, "provider_error")

            -- 5. HTTP 400 and 422 map to non-retriable invalid_request (scope="flow")
            for _, status_code in ipairs({ 400, 422 }) do
                local bad_req = assert(pull_core.pull_incidents({ config = cfg }, {
                    service = {
                        list_incidents = function()
                            return { success = false, status_code = status_code, error = "Invalid parameters" }, nil
                        end,
                    },
                }))
                test.is_false(bad_req.success)
                test.eq(bad_req.error.code, "invalid_request")
                test.is_false(bad_req.error.retriable)
                test.eq(bad_req.error.scope, "flow")
            end

            -- 6. Rate limit puts retry_after_ms inside DataError, not top level
            local rl = assert(pull_core.pull_incidents({ config = cfg }, {
                service = {
                    list_incidents = function()
                        return { success = false, status_code = 429, error = "Rate limited", error_kind = "rate_limited", retry_after_ms = 4000 }, nil
                    end,
                },
            }))
            test.is_false(rl.success)
            test.eq(rl.error.code, "rate_limited")
            test.eq(rl.error.retry_after_ms, 4000)
            test.is_nil(rl.retry_after_ms)
        end)

        test.it("advances watermark across disallowed-service bursts via real service.list_log_entries, pins backfill started_at and quiet poll_until, unifies default statuses, and rejects malformed list configs", function()
            -- A. Real service.list_log_entries wired into pull_core: busy disallowed service advances raw max_created_at
            local orig_comp = service._component
            local orig_http = api._http
            local orig_cap = api._capacity
            service._component = {
                ACCESS = { READ = 1, WRITE = 2 },
                get_runtime_context = function()
                    return {
                        api_token = "test-pd-token-r3",
                        access_mode = "read_only",
                        allowed_service_ids = "PSVC1",
                    }, nil
                end,
            }
            local seen_urls: { string } = {}
            api._http = {
                request = function(_m, url)
                    seen_urls[#seen_urls + 1] = url
                    return {
                        status_code = 200,
                        url = url,
                        headers = { ["Content-Type"] = "application/json" },
                        body = assert(json.encode({
                            log_entries = {
                                {
                                    id = "LE_DISALLOWED_1",
                                    type = "trigger_log_entry",
                                    created_at = "2026-12-28T11:30:00Z",
                                    incident = { id = "INC_OTHER", title = "Noise", status = "triggered", urgency = "low", service = { id = "PSVC_OTHER", summary = "Other" } },
                                },
                            },
                            limit = 50,
                            offset = 0,
                            more = false,
                        })),
                    }, nil
                end,
            }
            api._capacity = capacity_http.new({
                owner = {
                    invoke = function(_cid: any, op: any) return op() end,
                    record = function() return true, nil end,
                },
            })
            local ok_real, real_err = pcall(function()
                local dis_page = assert(pull_core.pull_incidents({
                    cursor = { mode = "log_entries", since = "2026-12-28T10:00:00Z" },
                    config = { connection_id = "conn-r3" },
                }, {
                    service = service,
                    now_utc = function() return "2026-12-28T11:25:00.000000000Z" end,
                }))
                test.is_true(dis_page.success)
                test.is_false(dis_page.has_more)
                test.eq(#dis_page.items, 0)
                -- Even though all rows were filtered out by allowed_service_ids, pre-filter raw
                -- max_created_at (11:30:00Z > poll_until 11:25:00Z) advanced cursor to 11:29:00Z!
                test.eq(dis_page.next_cursor.since, "2026-12-28T11:29:00.000000000Z")
                test.is_true(seen_urls[1]:find("until=", 1, true) ~= nil)
            end)
            service._component = orig_comp
            api._http = orig_http
            api._capacity = orig_cap
            if not ok_real then error(real_err) end

            -- B. Stale 7-month-old open incident during multi-page backfill transitions to started_at - 60s (NOT 7 months ago!)
            local bf_pages = 0
            local stale_svc = {
                list_incidents = function(_cid, opts)
                    bf_pages = bf_pages + 1
                    test.eq(#opts.statuses, 3) -- omitted config.statuses defaults to all 3 identically!
                    if bf_pages == 1 then
                        return {
                            success = true,
                            more = true,
                            raw_count = 1,
                            incidents = {
                                {
                                    id = "INC_7MO",
                                    title = "Stale 7-month incident",
                                    status = "acknowledged",
                                    urgency = "low",
                                    service = { id = "PSVC1", summary = "S" },
                                    created_at = "2026-05-01T00:00:00Z",
                                    last_status_change_at = "2026-05-02T00:00:00Z",
                                },
                            },
                        }, nil
                    end
                    return { success = true, more = false, raw_count = 0, incidents = {} }, nil
                end,
            }
            local now_calls = 0
            local bf1 = assert(pull_core.pull_incidents({ cursor = nil, config = { connection_id = "conn-1" } }, {
                service = stale_svc,
                now_utc = function()
                    now_calls = now_calls + 1
                    return "2026-12-28T12:00:00.000000000Z"
                end,
            }))
            test.is_true(bf1.has_more)
            test.eq(bf1.next_cursor.mode, "backfill")
            test.eq(bf1.next_cursor.started_at, "2026-12-28T12:00:00.000000000Z")
            local bf2 = assert(pull_core.pull_incidents({ cursor = bf1.next_cursor, config = { connection_id = "conn-1" } }, {
                service = stale_svc,
                now_utc = function() return "2026-12-28T12:05:00.000000000Z" end,
            }))
            test.is_false(bf2.has_more)
            test.eq(bf2.next_cursor.mode, "log_entries")
            -- Transitioned to pinned started_at - 60s (11:59:00Z), NOT May 2026!
            test.eq(bf2.next_cursor.since, "2026-12-28T11:59:00.000000000Z")

            -- C. Omitted config.statuses defaults to all 3 in pull_incidents_keys too; explicit statuses="triggered,acknowledged" filters resolved in log_entries!
            local seen_keys_statuses: any = nil
            local kp_def = assert(pull_core.pull_incidents_keys({ cursor = nil, config = { connection_id = "conn-1" } }, {
                service = {
                    list_incidents = function(_cid, opts)
                        seen_keys_statuses = opts.statuses
                        return { success = true, incidents = {}, raw_count = 0, more = false }, nil
                    end,
                },
            }))
            test.is_true(kp_def.success)
            test.eq(#seen_keys_statuses, 3)

            local filtered_delta = assert(pull_core.pull_incidents({
                cursor = { mode = "log_entries", since = "2026-12-28T10:00:00Z" },
                config = { connection_id = "conn-1", statuses = "triggered,acknowledged" },
            }, {
                service = {
                    list_log_entries = function()
                        return {
                            success = true,
                            raw_count = 1,
                            more = false,
                            max_created_at = "2026-12-28T10:10:00.000000000Z",
                            log_entries = {
                                {
                                    id = "LE_RES",
                                    created_at = "2026-12-28T10:10:00Z",
                                    incident = { id = "INC_R", title = "Resolved", status = "resolved", urgency = "low", service = { id = "PSVC1", summary = "S" } },
                                },
                            },
                        }, nil
                    end,
                },
                now_utc = function() return "2026-12-28T10:15:00.000000000Z" end,
            }))
            test.is_true(filtered_delta.success)
            test.eq(#filtered_delta.items, 0) -- resolved filtered out when statuses="triggered,acknowledged"

            -- D. Quiet-period 0-entry log_entries poll pins `until` and advances `since` to poll_until - 60s
            local seen_quiet_until: string? = nil
            local quiet = assert(pull_core.pull_incidents({
                cursor = { mode = "log_entries", since = "2026-12-28T08:00:00Z" },
                config = { connection_id = "conn-1" },
            }, {
                service = {
                    list_log_entries = function(_cid, opts)
                        seen_quiet_until = opts["until"]
                        return { success = true, log_entries = {}, raw_count = 0, more = false }, nil
                    end,
                },
                now_utc = function() return "2026-12-28T14:00:00.000000000Z" end,
            }))
            test.is_true(quiet.success)
            test.is_false(quiet.has_more)
            test.eq(seen_quiet_until, "2026-12-28T14:00:00.000000000Z")
            test.eq(quiet.next_cursor.since, "2026-12-28T13:59:00.000000000Z")

            -- E. Malformed non-string/non-table config.service_ids (or table with non-string elements) fails closed with invalid_config
            local never_svc = {
                list_incidents = function() error("must not call API on malformed config") end,
                list_oncalls = function() error("must not call API on malformed config") end,
            }
            for _, bad_val in ipairs({ 12345, true, { 999 }, { a = "PSVC1" } }) do
                local bad_inc = assert(pull_core.pull_incidents({
                    config = { connection_id = "conn-1", service_ids = bad_val },
                }, { service = never_svc }))
                test.is_false(bad_inc.success)
                test.eq(bad_inc.error.code, "invalid_config")
                test.is_false(bad_inc.error.retriable)
                test.eq(bad_inc.error.scope, "flow")

                local bad_oc = assert(pull_core.pull_oncalls({
                    config = { connection_id = "conn-1", schedule_ids = bad_val },
                }, { service = never_svc }))
                test.is_false(bad_oc.success)
                test.eq(bad_oc.error.code, "invalid_config")
                test.eq(bad_oc.error.scope, "flow")
            end
        end)

        test.it("pulls PagerDuty on-calls with complete coverage, pass_key continuity, output_schema, and stably sorted reconcile keys", function()
            local fake_service = {
                list_oncalls = function(_cid, opts)
                    if (opts.offset or 0) == 0 then
                        return {
                            success = true,
                            more = true,
                            oncalls = {
                                {
                                    escalation_level = 1,
                                    start_time = "2026-12-28T00:00:00Z",
                                    end_time = "2026-12-29T00:00:00Z",
                                    user = { id = "PUSR_Z", summary = "Zoe" },
                                    schedule = { id = "PSCH1", summary = "Primary" },
                                    escalation_policy = { id = "PEP1", summary = "Core" },
                                },
                                {
                                    escalation_level = 1,
                                    start_time = "2026-12-28T00:00:00Z",
                                    end_time = "2026-12-29T00:00:00Z",
                                    user = { id = "PUSR_A", summary = "Alice" },
                                    schedule = { id = "PSCH1", summary = "Primary" },
                                    escalation_policy = { id = "PEP1", summary = "Core" },
                                },
                                -- Malformed on-call rows missing user.id or escalation_policy.id must be skipped
                                {
                                    escalation_level = 1,
                                    user = { id = "", summary = "Missing User" },
                                    escalation_policy = { id = "PEP1", summary = "Core" },
                                },
                                {
                                    escalation_level = 1,
                                    user = { id = "PUSR_X", summary = "Missing Policy" },
                                    escalation_policy = { id = "", summary = "" },
                                },
                            },
                        }, nil
                    end
                    return {
                        success = true,
                        more = false,
                        oncalls = {
                            {
                                escalation_level = 2,
                                start_time = "2026-12-28T00:00:00Z",
                                end_time = "2026-12-29T00:00:00Z",
                                user = { id = "PUSR_B", summary = "Bob" },
                                escalation_policy = { id = "PEP1", summary = "Core" },
                            },
                        },
                    }, nil
                end,
            }

            local cfg = { connection_id = "conn-1", schedule_ids = "sched1" }
            local p1 = assert(pull_core.pull_oncalls({ cursor = nil, config = cfg }, { service = fake_service }))
            test.is_true(p1.success)
            test.is_true(p1.has_more)
            test.eq(p1.coverage.mode, "complete")
            test.is_false(p1.coverage.final)
            test.eq(p1.coverage.scope_key, "schedules=sched1")
            test.is_true(type(p1.coverage.pass_key) == "string" and p1.coverage.pass_key ~= "")
            assert_matches_output_schema("kickside.pagerduty.source:pagerduty_oncalls", p1.items[1].payload)

            local p2 = assert(pull_core.pull_oncalls({ cursor = p1.next_cursor, config = cfg }, { service = fake_service }))
            test.is_true(p2.success)
            test.is_false(p2.has_more)
            test.eq(p2.coverage.mode, "complete")
            test.is_true(p2.coverage.final)
            test.eq(p2.coverage.pass_key, p1.coverage.pass_key)
            assert_matches_output_schema("kickside.pagerduty.source:pagerduty_oncalls", p2.items[1].payload)

            -- Keys are stably sorted and skip malformed rows
            local kp = assert(pull_core.pull_oncalls_keys({ cursor = nil, config = cfg }, { service = fake_service }))
            test.is_true(kp.success)
            test.eq(#kp.keys, 2)
            test.is_true(kp.keys[1].item_key < kp.keys[2].item_key)

            -- Fail closed when offset + limit > 10000 on pull_oncalls
            local over_oc = assert(pull_core.pull_oncalls({ cursor = { offset = 9990 }, config = cfg, limit = 50 }, {
                service = { list_oncalls = function() error("must not call API past 10000") end },
            }))
            test.is_false(over_oc.success)
            test.eq(over_oc.error.code, "provider_error")
        end)
    end)

    test.describe("pagerduty composable block.escalate_or_triage_incident", function()
        test.it("declares valid kickside.block/v1 metadata with high_urgency, low_urgency, resolved, and failed ports", function()
            local blk = assert(registry.get("kickside.pagerduty.block:block.escalate_or_triage_incident"))
            test.eq(blk.meta.type, "kickside.block")
            test.is_true(blk.meta.public)
            local spec = blk.data.block
            test.eq(spec.api_version, "kickside.block/v1")
            test.eq(spec.execution.kind, "function")
            test.eq(spec.execution.function_id, "kickside.pagerduty.block:escalate_or_triage_incident_fn")
            test.eq(#spec.ports, 4)
            test.eq(spec.ports[1].id, "high_urgency")
            test.eq(spec.ports[2].id, "low_urgency")
            test.eq(spec.ports[3].id, "resolved")
            test.eq(spec.ports[4].id, "failed")
            test.not_nil(spec.error)
        end)

        test.it("routes high_urgency, low_urgency, resolved, and failed outcomes accurately with on-call enrichment", function()
            local make_svc = function(status: string, urgency: string, oc_res: any)
                return {
                    get_incident = function()
                        return {
                            success = true,
                            incident = {
                                id = "INC99",
                                incident_number = 99,
                                title = "Checkout latency spike",
                                status = status,
                                urgency = urgency,
                                service = { id = "PSVC1", summary = "Checkout" },
                                escalation_policy = { id = "PEP1", summary = "Checkout On-Call" },
                                html_url = "https://acme.pagerduty.com/incidents/INC99",
                            },
                            notes = { { id = "N1", content = "Checking Redis", user = { summary = "Alice" } } },
                            log_entries = {},
                        }, nil
                    end,
                    list_oncalls = function()
                        return oc_res, nil
                    end,
                }
            end

            local oc_ok = {
                success = true,
                oncalls = {
                    { escalation_level = 1, user = { id = "PUSR1", summary = "Alice SRE" }, schedule = { id = "PSCH1", summary = "Primary" } },
                    { escalation_level = 2, user = { id = "PUSR2", summary = "Bob Manager" }, schedule = { id = "PSCH2", summary = "Secondary" } },
                },
            }

            -- 1. high_urgency
            local hi, e1 = escalate_block.execute({
                input = { incident_id = "INC99" },
                config = { connection_id = "conn-1" },
            }, { service = make_svc("triggered", "high", oc_ok) })
            test.is_nil(e1)
            test.eq(hi.route, "high_urgency")
            test.eq(hi.recommended_action, "page_and_coordinate")
            test.eq(#hi.oncall_responders, 2)
            test.eq(hi.oncall_responders[1].user_name, "Alice SRE")
            test.is_true(hi.triage_markdown:find("[HIGH_URGENCY]", 1, true) ~= nil)
            test.is_true(hi.triage_markdown:find("Alice SRE", 1, true) ~= nil)

            -- 2. low_urgency
            local lo, e2 = escalate_block.execute({
                input = { incident_id = "INC99" },
                config = { connection_id = "conn-1" },
            }, { service = make_svc("acknowledged", "low", oc_ok) })
            test.is_nil(e2)
            test.eq(lo.route, "low_urgency")
            test.eq(lo.recommended_action, "triage_in_queue")

            -- 3. resolved
            local rs, e3 = escalate_block.execute({
                input = { incident_id = "INC99" },
                config = { connection_id = "conn-1" },
            }, { service = make_svc("resolved", "high", oc_ok) })
            test.is_nil(e3)
            test.eq(rs.route, "resolved")
            test.eq(rs.recommended_action, "close_or_postmortem")

            -- 4. oncalls 403 -> non-fatal enrichment_warning
            local warn_out, e4 = escalate_block.execute({
                input = { incident_id = "INC99" },
                config = { connection_id = "conn-1" },
            }, { service = make_svc("triggered", "high", { success = false, status_code = 403, error = "forbidden" }) })
            test.is_nil(e4)
            test.eq(warn_out.route, "high_urgency")
            test.eq(#warn_out.enrichment_warnings, 1)

            -- 5. oncalls 502 -> fails with retryable UNAVAILABLE
            local fail_out, e5 = escalate_block.execute({
                input = { incident_id = "INC99" },
                config = { connection_id = "conn-1" },
            }, { service = make_svc("triggered", "high", { success = false, status_code = 502, error = "bad gateway" }) })
            test.is_nil(fail_out)
            test.not_nil(e5)
            test.is_true(errors.is(e5, errors.UNAVAILABLE))
            test.is_true(e5:retryable() == true)

            -- 6. Non-retryable 4xx error mapping on get_incident (404, 401, 403, 400)
            local cases = {
                { status = 404, kind = errors.NOT_FOUND, code = "not_found" },
                { status = 401, kind = errors.PERMISSION_DENIED, code = "unauthenticated" },
                { status = 403, kind = errors.PERMISSION_DENIED, code = "permission_denied" },
                { status = 400, kind = errors.INVALID, code = "invalid_request" },
            }
            for _, tc in ipairs(cases) do
                local out, err = escalate_block.execute({
                    input = { incident_id = "INC_ERR" },
                    config = { connection_id = "conn-1" },
                }, {
                    service = {
                        get_incident = function()
                            return { success = false, status_code = tc.status, error = "HTTP " .. tostring(tc.status) }, nil
                        end,
                    },
                })
                test.is_nil(out)
                test.not_nil(err)
                test.is_true(errors.is(err, tc.kind), "status " .. tostring(tc.status))
                test.is_true(err:retryable() == false, "status " .. tostring(tc.status) .. " must be non-retryable")
                local det = err:details()
                test.eq(det and det.code, tc.code)
                test.eq(det and det.status_code, tc.status)
            end
        end)
    end)
end

return { run = test.run_cases(define_tests) }
