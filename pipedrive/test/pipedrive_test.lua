-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive unit & integration tests for kickside/pipedrive HTTP transport,
-- credential redaction, OAuth 401 refresh retry, all 10 read & 5 write methods,
-- tighten-only pipeline & deal value guardrails, paginated discover_resources,
-- and Webhooks v2 verification & normalization.

local test = require("test")
local base64 = require("base64")
local json = require("json")
local uuid = require("uuid")
local component = require("component")
local api = require("api")
local config = require("config")
local service = require("service")
local webhook = require("webhook")
local webhook_normalize = require("webhook_normalize")

local function with_mock_http(handler: (string, string, any) -> (any?, error?), fn: () -> ())
    local orig = api._http
    api._http = { request = handler }
    local ok, err = pcall(fn)
    api._http = orig
    if not ok then error(err) end
end

local function make_conn(overrides: { [string]: any }?): string
    local cid = assert(uuid.v4())
    local svc = assert(component.get_service())
    local pctx: { [string]: any } = {
        api_token = "test-pipedrive-pat-secret-9991",
        company_domain = "acme",
        access_mode = "read_write",
        webhook_secret = "pdhook:test-webhook-pass-8881",
    }
    if type(overrides) == "table" then
        for k, v in pairs(overrides :: { [string]: any }) do
            pctx[k] = v
        end
    end
    local reg = svc:register({
        component_id = cid,
        impl_id = "kickside.pipedrive.connection:connection",
        meta = { class = "connection", provider = "pipedrive", title = "Test Pipedrive" },
        private_context = pctx,
    })
    test.is_true(reg.success, tostring(reg.error))
    return cid
end

local function define_tests()
    test.describe("pipedrive transport, client operations, guardrails, and webhooks", function()
        test.it("sends x-api-token header (never query string), redacts secrets, suppresses 5xx bodies, refuses redirects, and marks post-2xx mutation errors non-retryable", function()
            local conn = {
                component_id = "c-transport-1",
                auth_mode = "api_token",
                api_token = "test-super-secret-pat-value-1234",
                api_origin = "https://acme.pipedrive.com",
                domain_key = "acme.pipedrive.com",
                timeout_seconds = 20,
            }

            -- 1) x-api-token header used; no api_token query string
            with_mock_http(function(method, url, opts)
                test.eq(method, "GET")
                test.eq(url, "https://acme.pipedrive.com/api/v2/pipelines?limit=10")
                test.is_true(url:find("api_token", 1, true) == nil)
                test.eq(opts.headers["x-api-token"], "test-super-secret-pat-value-1234")
                test.is_nil(opts.headers["Authorization"])
                test.eq(opts.max_response_body, 10 * 1024 * 1024)
                return {
                    status_code = 200,
                    url = url,
                    body = json.encode({ success = true, data = { { id = 1, name = "Sales" } } }),
                }, nil
            end, function()
                local res, err = api.raw_request(conn, "GET", "/api/v2/pipelines", { limit = "10" }, nil, nil, nil)
                test.is_nil(err)
                test.is_true(res.success)
                test.eq(res.data[1].id, 1)
            end)

            -- 2) 5xx body suppression
            with_mock_http(function(_m, url, _o)
                return {
                    status_code = 502,
                    url = url,
                    body = "internal nginx stack trace leaking test-super-secret-pat-value-1234",
                }, nil
            end, function()
                local res, err = api.raw_request(conn, "GET", "/api/v2/deals", nil, nil, nil, nil)
                test.is_nil(err)
                test.is_false(res.success)
                test.eq(res.status_code, 502)
                test.eq(res.details, "[5xx response body redacted]")
                test.is_true(tostring(res.error):find("stack trace", 1, true) == nil)
                test.is_true(res.retryable)
            end)

            -- 3) 4xx body redacts secret via canonical credential_redaction
            with_mock_http(function(_m, url, _o)
                return {
                    status_code = 401,
                    url = url,
                    body = json.encode({
                        success = false,
                        error = "Invalid token test-super-secret-pat-value-1234",
                    }),
                }, nil
            end, function()
                local res, err = api.raw_request(conn, "GET", "/api/v2/deals", nil, nil, nil, nil)
                test.is_nil(err)
                test.is_false(res.success)
                test.eq(res.status_code, 401)
                test.is_true(tostring(res.error):find("test-super-secret-pat-value-1234", 1, true) == nil)
                test.is_true(tostring(res.details):find("test-super-secret-pat-value-1234", 1, true) == nil)
            end)

            -- 4) 3xx redirect refused unconditionally & reply.url mismatch refused
            with_mock_http(function(_m, url, _o)
                return { status_code = 302, url = url, body = "" }, nil
            end, function()
                local _, err = api.raw_request(conn, "GET", "/api/v2/deals", nil, nil, nil, nil)
                test.not_nil(err)
                test.is_true(errors.is(err, errors.PERMISSION_DENIED))
            end)

            with_mock_http(function(_m, _url, _o)
                return { status_code = 200, url = "https://evil.example/api/v2/deals", body = '{"success":true,"data":[]}' }, nil
            end, function()
                local _, err = api.raw_request(conn, "GET", "/api/v2/deals", nil, nil, nil, nil)
                test.not_nil(err)
                test.is_true(errors.is(err, errors.PERMISSION_DENIED))
            end)

            -- Missing/empty/whitespace reply.url MUST fail closed with PERMISSION_DENIED
            for _, bad_reply_url in ipairs({ { u = nil }, { u = "" }, { u = "   " } }) do
                with_mock_http(function(_m, _url, _o)
                    return { status_code = 200, url = bad_reply_url.u, body = '{"success":true,"data":[]}' }, nil
                end, function()
                    local _, err = api.raw_request(conn, "GET", "/api/v2/deals", nil, nil, nil, nil)
                    test.not_nil(err)
                    test.is_true(errors.is(err, errors.PERMISSION_DENIED))
                end)
            end

            -- Real capacity_http.wrap HTTP 429 test via api.get:
            -- Call 1 records the 429 Retry-After window; Call 2 short-circuits inside
            -- capacity_http with typed errors.RATE_LIMITED (scope = "capacity") and 0 new HTTP calls.
            local cap_cid = make_conn()
            local cap_conn = {
                component_id = cap_cid,
                auth_mode = "api_token",
                api_token = "test-super-secret-pat-value-1234",
                api_origin = "https://acme.pipedrive.com",
                domain_key = "acme.pipedrive.com",
                timeout_seconds = 20,
            }
            local cap_calls = 0
            with_mock_http(function(_m, url, _o)
                cap_calls = cap_calls + 1
                return {
                    status_code = 429,
                    url = url,
                    headers = { ["Retry-After"] = "5" },
                    body = '{"success":false,"error":"rate limit exceeded"}',
                }, nil
            end, function()
                local r429, e429 = api.get(cap_conn, "/api/v2/deals", nil, nil)
                test.is_nil(e429)
                test.is_false(r429.success)
                test.eq(r429.status_code, 429)
                test.eq(r429.retry_after_ms, 5000)
                test.eq(cap_calls, 1)

                local r429_2, e429_2 = api.get(cap_conn, "/api/v2/deals", nil, nil)
                test.is_nil(r429_2)
                test.not_nil(e429_2)
                test.is_true(errors.is(e429_2, errors.RATE_LIMITED))
                test.eq((e429_2 :: any):details().scope, "capacity")
                test.eq(cap_calls, 1)
            end)

            -- 5) Non-retryable post-2xx mutation failures vs retryable GET malformed 2xx
            with_mock_http(function(_m, url, _o)
                return { status_code = 200, url = url, body = "{truncated-json" }, nil
            end, function()
                local r_post, e_post = api.raw_request(conn, "POST", "/api/v2/deals", nil, { title = "Acme" }, nil, nil)
                test.is_nil(e_post)
                test.is_false(r_post.success)
                test.is_false(r_post.retryable)
                test.is_true(r_post.ambiguous_mutation)

                local r_get, e_get = api.raw_request(conn, "GET", "/api/v2/deals", nil, nil, nil, nil)
                test.is_nil(e_get)
                test.is_false(r_get.success)
                test.is_true(r_get.retryable)
                test.is_false(r_get.ambiguous_mutation)
            end)

            -- 6) Retry-After and X-RateLimit-Reset header parsing
            test.eq(api.parse_retry_after_ms({ ["Retry-After"] = "7" }), 7000)
            test.eq(api.parse_retry_after_ms({ ["X-RateLimit-Reset"] = "2" }), 2000)
            test.eq(api.parse_retry_after_ms({ ["X-RateLimit-Remaining"] = "0" }), 2000)
        end)

        test.it("performs single 401 OAuth token refresh retry against the OAuth connection api_origin", function()
            local calls = 0
            local seen_tokens: { string } = {}
            local seen_urls: { string } = {}
            local oauth_conn = {
                get_access_token = function(_self: any, dto: any)
                    if type(dto) == "table" and dto.rejected_access_token == "tok-stale-1111" then
                        return {
                            success = true,
                            access_token = "tok-fresh-2222",
                        }, nil
                    end
                    return {
                        success = true,
                        access_token = "tok-stale-1111",
                    }, nil
                end,
            }
            local conn = {
                component_id = "c-oauth-1",
                auth_mode = "oauth",
                oauth_conn = oauth_conn,
                api_origin = "https://acme.pipedrive.com",
                domain_key = "acme.pipedrive.com",
                timeout_seconds = 20,
            }

            with_mock_http(function(_m, url, opts)
                calls = calls + 1
                seen_tokens[calls] = opts.headers["Authorization"]
                seen_urls[calls] = url
                if calls == 1 then
                    return { status_code = 401, url = url, body = '{"success":false,"error":"unauthorized"}' }, nil
                end
                return { status_code = 200, url = url, body = '{"success":true,"data":[{"id":1,"name":"Main"}]}' }, nil
            end, function()
                local res, err = api.raw_request(conn, "GET", "/api/v2/pipelines", nil, nil, nil, nil)
                test.is_nil(err)
                test.is_true(res.success)
                test.eq(calls, 2)
                test.eq(seen_tokens[1], "Bearer tok-stale-1111")
                test.eq(seen_tokens[2], "Bearer tok-fresh-2222")
                test.eq(seen_urls[1], "https://acme.pipedrive.com/api/v2/pipelines")
                test.eq(seen_urls[2], "https://acme.pipedrive.com/api/v2/pipelines")
            end)

            -- If the 401 refresh retry fails with a 4xx body echoing the rejected stale token
            -- or the fresh token, BOTH MUST be redacted!
            calls = 0
            with_mock_http(function(_m, url, _o)
                calls = calls + 1
                if calls == 1 then
                    return { status_code = 401, url = url, body = '{"success":false,"error":"unauthorized"}' }, nil
                end
                return { status_code = 403, url = url, body = '{"success":false,"error":"rejected tok-stale-1111 and tok-fresh-2222"}' }, nil
            end, function()
                local res, err = api.raw_request(conn, "GET", "/api/v2/pipelines", nil, nil, nil, nil)
                test.is_nil(err)
                test.is_false(res.success)
                test.eq(res.status_code, 403)
                test.is_true(res.error:find("tok-stale-1111", 1, true) == nil)
                test.is_true(res.error:find("tok-fresh-2222", 1, true) == nil)
                test.is_true(res.details:find("tok-stale-1111", 1, true) == nil)
                test.is_true(res.details:find("tok-fresh-2222", 1, true) == nil)
            end)
        end)

        test.it("executes all 10 read operations, test_connection, and multi-page discover_resources with error propagation", function()
            local cid = make_conn()
            local orig_read_ws = config.read_workspace_settings
            config.read_workspace_settings = function()
                return { access_mode = "read_write", allowed_pipeline_ids = nil, max_deal_value = nil, timeout_seconds = 30 }, nil
            end

            local ok, run_err = pcall(function()
                with_mock_http(function(method, url, _opts)
                    test.eq(method, "GET")
                    if url:find("/api/v1/users/me", 1, true) then
                        return { status_code = 200, url = url, body = json.encode({ success = true, data = { id = 7, name = "Alice Rep", email = "alice@acme.test", company_id = 99, company_name = "Acme Corp", company_domain = "acme" } }) }, nil
                    elseif url:find("/api/v2/pipelines", 1, true) then
                        if url:find("cursor=page2", 1, true) then
                            return { status_code = 200, url = url, body = json.encode({ success = true, data = { { id = 2, name = "Enterprise", order_nr = 2 } }, additional_data = {} }) }, nil
                        end
                        return { status_code = 200, url = url, body = json.encode({ success = true, data = { { id = 1, name = "SMB", order_nr = 1 } }, additional_data = { next_cursor = "page2" } }) }, nil
                    elseif url:find("/api/v2/stages", 1, true) then
                        return { status_code = 200, url = url, body = json.encode({ success = true, data = { { id = 10, name = "Qualified", pipeline_id = 1, order_nr = 1 } } }) }, nil
                    elseif url:find("/api/v2/deals/101", 1, true) then
                        return { status_code = 200, url = url, body = json.encode({ success = true, data = { id = 101, title = "Acme Renewal", value = 12000, currency = "USD", pipeline_id = 1, stage_id = 10, status = "open", update_time = "2026-04-01T10:00:00Z" } }) }, nil
                    elseif url:find("/api/v2/deals", 1, true) then
                        return { status_code = 200, url = url, body = json.encode({ success = true, data = { { id = 101, title = "Acme Renewal", value = 12000, currency = "USD", pipeline_id = 1, stage_id = 10, status = "open", update_time = "2026-04-01T10:00:00Z" } } }) }, nil
                    elseif url:find("/api/v2/persons/201", 1, true) then
                        return { status_code = 200, url = url, body = json.encode({ success = true, data = { id = 201, name = "Bob Buyer", org_id = 301, emails = { { value = "bob@buyer.test", primary = true, label = "work" } }, phones = {} } }) }, nil
                    elseif url:find("/api/v2/persons", 1, true) then
                        return { status_code = 200, url = url, body = json.encode({ success = true, data = { { id = 201, name = "Bob Buyer", org_id = 301, emails = {}, phones = {} } } }) }, nil
                    elseif url:find("/api/v2/organizations", 1, true) then
                        return { status_code = 200, url = url, body = json.encode({ success = true, data = { { id = 301, name = "Buyer Inc", owner_id = 7 } } }) }, nil
                    elseif url:find("/api/v2/activities", 1, true) then
                        return { status_code = 200, url = url, body = json.encode({ success = true, data = { { id = 401, subject = "Intro Call", type = "call", deal_id = 101, done = false } } }) }, nil
                    elseif url:find("/api/v2/itemSearch", 1, true) then
                        return { status_code = 200, url = url, body = json.encode({ success = true, data = { items = { { result_score = 0.95, item = { id = 101, type = "deal", title = "Acme Renewal", value = 12000, currency = "USD" } } } } }) }, nil
                    elseif url:find("/api/v1/users", 1, true) then
                        return { status_code = 200, url = url, body = json.encode({ success = true, data = { { id = 7, name = "Alice Rep", email = "alice@acme.test", active_flag = true, is_admin = 1 } } }) }, nil
                    end
                    return { status_code = 404, url = url, body = '{"success":false,"error":"not found"}' }, nil
                end, function()
                    local tc = assert(service.test_connection(cid))
                    test.is_true(tc.success)
                    test.eq(tc.details.company_name, "Acme Corp")

                    -- discover_resources follows pagination across both pages
                    local disc, disc_err = service.discover_resources(cid)
                    test.is_nil(disc_err)
                    test.is_true(disc.success)
                    test.eq(disc.count, 2)
                    test.eq(disc.resources[1].id, "pipeline:1")
                    test.eq(disc.resources[2].id, "pipeline:2")

                    local p = assert(service.list_pipelines(cid, { limit = 50 }))
                    test.eq(p.count, 1)
                    test.eq(p.next_cursor, "page2")

                    local st = assert(service.list_stages(cid, { pipeline_id = 1 }))
                    test.eq(st.stages[1].name, "Qualified")

                    local dl = assert(service.list_deals(cid, { pipeline_id = 1, status = "open" }))
                    test.eq(dl.deals[1].id, 101)
                    test.is_nil(dl.deals[1].update_time_raw)

                    -- Legacy v1 status "all_not_deleted" MUST be rejected on API v2 GET /api/v2/deals
                    local _, bad_status_err = service.list_deals(cid, { status = "all_not_deleted" })
                    test.not_nil(bad_status_err)
                    test.is_true(errors.is(bad_status_err, errors.INVALID))

                    local d1 = assert(service.get_deal(cid, { deal_id = 101 }))
                    test.eq(d1.deal.title, "Acme Renewal")
                    test.is_nil(d1.deal.update_time_raw)

                    local per_l = assert(service.list_persons(cid, { org_id = 301 }))
                    test.eq(per_l.persons[1].id, 201)
                    test.is_nil(per_l.persons[1].update_time_raw)

                    local per_1 = assert(service.get_person(cid, { person_id = 201 }))
                    test.eq(per_1.person.emails[1].value, "bob@buyer.test")
                    test.is_nil(per_1.person.update_time_raw)

                    local orgs = assert(service.list_organizations(cid, {}))
                    test.eq(orgs.organizations[1].name, "Buyer Inc")
                    test.is_nil(orgs.organizations[1].update_time_raw)

                    local acts = assert(service.list_activities(cid, { deal_id = 101, done = false }))
                    test.eq(acts.activities[1].subject, "Intro Call")

                    local srch = assert(service.search_items(cid, { term = "Acme", item_types = "deal,person" }))
                    test.eq(srch.items[1].id, 101)

                    -- itemSearch rejects 1-char term unless exact_match=true
                    local _, srch_short_err = service.search_items(cid, { term = "A" })
                    test.not_nil(srch_short_err)
                    test.is_true(errors.is(srch_short_err, errors.INVALID))
                    local srch_exact, srch_exact_err = service.search_items(cid, { term = "A", exact_match = true })
                    test.is_nil(srch_exact_err)
                    test.is_true(srch_exact.success)

                    local usrs = assert(service.list_users(cid, {}))
                    test.eq(usrs.users[1].name, "Alice Rep")
                end)

                -- discover_resources MUST propagate HTTP/API errors (zero silent swallowing!)
                with_mock_http(function(_m, url, _o)
                    return { status_code = 500, url = url, body = "boom" }, nil
                end, function()
                    local disc, disc_err = service.discover_resources(cid)
                    test.is_nil(disc)
                    test.not_nil(disc_err)
                end)
            end)

            config.read_workspace_settings = orig_read_ws
            if not ok then error(run_err) end
        end)

        test.it("enforces confirm=true, allowed_pipeline_ids (with intersection), and max_deal_value across all 5 write operations", function()
            local cid = make_conn({
                access_mode = "read_write",
                allowed_pipeline_ids = "1, 2",
                max_deal_value = "25000",
            })
            local orig_read_ws = config.read_workspace_settings
            -- Workspace narrows pipelines to {2, 3} -> intersection is {2}; workspace max_deal_value=20000 -> min is 20000!
            config.read_workspace_settings = function()
                return {
                    access_mode = "read_write",
                    allowed_pipeline_ids = { [2] = true, [3] = true },
                    max_deal_value = 20000,
                    timeout_seconds = 30,
                }, nil
            end

            local ok, run_err = pcall(function()
                local http_calls = 0
                local last_activity_body: any = nil
                with_mock_http(function(method, url, opts)
                    http_calls = http_calls + 1
                    local body = opts.body and json.decode(opts.body) or {}
                    if method == "POST" and url:find("/api/v2/deals", 1, true) then
                        return { status_code = 201, url = url, body = json.encode({ success = true, data = { id = 501, title = body.title, value = body.value, pipeline_id = body.pipeline_id, status = "open" } }) }, nil
                    elseif method == "GET" and url:find("/api/v2/stages/20", 1, true) then
                        return { status_code = 200, url = url, body = json.encode({ success = true, data = { id = 20, name = "Allowed Stage", pipeline_id = 2 } }) }, nil
                    elseif method == "GET" and url:find("/api/v2/stages/10", 1, true) then
                        return { status_code = 200, url = url, body = json.encode({ success = true, data = { id = 10, name = "Disallowed Stage", pipeline_id = 1 } }) }, nil
                    elseif method == "GET" and url:find("/api/v2/deals/501", 1, true) then
                        return { status_code = 200, url = url, body = json.encode({ success = true, data = { id = 501, title = "Allowed Deal", value = 10000, pipeline_id = 2, status = "open" } }) }, nil
                    elseif method == "GET" and url:find("/api/v2/deals/999", 1, true) then
                        return { status_code = 200, url = url, body = json.encode({ success = true, data = { id = 999, title = "Restricted Deal", value = 5000, pipeline_id = 1, status = "open" } }) }, nil
                    elseif method == "PATCH" and url:find("/api/v2/deals/501", 1, true) then
                        return { status_code = 200, url = url, body = json.encode({ success = true, data = { id = 501, title = body.title or "Allowed Deal", value = body.value or 10000, pipeline_id = 2, status = "open" } }) }, nil
                    elseif method == "POST" and url:find("/api/v2/persons", 1, true) then
                        return { status_code = 201, url = url, body = json.encode({ success = true, data = { id = 601, name = body.name, emails = body.emails } }) }, nil
                    elseif method == "POST" and url:find("/api/v2/activities", 1, true) then
                        last_activity_body = body
                        return { status_code = 201, url = url, body = json.encode({ success = true, data = { id = 701, subject = body.subject, type = body.type, due_date = body.due_date } }) }, nil
                    elseif method == "POST" and url:find("/api/v1/notes", 1, true) then
                        return { status_code = 201, url = url, body = json.encode({ success = true, data = { id = 801, content = body.content, deal_id = body.deal_id } }) }, nil
                    end
                    return { status_code = 404, url = url, body = '{"success":false}' }, nil
                end, function()
                    -- Missing confirm=true -> INVALID, 0 HTTP calls
                    local _, e_no_conf = service.create_deal(cid, { title = "X", pipeline_id = 2, value = 100 })
                    test.not_nil(e_no_conf)
                    test.is_true(errors.is(e_no_conf, errors.INVALID))
                    test.eq(http_calls, 0)

                    -- Pipeline 1 is in conn allowlist {1,2} but NOT in workspace {2,3} -> PERMISSION_DENIED, 0 HTTP!
                    local _, e_p1 = service.create_deal(cid, { title = "Blocked P1", pipeline_id = 1, value = 1000, confirm = true })
                    test.not_nil(e_p1)
                    test.is_true(errors.is(e_p1, errors.PERMISSION_DENIED))
                    test.eq(http_calls, 0)

                    -- Omitted pipeline_id when allowlist is configured -> PERMISSION_DENIED, 0 HTTP!
                    local _, e_no_pid = service.create_deal(cid, { title = "No Pipeline", value = 1000, confirm = true })
                    test.not_nil(e_no_pid)
                    test.is_true(errors.is(e_no_pid, errors.PERMISSION_DENIED))
                    test.eq(http_calls, 0)

                    -- Value 22000 exceeds workspace cap 20000 (even though conn cap is 25000) -> PERMISSION_DENIED, 0 HTTP!
                    local _, e_val = service.create_deal(cid, { title = "Too Big", pipeline_id = 2, value = 22000, confirm = true })
                    test.not_nil(e_val)
                    test.is_true(errors.is(e_val, errors.PERMISSION_DENIED))
                    test.eq(http_calls, 0)

                    -- lost_reason without status="lost" -> INVALID, 0 HTTP!
                    local _, e_lr1 = service.create_deal(cid, { title = "Lost Reason Open", pipeline_id = 2, status = "open", lost_reason = "Budget", confirm = true })
                    test.not_nil(e_lr1)
                    test.is_true(errors.is(e_lr1, errors.INVALID))
                    local _, e_lr2 = service.update_deal(cid, { deal_id = 501, lost_reason = "Budget", confirm = true })
                    test.not_nil(e_lr2)
                    test.is_true(errors.is(e_lr2, errors.INVALID))
                    test.eq(http_calls, 0)

                    -- Allowed pipeline 2 and value 15000 <= 20000 -> succeeds!
                    local cd, cd_err = service.create_deal(cid, { title = "Good Deal", pipeline_id = 2, value = 15000, currency = "USD", confirm = true })
                    test.is_nil(cd_err)
                    test.is_true(cd.success)
                    test.eq(cd.deal.id, 501)

                    -- lost_reason WITH status="lost" succeeds!
                    local ud_lost, ud_lost_err = service.update_deal(cid, { deal_id = 501, status = "lost", lost_reason = "Budget", confirm = true })
                    test.is_nil(ud_lost_err)
                    test.is_true(ud_lost.success)

                    -- stage_id bypass prevention on create_deal: stage 10 belongs to disallowed pipeline 1 -> PERMISSION_DENIED!
                    local _, e_st_create = service.create_deal(cid, { title = "Stage Bypass Create", stage_id = 10, value = 1000, confirm = true })
                    test.not_nil(e_st_create)
                    test.is_true(errors.is(e_st_create, errors.PERMISSION_DENIED))

                    -- stage_id in allowed pipeline 2 without explicit pipeline_id -> succeeds!
                    local cd_st, cd_st_err = service.create_deal(cid, { title = "Allowed Stage Create", stage_id = 20, value = 1000, confirm = true })
                    test.is_nil(cd_st_err)
                    test.is_true(cd_st.success)

                    -- stage_id lookup error (404) fails closed on BOTH create_deal and update_deal
                    local st404_c, st404_ce = service.create_deal(cid, { title = "Unknown Stage", stage_id = 999, value = 1000, confirm = true })
                    test.is_nil(st404_ce)
                    test.is_false(st404_c.success)
                    test.eq(st404_c.status_code, 404)

                    local st404_u, st404_ue = service.update_deal(cid, { deal_id = 501, stage_id = 999, confirm = true })
                    test.is_nil(st404_ue)
                    test.is_false(st404_u.success)
                    test.eq(st404_u.status_code, 404)

                    -- stage_id bypass prevention on update_deal: moving allowed deal 501 to stage 10 (pipeline 1) -> PERMISSION_DENIED!
                    local _, e_st_upd = service.update_deal(cid, { deal_id = 501, stage_id = 10, confirm = true })
                    test.not_nil(e_st_upd)
                    test.is_true(errors.is(e_st_upd, errors.PERMISSION_DENIED))

                    -- update_deal on restricted existing deal (pipeline 1) -> PERMISSION_DENIED!
                    local _, u_res_err = service.update_deal(cid, { deal_id = 999, title = "Sneaky", confirm = true })
                    test.not_nil(u_res_err)
                    test.is_true(errors.is(u_res_err, errors.PERMISSION_DENIED))

                    -- update_deal on allowed deal (pipeline 2) to allowed stage 20 -> succeeds!
                    local ud, ud_err = service.update_deal(cid, { deal_id = 501, stage_id = 20, value = 18000, confirm = true })
                    test.is_nil(ud_err)
                    test.is_true(ud.success)
                    test.eq(ud.deal.value, 18000)

                    -- create_person, create_activity, add_note succeed with confirm=true
                    local cp, cp_err = service.create_person(cid, { name = "Jane Lead", email = "jane@lead.test", confirm = true })
                    test.is_nil(cp_err)
                    test.eq(cp.person.id, 601)

                    -- create_activity links person via API v2 participants[] (NOT top-level person_id)
                    local ca, ca_err = service.create_activity(cid, {
                        subject = "Demo",
                        type = "meeting",
                        due_date = "2026-05-01",
                        due_time = "10:00",
                        deal_id = 501,
                        person_id = 601,
                        confirm = true,
                    })
                    test.is_nil(ca_err)
                    test.eq(ca.activity.id, 701)
                    test.not_nil(last_activity_body)
                    test.is_nil(last_activity_body.person_id)
                    test.eq(last_activity_body.participants[1].person_id, 601)
                    test.is_true(last_activity_body.participants[1].primary)

                    -- create_activity on restricted deal 999 (pipeline 1) -> PERMISSION_DENIED!
                    local _, ca_blk = service.create_activity(cid, { subject = "Blocked Call", deal_id = 999, confirm = true })
                    test.not_nil(ca_blk)
                    test.is_true(errors.is(ca_blk, errors.PERMISSION_DENIED))

                    local an, an_err = service.add_note(cid, { content = "Follow up next week", deal_id = 501, pinned_to_deal_flag = true, confirm = true })
                    test.is_nil(an_err)
                    test.eq(an.note.id, 801)

                    -- add_note on restricted deal 999 -> PERMISSION_DENIED!
                    local _, an_blk = service.add_note(cid, { content = "Blocked note", deal_id = 999, confirm = true })
                    test.not_nil(an_blk)
                    test.is_true(errors.is(an_blk, errors.PERMISSION_DENIED))

                    -- add_note without deal_id/person_id/org_id -> INVALID
                    local _, an_inv = service.add_note(cid, { content = "Orphan note", confirm = true })
                    test.not_nil(an_inv)
                    test.is_true(errors.is(an_inv, errors.INVALID))
                end)
            end)

            config.read_workspace_settings = orig_read_ws
            if not ok then error(run_err) end
        end)

        test.it("verifies Pipedrive Webhooks v2 Basic auth & shared secret and normalizes v2 payloads", function()
            -- Full user:password Basic auth
            local b64_ok = assert(base64.encode("pduser:pd-secret-pass-42"))
            local b64_bad = assert(base64.encode("pduser:wrong-pass-99"))
            local r1, e1 = webhook.verify_request("pduser:pd-secret-pass-42", {
                headers = { ["Authorization"] = "Basic " .. b64_ok },
            })
            test.is_nil(e1)
            test.is_true(r1.valid)
            test.eq(r1.auth_method, "basic")

            local r2, e2 = webhook.verify_request("pduser:pd-secret-pass-42", {
                headers = { ["Authorization"] = "Basic " .. b64_bad },
            })
            test.is_nil(e2)
            test.is_false(r2.valid)

            -- Basic user:password secret MUST NOT be accepted as raw X-Webhook-Secret header
            local r_replay, e_replay = webhook.verify_request("pduser:pd-secret-pass-42", {
                headers = { ["X-Webhook-Secret"] = "pduser:pd-secret-pass-42" },
            })
            test.is_nil(e_replay)
            test.is_false(r_replay.valid)

            -- Password-only stored secret works with BOTH Basic auth AND X-Pipedrive-Webhook-Secret
            local b64_pass_only = assert(base64.encode("anyuser:shared-secret-777"))
            local r3, e3 = webhook.verify_request("shared-secret-777", {
                headers = { ["Authorization"] = "Basic " .. b64_pass_only },
            })
            test.is_nil(e3)
            test.is_true(r3.valid)
            test.eq(r3.auth_method, "basic")

            local r4, e4 = webhook.verify_request("shared-secret-777", {
                headers = { ["X-Pipedrive-Webhook-Secret"] = "shared-secret-777" },
            })
            test.is_nil(e4)
            test.is_true(r4.valid)
            test.eq(r4.auth_method, "shared_secret")

            local r5, e5 = webhook.verify_request("shared-secret-777", { headers = {} })
            test.is_nil(e5)
            test.is_false(r5.valid)

            -- Normalize Webhooks v2 payload AND verify real recursive sensitive key/pattern scrubbing
            local fake_jwt = "eyJhbGciOiJIUzI1NiJ9" .. "." .. "eyJzdWIiOiIxMjMifQ" .. "." .. "signaturepart123"
            local payload = json.encode({
                meta = {
                    action = "change",
                    entity = "deal",
                    entity_id = "12345",
                    version = "2.0",
                    company_id = "999",
                    user_id = "7",
                    timestamp = "2026-04-10T12:00:00.000Z",
                    attempt = 2,
                    correlation_id = "corr-abc-123",
                },
                data = {
                    id = 12345,
                    title = "Enterprise Expansion",
                    value = 50000,
                    stage_id = 4,
                    api_token = "leak-me-token-999",
                    nested = {
                        client_secret = "leak-me-secret-888",
                        note = "Used Bearer leak-bearer-777 and " .. fake_jwt,
                    },
                },
                previous = {
                    value = 30000,
                    stage_id = 3,
                    password = "old-password-111",
                    summary = "Header Basic dXNlcjpwYXNz",
                },
            })
            local norm, n_err = webhook_normalize.normalize_payload({ payload = payload })
            test.is_nil(n_err)
            test.is_true(norm.success)
            test.eq(norm.provider, "pipedrive")
            test.eq(norm.event_type, "change.deal")
            test.eq(norm.action, "change")
            test.eq(norm.entity, "deal")
            test.eq(norm.entity_id, "12345")
            test.eq(norm.company_id, "999")
            test.eq(norm.attempt, 2)
            test.eq(#norm.changed_fields, 4)
            test.eq(norm.data.api_token, "[REDACTED]")
            test.eq(norm.data.nested.client_secret, "[REDACTED]")
            test.is_true(norm.data.nested.note:find("leak-bearer-777", 1, true) == nil)
            test.is_true(norm.data.nested.note:find("Bearer [REDACTED]", 1, true) ~= nil)
            test.is_true(norm.data.nested.note:find("[REDACTED_JWT]", 1, true) ~= nil)
            test.eq(norm.previous.password, "[REDACTED]")
            test.eq(norm.previous.summary, "Header Basic [REDACTED]")

            local _, bad_norm = webhook_normalize.normalize_payload({ payload = '{"data":{}}' })
            test.not_nil(bad_norm)
            test.is_true(errors.is(bad_norm, errors.INVALID))
        end)
    end)
end

return { run = test.run_cases(define_tests) }
