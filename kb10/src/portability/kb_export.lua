-- kb10's kickside.contract:portable EXPORT adapter. kb10 owns its own data: this
-- streams the store row + every node, embedding, and edge of one KB into
-- <path>/data/*.jsonl. The component shell (impl_id + meta) is written by the
-- generic coordinator; this is only kb10's backing tables. Opened on the KB
-- component (component_id is bound into context by component.open).
--
-- Embeddings are carried VERBATIM (the "[f1,..,f512]" literal both pgvector and
-- sqlite-vec0 accept) so import never has to re-embed — no cost, no drift. There is
-- no reader primitive that returns the raw vector, so the four reads are direct,
-- read-only SELECTs against the dual-dialect db handle.

local fs = require("fs")
local json = require("json")
local sql = require("sql")
local ctx = require("ctx")
local ops = require("ops")
local pio = require("portable_io")

local M = {}

local function is_true(v: any): boolean
    return v == true or v == 1 or v == "1" or v == "t" or v == "true"
end

-- Decode a JSON-text column into a table in place (config/metadata/headings_json are
-- stored as JSON strings; we want nested values in the JSONL, not double-encoded strings).
local function decode_col(rows: any, col: string)
    for _, r in ipairs((rows or {}) :: { any }) do
        local rr: any = r
        if type(rr[col]) == "string" then
            local parsed, err = json.decode(rr[col] :: string)
            rr[col] = err and {} or parsed
        elseif rr[col] == nil then
            rr[col] = {}
        end
    end
end

local PAGE = 1000
-- Sorts before every real (canonical, lowercase) uuid, so it is the start cursor that
-- makes one keyset query form serve both the first page and every page after it.
local ZERO_UUID = "00000000-0000-0000-0000-000000000000"
local MAX_UUID = "ffffffff-ffff-ffff-ffff-ffffffffffff"

local function page_query(db: any, db_type: any, store_id: string, relation: string, key: string, columns: string): any
    local order = " ORDER BY " .. key
    local select_rows = "SELECT " .. columns .. " FROM " .. relation
    local query = select_rows .. " WHERE store_id = $1 AND " .. key .. " > $2" .. order .. " LIMIT $3"
    if db_type == sql.type.POSTGRES then
        -- Seek a composite range within one store before fetching wide rows.
        -- Separate store and cursor predicates can favor the global UUID index,
        -- even for a narrow key-only SELECT.
        local pair = "(store_id, " .. key .. ")"
        local keys = "SELECT " .. key .. " FROM " .. relation
            .. " WHERE " .. pair .. " > ($1::text, $2::uuid)"
            .. " AND " .. pair .. " <= ($1::text, '" .. MAX_UUID .. "'::uuid)"
            .. " ORDER BY store_id, " .. key .. " LIMIT $3"
        query = select_rows .. " WHERE store_id = $1 AND " .. key .. " = ANY(ARRAY(" .. keys .. "))" .. order
    end
    return function(cursor, limit)
        return db:query(query, { store_id, cursor, limit })
    end
end

-- Order folder rows strictly parent-first (roots before children, deterministic id
-- tie-break) so importers satisfy kb10_folders.parent_id FKs in a single pass.
local function sort_folders_parent_first(rows: { any }): { any }
    if #rows <= 1 then return rows end
    local by_id: { [string]: any } = {}
    local children: { [string]: { any } } = {}
    local roots: { any } = {}

    for _, row in ipairs(rows) do
        local id = tostring(row.id or "")
        if id ~= "" then by_id[id] = row end
    end
    for _, row in ipairs(rows) do
        local pid = (type(row.parent_id) == "string" and row.parent_id ~= "") and row.parent_id or nil
        if pid and by_id[pid] and pid ~= row.id then
            local list = children[pid]
            if not list then
                list = {}
                children[pid] = list
            end
            list[#list + 1] = row
        else
            roots[#roots + 1] = row
        end
    end

    local function by_id_asc(a: any, b: any): boolean
        return tostring(a.id or "") < tostring(b.id or "")
    end
    table.sort(roots, by_id_asc)
    for _, list in pairs(children) do table.sort(list, by_id_asc) end

    local ordered: { any } = {}
    local emitted: { [string]: boolean } = {}
    local queue: { any } = {}
    local head = 1
    for _, r in ipairs(roots) do queue[#queue + 1] = r end
    while head <= #queue do
        local cur = queue[head]
        head = head + 1
        local id = tostring(cur.id or "")
        if id ~= "" and not emitted[id] then
            emitted[id] = true
            ordered[#ordered + 1] = cur
            local kids = children[id]
            if kids then
                for _, child in ipairs(kids) do queue[#queue + 1] = child end
            end
        end
    end

    -- Defensive fallback: never drop rows even if corrupt cyclic parent links exist.
    if #ordered < #rows then
        local remaining: { any } = {}
        for _, row in ipairs(rows) do
            local id = tostring(row.id or "")
            if not emitted[id] then remaining[#remaining + 1] = row end
        end
        table.sort(remaining, by_id_asc)
        for _, row in ipairs(remaining) do ordered[#ordered + 1] = row end
    end
    return ordered
end

-- Stream a table to <path> as JSONL via KEYSET pagination: page_query(cursor, limit)
-- returns the next rows ordered by `cursor_field` (a stable unique key); the seek is
-- WHERE key > cursor, never OFFSET, so the whole export stays O(N) at any size -- a
-- million-row table never re-scans the pages already written. The empty/zero start
-- cursor sorts before every key. opts.decode_field JSON-decodes a column in place;
-- opts.bool_fields normalizes dialect boolean/0|1 values to Lua booleans;
-- opts.strip drops cursor-only columns before encoding. Returns (count, nil) | (nil, err).
local function write_paged(storage: any, path: string, query_fn: any, cursor_field: string, opts: any): (number?, string?)
    local options: any = type(opts) == "table" and opts or {}
    local parent_ok, parent_err = pio.ensure_parent(storage, path)
    if not parent_ok then return nil, tostring(parent_err) end
    local f, oerr = storage:open(path, "w")
    if not f then return nil, "open: " .. tostring(oerr) end
    local total = 0
    local cursor: any = ZERO_UUID
    while true do
        local rows, qerr = query_fn(cursor, PAGE)
        if qerr then
            f:close()
            return nil, "query: " .. tostring(qerr)
        end
        if type(rows) ~= "table" then break end
        local n = #(rows :: { any })
        if n == 0 then break end
        if options.decode_field then decode_col(rows, options.decode_field :: string) end
        -- advance the cursor before stripping (the cursor column may be strip-only).
        cursor = tostring(((rows :: { any })[n] :: any)[cursor_field])
        local lines = {}
        for _, r in ipairs(rows :: { any }) do
            local row: any = r
            if options.bool_fields then
                for _, k in ipairs(options.bool_fields :: { any }) do
                    row[k] = is_true(row[k])
                end
            end
            if options.strip then
                for _, k in ipairs(options.strip :: { any }) do row[k] = nil end
            end
            if options.source_bindings and row.node_type == "document" and row.parent_id == nil then
                row.source_binding = {
                    source_scope = row.source_scope or json.null,
                    external_source = row.external_source,
                    external_id = row.external_id,
                }
                row.source_scope, row.external_source, row.external_id = nil, nil, nil
            end
            lines[#lines + 1] = json.encode(row)
        end
        f:write(table.concat(lines, "\n") .. "\n")
        total = total + n
        if n < PAGE then break end
    end
    f:close()
    return total
end

local function read_all_paged(query_fn: any, cursor_field: string): ({ any }?, string?)
    local all: { any } = {}
    local cursor: any = ZERO_UUID
    while true do
        local rows, qerr = query_fn(cursor, PAGE)
        if qerr then return nil, tostring(qerr) end
        if type(rows) ~= "table" then break end
        local n = #(rows :: { any })
        if n == 0 then break end
        cursor = tostring(((rows :: { any })[n] :: any)[cursor_field])
        for _, r in ipairs(rows :: { any }) do
            all[#all + 1] = r
        end
        if n < PAGE then break end
    end
    return all, nil
end

local function impl(args: any): any
    local component_id = ctx.get("component_id")
    if type(component_id) ~= "string" or component_id == "" then
        return { success = false, error = "no component_id in context" }
    end
    local storage_id = type(args) == "table" and (args :: any).storage_id or nil
    local path = type(args) == "table" and (args :: any).path or nil
    if type(storage_id) ~= "string" or type(path) ~= "string" then
        return { success = false, error = "storage_id and path are required" }
    end

    local storage, ferr = fs.get(storage_id :: string)
    if not storage then return { success = false, error = "storage: " .. tostring(ferr) } end

    local db, derr = ops.get_db()
    if not db then return { success = false, error = "db: " .. tostring(derr) } end
    local db_type = ops.get_db_type(db)

    -- Vectors are embedding-model-specific: a bundle carried to a machine running a
    -- different model can't reuse them, and they are the bulk of the bytes (a 36k-node
    -- KB is ~250MB of vector text). EXCLUDED by default -- the target regenerates them
    -- from node content. Opt in with include_embeddings for a same-model transfer.
    local include_embeddings = type(args) == "table" and (args :: any).include_embeddings == true
    local base = path .. "/data/"
    local function done(msg: string): any
        db:release()
        return { success = false, error = msg }
    end

    local dir_ok, dir_err = pio.ensure_dir(storage, path .. "/data")
    if not dir_ok then return done(tostring(dir_err)) end

    -- store: one row.
    local store_rows = db:query(
        "SELECT id, component_id, embedding_model, config, kb_type, enrichment_agent_id, auto_summary, auto_description FROM kb10_stores WHERE component_id = $1",
        { component_id })
    decode_col(store_rows, "config")
    local sok, serr = pio.write_jsonl(storage, base .. "store.jsonl", store_rows)
    if not sok then return done("write store: " .. tostring(serr)) end

    -- nodes / edges (+ optional embeddings): keyset-paged, never the whole table in
    -- memory and never re-scanning prior pages. Nodes seek by id (uuid v7, so id order
    -- is insert order -> a parent precedes its children; import's deferred pass covers
    -- any rare inversion).
    local node_count, nerr = write_paged(storage, base .. "nodes.jsonl",
        page_query(db, db_type, component_id, "kb10_nodes", "id",
            "id, parent_id, node_type, content, content_type, metadata, source_scope, external_source, external_id"),
        "id", { decode_field = "metadata", source_bindings = true })
    if not node_count then return done("write nodes: " .. tostring(nerr)) end

    local emb_count = 0
    if include_embeddings then
        -- One embedding per node (UNIQUE node_id), so node_id is a stable seek key.
        local emb_cols = (db_type == sql.type.SQLITE)
            and "node_id, node_type, parent_id, vec_to_json(embedding) AS embedding"
            or  "node_id, node_type, parent_id, embedding::text AS embedding"
        local c, eerr = write_paged(storage, base .. "embeddings.jsonl",
            page_query(db, db_type, component_id, "kb10_embeddings", "node_id", emb_cols), "node_id", {})
        if not c then return done("write embeddings: " .. tostring(eerr)) end
        emb_count = c
    else
        -- An empty part keeps the manifest shape; import reads zero rows and re-embeds later.
        local ok, eerr = pio.write_jsonl(storage, base .. "embeddings.jsonl", {})
        if not ok then return done("write embeddings (empty): " .. tostring(eerr)) end
    end

    -- Edges seek by id (carried only as the cursor; import keys edges off node ids).
    local edge_count, gerr = write_paged(storage, base .. "edges.jsonl",
        page_query(db, db_type, component_id, "kb10_edges", "id",
            "id, from_node_id, to_node_id, edge_type, weight, metadata"),
        "id", { decode_field = "metadata", strip = { "id" } })
    if not edge_count then return done("write edges: " .. tostring(gerr)) end

    -- Library folders: exported strictly parent-first so parent folders always precede
    -- children when importing under foreign-key enforcement.
    local folder_rows, fqerr = read_all_paged(
        page_query(db, db_type, component_id, "kb10_folders", "id",
            "id, parent_id, name, created_by, CAST(created_at AS TEXT) AS created_at, CAST(updated_at AS TEXT) AS updated_at"),
        "id")
    if not folder_rows then return done("query folders: " .. tostring(fqerr)) end
    local ordered_folders = sort_folders_parent_first(folder_rows)
    local fok, fwerr = pio.write_jsonl(storage, base .. "folders.jsonl", ordered_folders)
    if not fok then return done("write folders: " .. tostring(fwerr)) end
    local folder_count = #ordered_folders

    -- Document organization (folder placement, templates, Trash, last-editor).
    local org_count, oerr = write_paged(storage, base .. "document_org.jsonl",
        page_query(db, db_type, component_id, "kb10_document_org", "node_id",
            "node_id, folder_id, is_template, CAST(trashed_at AS TEXT) AS trashed_at, trashed_by, last_editor_id, last_editor_name, last_editor_kind, CAST(updated_at AS TEXT) AS updated_at"),
        "node_id", { bool_fields = { "is_template" } })
    if not org_count then return done("write document_org: " .. tostring(oerr)) end

    -- Immutable per-document version history.
    local version_count, verr = write_paged(storage, base .. "document_versions.jsonl",
        page_query(db, db_type, component_id, "kb10_document_versions", "id",
            "id, node_id, version, title, content, content_type, content_sha256, author_kind, actor_id, external_version, base_version, metadata, CAST(created_at AS TEXT) AS created_at"),
        "id", { decode_field = "metadata", strip = { "id" } })
    if not version_count then return done("write document_versions: " .. tostring(verr)) end

    -- Collaborator edit suggestions and document comments.
    local suggestion_count, sgerr = write_paged(storage, base .. "document_suggestions.jsonl",
        page_query(db, db_type, component_id, "kb10_document_suggestions", "id",
            "id, node_id, author_id, author_name, author_kind, summary, base_version, proposed_content, status, resolved_by, CAST(resolved_at AS TEXT) AS resolved_at, CAST(created_at AS TEXT) AS created_at"),
        "id", { strip = { "id" } })
    if not suggestion_count then return done("write document_suggestions: " .. tostring(sgerr)) end

    local comment_count, cmerr = write_paged(storage, base .. "document_comments.jsonl",
        page_query(db, db_type, component_id, "kb10_document_comments", "id",
            "id, node_id, author_id, author_name, author_kind, body, anchor_quote, resolved, resolved_by, CAST(resolved_at AS TEXT) AS resolved_at, CAST(created_at AS TEXT) AS created_at"),
        "id", { bool_fields = { "resolved" }, strip = { "id" } })
    if not comment_count then return done("write document_comments: " .. tostring(cmerr)) end

    -- Wiki page hierarchy/presentation and section-level explicit wiki links.
    local wiki_page_count, wperr = write_paged(storage, base .. "wiki_pages.jsonl",
        page_query(db, db_type, component_id, "kb10_wiki_pages", "node_id",
            "node_id, parent_page_id, position, icon, is_home, pinned, headings_json, CAST(updated_at AS TEXT) AS updated_at"),
        "node_id", { decode_field = "headings_json", bool_fields = { "is_home", "pinned" } })
    if not wiki_page_count then return done("write wiki_pages: " .. tostring(wperr)) end

    local wiki_link_count, wlerr = write_paged(storage, base .. "wiki_links.jsonl",
        page_query(db, db_type, component_id, "kb10_wiki_links", "id",
            "id, from_node_id, from_section_slug, from_section_title, to_node_id, to_section_slug, to_section_title, link_text, context_snippet, CAST(created_at AS TEXT) AS created_at"),
        "id", { strip = { "id" } })
    if not wiki_link_count then return done("write wiki_links: " .. tostring(wlerr)) end

    db:release()

    return {
        success = true,
        manifest = {
            files = {
                "data/store.jsonl",
                "data/nodes.jsonl",
                "data/embeddings.jsonl",
                "data/edges.jsonl",
                "data/folders.jsonl",
                "data/document_org.jsonl",
                "data/document_versions.jsonl",
                "data/document_suggestions.jsonl",
                "data/document_comments.jsonl",
                "data/wiki_pages.jsonl",
                "data/wiki_links.jsonl",
            },
            counts = {
                nodes = node_count,
                embeddings = emb_count,
                edges = edge_count,
                folders = folder_count,
                document_org = org_count,
                document_versions = version_count,
                document_suggestions = suggestion_count,
                document_comments = comment_count,
                wiki_pages = wiki_page_count,
                wiki_links = wiki_link_count,
            },
        },
    }
end

function M.handler(args: any): any
    local ok, res = pcall(impl, args)
    if not ok then return { success = false, error = "export crashed: " .. tostring(res) } end
    return res
end

return M
