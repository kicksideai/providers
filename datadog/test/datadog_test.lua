-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Unit & integration tests for kickside.datadog.client:api and :service covering
-- exact 64-bit integer serialization, api.empty_array(), Retry-After + X-RateLimit-Reset
-- + capacity_http, redirect & cross-origin reply.url rejection, malformed 2xx fail-closed,
-- two-step test_connection, lossless multi-type discover_resources with in-page skip,
-- all 9 reads, all 5 writes, read_only refusal, and allowed_tags enforcement.

local test = require("test")
local json = require("json")
local time = require("time")
local api = require("api")
local service = require("service")
local capacity_http = require("capacity_http")

local function with_mocks(http_fn: any, rctx_fn: any, fn: any)
    local orig_http = api._http
    local orig_cap = api._capacity
    local orig_cmp = service._component
    local recorded_rates: { any } = {}

    api._http = { request = http_fn }
    api._capacity = capacity_http.new({
        owner = {
            invoke = function(_cid: any, op: any) return op() end,
            record = function(cid: any, err: any)
                recorded_rates[#recorded_rates + 1] = { cid = cid, err = err }
                return true, nil
            end,
        },
    })
    if rctx_fn then
        service._component = {
            ACCESS = { READ = "read", WRITE = "write" },
            get_runtime_context = rctx_fn,
        }
    end
    local ok, err = pcall(fn, recorded_rates)
    api._http = orig_http
    api._capacity = orig_cap
    service._component = orig_cmp
    if not ok then error(err) end
end

local function make_rctx(overrides: { [string]: any }?): any
    local base: { [string]: any } = {
        site = "datadoghq.com",
        api_key = "test-dd-api-key",
        app_key = "test-dd-app-key",
        access_mode = "read_write",
        timeout_seconds = "15",
    }
    if type(overrides) == "table" then
        for k, v in pairs(overrides :: { [string]: any }) do
            base[k] = v
        end
    end
    return function(_id: string, _access: string)
        return base, nil
    end
end

local function define_tests()
    test.describe("datadog api transport & service", function()
        test.it("encodes exact 64-bit integer literals and empty arrays without float64 loss", function()
            local enc, err = api.encode_json_body({
                monitor_id = api.int64("9007199254740993"),
                tags = api.empty_array(),
                name = "cpu-high",
            })
            test.is_nil(err)
            test.eq(enc, '{"monitor_id":9007199254740993,"name":"cpu-high","tags":[]}')
        end)

        test.it("parses numeric and RFC 1123 Retry-After plus Datadog X-RateLimit-Reset and records via capacity_http", function()
            test.eq(api.parse_retry_after_ms({ ["Retry-After"] = "7" }), 7000)
            -- Real RFC 1123 HTTP-date ~15 seconds in the future
            local future_http_date = time.unix(math.floor(time.now():unix()) + 15, 0):utc():format(time.RFC1123)
            local rfc_ms = api.parse_retry_after_ms({ ["Retry-After"] = future_http_date })
            test.not_nil(rfc_ms)
            test.is_true((rfc_ms :: number) >= 10000 and (rfc_ms :: number) <= 16000, "unexpected RFC 1123 delay: " .. tostring(rfc_ms))
            test.eq(api.parse_retry_after_ms({ ["X-RateLimit-Reset"] = "12" }), 12000)
            test.eq(api.parse_retry_after_ms({ ["x-ratelimit-reset"] = "99999999" }), api.MAX_RETRY_AFTER_MS)
            test.eq(api.parse_retry_after_ms({ ["Retry-After"] = "not-a-date" }), api.DEFAULT_RATE_LIMIT_MS)

            with_mocks(function(_m: string, url: string)
                return {
                    status_code = 429,
                    url = url,
                    headers = { ["X-RateLimit-Reset"] = "9" },
                    body = '{"errors":["Rate limit exceeded"]}',
                }, nil
            end, make_rctx(), function(recorded_rates: { any })
                local res, err = service.list_monitors("conn-dd-rl", {})
                test.is_nil(err)
                test.is_false(res.success)
                test.eq(res.status_code, 429)
                test.eq(res.error_kind, "rate_limited")
                test.eq(res.retry_after_ms, 9000)
                test.eq(#recorded_rates, 1)
                test.eq(recorded_rates[1].cid, "conn-dd-rl")
            end)
        end)

        test.it("rejects 3xx redirects, missing reply.url, cross-origin reply.url, malformed 2xx, and redacts 5xx + secrets", function()
            local conn = {
                component_id = "conn-sec",
                site = "datadoghq.com",
                api_key = "test-dd-api-key",
                app_key = "test-dd-app-key",
                timeout_seconds = 15,
            }

            -- 302 redirect rejected
            with_mocks(function(_m: string, url: string)
                return { status_code = 302, url = url, body = "" }, nil
            end, nil, function()
                local res, err = api.validate_api_key(conn)
                test.is_nil(res)
                test.not_nil(err)
                test.is_true(errors.is(err, errors.PERMISSION_DENIED))
            end)

            -- Missing reply.url rejected
            with_mocks(function()
                return { status_code = 200, url = "", body = '{"valid":true}' }, nil
            end, nil, function()
                local res, err = api.validate_api_key(conn)
                test.is_nil(res)
                test.not_nil(err)
                test.is_true(errors.is(err, errors.PERMISSION_DENIED))
            end)

            -- Cross-origin reply.url rejected
            with_mocks(function()
                return { status_code = 200, url = "https://evil.datadoghq.com/api/v1/validate", body = '{"valid":true}' }, nil
            end, nil, function()
                local res, err = api.validate_api_key(conn)
                test.is_nil(res)
                test.not_nil(err)
                test.is_true(errors.is(err, errors.PERMISSION_DENIED))
            end)

            -- Empty or wrong-shape 2xx JSON fails closed
            for _, bad_body in ipairs({ "", "not json", "[]", "123" }) do
                with_mocks(function(_m: string, url: string)
                    return { status_code = 200, url = url, body = bad_body }, nil
                end, nil, function()
                    local res, err = api.validate_api_key(conn)
                    test.is_nil(err)
                    test.is_false(res.success)
                    test.eq(res.error_kind, "invalid_response")
                end)
            end

            -- 5xx body completely redacted
            with_mocks(function(_m: string, url: string)
                return { status_code = 502, url = url, body = "<html>stack trace DD-API-KEY: test-dd-api-key</html>" }, nil
            end, nil, function()
                local res, err = api.validate_api_key(conn)
                test.is_nil(err)
                test.is_false(res.success)
                test.eq(res.details, "[REDACTED 5xx response body]")
                test.is_nil(tostring(res.error):find("stack trace", 1, true))
                test.is_nil(tostring(res.error):find("test-dd-api-key", 1, true))
            end)

            -- 4xx error redacts secrets
            with_mocks(function(_m: string, url: string)
                return {
                    status_code = 403,
                    url = url,
                    body = '{"errors":["Invalid DD-API-KEY: test-dd-api-key and DD-APPLICATION-KEY: test-dd-app-key"]}',
                }, nil
            end, nil, function()
                local res, err = api.validate_api_key(conn)
                test.is_nil(err)
                test.is_false(res.success)
                test.is_nil(tostring(res.error):find("test-dd-api-key", 1, true))
                test.is_nil(tostring(res.error):find("test-dd-app-key", 1, true))
            end)
        end)

        test.it("never retries a write the server may have applied", function()
            local args = { title = "Deploy", text = "done", confirm = true }
            local writer = make_rctx({ access_mode = "read_write" })
            local function answer(status: integer, body: string)
                return function(_m: string, url: string)
                    return { status_code = status, url = url, body = body }, nil
                end
            end
            with_mocks(answer(502, ""), writer, function()
                test.is_false(assert(service.create_event("conn-1", args)).retryable)
                test.is_true(assert(service.list_monitors("conn-1", {})).retryable)
            end)
            for _, body in ipairs({ "", "<html></html>", "[]", "{}" }) do
                with_mocks(answer(202, body), writer, function()
                    local res = assert(service.create_event("conn-1", args))
                    test.is_false(res.success, body)
                    test.is_false(res.retryable, body)
                end)
            end
            with_mocks(function()
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "connection reset" })
            end, writer, function()
                local _, w_err = service.create_event("conn-1", args)
                test.is_false(w_err:retryable())
                local _, r_err = service.list_monitors("conn-1", {})
                test.is_true(r_err:retryable())
            end)
        end)

        test.it("runs two-step test_connection (validate + monitor), failing closed on 401/generic-403 and warning only on missing scope", function()
            -- Happy path
            with_mocks(function(_m: string, url: string, opts: any)
                test.eq(opts.headers["DD-API-KEY"], "test-dd-api-key")
                test.eq(opts.headers["DD-APPLICATION-KEY"], "test-dd-app-key")
                if url:find("/api/v1/validate", 1, true) then
                    return { status_code = 200, url = url, body = '{"valid":true}' }, nil
                end
                return { status_code = 200, url = url, body = '[{"id":101,"name":"CPU"}]' }, nil
            end, make_rctx({ site = "datadoghq.eu" }), function()
                local res, err = service.test_connection("conn-eu")
                test.is_nil(err)
                test.is_true(res.success)
                test.eq(res.details.site, "datadoghq.eu")
                test.eq(res.details.api_origin, "https://api.datadoghq.eu")
                test.is_true(res.details.valid)
                test.is_nil(res.warnings)
            end)

            -- Generic 403 invalid application key MUST fail closed
            with_mocks(function(_m: string, url: string)
                if url:find("/api/v1/validate", 1, true) then
                    return { status_code = 200, url = url, body = '{"valid":true}' }, nil
                end
                return { status_code = 403, url = url, body = '{"errors":["Invalid application key"]}' }, nil
            end, make_rctx(), function()
                local res, err = service.test_connection("conn-bad-app")
                test.is_nil(err)
                test.is_false(res.success)
            end)

            -- Specific missing scope 403 succeeds with typed warning
            with_mocks(function(_m: string, url: string)
                if url:find("/api/v1/validate", 1, true) then
                    return { status_code = 200, url = url, body = '{"valid":true}' }, nil
                end
                return { status_code = 403, url = url, body = '{"errors":["Application key missing monitors_read scope"]}' }, nil
            end, make_rctx(), function()
                local res, err = service.test_connection("conn-scoped-app")
                test.is_nil(err)
                test.is_true(res.success)
                test.eq(#res.warnings, 1)
                test.eq(res.warnings[1].reason, "missing_scope")
            end)
        end)

        test.it("discovers monitors, dashboards, and SLOs losslessly with single load_connection and in-page skip offset", function()
            local rctx_calls = 0
            local counting_rctx = function(_id: string, _access: string)
                rctx_calls = rctx_calls + 1
                return {
                    site = "datadoghq.com",
                    api_key = "test-dd-api-key",
                    app_key = "test-dd-app-key",
                    access_mode = "read_only",
                    allowed_tags = "env:prod",
                    timeout_seconds = "15",
                }, nil
            end

            local mock_http = function(_m: string, url: string)
                if url:find("/api/v1/monitor", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = '[{"id":101,"name":"Prod CPU","tags":["env:prod"]},{"id":102,"name":"Staging CPU","tags":["env:staging"]},{"id":103,"name":"Prod Disk","tags":["env:prod"]},{"id":104,"name":"Prod Mem","tags":["env:prod"]}]',
                    }, nil
                elseif url:find("/api/v1/dashboard", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"dashboards":[{"id":"dash-1","title":"Prod Overview","layout_type":"ordered"}]}',
                    }, nil
                elseif url:find("/api/v1/slo", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"data":[{"id":"slo-1","name":"Checkout 99.9%","tags":["env:prod"]},{"id":"slo-2","name":"Dev SLO","tags":["env:dev"]}]}',
                    }, nil
                end
                return { status_code = 404, url = url, body = '{}' }, nil
            end

            with_mocks(mock_http, counting_rctx, function()
                -- Collect all pages with limit=2 (exercises in-page skip offset on monitors!)
                local all: { any } = {}
                local cursor: string? = nil
                local pages = 0
                repeat
                    pages = pages + 1
                    local res, err = service.discover_resources("conn-disc", { limit = 2, cursor = cursor })
                    test.is_nil(err)
                    test.is_true(res.success)
                    for k, _ in pairs(res) do
                        test.is_true(k == "success" or k == "resources" or k == "next_cursor" or k == "error", "unexpected key " .. k)
                    end
                    for _, item in ipairs(res.resources) do
                        all[#all + 1] = item
                    end
                    cursor = res.next_cursor
                until not cursor or pages > 10

                -- Each call loads connection exactly once
                test.eq(rctx_calls, pages)
                -- Expect 3 prod monitors + 1 dashboard + 1 prod SLO = 5 resources, zero duplicates, zero drops!
                test.eq(#all, 5)
                test.eq(all[1].type, "datadog_monitor")
                test.eq(all[1].id, "101")
                test.eq(all[2].id, "103")
                test.eq(all[3].id, "104")
                test.eq(all[4].type, "datadog_dashboard")
                test.eq(all[4].id, "dash-1")
                test.eq(all[5].type, "datadog_slo")
                test.eq(all[5].id, "slo-1")
            end)

            -- Non-403 error fails closed
            with_mocks(function(_m: string, url: string)
                return { status_code = 500, url = url, body = "internal error" }, nil
            end, make_rctx(), function()
                local res, err = service.discover_resources("conn-fail", {})
                test.is_nil(err)
                test.is_false(res.success)
            end)
        end)

        test.it("executes all 9 read operations and enforces allowed_tags across monitors, metrics, logs, events, downtimes, and SLOs", function()
            local seen_urls: { string } = {}
            local seen_bodies: { string } = {}

            local mock_http = function(method: string, url: string, opts: any)
                seen_urls[#seen_urls + 1] = method .. " " .. url
                if opts and opts.body then seen_bodies[#seen_bodies + 1] = opts.body end

                if url:find("/api/v1/monitor/9007199254740993", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"id":9007199254740993,"name":"Payments Latency","type":"metric alert","overall_state":"Alert","tags":["env:prod","team:payments"],"query":"avg(last_5m):avg:latency{env:prod} > 2"}',
                    }, nil
                elseif url:find("/api/v1/monitor/888", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"id":888,"name":"Dev Monitor","type":"metric alert","overall_state":"OK","tags":["env:dev"]}',
                    }, nil
                elseif url:find("/api/v1/monitor", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = '[{"id":9007199254740993,"name":"Payments Latency","tags":["env:prod"]},{"id":888,"name":"Dev Monitor","tags":["env:dev"]}]',
                    }, nil
                elseif url:find("/api/v1/query", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"status":"ok","series":['
                            .. '{"metric":"system.cpu.user","scope":"env:prod","tag_set":["env:prod"],"pointlist":[[1700000000000,42.5]]},'
                            .. '{"metric":"system.cpu.user","scope":"env:dev","tag_set":["env:dev"],"pointlist":[[1700000000000,99.0]]},'
                            .. '{"metric":"system.cpu.user","scope":"env:prod OR env:dev","tag_set":["env:prod"],"pointlist":[[1700000000000,55.0]]},'
                            .. '{"metric":"system.cpu.user","scope":"*","tag_set":["env:prod"],"pointlist":[[1700000000000,66.0]]}'
                            .. ']}',
                    }, nil
                elseif url:find("/api/v2/logs/events/search", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"data":[{"id":"log-1","attributes":{"timestamp":"2026-01-01T00:00:00Z","status":"error","service":"checkout","message":"timeout","tags":["env:prod"]}},{"id":"log-2","attributes":{"timestamp":"2026-01-01T00:00:01Z","status":"error","service":"internal","message":"leaked","tags":["env:dev"]}}],"meta":{"page":{"after":"cur-2"}}}',
                    }, nil
                elseif url:find("/api/v1/events", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"events":[{"id":777001,"title":"Deploy v2","text":"ok","date_happened":1700000100,"tags":["env:prod"]},{"id":777002,"title":"Dev Deploy","text":"ok","date_happened":1700000105,"tags":["env:dev"]}]}',
                    }, nil
                elseif url:find("/api/v2/downtime", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"data":[{"id":"dt-1","attributes":{"scope":"env:prod","status":"active"}},{"id":"dt-2","attributes":{"scope":"env:dev","status":"active"}}]}',
                    }, nil
                elseif url:find("/api/v1/slo/slo-1/history", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"data":{"from_ts":1700000000,"to_ts":1700086400,"overall":{"sli_value":99.95,"uptime":99.95}}}',
                    }, nil
                elseif url:find("/api/v1/slo", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"data":[{"id":"slo-1","name":"Prod SLO","tags":["env:prod"]},{"id":"slo-2","name":"Dev SLO","tags":["env:dev"]}]}',
                    }, nil
                elseif url:find("/api/v1/dashboard", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"dashboards":[{"id":"d-1","title":"Main Dashboard","layout_type":"ordered"}]}',
                    }, nil
                elseif url:find("/api/v2/incidents", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"data":[{"id":"inc-1","attributes":{"public_id":42,"title":"Checkout Outage","severity":"SEV-1","state":"active"}}]}',
                    }, nil
                end
                return { status_code = 404, url = url, body = '{}' }, nil
            end

            with_mocks(mock_http, make_rctx({ allowed_tags = "env:prod,team:payments" }), function()
                -- 1. list_monitors filters disallowed tags & preserves 64-bit ID
                local lm, lm_err = service.list_monitors("conn-1", {})
                test.is_nil(lm_err)
                test.is_true(lm.success)
                test.eq(#lm.monitors, 1)
                test.eq(lm.monitors[1].id, "9007199254740993")

                -- 2. get_monitor allowed vs denied
                local gm, gm_err = service.get_monitor("conn-1", { monitor_id = "9007199254740993" })
                test.is_nil(gm_err)
                test.eq(gm.monitor.id, "9007199254740993")
                local _, gm_deny = service.get_monitor("conn-1", { monitor_id = "888" })
                test.is_true(errors.is(gm_deny, errors.PERMISSION_DENIED))

                -- 3. query_metrics allowed (including `by {host}`, `top(...)`, `.as_count()`, plus strict scope+tag_set post-filtering) vs unscoped/punctuation-injected denied
                for _, ok_query in ipairs({
                    "avg:system.cpu.user{env:prod}",
                    "avg:system.cpu.user{env:prod} by {host}",
                    "top(avg:system.cpu.user{env:prod} by {host}, 5, 'mean', 'desc')",
                    "sum:http.errors{env:prod}.as_count() / sum:http.requests{env:prod}.as_count()",
                }) do
                    local qm_ok, qm_ok_err = service.query_metrics("conn-1", { query = ok_query, from = 1700000000, to = 1700003600 })
                    test.is_nil(qm_ok_err, "query_metrics should allow " .. ok_query)
                    -- Only the clean env:prod series survives (env:dev, "env:prod OR env:dev", and "*" are all filtered out!)
                    test.eq(#qm_ok.series, 1)
                    test.eq(qm_ok.series[1].scope, "env:prod")
                end
                for _, bad_query in ipairs({
                    "avg:system.cpu.user{*}",
                    "avg:system.cpu.user{env:staging} by {host}",
                    "avg:system.cpu.user{*} by {env:prod}",
                    "avg:system.cpu.user{env:prod} by {host} {env:dev}",
                    "avg:system.cpu.user{env:prod} - avg:system.cpu.user",
                    "sum:http.requests{env:prod} / sum:http.requests",
                    "avg:system.cpu.user{env:prod},avg:system.cpu.user",
                    "top(avg:system.cpu.user, 5, 'mean', 'desc') + 0 * avg:system.cpu.user{env:prod}",
                    "system.cpu.user + avg:system.cpu.user{env:prod}",
                }) do
                    local _, qm_deny = service.query_metrics("conn-1", { query = bad_query, from = 1700000000, to = 1700003600 })
                    test.is_true(errors.is(qm_deny, errors.PERMISSION_DENIED), "query_metrics must reject " .. bad_query)
                end
                for _, bad_scope in ipairs({
                    "env:prod || env:staging",
                    "env:prod | env:staging",
                    "env:prod && env:staging",
                    "env:prod & env:staging",
                    "env:prod ; env:staging",
                }) do
                    local _, qm_bad = service.query_metrics("conn-1", {
                        query = "avg:system.cpu.user{" .. bad_scope .. "}",
                        from = 1700000000,
                        to = 1700003600,
                    })
                    test.is_true(errors.is(qm_bad, errors.PERMISSION_DENIED), "query_metrics must reject " .. bad_scope)
                end

                -- 4. search_logs auto-scopes query, post-filters disallowed-tag rows while preserving next_cursor, and blocks paren/OR injection
                local sl, sl_err = service.search_logs("conn-1", { query = "status:error", limit = 10 })
                test.is_nil(sl_err)
                test.eq(#sl.logs, 1)
                test.eq(sl.logs[1].id, "log-1")
                test.eq(sl.next_cursor, "cur-2")
                test.is_true(sl.query:find("env:prod", 1, true) ~= nil)
                test.is_true(sl.query:find("team:payments", 1, true) ~= nil)
                local sl_inj, sl_inj_err = service.search_logs("conn-1", { query = "status:error) OR * OR (service:any", limit = 10 })
                test.is_nil(sl_inj)
                test.not_nil(sl_inj_err)
                test.is_true(errors.is(sl_inj_err, errors.INVALID))
                -- Quoted parentheses inside string literal remain valid
                local sl_q, sl_q_err = service.search_logs("conn-1", { query = 'message:"foo ) bar"', limit = 10 })
                test.is_nil(sl_q_err)
                test.is_true(sl_q.success)

                -- 5. list_events filters disallowed tags and rejects page > 0 without unaggregated = true
                local le, le_err = service.list_events("conn-1", { start = 1700000000, ["end"] = 1700003600 })
                test.is_nil(le_err)
                test.eq(#le.events, 1)
                test.eq(le.events[1].id, "777001")
                local _, le_page_err = service.list_events("conn-1", { start = 1700000000, ["end"] = 1700003600, page = 1 })
                test.not_nil(le_page_err)
                test.is_true(errors.is(le_page_err, errors.INVALID))
                local le_unagg, le_unagg_err = service.list_events("conn-1", { start = 1700000000, ["end"] = 1700003600, unaggregated = true, page = 1 })
                test.is_nil(le_unagg_err)
                test.is_true(le_unagg.success)

                -- 6. list_downtimes filters disallowed scopes
                local ld, ld_err = service.list_downtimes("conn-1", {})
                test.is_nil(ld_err)
                test.eq(#ld.downtimes, 1)
                test.eq(ld.downtimes[1].id, "dt-1")

                -- 7. list_slos + include_history
                local ls, ls_err = service.list_slos("conn-1", { include_history = true })
                test.is_nil(ls_err)
                test.eq(#ls.slos, 1)
                test.eq(ls.slos[1].history.sli_value, 99.95)

                -- 8. list_dashboards
                local ldb, ldb_err = service.list_dashboards("conn-1", {})
                test.is_nil(ldb_err)
                test.eq(#ldb.dashboards, 1)

                -- 9. list_incidents
                local li, li_err = service.list_incidents("conn-1", {})
                test.is_nil(li_err)
                test.eq(#li.incidents, 1)
                test.eq(li.incidents[1].severity, "SEV-1")
            end)
        end)

        test.it("enforces read_only, confirm, and allowed_tags across all 5 write operations", function()
            local sent_bodies: { [string]: string } = {}
            local mock_http = function(method: string, url: string, opts: any)
                if opts and opts.body then sent_bodies[method .. " " .. url] = opts.body end
                if method == "GET" and url:find("/api/v1/monitor/9007199254740993", 1, true) then
                    return { status_code = 200, url = url, body = '{"id":9007199254740993,"name":"Prod Mon","tags":["env:prod"]}' }, nil
                elseif method == "GET" and url:find("/api/v1/monitor/888", 1, true) then
                    return { status_code = 200, url = url, body = '{"id":888,"name":"Dev Mon","tags":["env:dev"]}' }, nil
                elseif method == "POST" and url:find("/mute", 1, true) then
                    return { status_code = 200, url = url, body = '{"id":9007199254740993,"name":"Prod Mon","tags":["env:prod"]}' }, nil
                elseif method == "POST" and url:find("/unmute", 1, true) then
                    return { status_code = 200, url = url, body = '{"id":9007199254740993,"name":"Prod Mon","tags":["env:prod"]}' }, nil
                elseif method == "POST" and url:find("/api/v2/downtime", 1, true) then
                    return { status_code = 200, url = url, body = '{"data":{"id":"dt-new-1","attributes":{"scope":"env:prod","status":"scheduled"}}}' }, nil
                elseif method == "GET" and url:find("/api/v2/downtime/dt-prod-1", 1, true) then
                    return { status_code = 200, url = url, body = '{"data":{"id":"dt-prod-1","attributes":{"scope":"env:prod","status":"active"}}}' }, nil
                elseif method == "GET" and url:find("/api/v2/downtime/dt-dev-1", 1, true) then
                    return { status_code = 200, url = url, body = '{"data":{"id":"dt-dev-1","attributes":{"scope":"env:dev","status":"active"}}}' }, nil
                elseif method == "DELETE" and url:find("/api/v2/downtime/", 1, true) then
                    return { status_code = 204, url = url, body = "" }, nil
                elseif method == "POST" and url:find("/api/v1/events", 1, true) then
                    return { status_code = 202, url = url, body = '{"status":"ok","event":{"id":999111,"title":"Release 1.2","text":"Deployed","tags":["env:prod"]}}' }, nil
                end
                return { status_code = 404, url = url, body = '{}' }, nil
            end

            -- read_only refuses all writes
            with_mocks(mock_http, make_rctx({ access_mode = "read_only" }), function()
                local _, e1 = service.mute_monitor("conn-ro", { monitor_id = "9007199254740993", confirm = true })
                test.is_true(errors.is(e1, errors.PERMISSION_DENIED))
                local _, e2 = service.unmute_monitor("conn-ro", { monitor_id = "9007199254740993" })
                test.is_true(errors.is(e2, errors.PERMISSION_DENIED))
                local _, e3 = service.create_downtime("conn-ro", { scope = "env:prod", monitor_identifier = { monitor_id = "9007199254740993" }, confirm = true })
                test.is_true(errors.is(e3, errors.PERMISSION_DENIED))
                local _, e4 = service.cancel_downtime("conn-ro", { downtime_id = "dt-prod-1", confirm = true })
                test.is_true(errors.is(e4, errors.PERMISSION_DENIED))
                local _, e5 = service.create_event("conn-ro", { title = "t", text = "b" })
                test.is_true(errors.is(e5, errors.PERMISSION_DENIED))
            end)

            -- read_write + allowed_tags
            with_mocks(mock_http, make_rctx({ access_mode = "read_write", allowed_tags = "env:prod" }), function()
                -- Mute allowed monitor with exact 64-bit end timestamp
                local m_res, m_err = service.mute_monitor("conn-rw", {
                    monitor_id = "9007199254740993",
                    scope = "env:prod",
                    ["end"] = 1800000000,
                    confirm = true,
                })
                test.is_nil(m_err)
                test.is_true(m_res.success)
                -- Mute disallowed monitor OR broadening/punctuation-injected scope rejected
                local _, m_deny1 = service.mute_monitor("conn-rw", { monitor_id = "888", confirm = true })
                test.is_true(errors.is(m_deny1, errors.PERMISSION_DENIED))
                for _, bad_scope in ipairs({
                    "env:prod OR env:dev",
                    "env:prod || env:staging",
                    "env:prod | env:staging",
                    "env:prod && env:staging",
                    "env:prod & env:staging",
                    "env:prod ; env:staging",
                }) do
                    local _, m_deny_s = service.mute_monitor("conn-rw", { monitor_id = "9007199254740993", scope = bad_scope, confirm = true })
                    test.is_true(errors.is(m_deny_s, errors.PERMISSION_DENIED), "mute_monitor must reject " .. bad_scope)
                    local _, dt_deny_s = service.create_downtime("conn-rw", {
                        scope = bad_scope,
                        monitor_identifier = { monitor_id = "9007199254740993" },
                        confirm = true,
                    })
                    test.is_true(errors.is(dt_deny_s, errors.PERMISSION_DENIED), "create_downtime must reject " .. bad_scope)
                end

                -- Unmute allowed monitor
                local u_res, u_err = service.unmute_monitor("conn-rw", { monitor_id = "9007199254740993", all_scopes = true })
                test.is_nil(u_err)
                test.is_true(u_res.success)

                -- Create downtime allowed + exact 64-bit int serialized unquoted!
                local dt_res, dt_err = service.create_downtime("conn-rw", {
                    scope = "env:prod",
                    monitor_identifier = { monitor_id = "9007199254740993" },
                    message = "Planned deploy",
                    confirm = true,
                })
                test.is_nil(dt_err)
                test.is_true(dt_res.success)
                test.eq(dt_res.downtime.id, "dt-new-1")
                local dt_body = sent_bodies["POST https://api.datadoghq.com/api/v2/downtime"]
                test.not_nil(dt_body)
                test.is_true(dt_body:find('"monitor_id":9007199254740993', 1, true) ~= nil)

                -- Create downtime disallowed scope rejected + both monitor_id and monitor_tags rejected + invalid monitor_tags rejected
                local _, dt_deny = service.create_downtime("conn-rw", {
                    scope = "env:staging",
                    monitor_identifier = { monitor_id = "9007199254740993" },
                    confirm = true,
                })
                test.is_true(errors.is(dt_deny, errors.PERMISSION_DENIED))

                local _, dt_both = service.create_downtime("conn-rw", {
                    scope = "env:prod",
                    monitor_identifier = { monitor_id = "9007199254740993", monitor_tags = { "env:prod" } },
                    confirm = true,
                })
                test.is_true(errors.is(dt_both, errors.INVALID))

                local _, dt_bad_tag = service.create_downtime("conn-rw", {
                    scope = "env:prod",
                    monitor_identifier = { monitor_tags = { "env:*" } },
                    confirm = true,
                })
                test.is_true(errors.is(dt_bad_tag, errors.INVALID))

                local _, dt_bad_sched = service.create_downtime("conn-rw", {
                    scope = "env:prod",
                    monitor_identifier = { monitor_id = "9007199254740993" },
                    schedule = { "not", "an", "object" },
                    confirm = true,
                })
                test.is_true(errors.is(dt_bad_sched, errors.INVALID))

                -- Cancel downtime: allowed succeeds (204), disallowed pre-flight rejected
                local c_res, c_err = service.cancel_downtime("conn-rw", { downtime_id = "dt-prod-1", confirm = true })
                test.is_nil(c_err)
                test.is_true(c_res.success)
                test.is_true(c_res.canceled)
                local _, c_deny = service.cancel_downtime("conn-rw", { downtime_id = "dt-dev-1", confirm = true })
                test.is_true(errors.is(c_deny, errors.PERMISSION_DENIED))

                -- Create event: allowed tags succeeds, missing/disallowed tags rejected
                local ev_res, ev_err = service.create_event("conn-rw", {
                    title = "Release 1.2",
                    text = "Deployed",
                    alert_type = "info",
                    tags = { "env:prod" },
                })
                test.is_nil(ev_err)
                test.is_true(ev_res.success)
                test.eq(ev_res.event.id, "999111")

                local _, ev_deny = service.create_event("conn-rw", {
                    title = "Dev Release",
                    text = "Deployed",
                    tags = { "env:dev" },
                })
                test.is_true(errors.is(ev_deny, errors.PERMISSION_DENIED))
            end)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
