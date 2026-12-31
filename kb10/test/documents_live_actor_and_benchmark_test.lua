-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive Stage 2 (Rust yrs WASM + Wippy kb10.doc_room per-document actor)
-- correctness, security, crash-recovery, cascade-cleanup, and performance benchmark suite.
--
-- Two exported runners:
--   run       (suite: kb10_documents_live) -> deterministic TDD tests on SQLite & PG
--   run_bench (suite: kb10_doc_bench)      -> full cluster benchmarks:
--       1. Full vs Selective Re-Embedding (10 / 50 / 200 / 500-chunk docs)
--       2. Scale & EXPLAIN QUERY PLAN / EXPLAIN ANALYZE at 10,000 docs
--       3. Rust yrs WASM O(|delta|) hot-path validate_update on 500 KB / 1 MB docs
--          + cold-path seed/merge/diff across 10 KB / 158 KB / 316 KB / 1 MB docs
--       4. kb10.doc_room actor spawn, concurrent human+agent throughput, compaction,
--          and idle auto-exit reclamation

local sql = require("sql")
local json = require("json")
local uuid = require("uuid")
local time = require("time")
local process = require("process")
local channel = require("channel")
local base64 = require("base64")
local test = require("test")
local store = require("store")
local documents = require("documents")
local document_live = require("document_live")
local yrs = require("yrs_engine")
local sanitize = require("markdown_sanitize")
local room_client = require("room_client")
local materializer = require("source_materializer")
local materializer_store = require("materializer_store")
local ops = require("ops")

local DIMS = store.VECTOR_DIMENSIONS

local function now_ms(): number
    return time.now():unix_nano() / 1e6
end

local function record_bench(name: string, payload: any)
    local encoded = assert(json.encode(payload))
    print("BENCH_" .. name .. " " .. encoded)
    local db = sql.get("app:db")
    if db then
        db:execute("CREATE TABLE IF NOT EXISTS kb10_bench_results (name TEXT NOT NULL, payload TEXT NOT NULL)")
        db:execute("INSERT INTO kb10_bench_results (name, payload) VALUES ($1, $2)", { name, encoded })
        db:release()
    end
end

local function sql_scalar(query: string, params: { any }): integer
    local db = assert(sql.get("app:db"))
    local rows, err = db:query(query, params)
    db:release()
    assert(err == nil, tostring(err))
    return math.floor(tonumber(rows and rows[1] and (rows[1].c or rows[1].count)) or 0)
end

local function mock_vector(seed: number): { number }
    local v: { number } = {}
    for i = 1, DIMS do v[i] = ((seed * 13 + i) % 97) / 100.0 end
    return v
end

local function make_sections(count: integer, override: { [integer]: string }?): string
    local parts: { string } = {}
    for i = 1, count do
        local body = (override and override[i]) or
            ("Section " .. tostring(i) .. " operational handbook content describing procedure " .. tostring(i) ..
             " in concrete detail. " .. string.rep("Standard detail sentence " .. tostring(i) .. ". ", 10))
        parts[#parts + 1] = "## Section " .. tostring(i) .. "\n\n" .. body
    end
    return table.concat(parts, "\n\n")
end

-- ─── Deterministic TDD Suite (SQLite + PostgreSQL) ──────────────────────────

local function define_tests()
    test.describe("Markdown & URI sanitization guard", function()
        test.it("blocks javascript:/vbscript:/data:svg XSS links & images while keeping safe Markdown and code fences", function()
            test.is_true(sanitize.is_safe_link_url("https://example.com/doc"))
            test.is_true(sanitize.is_safe_link_url("mailto:team@example.com"))
            test.is_true(sanitize.is_safe_link_url("/relative/path#anchor"))
            test.is_false(sanitize.is_safe_link_url("javascript:alert(1)"))
            test.is_false(sanitize.is_safe_link_url("  JaVa\tScRiPt:alert(1)"))
            test.is_false(sanitize.is_safe_link_url("&#106;avascript:alert(1)"))
            test.is_false(sanitize.is_safe_link_url("java&#x09;script:alert(1)"))
            test.is_false(sanitize.is_safe_link_url("//evil.example/phish"))
            test.is_false(sanitize.is_safe_link_url("/\\evil.example/phish"))

            test.is_true(sanitize.is_safe_image_url("/api/v1/uploads/123"))
            test.is_true(sanitize.is_safe_image_url("https://cdn.example.com/pic.png"))
            test.is_false(sanitize.is_safe_image_url("data:image/svg+xml,<svg onload=alert(1)>"))
            test.is_false(sanitize.is_safe_image_url("javascript:alert(1)"))

            local raw = "Prose 2 < 5. Click [bad](javascript:alert(1)) [ent](&#106;avascript:alert(2)) and [good](https://example.com)\n" ..
                "![xss](data:image/svg+xml,<svg/>) ![ok](/api/v1/uploads/abc)\n" ..
                "<script>alert(1)</script><scr<script>ipt>alert(2)</scr</script>ipt><iframe src=x></iframe>\n" ..
                "<img src=x onerror=alert(3)><svg onload=alert(4)><circle/></svg>\n" ..
                "<details open ontoggle=alert(5)>Summary text</details><a href=\"javascript:alert(6)\">Link label</a>\n" ..
                "<img src=x onerror=alert(7)\n" ..
                "Auto <https://example.com/auto> and <br/> and `<script>inline_kept()</script>`.\n" ..
                "```html\n<script>kept_in_code_fence()</script>\n```"
            local clean = sanitize.sanitize_markdown(raw)
            test.is_false(clean:find("javascript:alert", 1, true) ~= nil)
            test.is_false(clean:find("&#106;avascript", 1, true) ~= nil)
            test.is_false(clean:find("data:image/svg", 1, true) ~= nil)
            test.is_false(clean:find("<script>alert(1)", 1, true) ~= nil)
            test.is_false(clean:find("alert(2)", 1, true) ~= nil)
            test.is_false(clean:find("onerror=alert(3)", 1, true) ~= nil)
            test.is_false(clean:find("onload=alert(4)", 1, true) ~= nil)
            test.is_false(clean:find("ontoggle=alert(5)", 1, true) ~= nil)
            test.is_false(clean:find("<iframe", 1, true) ~= nil)
            test.is_false(clean:find("<img", 1, true) ~= nil)
            test.is_false(clean:find("<svg", 1, true) ~= nil)
            test.is_false(clean:find("<details", 1, true) ~= nil)
            test.is_true(clean:find("Prose 2 < 5.", 1, true) ~= nil)
            test.is_true(clean:find("Summary text", 1, true) ~= nil)
            test.is_true(clean:find("Link label", 1, true) ~= nil)
            test.is_true(clean:find("https://example.com", 1, true) ~= nil)
            test.is_true(clean:find("<https://example.com/auto>", 1, true) ~= nil)
            test.is_true(clean:find("<br/>", 1, true) ~= nil)
            test.is_true(clean:find("/api/v1/uploads/abc", 1, true) ~= nil)
            test.is_true(clean:find("`<script>inline_kept()</script>`", 1, true) ~= nil)
            test.is_true(clean:find("kept_in_code_fence", 1, true) ~= nil)

            -- Destination parser bypasses: embedded whitespace/tabs/CR/LF, leading space,
            -- angle brackets, and hex entities; balanced parens & safe titles preserved.
            local bypasses = {
                "[x](java\tscript:alert(1))",
                "[x](java\nscript:alert(1))",
                "[x](java\r\nscript:alert(1))",
                "[x]( javascript:alert(1))",
                "[x](<java\tscript:alert(1)>)",
                "[x](< javascript:alert(1)>)",
                "[x](&#x6a;avascript:alert(1))",
                "[x](java&#x09;script:alert(1) \"title\")",
                "![x](<data:image/svg+xml,<svg onload=alert(1)>>)",
                "![x]( java\tscript:alert(1))",
            }
            for _, payload in ipairs(bypasses) do
                local res = sanitize.sanitize_markdown(payload)
                test.is_false(res:find("alert(1)", 1, true) ~= nil, "bypass survived: " .. payload .. " -> " .. res)
            end
            local safe_wiki = "[wiki](https://en.wikipedia.org/wiki/Foo_(bar) \"Foo (bar)\")"
            test.eq(sanitize.sanitize_markdown(safe_wiki), safe_wiki)
            local safe_angle = "[space](<https://example.com/a b> \"Title\")"
            test.eq(sanitize.sanitize_markdown(safe_angle), safe_angle)
        end)
    end)

    test.describe("Rust yrs WASM component inside Wippy", function()
        test.it("validates O(|delta|) updates, rejects corrupt/oversized payloads, merges human+agent edits, and diffs reconnects", function()
            local base_raw, s_err = yrs.seed_text("# Plan\n\nAlpha paragraph.\n\nBeta paragraph.\n", 1)
            test.is_nil(s_err, tostring(s_err))
            local base = assert(base_raw)
            test.is_true(type(base) == "string" and #base > 0)

            local human_raw, h_err = yrs.apply_text_edit(
                base, "# Plan\n\nAlpha paragraph with human edit.\n\nBeta paragraph.\n", 101)
            test.is_nil(h_err, tostring(h_err))
            local human_delta = assert(human_raw)
            local agent_raw, a_err = yrs.apply_text_edit(
                base, "# Plan\n\nAlpha paragraph.\n\nBeta paragraph updated by agent.\n", 202)
            test.is_nil(a_err, tostring(a_err))
            local agent_delta = assert(agent_raw)

            -- Hot path validation on tiny delta only
            local sum, v_err = yrs.validate_update(human_delta, 65536, 4096)
            test.is_nil(v_err, tostring(v_err))
            test.is_true(sum.bytes == #human_delta and sum.block_count > 0)

            -- Reject corrupt & oversized deltas
            local bad, bad_err = yrs.validate_update("\255\255\255\255", 65536, 4096)
            test.is_nil(bad)
            test.not_nil(bad_err)
            test.is_true(errors.is(bad_err, errors.INVALID))

            local over, over_err = yrs.validate_update(human_delta, 4, 4096)
            test.is_nil(over)
            test.not_nil(over_err)
            test.eq(over_err:details().code, "payload_too_large")

            -- Commutative merge convergence
            local m1, m1_err = yrs.merge_updates({ base, human_delta, agent_delta })
            test.is_nil(m1_err, tostring(m1_err))
            local m2, m2_err = yrs.merge_updates({ base, agent_delta, human_delta })
            test.is_nil(m2_err, tostring(m2_err))
            local t1 = assert(yrs.read_text(m1))
            local t2 = assert(yrs.read_text(m2))
            test.eq(t1, t2)
            test.is_true(t1:find("human edit", 1, true) ~= nil)
            test.is_true(t1:find("updated by agent", 1, true) ~= nil)

            -- Reconnect diff sends ONLY missing updates
            local sv = assert(yrs.state_vector(base))
            local diff = assert(yrs.diff_state(m1, sv))
            test.is_true(#diff > 0)
            local caught = assert(yrs.merge_updates({ base, diff }))
            test.eq(assert(yrs.read_text(caught)), t1)
        end)
    end)

    test.describe("Idiomatic Wippy kb10.doc_room per-document actor", function()
        test.it("lazy-spawns single-flight, enforces ACL & eviction, persists O(|delta|) with DB seq fence, merges agent edits, compacts, settles, auto-exits on idle, recovers after restart & cleans cascades", function()
            local store_id = uuid.v7()
            local ann = uuid.v7()
            local ben = uuid.v7()
            local outsider = uuid.v7()
            assert(store.create_store(store_id, "embed-v1", {}, {}))

            local ok, failure = pcall(function()
                local doc = assert(documents.create(store_id, {
                    title = "Live Spec",
                    content = "# Live Spec\n\nParagraph A.\n\nParagraph B.\n",
                    actor_id = ann,
                }))
                local node_id = doc.node_id

                local room_opts = {
                    compact_count = 5,
                    compact_bytes = 65536,
                    settle_idle_ms = 60000,
                    idle_exit_ms = 250,
                }

                -- 1. Single-flight lazy spawn
                local pid1, e1 = room_client.ensure_room(store_id, node_id, room_opts)
                test.is_nil(e1, tostring(e1))
                local pid2, e2 = room_client.ensure_room(store_id, node_id, room_opts)
                test.is_nil(e2, tostring(e2))
                test.eq(tostring(pid1), tostring(pid2))

                -- 2. Join Ann (WRITE) & Ben (READ-ONLY)
                local j_ann = assert(room_client.call(store_id, node_id, "join", { actor_id = ann, can_write = true }, room_opts))
                test.is_true(j_ann.ok)
                test.eq(j_ann.head_seq, 0)
                local snap_bytes = assert(base64.decode(j_ann.snapshot_b64))

                local j_ben = assert(room_client.call(store_id, node_id, "join", { actor_id = ben, can_write = false }, room_opts))
                test.is_true(j_ben.ok)
                test.is_false(j_ben.can_write)

                -- 3. Read-only Ben cannot push updates or settle
                local ben_delta = assert(yrs.apply_text_edit(snap_bytes, "# Live Spec\n\nUnauthorized.\n", 99))
                local denied = assert(room_client.call(store_id, node_id, "apply_update", {
                    actor_id = ben, can_write = false, update_bytes = ben_delta,
                }, room_opts))
                test.is_false(denied.ok)
                test.eq(denied.code, "permission_denied")

                -- Outsider cannot post presence
                local out_pres = assert(room_client.call(store_id, node_id, "presence", {
                    actor_id = outsider, payload = "spoof",
                }, room_opts))
                test.is_false(out_pres.ok)
                test.eq(out_pres.code, "permission_denied")

                -- 4. Ann pushes 6 rapid deltas (triggers auto-compaction at compact_count=5!)
                local cur_state = snap_bytes
                for step = 1, 6 do
                    local next_txt = "# Live Spec\n\nParagraph A edit " .. tostring(step) .. ".\n\nParagraph B.\n"
                    local delta = assert(yrs.apply_text_edit(cur_state, next_txt, 10 + step))
                    local res = assert(room_client.call(store_id, node_id, "apply_update", {
                        actor_id = ann, can_write = true, update_bytes = delta,
                    }, room_opts))
                    test.is_true(res.ok, tostring(res.error))
                    test.eq(res.seq, step)
                    cur_state = assert(yrs.merge_updates({ cur_state, delta }))
                end

                local st = assert(room_client.call(store_id, node_id, "stats", {}, room_opts))
                test.eq(st.head_seq, 6)
                test.eq(st.compacted_seq, 5, "compaction must have fired at compact_count=5")
                test.eq(st.pending_count, 1, "only delta 6 remains uncompacted")
                test.eq(st.compactions, 1)
                test.eq(st.hot_path_updates, 6)

                -- 5. DB sequence fence check: duplicate seq=6 MUST be rejected with CONFLICT!
                local dup_ok, dup_err = document_live.append_update(store_id, node_id, 6, ann, "human", ben_delta)
                test.is_nil(dup_ok)
                test.is_true(errors.is(dup_err, errors.CONFLICT))
                test.eq(dup_err:details().code, "seq_conflict")

                -- A room that has not seen delta 6 cannot merge and settle its older state.
                local stale_ok, stale_err = document_live.compact(store_id, node_id, snap_bytes, 5)
                test.is_nil(stale_ok, "compaction covers every stored edit")
                test.is_true(errors.is(stale_err, errors.CONFLICT))
                test.eq(stale_err:details().code, "compaction_conflict")

                -- 6. Agent edit serialized through the EXACT same actor
                local ag = assert(room_client.call(store_id, node_id, "apply_agent_edit", {
                    actor_id = ann,
                    can_write = true,
                    content = "# Live Spec\n\nParagraph A edit 6.\n\nParagraph B enriched by agent with [xss](javascript:alert(1)).\n",
                    settle = true,
                }, room_opts))
                test.is_true(ag.ok, tostring(ag.error))
                test.eq(ag.seq, 7)
                test.eq(ag.settled_version, 2)

                -- Verify settled version sanitized javascript: link & preserved text
                local settled_doc = assert(documents.get(store_id, node_id))
                test.eq(settled_doc.version, 2)
                test.is_true(settled_doc.content:find("Paragraph A edit 6", 1, true) ~= nil)
                test.is_true(settled_doc.content:find("enriched by agent", 1, true) ~= nil)
                test.is_false(settled_doc.content:find("javascript:alert", 1, true) ~= nil)

                -- The sequence fence covers numbers whose delta rows compaction has merged into the snapshot.
                local merged_ok, merged_err = document_live.append_update(store_id, node_id, 7, ben, "human", ben_delta)
                test.is_nil(merged_ok, "a merged sequence number stays taken")
                test.is_true(errors.is(merged_err, errors.CONFLICT))
                test.eq(merged_err:details().code, "seq_conflict")
                test.eq(sql_scalar("SELECT COUNT(*) AS c FROM kb10_document_updates WHERE store_id = $1 AND node_id = $2 AND seq = 7",
                    { store_id, node_id }), 0, "the refused edit leaves no row")

                -- 7. Revoke Ben's access -> immediately evicted from subscribers
                local rev = assert(room_client.call(store_id, node_id, "revoke_access", { target_user_id = ben }, room_opts))
                test.is_true(rev.ok)
                local st_rev = assert(room_client.call(store_id, node_id, "stats", {}, room_opts))
                test.eq(st_rev.subscribers, 1)

                -- 8. Ann leaves -> idle_exit_ms (250ms) triggers clean auto-exit!
                local lv = assert(room_client.call(store_id, node_id, "leave", { actor_id = ann }, room_opts))
                test.is_true(lv.ok)
                test.eq(lv.subscribers, 0)

                local rname = room_client.room_name(store_id, node_id)
                local exited = false
                for _ = 1, 20 do
                    time.sleep("50ms")
                    if not process.registry.lookup(rname) then
                        exited = true
                        break
                    end
                end
                test.is_true(exited, "doc_room MUST auto-exit and unregister on idle (0 RAM / 0 CPU)")

                -- 9. Restart / reload recovery: re-joining spawns fresh actor with full state!
                local j_again = assert(room_client.call(store_id, node_id, "join", { actor_id = ann, can_write = true }, room_opts))
                test.is_true(j_again.ok)
                test.eq(j_again.head_seq, 7)
                test.eq(j_again.compacted_seq, 7)
                test.eq(j_again.settled_version, 2)
                local recovered = assert(yrs.read_text(assert(base64.decode(j_again.snapshot_b64))))
                test.is_true(recovered:find("Paragraph A edit 6", 1, true) ~= nil)
                test.is_true(recovered:find("enriched by agent", 1, true) ~= nil)

                -- Clean shutdown before delete
                assert(room_client.call(store_id, node_id, "shutdown", {}, room_opts))

                -- 10. Cascade delete leaves ZERO rows in live/updates/versions tables!
                assert(store.delete_node(store_id, node_id))
                test.eq(sql_scalar("SELECT COUNT(*) AS c FROM kb10_document_live WHERE store_id = $1", { store_id }), 0)
                test.eq(sql_scalar("SELECT COUNT(*) AS c FROM kb10_document_updates WHERE store_id = $1", { store_id }), 0)
                test.eq(sql_scalar("SELECT COUNT(*) AS c FROM kb10_document_versions WHERE store_id = $1", { store_id }), 0)
            end)

            store.delete_store(store_id)
            if not ok then error(failure) end
        end)

        test.it("triggers conflict-exit compensation and transparently retries settle when DB settled_version advances concurrently", function()
            local store_id = uuid.v7()
            local ann = uuid.v7()
            assert(store.create_store(store_id, "embed-v1", {}, {}))

            local ok, failure = pcall(function()
                local doc = assert(documents.create(store_id, {
                    title = "Concurrent Settle Spec",
                    content = "# Conflict Spec\n\nInitial v1.\n",
                    actor_id = ann,
                }))
                local node_id = doc.node_id
                local room_opts = { compact_count = 10, idle_exit_ms = 500 }

                local j = assert(room_client.call(store_id, node_id, "join", { actor_id = ann, can_write = true }, room_opts))
                test.is_true(j.ok)
                local stale_pid = process.registry.lookup(room_client.room_name(store_id, node_id))
                test.not_nil(stale_pid)

                local edit_res = assert(room_client.call(store_id, node_id, "apply_agent_edit", {
                    actor_id = ann,
                    can_write = true,
                    content = "# Conflict Spec\n\nLive edit awaiting settle.\n",
                }, room_opts))
                test.is_true(edit_res.ok, tostring(edit_res.error))
                test.eq(edit_res.seq, 1)

                -- Simulate a concurrent peer/reconciler advancing DB version 1 -> 2 behind
                -- the stale doc_room's cached settled_version = 1.
                local bumped, bump_err = documents.edit(store_id, node_id, {
                    content = "# Conflict Spec\n\nConcurrent peer v2.\n",
                    expected_version = 1,
                    actor_id = ann,
                    author_kind = "human",
                })
                test.is_nil(bump_err, tostring(bump_err))
                test.eq(bumped and bumped.version, 2)

                -- Settle MUST detect the DB version conflict, exit the stale room,
                -- warm-load settled_version = 2 in a fresh room, and settle cleanly to v3.
                local settled = assert(room_client.call(store_id, node_id, "settle", {
                    actor_id = ann,
                    can_write = true,
                }, room_opts))
                test.is_true(settled.ok, tostring(settled.error))
                test.eq(settled.version, 3)
                test.is_true(tostring(settled.content):find("Live edit awaiting settle", 1, true) ~= nil)

                local fresh_pid = process.registry.lookup(room_client.room_name(store_id, node_id))
                test.not_nil(fresh_pid)
                test.neq(tostring(fresh_pid), tostring(stale_pid))

                -- Also verify apply_agent_edit with settle = true recovers from a concurrent version bump.
                local bumped2, bump2_err = documents.edit(store_id, node_id, {
                    content = "# Conflict Spec\n\nConcurrent peer v4.\n",
                    expected_version = 3,
                    actor_id = ann,
                    author_kind = "human",
                })
                test.is_nil(bump2_err, tostring(bump2_err))
                test.eq(bumped2 and bumped2.version, 4)

                local ag = assert(room_client.call(store_id, node_id, "apply_agent_edit", {
                    actor_id = ann,
                    can_write = true,
                    content = "# Conflict Spec\n\nAgent edit after v4 bump.\n",
                    settle = true,
                }, room_opts))
                test.is_true(ag.ok, tostring(ag.error))
                test.eq(ag.settled_version, 5)

                local latest = assert(documents.get(store_id, node_id))
                test.eq(latest.version, 5)
                test.is_true(latest.content:find("Agent edit after v4 bump", 1, true) ~= nil)

                assert(room_client.call(store_id, node_id, "shutdown", {}, room_opts))
            end)

            store.delete_store(store_id)
            if not ok then error(failure) end
        end)
    end)
end

-- ─── Cluster Benchmark Suite (SQLite + PostgreSQL) ──────────────────────────

local function define_benchmarks()
    test.describe("KB10 Document System Benchmarks", function()
        test.it("1. Full vs Selective Re-Embedding across 10 / 50 / 200 / 500 chunks", function()
            local db = assert(sql.get("app:db"))
            local dialect = assert(ops.get_db_type(db))
            db:release()

            local results = {}
            for _, n_sections in ipairs({ 10, 50, 200, 500 }) do
                local store_id = uuid.v7()
                local ext_id = "bench:doc:" .. tostring(n_sections)
                assert(store.create_store(store_id, "bench-embed", {
                    chunk_size = 600,
                    chunk_overlap = 50,
                    summary_model = "bench-sum",
                    chunk_enrichment_model = false,
                    summary_max_chars = 800,
                }, {}))

                local ok, err = pcall(function()
                    local store_row = assert(store.get_store(store_id))
                    local target = { store_row = store_row, store = materializer_store, source_thread_id = store_id }
                    local embeds = 0
                    local sums = 0
                    local embedder = function(batch: { string })
                        local out = {}
                        for i = 1, #batch do
                            embeds = embeds + 1
                            out[i] = mock_vector(embeds)
                        end
                        return { result = out }, nil
                    end
                    local summarizer = function()
                        sums = sums + 1
                        return "Benchmark summary", nil
                    end
                    local function mkdoc(content: string, seq: integer, ver: string)
                        local eid = uuid.v7()
                        return {
                            title = "Bench " .. tostring(n_sections),
                            content = content,
                            content_type = "text/markdown",
                            external_source = "knowledge.kb",
                            external_id = ext_id,
                            external_version = ver,
                            source_ref = {
                                kind = "manual", thread_id = store_id, thread_event_id = eid, thread_event_seq = seq,
                                external_source = "knowledge.kb", external_id = ext_id, external_version = ver,
                            },
                            metadata = {
                                title = "Bench " .. tostring(n_sections),
                                external_source = "knowledge.kb", external_id = ext_id, external_version = ver,
                                thread_id = store_id, thread_event_id = eid, thread_event_seq = seq,
                                source_ref = {
                                    kind = "manual", thread_id = store_id, thread_event_id = eid, thread_event_seq = seq,
                                    external_source = "knowledge.kb", external_id = ext_id, external_version = ver,
                                },
                            },
                        }
                    end

                    local md1 = make_sections(n_sections)
                    local t0 = now_ms()
                    local r1, e1 = materializer.ingest_documents_into_store(store_id, target, { mkdoc(md1, 1, "edit:1") }, embedder, summarizer, nil, nil, nil, nil)
                    local full_ms = now_ms() - t0
                    test.is_nil(e1, tostring(e1))
                    local full_embeds = embeds

                    -- Edit 1 sentence in the middle section
                    local mid: integer = math.max(1, math.floor(n_sections / 2))
                    local overrides: { [integer]: string } = {}
                    overrides[mid] = "Section " .. tostring(mid) .. " EDITED ONE SENTENCE for selective benchmark. " ..
                        string.rep("Standard detail sentence " .. tostring(mid) .. ". ", 10)
                    local md2 = make_sections(n_sections, overrides)
                    embeds, sums = 0, 0
                    local t1 = now_ms()
                    local r2, e2 = materializer.ingest_documents_into_store(store_id, target, { mkdoc(md2, 2, "edit:2") }, embedder, summarizer, nil, nil, nil, nil)
                    local sel_ms = now_ms() - t1
                    test.is_nil(e2, tostring(e2))
                    test.is_true(embeds <= 2, "selective edit must embed <= 2 chunks, got " .. tostring(embeds))
                    test.eq(sums, 0)

                    results[#results + 1] = {
                        dialect = dialect,
                        chunks = r1.chunk_count,
                        full_ms = math.floor(full_ms * 100) / 100,
                        full_embeds = full_embeds,
                        selective_ms = math.floor(sel_ms * 100) / 100,
                        selective_embeds = embeds,
                        embed_reduction_pct = math.floor(((full_embeds - embeds) / full_embeds) * 1000) / 10,
                    }
                end)
                store.delete_store(store_id)
                if not ok then error(err) end
            end
            record_bench("SELECTIVE_REEMBED", results)
        end)

        test.it("2. Scale & Query Plans (EXPLAIN) at 10,000 docs + 100 versions + 1,000 live updates", function()
            local store_id = uuid.v7()
            assert(store.create_store(store_id, "bench-embed", {}, {}))

            local ok, err = pcall(function()
                local db = assert(sql.get("app:db"))
                local dialect = assert(ops.get_db_type(db))
                local t0 = now_ms()
                local target_doc_id = ""
                -- Bulk insert 10,000 documents in batched transactions of 500
                for batch = 0, 19 do
                    local tx = assert(db:begin())
                    for i = 1, 500 do
                        local n = batch * 500 + i
                        local id = uuid.v7()
                        if n == 5000 then target_doc_id = id end
                        assert(tx:execute([[INSERT INTO kb10_nodes
                            (id, store_id, parent_id, node_type, content, content_type, metadata, source_scope, external_source, external_id)
                            VALUES ($1, $2, NULL, 'document', 'doc', 'text/markdown', '{}', '', 'knowledge.kb', $3)]],
                            { id, store_id, "scale:" .. tostring(n) }))
                    end
                    assert(tx:commit())
                end
                local seed_docs_ms = now_ms() - t0

                -- Insert 100 versions for target_doc_id plus 1,000 background versions
                -- across other docs so query planner selectivity reflects real multi-doc scale.
                -- Fetch other_doc_ids BEFORE opening the write transaction (SQLite pool safety).
                local other_doc_ids: { string } = {}
                local other_rows = assert(db:query(
                    "SELECT id FROM kb10_nodes WHERE store_id = $1 AND id <> $2 LIMIT 20",
                    { store_id, target_doc_id }))
                for _, r in ipairs(other_rows) do other_doc_ids[#other_doc_ids + 1] = tostring(r.id) end
                local txv = assert(db:begin())
                for v = 1, 100 do
                    assert(txv:execute([[INSERT INTO kb10_document_versions
                        (id, store_id, node_id, version, title, content, content_type, content_sha256, author_kind)
                        VALUES ($1, $2, $3, $4, 'Scale', 'body', 'text/markdown', 'sha', 'human')]],
                        { uuid.v7(), store_id, target_doc_id, v }))
                end
                for _, oid in ipairs(other_doc_ids) do
                    for v = 1, 50 do
                        assert(txv:execute([[INSERT INTO kb10_document_versions
                            (id, store_id, node_id, version, title, content, content_type, content_sha256, author_kind)
                            VALUES ($1, $2, $3, $4, 'Other', 'background body', 'text/markdown', 'sha', 'human')]],
                            { uuid.v7(), store_id, oid, v }))
                    end
                end
                assert(txv:commit())

                -- Insert 1,000 live updates for target_doc_id
                local binary_fn: (string) -> any = (sql.as :: any)["binary"]
                local txu = assert(db:begin())
                assert(txu:execute([[INSERT INTO kb10_document_live
                    (store_id, node_id, snapshot, compacted_seq, head_seq, settled_version, settled_seq)
                    VALUES ($1, $2, $3, 0, 1000, 100, 1000)]],
                    { store_id, target_doc_id, binary_fn("snap") }))
                for s = 1, 1000 do
                    assert(txu:execute([[INSERT INTO kb10_document_updates
                        (store_id, node_id, seq, actor_id, author_kind, update_bytes, byte_size)
                        VALUES ($1, $2, $3, 'bench', 'human', $4, 4)]],
                        { store_id, target_doc_id, s, binary_fn("abcd") }))
                end
                assert(txu:commit())

                if dialect == sql.type.POSTGRES then
                    assert(db:execute("ANALYZE kb10_document_versions"))
                    assert(db:execute("ANALYZE kb10_document_updates"))
                end

                local explain_prefix = dialect == sql.type.POSTGRES and "EXPLAIN ANALYZE " or "EXPLAIN QUERY PLAN "
                local t_v = now_ms()
                local ver_plan = assert(db:query(explain_prefix .. [[SELECT id, version, title FROM kb10_document_versions
                    WHERE store_id = $1 AND node_id = $2 ORDER BY version DESC LIMIT 20]], { store_id, target_doc_id }))
                local ver_q_ms = now_ms() - t_v

                local t_u = now_ms()
                local upd_plan = assert(db:query(explain_prefix .. [[SELECT seq, update_bytes FROM kb10_document_updates
                    WHERE store_id = $1 AND node_id = $2 AND seq > $3 ORDER BY seq ASC LIMIT 100]], { store_id, target_doc_id, 950 }))
                local upd_q_ms = now_ms() - t_u
                db:release()

                local ver_plan_str = assert(json.encode(ver_plan))
                local upd_plan_str = assert(json.encode(upd_plan))
                -- Verify index usage on SQLite (SEARCH ... USING INDEX) and Postgres (Index Scan)
                if dialect == sql.type.SQLITE then
                    test.is_true(ver_plan_str:find("idx_kb10_doc_versions_lookup", 1, true) ~= nil
                        or ver_plan_str:find("SEARCH kb10_document_versions", 1, true) ~= nil, ver_plan_str)
                    test.is_true(upd_plan_str:find("kb10_document_updates", 1, true) ~= nil
                        and upd_plan_str:find("SEARCH", 1, true) ~= nil, upd_plan_str)
                else
                    test.is_true(ver_plan_str:find("Index", 1, true) ~= nil, ver_plan_str)
                    test.is_true(upd_plan_str:find("Index", 1, true) ~= nil, upd_plan_str)
                end

                record_bench("QUERY_PLANS", {
                    dialect = dialect,
                    docs = 10000,
                    seed_docs_ms = math.floor(seed_docs_ms * 100) / 100,
                    versions_query_ms = math.floor(ver_q_ms * 100) / 100,
                    updates_query_ms = math.floor(upd_q_ms * 100) / 100,
                    versions_plan = ver_plan,
                    updates_plan = upd_plan,
                })
            end)
            store.delete_store(store_id)
            if not ok then error(err) end
        end)

        test.it("3. Rust yrs WASM O(|delta|) hot-path & cold-path across 10 KB / 158 KB / 316 KB / 1 MB", function()
            local sizes = {
                { label = "10KB", bytes = 10 * 1024 },
                { label = "158KB", bytes = 158 * 1024 },
                { label = "316KB", bytes = 316 * 1024 },
                { label = "500KB", bytes = 500 * 1024 },
                { label = "1MB", bytes = 1024 * 1024 },
            }
            local rows = {}
            for _, spec in ipairs(sizes) do
                local para = "Lorem ipsum dolor sit amet, consectetur adipiscing elit. Sed do eiusmod tempor.\n\n"
                local reps = math.max(1, math.floor(spec.bytes / #para))
                local md = string.rep(para, reps)

                local t0 = now_ms()
                local state = assert(yrs.seed_text(md, 1))
                local seed_ms = now_ms() - t0

                local edited = md:sub(1, math.floor(#md / 2)) .. " ONE NEW SENTENCE INSERTED HERE. " .. md:sub(math.floor(#md / 2) + 1)
                local t1 = now_ms()
                local delta = assert(yrs.apply_text_edit(state, edited, 42))
                local agent_edit_ms = now_ms() - t1

                -- Hot path: 100 iterations of validate_update(delta) — O(|delta|) independent of doc size!
                local th = now_ms()
                for _ = 1, 100 do
                    local s = assert(yrs.validate_update(delta, 65536, 4096))
                    test.eq(s.bytes, #delta)
                end
                local hot_avg_ms = (now_ms() - th) / 100.0

                -- Cold path: compact 20 deltas + snapshot
                local batch = { state }
                local c = state
                for k = 1, 20 do
                    local d = assert(yrs.apply_text_edit(c, edited .. string.rep("x", k), 100 + k))
                    batch[#batch + 1] = d
                    c = assert(yrs.merge_updates({ c, d }))
                end
                local tc = now_ms()
                local compacted = assert(yrs.merge_updates(batch))
                local compact_ms = now_ms() - tc

                -- Cold path: state_vector + diff_state
                local sv = assert(yrs.state_vector(state))
                local td = now_ms()
                local diff = assert(yrs.diff_state(compacted, sv))
                local diff_ms = now_ms() - td

                rows[#rows + 1] = {
                    size = spec.label,
                    doc_bytes = #md,
                    state_bytes = #state,
                    delta_bytes = #delta,
                    diff_bytes = #diff,
                    seed_ms = math.floor(seed_ms * 100) / 100,
                    hot_validate_avg_ms = math.floor(hot_avg_ms * 1000) / 1000,
                    agent_edit_ms = math.floor(agent_edit_ms * 100) / 100,
                    compact_20_ms = math.floor(compact_ms * 100) / 100,
                    diff_ms = math.floor(diff_ms * 100) / 100,
                }
            end
            record_bench("YRS_WASM", rows)
        end)

        test.it("4. kb10.doc_room actor spawn, 100-update hot-path burst + compaction & idle auto-exit", function()
            local store_id = uuid.v7()
            local user_id = uuid.v7()
            assert(store.create_store(store_id, "bench-embed", {}, {}))

            local ok, err = pcall(function()
                local doc = assert(documents.create(store_id, {
                    title = "Actor Bench",
                    content = make_sections(40),
                    actor_id = user_id,
                }))
                local opts = { compact_count = 50, idle_exit_ms = 150 }

                local ts = now_ms()
                local joined = assert(room_client.call(store_id, doc.node_id, "join", { actor_id = user_id, can_write = true }, opts))
                local spawn_join_ms = now_ms() - ts
                test.is_true(joined.ok)

                -- Pre-generate 100 realistic small keystroke deltas
                local snap = assert(base64.decode(joined.snapshot_b64))
                local deltas = {}
                local cur = snap
                local base_txt = doc.content
                for i = 1, 100 do
                    base_txt = base_txt .. "w" .. tostring(i) .. " "
                    local d = assert(yrs.apply_text_edit(cur, base_txt, 500 + i))
                    deltas[i] = d
                    cur = assert(yrs.merge_updates({ cur, d }))
                end

                local tb = now_ms()
                for i = 1, 100 do
                    local res = assert(room_client.call(store_id, doc.node_id, "apply_update", {
                        actor_id = user_id, can_write = true, update_bytes = deltas[i],
                    }, opts))
                    test.is_true(res.ok, tostring(res.error))
                end
                local burst_ms = now_ms() - tb

                local st = assert(room_client.call(store_id, doc.node_id, "stats", {}, opts))
                test.eq(st.head_seq, 100)
                test.eq(st.compactions, 2)

                assert(room_client.call(store_id, doc.node_id, "leave", { actor_id = user_id }, opts))
                local te = now_ms()
                local rname = room_client.room_name(store_id, doc.node_id)
                local reclaimed = false
                for _ = 1, 30 do
                    time.sleep("25ms")
                    if not process.registry.lookup(rname) then
                        reclaimed = true
                        break
                    end
                end
                local exit_ms = now_ms() - te
                test.is_true(reclaimed)

                record_bench("DOC_ROOM_ACTOR", {
                    doc_bytes = #doc.content,
                    spawn_join_ms = math.floor(spawn_join_ms * 100) / 100,
                    updates = 100,
                    burst_total_ms = math.floor(burst_ms * 100) / 100,
                    per_update_avg_ms = math.floor((burst_ms / 100) * 100) / 100,
                    compactions = st.compactions,
                    idle_reclaim_ms = math.floor(exit_ms * 100) / 100,
                })
            end)
            store.delete_store(store_id)
            if not ok then error(err) end
        end)

        test.it("5. Multi-Collaborator Real-Time Editing, Latency (p50/p95/p99) & 50-Room Memory Reclamation", function()
            local function percentile(sorted_vals: { number }, pct: number): number
                if #sorted_vals == 0 then return 0 end
                local idx = math.max(1, math.min(#sorted_vals, math.ceil((pct / 100.0) * #sorted_vals)))
                return math.floor(sorted_vals[idx] * 1000) / 1000
            end

            local function lua_mem_kb(): number
                if type(collectgarbage) == "function" then
                    collectgarbage("collect")
                    collectgarbage("collect")
                    return math.floor(collectgarbage("count") * 10) / 10
                end
                return 0
            end

            -- ── 5A. 5 concurrent collaborators (3 humans + 2 AI agents) on ONE live document ──
            local collab_store = uuid.v7()
            assert(store.create_store(collab_store, "bench-embed", {}, {}))
            local h1, h2, h3, a1, a2, late_peer = uuid.v7(), uuid.v7(), uuid.v7(), uuid.v7(), uuid.v7(), uuid.v7()

            local ok_a, err_a = pcall(function()
                local initial_md = "# Live Collaboration Spec\n\n"
                    .. "## Section 1 (Human 1)\nBaseline alpha content.\n\n"
                    .. "## Section 2 (Human 2)\nBaseline beta content.\n\n"
                    .. "## Section 3 (Human 3)\nBaseline gamma content.\n\n"
                    .. "## Section 4 (Agent 1)\nBaseline delta content.\n\n"
                    .. "## Section 5 (Agent 2)\nBaseline epsilon content.\n"
                local doc = assert(documents.create(collab_store, {
                    title = "Multi-Collab Spec",
                    content = initial_md,
                    actor_id = h1,
                }))
                local opts = { compact_count = 25, compact_bytes = 256 * 1024, idle_exit_ms = 150 }

                local j1 = assert(room_client.call(collab_store, doc.node_id, "join", { actor_id = h1, can_write = true }, opts))
                assert(room_client.call(collab_store, doc.node_id, "join", { actor_id = h2, can_write = true }, opts))
                assert(room_client.call(collab_store, doc.node_id, "join", { actor_id = h3, can_write = true }, opts))
                assert(room_client.call(collab_store, doc.node_id, "join", { actor_id = a1, can_write = true }, opts))
                assert(room_client.call(collab_store, doc.node_id, "join", { actor_id = a2, can_write = true }, opts))

                local base_snap = assert(base64.decode(j1.snapshot_b64))
                local late_sv = assert(yrs.state_vector(base_snap))
                local peer_states = { [1] = base_snap, [2] = base_snap, [3] = base_snap }
                local peer_ids = { h1, h2, h3 }
                local latencies: { number } = {}
                local applied_deltas: { string } = {}
                local t_collab_start = now_ms()

                -- 60 interleaved human CRDT deltas across 3 distinct human peers (concurrent on separate sections!)
                for round = 1, 20 do
                    for p = 1, 3 do
                        local cur_text = assert(yrs.read_text(peer_states[p]))
                        local marker = "Baseline " .. (p == 1 and "alpha" or (p == 2 and "beta" or "gamma")) .. " content."
                        local replacement = marker .. " [h" .. tostring(p) .. "-r" .. tostring(round) .. "]"
                        local next_text = cur_text:gsub(marker, replacement, 1)
                        local delta = assert(yrs.apply_text_edit(peer_states[p], next_text, 1000 * p + round))

                        local t0 = now_ms()
                        local res = assert(room_client.call(collab_store, doc.node_id, "apply_update", {
                            actor_id = peer_ids[p], can_write = true, update_bytes = delta,
                        }, opts))
                        local dt = now_ms() - t0
                        test.is_true(res.ok, tostring(res.error))
                        latencies[#latencies + 1] = dt
                        applied_deltas[#applied_deltas + 1] = delta
                        peer_states[p] = assert(yrs.merge_updates({ peer_states[p], delta }))
                    end
                    -- Every 4 rounds, interleave an AI agent edit serialized through the exact same doc_room!
                    if round % 4 == 0 then
                        local ag_actor = (round % 8 == 0) and a2 or a1
                        -- Agent reads up-to-the-millisecond live text directly via doc_room `read_text`
                        -- (automatically folds compacted snapshot + all uncompacted deltas).
                        local read_now = assert(room_client.call(collab_store, doc.node_id, "read_text", { actor_id = ag_actor }, opts))
                        test.is_true(read_now.ok, tostring(read_now.error))
                        local live_text = tostring(read_now.text or "")
                        local ag_tag = (ag_actor == a1) and (" [agent1-r" .. tostring(round) .. "]") or (" [agent2-r" .. tostring(round) .. "]")
                        local t0 = now_ms()
                        local ag_res = assert(room_client.call(collab_store, doc.node_id, "apply_agent_edit", {
                            actor_id = ag_actor,
                            can_write = true,
                            content = live_text .. "\n" .. ag_tag,
                            settle = (round == 20),
                        }, opts))
                        local dt = now_ms() - t0
                        test.is_true(ag_res.ok, tostring(ag_res.error))
                        latencies[#latencies + 1] = dt
                    end
                end
                local collab_total_ms = now_ms() - t_collab_start

                -- Verify exact monotonic sequence count (60 human + 5 agent = 65) and 100% convergence
                local st = assert(room_client.call(collab_store, doc.node_id, "stats", {}, opts))
                test.eq(st.head_seq, 65)
                local settled = assert(documents.get(collab_store, doc.node_id))
                test.is_true(settled.content:find("[h1-r20]", 1, true) ~= nil, "missing h1 final edit")
                test.is_true(settled.content:find("[h2-r20]", 1, true) ~= nil, "missing h2 final edit")
                test.is_true(settled.content:find("[h3-r20]", 1, true) ~= nil, "missing h3 final edit")
                test.is_true(settled.content:find("[agent1-r20]", 1, true) ~= nil, "missing agent1 final edit")
                test.is_true(settled.content:find("[agent2-r16]", 1, true) ~= nil, "missing agent2 edit")

                -- Verify lagging 6th peer catches up byte-for-byte via minimal diff_state
                local j_late = assert(room_client.call(collab_store, doc.node_id, "join", { actor_id = late_peer, can_write = false }, opts))
                local late_parts: { string } = {}
                if type(j_late.snapshot_b64) == "string" and j_late.snapshot_b64 ~= "" then
                    late_parts[#late_parts + 1] = assert(base64.decode(j_late.snapshot_b64))
                end
                for _, u in ipairs(j_late.updates or {}) do
                    if type(u.update_b64) == "string" and u.update_b64 ~= "" then
                        late_parts[#late_parts + 1] = assert(base64.decode(u.update_b64))
                    end
                end
                local head_snap = #late_parts == 1 and late_parts[1] or assert(yrs.merge_updates(late_parts))
                local catchup_diff = assert(yrs.diff_state(head_snap, late_sv))
                local late_converged = assert(yrs.merge_updates({ base_snap, catchup_diff }))
                test.eq(assert(yrs.read_text(late_converged)), assert(yrs.read_text(head_snap)))

                -- Clean leave + wait for auto-exit
                for _, uid in ipairs({ h1, h2, h3, a1, a2, late_peer }) do
                    assert(room_client.call(collab_store, doc.node_id, "leave", { actor_id = uid }, opts))
                end
                local rname = room_client.room_name(collab_store, doc.node_id)
                for _ = 1, 30 do
                    time.sleep("25ms")
                    if not process.registry.lookup(rname) then break end
                end
                local lingering = process.registry.lookup(rname)
                test.is_nil(lingering)

                table.sort(latencies)
                record_bench("REALTIME_COLLAB_5PEERS", {
                    collaborators = 5,
                    total_ops = #latencies,
                    head_seq = st.head_seq,
                    compactions = st.compactions,
                    total_ms = math.floor(collab_total_ms * 100) / 100,
                    ops_per_sec = math.floor((#latencies / (collab_total_ms / 1000.0)) * 10) / 10,
                    p50_ms = percentile(latencies, 50),
                    p95_ms = percentile(latencies, 95),
                    p99_ms = percentile(latencies, 99),
                    max_ms = percentile(latencies, 100),
                    catchup_diff_bytes = #catchup_diff,
                    head_snapshot_bytes = #head_snap,
                    converged = true,
                })
            end)
            store.delete_store(collab_store)
            if not ok_a then error(err_a) end

            -- ── 5B. 50 Concurrent Active Rooms Memory Scaling & Idle Auto-Exit Reclamation ──
            local mem_store = uuid.v7()
            assert(store.create_store(mem_store, "bench-embed", {}, {}))
            local mem_user = uuid.v7()

            local ok_b, err_b = pcall(function()
                local room_count = 50
                local doc_ids: { string } = {}
                local room_opts = { compact_count = 20, idle_exit_ms = 120 }
                local base_content = make_sections(12)

                for i = 1, room_count do
                    local d = assert(documents.create(mem_store, {
                        title = "Mem Room " .. tostring(i),
                        content = base_content,
                        actor_id = mem_user,
                    }))
                    doc_ids[i] = d.node_id
                end

                local lua_kb_baseline = lua_mem_kb()

                -- Spawn all 50 live rooms concurrently and push 10 updates into each (500 live updates!)
                local t_spawn = now_ms()
                local snaps: { string } = {}
                for i = 1, room_count do
                    local j = assert(room_client.call(mem_store, doc_ids[i], "join", { actor_id = mem_user, can_write = true }, room_opts))
                    test.is_true(j.ok)
                    snaps[i] = assert(base64.decode(j.snapshot_b64))
                end
                local spawn_50_ms = now_ms() - t_spawn
                local lua_kb_50_spawned = lua_mem_kb()

                local multi_latencies: { number } = {}
                local t_burst = now_ms()
                for step = 1, 10 do
                    for i = 1, room_count do
                        local delta = assert(yrs.apply_text_edit(snaps[i], base_content .. " r" .. tostring(i) .. "s" .. tostring(step), 2000 + i * 20 + step))
                        local t0 = now_ms()
                        local res = assert(room_client.call(mem_store, doc_ids[i], "apply_update", {
                            actor_id = mem_user, can_write = true, update_bytes = delta,
                        }, room_opts))
                        multi_latencies[#multi_latencies + 1] = now_ms() - t0
                        test.is_true(res.ok, tostring(res.error))
                        snaps[i] = assert(yrs.merge_updates({ snaps[i], delta }))
                    end
                end
                local burst_500_ms = now_ms() - t_burst
                local lua_kb_50_active = lua_mem_kb()

                -- Verify all 50 actors are registered right now
                local active_before = 0
                for i = 1, room_count do
                    if process.registry.lookup(room_client.room_name(mem_store, doc_ids[i])) then
                        active_before = active_before + 1
                    end
                end
                test.eq(active_before, room_count)

                -- All users leave -> wait for idle auto-exit across ALL 50 rooms
                for i = 1, room_count do
                    assert(room_client.call(mem_store, doc_ids[i], "leave", { actor_id = mem_user }, room_opts))
                end
                local t_reclaim = now_ms()
                local remaining = room_count
                while remaining > 0 and now_ms() - t_reclaim < 8000 do
                    time.sleep("25ms")
                    remaining = 0
                    for i = 1, room_count do
                        if process.registry.lookup(room_client.room_name(mem_store, doc_ids[i])) then
                            remaining = remaining + 1
                        end
                    end
                end
                local reclaim_50_ms = now_ms() - t_reclaim
                test.eq(remaining, 0, "ALL 50 doc_room actors must auto-exit on idle")
                snaps = {}
                local lua_kb_after_exit = lua_mem_kb()

                -- Wave 2: 20 rapid spawn->edit->exit cycles to verify zero leak drift
                for i = 1, 20 do
                    local j = assert(room_client.call(mem_store, doc_ids[i], "join", { actor_id = mem_user, can_write = true }, room_opts))
                    local s = assert(base64.decode(j.snapshot_b64))
                    local d = assert(yrs.apply_text_edit(s, base_content .. " wave2-" .. tostring(i), 9000 + i))
                    assert(room_client.call(mem_store, doc_ids[i], "apply_update", { actor_id = mem_user, can_write = true, update_bytes = d }, room_opts))
                    assert(room_client.call(mem_store, doc_ids[i], "leave", { actor_id = mem_user }, room_opts))
                end
                for _ = 1, 60 do
                    time.sleep("25ms")
                    remaining = 0
                    for i = 1, 20 do
                        if process.registry.lookup(room_client.room_name(mem_store, doc_ids[i])) then
                            remaining = remaining + 1
                        end
                    end
                    if remaining == 0 then break end
                end
                test.eq(remaining, 0, "ALL 20 wave-2 actors must auto-exit on idle")
                local lua_kb_after_wave2 = lua_mem_kb()

                table.sort(multi_latencies)
                record_bench("MULTI_ROOM_MEMORY_50", {
                    rooms = room_count,
                    updates_total = #multi_latencies,
                    spawn_50_ms = math.floor(spawn_50_ms * 100) / 100,
                    burst_500_ms = math.floor(burst_500_ms * 100) / 100,
                    ops_per_sec = math.floor((#multi_latencies / (burst_500_ms / 1000.0)) * 10) / 10,
                    p50_ms = percentile(multi_latencies, 50),
                    p95_ms = percentile(multi_latencies, 95),
                    p99_ms = percentile(multi_latencies, 99),
                    active_before_exit = active_before,
                    active_after_exit = remaining,
                    reclaim_50_ms = math.floor(reclaim_50_ms * 100) / 100,
                    lua_kb_baseline = lua_kb_baseline,
                    lua_kb_50_spawned = lua_kb_50_spawned,
                    lua_kb_50_active = lua_kb_50_active,
                    lua_kb_after_exit = lua_kb_after_exit,
                    lua_kb_after_wave2 = lua_kb_after_wave2,
                    per_room_delta_kb = math.floor(((lua_kb_50_active - lua_kb_baseline) / room_count) * 10) / 10,
                })
            end)
            store.delete_store(mem_store)
            if not ok_b then error(err_b) end
        end)
    end)
end

local function define_rooms_mem()
    test.describe("Isolated 50-Room OS RSS Memory Profile", function()
        test.it("measures OS VmRSS across baseline -> yrs WASM -> 50 active rooms -> idle auto-exit", function()
            local mem_store = uuid.v7()
            assert(store.create_store(mem_store, "bench-embed", {}, {}))
            local mem_user = uuid.v7()
            local ok, err = pcall(function()
                local room_count = 50
                local doc_ids: { string } = {}
                local room_opts = { compact_count = 20, idle_exit_ms = 120 }
                local base_content = make_sections(12)
                for i = 1, room_count do
                    local d = assert(documents.create(mem_store, {
                        title = "RSS Room " .. tostring(i),
                        content = base_content,
                        actor_id = mem_user,
                    }))
                    doc_ids[i] = d.node_id
                end

                -- Phase 1: Booted + docs seeded, BEFORE any WASM call or live room
                time.sleep("600ms")
                local t_baseline = now_ms()

                -- Phase 2: Load Rust yrs WASM once (inline pool)
                local seeded = assert(yrs.seed_text(base_content, 1))
                test.is_true(#seeded > 0)
                time.sleep("600ms")
                local t_wasm = now_ms()

                -- Phase 3: 50 concurrent active doc_room actors + 5 updates each (250 updates)
                local snaps: { string } = {}
                for i = 1, room_count do
                    local j = assert(room_client.call(mem_store, doc_ids[i], "join", { actor_id = mem_user, can_write = true }, room_opts))
                    test.is_true(j.ok)
                    snaps[i] = assert(base64.decode(j.snapshot_b64))
                end
                for step = 1, 5 do
                    for i = 1, room_count do
                        local d = assert(yrs.apply_text_edit(snaps[i], base_content .. " r" .. tostring(i) .. "s" .. tostring(step), 3000 + i * 10 + step))
                        local res = assert(room_client.call(mem_store, doc_ids[i], "apply_update", {
                            actor_id = mem_user, can_write = true, update_bytes = d,
                        }, room_opts))
                        test.is_true(res.ok)
                        snaps[i] = assert(yrs.merge_updates({ snaps[i], d }))
                    end
                end
                time.sleep("600ms")
                local t_50_active = now_ms()

                -- Phase 4: All leave -> wait for ALL 50 rooms to auto-exit
                for i = 1, room_count do
                    assert(room_client.call(mem_store, doc_ids[i], "leave", { actor_id = mem_user }, room_opts))
                end
                for _ = 1, 60 do
                    time.sleep("25ms")
                    local rem = 0
                    for i = 1, room_count do
                        if process.registry.lookup(room_client.room_name(mem_store, doc_ids[i])) then rem = rem + 1 end
                    end
                    if rem == 0 then break end
                end
                snaps = {}
                if type(collectgarbage) == "function" then
                    collectgarbage("collect")
                    collectgarbage("collect")
                end
                time.sleep("600ms")
                local t_50_exited = now_ms()

                record_bench("ROOMS_RSS_PHASES_MS", {
                    t_baseline_ms = math.floor(t_baseline),
                    t_wasm_loaded_ms = math.floor(t_wasm),
                    t_50_active_ms = math.floor(t_50_active),
                    t_50_exited_ms = math.floor(t_50_exited),
                })
            end)
            store.delete_store(mem_store)
            if not ok then error(err) end
        end)
    end)
end

return {
    run = test.run_cases(define_tests),
    run_bench = test.run_cases(define_benchmarks),
    run_rooms_mem = test.run_cases(define_rooms_mem),
}
