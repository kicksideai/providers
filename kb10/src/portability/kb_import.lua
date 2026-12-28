-- kb10's kickside.contract:portable IMPORT_INTO adapter. The coordinator has
-- already registered the new KB component (component_id is in context); this
-- replays <path>/data/*.jsonl into that store, remapping the internal id graph:
-- a fresh uuid per node, with parent_id, edge endpoints, and embedding node refs
-- all rewritten through that map. Calls the persist layer directly so the
-- materializer/source-lineage guards on the kb_store binding don't reject a
-- faithful reconstruction.

local fs = require("fs")
local uuid = require("uuid")
local ctx = require("ctx")
local sql = require("sql")
local json = require("json")
local time = require("time")
local hash = require("hash")
local store_lib = require("store")
local ops = require("ops")
local pio = require("portable_io")

local M = {}

local VALID_ORG_EDITOR_KINDS: { [string]: boolean } = {
    human = true, agent = true, import = true, system = true,
}
local VALID_VERSION_AUTHOR_KINDS: { [string]: boolean } = {
    human = true, agent = true, import = true, restore = true, seed = true,
}
local VALID_SUGGESTION_AUTHOR_KINDS: { [string]: boolean } = {
    human = true, agent = true, import = true, system = true,
}
local VALID_SUGGESTION_STATUSES: { [string]: boolean } = {
    pending = true, accepted = true, declined = true,
}
local VALID_COMMENT_AUTHOR_KINDS: { [string]: boolean } = {
    human = true, agent = true, system = true,
}

-- Vectors travel as either a JSON array or the "[f1,..]" literal; normalize to a
-- Lua number array for insert_embedding.
local function parse_vector(v: any): { number }
    if type(v) == "table" then return v :: { number } end
    local out: { number } = {}
    if type(v) == "string" then
        for num in string.gmatch(v :: string, "[-0-9.eE+]+") do
            local n = tonumber(num)
            if n then out[#out + 1] = n end
        end
    end
    return out
end

local function is_true(v: any): boolean
    return v == true or v == 1 or v == "1" or v == "t" or v == "true"
end

local function bool_param(db_type: any, v: any): any
    local b = is_true(v)
    if db_type == sql.type.POSTGRES then return b end
    return b and 1 or 0
end

local function null_or_str(v: any): any
    if type(v) == "string" and v ~= "" then return v end
    return sql.as.null()
end

local function null_or_int(v: any): any
    local n = math.tointeger(v)
    if n == nil then
        local num = tonumber(v)
        if num ~= nil then n = math.floor(num) end
    end
    if n ~= nil then return n end
    return sql.as.null()
end

local function ts_or_now(v: any, fallback: string): string
    if type(v) == "string" and v ~= "" then return v end
    return fallback
end

local function json_object_str(v: any): string
    if type(v) == "string" and v ~= "" then return v end
    if type(v) == "table" then
        if next(v :: table) == nil then return "{}" end
        local enc, err = json.encode(v)
        if not err and type(enc) == "string" and enc ~= "" then
            if enc == "[]" then return "{}" end
            return enc
        end
    end
    return "{}"
end

local function json_array_str(v: any): string
    if type(v) == "string" and v ~= "" then return v end
    if type(v) == "table" then
        if #(v :: { any }) == 0 then return "[]" end
        local enc, err = json.encode(v)
        if not err and type(enc) == "string" and enc ~= "" then
            if enc == "{}" then return "[]" end
            return enc
        end
    end
    return "[]"
end

-- Rewrite internal [[node:<old_uuid>...]] wiki links to the remapped node IDs so
-- subsequent edits/re-syncs on the imported store keep section links intact.
local function rewrite_wiki_node_refs(content: any, node_map: { [string]: string }): (any, boolean)
    if type(content) ~= "string" or not string.find(content :: string, "[[node:", 1, true) then
        return content, false
    end
    local changed = false
    local rewritten = string.gsub(content :: string, "(%[%[node:)([0-9a-fA-F%-]+)([#|%]])", function(prefix: string, ref_id: string, suffix: string)
        local mapped = node_map[ref_id] or node_map[string.lower(ref_id)]
        if mapped then
            changed = true
            return prefix .. mapped .. suffix
        end
        return prefix .. ref_id .. suffix
    end)
    return rewritten, changed
end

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

-- Import optional extension tables (folders, document_org, document_versions,
-- document_suggestions, document_comments, wiki_pages, wiki_links) inside one
-- transaction. Missing JSONL files in older KXB1 archives are a no-op (pio.scan_jsonl
-- treats NOT_FOUND as zero rows).
local function import_extension_tables(
    storage: any,
    base: string,
    component_id: string,
    node_map: { [string]: string }
): ({ [string]: string }?, string?)
    local raw_folders: { any } = {}
    local _, folder_scan_err = pio.scan_jsonl(storage, base .. "folders.jsonl", function(f: any)
        if type(f.id) ~= "string" or f.id == "" or type(f.name) ~= "string" or f.name == "" then return end
        raw_folders[#raw_folders + 1] = f
    end)
    if folder_scan_err then return nil, "read folders.jsonl: " .. tostring(folder_scan_err) end

    local folder_map: { [string]: string } = {}
    local ordered_folders = sort_folders_parent_first(raw_folders)
    for _, f in ipairs(ordered_folders) do
        folder_map[f.id :: string] = uuid.v7()
    end

    local db, derr = ops.get_db()
    if derr or not db then return nil, "db: " .. tostring(derr) end
    local db_type, dt_err = ops.get_db_type(db)
    if dt_err then db:release(); return nil, "db_type: " .. tostring(dt_err) end
    local tx, tx_err = db:begin()
    if tx_err or not tx then db:release(); return nil, "begin tx: " .. tostring(tx_err) end

    local function abort(msg: string): (nil, string)
        tx:rollback()
        db:release()
        return nil, msg
    end

    local now_ts = time.now():utc():format(time.RFC3339)

    -- 1. kb10_folders (parent-first, breaking any malformed cycle defensively)
    local inserted_folders: { [string]: boolean } = {}
    for _, f in ipairs(ordered_folders) do
        local old_id = f.id :: string
        local new_id = folder_map[old_id]
        local mapped_parent: any = sql.as.null()
        if type(f.parent_id) == "string" and f.parent_id ~= "" and inserted_folders[f.parent_id] then
            mapped_parent = folder_map[f.parent_id]
        end
        local _, err = tx:execute([[
            INSERT INTO kb10_folders (id, store_id, parent_id, name, created_by, created_at, updated_at)
            VALUES ($1, $2, $3, $4, $5, $6, $7)
        ]], {
            new_id,
            component_id,
            mapped_parent,
            f.name,
            null_or_str(f.created_by),
            ts_or_now(f.created_at, now_ts),
            ts_or_now(f.updated_at, now_ts),
        })
        if err then return abort("import folders: " .. tostring(err)) end
        inserted_folders[old_id] = true
    end

    -- 2. kb10_document_org
    local _, org_err = pio.scan_jsonl(storage, base .. "document_org.jsonl", function(o: any)
        local nid = type(o.node_id) == "string" and node_map[o.node_id] or nil
        if not nid then return end
        local fid = (type(o.folder_id) == "string" and o.folder_id ~= "") and folder_map[o.folder_id] or nil
        local kind = (type(o.last_editor_kind) == "string" and VALID_ORG_EDITOR_KINDS[o.last_editor_kind])
            and o.last_editor_kind or "human"
        local _, err = tx:execute([[
            INSERT INTO kb10_document_org
                (store_id, node_id, folder_id, is_template, trashed_at, trashed_by,
                 last_editor_id, last_editor_name, last_editor_kind, updated_at)
            VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
            ON CONFLICT (store_id, node_id) DO UPDATE SET
                folder_id = EXCLUDED.folder_id,
                is_template = EXCLUDED.is_template,
                trashed_at = EXCLUDED.trashed_at,
                trashed_by = EXCLUDED.trashed_by,
                last_editor_id = EXCLUDED.last_editor_id,
                last_editor_name = EXCLUDED.last_editor_name,
                last_editor_kind = EXCLUDED.last_editor_kind,
                updated_at = EXCLUDED.updated_at
        ]], {
            component_id,
            nid,
            null_or_str(fid),
            bool_param(db_type, o.is_template),
            null_or_str(o.trashed_at),
            null_or_str(o.trashed_by),
            null_or_str(o.last_editor_id),
            null_or_str(o.last_editor_name),
            kind,
            ts_or_now(o.updated_at, now_ts),
        })
        if err then return nil, err end
    end)
    if org_err then return abort("import document_org: " .. tostring(org_err)) end

    -- 3. kb10_document_versions
    local ver_meta_expr = db_type == sql.type.POSTGRES and "$13::jsonb" or "$13"
    local ver_sql = [[
        INSERT INTO kb10_document_versions
            (id, store_id, node_id, version, title, content, content_type, content_sha256,
             author_kind, actor_id, external_version, base_version, metadata, created_at)
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, ]] .. ver_meta_expr .. [[, $14)
        ON CONFLICT (store_id, node_id, version) DO NOTHING
    ]]
    local _, ver_err = pio.scan_jsonl(storage, base .. "document_versions.jsonl", function(v: any)
        local nid = type(v.node_id) == "string" and node_map[v.node_id] or nil
        if not nid then return end
        local version = math.tointeger(v.version) or math.floor(tonumber(v.version) or 0)
        if version < 1 then return end
        local raw_content = type(v.content) == "string" and v.content or ""
        local content, content_changed = rewrite_wiki_node_refs(raw_content, node_map)
        local sha = type(v.content_sha256) == "string" and v.content_sha256 or ""
        if content_changed or sha == "" then
            local digest = hash.sha256(content :: string)
            if type(digest) == "string" and digest ~= "" then sha = digest end
        end
        local author_kind = (type(v.author_kind) == "string" and VALID_VERSION_AUTHOR_KINDS[v.author_kind])
            and v.author_kind or "human"
        local content_type = (type(v.content_type) == "string" and v.content_type ~= "")
            and v.content_type or "text/markdown"
        local _, err = tx:execute(ver_sql, {
            uuid.v7(),
            component_id,
            nid,
            version,
            tostring(v.title or ""),
            content,
            content_type,
            sha,
            author_kind,
            null_or_str(v.actor_id),
            null_or_str(v.external_version),
            null_or_int(v.base_version),
            json_object_str(v.metadata),
            ts_or_now(v.created_at, now_ts),
        })
        if err then return nil, err end
    end)
    if ver_err then return abort("import document_versions: " .. tostring(ver_err)) end

    -- 4. kb10_document_suggestions
    local _, sug_err = pio.scan_jsonl(storage, base .. "document_suggestions.jsonl", function(s: any)
        local nid = type(s.node_id) == "string" and node_map[s.node_id] or nil
        if not nid or type(s.proposed_content) ~= "string" then return end
        local author_kind = (type(s.author_kind) == "string" and VALID_SUGGESTION_AUTHOR_KINDS[s.author_kind])
            and s.author_kind or "agent"
        local status = (type(s.status) == "string" and VALID_SUGGESTION_STATUSES[s.status])
            and s.status or "pending"
        local base_version = math.floor(tonumber(s.base_version) or 0)
        if base_version < 0 then base_version = 0 end
        local proposed_content = rewrite_wiki_node_refs(s.proposed_content, node_map)
        local _, err = tx:execute([[
            INSERT INTO kb10_document_suggestions
                (id, store_id, node_id, author_id, author_name, author_kind, summary,
                 base_version, proposed_content, status, resolved_by, resolved_at, created_at)
            VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13)
        ]], {
            uuid.v7(),
            component_id,
            nid,
            null_or_str(s.author_id),
            (type(s.author_name) == "string" and s.author_name ~= "") and s.author_name or "Agent",
            author_kind,
            tostring(s.summary or ""),
            base_version,
            proposed_content,
            status,
            null_or_str(s.resolved_by),
            null_or_str(s.resolved_at),
            ts_or_now(s.created_at, now_ts),
        })
        if err then return nil, err end
    end)
    if sug_err then return abort("import document_suggestions: " .. tostring(sug_err)) end

    -- 5. kb10_document_comments
    local _, com_err = pio.scan_jsonl(storage, base .. "document_comments.jsonl", function(c: any)
        local nid = type(c.node_id) == "string" and node_map[c.node_id] or nil
        if not nid or type(c.body) ~= "string" then return end
        local author_kind = (type(c.author_kind) == "string" and VALID_COMMENT_AUTHOR_KINDS[c.author_kind])
            and c.author_kind or "human"
        local _, err = tx:execute([[
            INSERT INTO kb10_document_comments
                (id, store_id, node_id, author_id, author_name, author_kind, body,
                 anchor_quote, resolved, resolved_by, resolved_at, created_at)
            VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12)
        ]], {
            uuid.v7(),
            component_id,
            nid,
            null_or_str(c.author_id),
            (type(c.author_name) == "string" and c.author_name ~= "") and c.author_name or "Member",
            author_kind,
            c.body,
            null_or_str(c.anchor_quote),
            bool_param(db_type, c.resolved),
            null_or_str(c.resolved_by),
            null_or_str(c.resolved_at),
            ts_or_now(c.created_at, now_ts),
        })
        if err then return nil, err end
    end)
    if com_err then return abort("import document_comments: " .. tostring(com_err)) end

    -- 6. kb10_wiki_pages
    local headings_expr = db_type == sql.type.POSTGRES and "$8::jsonb" or "$8"
    local wiki_page_sql = [[
        INSERT INTO kb10_wiki_pages
            (store_id, node_id, parent_page_id, position, icon, is_home, pinned, headings_json, updated_at)
        VALUES ($1, $2, $3, $4, $5, $6, $7, ]] .. headings_expr .. [[, $9)
        ON CONFLICT (store_id, node_id) DO UPDATE SET
            parent_page_id = EXCLUDED.parent_page_id,
            position = EXCLUDED.position,
            icon = EXCLUDED.icon,
            is_home = EXCLUDED.is_home,
            pinned = EXCLUDED.pinned,
            headings_json = EXCLUDED.headings_json,
            updated_at = EXCLUDED.updated_at
    ]]
    local home_seen = false
    local _, wp_err = pio.scan_jsonl(storage, base .. "wiki_pages.jsonl", function(p: any)
        local nid = type(p.node_id) == "string" and node_map[p.node_id] or nil
        if not nid then return end
        local parent_nid = (type(p.parent_page_id) == "string" and p.parent_page_id ~= "")
            and node_map[p.parent_page_id] or nil
        if parent_nid == nid then parent_nid = nil end
        local is_home = is_true(p.is_home)
        if is_home then
            if home_seen then
                is_home = false
            else
                home_seen = true
                parent_nid = nil
            end
        end
        local position = math.floor(tonumber(p.position) or 0)
        local _, err = tx:execute(wiki_page_sql, {
            component_id,
            nid,
            null_or_str(parent_nid),
            position,
            tostring(p.icon or ""),
            bool_param(db_type, is_home),
            bool_param(db_type, p.pinned),
            json_array_str(p.headings_json),
            ts_or_now(p.updated_at, now_ts),
        })
        if err then return nil, err end
    end)
    if wp_err then return abort("import wiki_pages: " .. tostring(wp_err)) end

    -- 7. kb10_wiki_links
    local _, wl_err = pio.scan_jsonl(storage, base .. "wiki_links.jsonl", function(l: any)
        local from_id = type(l.from_node_id) == "string" and node_map[l.from_node_id] or nil
        local to_id = type(l.to_node_id) == "string" and node_map[l.to_node_id] or nil
        if not from_id or not to_id then return end
        local _, err = tx:execute([[
            INSERT INTO kb10_wiki_links
                (id, store_id, from_node_id, from_section_slug, from_section_title,
                 to_node_id, to_section_slug, to_section_title, link_text, context_snippet, created_at)
            VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)
        ]], {
            uuid.v7(),
            component_id,
            from_id,
            tostring(l.from_section_slug or ""),
            tostring(l.from_section_title or ""),
            to_id,
            tostring(l.to_section_slug or ""),
            tostring(l.to_section_title or ""),
            tostring(l.link_text or ""),
            tostring(l.context_snippet or ""),
            ts_or_now(l.created_at, now_ts),
        })
        if err then return nil, err end
    end)
    if wl_err then return abort("import wiki_links: " .. tostring(wl_err)) end

    local _, commit_err = tx:commit()
    if commit_err then return abort("commit extension tables: " .. tostring(commit_err)) end
    db:release()
    return folder_map, nil
end

function M.handler(args: any): any
    local component_id = ctx.get("component_id")
    if type(component_id) ~= "string" or component_id == "" then
        return { success = false, error = "no component_id in context" }
    end
    local storage_id = type(args) == "table" and (args :: any).storage_id or nil
    local path = type(args) == "table" and (args :: any).path or nil
    if type(storage_id) ~= "string" or type(path) ~= "string" then
        return { success = false, error = "storage_id and path are required" }
    end
    local id_map: any = type(args) == "table" and (args :: any).id_map or {}
    if type(id_map) ~= "table" then id_map = {} end

    local storage, ferr = fs.get(storage_id :: string)
    if not storage then return { success = false, error = "storage: " .. tostring(ferr) } end

    local base = (path :: string) .. "/data/"
    local store_rows, store_read_err = pio.read_jsonl(storage, base .. "store.jsonl")
    if store_read_err then return { success = false, error = "read store.jsonl: " .. tostring(store_read_err) } end
    if type(store_rows) ~= "table" then return { success = false, error = "missing store.jsonl" } end

    local store = store_rows[1]
    if type(store) ~= "table" then return { success = false, error = "missing store.jsonl" } end

    -- 1. create the store under the NEW component id (is_graph=false: carry the
    --    exported root rather than auto-seeding a second one).
    local _, cerr = store_lib.create_store(component_id, (store :: any).embedding_model, (store :: any).config or {}, {
        kb_type = (store :: any).kb_type or "document",
        enrichment_agent_id = (store :: any).enrichment_agent_id or "",
        is_graph = false,
    })
    if cerr then return { success = false, error = "create_store: " .. tostring(cerr) } end

    -- create_store seeds only the structural columns; carry the KB's rollup
    -- descriptions across too (they are display state, not derived on import).
    if (store :: any).auto_summary ~= nil or (store :: any).auto_description ~= nil then
        store_lib.set_descriptions(component_id, (store :: any).auto_summary, (store :: any).auto_description)
    end

    local nodes_path = base .. "nodes.jsonl"

    -- Pass one remaps UUIDs and elects the bound root in legacy archives.
    local node_map: { [string]: string } = {}
    local legacy_roots, legacy_winners = {}, {}
    -- FK-disabled SQLite can accept earlier archive batches whose document
    -- has not arrived yet. The writer carries only their committed deltas.
    local referenced_documents, deferred_coverage = {}, {}
    local _, scan_err = pio.scan_jsonl(storage, nodes_path, function(n: table)
        if type(n.id) ~= "string" then return end
        local id = n.id :: string
        if n.node_type == "chunk" and type(n.parent_id) == "string" and not node_map[n.parent_id] then
            referenced_documents[n.parent_id] = true
        end
        node_map[id] = uuid.v7()
        if referenced_documents[id] and n.node_type == "document" and
                (type(n.metadata) ~= "table" or n.metadata.status ~= "failed") then
            deferred_coverage[node_map[id]] = {prefixed = 0, total = 0}
        end
        referenced_documents[id] = nil
        if n.node_type ~= "document" or n.parent_id ~= nil or n.source_binding ~= nil then return end
        local binding, exact = ops.legacy_source_binding(store.component_id or store.id, n.metadata)
        if not binding then return end
        local scope, source, external_id = binding.source_scope, binding.external_source, binding.external_id
        legacy_roots[scope] = legacy_roots[scope] or {}
        local sources = legacy_roots[scope]
        sources[source] = sources[source] or {}
        local roots = sources[source]
        local prior = roots[external_id]
        if prior and ((prior.exact and not exact) or (prior.exact == exact and prior.id <= id)) then return end
        if prior then legacy_winners[prior.id] = nil end
        roots[external_id] = {id = id, exact = exact}
        legacy_winners[id] = true
    end)
    if scan_err then return { success = false, error = "read nodes.jsonl: " .. tostring(scan_err) } end
    legacy_roots, referenced_documents = nil, nil

    -- Preserve archive order and the existing physical INSERT groups. Even
    -- explicit UUIDs with forward links may depend on a statement's FK boundary.
    local BATCH = 500
    local function build(n: table)
        local content = n.content
        local metadata = n.metadata or {}
        if n.node_type == "document" then
            local rewritten, changed = rewrite_wiki_node_refs(content, node_map)
            if changed then
                content = rewritten
                if type(metadata) == "table" and metadata.content_hash ~= nil then
                    local digest = hash.sha256(content :: string)
                    if type(digest) == "string" and digest ~= "" then
                        metadata.content_hash = digest
                    end
                end
            end
        end
        return {
            id = node_map[(n.id :: string)],
            parent_id = (type(n.parent_id) == "string") and node_map[n.parent_id] or nil,
            node_type = n.node_type, content = content,
            content_type = n.content_type, metadata = metadata,
        }
    end
    local node_batch, bindings = {}, {}
    local function flush_nodes()
        if #node_batch == 0 then return end
        local _, err = store_lib.insert_nodes(component_id, node_batch, bindings, deferred_coverage)
        node_batch, bindings = {}, {}
        return err
    end
    local _, insert_err = pio.scan_jsonl(storage, nodes_path, function(n: table)
        if type(n.id) ~= "string" then return end
        local archived = n.source_binding
        local binding
        if archived ~= nil then
            if type(archived) ~= "table" then return nil, "invalid document source binding" end
            if archived.source_scope ~= nil then
                binding = ops.source_binding(nil, archived.external_source, archived.external_id, archived.source_scope)
                if type(archived.source_scope) ~= "string" or n.node_type ~= "document" or n.parent_id ~= nil or
                    not binding or binding.external_source ~= archived.external_source or binding.external_id ~= archived.external_id then
                    return nil, "invalid document source binding"
                end
            end
        elseif legacy_winners[n.id] then
            binding = ops.legacy_source_binding(store.component_id or store.id, n.metadata)
        end
        local i = #node_batch + 1
        node_batch[i], bindings[i] = build(n), binding
        if i >= BATCH then return nil, flush_nodes() end
    end)
    if not insert_err then insert_err = flush_nodes() end
    if insert_err then return { success = false, error = "import nodes: " .. tostring(insert_err) } end

    -- 4. embeddings (verbatim, opt-in) + edges, streamed in batches with node refs
    --    remapped. Both stay best-effort: a failed batch is warned and skipped rather
    --    than aborting -- a node graph missing some vectors/edges still loads.
    local warnings: { string } = {}
    local emb_batch: { any } = {}
    local function flush_emb()
        if #emb_batch == 0 then return end
        local _, eerr = store_lib.insert_embeddings(component_id, emb_batch)
        if eerr then warnings[#warnings + 1] = "embedding batch: " .. tostring(eerr) end
        emb_batch = {}
    end
    pio.scan_jsonl(storage, base .. "embeddings.jsonl", function(e: any)
        local nid = node_map[e.node_id]
        if nid then
            emb_batch[#emb_batch + 1] = {
                node_id = nid, node_type = e.node_type,
                parent_id = (type(e.parent_id) == "string") and node_map[e.parent_id] or nil,
                embedding = parse_vector(e.embedding),
            }
            if #emb_batch >= BATCH then flush_emb() end
        end
    end)
    flush_emb()

    local edge_batch: { any } = {}
    local function flush_edges()
        if #edge_batch == 0 then return end
        local _, gerr = store_lib.insert_edges(component_id, edge_batch)
        if gerr then warnings[#warnings + 1] = "edge batch: " .. tostring(gerr) end
        edge_batch = {}
    end
    pio.scan_jsonl(storage, base .. "edges.jsonl", function(ed: any)
        local f = node_map[ed.from_node_id]
        local t = node_map[ed.to_node_id]
        if f and t then
            edge_batch[#edge_batch + 1] = {
                from_node_id = f, to_node_id = t,
                edge_type = ed.edge_type, weight = ed.weight or 1.0,
                metadata = ed.metadata or {},
            }
            if #edge_batch >= BATCH then flush_edges() end
        end
    end)
    flush_edges()

    -- 5. Optional extension tables: folders, document_org, document_versions,
    --    document_suggestions, document_comments, wiki_pages, wiki_links.
    local folder_map, ext_err = import_extension_tables(storage, base, component_id, node_map)
    if ext_err then return { success = false, error = ext_err } end

    -- record this KB's remaps into the coordinator's namespaced id_map, MERGING
    -- (not replacing) so a multi-KB batch keeps every store's ids.
    local imap: any = id_map
    if type(imap.rows) ~= "table" then imap.rows = {} end
    if type(imap.rows.kb10_nodes) ~= "table" then imap.rows.kb10_nodes = {} end
    for k, v in pairs(node_map) do imap.rows.kb10_nodes[k] = v end
    if folder_map and next(folder_map) ~= nil then
        if type(imap.rows.kb10_folders) ~= "table" then imap.rows.kb10_folders = {} end
        for k, v in pairs(folder_map) do imap.rows.kb10_folders[k] = v end
    end

    return { success = true, id_map = imap, warnings = warnings }
end

return M
