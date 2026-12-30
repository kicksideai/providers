-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Tests for kickside.datadog.source (datadog_monitors complete inventory with
-- reconcile.pull_keys & exact 64-bit IDs, datadog_events delta stream with
-- strict RFC3339 backfill_since & overlap lookback & no reconcile) and
-- kickside.datadog.block:block.triage_monitor (contract shape, 5-port routing,
-- enrichment warnings, and accurate non-retryable 4xx error mapping).

local test = require("test")
local registry = require("registry")
local json = require("json")
local pull_core = require("pull_core")
local triage_monitor = require("triage_monitor")

local function define_tests()
    test.describe("datadog pullable sources and triage_monitor block", function()
        test.it("registers valid automation ports (monitors with reconcile, events without reconcile) and block.triage_monitor contract", function()
            local mon_port = assert(registry.get("kickside.datadog.source:datadog_monitors"))
            test.eq(mon_port.meta.type, "kickside.automation.port")
            test.eq(mon_port.data.binding, "kickside.datadog.source:datadog_monitors_source")
            test.eq(mon_port.data.reconcile.pull_keys, "kickside.datadog.source:pull_monitors_keys")
            local mon_schema, ms_err = json.decode(mon_port.data.output_schema)
            test.is_nil(ms_err)
            test.eq(mon_schema.type, "object")

            local ev_port = assert(registry.get("kickside.datadog.source:datadog_events"))
            test.eq(ev_port.meta.type, "kickside.automation.port")
            test.eq(ev_port.data.binding, "kickside.datadog.source:datadog_events_source")
            -- Events are a rolling log stream -> MUST NOT declare reconcile!
            test.is_nil(ev_port.data.reconcile)
            local ev_schema, es_err = json.decode(ev_port.data.output_schema)
            test.is_nil(es_err)
            test.eq(ev_schema.type, "object")

            local blk = assert(registry.get("kickside.datadog.block:block.triage_monitor"))
            test.eq(blk.meta.type, "kickside.block")
            test.is_true(blk.meta.public)
            local b = blk.data.block
            test.eq(b.api_version, "kickside.block/v1")
            test.eq(b.execution.kind, "function")
            test.eq(b.execution.function_id, "kickside.datadog.block:triage_monitor_fn")
            test.not_nil(b.error)
            local port_ids: { [string]: boolean } = {}
            for _, p in ipairs(b.ports) do
                test.eq(p.direction, "out")
                port_ids[p.id] = true
            end
            test.is_true(port_ids.alert)
            test.is_true(port_ids.warn)
            test.is_true(port_ids.no_data)
            test.is_true(port_ids.ok)
            test.is_true(port_ids.failed)
        end)

        test.it("lists monitor reconcile keys without the filters a monitor can stop matching", function()
            local seen: any = nil
            local res = assert(pull_core.pull_monitors_keys({
                config = { connection_id = "c", group_states = "alert", name = "cpu", tags = "env:prod", monitor_tags = "team:a" },
            }, {
                service = {
                    list_monitors = function(_cid: string, args: any)
                        seen = args
                        return { success = true, site = "datadoghq.com", monitors = {} }, nil
                    end,
                },
            }))
            test.is_true(res.success)
            test.is_nil(seen.group_states)
            test.is_nil(seen.name)
            test.is_nil(seen.tags)
            test.is_nil(seen.monitor_tags)
        end)

        test.it("pulls datadog_monitors with complete coverage, stable pass_key, 64-bit IDs, empty-id skipping, and reconcile pull_keys", function()
            local calls = 0
            local mock_svc = {
                list_monitors = function(_cid: string, args: any)
                    calls = calls + 1
                    if args.page == 0 then
                        return {
                            success = true,
                            site = "datadoghq.com",
                            raw_count = 2,
                            monitors = {
                                {
                                    id = "9007199254740993",
                                    name = "Payments CPU",
                                    type = "metric alert",
                                    query = "avg:cpu{env:prod}",
                                    overall_state = "Alert",
                                    modified = "2026-05-01T10:00:00Z",
                                    tags = { "env:prod" },
                                    multi = false,
                                },
                                {
                                    id = "",
                                    name = "Broken row without ID",
                                    type = "metric alert",
                                    overall_state = "OK",
                                    tags = { "env:prod" },
                                },
                            },
                        }, nil
                    end
                    return {
                        success = true,
                        site = "datadoghq.com",
                        raw_count = 1,
                        monitors = {
                            {
                                id = "9007199254740994",
                                name = "Checkout Disk",
                                type = "metric alert",
                                query = "avg:disk{env:prod}",
                                overall_state = "OK",
                                modified = "2026-05-01T10:05:00Z",
                                tags = { "env:prod" },
                                multi = false,
                            },
                        },
                    }, nil
                end,
            }

            local p1, e1 = pull_core.pull_monitors({
                config = { connection_id = "conn-dd-1" },
                cursor = nil,
                limit = 2,
            }, { service = mock_svc })
            test.is_nil(e1)
            test.is_true(p1.success)
            -- Empty-id row skipped!
            test.eq(#p1.items, 1)
            test.eq(p1.items[1].item_key, "datadog:monitor:datadoghq.com:9007199254740993")
            test.eq(p1.items[1].payload.id, "9007199254740993")
            test.is_true(p1.has_more)
            test.eq(p1.coverage.mode, "complete")
            test.eq(p1.coverage.scope_key, "global")
            test.is_false(p1.coverage.final)
            local pass_key = p1.coverage.pass_key
            test.is_true(type(pass_key) == "string" and #pass_key > 0)

            local p2, e2 = pull_core.pull_monitors({
                config = { connection_id = "conn-dd-1" },
                cursor = p1.next_cursor,
                limit = 2,
            }, { service = mock_svc })
            test.is_nil(e2)
            test.is_true(p2.success)
            test.eq(#p2.items, 1)
            test.is_false(p2.has_more)
            test.eq(p2.coverage.mode, "complete")
            test.eq(p2.coverage.pass_key, pass_key)
            test.is_true(p2.coverage.final)
            test.eq(p2.next_cursor.page, 0)

            -- Reconcile keys helper
            local kr, ke = pull_core.pull_monitors_keys({
                config = { connection_id = "conn-dd-1" },
                cursor = nil,
                limit = 2,
            }, { service = mock_svc })
            test.is_nil(ke)
            test.is_true(kr.success)
            test.is_nil(kr.items)
            test.eq(#kr.keys, 1)
            test.eq(kr.keys[1].item_key, "datadog:monitor:datadoghq.com:9007199254740993")

            -- Ambient component_id mismatch rejected
            local mm, me = pull_core.pull_monitors({
                config = { connection_id = "conn-other" },
                cursor = nil,
            }, { component_id = "conn-ambient", service = mock_svc })
            test.is_nil(me)
            test.is_false(mm.success)
            test.eq(mm.error.code, "invalid_config")
        end)

        test.it("pulls datadog_events with strict RFC3339 backfill_since, overlap lookback, UTC source_version, and empty-id skipping", function()
            local orig_now = pull_core._now_unix
            pull_core._now_unix = function() return 1700001000 end
            local ok, run_err = pcall(function()
                local seen_starts: { number } = {}
                local seen_calls: { any } = {}
                local mock_svc = {
                    list_events = function(_cid: string, args: any)
                        seen_starts[#seen_starts + 1] = args.start
                        seen_calls[#seen_calls + 1] = args
                        return {
                            success = true,
                            site = "datadoghq.com",
                            raw_count = 2,
                            events = {
                                {
                                    id = "9007199254740999",
                                    title = "Deploy Prod",
                                    text = "v1.4.0",
                                    date_happened = 1700000900,
                                    alert_type = "info",
                                    priority = "normal",
                                    tags = { "env:prod" },
                                },
                                {
                                    id = "",
                                    title = "Malformed Event",
                                    text = "",
                                    date_happened = 1700000910,
                                    tags = { "env:prod" },
                                },
                            },
                        }, nil
                    end,
                }

                -- Invalid backfill_since rejected strictly
                for _, bad_since in ipairs({ "yesterday", "2026-01-01", 12345 }) do
                    local bad_res, bad_err = pull_core.pull_events({
                        config = { connection_id = "conn-dd-ev", backfill_since = bad_since },
                        cursor = nil,
                    }, { service = mock_svc })
                    test.is_nil(bad_err)
                    test.is_false(bad_res.success)
                    test.eq(bad_res.error.code, "invalid_config")
                end

                -- Initial poll with valid RFC3339 backfill_since
                local p1, e1 = pull_core.pull_events({
                    config = { connection_id = "conn-dd-ev", backfill_since = "2023-11-14T22:13:20Z" },
                    cursor = nil,
                }, { service = mock_svc })
                test.is_nil(e1)
                test.is_true(p1.success)
                test.eq(p1.coverage.mode, "delta")
                test.is_nil(p1.coverage.pass_key)
                test.eq(#p1.items, 1)
                test.eq(p1.items[1].item_key, "datadog:event:datadoghq.com:9007199254740999")
                test.is_true(p1.items[1].source_version:match("^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%d%.%d%d%d%d%d%d%d%d%dZ:") ~= nil)
                test.eq(seen_starts[1], 1700000000)

                -- Incremental poll applies overlap lookback window (120s before hw_unix) and passes unaggregated=true
                pull_core._now_unix = function() return 1700001300 end
                local p2, e2 = pull_core.pull_events({
                    config = { connection_id = "conn-dd-ev" },
                    cursor = p1.next_cursor,
                }, { service = mock_svc })
                test.is_nil(e2)
                test.is_true(p2.success)
                test.eq(seen_starts[2], p1.next_cursor.hw_unix - pull_core.EVENTS_OVERLAP_SECONDS)
                test.is_true(seen_calls[1].unaggregated)
                test.is_true(seen_calls[2].unaggregated)

                -- Multi-page pull_events (raw_count >= 1000) advances page with unaggregated=true
                local page_args: { any } = {}
                local paged_svc = {
                    list_events = function(_cid: string, args: any)
                        page_args[#page_args + 1] = args
                        if args.page == 0 then
                            return {
                                success = true,
                                site = "datadoghq.com",
                                raw_count = 1000,
                                events = {
                                    { id = "9001", title = "Page 0", text = "p0", date_happened = 1700001100, tags = { "env:prod" } },
                                },
                            }, nil
                        end
                        return {
                            success = true,
                            site = "datadoghq.com",
                            raw_count = 1,
                            events = {
                                { id = "9002", title = "Page 1", text = "p1", date_happened = 1700001200, tags = { "env:prod" } },
                            },
                        }, nil
                    end,
                }
                local mp1, me1 = pull_core.pull_events({
                    config = { connection_id = "conn-dd-ev", backfill_since = "2023-11-14T22:13:20Z" },
                    cursor = nil,
                }, { service = paged_svc })
                test.is_nil(me1)
                test.is_true(mp1.success)
                test.is_true(mp1.has_more)
                test.eq(mp1.next_cursor.page, 1)
                test.is_true(page_args[1].unaggregated)

                local mp2, me2 = pull_core.pull_events({
                    config = { connection_id = "conn-dd-ev", backfill_since = "2023-11-14T22:13:20Z" },
                    cursor = mp1.next_cursor,
                }, { service = paged_svc })
                test.is_nil(me2)
                test.is_true(mp2.success)
                test.is_false(mp2.has_more)
                test.eq(page_args[2].page, 1)
                test.is_true(page_args[2].unaggregated)
            end)
            pull_core._now_unix = orig_now
            if not ok then error(run_err) end
        end)

        test.it("routes triage_monitor across alert/warn/no_data/ok and maps 4xx errors non-retryably", function()
            local cases = {
                { overall = "Alert", state = "alert", action = "page_and_investigate" },
                { overall = "Warn", state = "warn", action = "investigate" },
                { overall = "No Data", state = "no_data", action = "check_telemetry" },
                { overall = "OK", state = "ok", action = "no_action" },
                { overall = "Ignored", state = "no_data", action = "inspect_monitor" },
                { overall = "Unknown", state = "no_data", action = "inspect_monitor" },
            }
            for _, c in ipairs(cases) do
                local mock_svc = {
                    get_monitor = function()
                        return {
                            success = true,
                            site = "datadoghq.com",
                            monitor = {
                                id = "55501",
                                name = "Checkout 5xx Rate",
                                type = "metric alert",
                                query = "avg(last_5m):sum:http.5xx{env:prod} > 10",
                                overall_state = c.overall,
                                tags = { "env:prod" },
                            },
                        }, nil
                    end,
                    list_events = function()
                        return {
                            success = true,
                            events = {
                                { id = "ev-1", title = "Triggered Checkout 5xx Rate", monitor_id = "55501", alert_type = "error" },
                                { id = "ev-2", title = "Unrelated DB backup", monitor_id = "99999", alert_type = "info" },
                            },
                        }, nil
                    end,
                }
                local out, err = triage_monitor.triage({
                    input = { monitor_id = "55501" },
                    config = { connection_id = "conn-blk" },
                }, { service = mock_svc })
                test.is_nil(err, c.overall)
                test.eq(out.state, c.state)
                test.eq(out.recommended_action, c.action)
                test.eq(#out.recent_events, 1)
                test.eq(out.recent_events[1].id, "ev-1")
                test.is_true(out.triage_markdown:find("Checkout 5xx Rate", 1, true) ~= nil)
            end

            -- Non-retryable 4xx error mapping vs retryable 429/503
            local err_cases = {
                { status = 400, kind = errors.INVALID, retryable = false },
                { status = 401, kind = errors.PERMISSION_DENIED, retryable = false },
                { status = 403, kind = errors.PERMISSION_DENIED, retryable = false },
                { status = 404, kind = errors.NOT_FOUND, retryable = false },
                { status = 429, kind = errors.RATE_LIMITED, retryable = true },
                { status = 503, kind = errors.UNAVAILABLE, retryable = true },
            }
            for _, ec in ipairs(err_cases) do
                local mock_svc = {
                    get_monitor = function()
                        return { success = false, status_code = ec.status, error = "HTTP " .. tostring(ec.status) }, nil
                    end,
                }
                local out, err = triage_monitor.triage({
                    input = { monitor_id = "55501" },
                    config = { connection_id = "conn-blk" },
                }, { service = mock_svc })
                test.is_nil(out)
                test.not_nil(err)
                test.is_true(errors.is(err, ec.kind), "status " .. tostring(ec.status))
                test.eq(err:retryable(), ec.retryable, "retryable for status " .. tostring(ec.status))
            end

            -- Event enrichment 403 produces warning instead of failing the block
            local warn_svc = {
                get_monitor = function()
                    return {
                        success = true,
                        monitor = { id = "55501", name = "Mon", overall_state = "Alert", tags = { "env:prod" } },
                    }, nil
                end,
                list_events = function()
                    return { success = false, status_code = 403, error = "missing events_read" }, nil
                end,
            }
            local w_out, w_err = triage_monitor.triage({
                input = { monitor_id = "55501" },
                config = { connection_id = "conn-blk" },
            }, { service = warn_svc })
            test.is_nil(w_err)
            test.eq(w_out.state, "alert")
            test.eq(#w_out.enrichment_warnings, 1)

            -- Thrown Lua errors (PERMISSION_DENIED / NOT_FOUND) during event enrichment MUST propagate fail-closed!
            for _, thrown_kind in ipairs({ errors.PERMISSION_DENIED, errors.NOT_FOUND }) do
                local thrown_svc = {
                    get_monitor = function()
                        return {
                            success = true,
                            monitor = { id = "55501", name = "Mon", overall_state = "Alert", tags = { "env:prod" } },
                        }, nil
                    end,
                    list_events = function()
                        return nil, errors.new({ kind = thrown_kind, message = "acl or egress denied" })
                    end,
                }
                local t_out, t_err = triage_monitor.triage({
                    input = { monitor_id = "55501" },
                    config = { connection_id = "conn-blk" },
                }, { service = thrown_svc })
                test.is_nil(t_out)
                test.not_nil(t_err)
                test.is_true(errors.is(t_err, thrown_kind))
            end
        end)
    end)
end

return { run = test.run_cases(define_tests) }
