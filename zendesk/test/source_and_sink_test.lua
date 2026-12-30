-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Tests for kickside.data:pullable sources (incremental cursor tickets & KB10
-- help_center_articles), complete reconcile pull_tickets_keys, live
-- contract.open("kickside.data:pullable") / writable invocation, ambient
-- component_id precedence & mismatch rejection, fixed-width UTC RFC3339
-- normalization, strict '<' watermark, filtered-only pass_max advancement,
-- fail-closed missing/non-advancing cursor rejection, tombstone exclusion in
-- pull_keys, html_url sanitization, and ticket_note_sink (writable_sink.origin,
-- required sink_op, item-scoped 404, private-only invariant).

local test = require("test")
local contract = require("contract")
local json = require("json")
local registry = require("registry")
local uuid = require("uuid")
local component = require("component")
local api = require("api")
local service = require("service")
local pull_core = require("pull_core")
local ticket_note_sink = require("ticket_note_sink")

local function with_mocks(cfg: any, http_fn: (string, string, any) -> (any?, error?), fn: () -> ())
    local orig_cmp = service._component
    local orig_http = api._http
    service._component = {
        ACCESS = orig_cmp.ACCESS,
        get_runtime_context = function()
            return cfg, nil
        end,
    }
    api._http = { request = http_fn }
    local ok, err = pcall(fn)
    service._component = orig_cmp
    api._http = orig_http
    if not ok then error(err) end
end

local function define_tests()
    local read_cfg = {
        subdomain = "acme",
        email = "bot@acme.com",
        api_token = "zd_source_sink_token_1234",
        access_mode = "read_only",
        allow_public_replies = false,
    }

    test.describe("zendesk automation sources and ticket_note_sink", function()
        test.it("declares automation ports with canonical classes, picker schemas, and matching output_schema", function()
            local tickets_binding = assert(registry.get("kickside.zendesk.source:tickets_source"))
            test.eq(tickets_binding.meta.provider, "zendesk")
            test.eq(tickets_binding.meta.group, "Support")
            test.eq(tickets_binding.meta.class[1], "kickside.issues")

            local tickets_port = assert(registry.get("kickside.zendesk.source:tickets"))
            test.eq(tickets_port.meta.type, "kickside.automation.port")
            test.eq(tickets_port.data.binding, "kickside.zendesk.source:tickets_source")
            test.eq(tickets_port.data.reconcile.pull_keys, "kickside.zendesk.source:pull_tickets_keys")

            local hc_binding = assert(registry.get("kickside.zendesk.source:help_center_articles_source"))
            test.eq(hc_binding.meta.provider, "zendesk")
            test.eq(hc_binding.meta.class[1], "kickside.docs")

            local hc_port = assert(registry.get("kickside.zendesk.source:help_center_articles"))
            test.eq(hc_port.meta.type, "kickside.automation.port")
            test.eq(hc_port.data.binding, "kickside.zendesk.source:help_center_articles_source")

            local sink_binding = assert(registry.get("kickside.zendesk.sink:ticket_note_sink"))
            test.eq(sink_binding.meta.provider, "zendesk")
            test.eq(sink_binding.meta.group, "Support")

            local sink_port = assert(registry.get("kickside.zendesk.sink:ticket_note"))
            test.eq(sink_port.meta.type, "kickside.automation.port")
            test.eq(sink_port.data.binding, "kickside.zendesk.sink:ticket_note_sink")
        end)

        test.it("pull_tickets uses incremental/tickets/cursor.json with O(delta) cursor persistence, UTC normalization, and tombstone ops; pull_tickets_keys enumerates /tickets.json excluding tombstones", function()
            local scoped_cfg = {
                subdomain = "acme",
                email = "bot@acme.com",
                api_token = "zd_source_sink_token_1234",
                access_mode = "read_only",
                allowed_group_ids = "1001",
            }
            local seen_urls: { string } = {}
            with_mocks(scoped_cfg, function(_method, url)
                seen_urls[#seen_urls + 1] = url
                if url:find("/api/v2/incremental/tickets/cursor.json", 1, true) then
                    if url:find("cursor=inc_p2", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                tickets = {
                                    { id = 103, subject = "Earlier page 2", status = "open", group_id = 1001, updated_at = "2026-10-03T12:00:00Z" },
                                    { id = 104, subject = "Archived", status = "deleted", group_id = 1001, updated_at = "2026-10-04T00:00:00Z" },
                                },
                                after_cursor = "inc_end_tok",
                                end_of_stream = true,
                            }),
                        }, nil
                    elseif url:find("cursor=inc_end_tok", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                tickets = {
                                    { id = 105, subject = "Delta ticket", status = "open", group_id = 1001, updated_at = "2026-10-07T00:00:00Z" },
                                },
                                after_cursor = "inc_delta_tok",
                                end_of_stream = true,
                            }),
                        }, nil
                    end
                    -- Initial incremental poll must pass start_time
                    test.is_true(url:find("start_time=", 1, true) ~= nil, "initial incremental poll must send start_time: " .. url)
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            tickets = {
                                { id = 101, subject = "Old ticket", status = "open", group_id = 1001, updated_at = "2026-09-01T00:00:00Z" },
                                { id = 102, subject = "Newest on page 1", description = "API 500s", status = "open", priority = "urgent", group_id = 1001, updated_at = "2026-10-05T11:00:00.5+02:00" },
                                { id = 199, subject = "Forbidden group", status = "open", group_id = 9999, updated_at = "2026-10-06T09:00:00Z" },
                            },
                            after_cursor = "inc_p2",
                            end_of_stream = false,
                        }),
                    }, nil
                elseif url:find("/api/v2/tickets.json", 1, true) then
                    -- Reconcile key enumeration MUST sort by immutable id (never mutable updated_at)
                    test.is_true(url:find("sort=id", 1, true) ~= nil, "pull_tickets_keys must sort by immutable id: " .. url)
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            tickets = {
                                { id = 103, subject = "Active", status = "open", group_id = 1001, updated_at = "2026-10-03T12:00:00Z" },
                                { id = 104, subject = "Deleted", status = "deleted", group_id = 1001, updated_at = "2026-10-04T00:00:00Z" },
                            },
                            meta = { has_more = false },
                        }),
                    }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function()
                -- Mismatch between ambient component_id and config.connection_id -> invalid_config
                local mis, mis_err = pull_core.pull_tickets({
                    component_id = "conn-ambient",
                    config = { connection_id = "conn-other" },
                    limit = 2,
                })
                test.is_nil(mis_err)
                test.is_false(mis.success)
                test.eq(mis.error.code, "invalid_config")

                -- Requesting disallowed group_id -> permission_denied
                local dg, dg_err = pull_core.pull_tickets({
                    config = { connection_id = "conn-1", group_id = "9999" },
                    limit = 2,
                })
                test.is_nil(dg_err)
                test.is_false(dg.success)
                test.eq(dg.error.code, "permission_denied")

                -- Page 1 via incremental/tickets/cursor.json
                local p1, e1 = pull_core.pull_tickets({
                    config = { connection_id = "conn-1", backfill_since = "2026-10-01T00:00:00Z" },
                    limit = 3,
                })
                test.is_nil(e1)
                test.is_true(p1.success)
                test.is_true(p1.has_more)
                test.eq(#p1.items, 1)
                test.eq(p1.items[1].item_key, "zendesk:ticket:102")
                test.eq(p1.items[1].source_version, "2026-10-05T09:00:00.500000000Z")
                test.eq(p1.next_cursor.after_cursor, "inc_p2")
                test.eq(p1.next_cursor.pass_max, "2026-10-05T09:00:00.500000000Z")

                local tickets_port = assert(registry.get("kickside.zendesk.source:tickets"))
                local schema = json.decode(tickets_port.data.output_schema)
                for k, _ in pairs(p1.items[1].payload) do
                    test.not_nil(schema.properties[k], "undeclared ticket payload key: " .. tostring(k))
                end

                -- Page 2 finishes stream: persists after_cursor AND keeps Page 1's max hw
                local p2, e2 = pull_core.pull_tickets({
                    cursor = p1.next_cursor,
                    config = { connection_id = "conn-1", backfill_since = "2026-10-01T00:00:00Z" },
                    limit = 3,
                })
                test.is_nil(e2)
                test.is_true(p2.success)
                test.is_false(p2.has_more)
                test.eq(#p2.items, 2)
                test.eq(p2.items[2].op, "delete")
                test.is_nil(p2.items[2].payload)
                test.eq(p2.next_cursor.hw, "2026-10-05T09:00:00.500000000Z")
                test.eq(p2.next_cursor.after_cursor, "inc_end_tok")

                -- Next poll resumes straight from persisted after_cursor (O(delta))!
                local p3, e3 = pull_core.pull_tickets({
                    cursor = p2.next_cursor,
                    config = { connection_id = "conn-1", backfill_since = "2026-10-01T00:00:00Z" },
                    limit = 3,
                })
                test.is_nil(e3)
                test.is_true(p3.success)
                test.is_false(p3.has_more)
                test.eq(#p3.items, 1)
                test.eq(p3.items[1].item_key, "zendesk:ticket:105")
                test.eq(p3.next_cursor.after_cursor, "inc_delta_tok")

                -- pull_tickets_keys enumerates /api/v2/tickets.json and excludes deleted tombstone 104
                local kp, ke = pull_core.pull_tickets_keys({
                    cursor = { recent = true },
                    config = { connection_id = "conn-1", backfill_since = "2026-10-01T00:00:00Z" },
                    limit = 3,
                })
                test.is_nil(ke)
                test.is_true(kp.success)
                test.eq(#kp.keys, 1)
                test.eq(kp.keys[1].item_key, "zendesk:ticket:103")
            end)
        end)

        test.it("does not drop out-of-order updates or tombstones after persisted after_cursor and clamps initial start_time to <= now-60", function()
            local seen_start_time: number? = nil
            with_mocks(read_cfg, function(_method, url)
                if url:find("cursor=inc_end_tok", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            tickets = {
                                { id = 301, subject = "Out-of-order edit", status = "open", updated_at = "2026-10-02T00:00:00Z" },
                                { id = 302, subject = "Earlier tombstone", status = "deleted", updated_at = "2026-10-01T12:00:00Z" },
                            },
                            after_cursor = "inc_after_ooo",
                            end_of_stream = true,
                        }),
                    }, nil
                end
                local st = url:match("start_time=(%d+)")
                seen_start_time = tonumber(st)
                return {
                    status_code = 200,
                    url = url,
                    body = json.encode({
                        tickets = {},
                        after_cursor = "inc_clamped",
                        end_of_stream = true,
                    }),
                }, nil
            end, function()
                -- Resuming from persisted after_cursor with a higher hw MUST NOT drop earlier updated_at updates or tombstones
                local delta, derr = pull_core.pull_tickets({
                    cursor = {
                        hw = "2026-10-05T09:00:00.500000000Z",
                        after_cursor = "inc_end_tok",
                    },
                    config = { connection_id = "conn-1" },
                    limit = 10,
                })
                test.is_nil(derr)
                test.is_true(delta.success)
                test.eq(#delta.items, 2)
                test.eq(delta.items[1].item_key, "zendesk:ticket:301")
                test.eq(delta.items[1].op, "upsert")
                test.eq(delta.items[2].item_key, "zendesk:ticket:302")
                test.eq(delta.items[2].op, "delete")
                test.eq(delta.next_cursor.after_cursor, "inc_after_ooo")

                -- Initial cursor sync with backfill_since in the future / last 60s clamps start_time <= now - 60
                local p_future, ferr = pull_core.pull_tickets({
                    config = { connection_id = "conn-1", backfill_since = "2099-01-01T00:00:00Z" },
                    limit = 10,
                })
                test.is_nil(ferr)
                test.is_true(p_future.success)
                test.not_nil(seen_start_time)
                test.is_true((seen_start_time :: number) < 4070908800, "start_time must be clamped <= now - 60: " .. tostring(seen_start_time))
            end)
        end)

        test.it("uses strict '<' watermark, never advances pass_max from filtered-out rows, and fails closed on missing or non-advancing cursors", function()
            with_mocks(read_cfg, function(_method, url)
                if url:find("cursor=stuck_cur", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            tickets = {},
                            after_cursor = "stuck_cur",
                            end_of_stream = false,
                        }),
                    }, nil
                elseif url:find("cursor=missing_cur", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            tickets = {},
                            end_of_stream = false,
                        }),
                    }, nil
                elseif url:find("/api/v2/tickets.json", 1, true) then
                    -- Missing meta.after_cursor while meta.has_more=true -> must fail closed!
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            tickets = { { id = 201, subject = "Open", status = "open", updated_at = "2026-10-05T09:00:00Z" } },
                            meta = { has_more = true },
                        }),
                    }, nil
                end
                return {
                    status_code = 200,
                    url = url,
                    body = json.encode({
                        tickets = {
                            { id = 201, subject = "Same-second open", status = "open", updated_at = "2026-10-05T09:00:00Z" },
                            { id = 202, subject = "Newer closed", status = "closed", updated_at = "2026-10-09T12:00:00Z" },
                        },
                        after_cursor = "done_tok",
                        end_of_stream = true,
                    }),
                }, nil
            end, function()
                local page, err = pull_core.pull_tickets({
                    cursor = { hw = "2026-10-05T09:00:00.000000000Z" },
                    config = { connection_id = "conn-1", status = "open" },
                    limit = 10,
                })
                test.is_nil(err)
                test.is_true(page.success)
                test.eq(#page.items, 1)
                test.eq(page.items[1].item_key, "zendesk:ticket:201")
                test.eq(page.next_cursor.hw, "2026-10-05T09:00:00.000000000Z")

                -- Non-advancing incremental cursor -> retriable provider_error
                local stuck, serr = pull_core.pull_tickets({
                    cursor = { after_cursor = "stuck_cur" },
                    config = { connection_id = "conn-1" },
                    limit = 10,
                })
                test.is_nil(serr)
                test.is_false(stuck.success)
                test.eq(stuck.error.code, "provider_error")
                test.is_true(stuck.error.retriable)

                -- Missing after_cursor while end_of_stream=false -> retriable provider_error
                local miss, merr = pull_core.pull_tickets({
                    cursor = { after_cursor = "missing_cur" },
                    config = { connection_id = "conn-1" },
                    limit = 10,
                })
                test.is_nil(merr)
                test.is_false(miss.success)
                test.eq(miss.error.code, "provider_error")
                test.is_true(miss.error.retriable)

                -- Missing meta.after_cursor on pull_tickets_keys while has_more=true -> retriable provider_error
                local kmiss, kmerr = pull_core.pull_tickets_keys({
                    cursor = { recent = true },
                    config = { connection_id = "conn-1" },
                    limit = 10,
                })
                test.is_nil(kmerr)
                test.is_false(kmiss.success)
                test.eq(kmiss.error.code, "provider_error")
                test.is_true(kmiss.error.retriable)
            end)

            -- Malformed rows with empty/nil id are skipped across all 4 pull/pull_keys functions (never emit colliding empty item_key)
            with_mocks(read_cfg, function(_method, url)
                if url:find("/api/v2/incremental/tickets/cursor.json", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            tickets = {
                                { subject = "Missing ID", status = "open", updated_at = "2026-10-05T09:00:00Z" },
                                { id = "   ", subject = "Blank ID", status = "open", updated_at = "2026-10-05T09:00:00Z" },
                                { id = 401, subject = "Valid", status = "open", updated_at = "2026-10-05T09:00:00Z" },
                            },
                            after_cursor = "id_chk_tok",
                            end_of_stream = true,
                        }),
                    }, nil
                elseif url:find("/api/v2/tickets.json", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            tickets = {
                                { subject = "Missing ID", status = "open", updated_at = "2026-10-05T09:00:00Z" },
                                { id = 401, subject = "Valid", status = "open", updated_at = "2026-10-05T09:00:00Z" },
                            },
                            meta = { has_more = false },
                        }),
                    }, nil
                end
                return {
                    status_code = 200,
                    url = url,
                    body = json.encode({
                        articles = {
                            { title = "Missing ID", draft = false, updated_at = "2026-10-05T09:00:00Z" },
                            { id = "", title = "Empty ID", draft = false, updated_at = "2026-10-05T09:00:00Z" },
                            { id = 901, title = "Valid Article", draft = false, updated_at = "2026-10-05T09:00:00Z" },
                        },
                        meta = { has_more = false },
                    }),
                }, nil
            end, function()
                local tp, te = pull_core.pull_tickets({ config = { connection_id = "conn-1" }, limit = 10 })
                test.is_nil(te)
                test.is_true(tp.success)
                test.eq(#tp.items, 1)
                test.eq(tp.items[1].item_key, "zendesk:ticket:401")

                local tk, tke = pull_core.pull_tickets_keys({ cursor = { recent = true }, config = { connection_id = "conn-1" }, limit = 10 })
                test.is_nil(tke)
                test.is_true(tk.success)
                test.eq(#tk.keys, 1)
                test.eq(tk.keys[1].item_key, "zendesk:ticket:401")

                local ap, ae = pull_core.pull_help_center_articles({ config = { connection_id = "conn-1" }, limit = 10 })
                test.is_nil(ae)
                test.is_true(ap.success)
                test.eq(#ap.items, 1)
                test.eq(ap.items[1].item_key, "zendesk:article:901")

                local ak, ake = pull_core.pull_help_center_articles_keys({ config = { connection_id = "conn-1" }, limit = 10 })
                test.is_nil(ake)
                test.is_true(ak.success)
                test.eq(#ak.keys, 1)
                test.eq(ak.keys[1].item_key, "zendesk:article:901")
            end)
        end)

        test.it("lists archived, recently updated and filtered-out records for reconcile", function()
            local restricted = {
                subdomain = "acme",
                email = "bot@acme.com",
                api_token = "zd_keys_token_1234",
                access_mode = "read_only",
                allowed_group_ids = "1001",
            }
            with_mocks(restricted, function(_method, url)
                local body: any
                if url:find("/api/v2/incremental/tickets/cursor.json", 1, true) then
                    test.not_nil(url:find("start_time=0", 1, true))
                    body = {
                        tickets = {
                            { id = 1, status = "closed", group_id = 9999, updated_at = "2020-01-01T00:00:00Z" },
                            { id = 2, status = "deleted", group_id = 1001, updated_at = "2026-10-01T00:00:00Z" },
                        },
                        after_cursor = "exp_end",
                        end_of_stream = true,
                    }
                elseif url:find("/api/v2/tickets.json", 1, true) then
                    body = {
                        tickets = { { id = 3, status = "new", group_id = 9999, updated_at = "2026-10-05T09:00:00Z" } },
                        meta = { has_more = false },
                    }
                else
                    body = {
                        articles = { { id = 7, draft = true, updated_at = "2020-01-01T00:00:00Z" } },
                        meta = { has_more = false },
                    }
                end
                return { status_code = 200, url = url, body = json.encode(body) }, nil
            end, function()
                local config = {
                    connection_id = "conn-1",
                    group_id = "1001",
                    status = "open",
                    backfill_since = "2026-10-01T00:00:00Z",
                }
                local first = pull_core.pull_tickets_keys({ config = config, limit = 10 })
                test.eq(#first.keys, 1)
                test.eq(first.keys[1].item_key, "zendesk:ticket:1")
                test.is_true(first.has_more)
                local second = pull_core.pull_tickets_keys({ config = config, cursor = first.next_cursor, limit = 10 })
                test.eq(#second.keys, 1)
                test.eq(second.keys[1].item_key, "zendesk:ticket:3")
                test.is_false(second.has_more)

                local articles = pull_core.pull_help_center_articles_keys({
                    config = { connection_id = "conn-1", backfill_since = "2026-10-01T00:00:00Z" },
                    limit = 10,
                })
                test.eq(#articles.keys, 1)
            end)
        end)

        test.it("reports a write answered with an unreadable success as non-retryable", function()
            local conn = { subdomain = "acme", email = "agent@example.com", api_token = "tok_write_1234" }
            with_mocks(read_cfg, function(_method, url)
                return { status_code = 201, url = url, body = "" }, nil
            end, function()
                local write = api.create_ticket(conn, { subject = "s" })
                test.eq(write.retryable, false)
                local read = api.list_tickets(conn, {})
                test.eq(read.retryable, true)
            end)
        end)

        test.it("returns retry_after_ms=250 on empty has_more=true page and fails closed on empty/wrong-shape 200 during pull_keys", function()
            with_mocks(read_cfg, function(_method, url)
                return {
                    status_code = 200,
                    url = url,
                    body = json.encode({
                        tickets = {
                            { id = 101, subject = "Old", status = "closed", updated_at = "2025-01-01T00:00:00Z" },
                        },
                        after_cursor = "next_inc_cur",
                        end_of_stream = false,
                    }),
                }, nil
            end, function()
                local p, err = pull_core.pull_tickets({
                    config = { connection_id = "conn-1", backfill_since = "2026-10-01T00:00:00Z" },
                    limit = 10,
                })
                test.is_nil(err)
                test.is_true(p.success)
                test.is_true(p.has_more)
                test.eq(#p.items, 0)
                test.eq(p.retry_after_ms, 250)
            end)

            for _, raw_body in ipairs({ "", "<html>ok</html>", "{}", '{"tickets":{"bad":true}}' }) do
                with_mocks(read_cfg, function(_method, url)
                    return { status_code = 200, url = url, body = raw_body }, nil
                end, function()
                    local kp, ke = pull_core.pull_tickets_keys({
                        config = { connection_id = "conn-1" },
                        limit = 10,
                    })
                    test.is_nil(ke)
                    test.is_false(kp.success)
                    test.eq(kp.error.code, "provider_error")
                    test.is_true(kp.error.retriable)
                    test.is_nil(kp.keys)
                end)
            end
        end)

        test.it("pulls Help Center articles via descending cursor pagination (pass_max + early hw cutoff, multi-locale), reconciles keys via ascending created_at cursors, fails closed on bad cursors, and puts retry_after_ms inside DataError on 429", function()
            with_mocks(read_cfg, function(_method, url)
                -- Must NEVER hit offset page= or deprecated /incremental/articles.json
                test.is_true(url:find("/incremental/articles.json", 1, true) == nil, "must not use deprecated incremental articles endpoint: " .. url)
                test.is_true(url:find("[?&]page=", 1, false) == nil, "must use cursor pagination, not offset page=: " .. url)
                test.is_true(url:find("page%5Bsize%5D=", 1, true) ~= nil or url:find("page[size]=", 1, true) ~= nil, "must send page[size]: " .. url)

                if url:find("/api/v2/help_center/fr/articles.json", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            articles = {
                                {
                                    id = 601,
                                    title = "Démarrage",
                                    body = "<p>Bonjour</p>",
                                    locale = "fr",
                                    draft = false,
                                    updated_at = "2026-10-06T09:00:00Z",
                                },
                            },
                            meta = { has_more = false },
                        }),
                    }, nil
                elseif url:find("/api/v2/help_center/en-us/articles.json", 1, true) then
                    if url:find("sort_by=updated_at", 1, true) and url:find("sort_order=desc", 1, true) then
                        if url:find("hc_desc_p2", 1, true) then
                            -- Page 2 has one article right at hw (kept via >=) and one strictly older (triggers early stop!)
                            return {
                                status_code = 200,
                                url = url,
                                body = json.encode({
                                    articles = {
                                        {
                                            id = 502,
                                            title = "API Rate Limits",
                                            body = "<p>Use <a href=\"https://docs.acme.test/limits\">backoff</a>.</p>",
                                            locale = "en-us",
                                            draft = false,
                                            html_url = "javascript:alert(1)",
                                            updated_at = "2026-10-04T12:00:00Z",
                                        },
                                        {
                                            id = 500,
                                            title = "Already Synced Old Article",
                                            body = "<p>Old</p>",
                                            locale = "en-us",
                                            draft = false,
                                            updated_at = "2026-10-01T00:00:00Z",
                                        },
                                    },
                                    meta = { has_more = true, after_cursor = "hc_desc_p3" },
                                }),
                            }, nil
                        end
                        -- Page 1: newest first (draft skipped and does NOT advance pass_max)
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                articles = {
                                    { id = 599, title = "Draft Guide", body = "<p>WIP</p>", draft = true, updated_at = "2026-10-09T08:00:00Z" },
                                    {
                                        id = 503,
                                        title = "Getting Started",
                                        body = "<h1>Welcome</h1><p>Click <b>Connect</b>.</p><style>.x{}</style><script>bad()</script>",
                                        locale = "en-us",
                                        section_id = 88,
                                        draft = false,
                                        label_names = { "onboarding" },
                                        html_url = "https://acme.zendesk.com/hc/en-us/articles/503",
                                        updated_at = "2026-10-06T12:00:00Z",
                                    },
                                },
                                meta = { has_more = true, after_cursor = "hc_desc_p2" },
                            }),
                        }, nil
                    elseif url:find("sort_by=created_at", 1, true) and url:find("sort_order=asc", 1, true) then
                        if url:find("hc_keys_p2", 1, true) then
                            return {
                                status_code = 200,
                                url = url,
                                body = json.encode({
                                    articles = {
                                        { id = 503, title = "Getting Started", draft = false, updated_at = "2026-10-06T12:00:00Z" },
                                    },
                                    meta = { has_more = false },
                                }),
                            }, nil
                        end
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                articles = {
                                    { id = 599, title = "Draft Guide", draft = true, updated_at = "2026-10-09T08:00:00Z" },
                                    { id = 502, title = "API Rate Limits", draft = false, updated_at = "2026-10-04T12:00:00Z" },
                                },
                                page = { has_more = true },
                                links = { next = "https://acme.zendesk.com/api/v2/help_center/en-us/articles.json?page%5Bafter%5D=hc_keys_p2&page%5Bsize%5D=10" },
                            }),
                        }, nil
                    end
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function()
                -- Descending pass starting with committed_hw = 2026-10-04T12:00:00Z
                local p1, e1 = pull_core.pull_help_center_articles({
                    cursor = { hw = "2026-10-04T12:00:00.000000000Z" },
                    config = { connection_id = "conn-1", locale = "en-us" },
                    limit = 10,
                })
                test.is_nil(e1)
                test.is_true(p1.success)
                test.is_true(p1.has_more)
                test.eq(#p1.items, 1)
                local item = p1.items[1]
                test.eq(item.item_key, "zendesk:article:503")
                test.eq(item.source_version, "2026-10-06T12:00:00.000000000Z")
                test.eq(p1.next_cursor.after_cursor, "hc_desc_p2")
                test.eq(p1.next_cursor.hw, "2026-10-04T12:00:00.000000000Z")
                test.eq(p1.next_cursor.pass_max, "2026-10-06T12:00:00.000000000Z")
                test.eq(item.payload.content_type, "text/markdown")
                test.is_true(item.payload.content:find("# Getting Started", 1, true) ~= nil)
                test.is_true(item.payload.content:find("**Connect**", 1, true) ~= nil)
                test.is_true(item.payload.content:find("bad()", 1, true) == nil)
                test.is_true(item.payload.content:find("<p>", 1, true) == nil)

                local hc_port = assert(registry.get("kickside.zendesk.source:help_center_articles"))
                local schema = json.decode(hc_port.data.output_schema)
                for k, _ in pairs(item.payload) do
                    test.not_nil(schema.properties[k], "undeclared article payload key: " .. tostring(k))
                end

                -- Page 2 hits article 502 (at hw, kept) and article 500 (< hw) -> stops early, promotes hw = pass_max, clears after_cursor & pass_max!
                local p2, e2 = pull_core.pull_help_center_articles({
                    cursor = p1.next_cursor,
                    config = { connection_id = "conn-1", locale = "en-us" },
                    limit = 10,
                })
                test.is_nil(e2)
                test.is_true(p2.success)
                test.is_false(p2.has_more)
                test.eq(#p2.items, 1)
                test.eq(p2.items[1].item_key, "zendesk:article:502")
                test.is_nil(p2.items[1].payload.source_url)
                test.is_true(p2.items[1].payload.content:find("[backoff](https://docs.acme.test/limits)", 1, true) ~= nil)
                test.eq(p2.next_cursor.hw, "2026-10-06T12:00:00.000000000Z")
                test.is_nil(p2.next_cursor.after_cursor)
                test.is_nil(p2.next_cursor.pass_max)

                -- Non-source locale config.locale="fr" hits /api/v2/help_center/fr/articles.json
                local pfr, efr = pull_core.pull_help_center_articles({
                    config = { connection_id = "conn-1", locale = "fr" },
                    limit = 10,
                })
                test.is_nil(efr)
                test.is_true(pfr.success)
                test.is_false(pfr.has_more)
                test.eq(#pfr.items, 1)
                test.eq(pfr.items[1].item_key, "zendesk:article:601")
                test.eq(pfr.items[1].payload.locale, "fr")

                -- Cursor-paginated pull_help_center_articles_keys (sort_by=created_at&sort_order=asc)
                -- supports links.next fallback + zero hw watermark filtering/leakage
                local k1, ke1 = pull_core.pull_help_center_articles_keys({
                    cursor = { hw = "2099-01-01T00:00:00Z" },
                    config = { connection_id = "conn-1", locale = "en-us" },
                    limit = 10,
                })
                test.is_nil(ke1)
                test.is_true(k1.success)
                test.is_true(k1.has_more)
                test.eq(#k1.keys, 2)
                test.eq(k1.keys[2].item_key, "zendesk:article:502")
                test.eq(k1.next_cursor.after, "hc_keys_p2")
                test.is_nil(k1.next_cursor.hw)
                test.is_nil(k1.next_cursor.pass_max)

                local k2, ke2 = pull_core.pull_help_center_articles_keys({
                    cursor = k1.next_cursor,
                    config = { connection_id = "conn-1", locale = "en-us" },
                    limit = 10,
                })
                test.is_nil(ke2)
                test.is_true(k2.success)
                test.is_false(k2.has_more)
                test.eq(#k2.keys, 1)
                test.eq(k2.keys[1].item_key, "zendesk:article:503")
                test.is_nil(k2.next_cursor.hw)
                test.is_nil(k2.next_cursor.after)
            end)

            -- Fail-closed on missing after_cursor while has_more=true (both pull_help_center_articles and pull_help_center_articles_keys)
            with_mocks(read_cfg, function(_method, url)
                return {
                    status_code = 200,
                    url = url,
                    body = json.encode({
                        articles = { { id = 501, title = "A", draft = false } },
                        meta = { has_more = true },
                    }),
                }, nil
            end, function()
                local bad_art, bae = pull_core.pull_help_center_articles({ config = { connection_id = "conn-1" }, limit = 10 })
                test.is_nil(bae)
                test.is_false(bad_art.success)
                test.eq(bad_art.error.code, "provider_error")
                test.is_true(bad_art.error.retriable)

                local bad_keys, bke = pull_core.pull_help_center_articles_keys({ config = { connection_id = "conn-1" }, limit = 10 })
                test.is_nil(bke)
                test.is_false(bad_keys.success)
                test.eq(bad_keys.error.code, "provider_error")
                test.is_true(bad_keys.error.retriable)
            end)

            -- Fail-closed on non-advancing after_cursor (both pull_help_center_articles and pull_help_center_articles_keys)
            with_mocks(read_cfg, function(_method, url)
                return {
                    status_code = 200,
                    url = url,
                    body = json.encode({
                        articles = { { id = 501, title = "A", draft = false } },
                        meta = { has_more = true, after_cursor = "stuck_hc_cur" },
                    }),
                }, nil
            end, function()
                local stuck_art, sae = pull_core.pull_help_center_articles({
                    cursor = { after_cursor = "stuck_hc_cur" },
                    config = { connection_id = "conn-1" },
                    limit = 10,
                })
                test.is_nil(sae)
                test.is_false(stuck_art.success)
                test.eq(stuck_art.error.code, "provider_error")
                test.is_true(stuck_art.error.retriable)

                local stuck_keys, ske = pull_core.pull_help_center_articles_keys({
                    cursor = { after = "stuck_hc_cur" },
                    config = { connection_id = "conn-1" },
                    limit = 10,
                })
                test.is_nil(ske)
                test.is_false(stuck_keys.success)
                test.eq(stuck_keys.error.code, "provider_error")
                test.is_true(stuck_keys.error.retriable)
            end)

            with_mocks(read_cfg, function(_method, url)
                return { status_code = 429, url = url, headers = { ["Retry-After"] = "5" }, body = json.encode({ error = "rate limited" }) }, nil
            end, function()
                local rl, rl_err = pull_core.pull_help_center_articles({
                    config = { connection_id = "conn-1" },
                    limit = 10,
                })
                test.is_nil(rl_err)
                test.is_false(rl.success)
                test.eq(rl.error.code, "rate_limited")
                test.is_true(rl.error.retriable)
                test.eq(rl.error.retry_after_ms, 5000)
                test.is_nil(rl.items)
                test.is_nil(rl.next_cursor)
                test.is_nil(rl.has_more)
            end)
        end)

        test.it("opens live kickside.data:pullable and kickside.data:writable contracts and enforces origin, sink_op, mismatch, and read_only invariants", function()
            local owner_id = uuid.v4()
            local svc = assert(component.get_service())
            local reg = svc:register({
                component_id = owner_id,
                impl_id = "kickside.zendesk.connection:connection",
                meta = { class = "connection", provider = "zendesk", title = "Live Pullable Zendesk" },
                private_context = {
                    subdomain = "acme",
                    email = "bot@acme.com",
                    api_token = "zd_live_pullable_token",
                    access_mode = "read_only",
                    allow_public_replies = false,
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            local pull_def = assert(contract.get("kickside.data:pullable"))
            local t_inst, t_err = pull_def:open("kickside.zendesk.source:tickets_source", { component_id = owner_id })
            test.is_nil(t_err)
            local mis_res, mis_err = t_inst:pull({ cursor = nil, config = { connection_id = "other-conn-id" }, limit = 10 })
            test.is_nil(mis_err)
            test.is_false(mis_res.success)
            test.eq(mis_res.error.code, "invalid_config")

            local write_def = assert(contract.get("kickside.data:writable"))
            local w_inst, w_err = write_def:open("kickside.zendesk.sink:ticket_note_sink", {})
            test.is_nil(w_err)
            local _, ro_err = w_inst:write({
                origin = "auto-triage-1",
                automation_ref = { kind = "automation", id = "auto-triage-1", revision = 1 },
                sink_op = "upsert",
                idempotency_key = "idem-live-1",
                config = { connection_id = owner_id },
                input = { ticket_id = "777", body = "Private triage note" },
            })
            test.not_nil(ro_err)
            test.is_true(errors.is(ro_err, errors.PERMISSION_DENIED))
        end)

        test.it("ticket_note_sink enforces origin/automation_ref, required sink_op, item-scoped 404, ambient mismatch, allowed_group_ids, and private-only notes", function()
            local rw_cfg = {
                subdomain = "acme",
                email = "bot@acme.com",
                api_token = "zd_sink_token_1234",
                access_mode = "read_write",
                allow_public_replies = true,
                allowed_group_ids = "1001",
            }
            local captured: { any } = {}
            with_mocks(rw_cfg, function(method, url, opts)
                if method == "GET" and url == "https://acme.zendesk.com/api/v2/tickets/777.json" then
                    return { status_code = 200, url = url, body = json.encode({ ticket = { id = 777, group_id = 1001 } }) }, nil
                elseif method == "GET" and url == "https://acme.zendesk.com/api/v2/tickets/888.json" then
                    return { status_code = 200, url = url, body = json.encode({ ticket = { id = 888, group_id = 9999 } }) }, nil
                elseif method == "GET" and url == "https://acme.zendesk.com/api/v2/tickets/404.json" then
                    return { status_code = 404, url = url, body = json.encode({ error = "RecordNotFound" }) }, nil
                elseif method == "PUT" and url == "https://acme.zendesk.com/api/v2/tickets/777.json" then
                    captured[#captured + 1] = json.decode(opts.body)
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({ ticket = { id = 777, group_id = 1001, updated_at = "2026-10-06T15:00:00Z" } }),
                    }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function()
                -- Missing origin -> invalid_request
                local no_orig, noe = ticket_note_sink.write({
                    sink_op = "upsert",
                    identity_key = "id-1",
                    idempotency_key = "idem-no-orig",
                    config = { connection_id = "conn-1" },
                    input = { ticket_id = "777", body = "hi" },
                })
                test.is_nil(noe)
                test.is_false(no_orig.success)
                test.eq(no_orig.error.code, "invalid_request")

                -- Mismatched automation_ref.id ~= origin -> invalid_request
                local bad_ref, bre = ticket_note_sink.write({
                    origin = "auto-1",
                    automation_ref = { kind = "automation", id = "auto-other", revision = 1 },
                    sink_op = "upsert",
                    idempotency_key = "idem-bad-ref",
                    config = { connection_id = "conn-1" },
                    input = { ticket_id = "777", body = "hi" },
                })
                test.is_nil(bre)
                test.is_false(bad_ref.success)
                test.eq(bad_ref.error.code, "invalid_request")

                -- Empty sink_op -> refused (no silent default to upsert)
                local no_op, nope = ticket_note_sink.write({
                    origin = "auto-1",
                    automation_ref = { kind = "automation", id = "auto-1", revision = 1 },
                    idempotency_key = "idem-no-op",
                    config = { connection_id = "conn-1" },
                    input = { ticket_id = "777", body = "hi" },
                })
                test.is_nil(nope)
                test.is_false(no_op.success)
                test.eq(no_op.error.code, "invalid_request")

                -- Ambient mismatch -> invalid_config
                local mis, mise = ticket_note_sink.write({
                    origin = "auto-1",
                    automation_ref = { kind = "automation", id = "auto-1", revision = 1 },
                    sink_op = "upsert",
                    idempotency_key = "idem-mis",
                    component_id = "conn-a",
                    config = { connection_id = "conn-b" },
                    input = { ticket_id = "777", body = "hi" },
                })
                test.is_nil(mise)
                test.is_false(mis.success)
                test.eq(mis.error.code, "invalid_config")

                -- Disallowed group -> PERMISSION_DENIED
                local fg, fge = ticket_note_sink.write({
                    origin = "auto-1",
                    automation_ref = { kind = "automation", id = "auto-1", revision = 1 },
                    sink_op = "upsert",
                    idempotency_key = "idem-fg",
                    config = { connection_id = "conn-1" },
                    input = { ticket_id = "888", body = "hi" },
                })
                test.is_nil(fg)
                test.eq(fge:kind(), errors.PERMISSION_DENIED)

                -- 404 on deleted ticket -> item-scoped DataError (never halts entire flow)
                local nf, nfe = ticket_note_sink.write({
                    origin = "auto-1",
                    automation_ref = { kind = "automation", id = "auto-1", revision = 1 },
                    sink_op = "upsert",
                    idempotency_key = "idem-404",
                    config = { connection_id = "conn-1" },
                    input = { ticket_id = "404", body = "hi" },
                })
                test.is_nil(nfe)
                test.is_false(nf.success)
                test.eq(nf.error.code, "not_found")
                test.eq(nf.error.scope, "item")

                -- Delete op -> refused
                local d1, de1 = ticket_note_sink.write({
                    origin = "auto-1",
                    automation_ref = { kind = "automation", id = "auto-1", revision = 1 },
                    idempotency_key = "idem-1",
                    sink_op = "delete",
                    config = { connection_id = "conn-1" },
                    input = { ticket_id = "777", body = "hi" },
                })
                test.is_nil(de1)
                test.is_false(d1.success)
                test.eq(d1.error.code, "invalid_request")

                -- Attempting public=true -> unconditionally refused!
                local p1, pe1 = ticket_note_sink.write({
                    origin = "auto-1",
                    automation_ref = { kind = "automation", id = "auto-1", revision = 1 },
                    sink_op = "upsert",
                    idempotency_key = "idem-2",
                    config = { connection_id = "conn-1" },
                    input = { ticket_id = "777", body = "Email customer", public = true },
                })
                test.is_nil(pe1)
                test.is_false(p1.success)
                test.eq(p1.error.code, "invalid_request")
                test.eq(#captured, 0)

                -- Valid internal triage note with identity_key omitted (optional per kickside.data:writable) -> succeeds with public=false
                local ok, err = ticket_note_sink.write({
                    origin = "auto-1",
                    automation_ref = { kind = "automation", id = "auto-1", revision = 1 },
                    sink_op = "upsert",
                    idempotency_key = "idem-3",
                    config = { connection_id = "conn-1" },
                    input = { ticket_id = "777", content = "Triage summary: suspected SSO cert expiry." },
                })
                test.is_nil(err)
                test.is_true(ok.success)
                test.eq(ok.result, "updated")
                test.eq(ok.dest_ref.ticket_id, "777")
                test.eq(ok.dest_version, "2026-10-06T15:00:00Z")
                test.eq(#captured, 1)
                test.is_false(captured[1].ticket.comment.public)
            end)

            -- Missing or ACL-denied connection -> code="not_found", scope="connection", auth_expired=nil (NOT auth_expired=true)
            local orig_cmp = service._component
            local ok_nf, err_nf = pcall(function()
                service._component = {
                    ACCESS = orig_cmp.ACCESS,
                    get_runtime_context = function()
                        return nil, errors.new({ kind = errors.NOT_FOUND, message = "component not found" })
                    end,
                }
                local missing, merr = ticket_note_sink.write({
                    origin = "auto-1",
                    automation_ref = { kind = "automation", id = "auto-1", revision = 1 },
                    sink_op = "upsert",
                    idempotency_key = "idem-missing-conn",
                    config = { connection_id = "missing-conn-id" },
                    input = { ticket_id = "777", body = "note" },
                })
                test.is_nil(merr)
                test.is_false(missing.success)
                test.eq(missing.error.code, "not_found")
                test.eq(missing.error.scope, "connection")
                test.is_false(missing.error.retriable)
                test.is_nil(missing.error.auth_expired)
            end)
            service._component = orig_cmp
            if not ok_nf then error(err_nf) end
        end)
    end)
end

return { run = test.run_cases(define_tests) }
