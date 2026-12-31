-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- TDD tests for yrs-wasm Y.XmlFragment("default") -> Markdown serialization and
-- the low-pressure dirty-document reconciliation sweeper on BOTH SQLite and PG.

local test = require("test")
local uuid = require("uuid")
local time = require("time")
local process = require("process")
local base64 = require("base64")
local store = require("store")
local documents = require("documents")
local document_live = require("document_live")
local room_client = require("room_client")
local doc_reconciler = require("doc_reconciler")
local yrs = require("yrs_engine")
local ops = require("ops")

-- Real Yjs v1 binary update produced by yjs@13 populating Y.XmlFragment("default")
-- with <paragraph>Tiptap live content</paragraph>.
local function tiptap_live_bytes(): string
    return (base64.decode("AQMBAAcBB2RlZmF1bHQDCXBhcmFncmFwaAcAAQAGBAABARNUaXB0YXAgbGl2ZSBjb250ZW50AA==") :: string)
end

local function make_store(tag: string): (string, string)
    local cid = uuid.v7()
    local sid, err = store.create_store(cid, "text-embedding-3-small", {}, {
        kb_type = "document",
        name = "reconcile-" .. tag,
    })
    test.is_nil(err)
    test.not_nil(sid)
    return cid, sid :: string
end

local function wait_room_exited(store_id: string, node_id: string, timeout_ms: integer): boolean
    local rname = room_client.room_name(store_id, node_id)
    local deadline = time.now():unix_nano() + timeout_ms * 1000000
    while process.registry.lookup(rname) ~= nil and time.now():unix_nano() < deadline do
        time.sleep("30ms")
    end
    return process.registry.lookup(rname) == nil
end

local function count_pending_updates(store_id: string, node_id: string): integer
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
    test.describe("yrs-wasm read_markdown & low-pressure dirty-document reconciler", function()
        test.it("1. yrs.read_markdown decodes real browser Y.XmlFragment('default') AND falls back to Y.Text('content')", function()
            local xml_bytes = tiptap_live_bytes()
            local md, err = yrs.read_markdown(xml_bytes)
            test.is_nil(err)
            test.eq(md, "Tiptap live content")

            -- Legacy read_text stays backward-compatible (returns "" on XmlFragment)
            local legacy_only, lerr = yrs.read_text(xml_bytes)
            test.is_nil(lerr)
            test.eq(legacy_only, "")

            -- Legacy Y.Text("content") works seamlessly via read_markdown too
            local ytext_bytes, serr = yrs.seed_text("# Heading\n\nLegacy paragraph.", 1)
            test.is_nil(serr)
            local md2, err2 = yrs.read_markdown(ytext_bytes :: string)
            test.is_nil(err2)
            test.eq(md2, "# Heading\n\nLegacy paragraph.")
        end)

        test.it("2. reconciler settles an unopened post-crash Tiptap dirty doc, skips active editors, compacts DB rows, and exits cleanly", function()
            local cid, sid = make_store("crash-recovery")
            local xml_bytes = tiptap_live_bytes()

            -- Doc A: simulates an UNOPENED post-crash Tiptap document left dirty
            -- in kb10_document_live + kb10_document_updates (head_seq=1 > settled_seq=0,
            -- NO active doc_room running!).
            local doc_crash, err_a = documents.create(sid, {
                title = "Post-Crash Spec",
                content = "# Post-Crash Spec\n\nOriginal v1 body.",
                actor_id = "user-ann",
            })
            test.is_nil(err_a)
            local ok_app, app_err = document_live.append_update(sid, doc_crash.node_id, 1, "user-ann", "human", xml_bytes)
            test.is_nil(app_err)
            test.is_true(ok_app)
            -- Confirm zero doc_room is running for Doc A
            local pid_a = process.registry.lookup(room_client.room_name(sid, doc_crash.node_id))
            test.is_nil(pid_a)

            -- Doc B: actively being edited right now (must be SKIPPED by reconciler!)
            local doc_active, err_b = documents.create(sid, {
                title = "Actively Edited Spec",
                content = "# Actively Edited Spec\n\nStill typing.",
                actor_id = "user-ben",
            })
            test.is_nil(err_b)
            local j, jerr = room_client.call(sid, doc_active.node_id, "join", {
                actor_id = "user-ben",
                can_write = true,
                format = "tiptap",
                name = "Ben",
            }, { idle_exit_ms = 80, presence_ttl_ms = 10000 })
            test.is_nil(jerr)
            test.is_true(j.ok)
            local u, uerr = room_client.call(sid, doc_active.node_id, "apply_update", {
                actor_id = "user-ben",
                can_write = true,
                update_bytes = xml_bytes,
            })
            test.is_nil(uerr)
            test.is_true(u.ok)

            -- Cooldown guard: high cooldown (3600s) returns 0 rows (skips recently touched docs)
            local cool_rows, cool_err = document_live.list_dirty_for_reconcile(3600, 10)
            test.is_nil(cool_err)
            local saw_a_under_cooldown = false
            for _, r in ipairs(cool_rows or {}) do
                if r.node_id == doc_crash.node_id then saw_a_under_cooldown = true end
            end
            test.eq(saw_a_under_cooldown, false)

            -- Run low-pressure reconciler pass with cooldown=0
            local stats, rec_err = doc_reconciler.reconcile_once({
                cooldown_sec = 0,
                batch_limit = 10,
                pace_ms = 0,
                idle_exit_ms = 60,
            })
            test.is_nil(rec_err)
            test.not_nil(stats)
            test.is_true(stats.reconciled >= 1)
            test.is_true(stats.skipped_active >= 1)
            test.eq(stats.failed, 0)

            -- Verify Doc A (post-crash Tiptap doc) was reconciled into v2 with real Markdown,
            -- settled_seq == head_seq, compacted updates == 0, and doc_room auto-exited!
            local after_a, ga_err = documents.get(sid, doc_crash.node_id)
            test.is_nil(ga_err)
            test.eq(after_a.content, "Tiptap live content")
            test.eq(after_a.version, 2)

            local vers_a, va_err = documents.list_versions(sid, doc_crash.node_id, 10, 0)
            test.is_nil(va_err)
            test.eq(#vers_a.versions, 2)
            test.eq(vers_a.versions[1].version, 2)
            test.eq(vers_a.versions[1].author_kind, "human")
            test.eq(vers_a.versions[1].actor_id, "user-ann")

            local live_a, la_err = document_live.load(sid, doc_crash.node_id)
            test.is_nil(la_err)
            test.eq(live_a.settled_seq, live_a.head_seq)
            test.eq(count_pending_updates(sid, doc_crash.node_id), 0)
            test.is_true(wait_room_exited(sid, doc_crash.node_id, 5000))

            -- Verify Doc B (active editor) was NOT disturbed (still v1, room still alive!)
            local after_b, gb_err = documents.get(sid, doc_active.node_id)
            test.is_nil(gb_err)
            test.eq(after_b.version, 1)
            local pid_b = process.registry.lookup(room_client.room_name(sid, doc_active.node_id))
            test.not_nil(pid_b)

            -- Clean up Doc B
            room_client.call(sid, doc_active.node_id, "leave", { actor_id = "user-ben" })
            test.is_true(wait_room_exited(sid, doc_active.node_id, 5000))

            -- Idempotency check: second pass sees 0 dirty docs for this store
            local after_rows, ar_err = document_live.list_dirty_for_reconcile(0, 50)
            test.is_nil(ar_err)
            for _, r in ipairs(after_rows or {}) do
                test.is_true(r.store_id ~= sid)
            end

            store.delete_store(cid)
        end)

        test.it("3. doc_room read_text returns live Markdown for open Tiptap documents", function()
            local cid, sid = make_store("agent-read-tiptap")
            local xml_bytes = tiptap_live_bytes()
            local doc, derr = documents.create(sid, {
                title = "Live Agent Read",
                content = "# Old",
                actor_id = "user-ann",
            })
            test.is_nil(derr)

            local j, jerr = room_client.call(sid, doc.node_id, "join", {
                actor_id = "user-ann",
                can_write = true,
                format = "tiptap",
            }, { idle_exit_ms = 60, presence_ttl_ms = 5000 })
            test.is_nil(jerr); test.is_true(j.ok)

            local sd, serr = room_client.call(sid, doc.node_id, "seed", {
                actor_id = "user-ann",
                can_write = true,
                update_bytes = xml_bytes,
            })
            test.is_nil(serr); test.is_true(sd.ok)

            local rd, rerr = room_client.call(sid, doc.node_id, "read_text", { actor_id = "user-ann" })
            test.is_nil(rerr)
            test.is_true(rd.ok)
            test.eq(rd.text, "Tiptap live content")

            room_client.call(sid, doc.node_id, "leave", { actor_id = "user-ann" })
            test.is_true(wait_room_exited(sid, doc.node_id, 5000))

            -- Verify EVENTUAL registry entry was cleanly released on idle exit
            -- (no orphaned registration blocking re-claim).
            local rname = room_client.room_name(sid, doc.node_id)
            local reclaimed, r_err = process.registry.register(rname, nil, process.registry.EVENTUAL)
            test.is_nil(r_err)
            test.is_true(reclaimed)
            process.registry.unregister(rname, process.registry.EVENTUAL)
            local after_unreg = process.registry.lookup(rname)
            test.is_nil(after_unreg)

            store.delete_store(cid)
        end)

        test.it("4. EVENTUAL conflict-exit compensation: stale doc_room exits on DB seq conflict and room_client transparently retries on warm-loaded winner", function()
            local cid, sid = make_store("conflict-comp")
            local doc, derr = documents.create(sid, {
                title = "Split-Spawn Resilience",
                content = "# Start",
                actor_id = "user-a",
            })
            test.is_nil(derr)

            local seed_snap = yrs.seed_text("# Start", 1)
            local delta_other = yrs.apply_text_edit(seed_snap :: string, "# Start\n\nConcurrent peer edit.", 11)
            local delta_local = yrs.apply_text_edit(seed_snap :: string, "# Start\n\nLocal edit after race.", 22)
            test.not_nil(delta_other)
            test.not_nil(delta_local)

            local cfg = { idle_exit_ms = 80, presence_ttl_ms = 5000 }
            local j, jerr = room_client.call(sid, doc.node_id, "join", {
                actor_id = "user-a",
                can_write = true,
                name = "Alice",
            }, cfg)
            test.is_nil(jerr); test.is_true(j.ok)

            local rname = room_client.room_name(sid, doc.node_id)
            local pid_before = process.registry.lookup(rname)
            test.not_nil(pid_before)

            -- Simulate a concurrent split-spawn writer advancing seq=1 directly in DB
            -- behind this doc_room's back (inducing a real DB PK seq_conflict!).
            local ok_inj, inj_err = document_live.append_update(sid, doc.node_id, 1, "user-b", "human", delta_other :: string)
            test.is_nil(inj_err)
            test.is_true(ok_inj)

            -- Sending an update through room_client MUST hit seq_conflict on the stale
            -- actor, cause the stale actor to exit cleanly, and transparently retry
            -- against a fresh warm-loaded actor at seq=2 with zero error!
            local res, call_err = room_client.call(sid, doc.node_id, "apply_update", {
                actor_id = "user-a",
                can_write = true,
                update_bytes = delta_local,
            }, cfg)
            test.is_nil(call_err)
            test.not_nil(res)
            test.is_true(res.ok)
            test.eq(res.seq, 2)

            local pid_after = process.registry.lookup(rname)
            test.not_nil(pid_after)
            test.is_true(pid_after ~= pid_before)

            -- Both concurrent updates (seq=1 and seq=2) are durably preserved and merged!
            local rd, rerr = room_client.call(sid, doc.node_id, "read_text", { actor_id = "user-a" }, cfg)
            test.is_nil(rerr); test.is_true(rd.ok)
            test.is_true(tostring(rd.text):find("Concurrent peer edit", 1, true) ~= nil)
            test.is_true(tostring(rd.text):find("Local edit after race", 1, true) ~= nil)

            -- Fresh warm-loaded actor exits cleanly on idle (0 subscribers -> 0 rooms!)
            test.is_true(wait_room_exited(sid, doc.node_id, 5000))
            store.delete_store(cid)
        end)

        for _, op in ipairs({ "settle", "join" }) do
            test.it("5. a stale doc_room answers " .. op .. " with every stored edit", function()
                local cid, sid = make_store("stale-" .. op)
                local doc, derr = documents.create(sid, {
                    title = "Two Rooms",
                    content = "# Start",
                    actor_id = "user-a",
                })
                test.is_nil(derr)

                local seed_snap = assert(yrs.seed_text("# Start", 1))
                local first = assert(yrs.apply_text_edit(seed_snap, "# Start\n\nFirst edit.", 11))
                local both = assert(yrs.merge_updates({ seed_snap, first }))
                local second = assert(yrs.apply_text_edit(both, "# Start\n\nFirst edit.\n\nSecond edit.", 22))

                local cfg = { idle_exit_ms = 80, presence_ttl_ms = 5000 }
                local member = { actor_id = "user-a", can_write = true, name = "Alice" }
                test.is_true(assert(room_client.call(sid, doc.node_id, "join", member, cfg)).ok)
                test.eq(assert(room_client.call(sid, doc.node_id, "apply_update", {
                    actor_id = "user-a", can_write = true, update_bytes = first,
                }, cfg)).seq, 1)

                -- Another room stores the second edit while this one is still registered.
                test.is_true(assert(document_live.append_update(sid, doc.node_id, 2, "user-b", "human", second)))

                local request = op == "join"
                    and { actor_id = "user-a", can_write = true, name = "Alice", state_vector = string.char(0) }
                    or member
                local ans = assert(room_client.call(sid, doc.node_id, op, request, cfg))
                test.is_true(ans.ok, tostring(ans.error))
                test.eq(ans.head_seq, 2)
                local text = ans.content
                if op == "join" then
                    text = assert(yrs.read_text(assert(base64.decode(ans.diff_b64))))
                end
                test.is_true(tostring(text):find("First edit", 1, true) ~= nil)
                test.is_true(tostring(text):find("Second edit", 1, true) ~= nil)

                test.is_true(assert(room_client.call(sid, doc.node_id, "leave", { actor_id = "user-a" }, cfg)).ok)
                test.is_true(wait_room_exited(sid, doc.node_id, 5000))
                store.delete_store(cid)
            end)
        end
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
