-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pullable sources (multi-page same-second ties for conversations & contacts,
-- complete-pass articles + reconcile.pull_keys, fixed-width UTC RFC3339NANO
-- source_version, capacity RATE_LIMITED passthrough) and writable
-- intercom_conversation_note sink (origin guard, note-default/opt-in comment,
-- dest_ref noop + cross-region/conversation/schema mismatch tests, and
-- provider_unavailable scope="provider").

local test = require("test")
local json = require("json")
local registry = require("registry")
local pull_core = require("pull_core")
local note_sink = require("note_sink")

local function assert_matches_sink_output_schema(env: any)
    local port = assert(registry.get("kickside.intercom.sink:intercom_conversation_note"))
    local schema = assert(json.decode(port.data.output_schema))
    test.eq(type(env), "table")
    test.eq(type(env.success), "boolean")

    local allowed_top = schema.properties
    for k, _ in pairs(env) do
        test.not_nil(allowed_top[k], "unexpected top-level sink key: " .. tostring(k))
    end

    if env.success == true then
        test.is_nil(env.error, "success envelope must not carry error")
        test.is_true(env.result == "created" or env.result == "noop", "invalid result: " .. tostring(env.result))
        if env.result == "created" then
            test.eq(type(env.dest_ref), "table")
            test.eq(type(env.dest_ref.conversation_id), "string")
            test.eq(type(env.dest_ref.part_id), "string")
            test.is_true(env.dest_ref.region == "us" or env.dest_ref.region == "eu" or env.dest_ref.region == "au")
            test.is_true(env.dest_ref.message_type == "note" or env.dest_ref.message_type == "comment")
        end
    else
        test.is_nil(env.result, "failure envelope must not carry result")
        test.is_nil(env.dest_ref, "failure envelope must not carry dest_ref")
        test.is_nil(env.dest_version, "failure envelope must not carry dest_version")
        test.eq(type(env.error), "table")
        local err_def = schema["$defs"].DataError
        local allowed_codes: { [string]: boolean } = {}
        for _, c in ipairs(err_def.properties.code.enum) do allowed_codes[c] = true end
        local allowed_scopes: { [string]: boolean } = {}
        for _, s in ipairs(err_def.properties.scope.enum) do allowed_scopes[s] = true end
        test.is_true(allowed_codes[env.error.code] == true, "DataError.code not in schema enum: " .. tostring(env.error.code))
        test.eq(type(env.error.message), "string")
        test.eq(type(env.error.retriable), "boolean")
        test.is_true(allowed_scopes[env.error.scope] == true, "DataError.scope not in schema enum: " .. tostring(env.error.scope))
    end
end

local function make_capacity_rl_error(): error
    return errors.new({
        kind = errors.RATE_LIMITED,
        retryable = true,
        message = "provider capacity is unavailable",
        details = {
            code = "provider_capacity",
            scope = "capacity",
            retry_after_ms = 3000,
            retry_at_ms = 1800000003000,
        },
    })
end

local function define_tests()
    test.describe("intercom pullable sources", function()
        test.it("intercom_conversations handles multi-page same-second ties without dropping updates and emits fixed-width UTC RFC3339NANO source_version", function()
            local calls: { any } = {}
            local mock_svc = {
                search_conversations = function(_cid: string, args: any): (any?, error?)
                    calls[#calls + 1] = args
                    local sa = args.starting_after
                    if args.updated_after == 0 and sa == nil then
                        return {
                            success = true,
                            conversations = {
                                { id = "c1", state = "open", created_at = 1700000050, updated_at = 1700000100 },
                                { id = "c2", state = "open", created_at = 1700000060, updated_at = 1700000100 },
                            },
                            starting_after = "page2",
                        }, nil
                    elseif sa == "page2" then
                        return {
                            success = true,
                            conversations = {
                                { id = "c3", state = "open", created_at = 1700000070, updated_at = 1700000100 },
                                { id = "c4", state = "closed", created_at = 1700000080, updated_at = 1700000100 },
                            },
                            starting_after = "page3",
                        }, nil
                    elseif sa == "page3" then
                        return {
                            success = true,
                            conversations = {
                                { id = "c5", state = "open", created_at = 1700000090, updated_at = 1700000100 },
                            },
                            starting_after = nil,
                        }, nil
                    elseif args.updated_after == 1700000100 and #calls == 4 then
                        -- New conversation c6 arrived at the EXACT same second 1700000100!
                        return {
                            success = true,
                            conversations = {
                                { id = "c1", state = "open", created_at = 1700000050, updated_at = 1700000100 },
                                { id = "c2", state = "open", created_at = 1700000060, updated_at = 1700000100 },
                                { id = "c3", state = "open", created_at = 1700000070, updated_at = 1700000100 },
                                { id = "c4", state = "closed", created_at = 1700000080, updated_at = 1700000100 },
                                { id = "c5", state = "open", created_at = 1700000090, updated_at = 1700000100 },
                                { id = "c6", state = "open", created_at = 1700000095, updated_at = 1700000100 },
                            },
                            starting_after = nil,
                        }, nil
                    elseif args.updated_after == 1700000100 then
                        -- Watermark advances to 1700000101 -> seen_at_wm resets cleanly
                        return {
                            success = true,
                            conversations = {
                                { id = "c6", state = "open", created_at = 1700000095, updated_at = 1700000100 },
                                { id = "c7", state = "open", created_at = 1700000101, updated_at = 1700000101 },
                            },
                            starting_after = nil,
                        }, nil
                    end
                    return { success = true, conversations = {} }, nil
                end,
            }

            local p1, e1 = pull_core.pull_conversations({ cursor = nil, config = {}, limit = 2 }, nil, { service = mock_svc, component_id = "ic-1" })
            test.is_nil(e1)
            test.is_true(p1.success)
            test.eq(#p1.items, 2)
            test.is_true(p1.has_more)
            test.eq(p1.items[1].item_key, "intercom:conversation:c1")
            test.eq(#p1.items[1].source_version, 30)
            test.eq(p1.items[1].source_version, "2023-11-14T22:15:00.000000000Z")
            test.eq(calls[1].sort_field, "updated_at")
            test.eq(calls[1].sort_order, "ascending")

            local p2, e2 = pull_core.pull_conversations({ cursor = p1.next_cursor, config = {}, limit = 2 }, nil, { service = mock_svc, component_id = "ic-1" })
            test.is_nil(e2)
            test.eq(#p2.items, 2)
            test.eq(p2.items[1].payload.id, "c3")
            test.eq(p2.items[2].payload.id, "c4")
            test.is_true(p2.has_more)

            local p3, e3 = pull_core.pull_conversations({ cursor = p2.next_cursor, config = {}, limit = 2 }, nil, { service = mock_svc, component_id = "ic-1" })
            test.is_nil(e3)
            test.eq(#p3.items, 1)
            test.eq(p3.items[1].payload.id, "c5")
            test.is_false(p3.has_more)
            test.eq(p3.next_cursor.watermark_sec, 1700000100)
            test.is_true(p3.next_cursor.seen_at_wm.c1)
            test.is_true(p3.next_cursor.seen_at_wm.c5)

            -- Poll 4: c6 arrived in SAME second 1700000100 -> ONLY c6 is emitted!
            local p4, e4 = pull_core.pull_conversations({ cursor = p3.next_cursor, config = {}, limit = 10 }, nil, { service = mock_svc, component_id = "ic-1" })
            test.is_nil(e4)
            test.eq(#p4.items, 1)
            test.eq(p4.items[1].payload.id, "c6")
            test.is_true(p4.next_cursor.seen_at_wm.c6)

            -- Poll 5: c7 at 1700000101 advances watermark and resets seen_at_wm to { c7 = true }
            local p5, e5 = pull_core.pull_conversations({ cursor = p4.next_cursor, config = {}, limit = 10 }, nil, { service = mock_svc, component_id = "ic-1" })
            test.is_nil(e5)
            test.eq(#p5.items, 1)
            test.eq(p5.items[1].payload.id, "c7")
            test.eq(p5.next_cursor.watermark_sec, 1700000101)
            test.is_true(p5.next_cursor.seen_at_wm.c7)
            test.is_nil(p5.next_cursor.seen_at_wm.c1)
            test.is_true(p5.items[1].source_version > p4.items[1].source_version)
        end)

        test.it("intercom_contacts handles same-second ties, role filter, no reconcile listing, and capacity RATE_LIMITED passthrough", function()
            local mock_svc = {
                search_contacts = function(_cid: string, args: any): (any?, error?)
                    if args.starting_after == nil then
                        return {
                            success = true,
                            contacts = {
                                { id = "u1", role = "user", email = "a@example.com", created_at = 1700000200, updated_at = 1700000200 },
                            },
                            starting_after = "next_c",
                        }, nil
                    end
                    return {
                        success = true,
                        contacts = {
                            { id = "u2", role = "user", email = "b@example.com", created_at = 1700000200, updated_at = 1700000200 },
                        },
                        starting_after = nil,
                    }, nil
                end,
            }

            local p1, e1 = pull_core.pull_contacts({ cursor = nil, config = { role = "user" }, limit = 1 }, nil, { service = mock_svc, component_id = "ic-2" })
            test.is_nil(e1)
            test.eq(#p1.items, 1)
            test.eq(p1.items[1].item_key, "intercom:contact:u1")
            test.is_true(p1.has_more)

            local p2, e2 = pull_core.pull_contacts({ cursor = p1.next_cursor, config = { role = "user" }, limit = 1 }, nil, { service = mock_svc, component_id = "ic-2" })
            test.is_nil(e2)
            test.eq(#p2.items, 1)
            test.eq(p2.items[1].item_key, "intercom:contact:u2")
            test.is_false(p2.has_more)

            -- Archived contacts are absent from search and list, so no reconcile listing exists.
            local port = assert(registry.get("kickside.intercom.source:intercom_contacts"))
            test.is_nil(port.data.reconcile)

            -- Capacity-scoped RATE_LIMITED passes through as typed RPC error
            local rl_svc = {
                search_contacts = function(): (any?, error?)
                    return nil, make_capacity_rl_error()
                end,
            }
            local rl_res, rl_err = pull_core.pull_contacts({ cursor = nil, config = {}, limit = 10 }, nil, { service = rl_svc, component_id = "ic-2" })
            test.is_nil(rl_res)
            test.not_nil(rl_err)
            test.is_true(errors.is(rl_err, errors.RATE_LIMITED))
            test.eq((rl_err :: any):details().scope, "capacity")
        end)

        test.it("intercom_articles paginates complete coverage pass with state/parent filters, reconcile pull_keys, and capacity RATE_LIMITED passthrough", function()
            local mock_svc = {
                list_articles = function(_cid: string, args: any): (any?, error?)
                    if args.page == 1 then
                        return {
                            success = true,
                            articles = {
                                { id = "art_1", title = "Setup", state = "published", parent_id = "col_1", created_at = 1700000000, updated_at = 1700000300 },
                                { id = "art_2", title = "Draft", state = "draft", parent_id = "col_1", created_at = 1700000000, updated_at = 1700000301 },
                            },
                            next_page = 2,
                        }, nil
                    end
                    return {
                        success = true,
                        articles = {
                            { id = "art_3", title = "Billing", state = "published", parent_id = "col_1", created_at = 1700000000, updated_at = 1700000302 },
                        },
                        next_page = nil,
                    }, nil
                end,
            }

            local p1, e1 = pull_core.pull_articles({ cursor = nil, config = { state = "published", parent_id = "col_1" }, limit = 2 }, nil, { service = mock_svc, component_id = "ic-3" })
            test.is_nil(e1)
            test.is_true(p1.success)
            test.eq(#p1.items, 1)
            test.eq(p1.items[1].item_key, "intercom:article:art_1")
            test.eq(p1.coverage.mode, "complete")
            test.is_false(p1.coverage.final)
            test.is_true(p1.has_more)

            local p2, e2 = pull_core.pull_articles({ cursor = p1.next_cursor, config = { state = "published", parent_id = "col_1" }, limit = 2 }, nil, { service = mock_svc, component_id = "ic-3" })
            test.is_nil(e2)
            test.eq(#p2.items, 1)
            test.eq(p2.items[1].item_key, "intercom:article:art_3")
            test.eq(p2.coverage.mode, "complete")
            test.eq(p2.coverage.pass_key, p1.coverage.pass_key)
            test.is_true(p2.coverage.final)
            test.is_false(p2.has_more)

            local k1, ke1 = pull_core.pull_articles_keys({ cursor = nil, config = { state = "published", parent_id = "col_9" }, limit = 2 }, nil, { service = mock_svc, component_id = "ic-3" })
            test.is_nil(ke1)
            test.eq(#k1.keys, 2, "the listing ignores source filters")
            test.eq(k1.keys[1].item_key, "intercom:article:art_1")

            -- Capacity-scoped RATE_LIMITED passthrough
            local rl_svc = {
                list_articles = function(): (any?, error?)
                    return nil, make_capacity_rl_error()
                end,
            }
            local rl_res, rl_err = pull_core.pull_articles({ cursor = nil, config = {}, limit = 10 }, nil, { service = rl_svc, component_id = "ic-3" })
            test.is_nil(rl_res)
            test.not_nil(rl_err)
            test.is_true(errors.is(rl_err, errors.RATE_LIMITED))
        end)
    end)

    test.describe("intercom conversation reconcile listing", function()
        test.it("lists every conversation regardless of source filters", function()
            local seen: { any } = {}
            local svc = {
                search_conversations = function(_cid: string, args: any): (any?, error?)
                    seen[#seen + 1] = args
                    return { success = true, conversations = { { id = "c1", updated_at = 1700000000 } } }, nil
                end,
            }
            local res, err = pull_core.pull_conversations_keys({
                cursor = nil,
                config = { state = "open", team_assignee_id = "team_5", backfill_since = "1800000000" },
            }, nil, { service = svc, component_id = "ic-4" })
            test.is_nil(err)
            test.eq(#res.keys, 1)
            test.is_nil(seen[1].state)
            test.is_nil(seen[1].team_assignee_id)
            test.eq(seen[1].updated_after, 0)
        end)
    end)

    test.describe("intercom_conversation_note writable sink", function()
        test.it("enforces writable_sink.origin, defaults to internal notes, requires explicit opt-in for public replies, and blocks input escalation", function()
            local mock_svc = {
                load_connection = function(): (any?, error?)
                    return { component_id = "ic-sink", region = "us", access_mode = "read_write", default_admin_id = "adm_1" }, nil
                end,
                write_conversation_note_for_sink = function(_cid: string, conv_id: string, _body: string, mtype: string): (any?, error?)
                    return {
                        success = true,
                        conversation = { id = conv_id, updated_at = 1700000500 },
                        part_id = "part_500",
                        message_type = mtype,
                        region = "us",
                    }, nil
                end,
            }

            -- Missing origin fails closed
            local no_orig, e0 = note_sink.write({
                identity_key = "id1",
                idempotency_key = "idem1",
                config = { connection_id = "ic-sink" },
                input = { conversation_id = "conv_1", body = "note" },
            }, { service = mock_svc })
            test.is_nil(e0)
            test.is_false(no_orig.success)
            test.eq(no_orig.error.code, "invalid_request")

            -- Public comment without allow_public_reply=true fails closed
            local no_opt, e1 = note_sink.write({
                origin = "auto_1",
                identity_key = "id1",
                idempotency_key = "idem1",
                config = { connection_id = "ic-sink", message_type = "comment" },
                input = { conversation_id = "conv_1", body = "reply" },
            }, { service = mock_svc })
            test.is_nil(e1)
            test.is_false(no_opt.success)
            test.eq(no_opt.error.code, "invalid_config")

            -- Input trying to escalate a note sink to comment fails closed
            local esc, e2 = note_sink.write({
                origin = "auto_1",
                identity_key = "id1",
                idempotency_key = "idem1",
                config = { connection_id = "ic-sink" },
                input = { conversation_id = "conv_1", body = "sneaky", message_type = "comment" },
            }, { service = mock_svc })
            test.is_nil(e2)
            test.is_false(esc.success)
            test.eq(esc.error.code, "invalid_request")

            -- Default internal note succeeds
            local created, e3 = note_sink.write({
                origin = "auto_1",
                automation_ref = { id = "auto_1" },
                identity_key = "id1",
                idempotency_key = "idem1",
                config = { connection_id = "ic-sink" },
                input = { conversation_id = "conv_1", body = "Triage summary" },
            }, { service = mock_svc })
            test.is_nil(e3)
            assert_matches_sink_output_schema(created)
            test.is_true(created.success)
            test.eq(created.result, "created")
            test.eq(created.dest_ref.conversation_id, "conv_1")
            test.eq(created.dest_ref.part_id, "part_500")
            test.eq(created.dest_ref.region, "us")
            test.eq(created.dest_ref.message_type, "note")

            -- Explicit opt-in public reply succeeds
            local pub, e4 = note_sink.write({
                origin = "auto_1",
                identity_key = "id2",
                idempotency_key = "idem2",
                config = { connection_id = "ic-sink", message_type = "comment", allow_public_reply = true },
                input = { conversation_id = "conv_1", body = "Customer reply" },
            }, { service = mock_svc })
            test.is_nil(e4)
            assert_matches_sink_output_schema(pub)
            test.is_true(pub.success)
            test.eq(pub.result, "created")
            test.eq(pub.dest_ref.message_type, "comment")
            assert_matches_sink_output_schema(no_orig)
            assert_matches_sink_output_schema(no_opt)
            assert_matches_sink_output_schema(esc)
        end)

        test.it("returns idempotent noop with zero HTTP calls on matching dest_ref and fails closed on cross-region, conversation_id, message_type, or schema mismatch", function()
            local write_calls = 0
            local mock_svc = {
                load_connection = function(): (any?, error?)
                    return { component_id = "ic-sink", region = "us", access_mode = "read_write", default_admin_id = "adm_1" }, nil
                end,
                write_conversation_note_for_sink = function(): (any?, error?)
                    write_calls = write_calls + 1
                    return { success = true, part_id = "should_not_run" }, nil
                end,
            }

            local base_req = {
                origin = "auto_1",
                identity_key = "id1",
                idempotency_key = "idem1",
                config = { connection_id = "ic-sink" },
                input = { conversation_id = "conv_1", body = "Resync note" },
            }

            -- Valid matching dest_ref -> noop, zero write calls
            local r_ok = {
                origin = base_req.origin,
                identity_key = base_req.identity_key,
                idempotency_key = base_req.idempotency_key,
                config = base_req.config,
                input = base_req.input,
                dest_ref = { conversation_id = "conv_1", part_id = "part_500", region = "us", message_type = "note" },
            }
            local noop_res, noop_err = note_sink.write(r_ok, { service = mock_svc })
            test.is_nil(noop_err)
            assert_matches_sink_output_schema(noop_res)
            test.is_true(noop_res.success)
            test.eq(noop_res.result, "noop")
            test.eq(write_calls, 0)

            -- Cross-region mismatch -> invalid_request, zero write calls
            local bad_refs = {
                { conversation_id = "conv_1", part_id = "part_500", region = "eu", message_type = "note" },
                { conversation_id = "conv_other", part_id = "part_500", region = "us", message_type = "note" },
                { conversation_id = "conv_1", part_id = "part_500", region = "us", message_type = "comment" },
                { conversation_id = "conv_1", part_id = "part_500", region = "us", message_type = "note", extra = "nope" },
                { conversation_id = "conv_1", region = "us", message_type = "note" },
                "not-a-table",
            }
            for _, ref in ipairs(bad_refs) do
                local req = {
                    origin = base_req.origin,
                    identity_key = base_req.identity_key,
                    idempotency_key = base_req.idempotency_key,
                    config = base_req.config,
                    input = base_req.input,
                    dest_ref = ref,
                }
                local res, err = note_sink.write(req, { service = mock_svc })
                test.is_nil(err)
                test.is_false(res.success)
                test.eq(res.error.code, "invalid_request")
            end
            test.eq(write_calls, 0)
        end)

        test.it("maps transient errors to provider_unavailable scope=provider and passes capacity RATE_LIMITED through as typed RPC error", function()
            local transient_svc = {
                load_connection = function(): (any?, error?)
                    return { component_id = "ic-sink", region = "us", access_mode = "read_write", default_admin_id = "adm_1" }, nil
                end,
                write_conversation_note_for_sink = function(): (any?, error?)
                    return nil, errors.new({ kind = errors.UNAVAILABLE, message = "upstream connection reset", retryable = true })
                end,
            }
            local res, err = note_sink.write({
                origin = "auto_1",
                identity_key = "id1",
                idempotency_key = "idem1",
                config = { connection_id = "ic-sink" },
                input = { conversation_id = "conv_1", body = "Transient test" },
            }, { service = transient_svc })
            test.is_nil(err)
            test.is_false(res.success)
            test.eq(res.error.code, "provider_unavailable")
            test.eq(res.error.scope, "provider")
            test.is_true(res.error.retriable)

            local rl_svc = {
                load_connection = function(): (any?, error?)
                    return { component_id = "ic-sink", region = "us", access_mode = "read_write", default_admin_id = "adm_1" }, nil
                end,
                write_conversation_note_for_sink = function(): (any?, error?)
                    return nil, make_capacity_rl_error()
                end,
            }
            local rl_res, rl_err = note_sink.write({
                origin = "auto_1",
                identity_key = "id1",
                idempotency_key = "idem1",
                config = { connection_id = "ic-sink" },
                input = { conversation_id = "conv_1", body = "Rate limited test" },
            }, { service = rl_svc })
            test.is_nil(rl_res)
            test.not_nil(rl_err)
            test.is_true(errors.is(rl_err, errors.RATE_LIMITED))
            test.eq((rl_err :: any):details().scope, "capacity")
        end)

        test.it("returns contract-valid provider_unavailable (retriable=true, scope=provider) when HTTP 200 OK lacks part_id so at_most_once enters UNCERTAIN, and classifies unhandled 4xx as terminal invalid_request", function()
            local missing_part_svc = {
                load_connection = function(): (any?, error?)
                    return { component_id = "ic-sink", region = "us", access_mode = "read_write", default_admin_id = "adm_1" }, nil
                end,
                write_conversation_note_for_sink = function(): (any?, error?)
                    return {
                        success = true,
                        conversation = { id = "conv_1", updated_at = 1700000500 },
                        part_id = nil,
                    }, nil
                end,
            }
            local res, err = note_sink.write({
                origin = "auto_1",
                identity_key = "id1",
                idempotency_key = "idem1",
                config = { connection_id = "ic-sink" },
                input = { conversation_id = "conv_1", body = "Already posted upstream" },
            }, { service = missing_part_svc })
            test.is_nil(err)
            assert_matches_sink_output_schema(res)
            test.is_false(res.success)
            test.eq(res.error.code, "provider_unavailable")
            test.is_true(res.error.retriable)
            test.eq(res.error.scope, "provider")

            -- Unhandled deterministic 4xx (e.g. 405 Method Not Allowed, 451 Unavailable For Legal Reasons)
            for _, st in ipairs({ 405, 451 }) do
                local bad4xx_svc = {
                    load_connection = function(): (any?, error?)
                        return { component_id = "ic-sink", region = "us", access_mode = "read_write", default_admin_id = "adm_1" }, nil
                    end,
                    write_conversation_note_for_sink = function(): (any?, error?)
                        return {
                            success = false,
                            status_code = st,
                            error_kind = "request_failed",
                            error = "Intercom API error (HTTP " .. tostring(st) .. ")",
                        }, nil
                    end,
                }
                local f_res, f_err = note_sink.write({
                    origin = "auto_1",
                    identity_key = "id2",
                    idempotency_key = "idem2",
                    config = { connection_id = "ic-sink" },
                    input = { conversation_id = "conv_1", body = "Deterministic 4xx" },
                }, { service = bad4xx_svc })
                test.is_nil(f_err)
                assert_matches_sink_output_schema(f_res)
                test.is_false(f_res.success)
                test.eq(f_res.error.code, "invalid_request")
                test.is_false(f_res.error.retriable)
                test.eq(f_res.error.scope, "item")
            end
        end)
    end)
end

return { run = test.run_cases(define_tests) }
