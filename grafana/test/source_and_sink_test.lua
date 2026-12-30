-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive pullable source (dashboards, alerts, annotations + reconcile.pull_keys)
-- and writable annotation sink (at_most_once dest_ref noop, permission_denied, and
-- post-2xx ambiguous -> UNCERTAIN provider_unavailable) tests for kickside/grafana.

local test = require("test")
local contract = require("contract")
local json = require("json")
local registry = require("registry")
local security = require("security")
local uuid = require("uuid")
local component = require("component")
local api = require("api")
local pull_core = require("pull_core")
local annotation_sink = require("annotation_sink")

local BASE_URL = "https://sync.grafana.example.com"
local FAKE_TOKEN = "glsa" .. "_sync_test_tok_0001"

local function register_conn(overrides: { [string]: any }?): string
    local cid = uuid.v4()
    local pctx: { [string]: any } = {
        base_url = BASE_URL,
        service_account_token = FAKE_TOKEN,
        access_mode = "read_write",
    }
    if type(overrides) == "table" then
        for k, v in pairs(overrides :: { [string]: any }) do
            pctx[k] = v
        end
    end
    local svc = assert(component.get_service())
    test.is_true(svc:register({
        component_id = cid,
        impl_id = "kickside.grafana.connection:connection",
        meta = { class = "connection", provider = "grafana", title = "Sync Grafana" },
        private_context = pctx,
    }).success)
    return cid
end

local function define_tests()
    test.describe("grafana pullable sources (with reconcile.pull_keys) and writable annotation sink", function()
        test.it("registers 3 pullable sources, reconciling dashboards and annotations, and 1 at_most_once annotation sink", function()
            for _, spec in ipairs({
                { port = "kickside.grafana.source:grafana_dashboards", keys = "kickside.grafana.source:pull_dashboards_keys" },
                                { port = "kickside.grafana.source:grafana_annotations", keys = "kickside.grafana.source:pull_annotations_keys" },
            }) do
                local p = assert(registry.get(spec.port), spec.port)
                test.eq(p.meta.type, "kickside.automation.port")
                test.eq(p.data.reconcile.pull_keys, spec.keys)
            end
            local alerts = assert(registry.get("kickside.grafana.source:grafana_alerts"))
            test.is_nil(alerts.data.reconcile, "resolved alerts cannot be listed, so nothing may be deleted")

            local sink_port = assert(registry.get("kickside.grafana.sink:grafana_annotation"))
            test.eq(sink_port.meta.type, "kickside.automation.port")
            test.not_nil(sink_port.data.operations.upsert)
            local sink_binding = assert(registry.get("kickside.grafana.sink:grafana_annotation_sink"))
            test.eq(sink_binding.meta.delivery, "at_most_once")
            test.eq(sink_binding.meta.input_shape, "record")
        end)

        test.it("pulls grafana_dashboards across pages with deterministic source_version, non-bricking cursor, and pull_keys", function()
            local cid = register_conn()
            local orig_http = api._http
            api._http = {
                request = function(_method: string, url: string, _opts: any): (any?, error?)
                    if url:find("page=1", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                { id = 1, uid = "d-1", title = "API Latency", type = "dash-db", folderUid = "sre", tags = { "b", "a" } },
                                { id = 2, uid = "d-2", title = "DB Pool", type = "dash-db", folderUid = "sre", tags = { "db" } },
                            }),
                            headers = {},
                        }, nil
                    end
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            { id = 3, uid = "d-3", title = "Queue Depth", type = "dash-db", folderUid = "sre", tags = {} },
                        }),
                        headers = {},
                    }, nil
                end,
            }

            local ok, run_err = pcall(function()
                local p1, e1 = pull_core.pull_dashboards({ config = { connection_id = cid }, limit = 2 })
                test.is_nil(e1)
                test.is_true(p1.success)
                test.eq(#p1.items, 2)
                test.is_true(p1.has_more)
                test.eq(p1.next_cursor.page, 2)
                test.is_false(p1.coverage.final)
                test.eq(p1.items[1].item_key, "grafana:dashboard:d-1")

                -- Deterministic source_version check
                local p1_again, _ = pull_core.pull_dashboards({ config = { connection_id = cid }, limit = 2 })
                test.eq(p1.items[1].source_version, p1_again.items[1].source_version)

                -- Page 2 completes pass and resets cursor to page 1 (non-bricking)
                local p2, e2 = pull_core.pull_dashboards({ config = { connection_id = cid }, cursor = p1.next_cursor, limit = 2 })
                test.is_nil(e2)
                test.is_true(p2.success)
                test.eq(#p2.items, 1)
                test.is_false(p2.has_more)
                test.eq(p2.next_cursor.page, 1)
                test.is_true(p2.coverage.final)

                -- reconcile.pull_keys returns keys array without items
                local k1, ke1 = pull_core.pull_dashboards_keys({ config = { connection_id = cid }, limit = 2 })
                test.is_nil(ke1)
                test.is_true(k1.success)
                test.is_nil(k1.items)
                test.eq(#k1.keys, 2)
                test.eq(k1.keys[1].item_key, "grafana:dashboard:d-1")
            end)
            api._http = orig_http
            test.is_true(ok, tostring(run_err))
        end)

        test.it("walks more than 200 annotation pages on a first sync", function()
            local svc = {
                list_annotations = function(_cid: any, args: any)
                    local newest = args.to_ms or 205
                    local rows: { any } = {}
                    for ms = newest, math.max(1, newest - 1), -1 do
                        rows[#rows + 1] = { id = tostring(ms), time_ms = ms, time_end_ms = ms, text = "a" }
                    end
                    return { success = true, annotations = rows }, nil
                end,
            }
            local seen: { [string]: boolean } = {}
            local cursor: any = nil
            local total = 0
            for _ = 1, 400 do
                local page = assert(pull_core.pull_annotations({ config = { connection_id = "c" }, cursor = cursor, limit = 2 }, nil, { service = svc }))
                test.is_true(page.success, page.error and page.error.message)
                for _, item in ipairs(page.items) do
                    test.is_nil(seen[item.item_key])
                    seen[item.item_key] = true
                    total = total + 1
                end
                cursor = page.next_cursor
                if not page.has_more then break end
            end
            test.eq(total, 205)
        end)

        test.it("lists reconcile keys without the filters an item can stop matching", function()
            local seen: any = nil
            local svc = {
                list_dashboards = function(_cid: any, args: any)
                    seen = args
                    local rows = args.page == 1000 and { { uid = "d", title = "t" } } or {}
                    return { success = true, dashboards = rows, has_more = args.page == 1000 }, nil
                end,
                list_annotations = function(_cid: any, args: any)
                    seen = args
                    return { success = true, annotations = {} }, nil
                end,
            }
            assert(pull_core.pull_dashboards_keys({ config = { connection_id = "c", folder_uid = "f", tag = "t", query = "q" } }, nil, { service = svc }))
            test.is_nil(seen.folder_uid)
            test.is_nil(seen.tag)
            test.is_nil(seen.query)

            assert(pull_core.pull_annotations_keys({
                config = { connection_id = "c", dashboard_uid = "d", tag = "t", type = "alert", backfill_since = "2026-01-01T00:00:00Z" },
            }, nil, { service = svc }))
            test.is_nil(seen.tags)
            test.is_nil(seen.from_ms)
            test.eq(seen.dashboard_uid, "d")
            test.eq(seen.type, "alert")

            local deep = assert(pull_core.pull_dashboards_keys({ config = { connection_id = "c" }, cursor = { page = 1000 } }, nil, { service = svc }))
            test.is_true(deep.has_more)
            test.eq(deep.next_cursor.page, 1001)
        end)

        test.it("keeps alert paging in place when an earlier alert resolves between pages", function()
            local prints = { "fp-1", "fp-2", "fp-3", "fp-4" }
            local svc = {
                list_alerts = function()
                    local alerts: { any } = {}
                    for _, fp in ipairs(prints) do
                        alerts[#alerts + 1] = { fingerprint = fp, state = "active", labels = {} }
                    end
                    return { success = true, alerts = alerts }, nil
                end,
            }
            local first = assert(pull_core.pull_alerts({ config = { connection_id = "c" }, limit = 2 }, nil, { service = svc }))
            table.remove(prints, 1)
            local second = assert(pull_core.pull_alerts({ config = { connection_id = "c" }, limit = 2, cursor = first.next_cursor }, nil, { service = svc }))
            test.eq(#second.items, 2)
            test.eq(second.items[1].item_key, "grafana:alert:fp-3")
            test.is_false(second.has_more)
        end)

        test.it("pulls grafana_alerts and incremental grafana_annotations with same-millisecond watermark tie handling", function()
            local cid = register_conn()
            local orig_http = api._http
            api._http = {
                request = function(_method: string, url: string, _opts: any): (any?, error?)
                    if url:find("/api/alertmanager/grafana/api/v2/alerts", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                {
                                    fingerprint = "alert-fp-1",
                                    status = { state = "active" },
                                    startsAt = "2026-12-29T18:00:00Z",
                                    updatedAt = "2026-12-29T18:01:00Z",
                                    labels = { alertname = "DiskFull", severity = "critical" },
                                    annotations = { summary = "Disk > 95%" },
                                },
                            }),
                            headers = {},
                        }, nil
                    end
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            { id = 11, time = 1735689600500, text = "Deploy B", tags = { "deploy" }, type = "annotation" },
                            { id = 10, time = 1735689600500, text = "Deploy A", tags = { "deploy" }, type = "annotation" },
                        }),
                        headers = {},
                    }, nil
                end,
            }

            local ok, run_err = pcall(function()
                -- Alerts pull + pull_keys
                local al, al_err = pull_core.pull_alerts({ config = { connection_id = cid, active = true } })
                test.is_nil(al_err)
                test.is_true(al.success)
                test.eq(#al.items, 1)
                test.eq(al.items[1].item_key, "grafana:alert:alert-fp-1")
                test.is_true(al.coverage.final)

                -- Deterministic multi-key alert_item source_version / dedup_key check
                local multi_a = pull_core.alert_item({
                    fingerprint = "fp-multi",
                    state = "active",
                    updated_at = "2026-12-29T18:01:00Z",
                    labels = { z_label = "9", a_label = "1", m_label = "5", env = "prod", service = "api" },
                })
                local multi_b = pull_core.alert_item({
                    fingerprint = "fp-multi",
                    state = "active",
                    updated_at = "2026-12-29T18:01:00Z",
                    labels = { service = "api", env = "prod", m_label = "5", a_label = "1", z_label = "9" },
                })
                test.eq(multi_a.source_version, multi_b.source_version)
                test.eq(multi_a.dedup_key, multi_b.dedup_key)

                -- Annotations pull 1 emits both same-ms rows sorted deterministically (DESC)
                local a1, ae1 = pull_core.pull_annotations({ config = { connection_id = cid }, limit = 10 })
                test.is_nil(ae1)
                test.is_true(a1.success)
                test.eq(#a1.items, 2)
                test.eq(a1.items[1].item_key, "grafana:annotation:11")
                test.eq(a1.items[2].item_key, "grafana:annotation:10")
                test.eq(a1.next_cursor.watermark_ms, 1735689600500)
                test.is_true(a1.next_cursor.seen_at_wm["10"])
                test.is_true(a1.next_cursor.seen_at_wm["11"])

                -- Annotations pull 2 with cursor deduplicates same-ms ties cleanly (0 duplicates)
                local a2, ae2 = pull_core.pull_annotations({ config = { connection_id = cid }, cursor = a1.next_cursor, limit = 10 })
                test.is_nil(ae2)
                test.is_true(a2.success)
                test.eq(#a2.items, 0)
                test.is_false(a2.has_more)

                -- Capacity-scoped RATE_LIMITED passes straight through as typed RPC error
                local _, cap_err = pull_core.pull_alerts({ config = { connection_id = cid } }, nil, {
                    service = {
                        list_alerts = function()
                            return nil, errors.new({
                                kind = errors.RATE_LIMITED,
                                message = "capacity exhausted",
                                details = { scope = "capacity" },
                            })
                        end,
                    },
                })
                test.not_nil(cap_err)
                test.is_true(errors.is(cap_err, errors.RATE_LIMITED))
            end)
            api._http = orig_http
            test.is_true(ok, tostring(run_err))
        end)

        test.it("paginates multi-page descending grafana_annotations (25 rows, limit=10, including region annotations & ties) with ZERO dropped rows and enforces allowed_folder_uids", function()
            local cid = register_conn()
            local restricted_cid = register_conn({ allowed_folder_uids = "sre-folder" })

            -- Build 25 annotations matching Grafana's ORDER BY epoch_end DESC, epoch DESC:
            -- IDs 1..25, timestamps 1735689601000..1735689624000, with:
            --   * boundary tie: IDs 15 and 16 share eff_ms = 1735689615000
            --   * region annotation: ID 25 starts at 1735689620000 and ends at 1735689630000
            local dataset: { { [string]: any } } = {}
            for i = 1, 24 do
                local ts = 1735689600000 + (i == 16 and 15 or i) * 1000
                dataset[#dataset + 1] = {
                    id = i,
                    time = ts,
                    timeEnd = ts,
                    text = "Annotation #" .. tostring(i),
                    tags = { "deploy" },
                    type = "annotation",
                }
            end
            dataset[#dataset + 1] = {
                id = 25,
                time = 1735689620000,
                timeEnd = 1735689630000,
                text = "Region maintenance #25",
                tags = { "maint" },
                type = "annotation",
            }
            -- Sort dataset strictly like Grafana SQL: epoch_end DESC, epoch DESC, id DESC
            table.sort(dataset, function(a: { [string]: any }, b: { [string]: any }): boolean
                if a.timeEnd ~= b.timeEnd then return a.timeEnd > b.timeEnd end
                if a.time ~= b.time then return a.time > b.time end
                return a.id > b.id
            end)

            local orig_http = api._http
            api._http = {
                request = function(_method: string, url: string, _opts: any): (any?, error?)
                    if url:find("/api/dashboards/uid/dash-hr", 1, true) then
                        return { status_code = 200, url = url, body = '{"meta":{"folderUid":"hr-folder"},"dashboard":{"uid":"dash-hr"}}', headers = {} }, nil
                    end
                    local from_s = url:match("[?&]from=(%d+)")
                    local to_s = url:match("[?&]to=(%d+)")
                    local lim_s = url:match("[?&]limit=(%d+)")
                    local from_ms = from_s and tonumber(from_s) or nil
                    local to_ms = to_s and tonumber(to_s) or nil
                    local lim = lim_s and tonumber(lim_s) or 100

                    local ranged = from_ms ~= nil and to_ms ~= nil and from_ms > 0 and to_ms > 0
                    local matched: { any } = {}
                    for _, row in ipairs(dataset) do
                        if not ranged or (row.time <= (to_ms :: number) and row.timeEnd >= (from_ms :: number)) then
                            matched[#matched + 1] = row
                            if #matched >= lim then break end
                        end
                    end
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode(matched),
                        headers = {},
                    }, nil
                end,
            }

            local ok, run_err = pcall(function()
                local collected: { [string]: boolean } = {}
                local total_emitted = 0
                local cur: any = nil
                local pages = 0

                repeat
                    pages = pages + 1
                    local page, err = pull_core.pull_annotations({
                        config = { connection_id = cid },
                        cursor = cur,
                        limit = 10,
                    })
                    test.is_nil(err)
                    test.is_true(page.success)
                    for _, item in ipairs(page.items) do
                        test.is_nil(collected[item.item_key], "duplicate item emitted: " .. tostring(item.item_key))
                        collected[item.item_key] = true
                        total_emitted = total_emitted + 1
                    end
                    if page.has_more then
                        -- Watermark must NOT jump ahead until the backward pass completes!
                        test.eq(page.next_cursor.watermark_ms, 0)
                        test.not_nil(page.next_cursor.walk_to_ms)
                    end
                    cur = page.next_cursor
                    test.is_true(pages <= 10, "pagination loop safety bound exceeded")
                until not page.has_more

                test.eq(pages, 3)
                test.eq(total_emitted, 25, "all 25 annotations must be emitted with zero dropped rows")
                for i = 1, 25 do
                    test.is_true(collected["grafana:annotation:" .. tostring(i)], "missing annotation #" .. tostring(i))
                end
                -- Final committed watermark equals region annotation #25's timeEnd (1735689630000)
                test.eq(cur.watermark_ms, 1735689630000)
                test.is_true(cur.seen_at_wm["25"])
                test.is_nil(cur.walk_to_ms)

                -- Subsequent poll with committed cursor emits 0 items
                local follow, f_err = pull_core.pull_annotations({
                    config = { connection_id = cid },
                    cursor = cur,
                    limit = 10,
                })
                test.is_nil(f_err)
                test.is_true(follow.success)
                test.eq(#follow.items, 0)
                test.is_false(follow.has_more)

                -- Guardrail check on pull_annotations when allowed_folder_uids is active:
                -- both unscoped and disallowed dashboard_uid fail closed with permission_denied
                local r_unscoped, e_unscoped = pull_core.pull_annotations({
                    config = { connection_id = restricted_cid },
                    limit = 10,
                })
                test.is_nil(e_unscoped)
                test.is_false(r_unscoped.success)
                test.eq(r_unscoped.error.code, "permission_denied")
                test.is_false(r_unscoped.error.retriable)

                local r_disallowed, e_disallowed = pull_core.pull_annotations({
                    config = { connection_id = restricted_cid, dashboard_uid = "dash-hr" },
                    limit = 10,
                })
                test.is_nil(e_disallowed)
                test.is_false(r_disallowed.success)
                test.eq(r_disallowed.error.code, "permission_denied")
                test.is_false(r_disallowed.error.retriable)
            end)
            api._http = orig_http
            test.is_true(ok, tostring(run_err))
        end)

        test.it("fails closed with stalled error (zero request storm) on overlapping region annotations saturating limit, and streams/guards pull_alerts without false complete coverage", function()
            local cid = register_conn()
            local orig_http = api._http
            local overlap_calls = 0

            -- Cold Helium overlapping region annotations repro:
            -- #1 [1000, 5000], #2 [1000, 4900], interior point #3 [2000, 2000], limit = 2
            local overlap_rows = {
                { id = 1, time = 1000, timeEnd = 5000, text = "Region 1", tags = {}, type = "annotation" },
                { id = 2, time = 1000, timeEnd = 4900, text = "Region 2", tags = {}, type = "annotation" },
                { id = 3, time = 2000, timeEnd = 2000, text = "Interior point 3", tags = {}, type = "annotation" },
            }

            -- 15 alerts for pull_alerts multi-page streaming test (limit = 10)
            local alert_rows: { any } = {}
            for i = 1, 15 do
                alert_rows[#alert_rows + 1] = {
                    fingerprint = string.format("fp-%02d", i),
                    status = { state = "active" },
                    startsAt = "2026-12-29T18:00:00Z",
                    updatedAt = "2026-12-29T18:01:00Z",
                    labels = { alertname = "Alert" .. tostring(i) },
                    annotations = {},
                }
            end

            api._http = {
                request = function(_method: string, url: string, _opts: any): (any?, error?)
                    if url:find("/api/alertmanager/grafana/api/v2/alerts", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode(alert_rows),
                            headers = {},
                        }, nil
                    end
                    overlap_calls = overlap_calls + 1
                    local from_ms = tonumber(url:match("[?&]from=(%d+)")) or 0
                    local to_ms = tonumber(url:match("[?&]to=(%d+)")) or 0
                    local ranged = from_ms > 0 and to_ms > 0
                    local lim = tonumber(url:match("[?&]limit=(%d+)")) or 2
                    local matched: { any } = {}
                    for _, row in ipairs(overlap_rows) do
                        if not ranged or (row.time <= to_ms and row.timeEnd >= from_ms) then
                            matched[#matched + 1] = row
                            if #matched >= lim then break end
                        end
                    end
                    return { status_code = 200, url = url, body = json.encode(matched), headers = {} }, nil
                end,
            }

            local ok, run_err = pcall(function()
                -- 1. Overlapping region annotations: page 1 returns #1 and #2, page 2 fails closed with stalled
                local p1, e1 = pull_core.pull_annotations({ config = { connection_id = cid }, limit = 2 })
                test.is_nil(e1)
                test.is_true(p1.success)
                test.eq(#p1.items, 2)
                test.is_true(p1.has_more)
                test.eq(p1.next_cursor.walk_to_ms, 4900)
                test.eq(p1.next_cursor.watermark_ms, 0)

                local p2, e2 = pull_core.pull_annotations({ config = { connection_id = cid }, cursor = p1.next_cursor, limit = 2 })
                test.is_nil(e2)
                test.is_false(p2.success, "overlapping region saturation MUST fail closed, never silently drop #3")
                test.eq(p2.error.code, "stalled")
                test.is_false(p2.error.retriable)
                test.eq(overlap_calls, 2, "must fail closed immediately after 2 HTTP calls (zero request storm)")

                -- 2. pull_alerts streams all 15 alerts across 2 pages (limit=10) with final=false then final=true
                local ap1, ae1 = pull_core.pull_alerts({ config = { connection_id = cid }, limit = 10 })
                test.is_nil(ae1)
                test.is_true(ap1.success)
                test.eq(#ap1.items, 10)
                test.is_true(ap1.has_more)
                test.is_false(ap1.coverage.final)
                test.eq(ap1.next_cursor.after, "fp-10")

                local ap2, ae2 = pull_core.pull_alerts({ config = { connection_id = cid }, cursor = ap1.next_cursor, limit = 10 })
                test.is_nil(ae2)
                test.is_true(ap2.success)
                test.eq(#ap2.items, 5)
                test.is_false(ap2.has_more)
                test.is_true(ap2.coverage.final)
                test.is_nil(ap2.next_cursor.after)

                -- 3. Truncated alert snapshot MUST fail closed and NEVER falsely claim complete coverage
                local tr_res, tr_err = pull_core.pull_alerts({ config = { connection_id = cid }, limit = 10 }, nil, {
                    service = {
                        list_alerts_for_source = function()
                            return {
                                success = true,
                                alerts = {},
                                total_count = 6000,
                                truncated = true,
                            }, nil
                        end,
                    },
                })
                test.is_nil(tr_err)
                test.is_false(tr_res.success)
                test.eq(tr_res.error.code, "provider_unavailable")
                test.is_nil(tr_res.coverage)
            end)
            api._http = orig_http
            test.is_true(ok, tostring(run_err))
        end)

        test.it("does not poison pass_max_ms or seen_at_wm when a mid-pass region annotation arrives on page 2+ with timeEnd > page-1 pass_max_ms", function()
            local cid = register_conn()
            local orig_http = api._http
            local page_calls = 0

            -- Initial dataset at Page 1: #10 (1735689605000), #9 (1735689604000), #8 (1735689603000)
            -- Mid-pass before Page 2 (walk_to_ms = 1735689604000): region annotation #99 arrives
            -- with time = 1735689602000 (<= walk_to_ms) and timeEnd = 1735689609000 (> page-1 pass_max_ms)!
            local T10 = 1735689605000
            local T9 = 1735689604000
            local T8 = 1735689603000
            local T99_START = 1735689602000
            local T99_END = 1735689609000
            local rows_live: { { [string]: any } } = {
                { id = 10, time = T10, timeEnd = T10, text = "Point #10", tags = {}, type = "annotation" },
                { id = 9, time = T9, timeEnd = T9, text = "Point #9", tags = {}, type = "annotation" },
                { id = 8, time = T8, timeEnd = T8, text = "Point #8", tags = {}, type = "annotation" },
            }

            api._http = {
                request = function(_method: string, url: string, _opts: any): (any?, error?)
                    page_calls = page_calls + 1
                    if page_calls == 2 then
                        -- Inject mid-pass region annotation #99 before serving Page 2!
                        rows_live[#rows_live + 1] = {
                            id = 99,
                            time = T99_START,
                            timeEnd = T99_END,
                            text = "Mid-pass region #99",
                            tags = { "incident" },
                            type = "annotation",
                        }
                    end
                    table.sort(rows_live, function(a: { [string]: any }, b: { [string]: any }): boolean
                        if a.timeEnd ~= b.timeEnd then return a.timeEnd > b.timeEnd end
                        if a.time ~= b.time then return a.time > b.time end
                        return a.id > b.id
                    end)
                    local from_s = url:match("[?&]from=(%d+)")
                    local to_s = url:match("[?&]to=(%d+)")
                    local lim = tonumber(url:match("[?&]limit=(%d+)")) or 10
                    local from_ms = from_s and tonumber(from_s) or nil
                    local to_ms = to_s and tonumber(to_s) or nil
                    local matched: { any } = {}
                    for _, row in ipairs(rows_live) do
                        local ok_from = (not from_ms) or (row.timeEnd >= (from_ms :: number))
                        local ok_to = (not to_ms) or (row.time <= (to_ms :: number))
                        if ok_from and ok_to then
                            matched[#matched + 1] = row
                            if #matched >= lim then break end
                        end
                    end
                    return { status_code = 200, url = url, body = json.encode(matched), headers = {} }, nil
                end,
            }

            local ok, run_err = pcall(function()
                -- Page 1 (limit=2): returns #10 (T10) and #9 (T9), sets walk_to_ms = T9
                local p1, e1 = pull_core.pull_annotations({ config = { connection_id = cid }, limit = 2 })
                test.is_nil(e1)
                test.is_true(p1.success)
                test.eq(#p1.items, 2)
                test.is_true(p1.has_more)
                test.eq(p1.next_cursor.walk_to_ms, T9)
                test.eq(p1.next_cursor.pass_max_ms, T10)

                -- Page 2 (limit=5, to_ms=T9): Grafana returns #99 (time=T99_START, timeEnd=T99_END), #9 (T9), #8 (T8).
                -- #99 is skipped (eff T99_END > walk_to_ms T9), #9 is skipped (seen_at_walk_to), #8 is emitted.
                -- CRITICAL: #99 must NOT advance watermark_ms to T99_END or poison seen_at_wm!
                local p2, e2 = pull_core.pull_annotations({ config = { connection_id = cid }, cursor = p1.next_cursor, limit = 5 })
                test.is_nil(e2)
                test.is_true(p2.success)
                test.eq(#p2.items, 1)
                test.eq(p2.items[1].item_key, "grafana:annotation:8")
                test.is_false(p2.has_more)
                test.eq(p2.next_cursor.watermark_ms, T10, "watermark_ms must NOT jump to skipped #99's timeEnd")
                test.is_true(p2.next_cursor.seen_at_wm["10"])
                test.is_nil(p2.next_cursor.seen_at_wm["99"], "skipped #99 must NOT poison seen_at_wm")

                -- Subsequent poll from committed watermark (from_ms=T10, to_ms=nil) MUST emit #99!
                local p3, e3 = pull_core.pull_annotations({ config = { connection_id = cid }, cursor = p2.next_cursor, limit = 5 })
                test.is_nil(e3)
                test.is_true(p3.success)
                test.eq(#p3.items, 1)
                test.eq(p3.items[1].item_key, "grafana:annotation:99")
                test.is_false(p3.has_more)
                test.eq(p3.next_cursor.watermark_ms, T99_END)
                test.is_true(p3.next_cursor.seen_at_wm["99"])
            end)
            api._http = orig_http
            test.is_true(ok, tostring(run_err))
        end)

        test.it("enforces at_most_once annotation sink semantics: dest_ref noop, permission_denied, and post-2xx ambiguous -> UNCERTAIN provider_unavailable", function()
            local settings_def = assert(contract.get("kickside.settings:settings"))
            local settings_inst = assert(settings_def:with_actor(security.actor()):with_scope(security.scope()):open())
            test.is_true(settings_inst:set({ namespace = "kickside.grafana.settings", key = "access_mode", value = "read_write" }).success)

            local cid = register_conn({ access_mode = "read_write", allowed_folder_uids = "sre-folder" })
            local ro_cid = register_conn({ access_mode = "read_only" })

            local orig_http = api._http
            local http_calls = 0
            local post_mode = "ok"
            api._http = {
                request = function(method: string, url: string, _opts: any): (any?, error?)
                    http_calls = http_calls + 1
                    if method == "GET" and url:find("/api/dashboards/uid/dash-ok", 1, true) then
                        return { status_code = 200, url = url, body = '{"meta":{"folderUid":"sre-folder"},"dashboard":{"uid":"dash-ok"}}', headers = {} }, nil
                    end
                    if method == "GET" and url:find("/api/dashboards/uid/dash-denied", 1, true) then
                        return { status_code = 200, url = url, body = '{"meta":{"folderUid":"other-folder"},"dashboard":{"uid":"dash-denied"}}', headers = {} }, nil
                    end
                    if method == "POST" and url:find("/api/annotations", 1, true) then
                        if post_mode == "ok" then
                            return { status_code = 200, url = url, body = '{"id":901,"message":"Annotation added"}', headers = {} }, nil
                        elseif post_mode == "malformed_2xx" then
                            return { status_code = 200, url = url, body = "truncated{json", headers = {} }, nil
                        elseif post_mode == "missing_id_2xx" then
                            return { status_code = 200, url = url, body = '{"message":"ok"}', headers = {} }, nil
                        end
                    end
                    return { status_code = 404, url = url, body = '{"message":"not found"}', headers = {} }, nil
                end,
            }

            local ok, run_err = pcall(function()
                -- 1. Pre-send read_only maps to permission_denied (retriable=false, scope=connection)
                local r_ro, e_ro = annotation_sink.write({
                    origin = "auto_1",
                    identity_key = "k1",
                    idempotency_key = "idem1",
                    config = { connection_id = ro_cid },
                    input = { text = "Deploy" },
                })
                test.is_nil(e_ro)
                test.is_false(r_ro.success)
                test.eq(r_ro.error.code, "permission_denied")
                test.is_false(r_ro.error.retriable)
                test.eq(r_ro.error.scope, "connection")

                -- 2. Pre-send allowed_folder_uids violation maps to permission_denied (retriable=false, scope=connection)
                local r_fl, e_fl = annotation_sink.write({
                    origin = "auto_1",
                    identity_key = "k2",
                    idempotency_key = "idem2",
                    config = { connection_id = cid },
                    input = { text = "Deploy", dashboard_uid = "dash-denied" },
                })
                test.is_nil(e_fl)
                test.is_false(r_fl.success)
                test.eq(r_fl.error.code, "permission_denied")
                test.is_false(r_fl.error.retriable)
                test.eq(r_fl.error.scope, "connection")

                -- 3. Successful write returns created + dest_ref + dest_version
                post_mode = "ok"
                local r_ok, e_ok = annotation_sink.write({
                    origin = "auto_1",
                    identity_key = "k3",
                    idempotency_key = "idem3",
                    config = { connection_id = cid, dashboard_uid = "dash-ok", default_tags = "release,prod" },
                    input = { text = "Deployed v4.0", tags = { "api" } },
                })
                test.is_nil(e_ok)
                test.is_true(r_ok.success)
                test.eq(r_ok.result, "created")
                test.eq(r_ok.dest_ref.annotation_id, "901")
                test.eq(r_ok.dest_ref.base_origin, BASE_URL)
                test.eq(r_ok.dest_ref.dashboard_uid, "dash-ok")
                test.not_nil(r_ok.dest_version)

                -- 4. Resync with matching dest_ref returns noop with ZERO HTTP calls!
                local calls_before = http_calls
                local r_noop, e_noop = annotation_sink.write({
                    origin = "auto_1",
                    identity_key = "k3",
                    idempotency_key = "idem3",
                    config = { connection_id = cid, dashboard_uid = "dash-ok" },
                    input = { text = "Deployed v4.0" },
                    dest_ref = r_ok.dest_ref,
                })
                test.is_nil(e_noop)
                test.is_true(r_noop.success)
                test.eq(r_noop.result, "noop")
                test.eq(http_calls, calls_before, "dest_ref noop must issue ZERO outbound HTTP calls")

                -- 5. Mismatched dest_ref base_origin rejected as invalid_request
                local r_bad_ref, _ = annotation_sink.write({
                    origin = "auto_1",
                    identity_key = "k3",
                    idempotency_key = "idem3",
                    config = { connection_id = cid, dashboard_uid = "dash-ok" },
                    input = { text = "Deployed v4.0" },
                    dest_ref = { annotation_id = "901", base_origin = "https://other.grafana.example.com", dashboard_uid = "dash-ok" },
                })
                test.is_false(r_bad_ref.success)
                test.eq(r_bad_ref.error.code, "invalid_request")

                -- 6. Post-2xx malformed JSON -> provider_unavailable (retriable=true, scope=provider -> UNCERTAIN)
                post_mode = "malformed_2xx"
                local r_mal, e_mal = annotation_sink.write({
                    origin = "auto_1",
                    identity_key = "k4",
                    idempotency_key = "idem4",
                    config = { connection_id = cid },
                    input = { text = "Deploy ambiguous 1" },
                })
                test.is_nil(e_mal)
                test.is_false(r_mal.success)
                test.eq(r_mal.error.code, "provider_unavailable")
                test.is_true(r_mal.error.retriable)
                test.eq(r_mal.error.scope, "provider")

                -- 7. Post-2xx JSON missing annotation id -> provider_unavailable (retriable=true, scope=provider -> UNCERTAIN)
                post_mode = "missing_id_2xx"
                local r_mid, e_mid = annotation_sink.write({
                    origin = "auto_1",
                    identity_key = "k5",
                    idempotency_key = "idem5",
                    config = { connection_id = cid },
                    input = { text = "Deploy ambiguous 2" },
                })
                test.is_nil(e_mid)
                test.is_false(r_mid.success)
                test.eq(r_mid.error.code, "provider_unavailable")
                test.is_true(r_mid.error.retriable)
                test.eq(r_mid.error.scope, "provider")
            end)
            api._http = orig_http
            settings_inst:unset({ namespace = "kickside.grafana.settings", key = "access_mode" })
            test.is_true(ok, tostring(run_err))
        end)
    end)
end

return { run = test.run_cases(define_tests) }
