-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- TDD tests for migrations 21+22 (Library folders, templates, Trash, suggestions,
-- comments) and race-free Tiptap Y.XmlFragment CAS seeding + awareness presence
-- + reset_live on both SQLite and PostgreSQL.

local test = require("test")
local uuid = require("uuid")
local base64 = require("base64")
local store = require("store")
local documents = require("documents")
local document_live = require("document_live")
local library_org = require("library_org")
local document_collab = require("document_collab")
local room_client = require("room_client")
local yrs = require("yrs_engine")
local ops = require("ops")

local function create_test_store()
    local comp_id = uuid.v7()
    local sid, err = store.create_store(comp_id, "text-embedding-3-small", {}, { kb_type = "document", name = "OrgTest" })
    test.is_nil(err)
    test.not_nil(sid)
    return comp_id, sid
end

local function define_tests()
    test.describe("Library organization (folders, templates, Trash) & SQLite/PG cascades", function()
        test.it("supports folder CRUD, document move, template/trash scopes, safe folder delete, and full store cascade", function()
            local comp_id, sid = create_test_store()

            local f1, f1_err = library_org.create_folder(sid, "Contracts", nil, "user-ann")
            test.is_nil(f1_err)
            test.eq(f1.name, "Contracts")
            local f2, f2_err = library_org.create_folder(sid, "2025", f1.id, "user-ann")
            test.is_nil(f2_err)
            test.eq(f2.parent_id, f1.id)

            local d1, d1_err = documents.create(sid, { title = "Service agreement", content = "# Service agreement\n\nBody.", actor_id = "user-ann" })
            test.is_nil(d1_err)
            local d2, d2_err = documents.create(sid, { title = "NDA Template", content = "# NDA\n\nTemplate.", actor_id = "user-ann" })
            test.is_nil(d2_err)
            local d3, d3_err = documents.create(sid, { title = "Old Draft", content = "# Draft", actor_id = "user-ben" })
            test.is_nil(d3_err)

            local org1, o1_err = library_org.update_document_org(sid, d1.node_id, {
                folder_id = f2.id,
                last_editor_id = "user-ann",
                last_editor_name = "Ann Weber",
                last_editor_kind = "human",
            })
            test.is_nil(o1_err)
            test.eq(org1.folder_id, f2.id)

            local _, o2_err = library_org.update_document_org(sid, d2.node_id, { is_template = true })
            test.is_nil(o2_err)
            local _, o3_err = library_org.update_document_org(sid, d3.node_id, { trash = true, actor_id = "user-ben" })
            test.is_nil(o3_err)

            -- Verify browse_page scope filtering: documents excludes templates & trash!
            local docs_page, dp_err = store.browse_page(sid, { scope = "documents", limit = 50, offset = 0 })
            test.is_nil(dp_err)
            test.eq(#docs_page.nodes, 1)
            test.eq(docs_page.nodes[1].id, d1.node_id)

            local folder_page, fp_err = store.browse_page(sid, { scope = "documents", folder_id = f2.id, limit = 50, offset = 0 })
            test.is_nil(fp_err)
            test.eq(#folder_page.nodes, 1)
            test.eq(folder_page.nodes[1].id, d1.node_id)

            local tpl_page, tp_err = store.browse_page(sid, { scope = "templates", limit = 50, offset = 0 })
            test.is_nil(tp_err)
            test.eq(#tpl_page.nodes, 1)
            test.eq(tpl_page.nodes[1].id, d2.node_id)

            local trash_page, tr_err = store.browse_page(sid, { scope = "trash", limit = 50, offset = 0 })
            test.is_nil(tr_err)
            test.eq(#trash_page.nodes, 1)
            test.eq(trash_page.nodes[1].id, d3.node_id)

            local counts, c_err = library_org.scope_counts(sid)
            test.is_nil(c_err)
            test.eq(counts.templates, 1)
            test.eq(counts.trash, 1)

            -- Restore from Trash preserves exact node_id!
            local _, rest_err = library_org.update_document_org(sid, d3.node_id, { restore = true })
            test.is_nil(rest_err)
            local after_restore, ar_err = store.browse_page(sid, { scope = "documents", limit = 50, offset = 0 })
            test.is_nil(ar_err)
            test.eq(#after_restore.nodes, 2)

            -- Deleting folder f2 re-parents d1 cleanly to f1 without orphaning it!
            local del_ok, df_err = library_org.delete_folder(sid, f2.id)
            test.is_nil(df_err)
            test.is_true(del_ok)
            local org_after = library_org.get_document_org(sid, d1.node_id)
            test.eq(org_after.folder_id, f1.id)

            -- Deleting store cascades all folders & org rows cleanly (SQLite FK-off + PG)
            local _, ds_err = store.delete_store(comp_id)
            test.is_nil(ds_err)
            local db = assert(ops.get_db())
            local frows = assert(db:query("SELECT COUNT(*) AS n FROM kb10_folders WHERE store_id = $1", { sid }))
            local orows = assert(db:query("SELECT COUNT(*) AS n FROM kb10_document_org WHERE store_id = $1", { sid }))
            db:release()
            test.eq(tonumber(frows[1].n), 0)
            test.eq(tonumber(orows[1].n), 0)
        end)
    end)

    test.describe("Suggestions (Accept/Decline) and Comments", function()
        test.it("persists, counts, resolves suggestions & comments and cascades on document delete", function()
            local comp_id, sid = create_test_store()
            local doc, d_err = documents.create(sid, { title = "Agreement", content = "# Agreement\n\nTerm: 12 months.", actor_id = "user-ann" })
            test.is_nil(d_err)

            local sug, s_err = document_collab.create_suggestion(sid, doc.node_id, {
                author_id = "agent-contract",
                author_name = "Contract agent",
                author_kind = "agent",
                summary = "Extend term to 24 months",
                base_version = 1,
                proposed_content = "# Agreement\n\nTerm: 24 months.",
            })
            test.is_nil(s_err)
            test.eq(sug.status, "pending")

            local counts, c_err = document_collab.batch_pending_suggestion_counts(sid, { doc.node_id })
            test.is_nil(c_err)
            test.eq(counts[doc.node_id], 1)

            local resolved, r_err = document_collab.resolve_suggestion(sid, doc.node_id, sug.id, "accept", "user-ann")
            test.is_nil(r_err)
            test.eq(resolved.status, "accepted")

            -- Double-resolving returns CONFLICT
            local _, dup_err = document_collab.resolve_suggestion(sid, doc.node_id, sug.id, "decline", "user-ann")
            test.not_nil(dup_err)

            local com, cm_err = document_collab.create_comment(sid, doc.node_id, {
                author_id = "user-ben",
                author_name = "Ben Ortiz",
                body = "Confirmed with finance.",
                anchor_quote = "Term: 12 months.",
            })
            test.is_nil(cm_err)
            local open_list = assert(document_collab.list_comments(sid, doc.node_id, false))
            test.eq(#open_list, 1)

            local ok, rc_err = document_collab.resolve_comment(sid, doc.node_id, com.id, true, "user-ann")
            test.is_nil(rc_err)
            test.is_true(ok)
            local after_list = assert(document_collab.list_comments(sid, doc.node_id, false))
            test.eq(#after_list, 0)

            -- Deleting node cascades suggestions & comments cleanly on SQLite & PG
            local deleted, del_err = store.delete_node(sid, doc.node_id)
            test.is_nil(del_err)
            test.is_true(deleted)
            local db = assert(ops.get_db())
            local srows = assert(db:query("SELECT COUNT(*) AS n FROM kb10_document_suggestions WHERE store_id = $1", { sid }))
            local crows = assert(db:query("SELECT COUNT(*) AS n FROM kb10_document_comments WHERE store_id = $1", { sid }))
            db:release()
            test.eq(tonumber(srows[1].n), 0)
            test.eq(tonumber(crows[1].n), 0)

            store.delete_store(comp_id)
        end)
    end)

    test.describe("doc_room race-free Tiptap CAS seed, awareness, peek_editors, and reset_live", function()
        test.it("supports unseeded tiptap join -> CAS seed -> presence -> peek_editors -> settle(content) -> reset_live", function()
            local comp_id, sid = create_test_store()
            local doc, d_err = documents.create(sid, { title = "Live Spec", content = "# Live Spec\n\nInitial text.", actor_id = "user-ann" })
            test.is_nil(d_err)

            -- 1. First tiptap join returns seeded = false + stored Markdown
            local j1, j1_err = room_client.call(sid, doc.node_id, "join", {
                actor_id = "user-ann",
                can_write = true,
                format = "tiptap",
                name = "Ann Weber",
                color = "#2563eb",
            })
            test.is_nil(j1_err)
            test.is_true(j1.ok)
            test.eq(j1.seeded, false)
            test.eq(j1.content, "# Live Spec\n\nInitial text.")
            test.eq(#j1.editors, 1)

            -- 2. Non-spawning peek_editors sees 1 active editor on open doc, 0 on closed doc
            local peek = room_client.peek_editors(sid, { doc.node_id, uuid.v7() })
            test.eq(peek[doc.node_id], 1)

            -- 3. Race-free CAS seed: first caller wins, second caller gets already_seeded = true
            local seed1 = assert(yrs.seed_text("# Live Spec\n\nSeed 1", 1))
            local seed2 = assert(yrs.seed_text("# Live Spec\n\nSeed 2", 2))
            local s1, s1_err = room_client.call(sid, doc.node_id, "seed", {
                actor_id = "user-ann",
                can_write = true,
                update_bytes = seed1,
            })
            test.is_nil(s1_err)
            test.is_true(s1.ok)
            test.is_true(s1.seeded)

            local s2, s2_err = room_client.call(sid, doc.node_id, "seed", {
                actor_id = "user-ben",
                can_write = true,
                update_bytes = seed2,
            })
            test.is_nil(s2_err)
            test.is_true(s2.ok)
            test.is_true(s2.already_seeded)
            local expected_b64 = base64.encode(seed1)
            test.eq(s2.snapshot_b64, expected_b64)

            -- 4. Settle with Tiptap-converted Markdown updates document version & last_editor
            local settled, st_err = room_client.call(sid, doc.node_id, "settle", {
                actor_id = "user-ann",
                actor_name = "Ann Weber",
                can_write = true,
                content = "# Live Spec\n\nUpdated via Tiptap.",
                title = "Live Spec v2",
            })
            test.is_nil(st_err)
            test.is_true(settled.ok)
            test.eq(settled.version, 2)

            local org = library_org.get_document_org(sid, doc.node_id)
            test.eq(org.last_editor_name, "Ann Weber")

            -- 5. reset_live clears live snapshot so restore cleanly re-seeds
            local rst, rst_err = room_client.call_if_active(sid, doc.node_id, "reset_live", {
                content = "# Live Spec\n\nInitial text.",
                title = "Live Spec",
                version = 3,
            })
            test.is_nil(rst_err)
            test.is_true(rst.ok)
            local loaded = assert(document_live.load(sid, doc.node_id))
            test.eq(loaded.exists, false)

            room_client.call_if_active(sid, doc.node_id, "shutdown", {})
            store.delete_store(comp_id)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
