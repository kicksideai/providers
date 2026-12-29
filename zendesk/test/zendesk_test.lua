-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Offline mocked tests for Zendesk REST API v2: redirect & fail-closed
-- reply.url origin checks, structural 2xx validation (including '{"ticket": [1, 2]}'
-- in ticket descriptions), test_connection envelope, paginated discover_resources,
-- transient UNAVAILABLE/INTERNAL preservation, strict input typing,
-- mixed result_type filtering in search_tickets, markdown UTF-8 entities & safe
-- href allowlist, Retry-After: inf guard, int64 ID precision (> 2^53-1),
-- all 10 read operations, all 4 write operations, read_only refusal,
-- allow_public_replies + confirm double-gating, allowed_group_ids on ALL
-- read & write paths, and Basic Auth + 5xx body redaction.

local test = require("test")
local base64 = require("base64")
local json = require("json")
local api = require("api")
local service = require("service")
local markdown = require("markdown")

local function with_mocks(cfg: any, http_fn: (string, string, any) -> (any?, error?), fn: ({ number }) -> ())
    local orig_cmp = service._component
    local orig_http = api._http
    local seen_access: { number } = {}
    service._component = {
        ACCESS = orig_cmp.ACCESS,
        get_runtime_context = function(_id: string, access: number)
            seen_access[#seen_access + 1] = access
            return cfg, nil
        end,
    }
    api._http = { request = http_fn }
    local ok, err = pcall(fn, seen_access)
    service._component = orig_cmp
    api._http = orig_http
    if not ok then error(err) end
end

local function define_tests()
    local stub_email = "support-bot@acme.com"
    local stub_token = "zd_test_token_00001111"
    local expected_auth = "Basic " .. base64.encode(stub_email .. "/token:" .. stub_token)

    test.describe("zendesk REST v2 service", function()
        test.it("rejects 3xx redirects, missing reply.url, cross-origin reply.url, and non-/api/v2/ reply.url fail-closed", function()
            local cfg = { subdomain = "acme", email = stub_email, api_token = stub_token, access_mode = "read_only" }
            local bad_replies = {
                { name = "302 redirect", reply = { status_code = 302, url = "https://acme.zendesk.com/api/v2/tickets.json", body = "" } },
                { name = "missing reply.url", reply = { status_code = 200, body = '{"tickets":[]}' } },
                { name = "empty reply.url", reply = { status_code = 200, url = "   ", body = '{"tickets":[]}' } },
                { name = "cross-origin evil host", reply = { status_code = 200, url = "https://evil.example/api/v2/tickets.json", body = '{"tickets":[]}' } },
                { name = "cross-subdomain redirect", reply = { status_code = 200, url = "https://other.zendesk.com/api/v2/tickets.json", body = '{"tickets":[]}' } },
                { name = "reply.url leaves /api/v2/", reply = { status_code = 200, url = "https://acme.zendesk.com/admin/settings", body = '{"tickets":[]}' } },
            }
            for _, tc in ipairs(bad_replies) do
                with_mocks(cfg, function()
                    return tc.reply, nil
                end, function()
                    local res, err = service.list_tickets("conn-1", {})
                    test.is_nil(res, tc.name)
                    test.not_nil(err, tc.name)
                    test.eq(err:kind(), errors.PERMISSION_DENIED, tc.name)
                end)
            end
        end)

        test.it("test_connection returns { success, details } and discover_resources loads conn ONCE with cursor pagination, type/q/limit, and strict envelope", function()
            local cfg = {
                subdomain = "acme",
                email = stub_email,
                api_token = stub_token,
                access_mode = "read_only",
                allow_public_replies = false,
                timeout_seconds = "20",
            }
            with_mocks(cfg, function(method, url, opts)
                test.eq(method, "GET")
                test.eq(opts.headers.Authorization, expected_auth)
                test.eq(opts.timeout, "20s")
                if url == "https://acme.zendesk.com/api/v2/users/me.json" then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            user = { id = 42, name = "Support Bot", email = stub_email, role = "admin", active = true },
                        }),
                    }, nil
                elseif url:find("/api/v2/groups.json", 1, true) then
                    if url:find("page%5Bafter%5D=g_p2", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                groups = {
                                    { id = 1003, name = "Enterprise", default = false },
                                },
                                meta = { has_more = false },
                            }),
                        }, nil
                    end
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            groups = {
                                { id = 1001, name = "Tier 1 Support", default = true },
                                { id = 1002, name = "Billing", default = false },
                            },
                            meta = { has_more = true, after_cursor = "g_p2" },
                        }),
                    }, nil
                elseif url:find("/api/v2/views.json", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            views = {
                                { id = 5001, title = "Unassigned Open Tickets", active = true },
                            },
                            meta = { has_more = false },
                        }),
                    }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function(seen_access)
                local tc, tc_err = service.test_connection("conn-1")
                test.is_nil(tc_err)
                test.is_true(tc.success)
                test.not_nil(tc.details)
                test.eq(tc.details.subdomain, "acme")
                test.eq(tc.details.access_mode, "read_only")
                test.is_false(tc.details.allow_public_replies)
                test.eq(tc.details.user.id, "42")

                -- Paginate discover_resources with limit=2 across group pages and into views
                local before = #seen_access
                local p1, e1 = service.discover_resources("conn-1", { limit = 2 })
                test.is_nil(e1)
                test.is_true(p1.success)
                test.eq(#seen_access - before, 1)
                test.eq(#p1.resources, 2)
                test.eq(p1.next_cursor, "g:g_p2")
                for k, _ in pairs(p1) do
                    test.is_true(k == "success" or k == "resources" or k == "next_cursor" or k == "error", "unexpected key: " .. tostring(k))
                end

                local p2, e2 = service.discover_resources("conn-1", { limit = 2, cursor = p1.next_cursor })
                test.is_nil(e2)
                test.is_true(p2.success)
                test.eq(#p2.resources, 2)
                test.eq(p2.resources[1].id, "1003")
                test.eq(p2.resources[2].type, "zendesk_view")
                test.eq(p2.resources[2].id, "5001")
                test.is_nil(p2.next_cursor)

                local filtered, f_err = service.discover_resources("conn-1", { q = "tier", limit = 5 })
                test.is_nil(f_err)
                test.is_true(filtered.success)
                test.eq(#filtered.resources, 1)
                test.eq(filtered.resources[1].id, "1001")
            end)

            -- Lossless mid-page pagination with q="support" and limit=2 over a 5-match page: [1,2] -> [3,4] -> [5]
            with_mocks(cfg, function(_method, url)
                if url:find("/api/v2/groups.json", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            groups = {
                                { id = 2001, name = "Support 1" },
                                { id = 2099, name = "Billing" },
                                { id = 2002, name = "Support 2" },
                                { id = 2003, name = "Support 3" },
                                { id = 2004, name = "Support 4" },
                                { id = 2005, name = "Support 5" },
                            },
                            meta = { has_more = false },
                        }),
                    }, nil
                end
                return { status_code = 200, url = url, body = json.encode({ views = {}, meta = { has_more = false } }) }, nil
            end, function()
                local c1, ce1 = service.discover_resources("conn-1", { q = "support", limit = 2 })
                test.is_nil(ce1)
                test.is_true(c1.success)
                test.eq(#c1.resources, 2)
                test.eq(c1.resources[1].id, "2001")
                test.eq(c1.resources[2].id, "2002")
                test.not_nil(c1.next_cursor)

                local c2, ce2 = service.discover_resources("conn-1", { q = "support", limit = 2, cursor = c1.next_cursor })
                test.is_nil(ce2)
                test.is_true(c2.success)
                test.eq(#c2.resources, 2)
                test.eq(c2.resources[1].id, "2003")
                test.eq(c2.resources[2].id, "2004")
                test.not_nil(c2.next_cursor)

                local c3, ce3 = service.discover_resources("conn-1", { q = "support", limit = 2, cursor = c2.next_cursor })
                test.is_nil(ce3)
                test.is_true(c3.success)
                test.eq(#c3.resources, 1)
                test.eq(c3.resources[1].id, "2005")
                test.is_nil(c3.next_cursor)
            end)

            -- Multi-page g_cur + g_skip + v: phase transition with allowed_group_ids fetching page[size]=100
            local allow_cfg = {
                subdomain = "acme",
                email = stub_email,
                api_token = stub_token,
                access_mode = "read_only",
                allowed_group_ids = "3001,3002,3003,3004",
            }
            with_mocks(allow_cfg, function(_method, url)
                if url:find("/api/v2/groups.json", 1, true) then
                    test.is_true(url:find("page%5Bsize%5D=100", 1, true) ~= nil or url:find("page[size]=100", 1, true) ~= nil, "allowlist discovery must fetch page[size]=100: " .. url)
                    if url:find("g_page2", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                groups = {
                                    { id = 3003, name = "Allowed 3" },
                                    { id = 3004, name = "Allowed 4" },
                                },
                                meta = { has_more = false },
                            }),
                        }, nil
                    end
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            groups = {
                                { id = 9991, name = "Denied A" },
                                { id = 3001, name = "Allowed 1" },
                                { id = 3002, name = "Allowed 2" },
                                { id = 9992, name = "Denied B" },
                            },
                            meta = { has_more = true, after_cursor = "g_page2" },
                        }),
                    }, nil
                elseif url:find("/api/v2/views.json", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            views = {
                                { id = 6001, title = "View 1" },
                                { id = 6002, title = "View 2" },
                            },
                            meta = { has_more = false },
                        }),
                    }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function()
                local collected: { string } = {}
                local cur: string? = nil
                for _ = 1, 10 do
                    local pg, perr = service.discover_resources("conn-1", { limit = 1, cursor = cur })
                    test.is_nil(perr)
                    test.is_true(pg.success)
                    for _, r in ipairs(pg.resources) do
                        collected[#collected + 1] = r.type .. ":" .. r.id
                    end
                    cur = pg.next_cursor
                    if not cur then break end
                end
                test.eq(#collected, 6)
                test.eq(collected[1], "zendesk_group:3001")
                test.eq(collected[2], "zendesk_group:3002")
                test.eq(collected[3], "zendesk_group:3003")
                test.eq(collected[4], "zendesk_group:3004")
                test.eq(collected[5], "zendesk_view:6001")
                test.eq(collected[6], "zendesk_view:6002")
            end)
        end)

        test.it("discover_resources tolerates partial 403 when >=1 probe succeeds, fails when all probes fail, and fails closed on missing/non-advancing cursors", function()
            local cfg = { subdomain = "acme", email = stub_email, api_token = stub_token, access_mode = "read_only" }
            with_mocks(cfg, function(_method, url)
                if url:find("/api/v2/groups.json", 1, true) then
                    return { status_code = 200, url = url, body = json.encode({ groups = { { id = 1001, name = "Tier 1" } } }) }, nil
                end
                return { status_code = 403, url = url, body = json.encode({ error = "Forbidden" }) }, nil
            end, function()
                local partial, err = service.discover_resources("conn-1", {})
                test.is_nil(err)
                test.is_true(partial.success)
                test.eq(#partial.resources, 1)
            end)

            with_mocks(cfg, function(_method, url)
                return { status_code = 403, url = url, body = json.encode({ error = "Forbidden" }) }, nil
            end, function()
                local failed, err = service.discover_resources("conn-1", {})
                test.is_nil(err)
                test.is_false(failed.success)
                test.not_nil(failed.error)
                test.is_nil(failed.resources)
            end)

            -- Missing after_cursor while has_more=true -> fails closed
            with_mocks(cfg, function(_method, url)
                return {
                    status_code = 200,
                    url = url,
                    body = json.encode({ groups = { { id = 1001, name = "Tier 1" } }, meta = { has_more = true } }),
                }, nil
            end, function()
                local bad, err = service.discover_resources("conn-1", { type = "zendesk_group" })
                test.is_nil(err)
                test.is_false(bad.success)
                test.not_nil(bad.error)
            end)

            -- Non-advancing after_cursor == prev_cursor -> fails closed
            with_mocks(cfg, function(_method, url)
                return {
                    status_code = 200,
                    url = url,
                    body = json.encode({ groups = { { id = 1001, name = "Tier 1" } }, meta = { has_more = true, after_cursor = "same_cur" } }),
                }, nil
            end, function()
                local stuck, err = service.discover_resources("conn-1", { type = "zendesk_group", cursor = "g:same_cur" })
                test.is_nil(err)
                test.is_false(stuck.success)
                test.not_nil(stuck.error)
            end)

            -- Page 2 failure after page 1 succeeded with has_more=true -> fails closed (never silently truncates)
            with_mocks(cfg, function(_method, url)
                if url:find("page%5Bafter%5D=g_p2", 1, true) or url:find("page[after]=g_p2", 1, true) then
                    return { status_code = 500, url = url, body = "internal error" }, nil
                end
                return {
                    status_code = 200,
                    url = url,
                    body = json.encode({ groups = { { id = 1001, name = "Tier 1" } }, meta = { has_more = true, after_cursor = "g_p2" } }),
                }, nil
            end, function()
                local trunc, err = service.discover_resources("conn-1", { type = "zendesk_group", limit = 10 })
                test.is_nil(err)
                test.is_false(trunc.success)
                test.not_nil(trunc.error)
                test.is_nil(trunc.resources)
            end)

            -- Page 1 non-403 failure on views after groups succeeded -> fails closed
            with_mocks(cfg, function(_method, url)
                if url:find("/api/v2/groups.json", 1, true) then
                    return { status_code = 200, url = url, body = json.encode({ groups = { { id = 1001, name = "Tier 1" } } }) }, nil
                end
                return { status_code = 500, url = url, body = "views 500" }, nil
            end, function()
                local v500, err = service.discover_resources("conn-1", {})
                test.is_nil(err)
                test.is_false(v500.success)
                test.not_nil(v500.error)
                test.is_nil(v500.resources)
            end)
        end)

        test.it("validates 2xx shapes structurally (accepting '{\"ticket\": [1, 2]}' in description, failing closed on bad shapes)", function()
            local cfg = { subdomain = "acme", email = stub_email, api_token = stub_token, access_mode = "read_only" }
            -- Regression: ticket description literally contains '{"ticket": [1, 2]}'
            with_mocks(cfg, function(_method, url)
                return {
                    status_code = 200,
                    url = url,
                    body = json.encode({
                        ticket = {
                            id = 101,
                            subject = "Bug report",
                            description = 'Payload was {"ticket": [1, 2]} in logs',
                            status = "open",
                        },
                    }),
                }, nil
            end, function()
                local gt, err = service.get_ticket("conn-1", { ticket_id = "101" })
                test.is_nil(err)
                test.is_true(gt.success)
                test.eq(gt.ticket.id, "101")
                test.is_true(gt.ticket.description:find('{"ticket": [1, 2]}', 1, true) ~= nil)
            end)

            local bad_cases = {
                { name = "empty 200", status = 200, body = "" },
                { name = "empty 204", status = 204, body = "" },
                { name = "proxy HTML 200", status = 200, body = "<html><body>Sign in</body></html>" },
                { name = "scalar null 200", status = 200, body = "null" },
                { name = "top-level array 200", status = 200, body = "[]" },
                { name = "missing tickets array", status = 200, body = "{}" },
                { name = "tickets is non-empty object not array", status = 200, body = '{"tickets":{"bad":true}}' },
                { name = "tickets is string", status = 200, body = '{"tickets":"oops"}' },
            }
            for _, tc in ipairs(bad_cases) do
                with_mocks(cfg, function(_method, url)
                    return { status_code = tc.status, url = url, body = tc.body }, nil
                end, function()
                    local res, err = service.list_tickets("conn-1", {})
                    test.is_nil(err, tc.name)
                    test.is_false(res.success, tc.name)
                    test.eq(res.error_code, "invalid_response", tc.name)
                    test.is_true(res.retryable, tc.name)
                end)
            end

            -- Wrong-shape object endpoint on test_connection fails closed
            for _, body in ipairs({ '{"user":[]}', '{"user":{}}', '{}' }) do
                with_mocks(cfg, function(_method, url)
                    return { status_code = 200, url = url, body = body }, nil
                end, function()
                    local tc_res, tc_err = service.test_connection("conn-1")
                    test.is_nil(tc_err)
                    test.is_false(tc_res.success)
                    test.not_nil(tc_res.error)
                end)
            end
        end)

        test.it("preserves transient UNAVAILABLE and INTERNAL errors in load_connection instead of masking as NOT_FOUND", function()
            local orig_cmp = service._component
            local ok, err = pcall(function()
                service._component = {
                    ACCESS = orig_cmp.ACCESS,
                    get_runtime_context = function()
                        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "raft leader election", retryable = true })
                    end,
                }
                local res, r_err = service.get_me("conn-1")
                test.is_nil(res)
                test.not_nil(r_err)
                test.eq(r_err:kind(), errors.UNAVAILABLE)

                service._component = {
                    ACCESS = orig_cmp.ACCESS,
                    get_runtime_context = function()
                        return nil, errors.new({ kind = errors.INTERNAL, message = "decrypt failure" })
                    end,
                }
                local res2, r_err2 = service.get_me("conn-1")
                test.is_nil(res2)
                test.not_nil(r_err2)
                test.eq(r_err2:kind(), errors.INTERNAL)
            end)
            service._component = orig_cmp
            if not ok then error(err) end
        end)

        test.it("rejects wrong-typed input parameters strictly instead of silently dropping them", function()
            local cfg = { subdomain = "acme", email = stub_email, api_token = stub_token, access_mode = "read_write", allow_public_replies = true }
            local called = false
            with_mocks(cfg, function(_method, url)
                called = true
                return { status_code = 200, url = url, body = "{}" }, nil
            end, function()
                local _, e1 = service.list_tickets("conn-1", { per_page = "fifty" })
                test.eq(e1:kind(), errors.INVALID)
                local _, e2 = service.list_tickets("conn-1", { cursor = 12345 })
                test.eq(e2:kind(), errors.INVALID)
                local _, e3 = service.list_tickets("conn-1", { sort = "created_at" })
                test.eq(e3:kind(), errors.INVALID)
                local _, e3b = service.list_tickets("conn-1", { sort = "-created_at" })
                test.eq(e3b:kind(), errors.INVALID)
                local _, e4 = service.list_users("conn-1", { role = 42 })
                test.eq(e4:kind(), errors.INVALID)
                local _, e5 = service.create_ticket("conn-1", { subject = "Hi", body = "Msg", public = "yes" })
                test.eq(e5:kind(), errors.INVALID)
                local _, e6 = service.post_public_reply("conn-1", { ticket_id = "101", body = "Hi", confirm = "true" })
                test.eq(e6:kind(), errors.INVALID)
                local _, e7 = service.update_ticket("conn-1", { ticket_id = "101", status = 99 })
                test.eq(e7:kind(), errors.INVALID)
                local _, e8 = service.discover_resources("conn-1", { type = "bogus" })
                test.eq(e8:kind(), errors.INVALID)
                test.is_false(called)
            end)
        end)

        test.it("filters non-ticket result_type rows in search_tickets and safely ignores Retry-After: inf", function()
            local cfg = { subdomain = "acme", email = stub_email, api_token = stub_token, access_mode = "read_only" }
            with_mocks(cfg, function(_method, url)
                return {
                    status_code = 200,
                    url = url,
                    body = json.encode({
                        results = {
                            { id = 101, result_type = "ticket", subject = "Real Ticket", status = "open" },
                            { id = 202, result_type = "user", name = "Alice" },
                            { id = 303, result_type = "organization", name = "Corp" },
                        },
                        count = 3,
                    }),
                }, nil
            end, function()
                local sr, err = service.search_tickets("conn-1", { query = "status:open OR type:user" })
                test.is_nil(err)
                test.is_true(sr.success)
                test.eq(#sr.tickets, 1)
                test.eq(sr.tickets[1].id, "101")
                test.eq(sr.count, 1)
            end)

            with_mocks(cfg, function(_method, url)
                return {
                    status_code = 429,
                    url = url,
                    headers = { ["Retry-After"] = "inf" },
                    body = json.encode({ error = "Too many requests" }),
                }, nil
            end, function()
                local rl, err = service.list_tickets("conn-1", {})
                test.is_nil(err)
                test.is_false(rl.success)
                test.eq(rl.retry_after_ms, 1000)
            end)
        end)

        test.it("converts markdown safely: frontier <b>/<i> boundaries, literal \\1 stripping, safe href allowlist, and UTF-8 numeric entities", function()
            local html = [[
                <p>Caf&#233;&#160;guide&#8217;s note &#8212; hex &#x2014; ok.</p>
                <blockquote>quote text</blockquote><b>bold</b>
                <img src="x" alt="pic"/><button>Click</button><input type="text"/><i>em</i>
                <p>Literal ]] .. "\1" .. [[1]] .. "\1" .. [[ control bytes</p>
                <pre>code_block_value</pre>
                <p>Inline <code>&amp;lt;script&amp;gt;</code> and <code>a &amp;copy; b</code></p>
                <h1>Title &amp;lt;tag&amp;gt; &amp;copy;</h1>
                <blockquote>Quote &amp;lt;b&amp;gt; &amp;copy;</blockquote>
                <blockquote><p>Line 1</p><p>Line 2</p></blockquote>
                <p><a href="https://example.com">click](https://label-inject.test) [here</a>
                <a href="https://docs.acme.test/a">HTTPS</a>
                <a href="mailto:help@acme.test">Mail</a>
                <a href="/hc/articles/1">Rel</a>
                <a href="#sec1">Anchor</a>
                <a href="  javascript:alert(1)">BadJS</a>
                <a href="data:text/html;base64,PHNjcmlwdD4=">BadData</a>
                <a href="vbscript:msgbox(1)">BadVB</a>
                <a href="//evil.example/phish">ProtoRel</a>
                <a href="https://example.com/a) [fake](https://evil.test">ParenBreakout</a>
                <a href="https://example.com/has space">SpaceBreakout</a>
                <a href="https://example.com/a\">BackslashBreakout</a>
                <a href="https://example.com/a&amp;#41;[fake]&amp;#40;https://evil.test">DoubleDecodeInject</a>
                <a href="https://example.com/a&amp;#41;tail">DoubleDecodeParen</a>
                <a href="https://example.com/?a=1&amp;copy=1">QueryAmp</a></p>
            ]]
            local md = markdown.from_html(html)
            test.is_true(md:find("Café", 1, true) ~= nil, "missing UTF-8 é: " .. md)
            test.is_true(md:find("\194\160", 1, true) ~= nil, "missing UTF-8 NBSP")
            test.is_true(md:find("’", 1, true) ~= nil, "missing UTF-8 right single quote")
            test.is_true(md:find("—", 1, true) ~= nil, "missing UTF-8 em dash")
            test.is_true(md:find("> quote text", 1, true) ~= nil, "blockquote broken: " .. md)
            test.is_true(md:find("**bold**", 1, true) ~= nil, "bold broken: " .. md)
            test.is_true(md:find("_em_", 1, true) ~= nil, "italic broken: " .. md)
            test.is_true(md:find("**quote", 1, true) == nil, "blockquote mis-matched <b>: " .. md)
            test.is_true(md:find("_Click", 1, true) == nil, "img/button mis-matched <i>: " .. md)
            test.is_true(md:find("Literal 1 control bytes", 1, true) ~= nil, "literal \\1 expanded placeholder: " .. md)
            test.is_true(md:find("```\ncode_block_value\n```", 1, true) ~= nil, "pre block broken: " .. md)
            test.is_true(md:find("[HTTPS](https://docs.acme.test/a)", 1, true) ~= nil)
            test.is_true(md:find("[Mail](mailto:help@acme.test)", 1, true) ~= nil)
            test.is_true(md:find("[Rel](/hc/articles/1)", 1, true) ~= nil)
            test.is_true(md:find("[Anchor](#sec1)", 1, true) ~= nil)
            test.is_true(md:find("javascript:", 1, true) == nil)
            test.is_true(md:find("data:text/html", 1, true) == nil)
            test.is_true(md:find("vbscript:", 1, true) == nil)
            test.is_true(md:find("evil.example", 1, true) == nil)
            test.is_true(md:find("evil.test", 1, true) == nil, "parenthesis/double-decode breakout link was not rejected: " .. md)
            test.is_true(md:find("has space", 1, true) == nil, "whitespace link was not rejected: " .. md)
            test.is_true(md:find("ParenBreakout", 1, true) ~= nil)
            test.is_true(md:find("SpaceBreakout", 1, true) ~= nil)
            test.is_true(md:find("BackslashBreakout", 1, true) ~= nil)
            test.is_true(md:find("example.com/a\\", 1, true) == nil, "backslash href was not rejected: " .. md)
            test.is_true(md:find("DoubleDecodeInject", 1, true) ~= nil)
            test.is_true(md:find("[DoubleDecodeParen](https://example.com/a&#41;tail)", 1, true) ~= nil, "href was double-decoded into raw ): " .. md)
            test.is_true(md:find("[QueryAmp](https://example.com/?a=1&copy=1)", 1, true) ~= nil, "query string was corrupted: " .. md)
            test.is_true(md:find("`&lt;script&gt;`", 1, true) ~= nil, "inline code double-decoded <script>: " .. md)
            test.is_true(md:find("`a &copy; b`", 1, true) ~= nil, "inline code double-decoded &copy;: " .. md)
            test.is_true(md:find("# Title &lt;tag&gt; &copy;", 1, true) ~= nil, "heading double-decoded entities: " .. md)
            test.is_true(md:find("> Quote &lt;b&gt; &copy;", 1, true) ~= nil, "blockquote double-decoded entities: " .. md)
            test.is_true(md:find("> Line 1\n> Line 2", 1, true) ~= nil, "blockquote paragraphs squashed: " .. md)
            test.is_true(md:find("[click\\](https://label-inject.test) \\[here](https://example.com)", 1, true) ~= nil, "link label brackets not escaped: " .. md)
            test.is_true(md:find("BadJS", 1, true) ~= nil)
        end)

        test.it("sanitizes unsafe article html_url (javascript:/http://) to nil", function()
            local cfg = { subdomain = "acme", email = stub_email, api_token = stub_token, access_mode = "read_only" }
            with_mocks(cfg, function(_method, url)
                return {
                    status_code = 200,
                    url = url,
                    body = json.encode({
                        articles = {
                            { id = 4001, title = "XSS", body = "<p>Hi</p>", html_url = "javascript:alert(1)" },
                            { id = 4002, title = "PlainHTTP", body = "<p>Hi</p>", html_url = "http://acme.zendesk.com/hc/articles/4002" },
                            { id = 4003, title = "Good", body = "<p>Hi</p>", html_url = "https://acme.zendesk.com/hc/articles/4003" },
                        },
                        page = 1,
                        page_count = 1,
                    }),
                }, nil
            end, function()
                local hc, err = service.list_help_center_articles("conn-1", {})
                test.is_nil(err)
                test.is_true(hc.success)
                test.is_nil(hc.articles[1].html_url)
                test.is_nil(hc.articles[2].html_url)
                test.eq(hc.articles[3].html_url, "https://acme.zendesk.com/hc/articles/4003")
                test.eq(hc.page, 1)
                test.eq(hc.page_count, 1)
            end)

            -- Cursor mode via meta = { has_more, after_cursor }: returns next_cursor & does NOT fabricate page/page_count
            with_mocks(cfg, function(_method, url)
                return {
                    status_code = 200,
                    url = url,
                    body = json.encode({
                        articles = { { id = 4101, title = "Cursor Meta", body = "<p>Meta</p>" } },
                        meta = { has_more = true, after_cursor = "hc_meta_tok" },
                    }),
                }, nil
            end, function()
                local hc, err = service.list_help_center_articles("conn-1", { locale = "en-us" })
                test.is_nil(err)
                test.is_true(hc.success)
                test.is_true(hc.has_more)
                test.eq(hc.next_cursor, "hc_meta_tok")
                test.is_nil(hc.page)
                test.is_nil(hc.page_count)
            end)

            -- Cursor mode via page = { has_more = true } + links.next (and empty meta.after_cursor = ""): falls back to links.next & does NOT fabricate page/page_count
            with_mocks(cfg, function(_method, url)
                return {
                    status_code = 200,
                    url = url,
                    body = json.encode({
                        articles = { { id = 4102, title = "Cursor Links", body = "<p>Links</p>" } },
                        meta = { has_more = true, after_cursor = "   " },
                        page = { has_more = true },
                        links = { next = "https://acme.zendesk.com/api/v2/help_center/en-us/articles.json?page%5Bafter%5D=hc_links_tok%3D%3D&page%5Bsize%5D=50" },
                    }),
                }, nil
            end, function()
                local hc, err = service.list_help_center_articles("conn-1", { locale = "en-us" })
                test.is_nil(err)
                test.is_true(hc.success)
                test.is_true(hc.has_more)
                test.eq(hc.next_cursor, "hc_links_tok==")
                test.is_nil(hc.page)
                test.is_nil(hc.page_count)
            end)
        end)

        test.it("emits exact unquoted 64-bit JSON integer literals above 2^53-1, decodes unquoted int64 responses, and serializes empty tags={} as []", function()
            local big_id = "9007199254740993"
            local cfg = {
                subdomain = "acme",
                email = stub_email,
                api_token = stub_token,
                access_mode = "read_write",
                allowed_group_ids = big_id,
            }
            local captured_raw: { string } = {}
            with_mocks(cfg, function(method, url, opts)
                if method == "POST" and url == "https://acme.zendesk.com/api/v2/tickets.json" then
                    captured_raw[#captured_raw + 1] = opts.body
                    -- Unquoted 64-bit JSON integers in Zendesk response
                    return {
                        status_code = 201,
                        url = url,
                        body = '{"ticket":{"id":9007199254740999,"subject":"Big ID","group_id":9007199254740993}}',
                    }, nil
                elseif method == "GET" and url == "https://acme.zendesk.com/api/v2/tickets/101.json" then
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"ticket":{"id":101,"group_id":9007199254740993,"status":"open"}}',
                    }, nil
                elseif method == "PUT" and url == "https://acme.zendesk.com/api/v2/tickets/101.json" then
                    captured_raw[#captured_raw + 1] = opts.body
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"ticket":{"id":101,"group_id":9007199254740993,"tags":[]}}',
                    }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function()
                local res, err = service.create_ticket("conn-1", {
                    subject = "Big ID",
                    body = "Testing int64 precision",
                    group_id = big_id,
                    assignee_id = big_id,
                    requester_id = big_id,
                    organization_id = big_id,
                    tags = {},
                })
                test.is_nil(err)
                test.is_true(res.success)
                test.eq(res.ticket.id, "9007199254740999")
                test.eq(res.ticket.group_id, big_id)
                test.is_true(captured_raw[1]:find('"group_id":9007199254740993', 1, true) ~= nil, "group_id must be unquoted int64: " .. captured_raw[1])
                test.is_true(captured_raw[1]:find('"assignee_id":9007199254740993', 1, true) ~= nil, "assignee_id must be unquoted int64: " .. captured_raw[1])
                test.is_true(captured_raw[1]:find('"requester_id":9007199254740993', 1, true) ~= nil, "requester_id must be unquoted int64: " .. captured_raw[1])
                test.is_true(captured_raw[1]:find('"organization_id":9007199254740993', 1, true) ~= nil, "organization_id must be unquoted int64: " .. captured_raw[1])
                test.is_true(captured_raw[1]:find('"tags":[]', 1, true) ~= nil, "create_ticket empty tags must serialize as []: " .. captured_raw[1])
                test.is_true(captured_raw[1]:find('"tags":{}', 1, true) == nil, "create_ticket empty tags must not serialize as {}: " .. captured_raw[1])
                test.is_true(captured_raw[1]:find('"9007199254740993"', 1, true) == nil, "ID must not be quoted string: " .. captured_raw[1])
                test.is_true(captured_raw[1]:find("9007199254740992", 1, true) == nil, "float64 rounding occurred: " .. captured_raw[1])

                -- Regression: update_ticket({ ticket_id = "101", tags = {} }) sends "tags":[]
                local ures, uerr = service.update_ticket("conn-1", { ticket_id = "101", tags = {} })
                test.is_nil(uerr)
                test.is_true(ures.success)
                test.is_true(captured_raw[2]:find('"tags":[]', 1, true) ~= nil, "update_ticket empty tags must serialize as []: " .. captured_raw[2])
                test.is_true(captured_raw[2]:find('"tags":{}', 1, true) == nil, "update_ticket empty tags must not serialize as {}: " .. captured_raw[2])
            end)
        end)

        test.it("executes all 10 read operations cleanly and converts Help Center HTML to Markdown", function()
            local cfg = {
                subdomain = "acme",
                email = stub_email,
                api_token = stub_token,
                access_mode = "read_only",
            }
            with_mocks(cfg, function(method, url)
                test.eq(method, "GET")
                if url == "https://acme.zendesk.com/api/v2/users/me.json" then
                    return { status_code = 200, url = url, body = json.encode({ user = { id = 42, name = "Bot", email = stub_email, role = "agent" } }) }, nil
                elseif url:find("/api/v2/tickets.json", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            tickets = { { id = 101, subject = "Cannot sign in", status = "open", priority = "high", group_id = 1001, tags = { "sso" } } },
                            meta = { has_more = true, after_cursor = "cur_next_1" },
                        }),
                    }, nil
                elseif url == "https://acme.zendesk.com/api/v2/tickets/101.json" then
                    return { status_code = 200, url = url, body = json.encode({ ticket = { id = 101, subject = "Cannot sign in", status = "open", group_id = 1001 } }) }, nil
                elseif url:find("/api/v2/tickets/101/comments.json", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            comments = {
                                { id = 9001, author_id = 55, public = true, plain_body = "SSO returns 403" },
                                { id = 9002, author_id = 42, public = false, plain_body = "Checking IdP logs" },
                            },
                            meta = { has_more = false },
                        }),
                    }, nil
                elseif url:find("/api/v2/search.json", 1, true) then
                    test.is_true(url:find("type%3Aticket", 1, true) ~= nil)
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            results = { { id = 101, result_type = "ticket", subject = "Cannot sign in", status = "open", group_id = 1001 } },
                            count = 1,
                        }),
                    }, nil
                elseif url:find("/api/v2/users.json", 1, true) then
                    return { status_code = 200, url = url, body = json.encode({ users = { { id = 55, name = "Alice", email = "alice@customer.test", role = "end-user" } }, meta = { has_more = false } }) }, nil
                elseif url:find("/api/v2/organizations.json", 1, true) then
                    return { status_code = 200, url = url, body = json.encode({ organizations = { { id = 77, name = "Customer Corp", domain_names = { "customer.test" } } }, meta = { has_more = false } }) }, nil
                elseif url:find("/api/v2/groups.json", 1, true) then
                    return { status_code = 200, url = url, body = json.encode({ groups = { { id = 1001, name = "Tier 1" } }, meta = { has_more = false } }) }, nil
                elseif url:find("/api/v2/help_center/en-us/articles.json", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            articles = {
                                {
                                    id = 3001,
                                    title = "Resetting SSO",
                                    locale = "en-us",
                                    body = "<h2>Steps</h2><p>Go to <strong>Settings</strong>.</p><script>alert(1)</script>",
                                    html_url = "https://acme.zendesk.com/hc/en-us/articles/3001",
                                    draft = false,
                                    updated_at = "2026-10-01T10:00:00Z",
                                },
                            },
                            count = 1,
                            page = 1,
                            page_count = 1,
                        }),
                    }, nil
                elseif url == "https://acme.zendesk.com/api/v2/tickets/101/metrics.json" then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            ticket_metric = {
                                id = 8001,
                                ticket_id = 101,
                                reopens = 0,
                                replies = 2,
                                reply_time_in_minutes = { calendar = 14, business = 14 },
                            },
                        }),
                    }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function()
                local me, e1 = service.get_me("conn-1")
                test.is_nil(e1)
                test.eq(me.user.id, "42")

                local lt, e2 = service.list_tickets("conn-1", { per_page = 10 })
                test.is_nil(e2)
                test.eq(lt.tickets[1].id, "101")
                test.eq(lt.next_cursor, "cur_next_1")
                test.is_true(lt.has_more)

                local gt, e3 = service.get_ticket("conn-1", { ticket_id = "101" })
                test.is_nil(e3)
                test.eq(gt.ticket.subject, "Cannot sign in")

                local cm, e4 = service.list_ticket_comments("conn-1", { ticket_id = 101 })
                test.is_nil(e4)
                test.eq(#cm.comments, 2)
                test.is_true(cm.comments[1].public)
                test.is_false(cm.comments[2].public)
            end)

            -- Cursor-paginated list_ticket_comments MUST emit sort=created_at / sort=-created_at (never offset sort_order=)
            local seen_comment_urls: { string } = {}
            with_mocks(cfg, function(_method, url)
                seen_comment_urls[#seen_comment_urls + 1] = url
                return {
                    status_code = 200,
                    url = url,
                    body = json.encode({
                        comments = { { id = 1, body = "Hi", public = true } },
                        meta = { has_more = false },
                    }),
                }, nil
            end, function()
                local ca, ea = service.list_ticket_comments("conn-1", { ticket_id = "101", sort_order = "asc" })
                test.is_nil(ea)
                test.is_true(ca.success)
                local cd, ed = service.list_ticket_comments("conn-1", { ticket_id = "101", sort_order = "desc" })
                test.is_nil(ed)
                test.is_true(cd.success)
                test.is_true(seen_comment_urls[1]:find("sort=created_at", 1, true) ~= nil, "expected sort=created_at: " .. seen_comment_urls[1])
                test.is_true(seen_comment_urls[1]:find("sort_order=", 1, true) == nil, "must not send sort_order=: " .. seen_comment_urls[1])
                test.is_true(seen_comment_urls[2]:find("sort=-created_at", 1, true) ~= nil, "expected sort=-created_at: " .. seen_comment_urls[2])
                test.is_true(seen_comment_urls[2]:find("sort_order=", 1, true) == nil, "must not send sort_order=: " .. seen_comment_urls[2])
            end)

            with_mocks(cfg, function(_method, url)
                if url:find("/api/v2/search.json", 1, true) then
                    test.is_true(url:find("type%3Aticket", 1, true) ~= nil)
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            results = { { id = 101, result_type = "ticket", subject = "Cannot sign in", status = "open", group_id = 1001 } },
                            count = 1,
                        }),
                    }, nil
                elseif url:find("/api/v2/users.json", 1, true) then
                    return { status_code = 200, url = url, body = json.encode({ users = { { id = 55, name = "Alice", email = "alice@customer.test", role = "end-user" } }, meta = { has_more = false } }) }, nil
                elseif url:find("/api/v2/organizations.json", 1, true) then
                    return { status_code = 200, url = url, body = json.encode({ organizations = { { id = 77, name = "Customer Corp", domain_names = { "customer.test" } } }, meta = { has_more = false } }) }, nil
                elseif url:find("/api/v2/groups.json", 1, true) then
                    return { status_code = 200, url = url, body = json.encode({ groups = { { id = 1001, name = "Tier 1" } }, meta = { has_more = false } }) }, nil
                elseif url:find("/api/v2/help_center/en-us/articles.json", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            articles = {
                                {
                                    id = 3001,
                                    title = "Resetting SSO",
                                    locale = "en-us",
                                    body = "<h2>Steps</h2><p>Go to <strong>Settings</strong>.</p><script>alert(1)</script>",
                                    html_url = "https://acme.zendesk.com/hc/en-us/articles/3001",
                                    draft = false,
                                    updated_at = "2026-10-01T10:00:00Z",
                                },
                            },
                            count = 1,
                            page = 1,
                            page_count = 1,
                        }),
                    }, nil
                elseif url == "https://acme.zendesk.com/api/v2/tickets/101/metrics.json" then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            ticket_metric = {
                                id = 8001,
                                ticket_id = 101,
                                reopens = 0,
                                replies = 2,
                                reply_time_in_minutes = { calendar = 14, business = 14 },
                            },
                        }),
                    }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function()

                local sr, e5 = service.search_tickets("conn-1", { query = "status:open priority:high" })
                test.is_nil(e5)
                test.eq(sr.count, 1)

                local us, e6 = service.list_users("conn-1", { role = "end-user" })
                test.is_nil(e6)
                test.eq(us.users[1].name, "Alice")

                local og, e7 = service.list_organizations("conn-1", {})
                test.is_nil(e7)
                test.eq(og.organizations[1].name, "Customer Corp")

                local gr, e8 = service.list_groups("conn-1", {})
                test.is_nil(e8)
                test.eq(gr.groups[1].id, "1001")

                local hc, e9 = service.list_help_center_articles("conn-1", { locale = "en-us" })
                test.is_nil(e9)
                test.eq(hc.articles[1].title, "Resetting SSO")
                test.is_true(hc.articles[1].body_markdown:find("## Steps", 1, true) ~= nil)
                test.is_true(hc.articles[1].body_markdown:find("**Settings**", 1, true) ~= nil)
                test.is_true(hc.articles[1].body_markdown:find("alert(1)", 1, true) == nil)

                local mt, e10 = service.get_ticket_metrics("conn-1", { ticket_id = "101" })
                test.is_nil(e10)
                test.eq(mt.metrics.replies, 2)
                test.eq(mt.metrics.reply_time_in_minutes.calendar, 14)
            end)
        end)

        test.it("refuses all 4 write operations with PERMISSION_DENIED on read_only connections without calling HTTP", function()
            for _, mode in ipairs({ "read_only", nil }) do
                local cfg = {
                    subdomain = "acme",
                    email = stub_email,
                    api_token = stub_token,
                    access_mode = mode,
                    allow_public_replies = true,
                }
                local called = false
                with_mocks(cfg, function(_method, url)
                    called = true
                    return { status_code = 200, url = url, body = "{}" }, nil
                end, function()
                    local r1, e1 = service.create_ticket("conn-1", { subject = "S", body = "B" })
                    test.is_nil(r1)
                    test.eq(e1:kind(), errors.PERMISSION_DENIED)

                    local r2, e2 = service.add_internal_note("conn-1", { ticket_id = "101", body = "note" })
                    test.is_nil(r2)
                    test.eq(e2:kind(), errors.PERMISSION_DENIED)

                    local r3, e3 = service.post_public_reply("conn-1", { ticket_id = "101", body = "hi", confirm = true })
                    test.is_nil(r3)
                    test.eq(e3:kind(), errors.PERMISSION_DENIED)

                    local r4, e4 = service.update_ticket("conn-1", { ticket_id = "101", status = "pending" })
                    test.is_nil(r4)
                    test.eq(e4:kind(), errors.PERMISSION_DENIED)

                    test.is_false(called)
                end)
            end
        end)

        test.it("strictly gates public replies on allow_public_replies=true AND confirm=true", function()
            local cfg_no_pub = {
                subdomain = "acme",
                email = stub_email,
                api_token = stub_token,
                access_mode = "read_write",
                allow_public_replies = false,
            }
            local http_called = false
            with_mocks(cfg_no_pub, function(_method, url)
                http_called = true
                return { status_code = 200, url = url, body = "{}" }, nil
            end, function()
                local r1, e1 = service.post_public_reply("conn-1", { ticket_id = "101", body = "Hello customer", confirm = true })
                test.is_nil(r1)
                test.eq(e1:kind(), errors.PERMISSION_DENIED)
                test.is_true(tostring(e1):find("allow_public_replies", 1, true) ~= nil)

                local r2, e2 = service.create_ticket("conn-1", { subject = "S", body = "B", public = true })
                test.is_nil(r2)
                test.eq(e2:kind(), errors.PERMISSION_DENIED)

                test.is_false(http_called)
            end)

            local cfg_pub = {
                subdomain = "acme",
                email = stub_email,
                api_token = stub_token,
                access_mode = "read_write",
                allow_public_replies = true,
            }
            with_mocks(cfg_pub, function(method, url, opts)
                test.eq(method, "PUT")
                test.eq(url, "https://acme.zendesk.com/api/v2/tickets/101.json")
                local payload = json.decode(opts.body)
                test.is_true(payload.ticket.comment.public)
                test.eq(payload.ticket.status, "pending")
                return { status_code = 200, url = url, body = json.encode({ ticket = { id = 101, status = "pending" } }) }, nil
            end, function()
                local r_no_confirm, e_nc = service.post_public_reply("conn-1", { ticket_id = "101", body = "Hello", confirm = false })
                test.is_nil(r_no_confirm)
                test.eq(e_nc:kind(), errors.INVALID)

                local r_ok, e_ok = service.post_public_reply("conn-1", {
                    ticket_id = "101",
                    body = "Hello customer",
                    status = "pending",
                    confirm = true,
                })
                test.is_nil(e_ok)
                test.is_true(r_ok.success)
                test.is_true(r_ok.public)
            end)
        end)

        test.it("enforces allowed_group_ids on ALL read and write paths", function()
            local cfg = {
                subdomain = "acme",
                email = stub_email,
                api_token = stub_token,
                access_mode = "read_write",
                allow_public_replies = true,
                allowed_group_ids = "1001,1002",
            }
            local put_bodies: { any } = {}
            with_mocks(cfg, function(method, url, opts)
                if method == "GET" and url:find("/api/v2/tickets.json", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            tickets = {
                                { id = 101, subject = "Allowed", group_id = 1001 },
                                { id = 202, subject = "Disallowed", group_id = 9999 },
                            },
                            meta = { has_more = false },
                        }),
                    }, nil
                elseif method == "GET" and url:find("/api/v2/search.json", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            results = {
                                { id = 101, result_type = "ticket", subject = "Allowed", group_id = 1001 },
                                { id = 202, result_type = "ticket", subject = "Disallowed", group_id = 9999 },
                            },
                            count = 2,
                        }),
                    }, nil
                elseif method == "GET" and url:find("/api/v2/groups.json", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            groups = {
                                { id = 1001, name = "Tier 1" },
                                { id = 9999, name = "Executive" },
                            },
                        }),
                    }, nil
                elseif method == "GET" and url == "https://acme.zendesk.com/api/v2/tickets/101.json" then
                    return { status_code = 200, url = url, body = json.encode({ ticket = { id = 101, group_id = 1001, status = "open" } }) }, nil
                elseif method == "GET" and url == "https://acme.zendesk.com/api/v2/tickets/202.json" then
                    return { status_code = 200, url = url, body = json.encode({ ticket = { id = 202, group_id = 9999, status = "open" } }) }, nil
                elseif method == "POST" and url == "https://acme.zendesk.com/api/v2/tickets.json" then
                    local decoded = json.decode(opts.body)
                    test.is_false(decoded.ticket.comment.public)
                    return { status_code = 201, url = url, body = json.encode({ ticket = { id = 303, subject = decoded.ticket.subject, group_id = decoded.ticket.group_id } }) }, nil
                elseif method == "PUT" and url == "https://acme.zendesk.com/api/v2/tickets/101.json" then
                    put_bodies[#put_bodies + 1] = json.decode(opts.body)
                    return { status_code = 200, url = url, body = json.encode({ ticket = { id = 101, group_id = 1002, status = "pending" } }) }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function(seen_access)
                local lt, lte = service.list_tickets("conn-1", {})
                test.is_nil(lte)
                test.eq(#lt.tickets, 1)
                test.eq(lt.tickets[1].id, "101")

                local sr, sre = service.search_tickets("conn-1", { query = "status:open" })
                test.is_nil(sre)
                test.eq(#sr.tickets, 1)
                test.eq(sr.count, 1)

                local lg, lge = service.list_groups("conn-1", {})
                test.is_nil(lge)
                test.eq(#lg.groups, 1)
                test.eq(lg.groups[1].id, "1001")

                local gt_bad, gte_bad = service.get_ticket("conn-1", { ticket_id = "202" })
                test.is_nil(gt_bad)
                test.eq(gte_bad:kind(), errors.PERMISSION_DENIED)

                local cm_bad, cme_bad = service.list_ticket_comments("conn-1", { ticket_id = "202" })
                test.is_nil(cm_bad)
                test.eq(cme_bad:kind(), errors.PERMISSION_DENIED)

                local mt_bad, mte_bad = service.get_ticket_metrics("conn-1", { ticket_id = "202" })
                test.is_nil(mt_bad)
                test.eq(mte_bad:kind(), errors.PERMISSION_DENIED)

                local c1, ce1 = service.create_ticket("conn-1", { subject = "No group", body = "Body" })
                test.is_nil(c1)
                test.eq(ce1:kind(), errors.PERMISSION_DENIED)

                local c2, ce2 = service.create_ticket("conn-1", { subject = "Bad group", body = "Body", group_id = "9999" })
                test.is_nil(c2)
                test.eq(ce2:kind(), errors.PERMISSION_DENIED)

                local c3, ce3 = service.create_ticket("conn-1", { subject = "Allowed", body = "Body", group_id = "1001", tags = { "triage" } })
                test.is_nil(ce3)
                test.is_true(c3.success)
                test.eq(c3.ticket.id, "303")

                local n_bad, ne_bad = service.add_internal_note("conn-1", { ticket_id = "202", body = "Private note" })
                test.is_nil(n_bad)
                test.eq(ne_bad:kind(), errors.PERMISSION_DENIED)

                local n_ok, ne_ok = service.add_internal_note("conn-1", { ticket_id = "101", body = "Private note" })
                test.is_nil(ne_ok)
                test.is_true(n_ok.success)
                test.is_false(n_ok.public)
                test.is_false(put_bodies[1].ticket.comment.public)

                local u_bad, ue_bad = service.update_ticket("conn-1", { ticket_id = "101", group_id = "9999" })
                test.is_nil(u_bad)
                test.eq(ue_bad:kind(), errors.PERMISSION_DENIED)

                local u_ok, ue_ok = service.update_ticket("conn-1", { ticket_id = "101", group_id = "1002", status = "pending", priority = "high" })
                test.is_nil(ue_ok)
                test.is_true(u_ok.success)

                local p_bad, pe_bad = service.post_public_reply("conn-1", { ticket_id = "202", body = "Hi", confirm = true })
                test.is_nil(p_bad)
                test.eq(pe_bad:kind(), errors.PERMISSION_DENIED)

                local saw_write = false
                for _, m in ipairs(seen_access) do
                    if m == service._component.ACCESS.WRITE then saw_write = true end
                end
                test.is_true(saw_write)
            end)
        end)

        test.it("redacts upstream 5xx bodies completely and redacts Basic Auth tokens on 4xx/transport errors", function()
            local cfg = {
                subdomain = "acme",
                email = stub_email,
                api_token = stub_token,
                access_mode = "read_only",
            }
            with_mocks(cfg, function(_method, url)
                if url == "https://acme.zendesk.com/api/v2/tickets/500.json" then
                    return { status_code = 502, url = url, body = "<html>Internal stack trace secret_internal_sql_dsn " .. expected_auth .. "</html>" }, nil
                elseif url == "https://acme.zendesk.com/api/v2/tickets/401.json" then
                    return { status_code = 401, url = url, body = json.encode({ error = "Couldn't authenticate " .. expected_auth .. " token=" .. stub_token }) }, nil
                elseif url == "https://acme.zendesk.com/api/v2/tickets/503.json" then
                    return nil, errors.new({ kind = errors.UNAVAILABLE, message = "dial failed with " .. expected_auth })
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected" })
            end, function()
                local r500, e500 = service.get_ticket("conn-1", { ticket_id = "500" })
                test.is_nil(e500)
                test.is_false(r500.success)
                test.eq(r500.status_code, 502)
                test.eq(r500.details, "[REDACTED]")
                test.is_true(tostring(r500.error):find("secret_internal_sql_dsn", 1, true) == nil)
                test.is_true(tostring(r500.error):find(stub_token, 1, true) == nil)

                local r401, e401 = service.get_ticket("conn-1", { ticket_id = "401" })
                test.is_nil(e401)
                test.is_false(r401.success)
                test.is_true(tostring(r401.error):find(stub_token, 1, true) == nil)
                test.is_true(tostring(r401.details):find(stub_token, 1, true) == nil)
                test.is_true(tostring(r401.details):find("[REDACTED]", 1, true) ~= nil)

                local r_err, t_err = service.get_ticket("conn-1", { ticket_id = "503" })
                test.is_nil(r_err)
                test.not_nil(t_err)
                test.is_true(tostring(t_err):find(stub_token, 1, true) == nil)
                test.is_true(tostring(t_err):find("Basic [REDACTED]", 1, true) ~= nil)
            end)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
