-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Deep server-side soak, memory/process lifecycle, stale-subscriber TTL eviction,
-- Tiptap Y.XmlFragment crash/idle data-safety, and DB compaction verification
-- on BOTH SQLite and PostgreSQL.

local test = require("test")
local uuid = require("uuid")
local time = require("time")
local process = require("process")
local json = require("json")
local base64 = require("base64")
local store = require("store")
local documents = require("documents")
local document_live = require("document_live")
local room_client = require("room_client")
local yrs = require("yrs_engine")
local ops = require("ops")

-- Real Yjs v1 binary update produced by yjs@13 populating Y.XmlFragment("default")
-- with <paragraph>Tiptap live content</paragraph> (NOT Y.Text("content")).
local function make_tiptap_xml_update_bytes(): string
    local raw = base64.decode("AQMBAAcBB2RlZmF1bHQDCXBhcmFncmFwaAcAAQAGBAABARNUaXB0YXAgbGl2ZSBjb250ZW50AA==")
    return raw :: string
end

local function make_store(tag: string): (string, string)
    local cid = uuid.v7()
    local sid, err = store.create_store(cid, "text-embedding-3-small", {}, {
        kb_type = "document",
        name = "soak-" .. tag,
    })
    test.is_nil(err)
    test.not_nil(sid)
    return cid, sid :: string
end

local function count_active_rooms(store_id: string, node_ids: { string }): integer
    local alive = 0
    for _, nid in ipairs(node_ids) do
        local pid = process.registry.lookup(room_client.room_name(store_id, nid))
        if pid ~= nil then alive = alive + 1 end
    end
    return alive
end

local function wait_zero_rooms(store_id: string, node_ids: { string }, timeout_ms: integer): integer
    local deadline = time.now():unix_nano() + timeout_ms * 1000000
    local alive = count_active_rooms(store_id, node_ids)
    while alive > 0 and time.now():unix_nano() < deadline do
        time.sleep("40ms")
        alive = count_active_rooms(store_id, node_ids)
    end
    return alive
end

local function count_pending_update_rows(store_id: string, node_id: string): integer
    local db, err = ops.get_db()
    test.is_nil(err)
    local rows, qerr = db:query(
        "SELECT COUNT(*) AS cnt FROM kb10_document_updates WHERE store_id = $1 AND node_id = $2",
        { store_id, node_id }
    )
    db:release()
    test.is_nil(qerr)
    return math.floor(tonumber(rows and rows[1] and rows[1].cnt) or 0)
end

local function define_tests()
    test.describe("Document editing server soak, stale-TTL eviction, Tiptap data-safety & compaction", function()
        test.it("1. 50-doc rapid open/edit/settle/leave soak reclaims 100% of doc_room processes and compacts DB rows", function()
            local cid, sid = make_store("50docs")
            local nids: { string } = {}
            local t0 = time.now():unix_nano()

            for i = 1, 50 do
                local doc, derr = documents.create(sid, {
                    title = "Soak Doc " .. tostring(i),
                    content = "# Soak Doc " .. tostring(i) .. "\n\nBaseline body.",
                    actor_id = "user-soak",
                })
                test.is_nil(derr)
                nids[i] = doc.node_id

                local j, jerr = room_client.call(sid, doc.node_id, "join", {
                    actor_id = "user-soak",
                    can_write = true,
                    name = "Soak User",
                }, { idle_exit_ms = 60, presence_ttl_ms = 5000, compact_count = 5 })
                test.is_nil(jerr)
                test.is_true(j.ok)

                local ed, eerr = room_client.call(sid, doc.node_id, "apply_agent_edit", {
                    actor_id = "user-soak",
                    can_write = true,
                    content = "# Soak Doc " .. tostring(i) .. "\n\nUpdated body cycle " .. tostring(i) .. ".",
                    settle = true,
                })
                test.is_nil(eerr)
                test.is_true(ed.ok)

                local lv, lerr = room_client.call(sid, doc.node_id, "leave", { actor_id = "user-soak" })
                test.is_nil(lerr)
                test.is_true(lv.ok)
            end

            local remaining = wait_zero_rooms(sid, nids, 8000)
            local elapsed_ms = math.floor((time.now():unix_nano() - t0) / 1000000)
            local total_uncompacted = 0
            for _, nid in ipairs(nids) do
                total_uncompacted = total_uncompacted + count_pending_update_rows(sid, nid)
            end
            print("SOAK_50_DOCS=" .. json.encode({
                docs = 50,
                elapsed_ms = elapsed_ms,
                active_rooms_after_idle = remaining,
                pending_update_rows = total_uncompacted,
            }))
            store.delete_store(cid)
            test.eq(remaining, 0)
            test.eq(total_uncompacted, 0)
        end)

        test.it("2. 20 abrupt-disconnect Tiptap Y.XmlFragment tabs evict via presence TTL, auto-exit to 0, and NEVER wipe settled Markdown", function()
            local cid, sid = make_store("abrupt-tiptap")
            local nids: { string } = {}
            local xml_seed = make_tiptap_xml_update_bytes()
            local _, val_err = yrs.validate_update(xml_seed, yrs.MAX_SNAPSHOT_BYTES, yrs.MAX_BLOCKS)
            test.is_nil(val_err)
            -- Confirm yrs.read_text sees empty string on Y.XmlFragment("default"),
            -- reproducing the exact Tiptap CRDT shape that must never overwrite kb10_nodes.content!
            local legacy_txt, r_err = yrs.read_text(xml_seed)
            test.is_nil(r_err)
            test.eq(legacy_txt, "")

            local opened = 0
            for i = 1, 20 do
                local body = "# Crucial Contract " .. tostring(i) .. "\n\nMust survive abrupt tab close intact."
                local doc, derr = documents.create(sid, {
                    title = "Contract " .. tostring(i),
                    content = body,
                    actor_id = "tab-crasher",
                })
                test.is_nil(derr)
                nids[i] = doc.node_id

                -- Join as Tiptap client, seed Y.XmlFragment("default"), apply an update, then
                -- SIMULATE ABRUPT TAB CRASH (NO /live/leave, NO /live/settle!).
                local j, jerr = room_client.call(sid, doc.node_id, "join", {
                    actor_id = "tab-crasher",
                    can_write = true,
                    format = "tiptap",
                    name = "Tab Crasher",
                }, { idle_exit_ms = 80, settle_idle_ms = 120, presence_ttl_ms = 450, presence_sweep_ms = 80 })
                test.is_nil(jerr)
                test.is_true(j.ok)

                local sd, serr = room_client.call(sid, doc.node_id, "seed", {
                    actor_id = "tab-crasher",
                    can_write = true,
                    update_bytes = xml_seed,
                })
                test.is_nil(serr)
                test.is_true(sd.ok)

                local up, uerr = room_client.call(sid, doc.node_id, "apply_update", {
                    actor_id = "tab-crasher",
                    can_write = true,
                    update_bytes = xml_seed,
                })
                test.is_nil(uerr)
                test.is_true(up.ok)
                -- The room is alive with 1 subscriber when its tab crashes; its presence TTL runs from here.
                opened = opened + count_active_rooms(sid, { doc.node_id })
            end
            test.eq(opened, 20)

            -- Wait for stale presence TTL sweep (140ms) + idle_exit (60ms) -> ALL 20 MUST auto-exit to 0!
            local remaining = wait_zero_rooms(sid, nids, 8000)
            test.eq(remaining, 0)

            -- Verify ZERO data loss: every single doc settled real Tiptap Markdown
            -- via yrs.read_markdown AND compacted its live snapshot (0 pending rows)!
            local intact = 0
            local pending_total = 0
            for _, nid in ipairs(nids) do
                local after, gerr = documents.get(sid, nid)
                test.is_nil(gerr)
                test.not_nil(after)
                if tostring(after.content):find("Tiptap live content", 1, true) ~= nil then
                    intact = intact + 1
                end
                local live, lerr = document_live.load(sid, nid)
                test.is_nil(lerr)
                test.is_true(#(live.snapshot or "") > 0)
                test.eq(live.settled_seq, live.head_seq)
                pending_total = pending_total + count_pending_update_rows(sid, nid)
            end
            print("SOAK_ABRUPT_TIPTAP_20=" .. json.encode({
                docs = 20,
                active_rooms_after_ttl = remaining,
                markdown_intact = intact,
                pending_update_rows = pending_total,
            }))
            store.delete_store(cid)
            test.eq(intact, 20)
            test.eq(pending_total, 0)
        end)

        test.it("3. 2-editor 500-delta rapid burst compacts cleanly, stays bounded, and exits cleanly to 0 rooms", function()
            local cid, sid = make_store("burst-500")
            local doc, derr = documents.create(sid, {
                title = "Burst Doc",
                content = "# Burst Doc\n\nStart.",
                actor_id = "ed-1",
            })
            test.is_nil(derr)

            local cfg = { compact_count = 50, idle_exit_ms = 60, presence_ttl_ms = 5000 }
            local j1, j1e = room_client.call(sid, doc.node_id, "join", { actor_id = "ed-1", can_write = true, name = "Ann" }, cfg)
            test.is_nil(j1e); test.is_true(j1.ok)
            local j2, j2e = room_client.call(sid, doc.node_id, "join", { actor_id = "ed-2", can_write = true, name = "Ben" }, cfg)
            test.is_nil(j2e); test.is_true(j2.ok)

            -- Generate a tiny valid 1-keystroke Yjs delta
            local seed_snap = yrs.seed_text("# Burst Doc\n\nStart.", 1)
            local tiny_delta = yrs.apply_text_edit(seed_snap :: string, "# Burst Doc\n\nStart.!", 77)
            test.not_nil(tiny_delta)

            local t0 = time.now():unix_nano()
            for k = 1, 500 do
                local who = (k % 2 == 1) and "ed-1" or "ed-2"
                local res, err = room_client.call(sid, doc.node_id, "apply_update", {
                    actor_id = who,
                    can_write = true,
                    update_bytes = tiny_delta,
                })
                test.is_nil(err)
                test.is_true(res.ok)
            end
            local burst_ms = math.floor((time.now():unix_nano() - t0) / 1000000)

            local st, serr = room_client.call(sid, doc.node_id, "stats", {})
            test.is_nil(serr)
            test.eq(st.hot_path_updates, 500)
            test.is_true(st.compactions >= 9) -- 500 / 50 = 10 compactions

            local settled, set_err = room_client.call(sid, doc.node_id, "settle", {
                actor_id = "ed-1",
                can_write = true,
                content = "# Burst Doc\n\nSettled after 500 deltas.",
            })
            test.is_nil(set_err)
            test.is_true(settled.ok)

            room_client.call(sid, doc.node_id, "leave", { actor_id = "ed-1" })
            room_client.call(sid, doc.node_id, "leave", { actor_id = "ed-2" })
            local remaining = wait_zero_rooms(sid, { doc.node_id }, 5000)
            local db_rows = count_pending_update_rows(sid, doc.node_id)

            print("SOAK_BURST_500=" .. json.encode({
                deltas = 500,
                elapsed_ms = burst_ms,
                ms_per_delta = math.floor((burst_ms / 500) * 1000) / 1000,
                compactions = st.compactions,
                db_update_rows_after_compaction = db_rows,
                active_rooms_after_leave = remaining,
            }))
            store.delete_store(cid)
            test.eq(remaining, 0)
            test.eq(db_rows, 0)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
