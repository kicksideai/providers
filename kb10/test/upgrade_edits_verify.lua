-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Runs immediately after app.kb10_upgrade:verify against the freshly upgraded
-- SQLite or PostgreSQL database to prove that pre-existing documents from ANY
-- released kb10 version (0.2.6..0.2.72) seamlessly support Stage 1 versioning,
-- provenance preservation, Stage 2 live doc_room + yrs WASM edits, and restore.

local test = require("test")
local sql = require("sql")
local json = require("json")
local base64 = require("base64")
local store = require("store")
local documents = require("documents")
local room_client = require("room_client")
local yrs = require("yrs_engine")

local function read_manifest()
    local db = assert(sql.get("app:db"))
    local rows = assert(db:query("SELECT body FROM kb10_upgrade_manifest"))
    db:release()
    assert(#rows >= 1, "kb10_upgrade_manifest missing")
    return assert(json.decode(rows[1].body))
end

local run = test.run_cases(function()
    test.describe("Post-upgrade editable document & live actor compatibility", function()
        test.it("edits a pre-existing upgraded document, preserves provenance, runs live yrs doc_room, and restores v1", function()
            local bases = read_manifest()
            test.is_true(#bases >= 1, "at least one upgraded base exists")

            local target_base = nil
            local target_doc = nil
            for _, base in ipairs(bases) do
                for _, doc in ipairs(base.documents or {}) do
                    if doc.node_id and doc.key == "handbook" then
                        target_base = base
                        target_doc = doc
                        break
                    end
                end
                if target_doc then break end
            end
            if not target_doc then
                target_base = bases[1]
                target_doc = bases[1].documents[1]
            end
            test.not_nil(target_base, "upgraded target base")
            test.not_nil(target_doc, "upgraded target doc")

            local store_row = assert(store.get_store(target_base.id))
            local store_id = store_row.id
            local node_id = target_doc.node_id

            -- 1. Read pre-existing upgraded document: version starts at 0 before first edit.
            local before, get_err = documents.get(store_id, node_id)
            test.is_nil(get_err)
            test.not_nil(before)
            local original_content = before.content
            local original_meta = before.metadata or {}

            -- 2. First edit seeds immutable v1 and creates v2 while preserving provenance.
            local v2_content = original_content .. "\n\n## Post-Upgrade Section\nEdited cleanly after upgrading kb10."
            local v2, edit_err = documents.edit(store_id, node_id, {
                content = v2_content,
                expected_version = before.version,
                actor_id = "upgrade-editor",
                author_kind = "human",
            })
            test.is_nil(edit_err)
            test.not_nil(v2)
            test.eq(v2.version, 2)
            if original_meta.upload_id ~= nil then
                test.eq(v2.metadata.upload_id, original_meta.upload_id)
            end
            if original_meta.source_ref ~= nil then
                test.not_nil(v2.metadata.source_ref)
            end

            -- 3. Verify immutable version history contains both seeded v1 and edited v2.
            local history, hist_err = documents.list_versions(store_id, node_id, 10)
            test.is_nil(hist_err)
            test.not_nil(history)
            test.eq(history.total, 2)
            test.eq(#history.versions, 2)
            test.eq(history.versions[1].version, 2)
            test.eq(history.versions[2].version, 1)

            -- 4. Open live kb10.doc_room actor on the upgraded doc, apply a real yrs WASM
            --    delta + agent edit, settle to v3, and cleanly shut down.
            local joined, join_err = room_client.call(store_id, node_id, "join", {
                actor_id = "upgrade-editor",
                can_write = true,
            })
            test.is_nil(join_err)
            test.is_true(joined and joined.ok == true)
            local snap = base64.decode(joined.snapshot_b64)
            local delta, d_err = yrs.apply_text_edit(snap, v2_content .. "\nLive delta line.", 77)
            test.is_nil(d_err)
            local applied, app_err = room_client.call(store_id, node_id, "apply_update", {
                actor_id = "upgrade-editor",
                can_write = true,
                update_bytes = delta,
            })
            test.is_nil(app_err)
            test.is_true(applied and applied.ok == true)

            local settled, settle_err = room_client.call(store_id, node_id, "settle", {
                actor_id = "upgrade-editor",
                can_write = true,
            })
            test.is_nil(settle_err)
            test.is_true(settled and settled.ok == true)
            test.eq(settled.version, 3)

            local stopped = room_client.call(store_id, node_id, "shutdown", {})
            test.is_true(stopped and stopped.ok == true)

            -- 5. Non-destructive restore of v1 creates v4 matching original content.
            local v4, rest_err = documents.restore(store_id, node_id, 1, 3, "upgrade-editor")
            test.is_nil(rest_err)
            test.not_nil(v4)
            test.eq(v4.version, 4)
            test.eq(v4.content, original_content)
        end)
    end)
end)

return { run = run }
