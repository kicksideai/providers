-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local contract = require("contract")
local security = require("security")
local funcs = require("funcs")
local sql = require("sql")
local uuid = require("uuid")
local store = require("store")
local writer = require("writer")
local upload_record_repo = require("upload_record_repo")
local artifact_content_repo = require("artifact_content_repo")
local maintenance_runs = require("maintenance_runs")

local function assert_pages(store_id, documents, failures)
    local accepted = assert(store.browse_page(store_id, {scope = "documents"}))
    local rejected = assert(store.browse_page(store_id, {scope = "failures"}))
    local all = assert(store.browse_page(store_id, {top_level = true, node_type = "document"}))
    test.eq(accepted.total, documents)
    test.eq(#accepted.nodes, documents)
    test.eq(rejected.total, failures)
    test.eq(#rejected.nodes, failures)
    test.eq(all.total, documents + failures)
    local beyond = assert(store.browse_page(store_id, {scope = "documents", offset = 100}))
    test.eq(beyond.total, documents)
    test.eq(#beyond.nodes, 0)
    return accepted.nodes, rejected.nodes
end

local function with_store(check)
    local id = uuid.v7()
    assert(store.create_store(id, "test-model", {}, {}))
    local ok, failure = pcall(check, id)
    assert(store.delete_store(id))
    if not ok then error(failure) end
end

local function source_metadata(key, sequence)
    return {
        status = "completed",
        external_source = "fixture",
        external_id = key,
        thread_event_id = uuid.v7(),
        thread_event_seq = sequence,
    }
end

local function accept(store_id, key, sequence)
    local result = assert(store.replace_document(store_id, {
        document = {node_type = "document", content = "accepted", metadata = source_metadata(key, sequence)},
    }))
    return result.document_node_id
end

local function reject(store_id, key, sequence, commit)
    local db = assert(sql.get("app:db"))
    local dialect = assert(db:type())
    local tx = assert(db:begin())
    local id = assert(writer.reject_source_revision_tx(tx, dialect, store_id, store_id,
        source_metadata(key, sequence), "artifact_bytes_not_found"))
    if commit then assert(tx:commit()) else assert(tx:rollback()) end
    assert(select(2, db:release()) == nil)
    return id
end

local function get_store_snapshot(scope, args)
    local lifecycle = assert(contract.get("kickside.knowledge:kb_store_lifecycle"))
    local actor = security.new_actor("store-statistics-fixture", {})
    local binding = assert(lifecycle:with_scope(scope):with_actor(actor):open("kickside.kb10:kb_store_lifecycle"))
    return binding:get_store(args)
end

local function assert_statistics(row, expected)
    for name, count in pairs(expected) do test.eq(row.stats[name], count, name) end
    test.is_nil(row.stats.claim_count)
end

return {run = test.run_cases(function()
    test.describe("Store-owned document populations", function()
        test.it("keeps delayed standalone node writes out of a deleted store", function()
            local id = uuid.v7()
            assert(store.create_store(id, "test-model", {}, {}))
            assert(store.delete_store(id))

            local vector = {}
            for index = 1, 512 do vector[index] = index == 1 and 1 or 0 end
            local node = { node_type = "concept", content = "late node after teardown" }
            local results = {
                {writer.insert_node(id, node)},
                {writer.insert_graph_node(id, node)},
                {writer.write_node_with_embedding(id, node, vector)},
            }

            local db = assert(sql.get("app:db"))
            local nodes = assert(db:query("SELECT COUNT(*) AS n FROM kb10_nodes WHERE store_id=$1", { id }))[1].n
            local embeddings = assert(db:query("SELECT COUNT(*) AS n FROM kb10_embeddings WHERE store_id=$1", { id }))[1].n
            local lexical = 0
            if db:type() == sql.type.SQLITE then
                lexical = assert(db:query([[SELECT COUNT(*) AS n FROM kb10_nodes_fts
                    WHERE kb10_nodes_fts MATCH '"late node after teardown"']]))[1].n
            end
            assert(select(2, db:release()) == nil)
            test.eq(tonumber(nodes), 0)
            test.eq(tonumber(lexical), 0)
            test.eq(tonumber(embeddings), 0)
            for _, result in ipairs(results) do
                test.is_nil(result[1])
                test.not_nil(result[2])
                test.eq(result[2]:kind(), errors.NOT_FOUND)
            end
        end)

        test.it("leaves no nodes, edges, embeddings or full-text rows of a deleted store", function()
            with_store(function(id)
                local doc, concept, chunk = uuid.v7(), uuid.v7(), uuid.v7()
                local word = "purged" .. id:gsub("-", "")
                assert(store.insert_nodes(id, {
                    {id = doc, node_type = "document", content = word},
                    {id = chunk, node_type = "chunk", parent_id = doc, content = word},
                    {id = concept, node_type = "concept", content = word},
                }))
                assert(store.insert_edges(id, {{from_node_id = doc, to_node_id = concept, edge_type = "categorized_as"}}))
                local vector = {}
                for index = 1, 512 do vector[index] = index == 1 and 1 or 0 end
                assert(store.insert_embeddings(id, {{node_id = chunk, node_type = "chunk", parent_id = doc, embedding = vector}}))

                local db = assert(sql.get("app:db"))
                local function count(query, value)
                    return tonumber(assert(db:query(query, {value}))[1].n)
                end
                local function lexical()
                    if db:type() ~= sql.type.SQLITE then return 0 end
                    return count("SELECT COUNT(*) AS n FROM kb10_nodes_fts WHERE kb10_nodes_fts MATCH $1", word)
                end
                local tables = {"kb10_nodes", "kb10_edges", "kb10_embeddings"}
                for _, name in ipairs(tables) do
                    test.is_true(count("SELECT COUNT(*) AS n FROM " .. name .. " WHERE store_id=$1", id) > 0, name)
                end
                if db:type() == sql.type.SQLITE then test.is_true(lexical() > 0, "full-text rows") end

                assert(store.delete_store(id))

                for _, name in ipairs(tables) do
                    test.eq(count("SELECT COUNT(*) AS n FROM " .. name .. " WHERE store_id=$1", id), 0, name)
                end
                test.eq(lexical(), 0, "full-text rows")
                assert(select(2, db:release()) == nil)
            end)
        end)

        test.it("returns the same failed-root delta on an ordinary rejection replay", function()
            with_store(function(id)
                local metadata = source_metadata("missing", 7)
                local first = assert(writer.reject_source_revision(id, id, metadata, "artifact_bytes_not_found"))
                local replay = assert(writer.reject_source_revision(id, id, metadata, "artifact_bytes_not_found"))
                test.eq(first.retained, false)
                test.eq(first.failed_delta, 1)
                test.eq(replay.document_node_id, first.document_node_id)
                test.eq(replay.failed_delta, first.failed_delta)
                assert_pages(id, 0, 1)
            end)
        end)

        test.it("follows replacements, rejected updates, rollback and idempotent deletes", function()
            with_store(function(id)
                assert_pages(id, 0, 0)
                local accepted = accept(id, "first", 1)
                assert_pages(id, 1, 0)
                test.eq(accept(id, "first", 2), accepted)
                test.eq(reject(id, "first", 3, true), accepted)
                local docs = assert_pages(id, 1, 0)
                test.eq(docs[1].metadata.source_rejection.code, "artifact_bytes_not_found")

                reject(id, "second", 4, false)
                assert_pages(id, 1, 0)
                local failed = reject(id, "second", 4, true)
                local _, failures = assert_pages(id, 1, 1)
                test.eq(failures[1].id, failed)
                test.eq(accept(id, "second", 5), failed)
                assert_pages(id, 2, 0)
                assert(store.delete_documents_by_external_id(id, "fixture", "missing"))
                assert_pages(id, 2, 0)
                assert(store.delete_documents_by_external_id(id, "fixture", "first"))
                assert(store.delete_documents_by_external_id(id, "fixture", "first"))
                assert_pages(id, 1, 0)
            end)
        end)

        test.it("returns complete scoped statistics together with detail config or as a batch", function()
            local runtime = assert(security.policy("app:runtime_calls_only"))
            local authority = assert(security.policy("app:store_statistics_fixture_authority"))
            local scoped = assert(security.new_scope({runtime, authority}))
            local untrusted = assert(security.new_scope({runtime}))
            with_store(function(id)
                with_store(function(other)
                    local doc, concept, chunk, summary = uuid.v7(), uuid.v7(), uuid.v7(), uuid.v7()
                    assert(store.insert_nodes(id, {
                        {id = doc, node_type = "document"},
                        {node_type = "document", metadata = {status = "failed"}},
                        {id = chunk, node_type = "chunk", parent_id = doc},
                        {id = summary, node_type = "summary", parent_id = doc},
                        {id = concept, node_type = "concept"},
                        {node_type = "concept", metadata = {is_root = true}},
                    }))
                    assert(store.insert_edges(id, {{from_node_id = doc, to_node_id = concept, edge_type = "categorized_as"}}))
                    local vector = {}
                    for i = 1, 512 do vector[i] = i == 1 and 1 or 0 end
                    assert(store.insert_embeddings(id, {
                        {node_id = chunk, node_type = "chunk", parent_id = doc, embedding = vector},
                        {node_id = summary, node_type = "summary", parent_id = doc, embedding = vector},
                    }))
                    assert(store.insert_nodes(other, {{node_type = "document"}}))

                    local expected = {
                        document_count = 1, failed_count = 1, node_count = 6, edge_count = 1,
                        embedding_count = 2, concept_count = 1, chunk_count = 1, summary_count = 1,
                    }
                    local before = assert(get_store_snapshot(scoped, {component_id = id, stats = true}))
                    test.eq(before.embedding_model, "test-model")
                    test.not_nil(before.config)
                    test.not_nil(before.config_snapshot)
                    assert_statistics(before, expected)

                    local ids = {id}
                    for i = 2, 65 do ids[i] = uuid.v7() end
                    local batch = assert(get_store_snapshot(scoped, {component_ids = ids}))
                    test.eq(#batch.stores, 1)
                    test.eq(batch.stores[1].component_id, id)
                    test.is_nil(batch.stores[1].config)
                    assert_statistics(batch.stores[1], expected)

                    local _, duplicate_err = get_store_snapshot(scoped, {component_ids = {id, id}})
                    test.is_true(errors.is(duplicate_err, errors.INVALID))
                    local _, refused = get_store_snapshot(untrusted, {component_ids = {other}})
                    test.is_true(errors.is(refused, errors.PERMISSION_DENIED))
                    -- Without component READ access, direct get_store on another KB is refused.
                    local _, other_refused = get_store_snapshot(untrusted, {component_id = other})
                    test.not_nil(other_refused)
                    test.is_true(errors.is(other_refused, errors.PERMISSION_DENIED) or errors.is(other_refused, errors.NOT_FOUND))

                    local db = assert(sql.get("app:db"))
                    assert(db:execute([[INSERT INTO kickside_components
                        (component_id, impl_id, private_context, created_at, updated_at)
                        VALUES ($1, 'kickside.kb10:embeddable', '{}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)]], { id }))
                    assert(db:execute([[INSERT INTO kickside_component_access
                        (access_id, subject_type, subject_id, component_id, source_component_id, access_mask, created_at)
                        VALUES ($1, 'user', 'store-statistics-fixture', $2, $3, 1, CURRENT_TIMESTAMP)]], { uuid.v7(), id, id }))
                    local ok_detail, detail_or_err = pcall(function()
                        local detail = assert(get_store_snapshot(untrusted, {component_id = id}))
                        test.is_nil(detail.stats)
                        test.eq(detail.embedding_model, "test-model")
                    end)
                    assert(db:execute("DELETE FROM kickside_component_access WHERE component_id = $1", { id }))
                    assert(db:execute("DELETE FROM kickside_components WHERE component_id = $1", { id }))
                    assert(select(2, db:release()) == nil)
                    if not ok_detail then error(detail_or_err) end

                    assert(store.delete_node(id, doc))
                    local after = assert(get_store_snapshot(scoped, {component_id = id, stats = true}))
                    assert_statistics(after, {
                        document_count = 0, failed_count = 1, node_count = 3, edge_count = 0,
                        embedding_count = 0, concept_count = 1, chunk_count = 0, summary_count = 0,
                    })
                end)
            end)
        end)

        test.it("counts imported/manual roots and ignores nested nodes", function()
            with_store(function(id)
                local root = uuid.v7()
                local failed = uuid.v7()
                assert(store.insert_nodes(id, {
                    {id = root, node_type = "document"},
                    {id = failed, node_type = "document", metadata = {status = "failed"}},
                    {node_type = "document", parent_id = root, metadata = {status = "failed"}},
                    {node_type = "chunk", parent_id = root},
                    {node_type = "concept", metadata = {status = "failed"}},
                }, {}))
                assert_pages(id, 1, 1)

                assert(store.update_node(id, root, {metadata = {title = "Renamed"}}))
                assert_pages(id, 1, 1)
                assert(store.update_node(id, root, {metadata = {status = "failed"}}))
                assert_pages(id, 0, 2)
                assert(store.delete_node(id, failed))
                assert_pages(id, 0, 1)
                assert(store.delete_node(id, root))
                assert_pages(id, 0, 0)
            end)
        end)

        test.it("enforces cross-KB ACL on query_func and cross-user upload ACL on embed_func under member scope", function()
            with_store(function(victim_kb)
                local attacker_kb = uuid.v7()
                assert(store.create_store(attacker_kb, "test-model", {}, {}))
                local upload_id = uuid.v4()
                local ok, err = pcall(function()
                    local db = assert(sql.get("app:db"))
                    assert(db:execute([[INSERT INTO kickside_components
                        (component_id, impl_id, private_context, created_at, updated_at)
                        VALUES ($1, 'kickside.kb10:embeddable', '{}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)]], { victim_kb }))
                    assert(db:execute([[INSERT INTO kickside_component_access
                        (access_id, subject_type, subject_id, component_id, source_component_id, access_mask, created_at)
                        VALUES ($1, 'user', 'victim-member', $2, $3, 15, CURRENT_TIMESTAMP)]], { uuid.v7(), victim_kb, victim_kb }))
                    assert(db:execute([[INSERT INTO kickside_components
                        (component_id, impl_id, private_context, created_at, updated_at)
                        VALUES ($1, 'kickside.kb10:embeddable', '{}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)]], { attacker_kb }))
                    assert(db:execute([[INSERT INTO kickside_component_access
                        (access_id, subject_type, subject_id, component_id, source_component_id, access_mask, created_at)
                        VALUES ($1, 'user', 'attacker-member', $2, $3, 15, CURRENT_TIMESTAMP)]], { uuid.v7(), attacker_kb, attacker_kb }))
                    assert(select(2, db:release()) == nil)

                    local _, uerr = upload_record_repo.create(
                        upload_id, "victim-member", 12, "text/plain",
                        "app:uploads", upload_id .. ".txt", "generic", {}
                    )
                    test.is_nil(uerr)
                    local artifact, aerr = artifact_content_repo.create_artifact({
                        upload_id = upload_id, kind = "markdown", role = "primary", mime_type = "text/plain",
                        content = "victim secret artifact body", storage_id = "app:uploads",
                    })
                    test.is_nil(aerr)
                    local victim_run, rerr = maintenance_runs.create(victim_kb, "resummarize", {
                        actor_id = "victim-member", actor_context = "{}",
                    })
                    test.is_nil(rerr)
                    test.not_nil(victim_run)

                    local strict_member_scope = assert(security.new_scope({
                        assert(security.policy("kickside.kb10.security:module_access")),
                        assert(security.policy("kickside.kb10.security:module_runtime")),
                        assert(security.policy("kickside.uploads.security:module_access")),
                        assert(security.policy("kickside.uploads.security:module_runtime")),
                        assert(security.policy("kickside.uploads.security:uploads_resource_access")),
                    }))
                    local member_scope = assert(security.new_scope({
                        assert(security.policy("kickside.kb10.security:module_access")),
                        assert(security.policy("kickside.kb10.security:module_runtime")),
                        assert(security.policy("kickside.uploads.security:module_access")),
                        assert(security.policy("kickside.uploads.security:module_runtime")),
                        assert(security.policy("kickside.uploads.security:uploads_resource_access")),
                        assert(security.policy("app:user")),
                    }))
                    local attacker = assert(security.new_actor("attacker-member", {}))

                    -- 1. Cross-KB direct query_func call under real member scope must be denied.
                    local qres, qerr = funcs.new():with_actor(attacker):with_scope(member_scope)
                        :with_context({ component_id = victim_kb })
                        :call("kickside.kb10.binding:query_func", { query = "confidential" })
                    test.is_nil(qres)
                    test.is_true(errors.is(qerr, errors.PERMISSION_DENIED), tostring(qerr))

                    -- 2. Direct embed_func under real member scope referencing another user's upload must be denied.
                    local eres, eerr = funcs.new():with_actor(attacker):with_scope(member_scope)
                        :with_context({ component_id = attacker_kb })
                        :call("kickside.kb10.binding:embed_func", {
                            content = "stolen upload link",
                            metadata = { upload_id = upload_id },
                        })
                    test.is_nil(eerr)
                    test.eq(eres.success, false)
                    test.eq(eres.error, "upload read access denied")

                    -- 3. Strict member scope (real module policies, no test wildcard) MUST NOT be able to
                    -- call kickside.kb10.injection:content_extractor to read another user's upload artifact.
                    local xres, xerr = funcs.new():with_actor(attacker):with_scope(strict_member_scope)
                        :call("kickside.kb10.injection:content_extractor", {
                            event = {
                                id = "evt-1", seq = 1,
                                type = "kickside.knowledge.events:content.upserted",
                                external = { external_source = "knowledge.kb", external_id = "upload:" .. upload_id, external_version = "v1" },
                                body = {
                                    kb_id = attacker_kb, content_type = "text/plain", content_omitted = true,
                                    source_ref = { kind = "upload", upload_id = upload_id, artifact_id = (artifact :: any).artifact_id },
                                },
                            },
                        })
                    test.is_nil(xres)
                    test.not_nil(xerr)
                    test.is_true(errors.is(xerr, errors.PERMISSION_DENIED), tostring(xerr))

                    -- 4. Cross-tenant call to kickside.kb10.engine:maintenance_worker_authorized must be denied
                    -- WITHOUT claiming or failing the victim's scheduled maintenance run.
                    local mres, merr = funcs.new():with_actor(attacker):with_scope(member_scope)
                        :call("kickside.kb10.engine:maintenance_worker_authorized", {
                            payload = { kb_id = victim_kb, run_id = (victim_run :: any).id, run_type = "resummarize" },
                        })
                    test.is_nil(merr)
                    test.eq((mres :: any).ok, false)
                    test.eq((mres :: any).access_denied, true)
                    local stored_run, stored_err = maintenance_runs.get((victim_run :: any).id)
                    test.is_nil(stored_err)
                    test.eq((stored_run :: any).status, "scheduled")
                    test.is_nil((stored_run :: any).last_error)
                    test.is_nil((stored_run :: any).finished_at)

                    -- 5. Attacker passing their own kb_id + victim's run_id must be rejected
                    -- WITHOUT leaking victim_kb in the error message or mutating victim_run.
                    local spoof_res, spoof_err = funcs.new():with_actor(attacker):with_scope(member_scope)
                        :call("kickside.kb10.engine:maintenance_worker_authorized", {
                            payload = { kb_id = attacker_kb, run_id = (victim_run :: any).id, run_type = "resummarize" },
                        })
                    test.is_nil(spoof_err)
                    test.eq((spoof_res :: any).ok, false)
                    test.is_nil(tostring((spoof_res :: any).job_error or ""):find(victim_kb, 1, true),
                        "maintenance error must not leak victim component_id: " .. tostring((spoof_res :: any).job_error))
                    local stored_after, stored_after_err = maintenance_runs.get((victim_run :: any).id)
                    test.is_nil(stored_after_err)
                    test.eq((stored_after :: any).status, "scheduled")
                end)
                local cdb = assert(sql.get("app:db"))
                cdb:execute("DELETE FROM kb10_maintenance_runs WHERE component_id = $1", { victim_kb })
                cdb:execute("DELETE FROM kickside_upload_artifacts WHERE upload_id = $1", { upload_id })
                cdb:execute("DELETE FROM kickside_uploads WHERE uuid = $1", { upload_id })
                for _, cid in ipairs({ victim_kb, attacker_kb }) do
                    cdb:execute("DELETE FROM kickside_component_access WHERE component_id = $1", { cid })
                    cdb:execute("DELETE FROM kickside_components WHERE component_id = $1", { cid })
                end
                cdb:release()
                store.delete_store(attacker_kb)
                if not ok then error(err) end
            end)
        end)
    end)
end)}
