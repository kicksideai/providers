-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Tests for all 3 Calendly pullable sources (with reconcile.pull_keys) and
-- the at-most-once calendly_scheduling_link writable sink (including
-- output_schema verification, operations={upsert:{}} check, dest_ref parity
-- noop, ambiguous 2xx -> provider_unavailable retriable=true, item-scoped 4xx
-- invalid_request, allowed_invitee_domains, and capacity RATE_LIMITED passthrough).

local test = require("test")
local json = require("json")
local registry = require("registry")
local pull_core = require("pull_core")
local sink = require("scheduling_link_sink")
local service = require("service")
local api = require("api")

local VALID_DATA_ERROR_CODES: { [string]: boolean } = {
    auth_expired = true,
    rate_limited = true,
    invalid_config = true,
    invalid_request = true,
    not_found = true,
    conflict = true,
    permission_denied = true,
    provider_unavailable = true,
    provider_error = true,
    cursor_expired = true,
    history_unavailable = true,
    stalled = true,
    dependency_missing = true,
    effect_pending = true,
    idempotency_conflict = true,
    unknown = true,
}

local VALID_SCOPES: { [string]: boolean } = {
    item = true,
    flow = true,
    connection = true,
    provider = true,
    capacity = true,
    identity = true,
}

local function assert_valid_sink_output(out: any)
    test.is_true(type(out) == "table", "sink output must be table")
    test.is_true(type(out.success) == "boolean", "success must be boolean")
    local allowed_top = { success = true, result = true, dest_ref = true, dest_version = true, retry_after_ms = true, error = true }
    for k, _ in pairs(out) do
        test.is_true(allowed_top[k], "unexpected top-level key in sink output: " .. tostring(k))
    end
    if out.success then
        test.is_nil(out.error)
        test.is_true(out.result == "created" or out.result == "updated" or out.result == "deleted" or out.result == "noop")
        if out.result == "created" or out.result == "noop" then
            test.is_true(type(out.dest_ref) == "table")
            test.is_true(type(out.dest_ref.booking_url) == "string" and out.dest_ref.booking_url ~= "")
            test.is_true(type(out.dest_ref.owner) == "string" and out.dest_ref.owner ~= "")
            test.eq(out.dest_ref.owner_type, "EventType")
        end
    else
        test.is_nil(out.result)
        test.is_nil(out.dest_ref)
        test.is_true(type(out.error) == "table")
        test.is_true(VALID_DATA_ERROR_CODES[out.error.code], "invalid DataError code: " .. tostring(out.error.code))
        test.is_true(VALID_SCOPES[out.error.scope], "invalid DataError scope: " .. tostring(out.error.scope))
        test.is_true(type(out.error.retriable) == "boolean")
        test.is_true(type(out.error.message) == "string")
    end
end

local function define_tests()
    test.describe("calendly pullable sources and at_most_once scheduling link sink", function()
        test.it("validates port declarations for all 3 pullable sources and the scheduling link sink", function()
            for _, port_id in ipairs({
                "kickside.calendly.source:calendly_scheduled_events",
                "kickside.calendly.source:calendly_event_types",
                "kickside.calendly.source:calendly_invitees",
            }) do
                local port = assert(registry.get(port_id), port_id)
                test.eq(port.meta.type, "kickside.automation.port")
                test.not_nil(port.data.reconcile and port.data.reconcile.pull_keys, port_id .. " must declare reconcile.pull_keys")
                local schema = assert(json.decode(port.data.output_schema), port_id)
                test.eq(schema.type, "object")
            end

            local sink_binding = assert(registry.get("kickside.calendly.sink:calendly_scheduling_link_sink"))
            test.eq(sink_binding.meta.delivery, "at_most_once")
            test.eq(sink_binding.meta.input_shape, "record")

            local sink_port = assert(registry.get("kickside.calendly.sink:calendly_scheduling_link"))
            test.eq(sink_port.meta.type, "kickside.automation.port")
            test.not_nil(sink_port.data.operations.upsert)
            local op_count = 0
            for _ in pairs(sink_port.data.operations) do op_count = op_count + 1 end
            test.eq(op_count, 1, "sink must declare operations: { upsert: {} } ONLY")
            local out_schema = assert(json.decode(sink_port.data.output_schema))
            test.is_false(out_schema.additionalProperties)
            test.eq(out_schema.properties.dest_ref.properties.owner_type.const, "EventType")
        end)

        test.it("pulls calendly_scheduled_events in non-lossy complete passes capturing out-of-order bookings and earlier cancellations with reconcile.pull_keys", function()
            local mock_svc_pass1 = {
                list_scheduled_events = function(_cid: string, args: any)
                    test.not_nil(args.min_start_time, "must pass bounded min_start_time")
                    test.not_nil(args.max_start_time, "must pass bounded max_start_time")
                    if args.page_token == "p2" then
                        return {
                            success = true,
                            scope_uri = "https://api.calendly.com/organizations/ORG-1",
                            events = {
                                {
                                    uri = "https://api.calendly.com/scheduled_events/EV-LATE",
                                    uuid = "EV-LATE",
                                    name = "Later Meeting",
                                    status = "active",
                                    start_time = "2026-04-20T15:00:00Z",
                                    updated_at = "2026-04-01T09:00:00Z",
                                },
                            },
                            pagination = { count = 1 },
                        }, nil
                    end
                    return {
                        success = true,
                        scope_uri = "https://api.calendly.com/organizations/ORG-1",
                        events = {
                            {
                                uri = "https://api.calendly.com/scheduled_events/EV-EARLY",
                                uuid = "EV-EARLY",
                                name = "Earlier Meeting",
                                status = "active",
                                start_time = "2026-04-05T10:00:00Z",
                                updated_at = "2026-04-01T08:00:00Z",
                            },
                        },
                        pagination = { count = 1, next_page_token = "p2" },
                    }, nil
                end,
            }

            local p1, e1 = pull_core.pull_scheduled_events({
                config = { connection_id = "conn-1" },
                cursor = nil,
                limit = 1,
            }, { service = mock_svc_pass1 })
            test.is_nil(e1)
            test.is_true(p1 and p1.success)
            test.eq(#p1.items, 1)
            test.is_true(p1.has_more)
            test.eq(p1.coverage.mode, "complete")
            test.is_false(p1.coverage.final)
            test.eq(p1.next_cursor.page_token, "p2")
            test.eq(p1.items[1].source_version, "2026-04-01T08:00:00.000000000Z|active")

            local p2, e2 = pull_core.pull_scheduled_events({
                config = { connection_id = "conn-1" },
                cursor = p1.next_cursor,
                limit = 1,
            }, { service = mock_svc_pass1 })
            test.is_nil(e2)
            test.is_true(p2 and p2.success)
            test.eq(#p2.items, 1)
            test.is_false(p2.has_more)
            test.eq(p2.coverage.mode, "complete")
            test.eq(p2.coverage.pass_key, p1.coverage.pass_key)
            test.is_true(p2.coverage.final)
            test.is_nil(next(p2.next_cursor))

            -- Next complete pass: a brand-new out-of-order booking EV-OUTOFORDER (start_time < EV-LATE)
            -- AND cancellation of EV-EARLY (start_time < EV-LATE) MUST BOTH be emitted with updated source_version!
            local mock_svc_pass2 = {
                list_scheduled_events = function()
                    return {
                        success = true,
                        scope_uri = "https://api.calendly.com/organizations/ORG-1",
                        events = {
                            {
                                uri = "https://api.calendly.com/scheduled_events/EV-EARLY",
                                uuid = "EV-EARLY",
                                status = "canceled",
                                start_time = "2026-04-05T10:00:00Z",
                                updated_at = "2026-04-02T12:00:00Z",
                            },
                            {
                                uri = "https://api.calendly.com/scheduled_events/EV-OUTOFORDER",
                                uuid = "EV-OUTOFORDER",
                                status = "active",
                                start_time = "2026-04-06T09:00:00Z",
                                updated_at = "2026-04-02T12:05:00Z",
                            },
                            {
                                uri = "https://api.calendly.com/scheduled_events/EV-LATE",
                                uuid = "EV-LATE",
                                status = "active",
                                start_time = "2026-04-20T15:00:00Z",
                                updated_at = "2026-04-01T09:00:00Z",
                            },
                        },
                        pagination = { count = 3 },
                    }, nil
                end,
            }
            local p3, e3 = pull_core.pull_scheduled_events({
                config = { connection_id = "conn-1" },
                cursor = p2.next_cursor,
            }, { service = mock_svc_pass2 })
            test.is_nil(e3)
            test.is_true(p3 and p3.success)
            test.eq(p3.coverage.mode, "complete")
            test.is_true(p3.coverage.final)
            test.eq(#p3.items, 3)
            local by_uuid: { [string]: any } = {}
            for _, it in ipairs(p3.items) do by_uuid[it.payload.uuid] = it end
            test.eq(by_uuid["EV-EARLY"].source_version, "2026-04-02T12:00:00.000000000Z|canceled")
            test.eq(by_uuid["EV-OUTOFORDER"].source_version, "2026-04-02T12:05:00.000000000Z|active")

            local kr, ke = pull_core.pull_scheduled_events_keys({
                config = { connection_id = "conn-1" },
                cursor = nil,
            }, { service = mock_svc_pass2 })
            test.is_nil(ke)
            test.is_true(kr and kr.success)
            test.eq(#kr.keys, 3)

            -- Inverted or equal window (min_start_time >= max_start_time) MUST be rejected locally with invalid_config
            local bad_win_eq, bwe_err = pull_core.pull_scheduled_events({
                config = {
                    connection_id = "conn-1",
                    min_start_time = "2026-04-10T00:00:00Z",
                    max_start_time = "2026-04-10T00:00:00Z",
                },
                cursor = nil,
            }, { service = mock_svc_pass2 })
            test.is_nil(bwe_err)
            test.is_false(bad_win_eq.success)
            test.eq(bad_win_eq.error.code, "invalid_config")

            local bad_win_inv, bwi_err = pull_core.pull_scheduled_events({
                config = {
                    connection_id = "conn-1",
                    min_start_time = "2026-04-15T00:00:00Z",
                    max_start_time = "2026-04-10T00:00:00Z",
                },
                cursor = nil,
            }, { service = mock_svc_pass2 })
            test.is_nil(bwi_err)
            test.is_false(bad_win_inv.success)
            test.eq(bad_win_inv.error.code, "invalid_config")
        end)

        test.it("pulls calendly_event_types and calendly_invitees as non-lossy complete passes, skipping zero-invitee events and capturing older invitee cancellations & no-shows", function()
            local invitee_fetches: { string } = {}
            local pass_num = 1
            local mock_svc = {
                list_event_types = function(_cid: string, args: any)
                    if args.page_token == "et-p2" then
                        return {
                            success = true,
                            scope_uri = "https://api.calendly.com/organizations/ORG-1",
                            event_types = {
                                { uri = "https://api.calendly.com/event_types/ET-2", uuid = "ET-2", name = "60m Deep Dive", active = true, updated_at = "2026-04-01T10:00:00Z" },
                            },
                            pagination = { count = 1 },
                        }, nil
                    end
                    return {
                        success = true,
                        scope_uri = "https://api.calendly.com/organizations/ORG-1",
                        event_types = {
                            { uri = "https://api.calendly.com/event_types/ET-1", uuid = "ET-1", name = "30m Demo", active = true, updated_at = "2026-04-01T09:00:00Z" },
                        },
                        pagination = { count = 1, next_page_token = "et-p2" },
                    }, nil
                end,
                list_scheduled_events = function()
                    return {
                        success = true,
                        scope_uri = "https://api.calendly.com/organizations/ORG-1",
                        events = {
                            { uri = "https://api.calendly.com/scheduled_events/EV-EMPTY", uuid = "EV-EMPTY", status = "active", invitees_total = 0, start_time = "2026-04-01T09:00:00Z" },
                            { uri = "https://api.calendly.com/scheduled_events/EV-1", uuid = "EV-1", status = "active", invitees_total = 2, start_time = "2026-04-01T10:00:00Z" },
                        },
                        pagination = { count = 2 },
                    }, nil
                end,
                list_event_invitees = function(_cid: string, args: any)
                    invitee_fetches[#invitee_fetches + 1] = tostring(args.event)
                    if pass_num == 1 then
                        return {
                            success = true,
                            invitees = {
                                {
                                    uri = "https://api.calendly.com/scheduled_events/EV-1/invitees/INV-OLD",
                                    uuid = "INV-OLD",
                                    email = "old@acme.com",
                                    status = "active",
                                    no_show = false,
                                    created_at = "2026-04-01T08:00:00Z",
                                    updated_at = "2026-04-01T08:00:00Z",
                                },
                                {
                                    uri = "https://api.calendly.com/scheduled_events/EV-1/invitees/INV-NEW",
                                    uuid = "INV-NEW",
                                    email = "new@acme.com",
                                    status = "active",
                                    no_show = false,
                                    created_at = "2026-04-02T10:00:00Z",
                                    updated_at = "2026-04-02T10:00:00Z",
                                },
                            },
                            pagination = { count = 2 },
                        }, nil
                    end
                    -- Pass 2: older invitee INV-OLD (created_at earlier than INV-NEW) is canceled and marked no_show!
                    return {
                        success = true,
                        invitees = {
                            {
                                uri = "https://api.calendly.com/scheduled_events/EV-1/invitees/INV-OLD",
                                uuid = "INV-OLD",
                                email = "old@acme.com",
                                status = "canceled",
                                no_show = true,
                                created_at = "2026-04-01T08:00:00Z",
                                updated_at = "2026-04-03T11:00:00Z",
                            },
                            {
                                uri = "https://api.calendly.com/scheduled_events/EV-1/invitees/INV-NEW",
                                uuid = "INV-NEW",
                                email = "new@acme.com",
                                status = "active",
                                no_show = false,
                                created_at = "2026-04-02T10:00:00Z",
                                updated_at = "2026-04-02T10:00:00Z",
                            },
                        },
                        pagination = { count = 2 },
                    }, nil
                end,
            }

            local et1, et_e1 = pull_core.pull_event_types({ config = { connection_id = "conn-1" }, cursor = nil }, { service = mock_svc })
            test.is_nil(et_e1)
            test.is_true(et1 and et1.success)
            test.eq(et1.coverage.mode, "complete")
            test.is_false(et1.coverage.final)
            test.is_true(et1.has_more)

            local et2, et_e2 = pull_core.pull_event_types({ config = { connection_id = "conn-1" }, cursor = et1.next_cursor }, { service = mock_svc })
            test.is_nil(et_e2)
            test.is_true(et2 and et2.success)
            test.eq(et2.coverage.pass_key, et1.coverage.pass_key)
            test.is_true(et2.coverage.final)
            test.is_false(et2.has_more)

            local etk, _ = pull_core.pull_event_types_keys({ config = { connection_id = "conn-1" }, cursor = nil }, { service = mock_svc })
            test.is_true(etk and etk.success and #etk.keys == 1)

            -- Pass 1 invitees: EV-EMPTY (invitees_total == 0) MUST be skipped!
            local inv1, inv_e1 = pull_core.pull_invitees({ config = { connection_id = "conn-1" }, cursor = nil }, { service = mock_svc })
            test.is_nil(inv_e1)
            test.is_true(inv1 and inv1.success)
            test.eq(inv1.coverage.mode, "complete")
            test.is_true(inv1.coverage.final)
            test.eq(#inv1.items, 2)
            test.eq(#invitee_fetches, 1, "EV-EMPTY with invitees_total==0 must be skipped")
            test.eq(invitee_fetches[1], "https://api.calendly.com/scheduled_events/EV-1")

            -- Pass 2 invitees: older invitee cancellation + no_show update MUST emit with updated source_version!
            pass_num = 2
            local inv2, inv_e2 = pull_core.pull_invitees({ config = { connection_id = "conn-1" }, cursor = inv1.next_cursor }, { service = mock_svc })
            test.is_nil(inv_e2)
            test.is_true(inv2 and inv2.success)
            test.eq(inv2.coverage.mode, "complete")
            test.eq(#inv2.items, 2)
            local inv_by_id: { [string]: any } = {}
            for _, it in ipairs(inv2.items) do inv_by_id[it.payload.uuid] = it end
            test.eq(inv_by_id["INV-OLD"].source_version, "2026-04-03T11:00:00.000000000Z|canceled|noshow")
            test.eq(inv_by_id["INV-OLD"].payload.status, "canceled")
            test.is_true(inv_by_id["INV-OLD"].payload.no_show)

            local invk, _ = pull_core.pull_invitees_keys({ config = { connection_id = "conn-1" }, cursor = nil }, { service = mock_svc })
            test.is_true(invk and invk.success and #invk.keys == 2)

            -- UUID-anchored mid-page resume regression: if EV-1 drops out after call 1,
            -- call 2 MUST NOT shift index and skip EV-2!
            local shift_call = 0
            local shift_svc = {
                list_scheduled_events = function()
                    shift_call = shift_call + 1
                    if shift_call == 1 then
                        return {
                            success = true,
                            scope_uri = "https://api.calendly.com/organizations/ORG-1",
                            events = {
                                { uri = "https://api.calendly.com/scheduled_events/EV-1", uuid = "EV-1", status = "active", invitees_total = 1, start_time = "2026-04-01T10:00:00Z" },
                                { uri = "https://api.calendly.com/scheduled_events/EV-2", uuid = "EV-2", status = "active", invitees_total = 1, start_time = "2026-04-01T11:00:00Z" },
                                { uri = "https://api.calendly.com/scheduled_events/EV-3", uuid = "EV-3", status = "active", invitees_total = 1, start_time = "2026-04-01T12:00:00Z" },
                            },
                            pagination = { count = 3 },
                        }, nil
                    end
                    -- EV-1 dropped out of the page before call 2!
                    return {
                        success = true,
                        scope_uri = "https://api.calendly.com/organizations/ORG-1",
                        events = {
                            { uri = "https://api.calendly.com/scheduled_events/EV-2", uuid = "EV-2", status = "active", invitees_total = 1, start_time = "2026-04-01T11:00:00Z" },
                            { uri = "https://api.calendly.com/scheduled_events/EV-3", uuid = "EV-3", status = "active", invitees_total = 1, start_time = "2026-04-01T12:00:00Z" },
                        },
                        pagination = { count = 2 },
                    }, nil
                end,
                list_event_invitees = function(_cid: string, args: any)
                    local ev_id = tostring(args.event):match("/([^/]+)$") or "EV"
                    return {
                        success = true,
                        invitees = {
                            {
                                uri = "https://api.calendly.com/scheduled_events/" .. ev_id .. "/invitees/INV-" .. ev_id,
                                uuid = "INV-" .. ev_id,
                                email = ev_id .. "@acme.com",
                                status = "active",
                                created_at = "2026-04-01T08:00:00Z",
                                updated_at = "2026-04-01T08:00:00Z",
                            },
                        },
                        pagination = { count = 1 },
                    }, nil
                end,
            }
            local sh1, sh_e1 = pull_core.pull_invitees({ config = { connection_id = "conn-1" }, cursor = nil, limit = 1 }, { service = shift_svc })
            test.is_nil(sh_e1)
            test.is_true(sh1 and sh1.success and sh1.has_more)
            test.eq(#sh1.items, 1)
            test.eq(sh1.items[1].payload.event_uuid, "EV-1")
            test.eq(sh1.next_cursor.after_event_uuid, "EV-1")

            local sh2, sh_e2 = pull_core.pull_invitees({ config = { connection_id = "conn-1" }, cursor = sh1.next_cursor, limit = 5 }, { service = shift_svc })
            test.is_nil(sh_e2)
            test.is_true(sh2 and sh2.success and not sh2.has_more)
            test.eq(#sh2.items, 2, "EV-2 must NOT be skipped when EV-1 drops out mid-pass")
            test.eq(sh2.items[1].payload.event_uuid, "EV-2")
            test.eq(sh2.items[2].payload.event_uuid, "EV-3")
        end)

        test.it("enforces at_most_once calendly_scheduling_link sink contract, dest_ref parity noop, ambiguous 2xx UNCERTAIN, and 4xx invalid_request", function()
            local post_calls = 0
            local mock_svc = {
                validate_connection = function()
                    return {
                        component_id = "conn-1",
                        access_mode = "read_write",
                        allowed_invitee_domains = { "acme.com" },
                    }, nil
                end,
                create_scheduling_link = function(_cid: string, args: any)
                    post_calls = post_calls + 1
                    if args.event_type == "https://api.calendly.com/event_types/ET-AMBIGUOUS" then
                        return {
                            success = true,
                            scheduling_link = {
                                booking_url = nil,
                                owner = args.event_type,
                                owner_type = "EventType",
                            },
                        }, nil
                    end
                    if args.event_type == "https://api.calendly.com/event_types/ET-BAD400" then
                        return {
                            success = false,
                            status_code = 400,
                            error = "Invalid event type",
                        }, nil
                    end
                    return {
                        success = true,
                        scheduling_link = {
                            booking_url = "https://calendly.com/d/one-time-001",
                            owner = args.event_type,
                            owner_type = "EventType",
                        },
                    }, nil
                end,
            }

            -- Missing origin rejected
            local no_orig = sink.write({
                config = { connection_id = "conn-1" },
                sink_op = "upsert",
                idempotency_key = "k-1",
                input = { event_type = "ET-1", invitee_email = "a@acme.com" },
            }, { service = mock_svc })
            assert_valid_sink_output(no_orig)
            test.is_false(no_orig.success)

            -- Disallowed invitee domain rejected before POST
            local bad_dom = sink.write({
                origin = "auto-1",
                config = { connection_id = "conn-1" },
                sink_op = "upsert",
                idempotency_key = "k-2",
                input = { event_type = "ET-1", invitee_email = "a@evil.com" },
            }, { service = mock_svc })
            assert_valid_sink_output(bad_dom)
            test.is_false(bad_dom.success)
            test.eq(bad_dom.error.code, "permission_denied")
            test.eq(post_calls, 0)

            -- Create succeeds
            local created, c_err = sink.write({
                origin = "auto-1",
                config = { connection_id = "conn-1" },
                sink_op = "upsert",
                idempotency_key = "k-3",
                input = { event_type = "ET-1", invitee_email = "lead@acme.com" },
            }, { service = mock_svc })
            test.is_nil(c_err)
            assert_valid_sink_output(created)
            test.is_true(created.success)
            test.eq(created.result, "created")
            test.eq(created.dest_ref.booking_url, "https://calendly.com/d/one-time-001")
            test.eq(post_calls, 1)

            -- dest_ref parity returns noop with ZERO additional POST!
            local noop_res, n_err = sink.write({
                origin = "auto-1",
                config = { connection_id = "conn-1" },
                sink_op = "upsert",
                idempotency_key = "k-4",
                dest_ref = created.dest_ref,
                dest_version = created.dest_version,
                input = { event_type = "ET-1", invitee_email = "lead@acme.com" },
            }, { service = mock_svc })
            test.is_nil(n_err)
            assert_valid_sink_output(noop_res)
            test.is_true(noop_res.success)
            test.eq(noop_res.result, "noop")
            test.eq(post_calls, 1)

            -- Missing booking_url after 2xx POST -> provider_unavailable (retriable=true) for at_most_once UNCERTAIN routing!
            local ambig, a_err = sink.write({
                origin = "auto-1",
                config = { connection_id = "conn-1" },
                sink_op = "upsert",
                idempotency_key = "k-5",
                input = { event_type = "ET-AMBIGUOUS", invitee_email = "lead@acme.com" },
            }, { service = mock_svc })
            test.is_nil(a_err)
            assert_valid_sink_output(ambig)
            test.is_false(ambig.success)
            test.eq(ambig.error.code, "provider_unavailable")
            test.eq(ambig.error.retriable, true)
            test.eq(ambig.error.scope, "provider")

            -- Deterministic 400 -> item-scoped invalid_request (retriable=false)
            local bad400, b_err = sink.write({
                origin = "auto-1",
                config = { connection_id = "conn-1" },
                sink_op = "upsert",
                idempotency_key = "k-6",
                input = { event_type = "ET-BAD400", invitee_email = "lead@acme.com" },
            }, { service = mock_svc })
            test.is_nil(b_err)
            assert_valid_sink_output(bad400)
            test.is_false(bad400.success)
            test.eq(bad400.error.code, "invalid_request")
            test.eq(bad400.error.retriable, false)
            test.eq(bad400.error.scope, "item")

            -- Broken connection config -> invalid_config scope=connection BEFORE item validation
            local broken_svc = {
                validate_connection = function()
                    return nil, errors.new({ kind = errors.INVALID, message = "corrupted access_token" })
                end,
            }
            local broken_res = sink.write({
                origin = "auto-1",
                config = { connection_id = "conn-bad" },
                sink_op = "upsert",
                idempotency_key = "k-7",
                input = { event_type = "not-even-validated-yet" },
            }, { service = broken_svc })
            assert_valid_sink_output(broken_res)
            test.is_false(broken_res.success)
            test.eq(broken_res.error.code, "invalid_config")
            test.eq(broken_res.error.scope, "connection")
        end)

        test.it("classifies post-2xx invalid or missing booking_url end-to-end (api -> service -> sink) as provider_unavailable retriable=true for at_most_once UNCERTAIN routing", function()
            local orig_http = api._http
            local orig_req = api._request
            local orig_comp = service._component
            api._request = api._send_raw
            service._component = {
                ACCESS = { READ = 1, WRITE = 2 },
                get_runtime_context = function()
                    return {
                        access_token = "cal-pat-e2e-sink",
                        access_mode = "read_write",
                    }, nil
                end,
            }

            local ok, run_err = pcall(function()
                -- Case A: HTTP 201 with evil non-calendly booking_url
                api._http = {
                    request = function(_m: string, url: string)
                        return {
                            status_code = 201,
                            url = url,
                            body = '{"resource":{"booking_url":"https://evil.example/phish","owner":"https://api.calendly.com/event_types/ET-1","owner_type":"EventType"}}',
                        }, nil
                    end,
                }
                -- Direct service caller gets non-retryable invalid_response (never double-mints)
                local direct_res, direct_err = service.create_scheduling_link("conn-e2e", {
                    event_type = "ET-1",
                    confirm = true,
                })
                test.is_nil(direct_err)
                test.is_false(direct_res.success)
                test.eq(direct_res.error_kind, "invalid_response")
                test.eq(direct_res.retryable, false)

                -- Sink maps invalid_response -> provider_unavailable (retriable=true, scope=provider) for at_most_once UNCERTAIN
                local sink_bad_url, sbu_err = sink.write({
                    origin = "auto-e2e",
                    config = { connection_id = "conn-e2e" },
                    sink_op = "upsert",
                    idempotency_key = "k-e2e-1",
                    input = { event_type = "ET-1" },
                })
                test.is_nil(sbu_err)
                assert_valid_sink_output(sink_bad_url)
                test.is_false(sink_bad_url.success)
                test.eq(sink_bad_url.error.code, "provider_unavailable")
                test.eq(sink_bad_url.error.retriable, true)
                test.eq(sink_bad_url.error.scope, "provider")

                -- Case B: HTTP 201 omitting booking_url completely
                api._http = {
                    request = function(_m: string, url: string)
                        return {
                            status_code = 201,
                            url = url,
                            body = '{"resource":{"owner":"https://api.calendly.com/event_types/ET-1","owner_type":"EventType"}}',
                        }, nil
                    end,
                }
                local sink_missing, sm_err = sink.write({
                    origin = "auto-e2e",
                    config = { connection_id = "conn-e2e" },
                    sink_op = "upsert",
                    idempotency_key = "k-e2e-2",
                    input = { event_type = "ET-1" },
                })
                test.is_nil(sm_err)
                assert_valid_sink_output(sink_missing)
                test.is_false(sink_missing.success)
                test.eq(sink_missing.error.code, "provider_unavailable")
                test.eq(sink_missing.error.retriable, true)
                test.eq(sink_missing.error.scope, "provider")

                -- Case C: HTTP 201 with empty/whitespace resource.owner falls back to canonical owner_uri
                -- so dest_ref.owner is valid and subsequent re-delivery hits idempotent noop!
                for _, blank_owner in ipairs({ "", "   " }) do
                    local http_hits = 0
                    api._http = {
                        request = function(_m: string, url: string)
                            http_hits = http_hits + 1
                            return {
                                status_code = 201,
                                url = url,
                                body = '{"resource":{"booking_url":"https://calendly.com/d/one-time-owner-fb","owner":"' .. blank_owner .. '","owner_type":"EventType"}}',
                            }, nil
                        end,
                    }
                    local fb_res, fb_err = sink.write({
                        origin = "auto-e2e",
                        config = { connection_id = "conn-e2e" },
                        sink_op = "upsert",
                        idempotency_key = "k-e2e-fb-" .. tostring(#blank_owner),
                        input = { event_type = "ET-1" },
                    })
                    test.is_nil(fb_err)
                    assert_valid_sink_output(fb_res)
                    test.is_true(fb_res.success)
                    test.eq(fb_res.result, "created")
                    test.eq(fb_res.dest_ref.owner, "https://api.calendly.com/event_types/ET-1")
                    test.eq(http_hits, 1)

                    -- Immediate re-delivery with dest_ref MUST return noop with 0 extra POSTs!
                    local noop_res, noop_err = sink.write({
                        origin = "auto-e2e",
                        config = { connection_id = "conn-e2e" },
                        sink_op = "upsert",
                        idempotency_key = "k-e2e-fb-noop-" .. tostring(#blank_owner),
                        dest_ref = fb_res.dest_ref,
                        dest_version = fb_res.dest_version,
                        input = { event_type = "ET-1" },
                    })
                    test.is_nil(noop_err)
                    assert_valid_sink_output(noop_res)
                    test.is_true(noop_res.success)
                    test.eq(noop_res.result, "noop")
                    test.eq(http_hits, 1)
                end

                -- Case D: HTTP 201 with malformed/mismatched non-empty owner or unexpected owner_type
                -- MUST map to provider_unavailable (retriable=true, scope=provider) for at_most_once UNCERTAIN routing!
                local bad_owner_bodies = {
                    '{"resource":{"booking_url":"https://calendly.com/d/one-time-bad-owner","owner":"not-a-uri","owner_type":"EventType"}}',
                    '{"resource":{"booking_url":"https://calendly.com/d/one-time-wrong-owner","owner":"https://api.calendly.com/event_types/ET-OTHER","owner_type":"EventType"}}',
                    '{"resource":{"booking_url":"https://calendly.com/d/one-time-wrong-type","owner":"https://api.calendly.com/event_types/ET-1","owner_type":"User"}}',
                }
                for idx, bbody in ipairs(bad_owner_bodies) do
                    api._http = {
                        request = function(_m: string, url: string)
                            return { status_code = 201, url = url, body = bbody }, nil
                        end,
                    }
                    local bo_res, bo_err = sink.write({
                        origin = "auto-e2e",
                        config = { connection_id = "conn-e2e" },
                        sink_op = "upsert",
                        idempotency_key = "k-e2e-bad-owner-" .. tostring(idx),
                        input = { event_type = "ET-1" },
                    })
                    test.is_nil(bo_err)
                    assert_valid_sink_output(bo_res)
                    test.is_false(bo_res.success)
                    test.eq(bo_res.error.code, "provider_unavailable")
                    test.eq(bo_res.error.retriable, true)
                    test.eq(bo_res.error.scope, "provider")
                end
            end)

            api._http = orig_http
            api._request = orig_req
            service._component = orig_comp
            if not ok then error(run_err) end
        end)
    end)
end

return { run = test.run_cases(define_tests) }
