-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive transport, service, PromQL, Alerting, Silences, Annotations,
-- allowlist/range/duration guardrails, and webhook tests for kickside/grafana.

local test = require("test")
local contract = require("contract")
local hash = require("hash")
local json = require("json")
local security = require("security")
local time = require("time")
local uuid = require("uuid")
local component = require("component")
local api = require("api")
local service = require("service")
local webhook_auth = require("webhook_auth")

local BASE_URL = "https://ops.grafana.example.com"
local FAKE_TOKEN = "glsa" .. "_unit_test_tok_0001"
local FAKE_WH_SECRET = "grafana_wh_secret_unit_0001"

local function register_conn(overrides: { [string]: any }?): string
    local cid = uuid.v4()
    local pctx: { [string]: any } = {
        base_url = BASE_URL,
        service_account_token = FAKE_TOKEN,
        org_id = "2",
        access_mode = "read_write",
        webhook_secret = FAKE_WH_SECRET,
        timeout_seconds = "15",
    }
    if type(overrides) == "table" then
        for k, v in pairs(overrides :: { [string]: any }) do
            pctx[k] = v
        end
    end
    local svc = assert(component.get_service())
    local reg = svc:register({
        component_id = cid,
        impl_id = "kickside.grafana.connection:connection",
        meta = { class = "connection", provider = "grafana", title = "Test Grafana" },
        private_context = pctx,
    })
    test.is_true(reg.success, tostring(reg.error))
    return cid
end

local function set_workspace_access_mode(mode: string)
    local def = assert(contract.get("kickside.settings:settings"))
    local inst = assert(def:with_actor(security.actor()):with_scope(security.scope()):open())
    test.is_true(inst:set({ namespace = "kickside.grafana.settings", key = "access_mode", value = mode }).success)
end

local function unset_workspace_setting(key: string)
    local def = assert(contract.get("kickside.settings:settings"))
    local inst = assert(def:with_actor(security.actor()):with_scope(security.scope()):open())
    inst:unset({ namespace = "kickside.grafana.settings", key = key })
end

local function define_tests()
    test.describe("grafana hardened HTTP transport, service operations, guardrails, and webhooks", function()
        test.it("enforces Bearer + X-Grafana-Org-Id headers, 3xx refusal, reply.url parity, 5xx suppression, 429 Retry-After, redaction, and non-retryable post-2xx mutations", function()
            local orig_http = api._http
            local captured_headers: { [string]: string } = {}
            local captured_url = ""
            local next_reply: any = nil
            local next_err: any = nil

            api._http = {
                request = function(_method: string, url: string, opts: any): (any?, error?)
                    captured_url = url
                    captured_headers = opts.headers or {}
                    return next_reply, next_err
                end,
            }

            local ok, run_err = pcall(function()
                local cid = register_conn({ org_id = "7" })
                local conn = {
                    component_id = cid,
                    base_url = BASE_URL,
                    service_account_token = FAKE_TOKEN,
                    org_id = "7",
                    timeout_seconds = 15,
                }

                -- 1. Happy path with Authorization + X-Grafana-Org-Id
                next_reply = {
                    status_code = 200,
                    url = BASE_URL .. "/api/org",
                    body = '{"id":7,"name":"Platform SRE"}',
                    headers = {},
                }
                local res, err = api.get_org(conn)
                test.is_nil(err)
                test.is_true(res.success)
                test.eq(captured_headers["Authorization"], "Bearer " .. FAKE_TOKEN)
                test.eq(captured_headers["X-Grafana-Org-Id"], "7")
                test.eq(captured_url, BASE_URL .. "/api/org")

                -- 2. 3xx redirect refused
                next_reply = {
                    status_code = 302,
                    url = "https://evil.example.com/steal",
                    body = "",
                    headers = { Location = "https://evil.example.com/steal" },
                }
                local _, redir_err = api.get_org(conn)
                test.not_nil(redir_err)
                test.is_true(errors.is(redir_err, errors.PERMISSION_DENIED))

                -- 3. Missing reply.url fails closed
                next_reply = { status_code = 200, url = "", body = '{"id":7}', headers = {} }
                local _, no_url_err = api.get_org(conn)
                test.not_nil(no_url_err)
                test.is_true(errors.is(no_url_err, errors.PERMISSION_DENIED))

                -- 4. Mismatched reply.url origin/path fails closed
                next_reply = { status_code = 200, url = "https://other.grafana.example.com/api/org", body = '{"id":7}', headers = {} }
                local _, mismatch_err = api.get_org(conn)
                test.not_nil(mismatch_err)
                test.is_true(errors.is(mismatch_err, errors.PERMISSION_DENIED))

                -- 5. Complete 5xx body suppression
                next_reply = {
                    status_code = 502,
                    url = BASE_URL .. "/api/org",
                    body = "INTERNAL STACK TRACE SECRET_DATA " .. FAKE_TOKEN,
                    headers = {},
                }
                local r502, e502 = api.get_org(conn)
                test.is_nil(e502)
                test.is_false(r502.success)
                test.eq(r502.details, "[5xx response body redacted]")
                test.is_true(tostring(r502.error):find("STACK TRACE", 1, true) == nil)
                test.is_true(tostring(r502.error):find(FAKE_TOKEN, 1, true) == nil)

                -- 6. 429 Retry-After parsing + live capacity_http retry-floor backoff
                next_reply = {
                    status_code = 429,
                    url = BASE_URL .. "/api/org",
                    body = '{"message":"rate limited"}',
                    headers = { ["Retry-After"] = "12" },
                }
                local r429, e429 = api.get_org(conn)
                test.is_nil(e429)
                test.is_false(r429.success)
                test.eq(r429.error_kind, "rate_limited")
                test.eq(r429.retry_after_ms, 12000)

                -- Immediate follow-up on the same connection is paced by capacity_http
                local _, cap_paced_err = api.get_org(conn)
                test.not_nil(cap_paced_err)
                test.is_true(errors.is(cap_paced_err, errors.RATE_LIMITED))

                -- Use a fresh registered connection for 401 redaction & post-2xx mutation checks
                local cid2 = register_conn({ org_id = "7" })
                local conn2 = {
                    component_id = cid2,
                    base_url = BASE_URL,
                    service_account_token = FAKE_TOKEN,
                    org_id = "7",
                    timeout_seconds = 15,
                }

                next_reply = {
                    status_code = 401,
                    url = BASE_URL .. "/api/org",
                    body = '{"message":"invalid Bearer ' .. FAKE_TOKEN .. '"}',
                    headers = {},
                }
                local r401, e401 = api.get_org(conn2)
                test.is_nil(e401)
                test.is_false(r401.success)
                test.is_true(tostring(r401.error):find(FAKE_TOKEN, 1, true) == nil)
                test.is_true(tostring(r401.details):find(FAKE_TOKEN, 1, true) == nil)

                -- 7. Post-2xx malformed JSON: read is retryable=true, mutation is retryable=false & post_2xx_ambiguous=true
                next_reply = {
                    status_code = 200,
                    url = BASE_URL .. "/api/org",
                    body = "not-json{",
                    headers = {},
                }
                local bad_read, br_err = api.get_org(conn2)
                test.is_nil(br_err)
                test.is_false(bad_read.success)
                test.is_true(bad_read.retryable)
                test.is_false(bad_read.post_2xx_ambiguous)

                next_reply = {
                    status_code = 200,
                    url = BASE_URL .. "/api/annotations",
                    body = "not-json{",
                    headers = {},
                }
                local bad_mut, bm_err = api.create_annotation(conn2, { text = "deploy" })
                test.is_nil(bm_err)
                test.is_false(bad_mut.success)
                test.is_false(bad_mut.retryable, "post-2xx mutation failure must be retryable=false for direct callers")
                test.is_true(bad_mut.post_2xx_ambiguous)
            end)
            api._http = orig_http
            test.is_true(ok, tostring(run_err))
        end)

        test.it("sends both annotation time bounds or neither", function()
            local cid = register_conn()
            local orig_http = api._http
            local seen = ""
            api._http = {
                request = function(_method: string, url: string): (any?, error?)
                    seen = url
                    if url:find("/api/annotations", 1, true) then
                        return { status_code = 200, url = url, body = "[]", headers = {} }, nil
                    end
                    return { status_code = 404, url = url, body = "{}", headers = {} }, nil
                end,
            }

            local ok, run_err = pcall(function()
                assert(service.list_annotations(cid, { from_ms = 5000 }))
                test.is_true(string.find(seen, "from=5000") ~= nil)
                test.not_nil(seen:match("[?&]to=%d+"))
                assert(service.list_annotations(cid, { to_ms = 9000 }))
                test.is_true(string.find(seen, "to=9000") ~= nil)
                test.is_true(string.find(seen, "from=1&") ~= nil)
                assert(service.list_annotations(cid, {}))
                test.is_nil(seen:match("[?&]from="))

            end)
            api._http = orig_http
            test.is_true(ok, tostring(run_err))
        end)

        test.it("pages discovery through every folder and dashboard", function()
            local cid = register_conn()
            local orig_http = api._http
            api._http = {
                request = function(_method: string, url: string): (any?, error?)
                    local hits: { any } = {}
                    if url:find("/api/search", 1, true) then
                        local kind = url:match("type=(dash%-%a+)")
                        local page = tonumber(url:match("[?&]page=(%d+)")) or 1
                        local limit = tonumber(url:match("[?&]limit=(%d+)")) or 1000
                        for i = (page - 1) * limit + 1, math.min(230, page * limit) do
                            hits[#hits + 1] = { uid = tostring(kind) .. "-" .. tostring(i), title = "t", type = kind }
                        end
                    end
                    return { status_code = 200, url = url, body = #hits > 0 and json.encode(hits) or "[]", headers = {} }, nil
                end,
            }
            local ok, run_err = pcall(function()
                local found = assert(service.discover_resources(cid, {}))
                test.eq(#found.resources, 460)
            end)
            api._http = orig_http
            test.is_true(ok, tostring(run_err))
        end)

        test.it("never retries a write the server may have applied", function()
            local orig_http = api._http
            api._http = {
                request = function(_method: string, url: string): (any?, error?)
                    return { status_code = 502, url = url, body = "", headers = {} }, nil
                end,
            }
            local ok, run_err = pcall(function()
                local conn = { base_url = BASE_URL, service_account_token = FAKE_TOKEN, timeout_seconds = 15 }
                test.is_false(assert(api.create_annotation(conn, { text = "x" })).retryable)
                test.is_true(assert(api.get_org(conn)).retryable)
            end)
            api._http = orig_http
            test.is_true(ok, tostring(run_err))
        end)

        test.it("runs all 8 read operations + test_connection + discover_resources with allowlist and PromQL range/step guardrails", function()
            set_workspace_access_mode("read_write")
            local cid = register_conn({
                allowed_datasource_uids = "prom-prod,loki-prod",
                allowed_folder_uids = "sre-folder",
                max_query_range_seconds = "3600",
            })

            local orig_http = api._http
            local requests: { { method: string, url: string, body: string? } } = {}
            api._http = {
                request = function(method: string, url: string, opts: any): (any?, error?)
                    requests[#requests + 1] = { method = method, url = url, body = opts.body }
                    if url:find("/api/org", 1, true) then
                        return { status_code = 200, url = url, body = '{"id":2,"name":"SRE Org"}', headers = {} }, nil
                    end
                    if url:find("/api/datasources/uid/prom-prod", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({ id = 1, uid = "prom-prod", name = "Prometheus Prod", type = "prometheus" }),
                            headers = {},
                        }, nil
                    end
                    if url:find("/api/datasources/uid/loki-prod", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({ id = 2, uid = "loki-prod", name = "Loki Prod", type = "loki" }),
                            headers = {},
                        }, nil
                    end
                    if url:find("/api/datasources", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                { id = 1, uid = "prom-prod", name = "Prometheus Prod", type = "prometheus", isDefault = true },
                                { id = 2, uid = "loki-prod", name = "Loki Prod", type = "loki", isDefault = false },
                                { id = 3, uid = "prom-secret", name = "Secret Prom", type = "prometheus", isDefault = false },
                            }),
                            headers = {},
                        }, nil
                    end
                    if url:find("/api/search", 1, true) then
                        if url:find("type=dash-folder", 1, true) then
                            return {
                                status_code = 200,
                                url = url,
                                body = json.encode({
                                    { id = 10, uid = "sre-folder", title = "SRE", type = "dash-folder" },
                                    { id = 11, uid = "hr-folder", title = "HR", type = "dash-folder" },
                                }),
                                headers = {},
                            }, nil
                        end
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                { id = 100, uid = "dash-api", title = "API Overview", type = "dash-db", folderUid = "sre-folder", tags = { "prod", "api" } },
                                { id = 101, uid = "dash-hr", title = "HR Metrics", type = "dash-db", folderUid = "hr-folder", tags = { "hr" } },
                            }),
                            headers = {},
                        }, nil
                    end
                    if url:find("/api/dashboards/uid/dash-api", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                meta = { folderUid = "sre-folder", folderTitle = "SRE", url = "/d/dash-api/api" },
                                dashboard = {
                                    id = 100,
                                    uid = "dash-api",
                                    title = "API Overview",
                                    version = 4,
                                    tags = { "prod" },
                                    panels = {
                                        {
                                            id = 1,
                                            title = "Request Rate",
                                            type = "timeseries",
                                            datasource = { uid = "prom-prod", type = "prometheus" },
                                            targets = { { refId = "A", expr = "rate(http_requests_total[5m])" } },
                                        },
                                    },
                                },
                            }),
                            headers = {},
                        }, nil
                    end
                    if url:find("/api/dashboards/uid/dash-hr", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                meta = { folderUid = "hr-folder", folderTitle = "HR" },
                                dashboard = { id = 101, uid = "dash-hr", title = "HR Metrics" },
                            }),
                            headers = {},
                        }, nil
                    end
                    if url:find("/api/ds/query", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                results = {
                                    A = {
                                        status = 200,
                                        frames = {
                                            {
                                                name = "http_requests_total",
                                                schema = {
                                                    fields = {
                                                        { name = "Time", type = "time" },
                                                        { name = "Value", type = "number", labels = { job = "api", status = "200" } },
                                                    },
                                                },
                                                data = {
                                                    values = {
                                                        { 1735689600000, 1735689660000 },
                                                        { 12.5, 14.2 },
                                                    },
                                                },
                                            },
                                        },
                                    },
                                },
                            }),
                            headers = {},
                        }, nil
                    end
                    if url:find("/api/alertmanager/grafana/api/v2/alerts", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                {
                                    fingerprint = "fp-001",
                                    status = { state = "active", silencedBy = {}, inhibitedBy = {} },
                                    startsAt = "2026-12-29T18:00:00Z",
                                    updatedAt = "2026-12-29T18:05:00Z",
                                    labels = { alertname = "HighErrorRate", severity = "critical" },
                                    annotations = { summary = "5xx elevated" },
                                    receivers = { { name = "pager" } },
                                },
                            }),
                            headers = {},
                        }, nil
                    end
                    if url:find("/api/prometheus/grafana/api/v1/rules", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                status = "success",
                                data = {
                                    groups = {
                                        {
                                            name = "api-slo",
                                            file = "SRE",
                                            folderUid = "sre-folder",
                                            interval = 60,
                                            rules = {
                                                {
                                                    name = "HighErrorRate",
                                                    state = "firing",
                                                    health = "ok",
                                                    query = "rate(http_5xx[5m]) > 0.05",
                                                    alerts = { { state = "firing" } },
                                                },
                                            },
                                        },
                                        {
                                            name = "hr-payroll",
                                            file = "HR",
                                            folderUid = "hr-folder",
                                            interval = 60,
                                            rules = {
                                                {
                                                    name = "RestrictedHRRule",
                                                    state = "firing",
                                                    health = "ok",
                                                    query = "payroll_jobs_failed > 0",
                                                    alerts = { { state = "firing" } },
                                                },
                                            },
                                        },
                                        {
                                            name = "colliding-title-no-uid",
                                            file = "SRE",
                                            interval = 60,
                                            rules = {
                                                {
                                                    name = "CollidingTitleNoFolderUidRule",
                                                    state = "firing",
                                                    health = "ok",
                                                    query = "secret_metric > 1",
                                                    alerts = {},
                                                },
                                            },
                                        },
                                    },
                                },
                            }),
                            headers = {},
                        }, nil
                    end
                    if url:find("/api/annotations", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                { id = 55, dashboardUID = "dash-api", time = 1735689600000, text = "Deployed v2.4", tags = { "deploy" }, type = "annotation" },
                            }),
                            headers = {},
                        }, nil
                    end
                    if url:find("/api/alertmanager/grafana/api/v2/silences", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                {
                                    id = "sil-001",
                                    status = { state = "active" },
                                    startsAt = "2026-12-29T18:00:00Z",
                                    endsAt = "2026-12-29T20:00:00Z",
                                    createdBy = "sre-oncall",
                                    comment = "Planned maintenance",
                                    matchers = { { name = "alertname", value = "HighErrorRate", isRegex = false, isEqual = true } },
                                },
                            }),
                            headers = {},
                        }, nil
                    end
                    return { status_code = 404, url = url, body = '{"message":"not found"}', headers = {} }, nil
                end,
            }

            local ok, run_err = pcall(function()
                -- test_connection
                local tc, tc_err = service.test_connection(cid)
                test.is_nil(tc_err)
                test.is_true(tc.success)
                test.eq(tc.org.name, "SRE Org")

                -- discover_resources respects allowed_datasource_uids & allowed_folder_uids
                local dr, dr_err = service.discover_resources(cid)
                test.is_nil(dr_err)
                test.is_true(dr.success)
                test.eq(#dr.resources, 4) -- 2 allowed datasources + 1 allowed folder + 1 allowed dashboard
                for _, item in ipairs(dr.resources) do
                    test.is_true(item.selectable)
                    test.is_true(item.id ~= "prom-secret")
                    test.is_true(item.id ~= "hr-folder")
                    test.is_true(item.id ~= "dash-hr")
                end

                -- list_datasources filters by allowlist and type
                local ds_res, ds_err = service.list_datasources(cid, { type = "prometheus" })
                test.is_nil(ds_err)
                test.eq(#ds_res.datasources, 1)
                test.eq(ds_res.datasources[1].uid, "prom-prod")

                -- list_dashboards filters out hr-folder & rejects explicit disallowed folder_uid
                local db_res, db_err = service.list_dashboards(cid, { query = "API" })
                test.is_nil(db_err)
                test.eq(#db_res.dashboards, 1)
                test.eq(db_res.dashboards[1].uid, "dash-api")

                local _, bad_folder_err = service.list_dashboards(cid, { folder_uid = "hr-folder" })
                test.not_nil(bad_folder_err)
                test.is_true(errors.is(bad_folder_err, errors.PERMISSION_DENIED))

                -- get_dashboard allows sre-folder and denies hr-folder
                local gd_res, gd_err = service.get_dashboard(cid, { uid = "dash-api" })
                test.is_nil(gd_err)
                test.eq(gd_res.dashboard.title, "API Overview")
                test.eq(#gd_res.dashboard.panels, 1)

                local _, gd_deny = service.get_dashboard(cid, { uid = "dash-hr" })
                test.not_nil(gd_deny)
                test.is_true(errors.is(gd_deny, errors.PERMISSION_DENIED))

                -- query_prometheus: valid range query
                local qp_res, qp_err = service.query_prometheus(cid, {
                    datasource_uid = "prom-prod",
                    expr = "rate(http_requests_total[5m])",
                    query_type = "range",
                    start_time = 1735689600,
                    end_time = 1735691400,
                    step_seconds = 60,
                })
                test.is_nil(qp_err)
                test.is_true(qp_res.success)
                test.eq(qp_res.series_count, 1)
                test.eq(qp_res.series[1].sample_count, 2)
                test.eq(qp_res.series[1].labels.job, "api")

                -- query_prometheus: rejects disallowed datasource_uid BEFORE HTTP
                local _, ds_deny = service.query_prometheus(cid, {
                    datasource_uid = "prom-secret",
                    expr = "up",
                })
                test.not_nil(ds_deny)
                test.is_true(errors.is(ds_deny, errors.PERMISSION_DENIED))

                -- query_prometheus: rejects non-Prometheus datasource type (e.g. loki)
                local _, non_prom_err = service.query_prometheus(cid, {
                    datasource_uid = "loki-prod",
                    expr = '{job="api"}',
                })
                test.not_nil(non_prom_err)
                test.is_true(errors.is(non_prom_err, errors.INVALID))

                -- query_prometheus: rejects range > max_query_range_seconds (3600s)
                local _, range_err = service.query_prometheus(cid, {
                    datasource_uid = "prom-prod",
                    expr = "up",
                    query_type = "range",
                    start_time = 1735689600,
                    end_time = 1735696800, -- 7200s > 3600s
                })
                test.not_nil(range_err)
                test.is_true(errors.is(range_err, errors.INVALID))

                -- parse_timestamp_ms rejects overflowing huge digit strings (math.huge)
                local _, huge_ts_err = service.query_prometheus(cid, {
                    datasource_uid = "prom-prod",
                    expr = "up",
                    start_time = string.rep("9", 400),
                })
                test.not_nil(huge_ts_err)
                test.is_true(errors.is(huge_ts_err, errors.INVALID))

                -- list_alerts, list_alert_rules, list_annotations, list_silences
                local al_res, al_err = service.list_alerts(cid, { active = true })
                test.is_nil(al_err)
                test.eq(#al_res.alerts, 1)
                test.eq(al_res.alerts[1].fingerprint, "fp-001")

                -- list_alert_rules enforces allowed_folder_uids: excludes hr-folder and unknown groups
                local rl_res, rl_err = service.list_alert_rules(cid, { state = "firing" })
                test.is_nil(rl_err)
                test.eq(#rl_res.rules, 1)
                test.eq(rl_res.rules[1].name, "HighErrorRate")
                test.eq(rl_res.rules[1].folder_uid, "sre-folder")

                -- list_annotations enforces allowed_folder_uids:
                --   * unscoped call fails closed with PERMISSION_DENIED
                --   * disallowed dashboard_uid fails closed with PERMISSION_DENIED
                --   * allowed dashboard_uid succeeds
                local _, unscoped_ann_err = service.list_annotations(cid, { tags = { "deploy" } })
                test.not_nil(unscoped_ann_err)
                test.is_true(errors.is(unscoped_ann_err, errors.PERMISSION_DENIED))

                local _, bad_ann_err = service.list_annotations(cid, { dashboard_uid = "dash-hr" })
                test.not_nil(bad_ann_err)
                test.is_true(errors.is(bad_ann_err, errors.PERMISSION_DENIED))

                local an_res, an_err = service.list_annotations(cid, { dashboard_uid = "dash-api", tags = { "deploy" } })
                test.is_nil(an_err)
                test.eq(#an_res.annotations, 1)
                test.eq(an_res.annotations[1].id, "55")

                local sl_res, sl_err = service.list_silences(cid, { state = "active" })
                test.is_nil(sl_err)
                test.eq(#sl_res.silences, 1)
                test.eq(sl_res.silences[1].id, "sil-001")

                -- discover_resources & list_datasources short-circuit empty allowlist intersections (0 HTTP calls)
                local settings_def = assert(contract.get("kickside.settings:settings"))
                local settings_inst = assert(settings_def:with_actor(security.actor()):with_scope(security.scope()):open())
                test.is_true(settings_inst:set({ namespace = "kickside.grafana.settings", key = "allowed_datasource_uids", value = "ds-other" }).success)
                test.is_true(settings_inst:set({ namespace = "kickside.grafana.settings", key = "allowed_folder_uids", value = "folder-other" }).success)
                local req_before = #requests
                local empty_dr, empty_dr_err = service.discover_resources(cid)
                local empty_ds, empty_ds_err = service.list_datasources(cid)
                settings_inst:unset({ namespace = "kickside.grafana.settings", key = "allowed_datasource_uids" })
                settings_inst:unset({ namespace = "kickside.grafana.settings", key = "allowed_folder_uids" })
                test.is_nil(empty_dr_err)
                test.is_true(empty_dr.success)
                test.eq(#empty_dr.resources, 0)
                test.is_nil(empty_ds_err)
                test.is_true(empty_ds.success)
                test.eq(#empty_ds.datasources, 0)
                test.eq(#requests, req_before, "discover_resources and list_datasources must short-circuit empty allowlist intersections with 0 HTTP calls")
            end)
            api._http = orig_http
            unset_workspace_setting("access_mode")
            test.is_true(ok, tostring(run_err))
        end)

        test.it("enforces confirm=true, read_only, allowed_folder_uids, and max_silence_duration_seconds on write operations", function()
            set_workspace_access_mode("read_write")
            local cid = register_conn({
                access_mode = "read_write",
                allowed_folder_uids = "sre-folder",
                max_silence_duration_seconds = "3600",
            })

            local orig_http = api._http
            api._http = {
                request = function(method: string, url: string, _opts: any): (any?, error?)
                    if method == "GET" and url:find("/api/dashboards/uid/dash-api", 1, true) then
                        return { status_code = 200, url = url, body = '{"meta":{"folderUid":"sre-folder"},"dashboard":{"uid":"dash-api"}}', headers = {} }, nil
                    end
                    if method == "GET" and url:find("/api/dashboards/uid/dash-hr", 1, true) then
                        return { status_code = 200, url = url, body = '{"meta":{"folderUid":"hr-folder"},"dashboard":{"uid":"dash-hr"}}', headers = {} }, nil
                    end
                    if method == "POST" and url:find("/api/annotations", 1, true) then
                        return { status_code = 200, url = url, body = '{"id":201,"message":"Annotation added"}', headers = {} }, nil
                    end
                    if method == "POST" and url:find("/api/alertmanager/grafana/api/v2/silences", 1, true) then
                        return { status_code = 200, url = url, body = '{"silenceID":"sil-new-99"}', headers = {} }, nil
                    end
                    if method == "DELETE" and url:find("/api/alertmanager/grafana/api/v2/silence/sil-new-99", 1, true) then
                        return { status_code = 204, url = url, body = "", headers = {} }, nil
                    end
                    return { status_code = 404, url = url, body = '{"message":"not found"}', headers = {} }, nil
                end,
            }

            local ok, run_err = pcall(function()
                -- Missing confirm=true fails closed
                local _, c1 = service.create_annotation(cid, { text = "deploy" })
                test.not_nil(c1)
                test.is_true(errors.is(c1, errors.INVALID))

                -- Disallowed dashboard folder refused before POST
                local _, f_deny = service.create_annotation(cid, { text = "deploy", dashboard_uid = "dash-hr", confirm = true })
                test.not_nil(f_deny)
                test.is_true(errors.is(f_deny, errors.PERMISSION_DENIED))

                -- Allowed dashboard annotation succeeds
                local a_res, a_err = service.create_annotation(cid, {
                    text = "Deployed release v3.1",
                    dashboard_uid = "dash-api",
                    tags = { "deploy" },
                    confirm = true,
                })
                test.is_nil(a_err)
                test.is_true(a_res.success)
                test.eq(a_res.id, "201")

                -- Silence exceeding max_silence_duration_seconds (3600s) fails closed
                local _, s_cap = service.create_silence(cid, {
                    matchers = { { name = "alertname", value = "HighCPU" } },
                    comment = "Too long",
                    duration_seconds = 7200,
                    confirm = true,
                })
                test.not_nil(s_cap)
                test.is_true(errors.is(s_cap, errors.INVALID))

                -- Bounded silence succeeds
                local s_res, s_err = service.create_silence(cid, {
                    matchers = { { name = "alertname", value = "HighCPU" } },
                    comment = "Maintenance",
                    duration_seconds = 1800,
                    confirm = true,
                })
                test.is_nil(s_err)
                test.is_true(s_res.success)
                test.eq(s_res.silence_id, "sil-new-99")
                test.eq(s_res.duration_seconds, 1800)

                -- Expire silence succeeds on 204 empty body
                local e_res, e_err = service.expire_silence(cid, { silence_id = "sil-new-99", confirm = true })
                test.is_nil(e_err)
                test.is_true(e_res.success)
                test.is_true(e_res.expired)
            end)
            api._http = orig_http
            unset_workspace_setting("access_mode")
            test.is_true(ok, tostring(run_err))
        end)

        test.it("verifies Grafana Alerting webhooks via constant-time HMAC-SHA256 (with optional timestamp) and Bearer token", function()
            local cid = register_conn({ webhook_secret = FAKE_WH_SECRET })
            local body = '{"status":"firing","receiver":"kickside","alerts":[{"status":"firing","fingerprint":"fp1"}]}'

            -- 1. Bare hex HMAC-SHA256
            local sig = assert(hash.hmac_sha256(body, FAKE_WH_SECRET))
            local r1, e1 = webhook_auth.verify_for_connection(cid, {
                payload = body,
                headers = { ["X-Grafana-Alerting-Signature"] = sig },
            })
            test.is_nil(e1)
            test.is_true(r1.valid)
            test.eq(r1.method, "hmac_sha256")

            -- 2. sha256= prefixed HMAC with fresh timestamp anti-replay
            local now_ts = tostring(time.now():unix())
            local ts_sig = "sha256=" .. assert(hash.hmac_sha256(now_ts .. ":" .. body, FAKE_WH_SECRET))
            local r2, e2 = webhook_auth.verify_for_connection(cid, {
                payload = body,
                headers = {
                    ["X-Grafana-Signature"] = ts_sig,
                    ["X-Grafana-Timestamp"] = now_ts,
                },
            })
            test.is_nil(e2)
            test.is_true(r2.valid)

            -- 2b. X-Grafana-Alerting-Signature-Timestamp header alias
            local r2b, e2b = webhook_auth.verify_for_connection(cid, {
                payload = body,
                headers = {
                    ["X-Grafana-Alerting-Signature"] = ts_sig,
                    ["X-Grafana-Alerting-Signature-Timestamp"] = now_ts,
                },
            })
            test.is_nil(e2b)
            test.is_true(r2b.valid)
            test.eq(r2b.method, "hmac_sha256")

            -- 3. Expired timestamp rejected
            local old_ts = tostring(time.now():unix() - 3600)
            local old_sig = assert(hash.hmac_sha256(old_ts .. ":" .. body, FAKE_WH_SECRET))
            local r3, e3 = webhook_auth.verify_for_connection(cid, {
                payload = body,
                signature = old_sig,
                timestamp = old_ts,
                max_age_seconds = 300,
            })
            test.is_nil(e3)
            test.is_false(r3.valid)
            test.eq(r3.reason, "timestamp_expired")

            -- 4. Wrong HMAC signature rejected
            local r4, e4 = webhook_auth.verify_for_connection(cid, {
                payload = body,
                signature = string.rep("a", 64),
            })
            test.is_nil(e4)
            test.is_false(r4.valid)
            test.eq(r4.reason, "signature_mismatch")

            -- 5. Constant-time Bearer token verification
            local r5, e5 = webhook_auth.verify_for_connection(cid, {
                headers = { Authorization = "Bearer " .. FAKE_WH_SECRET },
            })
            test.is_nil(e5)
            test.is_true(r5.valid)
            test.eq(r5.method, "bearer")

            local r6, e6 = webhook_auth.verify_for_connection(cid, {
                authorization = "Bearer wrong_secret",
            })
            test.is_nil(e6)
            test.is_false(r6.valid)
            test.eq(r6.reason, "token_mismatch")

            -- 6. load_webhook_config checks component access BEFORE reading workspace settings
            local orig_contract = config._contract
            config._contract = {
                get = function()
                    return nil, errors.new({ kind = errors.UNAVAILABLE, message = "settings backend down", retryable = true })
                end,
            }
            local _, unauth_err = webhook_auth.verify_for_connection(uuid.v4(), {
                authorization = "Bearer " .. FAKE_WH_SECRET,
            })
            config._contract = orig_contract
            test.not_nil(unauth_err)
            test.is_true(errors.is(unauth_err, errors.NOT_FOUND), "unknown connection must fail with NOT_FOUND before touching settings")
        end)
    end)
end

return { run = test.run_cases(define_tests) }
