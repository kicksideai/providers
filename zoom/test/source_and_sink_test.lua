-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive unit tests for all 3 Zoom pullable sources (zoom_meetings,
-- zoom_recordings with 30-day multi-window chunking + watermark + seen_at_wm,
-- zoom_users), reconcile.pull_keys, and the at-most-once zoom_meeting writable
-- sink (operations: { upsert: {} }, strict output_schema DataError enum check,
-- dest_ref parity noop/PATCH update, missing meeting_id -> provider_unavailable
-- retriable=true, domain mismatch -> item invalid_request, and capacity
-- RATE_LIMITED pass-through).

local test = require("test")
local json = require("json")
local registry = require("registry")
local pull_core = require("pull_core")
local meeting_sink = require("meeting_sink")
local service = require("service")
local api = require("api")
local capacity_http = require("capacity_http")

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

local function define_tests()
    test.describe("zoom pullable sources, 30-day recording chunking, reconcile, and at-most-once meeting sink", function()
        test.it("pulls zoom_meetings and zoom_users in complete passes with stable pass_key, fixed-width UTC RFC3339NANO source_version, and reconcile.pull_keys", function()
            local fake_svc = {
                list_meetings = function(_cid: string, args: any)
                    if not args.next_page_token then
                        return {
                            success = true,
                            user_id = "me",
                            meetings = {
                                { id = "81000000001", uuid = "u-1", topic = "Page 1 Meeting", type = 2, start_time = "2026-06-01T10:00:00Z", created_at = "2026-05-20T08:00:00Z", duration = 30 },
                            },
                            next_page_token = "tok_page_2",
                        }, nil
                    end
                    return {
                        success = true,
                        user_id = "me",
                        meetings = {
                            { id = "81000000002", uuid = "u-2", topic = "Page 2 Meeting", type = 2, start_time = "2026-06-02T10:00:00Z", created_at = "2026-05-21T08:00:00Z", duration = 45 },
                        },
                        next_page_token = "",
                    }, nil
                end,
                list_users = function(_cid: string, args: any)
                    if not args.next_page_token then
                        return {
                            success = true,
                            users = {
                                { id = "usr_1", email = "ada@acme.com", display_name = "Ada", status = "active", created_at = "2025-01-01T00:00:00Z" },
                            },
                            next_page_token = "u_tok_2",
                        }, nil
                    end
                    return {
                        success = true,
                        users = {
                            { id = "usr_2", email = "grace@acme.com", display_name = "Grace", status = "active", created_at = "2025-02-01T00:00:00Z" },
                        },
                        next_page_token = "",
                    }, nil
                end,
            }

            -- zoom_meetings page 1 -> page 2 complete pass
            local p1, e1 = pull_core.pull("zoom_meetings", { config = { connection_id = "c1" }, limit = 1 }, { service = fake_svc })
            test.is_nil(e1)
            test.is_true(p1.success)
            test.is_true(p1.has_more)
            test.eq(p1.coverage.mode, "complete")
            test.is_false(p1.coverage.final)
            test.eq(#p1.items, 1)
            test.is_true(p1.items[1].source_version:match("^2026%-05%-20T08:00:00%.000000000Z|[0-9a-f]+$") ~= nil)

            local p2, e2 = pull_core.pull("zoom_meetings", { config = { connection_id = "c1" }, cursor = p1.next_cursor, limit = 1 }, { service = fake_svc })
            test.is_nil(e2)
            test.is_true(p2.success)
            test.is_false(p2.has_more)
            test.eq(p2.coverage.mode, "complete")
            test.is_true(p2.coverage.final)
            test.eq(p2.coverage.pass_key, p1.coverage.pass_key)
            test.eq(#p2.items, 1)

            -- Zoom lists only unexpired meetings and month-bounded recordings, so neither reconciles.
            for _, port_id in ipairs({ "kickside.zoom.source:zoom_meetings", "kickside.zoom.source:zoom_recordings" }) do
                test.is_nil(assert(registry.get(port_id)).data.reconcile, port_id)
            end

            -- Recurring meeting occurrences sharing numeric id="81000000001" with distinct uuids MUST NOT collide!
            local recurring_svc = {
                list_meetings = function()
                    return {
                        success = true,
                        user_id = "me",
                        meetings = {
                            { id = "81000000001", uuid = "occ-uuid-1", topic = "Weekly Standup", type = 8, start_time = "2026-06-01T10:00:00Z", created_at = "2026-05-01T08:00:00Z", duration = 30 },
                            { id = "81000000001", uuid = "occ-uuid-2", topic = "Weekly Standup", type = 8, start_time = "2026-06-08T10:00:00Z", created_at = "2026-05-01T08:00:00Z", duration = 30 },
                        },
                        next_page_token = "",
                    }, nil
                end,
            }
            local rp, rpe = pull_core.pull("zoom_meetings", { config = { connection_id = "c1" } }, { service = recurring_svc })
            test.is_nil(rpe); test.is_true(rp.success); test.eq(#rp.items, 2)
            test.eq(rp.items[1].item_key, "zoom:me:meeting:81000000001:occ-uuid-1")
            test.eq(rp.items[2].item_key, "zoom:me:meeting:81000000001:occ-uuid-2")
            test.is_true(rp.items[1].item_key ~= rp.items[2].item_key)

            -- zoom_users complete pass + pull_keys
            local u1, ue1 = pull_core.pull("zoom_users", { config = { connection_id = "c1" } }, { service = fake_svc })
            test.is_nil(ue1)
            test.is_true(u1.success)
            test.is_true(u1.has_more)
            test.eq(u1.coverage.mode, "complete")
            test.is_false(u1.coverage.final)

            local u2, ue2 = pull_core.pull("zoom_users", { config = { connection_id = "c1" }, cursor = u1.next_cursor }, { service = fake_svc })
            test.is_nil(ue2)
            test.is_true(u2.success)
            test.is_false(u2.has_more)
            test.is_true(u2.coverage.final)
            test.eq(u2.coverage.pass_key, u1.coverage.pass_key)

            -- Reconcile lists users of every status, whatever the source filter.
            local statuses: { string } = {}
            local keys_svc = {
                list_users = function(_cid: string, args: any)
                    statuses[#statuses + 1] = args.status
                    return { success = true, users = { { id = "usr_" .. args.status } }, next_page_token = "" }, nil
                end,
            }
            local listed: { string } = {}
            local cursor: any = nil
            repeat
                local uk, uke = pull_core.pull_keys("zoom_users", { config = { connection_id = "c1", user_status = "pending" }, cursor = cursor }, { service = keys_svc })
                test.is_nil(uke)
                test.is_true(uk.success)
                for _, key in ipairs(uk.keys) do listed[#listed + 1] = key.item_key end
                cursor = uk.next_cursor
            until not uk.has_more
            test.eq(table.concat(statuses, ","), "active,inactive,pending")
            test.eq(table.concat(listed, ","), "zoom:user:usr_active,zoom:user:usr_inactive,zoom:user:usr_pending")
        end)

        test.it("chunks zoom_recordings cleanly into <=30-day windows, deduplicates via watermark + seen_at_wm, and re-emits on transcript arrival", function()
            local seen_windows: { { from: string, to: string, tok: string? } } = {}
            local transcript_ready = false

            local fake_svc = {
                list_recordings = function(_cid: string, args: any)
                    seen_windows[#seen_windows + 1] = { from = args.from, to = args.to, tok = args.next_page_token }
                    if args.from == "2026-01-01" and args.to == "2026-01-30" then
                        return {
                            success = true,
                            user_id = "me",
                            recordings = {
                                { id = "811", uuid = "rec-jan", topic = "Jan Call", start_time = "2026-01-15T12:00:00Z", recording_count = 1, has_transcript = false, recording_files = { { id = "f1", file_type = "MP4", status = "completed" } }, transcript_files = {} },
                            },
                            next_page_token = "",
                        }, nil
                    elseif args.from == "2026-01-31" and args.to == "2026-03-01" then
                        -- Empty middle window: should return has_more=true AND retry_after_ms > 0!
                        return { success = true, user_id = "me", recordings = {}, next_page_token = "" }, nil
                    elseif args.from == "2026-03-02" and args.to == "2026-03-16" then
                        local files = { { id = "f2", file_type = "MP4", status = "completed" } }
                        local transcripts = {}
                        if transcript_ready then
                            local tf = { id = "f3", file_type = "TRANSCRIPT", recording_type = "audio_transcript", status = "completed" }
                            files[#files + 1] = tf
                            transcripts[#transcripts + 1] = tf
                        end
                        return {
                            success = true,
                            user_id = "me",
                            recordings = {
                                { id = "822", uuid = "rec-mar", topic = "Mar Call", start_time = "2026-03-10T14:00:00Z", recording_count = #files, has_transcript = transcript_ready, recording_files = files, transcript_files = transcripts },
                            },
                            next_page_token = "",
                        }, nil
                    elseif args.from == "2026-03-07" and args.to == "2026-03-16" then
                        local files = { { id = "f2", file_type = "MP4", status = "completed" } }
                        local transcripts = {}
                        if transcript_ready then
                            local tf = { id = "f3", file_type = "TRANSCRIPT", recording_type = "audio_transcript", status = "completed" }
                            files[#files + 1] = tf
                            transcripts[#transcripts + 1] = tf
                        end
                        return {
                            success = true,
                            user_id = "me",
                            recordings = {
                                { id = "822", uuid = "rec-mar", topic = "Mar Call", start_time = "2026-03-10T14:00:00Z", recording_count = #files, has_transcript = transcript_ready, recording_files = files, transcript_files = transcripts },
                            },
                            next_page_token = "",
                        }, nil
                    end
                    return { success = true, user_id = "me", recordings = {}, next_page_token = "" }, nil
                end,
            }

            -- 75-day backfill (2026-01-01 to 2026-03-16) splits into 3 chunks:
            --   Chunk 1: 2026-01-01..2026-01-30
            --   Chunk 2: 2026-01-31..2026-03-01 (empty -> retry_after_ms set!)
            --   Chunk 3: 2026-03-02..2026-03-16 (finalizes watermark_ts & seen_at_wm!)
            local c1, e1 = pull_core.pull("zoom_recordings", {
                config = { connection_id = "c1", backfill_since = "2026-01-01" },
            }, { service = fake_svc, now_date = "2026-03-16" })
            test.is_nil(e1); test.is_true(c1.success); test.is_true(c1.has_more); test.eq(#c1.items, 1)
            test.eq(c1.coverage.mode, "delta")

            local c2, e2 = pull_core.pull("zoom_recordings", {
                config = { connection_id = "c1", backfill_since = "2026-01-01" },
                cursor = c1.next_cursor,
            }, { service = fake_svc, now_date = "2026-03-16" })
            test.is_nil(e2); test.is_true(c2.success); test.is_true(c2.has_more); test.eq(#c2.items, 0)
            test.is_true(tonumber(c2.retry_after_ms) > 0, "empty page with has_more=true MUST include retry_after_ms")

            local c3, e3 = pull_core.pull("zoom_recordings", {
                config = { connection_id = "c1", backfill_since = "2026-01-01" },
                cursor = c2.next_cursor,
            }, { service = fake_svc, now_date = "2026-03-16" })
            test.is_nil(e3); test.is_true(c3.success); test.is_false(c3.has_more); test.eq(#c3.items, 1)
            test.eq(c3.next_cursor.watermark_ts, "2026-03-10T14:00:00.000000000Z")
            test.not_nil(c3.next_cursor.seen_at_wm["rec-mar"])

            test.eq(#seen_windows, 3)
            test.eq(seen_windows[1].from, "2026-01-01"); test.eq(seen_windows[1].to, "2026-01-30")
            test.eq(seen_windows[2].from, "2026-01-31"); test.eq(seen_windows[2].to, "2026-03-01")
            test.eq(seen_windows[3].from, "2026-03-02"); test.eq(seen_windows[3].to, "2026-03-16")

            -- Next poll without changes: seen_at_wm deduplicates rec-mar -> 0 items!
            local c4, e4 = pull_core.pull("zoom_recordings", {
                config = { connection_id = "c1", backfill_since = "2026-01-01" },
                cursor = c3.next_cursor,
            }, { service = fake_svc, now_date = "2026-03-16" })
            test.is_nil(e4); test.is_true(c4.success); test.is_false(c4.has_more); test.eq(#c4.items, 0)

            -- Transcript arrives -> version changes -> re-emits rec-mar cleanly!
            transcript_ready = true
            local c5, e5 = pull_core.pull("zoom_recordings", {
                config = { connection_id = "c1", backfill_since = "2026-01-01" },
                cursor = c4.next_cursor,
            }, { service = fake_svc, now_date = "2026-03-16" })
            test.is_nil(e5); test.is_true(c5.success); test.eq(#c5.items, 1)
            test.is_true(c5.items[1].payload.has_transcript)
            test.is_true(c5.items[1].source_version ~= c3.items[1].source_version)

            -- Regression test (Finding 1): Late-arriving transcript for an EARLIER meeting (10:00Z < watermark 14:00Z)!
            -- Poll 1 sees Meeting A (10:00Z, transcript pending) + Meeting B (14:00Z, complete) -> watermark_ts = 14:00Z.
            -- Poll 2 sees Meeting A's completed transcript (10:00Z < 14:00Z) -> EMITS Meeting A without re-emitting unchanged Meeting B!
            local mtg_a_transcript_done = false
            local late_svc = {
                list_recordings = function(_cid: string, args: any)
                    local a_files = { { id = "a-mp4", file_type = "MP4", status = "completed" } }
                    local a_tr = {}
                    if mtg_a_transcript_done then
                        local tf = { id = "a-vtt", file_type = "TRANSCRIPT", recording_type = "audio_transcript", status = "completed" }
                        a_files[#a_files + 1] = tf
                        a_tr[#a_tr + 1] = tf
                    end
                    return {
                        success = true,
                        user_id = "me",
                        recordings = {
                            { id = "901", uuid = "rec-a-10am", topic = "Morning Meeting A", start_time = "2026-03-10T10:00:00Z", recording_count = #a_files, has_transcript = mtg_a_transcript_done, recording_files = a_files, transcript_files = a_tr },
                            { id = "902", uuid = "rec-b-2pm", topic = "Afternoon Meeting B", start_time = "2026-03-10T14:00:00Z", recording_count = 2, has_transcript = true, recording_files = { { id = "b-mp4", file_type = "MP4", status = "completed" }, { id = "b-vtt", file_type = "TRANSCRIPT", recording_type = "audio_transcript", status = "completed" } }, transcript_files = { { id = "b-vtt", file_type = "TRANSCRIPT", recording_type = "audio_transcript", status = "completed" } } },
                        },
                        next_page_token = "",
                    }, nil
                end,
            }
            local lp1, lpe1 = pull_core.pull("zoom_recordings", {
                config = { connection_id = "c1", backfill_since = "2026-03-01" },
            }, { service = late_svc, now_date = "2026-03-10" })
            test.is_nil(lpe1); test.is_true(lp1.success); test.eq(#lp1.items, 2)
            test.eq(lp1.next_cursor.watermark_ts, "2026-03-10T14:00:00.000000000Z")
            test.not_nil(lp1.next_cursor.seen_at_wm["rec-a-10am"])
            test.not_nil(lp1.next_cursor.seen_at_wm["rec-b-2pm"])

            -- Meeting A's transcript completes later while watermark_ts is already 14:00Z!
            mtg_a_transcript_done = true
            local lp2, lpe2 = pull_core.pull("zoom_recordings", {
                config = { connection_id = "c1", backfill_since = "2026-03-01" },
                cursor = lp1.next_cursor,
            }, { service = late_svc, now_date = "2026-03-10" })
            test.is_nil(lpe2); test.is_true(lp2.success)
            test.eq(#lp2.items, 1, "MUST emit Meeting A when its late transcript completes, without re-emitting Meeting B")
            test.eq(lp2.items[1].payload.uuid, "rec-a-10am")
            test.is_true(lp2.items[1].payload.has_transcript)

            -- Verify default recording pull without backfill_since uses a single 30-day inclusive window [today-29, today] (1 API call)!
            local def_windows: { { from: string, to: string } } = {}
            local def_rec_svc = {
                list_recordings = function(_cid: string, args: any)
                    def_windows[#def_windows + 1] = { from = args.from, to = args.to }
                    return { success = true, user_id = "me", recordings = {}, next_page_token = "" }, nil
                end,
            }
            local dw_res, dw_err = pull_core.pull("zoom_recordings", {
                config = { connection_id = "c1" },
            }, { service = def_rec_svc, now_date = "2026-03-30" })
            test.is_nil(dw_err); test.is_true(dw_res.success); test.is_false(dw_res.has_more)
            test.eq(#def_windows, 1)
            test.eq(def_windows[1].from, "2026-03-01")
            test.eq(def_windows[1].to, "2026-03-30")

            -- Poll 3 with no further changes emits 0 items
            local lp3, lpe3 = pull_core.pull("zoom_recordings", {
                config = { connection_id = "c1", backfill_since = "2026-03-01" },
                cursor = lp2.next_cursor,
            }, { service = late_svc, now_date = "2026-03-10" })
            test.is_nil(lpe3); test.is_true(lp3.success); test.eq(#lp3.items, 0)
        end)

        test.it("validates zoom_meeting writable sink schema, operations, dest_ref parity noop/PATCH, missing meeting_id -> provider_unavailable, and domain mismatch -> invalid_request", function()
            -- Port & binding schema checks
            local port = assert(registry.get("kickside.zoom.sink:zoom_meeting"))
            local binding = assert(registry.get("kickside.zoom.sink:zoom_meeting_sink"))
            test.eq(binding.meta.delivery, "at_most_once")
            test.eq(binding.meta.input_shape, "record")
            test.not_nil(port.data.operations.upsert)
            test.is_nil(port.data.operations.delete)
            test.is_nil(port.data.operations.list_keys)

            local out_schema = assert(json.decode(port.data.output_schema))
            test.is_false(out_schema.additionalProperties)
            for _, code in ipairs(out_schema.properties.error.properties.code.enum) do
                test.is_true(VALID_DATA_ERROR_CODES[code], "invalid DataError code in output_schema: " .. tostring(code))
            end

            local base_req = {
                origin = "automation:zoom-sync-1",
                idempotency_key = "idem-1",
                sink_op = "upsert",
                config = { connection_id = "c1" },
                input = {
                    topic = "Weekly Sync",
                    start_time = "2026-06-05T15:00:00Z",
                    duration = 30,
                    timezone = "UTC",
                },
            }

            local current_meeting = {
                id = "81234567890",
                topic = "Weekly Sync",
                type = 2,
                start_time = "2026-06-05T15:00:00Z",
                duration = 30,
                timezone = "UTC",
                agenda = "Existing agenda",
                created_at = "2026-06-01T00:00:00Z",
            }
            local patch_called = 0
            local fake_svc = {
                validate_connection = function()
                    return { component_id = "c1", default_user_id = "me", access_mode = "read_write" }, nil
                end,
                create_meeting = function()
                    return {
                        success = true,
                        user_id = "me",
                        meeting = current_meeting,
                    }, nil
                end,
                get_meeting = function()
                    return {
                        success = true,
                        meeting = current_meeting,
                    }, nil
                end,
                update_meeting = function(_cid: string, args: any)
                    patch_called = patch_called + 1
                    if args.topic ~= nil then current_meeting.topic = args.topic end
                    if args.type ~= nil then current_meeting.type = args.type end
                    if args.start_time ~= nil then current_meeting.start_time = args.start_time end
                    if args.duration ~= nil then current_meeting.duration = args.duration end
                    if args.timezone ~= nil then current_meeting.timezone = args.timezone end
                    if args.agenda ~= nil then current_meeting.agenda = args.agenda end
                    return { success = true, meeting_id = "81234567890", updated = true }, nil
                end,
            }

            -- 1) Create -> created with dest_ref { meeting_id, user_id }
            local r_cr, e_cr = meeting_sink.write(base_req, { service = fake_svc })
            test.is_nil(e_cr); test.is_true(r_cr.success); test.eq(r_cr.result, "created")
            test.eq(r_cr.dest_ref.meeting_id, "81234567890"); test.eq(r_cr.dest_ref.user_id, "me")

            -- 2) dest_ref unchanged -> noop (ZERO PATCH calls!)
            local noop_req = {
                origin = base_req.origin,
                idempotency_key = "idem-2",
                sink_op = "upsert",
                config = base_req.config,
                input = base_req.input,
                dest_ref = { meeting_id = "81234567890", user_id = "me" },
            }
            local r_np, e_np = meeting_sink.write(noop_req, { service = fake_svc })
            test.is_nil(e_np); test.is_true(r_np.success); test.eq(r_np.result, "noop")
            test.eq(patch_called, 0)

            -- 3) dest_ref changed with OMITTED optional fields (duration, timezone, agenda, type omitted) -> PATCH -> updated
            --    AND subsequent noop returns the EXACT SAME dest_version! (Finding 2 - R3)
            local sparse_upd_req = {
                origin = base_req.origin,
                idempotency_key = "idem-3",
                sink_op = "upsert",
                config = base_req.config,
                input = { topic = "Updated Sync" },
                dest_ref = { meeting_id = "81234567890", user_id = "me" },
            }
            local r_up, e_up = meeting_sink.write(sparse_upd_req, { service = fake_svc })
            test.is_nil(e_up); test.is_true(r_up.success); test.eq(r_up.result, "updated")
            test.eq(patch_called, 1)

            local r_post_noop, e_post_noop = meeting_sink.write({
                origin = base_req.origin,
                idempotency_key = "idem-3b",
                sink_op = "upsert",
                config = base_req.config,
                input = { topic = "Updated Sync" },
                dest_ref = { meeting_id = "81234567890", user_id = "me" },
            }, { service = fake_svc })
            test.is_nil(e_post_noop); test.is_true(r_post_noop.success); test.eq(r_post_noop.result, "noop")
            test.eq(patch_called, 1)
            test.eq(r_up.dest_version, r_post_noop.dest_version, "updated dest_version MUST match subsequent noop dest_version identically")

            -- 4) Missing meeting_id after 2xx POST -> contract-valid provider_unavailable retriable=true!
            local missing_id_svc = {
                validate_connection = fake_svc.validate_connection,
                create_meeting = function() return { success = true, user_id = "me", meeting = {} }, nil end,
            }
            local r_un, e_un = meeting_sink.write(base_req, { service = missing_id_svc })
            test.is_nil(e_un); test.is_false(r_un.success)
            test.eq(r_un.error.code, "provider_unavailable")
            test.is_true(VALID_DATA_ERROR_CODES[r_un.error.code])
            test.is_true(r_un.error.retriable)
            test.eq(r_un.error.scope, "provider")

            -- 5) Domain allowlist mismatch (PERMISSION_DENIED code=host_domain_not_allowed) -> item-scoped invalid_request (retriable=false)
            local dom_svc = {
                validate_connection = fake_svc.validate_connection,
                create_meeting = function()
                    return nil, errors.new({
                        kind = errors.PERMISSION_DENIED,
                        message = "host email domain 'evil.com' is not permitted by allowed_host_domains",
                        details = { code = "host_domain_not_allowed", domain = "evil.com" },
                    })
                end,
            }
            local r_dom, e_dom = meeting_sink.write(base_req, { service = dom_svc })
            test.is_nil(e_dom); test.is_false(r_dom.success)
            test.eq(r_dom.error.code, "invalid_request")
            test.is_false(r_dom.error.retriable)
            test.eq(r_dom.error.scope, "item")

            -- 5b) read_only mode returns structured DataError conforming strictly to output_schema (NOT untyped RPC error)
            local ro_svc = {
                validate_connection = function()
                    return nil, errors.new({
                        kind = errors.PERMISSION_DENIED,
                        message = "Zoom connection is configured in read-only mode",
                        details = { code = "read_only" },
                    })
                end,
            }
            local r_ro, e_ro = meeting_sink.write(base_req, { service = ro_svc })
            test.is_nil(e_ro)
            test.is_false(r_ro.success)
            test.is_nil(r_ro.result)
            test.is_nil(r_ro.dest_ref)
            test.eq(r_ro.error.code, "permission_denied")
            test.is_true(VALID_DATA_ERROR_CODES[r_ro.error.code])
            test.is_false(r_ro.error.retriable)
            test.eq(r_ro.error.scope, "connection")

            -- 5c) validate_connection returning errors.INTERNAL (or unknown error) maps consistently to provider_unavailable (retriable=true, scope="provider")
            local int_svc = {
                validate_connection = function()
                    return nil, errors.new({ kind = errors.INTERNAL, message = "storage encryption subsystem failure" })
                end,
            }
            local r_int, e_int = meeting_sink.write(base_req, { service = int_svc })
            test.is_nil(e_int)
            test.is_false(r_int.success)
            test.is_nil(r_int.result)
            test.is_nil(r_int.dest_ref)
            test.eq(r_int.error.code, "provider_unavailable")
            test.is_true(VALID_DATA_ERROR_CODES[r_int.error.code])
            test.is_true(r_int.error.retriable)
            test.eq(r_int.error.scope, "provider")

            -- 6) Live api._capacity_wrap -> capacity-scoped errors.RATE_LIMITED passes through BOTH pull_core AND meeting_sink!
            local saved_cap = api._capacity_wrap
            local saved_cmp = service._component
            local ok_cap, cap_err_run = pcall(function()
                service._component = {
                    ACCESS = { READ = 1, WRITE = 2 },
                    get_runtime_context = function()
                        return { access_token = "zoom-cap-tok", access_mode = "read_write", default_user_id = "me" }, nil
                    end,
                }
                local cap_err = capacity_http.rate_limit("Zoom connection throttled", 4500, 1799999999000)
                api._capacity_wrap = function(_op: any, _id_fn: any)
                    return function() return nil, cap_err end
                end

                local pull_res, pull_err = pull_core.pull("zoom_meetings", {
                    cursor = nil,
                    config = { connection_id = "c1" },
                })
                test.is_nil(pull_res)
                test.is_true(errors.is(pull_err, errors.RATE_LIMITED))
                local pdet = (pull_err :: any):details()
                test.eq(pdet.scope, "capacity")
                test.eq(pdet.code, "provider_capacity")
                test.eq(pdet.retry_at_ms, 1799999999000)

                local sink_res, sink_err = meeting_sink.write(base_req)
                test.is_nil(sink_res)
                test.is_true(errors.is(sink_err, errors.RATE_LIMITED))
                local sdet = (sink_err :: any):details()
                test.eq(sdet.scope, "capacity")
                test.eq(sdet.code, "provider_capacity")
            end)
            api._capacity_wrap = saved_cap
            service._component = saved_cmp
            if not ok_cap then error(cap_err_run) end
        end)
    end)
end

return { run = test.run_cases(define_tests) }
