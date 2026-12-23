-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- End-to-end TDD suite covering:
--   1. Document CRUD, immutable version history, CAS optimistic concurrency
--      (409 conflict on stale expected_version), provenance preservation,
--      size/author bounds, cross-store isolation, and SQLite/PG cascade cleanup.
--   2. Selective chunk re-embedding through source_materializer + materializer_store
--      on real SQLite & PostgreSQL: proves 1-sentence edits, top-of-doc insertions,
--      large table row edits, model changes, and >20% rewrites behave with exact
--      embedding/enrichment/summary call counts, retained node/vector IDs, and
--      zero orphan rows.

local sql = require("sql")
local json = require("json")
local uuid = require("uuid")
local test = require("test")
local store = require("store")
local documents = require("documents")
local materializer = require("source_materializer")
local materializer_store = require("materializer_store")
local ops = require("ops")

local DIMS = store.VECTOR_DIMENSIONS

local function mock_vector(seed: number): { number }
    local v: { number } = {}
    for i = 1, DIMS do
        v[i] = ((seed * 17 + i) % 100) / 100.0
    end
    return v
end

local function make_sections(count: integer, override: { [integer]: string }?): string
    local parts: { string } = {}
    for i = 1, count do
        local body = (override and override[i]) or
            ("Section " .. tostring(i) .. " covers operational procedure " .. tostring(i) ..
             " in sufficient detail so that each section forms a self-contained retrieval chunk " ..
             "with deterministic content boundaries. " .. string.rep("Detail sentence " .. tostring(i) .. ". ", 10))
        parts[#parts + 1] = "## Section " .. tostring(i) .. "\n\n" .. body
    end
    return table.concat(parts, "\n\n")
end

local function make_table(rows: integer, edited_row: integer?, edited_val: string?): string
    local lines: { string } = {
        "| Item | Owner | Amount |",
        "| --- | --- | --- |",
    }
    for i = 1, rows do
        local val = (edited_row == i and edited_val) or tostring(i * 37)
        lines[#lines + 1] = "| Part " .. tostring(i) .. " of inventory | Team " .. tostring(i % 7) .. " | " .. val .. " |"
    end
    return table.concat(lines, "\n")
end

local function sql_scalar(query: string, params: { any }): integer
    local db = assert(sql.get("app:db"))
    local rows, err = db:query(query, params)
    db:release()
    assert(err == nil, tostring(err))
    return math.floor(tonumber(rows and rows[1] and (rows[1].c or rows[1].count)) or 0)
end

local function sql_chunk_map(store_id: string, doc_id: string): { [string]: { node_id: string, emb_id: string, chunk_index: integer?, prefix: string? } }
    local db = assert(sql.get("app:db"))
    local dialect = assert(ops.get_db_type(db))
    local rows, err
    if dialect == sql.type.POSTGRES then
        rows, err = db:query([[SELECT n.id, n.content, n.metadata, e.id AS emb_id
            FROM kb10_nodes n
            LEFT JOIN kb10_embeddings e ON e.store_id = n.store_id AND e.node_id = n.id
            WHERE n.store_id = $1 AND n.parent_id = $2 AND n.node_type = 'chunk']], { store_id, doc_id })
    else
        rows, err = db:query([[SELECT n.id, n.content, n.metadata, n.embedding_ids AS emb_id
            FROM kb10_nodes n
            WHERE n.store_id = $1 AND n.parent_id = $2 AND n.node_type = 'chunk']], { store_id, doc_id })
    end
    db:release()
    assert(err == nil, tostring(err))
    ops.decode_metadata(rows)
    local out: { [string]: any } = {}
    for _, r in ipairs(rows or {}) do
        local meta = type(r.metadata) == "table" and r.metadata or {}
        out[tostring(r.id)] = {
            node_id = tostring(r.id),
            content = tostring(r.content or ""),
            emb_id = tostring(r.emb_id or ""),
            chunk_index = meta.chunk_index and tonumber(meta.chunk_index) or nil,
            prefix = meta.contextual_prefix,
        }
    end
    return out
end

local function define()
    test.describe("Editable documents, CAS versioning & cascade integrity", function()
        test.it("supports create, edit, CAS conflict, first-edit seeding with provenance, restore, bounds, isolation & cascade delete", function()
            local store_a = uuid.v7()
            local store_b = uuid.v7()
            local actor_1 = uuid.v7()
            local actor_2 = uuid.v7()
            assert(store.create_store(store_a, "embed-v1", {}, {}))
            assert(store.create_store(store_b, "embed-v1", {}, {}))

            local ok, failure = pcall(function()
                -- 1. Create document v1
                local created, cerr = documents.create(store_a, {
                    title = "Runbook",
                    content = "# Runbook\n\nInitial version.",
                    actor_id = actor_1,
                    author_kind = "human",
                })
                test.is_nil(cerr, tostring(cerr))
                test.not_nil(created)
                test.eq(created.version, 1)
                test.eq(created.external_version, "edit:" .. created.node_id .. ":1")

                -- Cross-store isolation: Store B cannot read or edit Store A's document.
                local cross_doc, cross_err = documents.get(store_b, created.node_id)
                test.is_nil(cross_doc)
                test.is_true(errors.is(cross_err, errors.NOT_FOUND))

                local cross_edit, cross_edit_err = documents.edit(store_b, created.node_id, {
                    content = "hijack", expected_version = 1, actor_id = actor_2,
                })
                test.is_nil(cross_edit)
                test.is_true(errors.is(cross_edit_err, errors.NOT_FOUND))

                -- 2. Edit with matching expected_version = 1 -> version 2
                local v2, v2_err = documents.edit(store_a, created.node_id, {
                    title = "Runbook v2",
                    content = "# Runbook\n\nSecond version.",
                    expected_version = 1,
                    actor_id = actor_1,
                    author_kind = "human",
                })
                test.is_nil(v2_err, tostring(v2_err))
                test.eq(v2.version, 2)
                test.eq(v2.base_version, 1)

                -- 3. Stale concurrent edit with expected_version = 1 -> 409 CONFLICT
                local stale, stale_err = documents.edit(store_a, created.node_id, {
                    content = "# Runbook\n\nStale edit that must not overwrite v2.",
                    expected_version = 1,
                    actor_id = actor_2,
                })
                test.is_nil(stale)
                test.not_nil(stale_err)
                test.is_true(errors.is(stale_err, errors.CONFLICT))
                local details = stale_err:details()
                test.eq(details.code, "version_conflict")
                test.eq(details.current_version, 2)
                test.eq(details.current_content, "# Runbook\n\nSecond version.")

                -- 4. Restore version 1 -> appends immutable version 3
                local v3, v3_err = documents.restore(store_a, created.node_id, 1, 2, actor_2)
                test.is_nil(v3_err, tostring(v3_err))
                test.eq(v3.version, 3)
                test.eq(v3.content, "# Runbook\n\nInitial version.")

                local hist, hist_err = documents.list_versions(store_a, created.node_id, 10, 0)
                test.is_nil(hist_err, tostring(hist_err))
                test.eq(hist.total, 3)
                test.eq(hist.versions[1].version, 3)
                test.eq(hist.versions[1].author_kind, "restore")
                test.eq(hist.versions[2].version, 2)
                test.eq(hist.versions[3].version, 1)

                -- 5. Size & validation bounds
                local huge = string.rep("x", documents.MAX_DOCUMENT_BYTES + 1)
                local big_res, big_err = documents.edit(store_a, created.node_id, {
                    content = huge, expected_version = 3, actor_id = actor_1,
                })
                test.is_nil(big_res)
                test.is_true(errors.is(big_err, errors.INVALID))
                test.eq(big_err:details().code, "payload_too_large")

                local bad_kind, bad_kind_err = documents.edit(store_a, created.node_id, {
                    content = "ok", expected_version = 3, author_kind = "superuser",
                })
                test.is_nil(bad_kind)
                test.is_true(errors.is(bad_kind_err, errors.INVALID))

                -- 6. First-edit seeding on an imported document preserves provenance
                local imported_upload = uuid.v7()
                local imported_id = assert(store.insert_node(store_a, {
                    node_type = "document",
                    content = "Imported PDF body.",
                    content_type = "text/markdown",
                    metadata = {
                        title = "Contract.pdf",
                        upload_id = imported_upload,
                        original_filename = "Contract.pdf",
                        original_mime_type = "application/pdf",
                        external_source = "knowledge.kb",
                        external_id = "upload:" .. imported_upload,
                        external_version = "delivery:drive:1",
                        source_ref = { kind = "upload", upload_id = imported_upload },
                    },
                }))
                local pre = assert(documents.get(store_a, imported_id))
                test.eq(pre.version, 0)

                local edited_imp, imp_err = documents.edit(store_a, imported_id, {
                    content = "Imported PDF body, corrected by human.",
                    expected_version = 0,
                    actor_id = actor_1,
                    author_kind = "human",
                })
                test.is_nil(imp_err, tostring(imp_err))
                test.eq(edited_imp.version, 2)
                test.eq(edited_imp.base_version, 1)
                test.eq(edited_imp.metadata.upload_id, imported_upload)
                test.eq(edited_imp.metadata.original_filename, "Contract.pdf")
                test.eq(edited_imp.metadata.original_mime_type, "application/pdf")
                test.eq(edited_imp.metadata.source_ref.upload_id, imported_upload)
                test.is_true(edited_imp.external_version:sub(1, 5) == "edit:")

                local seed_snap = assert(documents.get_version(store_a, imported_id, 1))
                test.eq(seed_snap.author_kind, "seed")
                test.eq(seed_snap.content, "Imported PDF body.")

                -- 7. Cascade delete on single document leaves 0 version rows
                test.eq(sql_scalar("SELECT COUNT(*) AS c FROM kb10_document_versions WHERE store_id = $1 AND node_id = $2",
                    { store_a, created.node_id }), 3)
                assert(store.delete_node(store_a, created.node_id))
                test.eq(sql_scalar("SELECT COUNT(*) AS c FROM kb10_document_versions WHERE store_id = $1 AND node_id = $2",
                    { store_a, created.node_id }), 0)

                -- 8. Cascade delete on store leaves 0 version rows
                test.eq(sql_scalar("SELECT COUNT(*) AS c FROM kb10_document_versions WHERE store_id = $1", { store_a }), 2)
                assert(store.delete_store(store_a))
                test.eq(sql_scalar("SELECT COUNT(*) AS c FROM kb10_document_versions WHERE store_id = $1", { store_a }), 0)
            end)

            store.delete_store(store_a)
            store.delete_store(store_b)
            if not ok then error(failure) end
        end)
    end)

    test.describe("Selective chunk re-embedding on document edits", function()
        test.it("re-embeds ONLY affected chunks, preserves untouched node/vector IDs, handles shifts, tables, model changes & >20% rewrites", function()
            local store_id = uuid.v7()
            local ext_id = "doc:selective-" .. uuid.v7()
            assert(store.create_store(store_id, "embed-v1", {
                chunk_size = 600,
                chunk_overlap = 50,
                summary_model = "fast-sum",
                chunk_enrichment_model = "fast-ctx",
                summary_max_chars = 800,
            }, {}))

            local ok, failure = pcall(function()
                local store_row = assert(store.get_store(store_id))
                local target = {
                    store_row = store_row,
                    store = materializer_store,
                    source_thread_id = store_id,
                }
                local counters = { embed_texts = 0, summarize = 0, enrich_chunks = 0 }
                local function reset_counters()
                    counters.embed_texts = 0
                    counters.summarize = 0
                    counters.enrich_chunks = 0
                end
                local embedder = function(batch: { string }, _model: any, _dims: any)
                    local vecs = {}
                    for i, txt in ipairs(batch) do
                        counters.embed_texts = counters.embed_texts + 1
                        vecs[i] = mock_vector(#txt + counters.embed_texts)
                    end
                    return { result = vecs }, nil
                end
                local summarizer = function(_content: string)
                    counters.summarize = counters.summarize + 1
                    return "Concise document summary #" .. tostring(counters.summarize), nil
                end
                local enrich_batch = function(_content: string, _sum: string, chunks: { string })
                    local out = {}
                    for i = 1, #chunks do
                        counters.enrich_chunks = counters.enrich_chunks + 1
                        out[i] = "Context prefix for chunk"
                    end
                    return out, nil
                end

                local seq = 0
                local function make_doc(content: string, version: string, title: string?): any
                    seq = seq + 1
                    local eid = uuid.v7()
                    local t = title or "Operations Manual"
                    return {
                        title = t,
                        content = content,
                        content_type = "text/markdown",
                        external_source = "knowledge.kb",
                        external_id = ext_id,
                        external_version = version,
                        source_ref = {
                            kind = "manual",
                            thread_id = store_id,
                            thread_event_id = eid,
                            thread_event_seq = seq,
                            external_source = "knowledge.kb",
                            external_id = ext_id,
                            external_version = version,
                        },
                        metadata = {
                            title = t,
                            external_source = "knowledge.kb",
                            external_id = ext_id,
                            external_version = version,
                            thread_id = store_id,
                            thread_event_id = eid,
                            thread_event_seq = seq,
                            source_ref = {
                                kind = "manual",
                                thread_id = store_id,
                                thread_event_id = eid,
                                thread_event_seq = seq,
                                external_source = "knowledge.kb",
                                external_id = ext_id,
                                external_version = version,
                            },
                        },
                    }
                end

                local base_md = make_sections(20) .. "\n\n## Inventory Table\n\n" .. make_table(60)

                -- Initial full ingest
                reset_counters()
                local r1, err1 = materializer.ingest_documents_into_store(
                    store_id, target, { make_doc(base_md, "edit:1") },
                    embedder, summarizer, nil, nil, nil, enrich_batch)
                test.is_nil(err1, tostring(err1))
                test.eq(r1.inserted, 1)
                test.is_true(r1.chunk_count >= 20, "expected >= 20 chunks, got " .. tostring(r1.chunk_count))
                test.eq(counters.summarize, 1)
                test.eq(counters.embed_texts, r1.chunk_count + 1) -- chunks + summary
                local doc_id = r1.notifications[1].document_node_id
                local chunks_v1 = sql_chunk_map(store_id, doc_id)

                -- Edit 1: Change 1 sentence in Section 10 of 20 -> ONLY Section 10 chunk re-embedded!
                local edited_md = make_sections(20, {
                    [10] = "Section 10 covers operational procedure 10 with ONE UPDATED SENTENCE added on Tuesday. " ..
                           string.rep("Detail sentence 10. ", 10),
                }) .. "\n\n## Inventory Table\n\n" .. make_table(60)
                reset_counters()
                local r2, err2 = materializer.ingest_documents_into_store(
                    store_id, target, { make_doc(edited_md, "edit:2") },
                    embedder, summarizer, nil, nil, nil, enrich_batch)
                test.is_nil(err2, tostring(err2))
                test.eq(counters.summarize, 0, "summary must be reused on small edit")
                test.is_true(counters.embed_texts <= 2, "expected <= 2 embedded chunks on 1-section edit, got " .. tostring(counters.embed_texts))
                test.is_true(counters.enrich_chunks <= 2, "expected <= 2 enriched chunks on 1-section edit, got " .. tostring(counters.enrich_chunks))

                local chunks_v2 = sql_chunk_map(store_id, doc_id)
                local retained_count = 0
                for id, prev in pairs(chunks_v1) do
                    if chunks_v2[id] then
                        test.eq(chunks_v2[id].emb_id, prev.emb_id, "unchanged chunk must keep exact embedding row")
                        retained_count = retained_count + 1
                    end
                end
                test.is_true(retained_count >= r1.chunk_count - 2, "almost all chunk node IDs must be retained in place")
                -- Exact embedding count = chunk_count + 1 summary (zero orphans!)
                test.eq(sql_scalar("SELECT COUNT(*) AS c FROM kb10_embeddings WHERE store_id = $1 AND parent_id = $2",
                    { store_id, doc_id }), r2.chunk_count + 1)

                -- Edit 2: Insert a new section at the TOP -> shifts chunk_index on all unchanged chunks without re-embedding them!
                local top_md = "## Section 0\n\nBrand new opening section inserted at the very top of the manual. " ..
                    string.rep("Opening context detail. ", 10) .. "\n\n" .. edited_md
                reset_counters()
                local r3, err3 = materializer.ingest_documents_into_store(
                    store_id, target, { make_doc(top_md, "edit:3") },
                    embedder, summarizer, nil, nil, nil, enrich_batch)
                test.is_nil(err3, tostring(err3))
                test.eq(counters.summarize, 0)
                test.is_true(counters.embed_texts <= 2, "top insertion must only embed new top chunk(s), got " .. tostring(counters.embed_texts))
                local chunks_v3 = sql_chunk_map(store_id, doc_id)
                local shifted_checked = 0
                for id, prev in pairs(chunks_v2) do
                    if chunks_v3[id] then
                        test.eq(chunks_v3[id].emb_id, prev.emb_id)
                        test.is_true((chunks_v3[id].chunk_index or 0) > (prev.chunk_index or 0),
                            "retained chunk_index must shift cleanly after top insertion")
                        shifted_checked = shifted_checked + 1
                    end
                end
                test.is_true(shifted_checked >= r2.chunk_count - 2)
                local root_node = assert(store.get_node(store_id, doc_id))
                test.eq(root_node.metadata.contextual_prefix_total_chunks, r3.chunk_count)
                test.eq(root_node.metadata.contextual_prefix_chunks, r3.chunk_count)

                -- Edit 3: Change 1 row in the 60-row table -> only that 20-row table slice re-embeds!
                local table_edit_md = "## Section 0\n\nBrand new opening section inserted at the very top of the manual. " ..
                    string.rep("Opening context detail. ", 10) .. "\n\n" ..
                    make_sections(20, {
                        [10] = "Section 10 covers operational procedure 10 with ONE UPDATED SENTENCE added on Tuesday. " ..
                               string.rep("Detail sentence 10. ", 10),
                    }) .. "\n\n## Inventory Table\n\n" .. make_table(60, 35, "99999")
                reset_counters()
                local r4, err4 = materializer.ingest_documents_into_store(
                    store_id, target, { make_doc(table_edit_md, "edit:4") },
                    embedder, summarizer, nil, nil, nil, enrich_batch)
                test.is_nil(err4, tostring(err4))
                test.eq(counters.summarize, 0)
                test.is_true(counters.embed_texts <= 4, "1 table row edit must only re-embed its slice, got " .. tostring(counters.embed_texts))
                test.eq(sql_scalar("SELECT COUNT(*) AS c FROM kb10_embeddings WHERE store_id = $1 AND parent_id = $2",
                    { store_id, doc_id }), r4.chunk_count + 1)

                -- Edit 4: Change >20% of chunks -> summary MUST regenerate!
                local big_overrides: { [integer]: string } = {}
                for i = 1, 10 do
                    big_overrides[i] = "Completely rewritten section " .. tostring(i) .. " with fresh policy. " ..
                        string.rep("Fresh statement " .. tostring(i) .. ". ", 10)
                end
                local rewrite_md = make_sections(20, big_overrides) .. "\n\n## Inventory Table\n\n" .. make_table(60, 35, "99999")
                reset_counters()
                local r5, err5 = materializer.ingest_documents_into_store(
                    store_id, target, { make_doc(rewrite_md, "edit:5") },
                    embedder, summarizer, nil, nil, nil, enrich_batch)
                test.is_nil(err5, tostring(err5))
                test.eq(counters.summarize, 1, ">20% change must regenerate summary")

                -- Edit 5: Embedding model changes -> ZERO reuse (must re-embed every chunk + summary)
                local db = assert(sql.get("app:db"))
                assert(db:execute("UPDATE kb10_stores SET embedding_model = 'embed-v2' WHERE id = $1", { store_id }))
                db:release()
                target.store_row = assert(store.get_store(store_id))
                reset_counters()
                local r6, err6 = materializer.ingest_documents_into_store(
                    store_id, target, { make_doc(rewrite_md, "edit:6") },
                    embedder, summarizer, nil, nil, nil, enrich_batch)
                test.is_nil(err6, tostring(err6))
                test.eq(counters.embed_texts, r6.chunk_count + 1, "model change must re-embed every chunk and summary")
            end)

            store.delete_store(store_id)
            if not ok then error(failure) end
        end)
    end)
end

return { run = test.run_cases(define) }
