-- Read side of the kb10 persistence layer. Every method acquires a pooled
-- connection through ops, runs a SELECT against the kb10_* tables, releases the
-- connection, and returns rows as values. No writes. Connection acquisition and
-- dialect resolution, the IN-clause placeholder builder, and in-place metadata
-- decoding are shared with the writer through the ops library.

local sql = require("sql")
local json = require("json")
local ops = require("kb10_ops")
local kb10 = require("kb10")
local search_index = require("search_index")

local reader = {}

local function decode_store_config(row: any): any
    row.config_snapshot = row.config
    if type(row.config) == "string" then
        local parsed, parse_err = json.decode(row.config)
        if parse_err then
            row.config = {}
        else
            row.config = parsed
        end
    end
    return row
end

function reader.get_store(component_id: any, fanout_snapshot: boolean?)
    local db, err = ops.get_db()
    if err then return nil, err end

    local query = "SELECT id, component_id, embedding_model, config, auto_summary, auto_description, kb_type, enrichment_agent_id FROM kb10_stores WHERE component_id = $1"
    if fanout_snapshot then
        query = [[SELECT id, component_id, embedding_model, CAST(config AS TEXT) AS config, kb_type, source_publication_token
            FROM kb10_stores WHERE component_id = $1]]
    end
    local rows, query_err = db:query(query, { component_id })
    db:release()

    if query_err then return nil, query_err end
    if not rows or #rows == 0 then return nil, errors.new({ message = "store not found for component " .. component_id, kind = errors.NOT_FOUND }) end

    return decode_store_config(rows[1])
end

local NODE_COUNTS = [[count(*) AS node_count,
    count(*) FILTER (WHERE n.node_type = 'chunk') AS chunk_count,
    count(*) FILTER (WHERE n.node_type = 'summary') AS summary_count]]

local SNAPSHOT_COLUMNS = [[w.component_id, w.document_count, w.failed_count,
    COALESCE(n.node_count, 0) AS node_count, COALESCE(n.chunk_count, 0) AS chunk_count,
    COALESCE(n.summary_count, 0) AS summary_count, COALESCE(c.concept_count, 0) AS concept_count,
    COALESCE(v.embedding_count, 0) AS embedding_count, COALESCE(e.edge_count, 0) AS edge_count]]

local STATS_FIELDS = {
    "document_count", "failed_count", "node_count", "edge_count", "embedding_count",
    "concept_count", "chunk_count", "summary_count",
}

local function postgres_store_statistics(): string
    return [[ SELECT ]] .. SNAPSHOT_COLUMNS .. [[,
        w.id, w.embedding_model, w.config, w.auto_summary, w.auto_description, w.kb_type, w.enrichment_agent_id
        FROM wanted w
        CROSS JOIN LATERAL (SELECT ]] .. NODE_COUNTS .. [[
            FROM kb10_nodes n WHERE n.store_id = w.id) n
        CROSS JOIN LATERAL (
            SELECT count(*) AS concept_count FROM kb10_nodes n WHERE n.store_id = w.id AND n.node_type = 'concept'
                AND NOT COALESCE(n.metadata->'is_root' = 'true'::jsonb, false)
                AND NOT COALESCE(n.metadata->>'concept_type' = 'root', false)) c
        CROSS JOIN LATERAL (
            SELECT count(*) AS embedding_count FROM kb10_embeddings WHERE store_id = w.id) v
        CROSS JOIN LATERAL (
            SELECT count(*) AS edge_count FROM kb10_edges WHERE store_id = w.id) e]]
end

local function sqlite_store_statistics(): string
    -- SQLite's vec0 table has no covering count by store. Its durable node
    -- ownership lists link the actual installed vector row IDs.
    return [[, nodes AS MATERIALIZED (
        SELECT n.store_id, ]] .. NODE_COUNTS .. [[,
            count(*) FILTER (WHERE n.node_type = 'concept' AND NOT (
                CASE WHEN json_valid(n.metadata) THEN
                    COALESCE(json_type(n.metadata, '$.is_root') = 'true', false)
                    OR COALESCE(json_extract(n.metadata, '$.concept_type') = 'root', false)
                ELSE false END)) AS concept_count,
            sum(COALESCE(json_array_length(n.embedding_ids), 0)) AS embedding_count
        FROM wanted w CROSS JOIN kb10_nodes n INDEXED BY idx_kb10_nodes_store
        WHERE n.store_id = w.id GROUP BY n.store_id
    ), edges AS MATERIALIZED (
        SELECT e.store_id, count(*) AS edge_count
        FROM wanted w CROSS JOIN kb10_edges e INDEXED BY idx_kb10_edges_store
        WHERE e.store_id = w.id GROUP BY e.store_id
    ) SELECT w.id, w.component_id, w.document_count, w.failed_count,
        w.embedding_model, w.config, w.auto_summary, w.auto_description, w.kb_type, w.enrichment_agent_id,
        COALESCE(n.node_count, 0) AS node_count, COALESCE(n.chunk_count, 0) AS chunk_count,
        COALESCE(n.summary_count, 0) AS summary_count, COALESCE(n.concept_count, 0) AS concept_count,
        COALESCE(n.embedding_count, 0) AS embedding_count, COALESCE(e.edge_count, 0) AS edge_count
    FROM wanted w LEFT JOIN nodes n ON n.store_id = w.id LEFT JOIN edges e ON e.store_id = w.id]]
end

-- One statement per authorized page, with an index lookup for each requested
-- component and its stored node/edge/vector populations. Internal store/config
-- lookups above remain cheap. Counts and detail config share this snapshot.
function reader.get_store_statistics(component_ids: {string}, include_config: boolean): (any, error?)
    local db, err = ops.get_db()
    if err then return nil, err end
    local db_type, type_err = ops.get_db_type(db)
    if type_err then db:release(); return nil, type_err end

    local postgres = db_type == sql.type.POSTGRES
    local columns = "s.id, s.component_id, s.document_count, s.failed_count"
    if include_config then
        columns = columns .. ", s.embedding_model, s.config, s.auto_summary, s.auto_description, s.kb_type, s.enrichment_agent_id"
    else
        columns = columns .. ", NULL AS embedding_model, NULL AS config, NULL AS auto_summary, " ..
            "NULL AS auto_description, NULL AS kb_type, NULL AS enrichment_agent_id"
    end
    local source, params
    if postgres and #component_ids <= 64 then
        -- Keep the planner's estimated cardinality close to the actual picker
        -- size so a small read does not start PostgreSQL JIT compilation.
        source = "kb10_stores s WHERE s.component_id IN (" .. ops.placeholders(#component_ids) .. ")"
        params = component_ids
    else
        local encoded, encode_err = json.encode(component_ids)
        if encode_err then db:release(); return nil, errors.wrap(encode_err, "store statistics component IDs") end
        local ids = postgres and "jsonb_array_elements_text(CAST($1 AS jsonb))" or "json_each($1)"
        source = ids .. " AS request CROSS JOIN kb10_stores s WHERE s.component_id = request.value"
        params = {encoded}
    end
    local wanted = "WITH wanted AS MATERIALIZED (SELECT " .. columns .. " FROM " .. source .. ")"
    local rows, query_err = db:query(wanted .. (postgres and postgres_store_statistics() or sqlite_store_statistics()), params)
    db:release()
    if query_err then return nil, query_err end

    local stores = {}
    for _, row in ipairs(rows or {}) do
        local stats = {}
        for _, field in ipairs(STATS_FIELDS) do
            stats[field] = tonumber(row[field]) or 0
            row[field] = nil
        end
        if include_config then
            row.stats = stats
            stores[#stores + 1] = decode_store_config(row)
        else
            stores[#stores + 1] = {component_id = row.component_id, stats = stats}
        end
    end
    return stores
end

local SEARCH_SPEC = {
    vectors = "kb10_embeddings",
    vector_key = "node_id",
    rows = "kb10_nodes",
    row_key = "id",
    partition = "store_id",
    columns = { "store_id", "node_type", "parent_id", "content", "content_type", "metadata", "created_at", "updated_at" },
    fts = "kb10_nodes_fts",
    fts_key = "node_id",
    tsvector = "search_vector",
    json_columns = { "metadata" },
}

-- One retrieval entry point, used by query_func and internal concept retrieval.
-- Vector-only callers retain their existing semantics. Query-bearing callers
-- fuse candidates from the maintained lexical index and vector index by node
-- id before applying the requested limit; no document-summary gate can discard
-- a lexical-only passage. Missing embeddings do not hide indexed text.
function reader.vector_search(store_id: any, query_vector: any, opts: any)
    local options = (type(opts) == "table" and opts or {}) :: kb10.VectorSearchOptions
    local filters: { any } = {}
    if options.node_types and #options.node_types > 0 then
        filters[#filters + 1] = { column = "node_type", values = options.node_types, table = "vectors" }
    end
    if options.parent_id and options.parent_id ~= "" then
        filters[#filters + 1] = { column = "parent_id", values = { options.parent_id }, table = "vectors" }
    end
    local db, err = ops.get_db()
    if err then return nil, err end
    local rows, search_err = search_index.search(db, SEARCH_SPEC, query_vector, {
        partition = store_id, limit = options.limit or 10, filters = filters, query_text = options.query_text,
    })
    db:release()
    if search_err then return nil, search_err end
    return rows
end

-- A missing parent includes every parent unless the caller requests roots.
-- Both the page and its total use the same predicate and bound parameters.
local function scope_count_column(scope: string?): string?
    if scope == "documents" then return "document_count" end
    if scope == "failures" then return "failed_count" end
    return nil
end

local function is_org_scope(opts: any): boolean
    return opts.scope == "templates" or opts.scope == "trash"
        or (opts.scope == "documents" and type(opts.folder_id) == "string" and opts.folder_id ~= "")
end

local function browse_filter(db_type: any, store_id: any, opts: any)
    local clause = " FROM kb10_nodes WHERE store_id = $1"
    local params: { any } = { store_id }
    local tpl_true = db_type == sql.type.POSTGRES and "o.is_template = TRUE" or "o.is_template = 1"
    local tpl_false = db_type == sql.type.POSTGRES and "o.is_template = FALSE" or "o.is_template = 0"

    if opts.scope == "templates" then
        return clause .. " AND " .. ops.SOURCE_ROOT .. " AND " .. ops.failed_document_sql(db_type) .. " = false" ..
            " AND EXISTS (SELECT 1 FROM kb10_document_org o WHERE o.store_id = kb10_nodes.store_id" ..
            " AND o.node_id = kb10_nodes.id AND o.trashed_at IS NULL AND " .. tpl_true .. ")", params
    end
    if opts.scope == "trash" then
        return clause .. " AND " .. ops.SOURCE_ROOT ..
            " AND EXISTS (SELECT 1 FROM kb10_document_org o WHERE o.store_id = kb10_nodes.store_id" ..
            " AND o.node_id = kb10_nodes.id AND o.trashed_at IS NOT NULL)", params
    end
    if opts.scope == "documents" then
        local base = clause .. " AND " .. ops.SOURCE_ROOT .. " AND " .. ops.failed_document_sql(db_type) .. " = false"
        if type(opts.folder_id) == "string" and opts.folder_id ~= "" then
            table.insert(params, opts.folder_id)
            return base .. " AND EXISTS (SELECT 1 FROM kb10_document_org o WHERE o.store_id = kb10_nodes.store_id" ..
                " AND o.node_id = kb10_nodes.id AND o.folder_id = $" .. #params ..
                " AND o.trashed_at IS NULL AND " .. tpl_false .. ")", params
        end
        return base .. " AND NOT EXISTS (SELECT 1 FROM kb10_document_org o WHERE o.store_id = kb10_nodes.store_id" ..
            " AND o.node_id = kb10_nodes.id AND (o.trashed_at IS NOT NULL OR " .. tpl_true .. "))", params
    end
    if opts.scope == "failures" then
        return clause .. " AND " .. ops.SOURCE_ROOT .. " AND " ..
            ops.failed_document_sql(db_type) .. " = true", params
    end
    if opts.parent_id and opts.parent_id ~= "" then
        table.insert(params, opts.parent_id)
        clause = clause .. " AND parent_id = $" .. #params
    elseif opts.top_level == true then
        clause = clause .. " AND parent_id IS NULL"
    end
    if opts.node_type and opts.node_type ~= "" then
        table.insert(params, opts.node_type)
        clause = clause .. " AND node_type = $" .. #params
    end
    return clause, params
end

-- Keep the existing document metadata API while reading both values from
-- their authoritative columns on the same row, including NULL on old stores.
type StoredNode = kb10.NodeRow & {contextual_prefix_chunks: integer?, contextual_prefix_total_chunks: integer?}
local function decode_node_rows(rows: {StoredNode})
    ops.decode_metadata(rows)
    for _, row in ipairs(rows) do
        if row.node_type == kb10.NODE_TYPE.DOCUMENT then
            local metadata = type(row.metadata) == "table" and row.metadata or {}
            metadata.contextual_prefix_chunks = row.contextual_prefix_chunks
            metadata.contextual_prefix_total_chunks = row.contextual_prefix_total_chunks
            row.metadata = metadata
        end
        row.contextual_prefix_chunks, row.contextual_prefix_total_chunks = nil, nil
    end
end

local function read_nodes(handle: any, db_type: any, store_id: any, browse_opts: any)
    local fields = "id, store_id, parent_id, node_type, content_type, metadata, contextual_prefix_chunks, contextual_prefix_total_chunks, created_at, updated_at, external_source, external_id"
    if browse_opts.include_content then fields = fields .. ", content" end
    local clause, params = browse_filter(db_type, store_id, browse_opts)

    -- A document's chunks are all inserted in one transaction, so they share
    -- created_at (NOW()); ordering by it alone is non-deterministic. Order by the
    -- chunk_index carried in metadata first (so chunks come back in document order
    -- and offset/limit yields a contiguous window around any chunk), then by
    -- created_at and id for a stable, repeatable order across pages. Nodes without
    -- a chunk_index (concepts, documents, summaries) fall through to created_at/id.
    local order_by: string
    if scope_count_column(browse_opts.scope) or is_org_scope(browse_opts) then
        order_by = " ORDER BY created_at ASC, id ASC"
    elseif db_type == sql.type.SQLITE then
        -- (expr IS NULL) sorts NULL chunk_index last without relying on the
        -- NULLS LAST syntax (SQLite >= 3.30 only).
        local ci = "CAST(json_extract(metadata, '$.chunk_index') AS INTEGER)"
        order_by = " ORDER BY (" .. ci .. " IS NULL), " .. ci .. " ASC, created_at ASC, id ASC"
    else
        order_by = " ORDER BY (metadata::jsonb ->> 'chunk_index')::int ASC NULLS LAST, created_at ASC, id ASC"
    end
    local query = "SELECT " .. fields .. clause .. order_by .. " LIMIT $" .. (#params + 1) .. " OFFSET $" .. (#params + 2)
    table.insert(params, browse_opts.limit or 50)
    table.insert(params, browse_opts.offset or 0)
    return handle:query(query, params)
end

local function count_nodes(handle: any, db_type: any, store_id: any, opts: any)
    if opts.scope == "failures" then
        local rows, err = handle:query("SELECT failed_count AS total FROM kb10_stores WHERE id = $1", { store_id })
        if err then return nil, err end
        return rows[1] and tonumber(rows[1].total) or 0
    end
    if opts.scope == "documents" and not is_org_scope(opts) then
        local rows, err = handle:query("SELECT document_count AS total FROM kb10_stores WHERE id = $1", { store_id })
        if err then return nil, err end
        local raw_total = rows[1] and tonumber(rows[1].total) or 0
        if raw_total == 0 then return 0 end
        local tpl_true = db_type == sql.type.POSTGRES and "o.is_template = TRUE" or "o.is_template = 1"
        local excl_rows, excl_err = handle:query([[
            SELECT COUNT(*) AS excluded
            FROM kb10_document_org o
            JOIN kb10_nodes n ON n.store_id = o.store_id AND n.id = o.node_id
            WHERE o.store_id = $1 AND n.node_type = 'document' AND n.parent_id IS NULL
              AND (o.trashed_at IS NOT NULL OR ]] .. tpl_true .. [[)
              AND ]] .. ops.failed_document_sql(db_type, "n.") .. [[ = false
        ]], { store_id })
        if excl_err then return nil, excl_err end
        local excluded = excl_rows and excl_rows[1] and tonumber(excl_rows[1].excluded) or 0
        local net = raw_total - excluded
        return net > 0 and net or 0
    end

    local clause, params = browse_filter(db_type, store_id, opts)
    local rows, err = handle:query("SELECT COUNT(*) AS total" .. clause, params)
    if err then return nil, err end
    return tonumber(rows[1].total)
end

local function browse_options(opts: any): kb10.BrowseNodesOptions
    return (type(opts) == "table" and opts or {}) :: kb10.BrowseNodesOptions
end

function reader.browse_nodes(store_id: any, opts: any)
    local db, err = ops.get_db()
    if err then return nil, err end
    local rows, query_err = read_nodes(db, ops.get_db_type(db), store_id, browse_options(opts))
    db:release()
    if query_err then return nil, query_err end
    rows = rows or {}
    decode_node_rows(rows :: {StoredNode})
    return rows
end

-- Maintenance walks nodes in ID order without borrowing the public browse
-- order. The upper bound and progress total come from the same read snapshot.
function reader.maintenance_window(store_id: string, node_type: string?)
    local db, err = ops.get_db()
    if err then return nil, err end
    local filter, params = browse_filter(ops.get_db_type(db), store_id, { node_type = node_type })
    local rows, query_err = db:query("SELECT COUNT(*) AS total, (SELECT id" .. filter ..
        " ORDER BY id DESC LIMIT 1) AS through_id" .. filter, params)
    db:release()
    if query_err then return nil, query_err end
    return rows[1], nil
end

function reader.maintenance_page(store_id: string, opts: any)
    local db, err = ops.get_db()
    if err then return nil, err end
    local filter, params = browse_filter(ops.get_db_type(db), store_id, { node_type = opts.node_type })
    table.insert(params, opts.through_id)
    filter = filter .. " AND id <= $" .. #params
    if opts.after_id then
        table.insert(params, opts.after_id)
        filter = filter .. " AND id > $" .. #params
    end
    table.insert(params, opts.limit)
    local rows, query_err = db:query("SELECT id, parent_id, node_type, content, content_type, metadata" ..
        filter .. " ORDER BY id LIMIT $" .. #params, params)
    db:release()
    if query_err then return nil, query_err end
    rows = rows or {}
    ops.decode_metadata(rows)
    return rows, nil
end

function reader.browse_page(store_id: any, opts: any)
    local db, err = ops.get_db()
    if err then return nil, err end
    local db_type = ops.get_db_type(db)
    local options = browse_options(opts)
    -- A concurrent insert or deletion must affect both the rows and the total together.
    local tx, begin_err = db:begin({ isolation = sql.isolation.REPEATABLE_READ, read_only = true })
    if begin_err then
        db:release()
        return nil, begin_err
    end
    local rows, query_err = read_nodes(tx, db_type, store_id, options)
    local total
    if not query_err then total, query_err = count_nodes(tx, db_type, store_id, options) end
    local _, finish_err
    if query_err then _, finish_err = tx:rollback() else _, finish_err = tx:commit() end
    db:release()
    if query_err or finish_err then return nil, query_err or finish_err end
    rows = rows or {}
    decode_node_rows(rows :: {StoredNode})
    return { nodes = rows, total = total }
end

function reader.count_nodes(store_id: any, opts: any)
    local db, err = ops.get_db()
    if err then return nil, err end
    local total, count_err = count_nodes(db, ops.get_db_type(db), store_id, browse_options(opts))
    db:release()
    return total, count_err
end

function reader.get_summaries(component_ids: any)
    if not component_ids or #component_ids == 0 then
        return {}
    end

    local db, err = ops.get_db()
    if err then return nil, err end

    local rows, query_err = db:query(
        "SELECT component_id, auto_summary FROM kb10_stores WHERE component_id IN (" ..
        ops.placeholders(#component_ids) .. ") AND auto_summary IS NOT NULL",
        component_ids
    )
    db:release()

    if query_err then return nil, query_err end

    local result = {}
    if rows then
        for _, row in ipairs(rows) do
            result[row.component_id] = row.auto_summary
        end
    end

    return result
end

-- Document summaries plus their parent document metadata, the corpus the digest
-- service condenses into a KB-level description. Ordered oldest-first.
function reader.list_document_summaries(store_id: any)
    local db, err = ops.get_db()
    if err then return nil, err end

    local rows, query_err = db:query(
        "SELECT n.content AS content, p.metadata AS metadata" ..
        " FROM kb10_nodes n" ..
        " JOIN kb10_nodes p ON n.parent_id = p.id AND p.node_type = '" .. kb10.NODE_TYPE.DOCUMENT .. "'" ..
        " WHERE n.store_id = $1 AND n.node_type = '" .. kb10.NODE_TYPE.SUMMARY .. "'" ..
        " ORDER BY n.created_at",
        { store_id })
    db:release()

    if query_err then return nil, query_err end

    ops.decode_metadata(rows)
    return rows or {}
end

function reader.get_node(store_id: any, node_id: any)
    local db, err = ops.get_db()
    if err then return nil, err end

    local rows, query_err = db:query(
        "SELECT id, store_id, parent_id, node_type, content, content_type, metadata, contextual_prefix_chunks, contextual_prefix_total_chunks, created_at, updated_at FROM kb10_nodes WHERE store_id = $1 AND id = $2",
        { store_id, node_id }
    )
    db:release()

    if query_err then return nil, query_err end
    if not rows or #rows == 0 then return nil, errors.new({ message = "node not found", kind = errors.NOT_FOUND }) end

    decode_node_rows(rows :: {StoredNode})
    return rows[1]
end

-- Batch form of get_node: fetch many nodes in one query. Avoids the per-node
-- round trip the graph/digest builders would otherwise do over a concept set.
function reader.get_nodes(store_id: any, node_ids: any)
    if type(node_ids) ~= "table" or #node_ids == 0 then return {} end
    local db, err = ops.get_db()
    if err then return nil, err end

    local params: { any } = { store_id }
    for _, id in ipairs(node_ids :: { any }) do params[#params + 1] = id end

    local rows, query_err = db:query(
        "SELECT id, store_id, parent_id, node_type, content, content_type, metadata, contextual_prefix_chunks, contextual_prefix_total_chunks, created_at, updated_at FROM kb10_nodes WHERE store_id = $1 AND id IN (" .. ops.placeholders(#node_ids, 2) .. ")",
        params
    )
    db:release()

    if query_err then return nil, query_err end
    decode_node_rows(rows :: {StoredNode})
    return rows or {}
end

function reader.get_edges(store_id: any, node_id: any, opts: any)
    local edge_opts = (type(opts) == "table" and opts or {}) :: kb10.EdgeQueryOptions
    local direction = edge_opts.direction or "both"
    local edge_type = edge_opts.edge_type
    local limit = edge_opts.limit or 50
    local offset = edge_opts.offset or 0

    local db, err = ops.get_db()
    if err then return nil, err end

    local query
    local params
    local idx

    if direction == "out" then
        query = "SELECT id, store_id, from_node_id, to_node_id, edge_type, weight, metadata, created_at FROM kb10_edges WHERE store_id = $1 AND from_node_id = $2"
        params = { store_id, node_id }
        idx = 2
    elseif direction == "in" then
        query = "SELECT id, store_id, from_node_id, to_node_id, edge_type, weight, metadata, created_at FROM kb10_edges WHERE store_id = $1 AND to_node_id = $2"
        params = { store_id, node_id }
        idx = 2
    else
        query = "SELECT id, store_id, from_node_id, to_node_id, edge_type, weight, metadata, created_at FROM kb10_edges WHERE store_id = $1 AND (from_node_id = $2 OR to_node_id = $3)"
        params = { store_id, node_id, node_id }
        idx = 3
    end

    if edge_type and edge_type ~= "" then
        idx = idx + 1
        query = query .. " AND edge_type = $" .. idx
        table.insert(params, edge_type)
    end

    idx = idx + 1
    query = query .. " ORDER BY created_at ASC, id ASC LIMIT $" .. idx
    table.insert(params, limit)

    idx = idx + 1
    query = query .. " OFFSET $" .. idx
    table.insert(params, offset)

    local rows, query_err = db:query(query, params)
    db:release()

    if query_err then return nil, query_err end

    ops.decode_metadata(rows)
    return rows or {}
end

-- Batch form of get_edges: one page of the edges touching any of node_ids.
-- direction filters which endpoint must match (in/out/both); edge_type is an
-- optional filter; limit/offset page over a stable created_at, id order. The
-- caller dedups by edge id.
function reader.get_edges_batch(store_id: any, node_ids: any, opts: any)
    if type(node_ids) ~= "table" or #node_ids == 0 then return {} end
    local edge_opts = (type(opts) == "table" and opts or {}) :: kb10.EdgeQueryOptions
    local direction = edge_opts.direction or "both"
    local edge_type = edge_opts.edge_type
    local limit = edge_opts.limit or 10000
    local offset = edge_opts.offset or 0

    local db, err = ops.get_db()
    if err then return nil, err end

    local cols = "SELECT id, store_id, from_node_id, to_node_id, edge_type, weight, metadata, created_at FROM kb10_edges WHERE store_id = $1 AND "
    local params: { any } = { store_id }
    local function append_ids()
        for _, id in ipairs(node_ids :: { any }) do params[#params + 1] = id end
    end

    local query: string
    local idx: number
    if direction == "out" then
        query = cols .. "from_node_id IN (" .. ops.placeholders(#node_ids, 2) .. ")"
        append_ids()
        idx = 1 + #node_ids
    elseif direction == "in" then
        query = cols .. "to_node_id IN (" .. ops.placeholders(#node_ids, 2) .. ")"
        append_ids()
        idx = 1 + #node_ids
    else
        query = cols .. "(from_node_id IN (" .. ops.placeholders(#node_ids, 2) .. ") OR to_node_id IN (" .. ops.placeholders(#node_ids, 2 + #node_ids) .. "))"
        append_ids()
        append_ids()
        idx = 1 + 2 * #node_ids
    end

    if edge_type and edge_type ~= "" then
        idx = idx + 1
        query = query .. " AND edge_type = $" .. idx
        params[#params + 1] = edge_type
    end

    query = query .. " ORDER BY created_at ASC, id ASC LIMIT $" .. (idx + 1) .. " OFFSET $" .. (idx + 2)
    params[#params + 1] = limit
    params[#params + 1] = offset

    local rows, query_err = db:query(query, params)
    db:release()

    if query_err then return nil, query_err end
    ops.decode_metadata(rows)
    return rows or {}
end

-- Breadth-first traversal from start_node_id up to opts.depth hops, holding at most
-- opts.limit nodes. Edges are visited in created_at, id order so the kept node set
-- is deterministic; only edges whose both endpoints are kept are returned.
-- truncated reports that reachable nodes within the depth were left out.
function reader.graph_traverse(store_id: any, start_node_id: any, opts: any)
    local graph_opts = (type(opts) == "table" and opts or {}) :: kb10.GraphTraverseOptions
    local max_depth = graph_opts.depth or 2
    local limit = graph_opts.limit or 100

    local db, err = ops.get_db()
    if err then return nil, err end

    local node_set: { [string]: boolean } = { [tostring(start_node_id)] = true }
    local node_ids: { string } = { tostring(start_node_id) }
    local edge_set: { [string]: boolean } = {}
    local collected_edges: { any } = {}
    local truncated = false
    local frontier: { string } = { tostring(start_node_id) }

    for _ = 1, max_depth do
        if #frontier == 0 or truncated then break end
        local params: { any } = { store_id }
        for _, nid in ipairs(frontier) do params[#params + 1] = nid end
        for _, nid in ipairs(frontier) do params[#params + 1] = nid end
        local edges, edge_err = db:query(
            "SELECT id, store_id, from_node_id, to_node_id, edge_type, weight, metadata, created_at FROM kb10_edges WHERE store_id = $1 AND (from_node_id IN (" ..
            ops.placeholders(#frontier, 2) .. ") OR to_node_id IN (" .. ops.placeholders(#frontier, 2 + #frontier) .. ")) ORDER BY created_at ASC, id ASC",
            params
        )
        if edge_err then
            db:release()
            return nil, edge_err
        end
        ops.decode_metadata(edges)

        local next_frontier: { string } = {}
        for _, edge in ipairs(edges or {}) do
            local edge_id = tostring(edge.id)
            if not edge_set[edge_id] then
                local kept = true
                for _, endpoint in ipairs({ tostring(edge.from_node_id), tostring(edge.to_node_id) }) do
                    if not node_set[endpoint] then
                        if #node_ids < limit then
                            node_set[endpoint] = true
                            node_ids[#node_ids + 1] = endpoint
                            next_frontier[#next_frontier + 1] = endpoint
                        else
                            truncated = true
                            kept = false
                        end
                    end
                end
                if kept then
                    edge_set[edge_id] = true
                    collected_edges[#collected_edges + 1] = edge
                end
            end
        end
        frontier = next_frontier
    end

    local params: { any } = { store_id }
    for _, nid in ipairs(node_ids) do params[#params + 1] = nid end
    local node_rows, node_err = db:query(
        "SELECT id, store_id, parent_id, node_type, content, content_type, metadata, contextual_prefix_chunks, contextual_prefix_total_chunks, created_at FROM kb10_nodes WHERE store_id = $1 AND id IN (" ..
        ops.placeholders(#node_ids, 2) .. ")",
        params
    )
    db:release()
    if node_err then return nil, node_err end
    decode_node_rows((node_rows or {}) :: {StoredNode})

    return { nodes = node_rows or {}, edges = collected_edges, truncated = truncated }
end

function reader.find_by_external_id(store_id: any, external_source: any, external_id: any)
    if not store_id or not external_id then
        return nil, errors.new({ message = "store_id and external_id are required", kind = errors.INVALID })
    end
    local db, err = ops.get_db()
    if err then return nil, err end

    local db_type, type_err = ops.get_db_type(db)
    if type_err then db:release(); return nil, type_err end
    local rows, query_err = ops.find_source_nodes_tx(db, db_type, store_id, external_source, external_id)
    db:release()

    if query_err then return nil, query_err end
    if not rows then return {}, nil end

    decode_node_rows(rows :: {StoredNode})
    return rows, nil
end

-- One bounded indexed read for the source-document materialization outcomes
-- that Activity requests for a single KB. Callers supply only immutable
-- publication receipts; missing rows deliberately remain unknown.
function reader.publication_outcomes(store_id: any, refs: any)
    if type(store_id) ~= "string" or type(refs) ~= "table" or #refs == 0 or #refs > 100 then
        return nil, errors.new({kind=errors.INVALID,message="store and 1..100 publication references are required"})
    end
    -- Validate before borrowing a connection so every early failure has a
    -- single ownership path and cannot strand a pooled handle.
    for _,ref in ipairs(refs) do
        if type(ref) ~= "table" or type(ref.external_id) ~= "string" or type(ref.external_id) == ""
            or type(ref.publication_id) ~= "string" or type(ref.publication_id) == "" then
            return nil,errors.new({kind=errors.INVALID,message="invalid publication reference"})
        end
    end
    local db,err=ops.get_db()
    if err then return nil,err end
    local dialect,type_err=ops.get_db_type(db)
    if type_err then db:release();return nil,type_err end
    local root_key=ops.source_root_key(dialect,"n.")
    local publication=dialect == sql.type.POSTGRES and "n.metadata->>'upload_publication_id'" or "json_extract(n.metadata, '$.upload_publication_id')"
    local status=dialect == sql.type.POSTGRES and "n.metadata->>'status'" or "json_extract(n.metadata, '$.status')"
    local failure=dialect == sql.type.POSTGRES and "n.metadata->>'error'" or "json_extract(n.metadata, '$.error')"
    local params: {any}={}
    local requested: {string}={}
    for _,ref in ipairs(refs) do
        params[#params+1]=ref.external_id;params[#params+1]=ref.publication_id
        requested[#requested+1]="($" .. tostring(#params-1) .. ",$" .. tostring(#params) .. ")"
    end
    -- SQLite binds named placeholders in the order in which they first appear.
    -- The requested receipts occur before the store parameter in both queries.
    params[#params+1]=store_id
    local store_parameter="$" .. tostring(#params)
    local values="WITH requested(external_id,publication_id) AS (VALUES " .. table.concat(requested,",") .. ")"
    local root="n." .. ops.SOURCE_BOUND .. " AND " .. root_key .. " = "
        .. ops.source_root_tuple(dialect,store_parameter .. ", '', 'knowledge.kb', r.external_id")
    local query
    if dialect == sql.type.POSTGRES then
        -- The source-root key is unique. A lateral probe makes PostgreSQL use
        -- that exact index once per bounded receipt instead of considering a
        -- broad OR or a root-table scan for the VALUES list.
        query=values .. " SELECT n.external_id AS external_id,r.publication_id AS publication_id," .. status .. " AS status," .. failure .. " AS error"
            .. " FROM requested r CROSS JOIN LATERAL (SELECT * FROM kb10_nodes n WHERE " .. root
            .. " AND " .. publication .. " = r.publication_id LIMIT 1) n"
    else
        query=values .. " SELECT n.external_id AS external_id,r.publication_id AS publication_id," .. status .. " AS status," .. failure .. " AS error"
            .. " FROM requested r JOIN kb10_nodes n ON " .. root .. " AND " .. publication .. " = r.publication_id"
    end
    local rows,read_err=db:query(query,params)
    db:release()
    if read_err then return nil,read_err end
    return rows or {},nil
end

-- Load an existing source document root and its direct children (summary/chunks)
-- along with whether each child currently owns a stored vector, without moving
-- vector bytes over the wire. Used by selective chunk re-embedding.
function reader.get_document_reusable_children(store_id: string, external_source: string, external_id: string, source_thread_id: string?): (any?, error?)
    if type(store_id) ~= "string" or store_id == "" or type(external_id) ~= "string" or external_id == "" then
        return nil, nil
    end
    local binding = ops.source_binding(store_id, external_source, external_id, source_thread_id)
    if not binding then return nil, nil end
    local db, err = ops.get_db()
    if err or not db then return nil, err end
    local dialect, dt_err = ops.get_db_type(db)
    if dt_err then db:release(); return nil, dt_err end

    local store_rows, store_err = db:query("SELECT embedding_model FROM kb10_stores WHERE id = $1", { store_id })
    if store_err then db:release(); return nil, store_err end
    local store_embed_model = store_rows and store_rows[1] and store_rows[1].embedding_model or nil

    local root_rows, root_err = db:query("SELECT id, metadata FROM kb10_nodes WHERE " .. ops.SOURCE_BOUND ..
        " AND " .. ops.source_root_key(dialect) .. " = " ..
        ops.source_root_tuple(dialect, "$1, $2, $3, $4"),
        { store_id, binding.source_scope, binding.external_source, binding.external_id })
    if root_err then db:release(); return nil, errors.wrap(root_err, "failed to load existing source root") end
    if not root_rows or #root_rows == 0 then
        db:release()
        return nil, nil
    end
    ops.decode_metadata(root_rows)
    local root = root_rows[1]
    local root_id = tostring(root.id)

    local has_emb_sql = dialect == sql.type.POSTGRES
        and "EXISTS (SELECT 1 FROM kb10_embeddings e WHERE e.store_id = $1 AND e.node_id = n.id) AS has_embedding"
        or "CASE WHEN COALESCE(json_array_length(n.embedding_ids), 0) > 0 THEN 1 ELSE 0 END AS has_embedding"
    local child_rows, child_err = db:query([[SELECT n.id, n.node_type, n.content, n.metadata, ]] .. has_emb_sql .. [[
        FROM kb10_nodes n WHERE n.store_id = $1 AND n.parent_id = $2]], { store_id, root_id })
    db:release()
    if child_err then return nil, errors.wrap(child_err, "failed to load existing document children") end

    ops.decode_metadata(child_rows)
    local children = {}
    for _, row in ipairs(child_rows or {}) do
        local has_emb = row.has_embedding == true or tonumber(row.has_embedding) == 1
        children[#children + 1] = {
            id = tostring(row.id),
            node_type = tostring(row.node_type or ""),
            content = type(row.content) == "string" and row.content or "",
            metadata = type(row.metadata) == "table" and row.metadata or {},
            has_embedding = has_emb,
        }
    end
    return {
        root_id = root_id,
        root_metadata = type(root.metadata) == "table" and root.metadata or {},
        embedding_model = store_embed_model,
        children = children,
    }, nil
end

return reader
