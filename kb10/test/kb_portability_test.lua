-- End-to-end round-trip for kb10's kickside.contract:portable adapters. Builds a
-- source KB whose node/embedding/edge counts cross the export pager's PAGE window
-- multiple times, exports it through export_func, imports the bundle into a fresh
-- component through import_into_func, and asserts exact count + content + graph
-- fidelity. This is the regression guard for the streaming export pagination and
-- the batched import path: a dropped or duplicated page, or a mis-remapped id,
-- fails here.

local test = require("test")
local sql = require("sql")
local json = require("json")
local uuid = require("uuid")
local fs = require("fs")
local funcs = require("funcs")
local hash = require("hash")
local security = require("security")
local kb10_store = require("kb10_store")
local documents = require("documents")
local library_org = require("library_org")
local document_collab = require("document_collab")
local wiki_structure = require("wiki_structure")

local APP_DB = "app:db"
local SCRATCH = "app:uploads"
local DIMS = 512

-- Cross the kb_export PAGE (1000) boundary twice with a partial final page so the
-- pager's "n < PAGE then break" tail and its multi-page seek both run.
local N_NODES = 2100
local N_EDGES = 1300

local function table_count(table_name: string, store_id: string): number
    local db = sql.get(APP_DB)
    if not db then error("db unavailable") end
    local rows = db:query("SELECT COUNT(*) AS count FROM " .. table_name .. " WHERE store_id = $1", { store_id })
    db:release()
    return tonumber(rows and rows[1] and rows[1].count) or 0
end

local function runtime_identity(): (any, any)
    return security.new_actor("kb_portability_user", {}), security.named_scope("wippy.security:process")
end

local function ensure_component_access(component_id: string, actor_id: string, mask: integer?)
    local db = assert(sql.get(APP_DB))
    local existing = db:query("SELECT component_id FROM kickside_components WHERE component_id = $1", { component_id })
    if not existing or #existing == 0 then
        assert(db:execute([[INSERT INTO kickside_components
            (component_id, impl_id, private_context, created_at, updated_at)
            VALUES ($1, 'kickside.kb10:embeddable', '{}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)]], { component_id }))
    end
    local grants = db:query("SELECT access_id FROM kickside_component_access WHERE component_id = $1 AND subject_type = 'user' AND subject_id = $2",
        { component_id, actor_id })
    if not grants or #grants == 0 then
        assert(db:execute([[INSERT INTO kickside_component_access
            (access_id, subject_type, subject_id, component_id, source_component_id, access_mask, created_at)
            VALUES ($1, 'user', $2, $3, $4, $5, CURRENT_TIMESTAMP)]], { uuid.v7(), actor_id, component_id, component_id, mask or 15 }))
    end
    db:release()
end

local function transfer(name: string, store: string, path: string)
    local actor, scope = runtime_identity()
    ensure_component_access(store, "kb_portability_user", 15)
    local result, err = funcs.new():with_actor(actor):with_scope(scope):with_context({component_id = store})
        :call("kickside.kb10.portability:" .. name, {storage_id = SCRATCH, path = path})
    test.is_nil(err, tostring(err))
    return result
end

local ARCHIVE_FILES = {
    "store.jsonl",
    "nodes.jsonl",
    "edges.jsonl",
    "embeddings.jsonl",
    "folders.jsonl",
    "document_org.jsonl",
    "document_versions.jsonl",
    "document_suggestions.jsonl",
    "document_comments.jsonl",
    "wiki_pages.jsonl",
    "wiki_links.jsonl",
}

local function remove_archive(path: string)
    local storage = assert(fs.get(SCRATCH))
    for _, file in ipairs(ARCHIVE_FILES) do
        pcall(function() storage:remove(path .. "/data/" .. file) end)
    end
end

-- A distinct but cheap 512-dim vector per node (verbatim carry, no embedding cost).
local function vec_for(i: number): { number }
    local v: { number } = {}
    for j = 1, DIMS do v[j] = 0.0 end
    v[1] = (i % 1000) / 1000.0
    v[((i % (DIMS - 1)) + 2)] = 1.0
    return v
end

-- Build the source KB directly through the persist facade (the same surface the
-- import replays into). Returns the ordered list of node ids.
local function build_source(src: string): { string }
    local _, cerr = kb10_store.create_store(src, "class:embed", { note = "portability" }, {
        kb_type = "document", is_graph = false,
    })
    if cerr then error("create_store: " .. tostring(cerr)) end

    local ids: { string } = {}
    local nodes: { any } = {}
    local embeddings: { any } = {}
    for i = 1, N_NODES do
        -- The last row exercises the inclusive upper bound of the PostgreSQL store range.
        local id = i == N_NODES and "ffffffff-ffff-ffff-ffff-ffffffffffff" or uuid.v7()
        -- Shallow tree: parents are always earlier (lower index) so the export's
        -- created_at,id order is parent-first.
        local parent = nil
        if i >= 5 then parent = ids[math.floor(i / 4)] end
        nodes[#nodes + 1] = {
            id = id, node_type = "concept",
            content = "node-" .. tostring(i), content_type = "text/plain",
            metadata = { n = i, half = (i % 2 == 0) }, parent_id = parent,
        }
        ids[i] = id
        embeddings[#embeddings + 1] = {
            node_id = id, node_type = "concept", parent_id = parent, embedding = vec_for(i),
        }
    end
    local _, nerr = kb10_store.insert_nodes(src, nodes)
    if nerr then error("insert_nodes: " .. tostring(nerr)) end
    local _, eerr = kb10_store.insert_embeddings(src, embeddings)
    if eerr then error("insert_embeddings: " .. tostring(eerr)) end

    -- concept->concept edges (neither endpoint is a source node, so they pass the
    -- writer's edge guard).
    local edges: { any } = {}
    for i = 1, N_EDGES do
        edges[#edges + 1] = {
            from_node_id = ids[i], to_node_id = ids[i + 1],
            edge_type = "related_to", weight = 1.0, metadata = { e = i },
        }
    end
    local _, gerr = kb10_store.insert_edges(src, edges)
    if gerr then error("insert_edges: " .. tostring(gerr)) end

    return ids
end

local function define_tests()
    test.describe("kb10 export directory errors", function()
        for _, stage in ipairs({ { name = "data directory", fail_at = 1, queries = 0 },
            { name = "paged file parent", fail_at = 5, queries = 1 } }) do
            test.it("returns the " .. stage.name .. " failure before writing files", function()
                local actor, scope = runtime_identity()
                local executor = funcs.new():with_actor(actor):with_scope(scope)
                    :with_context({ component_id = uuid.v7() })
                local probe, err = executor:call("app:export_fault_probe", { fail_at = stage.fail_at })
                test.is_nil(err)
                test.is_false(probe.response.success)
                test.contains(probe.response.error, "directory backend unavailable")
                test.eq(probe.counters.queries, stage.queries)
                test.eq(probe.counters.opens, 0)
                test.eq(probe.counters.releases, 1)
            end)
        end
    end)

    test.describe("kb10 portability round-trip", function()
        test.it("keeps valid forward references within a bulk node insert", function()
            local store, parent = uuid.v7(), uuid.v7()
            assert((kb10_store.create_store(store, "class:embed", {})))
            local nodes = {}
            for _ = 1, 86 do
                nodes[#nodes + 1] = {id = uuid.v7(), parent_id = parent, node_type = "chunk"}
            end
            nodes[#nodes + 1] = {id = parent, node_type = "document"}
            assert((kb10_store.insert_nodes(store, nodes)))
            local doc = assert((kb10_store.get_node(store, parent)))
            test.eq(doc.metadata.contextual_prefix_total_chunks, 86)
            assert((kb10_store.delete_store(store)))
        end)

        test.it("restores nested forward links at a physical INSERT boundary", function()
            local db = assert(sql.get(APP_DB))
            local group = db:type() == sql.type.SQLITE and 90 or 99
            db:release()
            local src, dst = uuid.v7(), uuid.v7()
            local path = "portability/nested-" .. src
            local function node_id(i: integer): string
                return string.format("00000000-0000-4000-8000-%012x", i)
            end
            assert((kb10_store.create_store(src, "class:embed", {})))
            local nodes = {
                {id = node_id(2), node_type = "concept"},
                {id = node_id(1), node_type = "concept", parent_id = node_id(2)},
            }
            for i = 3, group do nodes[#nodes + 1] = {id = node_id(i), node_type = "concept"} end
            assert((kb10_store.insert_nodes(src, nodes)))
            assert((kb10_store.insert_nodes(src, {
                {id = node_id(group + 2), node_type = "concept", parent_id = node_id(3)},
                {id = node_id(group + 1), node_type = "concept", parent_id = node_id(group + 2)},
            })))
            local exported = transfer("export_func", src, path)
            test.is_true(exported.success, tostring(exported.error))
            local imported = transfer("import_into_func", dst, path)
            test.is_true(imported.success, tostring(imported.error))
            local ids = imported.id_map.rows.kb10_nodes
            local leaf = assert((kb10_store.get_node(dst, ids[node_id(group + 1)])))
            test.eq(leaf.parent_id, ids[node_id(group + 2)])
            assert((kb10_store.delete_store(src)))
            assert((kb10_store.delete_store(dst)))
            remove_archive(path)
        end)

        test.it("combines parent references according to the engine's stored identifier", function()
            local store = uuid.v7()
            local lower = "abcd" .. uuid.v7():sub(5)
            local upper = lower:upper()
            local db = assert(sql.get(APP_DB))
            local postgres = db:type() == sql.type.POSTGRES
            db:release()
            assert((kb10_store.create_store(store, "class:embed", {})))
            local nodes = {{id = upper, node_type = "document"}}
            if not postgres then nodes[#nodes + 1] = {id = lower, node_type = "document"} end
            local children = {
                {node_type = "chunk", parent_id = lower, metadata = {contextual_prefix = "context"}},
                {node_type = "chunk", parent_id = upper},
            }
            for _, node in ipairs(children) do nodes[#nodes + 1] = node end
            assert((kb10_store.insert_nodes(store, nodes)))
            if postgres then
                -- Alternate UUID syntax in a later batch resolves to that same row.
                children[1].parent_id = "{" .. lower:gsub("-", "") .. "}"
            end
            assert((kb10_store.insert_nodes(store, children)))
            local first = assert((kb10_store.get_node(store, lower)))
            local second = assert((kb10_store.get_node(store, upper)))
            test.eq(first.metadata.contextual_prefix_chunks, 2)
            test.eq(first.metadata.contextual_prefix_total_chunks, postgres and 4 or 2)
            test.eq(second.metadata.contextual_prefix_chunks, postgres and 2 or 0)
            test.eq(second.metadata.contextual_prefix_total_chunks, postgres and 4 or 2)
            assert((kb10_store.delete_store(store)))
        end)

        test.it("preserves FK admission and coverage for 501 children before their document", function()
            local src, dst = uuid.v7(), uuid.v7()
            local parent = "ffffffff-ffff-ffff-ffff-fffffffffffe"
            local path = "portability/late-parent-" .. src
            assert((kb10_store.create_store(src, "class:embed", {})))
            local nodes = {{id = parent, node_type = "document", content = "parent",
                metadata = {external_source = "fixture", external_id = "archive-order"}}}
            for _ = 1, 501 do
                nodes[#nodes + 1] = {id = uuid.v7(), node_type = "chunk", parent_id = parent,
                    metadata = {contextual_prefix = "context"}}
            end
            assert((kb10_store.insert_nodes(src, nodes)))
            local exported = transfer("export_func", src, path)
            test.is_true(exported.success, tostring(exported.error))
            local imported = transfer("import_into_func", dst, path)
            local db = assert(sql.get(APP_DB))
            local enforced = true
            if db:type() == sql.type.SQLITE then
                local flags = assert(db:query("PRAGMA foreign_keys"))
                enforced = flags[1].foreign_keys == 1
            end
            db:release()
            if enforced then
                test.is_false(imported.success)
                test.contains(tostring(imported.error):lower(), "foreign key")
            else
                test.is_true(imported.success, tostring(imported.error))
                local doc = assert((kb10_store.get_node(dst, imported.id_map.rows.kb10_nodes[parent])))
                test.eq(doc.metadata.contextual_prefix_chunks, 501)
                test.eq(doc.metadata.contextual_prefix_total_chunks, 501)
            end
            assert((kb10_store.delete_store(src)))
            assert((kb10_store.delete_store(dst)))
            remove_archive(path)
        end)

        test.it("keeps all imported addresses and binds the exact legacy spelling first", function()
            local dst = uuid.v7()
            local path = "portability/duplicates-" .. dst
            local storage = assert(fs.get(SCRATCH))
            test.is_true(storage:mkdir("portability") == true or storage:isdir("portability"))
            assert(storage:mkdir(path))
            assert(storage:mkdir(path .. "/data"))
            local base = path .. "/data/"
            local first = "00000000-0000-7000-8000-000000000001"
            local other = "00000000-0000-7000-8000-000000000002"
            local child = "00000000-0000-7000-8000-000000000003"
            local foreign = "00000000-0000-7000-8000-000000000004"
            local metadata = { external_source = "feed:é", external_id = string.rep("a:bñ", 2048) }
            local foreign_metadata = {
                external_source = metadata.external_source,
                external_id = metadata.external_id,
                status = "failed",
                source_ref = {thread_id = "source:thread"},
            }
            local padded_metadata = {external_source = " " .. metadata.external_source,
                external_id = metadata.external_id .. " \t"}
            local document = { id = first, node_type = "document", content = "first", metadata = padded_metadata }
            local rows = {
                json.encode({ id = other, node_type = "document", content = "second", metadata = metadata }),
                json.encode(document),
                json.encode({ id = child, node_type = "chunk", parent_id = first, content = "public child", metadata = metadata }),
                (json.encode({ id = foreign, node_type = "document", content = "another source", metadata = foreign_metadata })),
            }
            -- The children of one document can span several restore batches.
            for i = 1, 501 do
                rows[#rows + 1] = json.encode({id = uuid.v7(), node_type = "chunk", parent_id = first,
                    metadata = {role = i == 501 and "image" or "chunk", contextual_prefix = "source context"}})
            end
            local _, store_err = storage:writefile(base .. "store.jsonl", '{"embedding_model":"class:embed"}\n')
            test.is_nil(store_err)
            local _, nodes_err = storage:writefile(base .. "nodes.jsonl", table.concat(rows, "\n") .. "\n")
            test.is_nil(nodes_err)

            local actor, scope = runtime_identity()
            ensure_component_access(dst, "kb_portability_user", 15)
            local result, err = funcs.new():with_actor(actor):with_scope(scope)
                :with_context({ component_id = dst })
                :call("kickside.kb10.portability:import_into_func", { storage_id = SCRATCH, path = path })
            test.is_nil(err)
            test.is_true(result.success, tostring(result.error))
            local ids = result.id_map.rows.kb10_nodes
            test.eq(assert(kb10_store.browse_page(dst, {scope = "documents"})).total, 2)
            local failed_page = assert(kb10_store.browse_page(dst, {scope = "failures"}))
            test.eq(failed_page.total, 1)
            test.eq(failed_page.nodes[1].id, ids[foreign])
            local restored = assert((kb10_store.get_node(dst, ids[first])))
            test.eq(restored.metadata.contextual_prefix_chunks, 500)
            test.eq(restored.metadata.contextual_prefix_total_chunks, 501)
            document.id = nil
            document.content = "new generation"
            local replaced = assert(kb10_store.replace_document(dst, { document = document }))
            test.eq(replaced.document_node_id, ids[other])
            test.eq(assert(kb10_store.get_node(dst, ids[first])).content, "first")
            test.eq(tostring(assert(kb10_store.get_node(dst, ids[child])).parent_id), ids[first])
            foreign_metadata.status = "completed"
            local other_replaced = assert(kb10_store.replace_document(dst, {document = {
                node_type = "document", content = "another generation", metadata = foreign_metadata,
            }, source_thread_id = "source:thread"}))
            test.eq(other_replaced.document_node_id, ids[foreign])
            test.eq(assert(kb10_store.browse_page(dst, {scope = "documents"})).total, 3)
            test.eq(assert(kb10_store.browse_page(dst, {scope = "failures"})).total, 0)
            local exact = assert(kb10_store.find_by_external_id(dst, metadata.external_source, metadata.external_id))
            test.eq(#exact, 2)
            local exact_ids = {[exact[1].id] = true, [exact[2].id] = true}
            test.is_true(exact_ids[ids[child]] and exact_ids[ids[foreign]])
            local padded = assert(kb10_store.find_by_external_id(dst, padded_metadata.external_source,
                padded_metadata.external_id))
            test.eq(#padded, 2)
            local padded_ids = {[padded[1].id] = true, [padded[2].id] = true}
            test.is_true(padded_ids[ids[first]] and padded_ids[ids[other]])

            assert(kb10_store.delete_store(dst))
            storage:remove(base .. "store.jsonl")
            storage:remove(base .. "nodes.jsonl")
        end)

        test.it("copies bound and unbound roots without making origin provenance a destination binding", function()
            local src, dst_a, dst_b = uuid.v7(), uuid.v7(), uuid.v7()
            assert(kb10_store.create_store(src, "class:embed", {}))
            local metadata = {
                external_source = "fixture", external_id = "shared-document", source_ref = {thread_id = src},
            }
            local function replace(store, source_thread_id, content)
                return assert(kb10_store.replace_document(store, {
                    source_thread_id = source_thread_id, document = {node_type = "document", content = content, metadata = metadata},
                })).document_node_id
            end
            local local_root = replace(src, src, "local")
            local incoming = replace(src, dst_a, "incoming")
            local unbound, concept = uuid.v7(), uuid.v7()
            assert(kb10_store.insert_nodes(src, {
                {id = unbound, node_type = "document", content = "unbound", metadata = metadata},
                {id = concept, node_type = "concept", content = "topic"},
            }, {}))
            for _, id in ipairs({local_root, incoming, unbound}) do
                assert(kb10_store.insert_edge(src, {from_node_id = id, to_node_id = concept, edge_type = "categorized_as"}))
            end

            local path = "portability/" .. src
            local actor, scope = runtime_identity()
            local function portable(method, component_id)
                ensure_component_access(component_id, "kb_portability_user", 15)
                local result, err = funcs.new():with_actor(actor):with_scope(scope)
                    :with_context({ component_id = component_id })
                    :call("kickside.kb10.portability:" .. method, { storage_id = SCRATCH, path = path })
                test.is_nil(err)
                return result
            end
            local exported = portable("export_func", src)
            test.is_true(exported.success, tostring(exported.error))
            local storage = assert(fs.get(SCRATCH))
            test.contains(assert(storage:readfile(path .. "/data/nodes.jsonl")), '"source_scope":null')

            local db = assert(sql.get(APP_DB))
            local prior_map = {}
            for _, dst in ipairs({dst_a, dst_b}) do
                local imported = portable("import_into_func", dst)
                test.is_true(imported.success, tostring(imported.error))
                local ids = imported.id_map.rows.kb10_nodes
                for _, old in ipairs({local_root, incoming, unbound, concept}) do
                    test.not_nil(ids[old])
                    test.is_true(ids[old] ~= old and ids[old] ~= prior_map[old])
                end
                for _, old in ipairs({local_root, incoming, unbound}) do
                    local row = assert(kb10_store.get_node(dst, ids[old]))
                    test.eq(row.metadata.source_ref.thread_id, src)
                    local edges = assert(kb10_store.get_edges(dst, ids[old], {direction = "out"}))
                    test.eq(tostring(edges[1].to_node_id), ids[concept])
                end
                local rows = assert(db:query("SELECT source_scope FROM kb10_nodes WHERE id = $1", {ids[incoming]}))
                test.eq(rows[1].source_scope, dst_a)
                test.eq(replace(dst, dst, "destination replacement"), ids[local_root])

                local projected = replace(dst, src, "upstream projection")
                test.is_true(projected ~= ids[local_root])
                test.eq(replace(dst, src, "upstream replay"), projected)
                local removed = assert(kb10_store.delete_document(dst, {node_id = ids[unbound]}))
                test.eq(removed.document_node_id, ids[unbound])
                test.not_nil((kb10_store.get_node(dst, ids[local_root])))
                test.not_nil((kb10_store.get_node(dst, ids[incoming])))
                test.not_nil((kb10_store.get_node(dst, projected)))
                prior_map = ids
                assert(kb10_store.delete_store(dst))
            end
            db:release()
            test.eq(assert(kb10_store.get_node(src, local_root)).content, "local")
            assert(kb10_store.delete_store(src))
            remove_archive(path)
        end)

        test.it("returns the missing store part error before creating a knowledge store", function()
            local dst = uuid.v7()
            local actor, scope = runtime_identity()
            ensure_component_access(dst, "kb_portability_user", 15)
            local result, call_err = funcs.new():with_actor(actor):with_scope(scope)
                :with_context({ component_id = dst })
                :call("kickside.kb10.portability:import_into_func", {
                    storage_id = SCRATCH, path = "missing-portability/" .. uuid.v7(),
                })
            test.is_nil(call_err, tostring(call_err))
            test.not_nil(result)
            test.is_false(result.success)
            test.not_nil(result.error)
            local row, read_err = kb10_store.get_store(dst)
            test.is_true(errors.is(read_err, errors.NOT_FOUND), tostring(read_err))
            test.is_nil(row)
        end)

        test.it("exports and re-imports a multi-page KB with exact fidelity", function()
            local src = uuid.v7()
            local dst = uuid.v7()
            local path = "portability/" .. src
            local actor, scope = runtime_identity()

            local src_ids = build_source(src)
            ensure_component_access(src, "kb_portability_user", 15)
            ensure_component_access(dst, "kb_portability_user", 15)

            -- export ----------------------------------------------------------
            local exp = funcs.new():with_actor(actor):with_scope(scope)
                :with_context({ component_id = src })
                :call("kickside.kb10.portability:export_func", {
                    storage_id = SCRATCH, path = path, include_embeddings = true,
                })
            test.not_nil(exp)
            test.is_true(exp.success, "export failed: " .. tostring(exp and exp.error))
            local counts = exp.manifest.counts
            test.eq(counts.nodes, N_NODES)
            test.eq(counts.embeddings, N_NODES)
            test.eq(counts.edges, N_EDGES)

            -- import ----------------------------------------------------------
            local imp = funcs.new():with_actor(actor):with_scope(scope)
                :with_context({ component_id = dst })
                :call("kickside.kb10.portability:import_into_func", {
                    storage_id = SCRATCH, path = path,
                    id_map = { components = {}, rows = {} },
                })
            test.not_nil(imp)
            test.is_true(imp.success, "import failed: " .. tostring(imp and imp.error))

            -- counts must survive the round-trip exactly ----------------------
            test.eq(table_count("kb10_nodes", dst), N_NODES)
            test.eq(table_count("kb10_embeddings", dst), N_NODES)
            test.eq(table_count("kb10_edges", dst), N_EDGES)

            -- content + id remap fidelity on a node past the first page --------
            local node_map = imp.id_map.rows.kb10_nodes
            test.not_nil(node_map)
            local probe_idx = 1500
            local probe_new = node_map[src_ids[probe_idx]]
            test.not_nil(probe_new, "probe node was not remapped")
            local node = kb10_store.get_node(dst, probe_new)
            test.not_nil(node)
            test.eq(node.content, "node-" .. tostring(probe_idx))
            -- parent remapped to the mapped parent, not the source id.
            local src_parent = src_ids[math.floor(probe_idx / 4)]
            test.eq(tostring(node.parent_id), tostring(node_map[src_parent]))

            -- graph fidelity: the edge out of a node past the first page lands on
            -- the mapped neighbour (edge i links ids[i] -> ids[i+1]). The edge probe
            -- must be <= N_EDGES, since only the first N_EDGES nodes have out-edges.
            local edge_idx = 1200
            local edge_from = node_map[src_ids[edge_idx]]
            local out_edges = kb10_store.get_edges(dst, edge_from, { direction = "out" })
            test.not_nil(out_edges)
            local expect_to = node_map[src_ids[edge_idx + 1]]
            local found = false
            for _, e in ipairs(out_edges) do
                if tostring(e.to_node_id) == tostring(expect_to) then found = true end
            end
            test.is_true(found, "remapped out-edge missing for probe node")

            -- teardown --------------------------------------------------------
            kb10_store.delete_store(src)
            kb10_store.delete_store(dst)
            remove_archive(path)
        end)

        test.it("round-trips nested folders, document org, version history, suggestions, and comments into a new KB", function()
            local src, dst = uuid.v7(), uuid.v7()
            local path = "portability/library-ext-" .. src
            assert((kb10_store.create_store(src, "class:embed", { note = "library-ext" }, {
                kb_type = "document", is_graph = false,
            })))

            -- Build a 3-level folder hierarchy including a child whose UUID sorts
            -- BEFORE its parent's UUID to verify parent-first export ordering under FKs.
            local root_folder = assert(library_org.create_folder(src, "Engineering", nil, "user-ann"))
            local mid_folder = assert(library_org.create_folder(src, "Architecture", root_folder.id, "user-ann"))
            local leaf_folder = assert(library_org.create_folder(src, "RFCs", mid_folder.id, "user-ben"))

            -- Insert an inverted-UUID folder pair (child UUID < parent UUID) directly to
            -- guarantee topological ordering is exercised even when id order != tree order.
            local inv_parent_id = "00000000-0000-7000-8000-0000000000bb"
            local inv_child_id = "00000000-0000-7000-8000-0000000000aa"
            local db = assert(sql.get(APP_DB))
            assert(db:execute(
                "INSERT INTO kb10_folders (id, store_id, parent_id, name, created_by) VALUES ($1, $2, NULL, $3, $4)",
                { inv_parent_id, src, "InvertedParent", "user-ann" }))
            assert(db:execute(
                "INSERT INTO kb10_folders (id, store_id, parent_id, name, created_by) VALUES ($1, $2, $3, $4, $5)",
                { inv_child_id, src, inv_parent_id, "InvertedChild", "user-ann" }))
            db:release()

            -- Documents: one multi-version doc in leaf_folder, one template, one trashed doc.
            local d1 = assert(documents.create(src, {
                title = "RFC-001 Sync Protocol",
                content = "# RFC-001\n\nInitial draft.",
                actor_id = "user-ann",
            }))
            local d1_v2 = assert(documents.edit(src, d1.node_id, {
                title = "RFC-001 Sync Protocol v2",
                content = "# RFC-001\n\nRevised draft with consensus details.",
                expected_version = 1,
                actor_id = "user-ben",
                author_kind = "agent",
            }))
            test.eq(d1_v2.version, 2)
            local d1_v3 = assert(documents.restore(src, d1.node_id, 1, 2, "user-ann"))
            test.eq(d1_v3.version, 3)

            local d_tpl = assert(documents.create(src, {
                title = "RFC Template",
                content = "# RFC Template\n\n## Summary",
                actor_id = "user-ann",
            }))
            local d_trash = assert(documents.create(src, {
                title = "Deprecated Draft",
                content = "# Deprecated",
                actor_id = "user-ben",
            }))

            assert(library_org.update_document_org(src, d1.node_id, {
                folder_id = leaf_folder.id,
                last_editor_id = "user-ann",
                last_editor_name = "Ann Weber",
                last_editor_kind = "human",
            }))
            assert(library_org.update_document_org(src, d_tpl.node_id, {
                folder_id = inv_child_id,
                is_template = true,
            }))
            assert(library_org.update_document_org(src, d_trash.node_id, {
                trash = true,
                actor_id = "user-ben",
            }))

            -- Suggestions (pending + accepted + declined) and Comments (open + resolved).
            local s_pending = assert(document_collab.create_suggestion(src, d1.node_id, {
                author_id = "agent-reviewer",
                author_name = "Reviewer Bot",
                author_kind = "agent",
                summary = "Clarify retry backoff",
                base_version = 3,
                proposed_content = "# RFC-001\n\nInitial draft with exponential backoff.",
            }))
            local s_accepted = assert(document_collab.create_suggestion(src, d1.node_id, {
                author_id = "user-ben",
                author_name = "Ben Ortiz",
                author_kind = "human",
                summary = "Fix typo",
                base_version = 2,
                proposed_content = "# RFC-001\n\nTypo fixed.",
            }))
            assert(document_collab.resolve_suggestion(src, d1.node_id, s_accepted.id, "accept", "user-ann"))
            local s_declined = assert(document_collab.create_suggestion(src, d1.node_id, {
                author_id = "agent-editor",
                author_name = "Copy Bot",
                author_kind = "agent",
                summary = "Remove consensus section",
                base_version = 2,
                proposed_content = "# RFC-001\n\nShortened.",
            }))
            assert(document_collab.resolve_suggestion(src, d1.node_id, s_declined.id, "decline", "user-ann"))

            local c_open = assert(document_collab.create_comment(src, d1.node_id, {
                author_id = "user-ben",
                author_name = "Ben Ortiz",
                body = "Please add failure mode table.",
                anchor_quote = "Initial draft.",
            }))
            local c_resolved = assert(document_collab.create_comment(src, d1.node_id, {
                author_id = "user-ann",
                author_name = "Ann Weber",
                body = "Looks good after review.",
            }))
            assert(document_collab.resolve_comment(src, d1.node_id, c_resolved.id, true, "user-ann"))

            -- Export and verify manifest counts + parent-first folder ordering in JSONL.
            local exp = transfer("export_func", src, path)
            test.is_true(exp.success, tostring(exp.error))
            test.eq(exp.manifest.counts.folders, 5)
            test.eq(exp.manifest.counts.document_org, 3)
            test.eq(exp.manifest.counts.document_versions, 5)
            test.eq(exp.manifest.counts.document_suggestions, 3)
            test.eq(exp.manifest.counts.document_comments, 2)

            local storage = assert(fs.get(SCRATCH))
            local folders_raw = assert(storage:readfile(path .. "/data/folders.jsonl"))
            local p_pos = string.find(folders_raw, inv_parent_id, 1, true)
            local c_pos = string.find(folders_raw, inv_child_id, 1, true)
            test.not_nil(p_pos)
            test.not_nil(c_pos)
            test.is_true(p_pos < c_pos, "expected inverted parent folder before child in folders.jsonl")

            -- Import into dst while src still exists (no cross-KB PK/ID collisions).
            local imp = transfer("import_into_func", dst, path)
            test.is_true(imp.success, tostring(imp.error))
            test.eq(#(imp.warnings or {}), 0)

            local node_map = imp.id_map.rows.kb10_nodes
            local folder_map = imp.id_map.rows.kb10_folders
            test.not_nil(node_map)
            test.not_nil(folder_map)
            for _, old_fid in ipairs({ root_folder.id, mid_folder.id, leaf_folder.id, inv_parent_id, inv_child_id }) do
                test.not_nil(folder_map[old_fid])
                test.is_true(folder_map[old_fid] ~= old_fid, "folder id must be remapped to avoid cross-KB collision")
            end

            -- Verify folder tree hierarchy & counts in dst.
            local dst_folders = assert(library_org.list_folders(dst))
            test.eq(#dst_folders, 5)
            local by_id: { [string]: any } = {}
            for _, f in ipairs(dst_folders) do by_id[f.id] = f end
            test.eq(by_id[folder_map[root_folder.id]].name, "Engineering")
            test.is_nil(by_id[folder_map[root_folder.id]].parent_id)
            test.eq(by_id[folder_map[mid_folder.id]].parent_id, folder_map[root_folder.id])
            test.eq(by_id[folder_map[leaf_folder.id]].parent_id, folder_map[mid_folder.id])
            test.eq(by_id[folder_map[leaf_folder.id]].document_count, 1)
            test.eq(by_id[folder_map[inv_child_id]].parent_id, folder_map[inv_parent_id])

            -- Verify document org, scopes, folder filter, templates, Trash, last-editor.
            local dst_d1 = node_map[d1.node_id]
            local dst_tpl = node_map[d_tpl.node_id]
            local dst_trash = node_map[d_trash.node_id]
            local d1_org = assert(library_org.get_document_org(dst, dst_d1))
            test.eq(d1_org.folder_id, folder_map[leaf_folder.id])
            test.is_false(d1_org.is_template)
            test.eq(d1_org.last_editor_id, "user-ann")
            test.eq(d1_org.last_editor_name, "Ann Weber")
            test.eq(d1_org.last_editor_kind, "human")

            local tpl_org = assert(library_org.get_document_org(dst, dst_tpl))
            test.eq(tpl_org.folder_id, folder_map[inv_child_id])
            test.is_true(tpl_org.is_template)

            local trash_org = assert(library_org.get_document_org(dst, dst_trash))
            test.not_nil(trash_org.trashed_at)
            test.eq(trash_org.trashed_by, "user-ben")

            local sc = assert(library_org.scope_counts(dst))
            test.eq(sc.templates, 1)
            test.eq(sc.trash, 1)

            local folder_page = assert(kb10_store.browse_page(dst, {
                scope = "documents", folder_id = folder_map[leaf_folder.id], limit = 50, offset = 0,
            }))
            test.eq(#folder_page.nodes, 1)
            test.eq(folder_page.nodes[1].id, dst_d1)

            -- Verify version history fidelity + continuing edits on dst.
            local dst_doc = assert(documents.get(dst, dst_d1))
            test.eq(dst_doc.version, 3)
            local vlist = assert(documents.list_versions(dst, dst_d1, 20, 0))
            test.eq(vlist.total, 3)
            test.eq(vlist.versions[1].version, 3)
            test.eq(vlist.versions[1].author_kind, "restore")
            test.eq(vlist.versions[1].metadata.restored_from_version, 1)
            test.eq(vlist.versions[2].version, 2)
            test.eq(vlist.versions[2].author_kind, "agent")
            local v2_snap = assert(documents.get_version(dst, dst_d1, 2))
            test.eq(v2_snap.title, "RFC-001 Sync Protocol v2")
            test.eq(v2_snap.content, "# RFC-001\n\nRevised draft with consensus details.")

            local d1_v4 = assert(documents.edit(dst, dst_d1, {
                title = "RFC-001 Post-Import",
                content = "# RFC-001\n\nEdited after import.",
                expected_version = 3,
                actor_id = "user-claire",
            }))
            test.eq(d1_v4.version, 4)

            -- Verify suggestions & comments round-tripped with fresh IDs and intact status.
            local dst_sugs = assert(document_collab.list_suggestions(dst, dst_d1))
            test.eq(#dst_sugs, 3)
            local pending_counts = assert(document_collab.batch_pending_suggestion_counts(dst, { dst_d1 }))
            test.eq(pending_counts[dst_d1], 1)
            local seen_statuses: { [string]: boolean } = {}
            for _, sg in ipairs(dst_sugs) do
                test.is_true(sg.id ~= s_pending.id and sg.id ~= s_accepted.id and sg.id ~= s_declined.id)
                seen_statuses[sg.status] = true
                if sg.status == "accepted" then
                    test.eq(sg.summary, "Fix typo")
                    test.eq(sg.resolved_by, "user-ann")
                    test.not_nil(sg.resolved_at)
                elseif sg.status == "declined" then
                    test.eq(sg.summary, "Remove consensus section")
                    test.eq(sg.author_kind, "agent")
                    test.eq(sg.resolved_by, "user-ann")
                    test.not_nil(sg.resolved_at)
                else
                    test.eq(sg.status, "pending")
                    test.eq(sg.summary, "Clarify retry backoff")
                end
            end
            test.is_true(seen_statuses.pending)
            test.is_true(seen_statuses.accepted)
            test.is_true(seen_statuses.declined)

            local open_comments = assert(document_collab.list_comments(dst, dst_d1, false))
            test.eq(#open_comments, 1)
            test.is_true(open_comments[1].id ~= c_open.id)
            test.eq(open_comments[1].body, "Please add failure mode table.")
            test.eq(open_comments[1].anchor_quote, "Initial draft.")
            local all_comments = assert(document_collab.list_comments(dst, dst_d1, true))
            test.eq(#all_comments, 2)

            -- Verify src was untouched by dst edit & delete.
            assert((kb10_store.delete_store(dst)))
            test.eq(assert(documents.get(src, d1.node_id)).version, 3)
            test.eq(#assert(library_org.list_folders(src)), 5)

            assert((kb10_store.delete_store(src)))
            remove_archive(path)
        end)

        test.it("round-trips wiki pages, hierarchy, Home, headings, section links, and remapped inline [[node:...]] refs", function()
            local src, dst = uuid.v7(), uuid.v7()
            local path = "portability/wiki-ext-" .. src
            assert((kb10_store.create_store(src, "class:embed", { note = "wiki-ext" }, {
                kb_type = "wiki", is_graph = false,
            })))

            local home_doc = assert(documents.create(src, {
                title = "Company Handbook",
                content = "# Company Handbook\n\nWelcome to the handbook.",
                actor_id = "user-ann",
            }))
            local discounts_doc = assert(documents.create(src, {
                title = "Discount Policy",
                content = "# Discount Policy\n\n## Who Decides\n\nVP Sales approves >15%.",
                actor_id = "user-ann",
            }))
            local playbook_md = table.concat({
                "# Enterprise Playbook",
                "",
                "## Negotiation",
                "Follow [[node:" .. discounts_doc.node_id .. "#who-decides|Discount Policy -> Who Decides]] before quoting.",
            }, "\n")
            local playbook_doc = assert(documents.create(src, {
                title = "Enterprise Playbook",
                content = playbook_md,
                actor_id = "user-ben",
            }))
            local src_playbook_sha = assert(hash.sha256(playbook_md))
            local plain_icon = 'literal:"headings_json":{}'
            local plain_doc = assert(documents.create(src, {
                title = 'Quick Note "headings_json":{}',
                content = "Plain paragraph with zero markdown headings.",
                actor_id = "user-ann",
            }))

            assert(wiki_structure.upsert_page_meta(src, home_doc.node_id, {
                is_home = true, pinned = true, icon = "tabler:home", position = 0,
            }))
            assert(wiki_structure.upsert_page_meta(src, discounts_doc.node_id, {
                position = 1, pinned = true, icon = "tabler:percentage",
            }))
            assert(wiki_structure.upsert_page_meta(src, playbook_doc.node_id, {
                parent_page_id = discounts_doc.node_id, position = 2, icon = "tabler:book",
            }))
            assert(wiki_structure.upsert_page_meta(src, plain_doc.node_id, {
                position = 3, icon = plain_icon,
            }))
            assert(wiki_structure.sync_document(src, home_doc.node_id, home_doc.content))
            assert(wiki_structure.sync_document(src, discounts_doc.node_id, discounts_doc.content))
            local sync_src = assert(wiki_structure.sync_document(src, playbook_doc.node_id, playbook_md))
            test.eq(sync_src.link_count, 1)
            local sync_plain = assert(wiki_structure.sync_document(src, plain_doc.node_id, plain_doc.content))
            test.eq(sync_plain.heading_count, 0)

            local exp = transfer("export_func", src, path)
            test.is_true(exp.success, tostring(exp.error))
            test.eq(exp.manifest.counts.wiki_pages, 4)
            test.eq(exp.manifest.counts.wiki_links, 1)

            -- Verify heading-less wiki pages serialize headings_json as [] (JSON array), never {}.
            local storage = assert(fs.get(SCRATCH))
            local wp_raw = assert(storage:readfile(path .. "/data/wiki_pages.jsonl"))
            local plain_line: string? = nil
            for line in (wp_raw .. "\n"):gmatch("([^\n]*)\n") do
                if string.find(line, plain_doc.node_id, 1, true) then
                    plain_line = line
                    break
                end
            end
            test.not_nil(plain_line, "expected plain_doc row in wiki_pages.jsonl")
            test.contains(plain_line :: string, '"headings_json":[]')
            test.is_nil(string.find(plain_line :: string, '"headings_json":{}', 1, true),
                "empty headings_json must serialize as JSON array [], not {}")
            local decoded_plain = assert(json.decode(plain_line :: string))
            test.eq(decoded_plain.icon, plain_icon)

            local imp = transfer("import_into_func", dst, path)
            test.is_true(imp.success, tostring(imp.error))
            test.eq(#(imp.warnings or {}), 0)

            local ids = imp.id_map.rows.kb10_nodes
            local dst_home = ids[home_doc.node_id]
            local dst_discounts = ids[discounts_doc.node_id]
            local dst_playbook = ids[playbook_doc.node_id]
            local dst_plain = ids[plain_doc.node_id]

            local tree = assert(wiki_structure.get_wiki_tree(dst, nil, nil, { include_links = true }))
            test.eq(#tree.pages, 4)
            test.not_nil(tree.home)
            test.eq(tree.home.id, dst_home)
            test.is_true(tree.home.is_home)
            test.is_true(tree.home.pinned)
            test.eq(tree.home.icon, "tabler:home")

            local page_by_id: { [string]: any } = {}
            for _, p in ipairs(tree.pages) do page_by_id[p.id] = p end
            test.eq(page_by_id[dst_discounts].position, 1)
            test.is_true(page_by_id[dst_discounts].pinned)
            test.eq(page_by_id[dst_discounts].icon, "tabler:percentage")
            test.eq(#page_by_id[dst_discounts].headings, 2)
            test.eq(page_by_id[dst_discounts].headings[2].slug, "who-decides")

            test.eq(page_by_id[dst_playbook].parent_page_id, dst_discounts)
            test.eq(page_by_id[dst_playbook].position, 2)
            test.eq(page_by_id[dst_playbook].icon, "tabler:book")

            test.eq(page_by_id[dst_plain].position, 3)
            test.eq(page_by_id[dst_plain].icon, plain_icon)
            test.eq(#page_by_id[dst_plain].headings, 0)
            local hdb = sql.get(APP_DB)
            if not hdb then error("db unavailable") end
            local plain_hrows, plain_herr = hdb:query(
                "SELECT CAST(headings_json AS TEXT) AS hj FROM kb10_wiki_pages WHERE store_id = $1 AND node_id = $2",
                { dst, dst_plain })
            hdb:release()
            test.is_nil(plain_herr, tostring(plain_herr))
            test.eq(#(plain_hrows or {}), 1)
            test.eq(plain_hrows and plain_hrows[1] and plain_hrows[1].hj, "[]")

            test.eq(tree.total_links, 1)
            test.eq(#tree.links, 1)
            test.eq(tree.links[1].from_node_id, dst_playbook)
            test.eq(tree.links[1].to_node_id, dst_discounts)
            test.eq(tree.links[1].from_section_slug, "negotiation")
            test.eq(tree.links[1].to_section_slug, "who-decides")
            test.eq(tree.links[1].link_text, "Discount Policy -> Who Decides")

            local conn = assert(wiki_structure.get_page_connections(dst, dst_discounts))
            test.eq(#conn.incoming, 1)
            test.eq(conn.incoming[1].page_id, dst_playbook)
            test.eq(conn.incoming[1].to_section_slug, "who-decides")

            -- Inline [[node:...]] ref was rewritten to dst_discounts; verify node metadata.content_hash
            -- and document_versions v1 content + content_sha256 all match the rewritten content.
            local dst_playbook_doc = assert(documents.get(dst, dst_playbook))
            test.contains(dst_playbook_doc.content, "[[node:" .. dst_discounts .. "#who-decides|")
            local old_ref_pos = string.find(dst_playbook_doc.content, discounts_doc.node_id, 1, true)
            test.is_nil(old_ref_pos)
            local expected_dst_sha = assert(hash.sha256(dst_playbook_doc.content))
            test.is_true(expected_dst_sha ~= src_playbook_sha)

            local dst_playbook_node = assert(kb10_store.get_node(dst, dst_playbook))
            test.eq(dst_playbook_node.metadata.content_hash, expected_dst_sha)

            local dst_v1 = assert(documents.get_version(dst, dst_playbook, 1))
            test.eq(dst_v1.content, dst_playbook_doc.content)
            test.eq(dst_v1.content_sha256, expected_dst_sha)

            -- Verify links_to edge count is 1 before and after post-import sync_document (zero duplication).
            local function count_links_to(): number
                local edb = sql.get(APP_DB)
                if not edb then error("db unavailable") end
                local rows, qerr = edb:query(
                    "SELECT COUNT(*) AS count FROM kb10_edges WHERE store_id = $1 AND from_node_id = $2 AND to_node_id = $3 AND edge_type = 'links_to'",
                    { dst, dst_playbook, dst_discounts })
                edb:release()
                test.is_nil(qerr, tostring(qerr))
                return tonumber(rows and rows[1] and rows[1].count) or 0
            end
            test.eq(count_links_to(), 1)
            local resync = assert(wiki_structure.sync_document(dst, dst_playbook, dst_playbook_doc.content))
            test.eq(resync.link_count, 1)
            test.eq(count_links_to(), 1)
            test.eq(table_count("kb10_edges", dst), 1)

            assert((kb10_store.delete_store(dst)))
            assert((kb10_store.delete_store(src)))
            remove_archive(path)
        end)

        test.it("imports legacy KXB1 archives without optional extension JSONL files cleanly", function()
            local dst = uuid.v7()
            local path = "portability/legacy-only-" .. dst
            local storage = assert(fs.get(SCRATCH))
            test.is_true(storage:mkdir("portability") == true or storage:isdir("portability"))
            assert(storage:mkdir(path))
            assert(storage:mkdir(path .. "/data"))
            local base = path .. "/data/"

            local n1 = "00000000-0000-7000-8000-000000000101"
            local n2 = "00000000-0000-7000-8000-000000000102"
            assert(storage:writefile(base .. "store.jsonl", '{"embedding_model":"class:embed","kb_type":"document"}\n'))
            assert(storage:writefile(base .. "nodes.jsonl", table.concat({
                json.encode({ id = n1, node_type = "document", content = "legacy doc", metadata = { title = "Legacy" } }),
                json.encode({ id = n2, node_type = "concept", content = "legacy topic", metadata = { label = "Topic" } }),
            }, "\n") .. "\n"))
            assert(storage:writefile(base .. "edges.jsonl",
                json.encode({ from_node_id = n1, to_node_id = n2, edge_type = "categorized_as", weight = 1.0, metadata = {} }) .. "\n"))

            local imp = transfer("import_into_func", dst, path)
            test.is_true(imp.success, tostring(imp.error))
            test.eq(#(imp.warnings or {}), 0)
            local ids = imp.id_map.rows.kb10_nodes
            test.eq(assert(kb10_store.get_node(dst, ids[n1])).content, "legacy doc")
            test.eq(#assert(kb10_store.get_edges(dst, ids[n1], { direction = "out" })), 1)
            test.eq(table_count("kb10_folders", dst), 0)
            test.eq(table_count("kb10_document_org", dst), 0)
            test.eq(table_count("kb10_document_versions", dst), 0)
            test.eq(table_count("kb10_wiki_pages", dst), 0)
            test.eq(table_count("kb10_wiki_links", dst), 0)

            assert((kb10_store.delete_store(dst)))
            remove_archive(path)
        end)

        test.it("imports out-of-order folders.jsonl parent-first under foreign-key enforcement", function()
            local dst = uuid.v7()
            local path = "portability/ooo-folders-" .. dst
            local storage = assert(fs.get(SCRATCH))
            test.is_true(storage:mkdir("portability") == true or storage:isdir("portability"))
            assert(storage:mkdir(path))
            assert(storage:mkdir(path .. "/data"))
            local base = path .. "/data/"

            local parent_id = "00000000-0000-7000-8000-000000000202"
            local child_id = "00000000-0000-7000-8000-000000000201"
            assert(storage:writefile(base .. "store.jsonl", '{"embedding_model":"class:embed","kb_type":"document"}\n'))
            assert(storage:writefile(base .. "nodes.jsonl", ""))
            -- Deliberately place child BEFORE parent in the archive.
            assert(storage:writefile(base .. "folders.jsonl", table.concat({
                json.encode({ id = child_id, parent_id = parent_id, name = "Child" }),
                json.encode({ id = parent_id, name = "Parent" }),
            }, "\n") .. "\n"))

            local imp = transfer("import_into_func", dst, path)
            test.is_true(imp.success, tostring(imp.error))
            local fmap = imp.id_map.rows.kb10_folders
            test.not_nil(fmap[parent_id])
            test.not_nil(fmap[child_id])
            local folders = assert(library_org.list_folders(dst))
            test.eq(#folders, 2)
            local child_row = nil
            for _, f in ipairs(folders) do
                if f.id == fmap[child_id] then child_row = f end
            end
            test.not_nil(child_row)
            test.eq(child_row.parent_id, fmap[parent_id])

            assert((kb10_store.delete_store(dst)))
            remove_archive(path)
        end)

        test.it("safely handles duplicate is_home, dangling folder_id, and cyclic folders.jsonl", function()
            local dst = uuid.v7()
            local path = "portability/edge-cases-" .. dst
            local storage = assert(fs.get(SCRATCH))
            test.is_true(storage:mkdir("portability") == true or storage:isdir("portability"))
            assert(storage:mkdir(path))
            assert(storage:mkdir(path .. "/data"))
            local base = path .. "/data/"

            local n1 = "00000000-0000-7000-8000-000000000301"
            local n2 = "00000000-0000-7000-8000-000000000302"
            local f_a = "00000000-0000-7000-8000-000000000311"
            local f_b = "00000000-0000-7000-8000-000000000312"
            local f_self = "00000000-0000-7000-8000-000000000313"
            local f_missing = "00000000-0000-7000-8000-000000000399"

            assert(storage:writefile(base .. "store.jsonl", '{"embedding_model":"class:embed","kb_type":"wiki"}\n'))
            assert(storage:writefile(base .. "nodes.jsonl", table.concat({
                json.encode({ id = n1, node_type = "document", content = "# Home One", metadata = { title = "Home One" } }),
                json.encode({ id = n2, node_type = "document", content = "# Home Two", metadata = { title = "Home Two" } }),
            }, "\n") .. "\n"))
            -- Cyclic folder graph with duplicate cyclic IDs: f_a <-> f_b (each duplicated) plus duplicated self-loop f_self.
            assert(storage:writefile(base .. "folders.jsonl", table.concat({
                json.encode({ id = f_a, parent_id = f_b, name = "CycleA" }),
                json.encode({ id = f_a, parent_id = f_b, name = "CycleA-dup" }),
                json.encode({ id = f_b, parent_id = f_a, name = "CycleB" }),
                json.encode({ id = f_b, parent_id = f_a, name = "CycleB-dup" }),
                json.encode({ id = f_self, parent_id = f_self, name = "SelfLoop" }),
                json.encode({ id = f_self, parent_id = f_self, name = "SelfLoop-dup" }),
            }, "\n") .. "\n"))
            -- Dangling folder_id not present in folders.jsonl must map to NULL.
            assert(storage:writefile(base .. "document_org.jsonl",
                json.encode({ node_id = n1, folder_id = f_missing, is_template = false, last_editor_kind = "human" }) .. "\n"))
            -- Duplicate is_home = true across two pages (first also has a parent_page_id that must clear).
            assert(storage:writefile(base .. "wiki_pages.jsonl", table.concat({
                json.encode({ node_id = n1, parent_page_id = n2, position = 0, icon = "tabler:home", is_home = true, pinned = true, headings_json = {} }),
                json.encode({ node_id = n2, parent_page_id = n1, position = 1, icon = "tabler:file", is_home = true, pinned = false, headings_json = {} }),
            }, "\n") .. "\n"))

            local imp = transfer("import_into_func", dst, path)
            test.is_true(imp.success, tostring(imp.error))

            local ids = imp.id_map.rows.kb10_nodes
            local fmap = imp.id_map.rows.kb10_folders

            -- Cyclic folders (including duplicate cyclic IDs) terminated safely without PK/FK violation or dropped rows.
            local folders = assert(library_org.list_folders(dst))
            test.eq(#folders, 3)
            local folder_by_id: { [string]: any } = {}
            for _, f in ipairs(folders) do folder_by_id[f.id] = f end
            test.eq(folder_by_id[fmap[f_self]].name, "SelfLoop")
            test.is_nil(folder_by_id[fmap[f_self]].parent_id)
            test.eq(folder_by_id[fmap[f_a]].name, "CycleA")
            test.is_nil(folder_by_id[fmap[f_a]].parent_id)
            test.eq(folder_by_id[fmap[f_b]].name, "CycleB")
            test.eq(folder_by_id[fmap[f_b]].parent_id, fmap[f_a])

            -- Dangling document_org.folder_id became NULL.
            local org = assert(library_org.get_document_org(dst, ids[n1]))
            test.is_nil(org.folder_id)

            -- Duplicate is_home kept first as root Home and demoted second.
            local tree = assert(wiki_structure.get_wiki_tree(dst))
            test.eq(#tree.pages, 2)
            test.not_nil(tree.home)
            test.eq(tree.home.id, ids[n1])
            local page_by_id: { [string]: any } = {}
            for _, p in ipairs(tree.pages) do page_by_id[p.id] = p end
            test.is_true(page_by_id[ids[n1]].is_home)
            test.is_nil(page_by_id[ids[n1]].parent_page_id)
            test.is_false(page_by_id[ids[n2]].is_home)
            test.eq(page_by_id[ids[n2]].parent_page_id, ids[n1])

            assert((kb10_store.delete_store(dst)))
            remove_archive(path)
        end)

        test.it("rolls back all extension tables atomically when a later extension file fails", function()
            local dst = uuid.v7()
            local path = "portability/ext-rollback-" .. dst
            local storage = assert(fs.get(SCRATCH))
            test.is_true(storage:mkdir("portability") == true or storage:isdir("portability"))
            assert(storage:mkdir(path))
            assert(storage:mkdir(path .. "/data"))
            local base = path .. "/data/"

            local n1 = "00000000-0000-7000-8000-000000000401"
            local f1 = "00000000-0000-7000-8000-000000000411"
            assert(storage:writefile(base .. "store.jsonl", '{"embedding_model":"class:embed","kb_type":"wiki"}\n'))
            assert(storage:writefile(base .. "nodes.jsonl",
                json.encode({ id = n1, node_type = "document", content = "# Rollback Doc", metadata = { title = "Rollback Doc" } }) .. "\n"))
            assert(storage:writefile(base .. "folders.jsonl",
                json.encode({ id = f1, name = "AtomicFolder" }) .. "\n"))
            assert(storage:writefile(base .. "document_org.jsonl",
                json.encode({ node_id = n1, folder_id = f1, is_template = true, last_editor_kind = "human" }) .. "\n"))
            assert(storage:writefile(base .. "document_versions.jsonl",
                json.encode({ node_id = n1, version = 1, title = "Rollback Doc", content = "# Rollback Doc", content_sha256 = "abc" }) .. "\n"))
            assert(storage:writefile(base .. "document_suggestions.jsonl",
                json.encode({ node_id = n1, summary = "Pending", base_version = 1, proposed_content = "# V2", status = "pending" }) .. "\n"))
            assert(storage:writefile(base .. "document_comments.jsonl",
                json.encode({ node_id = n1, body = "Comment body" }) .. "\n"))
            assert(storage:writefile(base .. "wiki_pages.jsonl",
                json.encode({ node_id = n1, position = 0, is_home = true, pinned = false, headings_json = {} }) .. "\n"))
            -- Trigger a failure during the final extension table (wiki_links.jsonl).
            assert(storage:writefile(base .. "wiki_links.jsonl", "{not valid json\n"))

            local imp = transfer("import_into_func", dst, path)
            test.is_false(imp.success)
            test.contains(tostring(imp.error), "import wiki_links")

            -- Every extension table inserted before the failure must be completely rolled back.
            test.eq(table_count("kb10_folders", dst), 0)
            test.eq(table_count("kb10_document_org", dst), 0)
            test.eq(table_count("kb10_document_versions", dst), 0)
            test.eq(table_count("kb10_document_suggestions", dst), 0)
            test.eq(table_count("kb10_document_comments", dst), 0)
            test.eq(table_count("kb10_wiki_pages", dst), 0)
            test.eq(table_count("kb10_wiki_links", dst), 0)

            assert((kb10_store.delete_store(dst)))
            remove_archive(path)
        end)

        test.it("has composite (store_id, id) indexes on all keyset-paged extension tables", function()
            local expected = {
                { "idx_kb10_folders_store_id", "kb10_folders" },
                { "idx_kb10_doc_versions_store_id", "kb10_document_versions" },
                { "idx_kb10_doc_suggestions_store_id", "kb10_document_suggestions" },
                { "idx_kb10_doc_comments_store_id", "kb10_document_comments" },
                { "idx_kb10_wiki_links_store_id", "kb10_wiki_links" },
            }
            for _, idx in ipairs(expected) do
                local db = sql.get(APP_DB)
                if not db then error("db unavailable") end
                local db_type = db:type()
                if db_type == sql.type.POSTGRES then
                    local rows, qerr = db:query([[SELECT indexname AS name, indexdef FROM pg_indexes
                        WHERE schemaname = current_schema()
                          AND tablename = $1
                          AND indexname = $2]], { idx[2], idx[1] })
                    db:release()
                    test.is_nil(qerr, tostring(qerr))
                    test.eq(#(rows or {}), 1, "missing export pagination index " .. idx[1])
                    local def = tostring(rows and rows[1] and rows[1].indexdef or "")
                    test.contains(def, "(store_id, id)", idx[1] .. " must index (store_id, id)")
                else
                    local rows, qerr = db:query([[SELECT name FROM sqlite_master
                        WHERE type = 'index'
                          AND tbl_name = $1
                          AND name = $2]], { idx[2], idx[1] })
                    local cols, cerr = db:query("PRAGMA index_info('" .. idx[1] .. "')")
                    db:release()
                    test.is_nil(qerr, tostring(qerr))
                    test.is_nil(cerr, tostring(cerr))
                    test.eq(#(rows or {}), 1, "missing export pagination index " .. idx[1])
                    test.eq(#(cols or {}), 2, idx[1] .. " must have 2 indexed columns")
                    test.eq(cols and cols[1] and cols[1].name, "store_id", idx[1] .. " col 1")
                    test.eq(cols and cols[2] and cols[2].name, "id", idx[1] .. " col 2")
                end
            end
        end)

        test.describe("import from an unreadable bundle", function()
            local function import_from(path: string): any
                local actor, scope = runtime_identity()
                local dst_id = uuid.v7()
                ensure_component_access(dst_id, "kb_portability_user", 15)
                return funcs.new():with_actor(actor):with_scope(scope)
                    :with_context({ component_id = dst_id })
                    :call("kickside.kb10.portability:import_into_func", {
                        storage_id = SCRATCH, path = path, id_map = { components = {}, rows = {} },
                    })
            end

            test.it("reports a store part that is not valid JSONL", function()
                local path = "portability/malformed-" .. uuid.v7()
                local storage = fs.get(SCRATCH)
                test.eq(storage:mkdir("portability") == true or storage:isdir("portability"), true)
                test.eq(storage:mkdir(path) == true, true)
                test.eq(storage:mkdir(path .. "/data") == true, true)
                local ok, werr = storage:writefile(path .. "/data/store.jsonl", "not json\n")
                test.is_nil(werr)
                local imp = import_from(path)
                storage:remove(path .. "/data/store.jsonl")
                test.is_false(imp.success)
                test.contains(imp.error, "read store")
            end)
        end)

        test.describe("portability and binding ACL and path-traversal guards", function()
            test.it("rejects unauthorized actors and path traversal on export_func and import_into_func", function()
                local kb_id = uuid.v7()
                ensure_component_access(kb_id, "kb_portability_user", 15)
                local intruder = assert(security.new_actor("portability_intruder", {}))
                local scope = assert(security.named_scope("wippy.security:process"))

                for _, fn in ipairs({ "export_func", "import_into_func" }) do
                    local denied, err = funcs.new():with_actor(intruder):with_scope(scope)
                        :with_context({ component_id = kb_id })
                        :call("kickside.kb10.portability:" .. fn, { storage_id = SCRATCH, path = "portability/safe" })
                    test.is_nil(err, fn .. ": " .. tostring(err))
                    test.is_false(denied.success, fn)
                    test.eq(denied.error, "access denied", fn)
                end

                local owner = assert(security.new_actor("kb_portability_user", {}))
                for _, bad_path in ipairs({ "", "../escape", "a/../../escape", "/abs/path", "win\\path", "nul\0byte", ".." }) do
                    for _, fn in ipairs({ "export_func", "import_into_func" }) do
                        local res, err = funcs.new():with_actor(owner):with_scope(scope)
                            :with_context({ component_id = kb_id })
                            :call("kickside.kb10.portability:" .. fn, { storage_id = SCRATCH, path = bad_path })
                        test.is_nil(err, fn .. ": " .. tostring(err))
                        test.is_false(res.success, fn .. " " .. tostring(bad_path))
                        test.eq(res.error, "invalid archive path", fn .. " " .. tostring(bad_path))
                    end
                end
            end)

            test.it("enforces component ACL on embed_func, delete_func, and kb_store_lifecycle bindings", function()
                local kb_id = uuid.v7()
                ensure_component_access(kb_id, "kb_owner_actor", 15)
                local intruder = assert(security.new_actor("kb_intruder_actor", {}))
                local owner = assert(security.new_actor("kb_owner_actor", {}))
                local scope = assert(security.named_scope("wippy.security:process"))

                -- Direct embed_func without WRITE ACL is refused.
                local embed_res, embed_err = funcs.new():with_actor(intruder):with_scope(scope)
                    :with_context({ component_id = kb_id })
                    :call("kickside.kb10.binding:embed_func", { content = "unauthorized content" })
                test.is_nil(embed_err, tostring(embed_err))
                test.is_false(embed_res.success)

                -- Owner attaching an unreadable/foreign upload_id via embed_func is refused.
                local foreign_upload = funcs.new():with_actor(owner):with_scope(scope)
                    :with_context({ component_id = kb_id })
                    :call("kickside.kb10.binding:embed_func", {
                        content = "spoofed upload ref",
                        metadata = { upload_id = uuid.v7() },
                    })
                test.is_false(foreign_upload.success)
                test.eq(foreign_upload.error, "upload read access denied")

                -- Direct delete_func without DELETE ACL is refused.
                local del_res, del_err = funcs.new():with_actor(intruder):with_scope(scope)
                    :with_context({ component_id = kb_id })
                    :call("kickside.kb10.binding:delete_func", {})
                test.is_nil(del_res)
                test.not_nil(del_err)

                -- Direct kb_store_lifecycle calls without ACL are refused.
                for _, case in ipairs({
                    { fn = "create_store", args = { component_id = kb_id, embedding_model = "unused", config = {}, opts = {} } },
                    { fn = "get_store", args = { component_id = kb_id } },
                    { fn = "update_config", args = { component_id = kb_id, config = {} } },
                    { fn = "delete_store", args = { component_id = kb_id } },
                }) do
                    local res, call_err = funcs.new():with_actor(intruder):with_scope(scope)
                        :call("kickside.kb10.binding:" .. case.fn, case.args)
                    test.is_nil(res, case.fn)
                    test.not_nil(call_err, case.fn)
                end
            end)

            test.it("lets the component retention worker delete a knowledge base it holds no grant on", function()
                local kb_id = uuid.v7()
                local retention = assert(security.new_actor("system:kickside.component.retention", {}))
                local scope = assert(security.named_scope("wippy.security:process"))

                local deleted, delete_err = funcs.new():with_actor(retention):with_scope(scope)
                    :with_context({ component_id = kb_id })
                    :call("kickside.kb10.binding:delete_func", {})
                test.is_nil(delete_err, tostring(delete_err))
                test.is_true(deleted.success)

                local _, store_err = funcs.new():with_actor(retention):with_scope(scope)
                    :call("kickside.kb10.binding:delete_store", { component_id = kb_id })
                test.is_nil(store_err, tostring(store_err))
            end)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
