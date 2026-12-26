-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Durable persistence for Wiki page hierarchy (kb10_wiki_pages) and
-- section-level explicit wiki links (kb10_wiki_links + links_to edge rollup).
-- Maintains exact SQLite and PostgreSQL parity with strict store_id scoping.

local sql = require("sql")
local json = require("json")
local uuid = require("uuid")
local time = require("time")
local ops = require("kb10_ops")
local trim = require("text_trim").trim

local M = {}

local MAX_ICON_LEN = 64
local MAX_HEADINGS = 120
local MAX_LINKS_PER_DOC = 200
local MAX_SNIPPET_LEN = 180

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, retryable = false, message = msg })
end

local function not_found(msg: string): error
    return errors.new({ kind = errors.NOT_FOUND, retryable = false, message = msg })
end

local function now_iso(): string
    return time.now():format(time.RFC3339)
end

local function bool_param(dialect: any, v: boolean): any
    if dialect == sql.type.POSTGRES then return v end
    return v and 1 or 0
end

local function is_true(v: any): boolean
    return v == true or v == 1 or v == "1" or v == "true"
end

local function decode_json_obj(raw: any): { [string]: any }
    if type(raw) == "table" then return raw :: { [string]: any } end
    if type(raw) ~= "string" or raw == "" then return {} end
    local parsed, err = json.decode(raw)
    if err or type(parsed) ~= "table" then return {} end
    return parsed :: { [string]: any }
end

local function decode_headings(raw: any): { any }
    if type(raw) == "table" then return raw :: { any } end
    if type(raw) ~= "string" or raw == "" then return {} end
    local parsed, err = json.decode(raw)
    if err or type(parsed) ~= "table" then return {} end
    return parsed :: { any }
end

local function doc_title_from_meta(meta: { [string]: any }, fallback: string): string
    local t = trim(meta.title or meta.label or meta.filename or meta.original_filename or meta.source_url)
    if t ~= "" then return t end
    return fallback
end

local function doc_excerpt(content: any): string
    if type(content) ~= "string" or content == "" then return "" end
    local in_fence = false
    for line in (content .. "\n"):gmatch("([^\r\n]*)\r?\n") do
        local trimmed = trim(line)
        if trimmed:sub(1, 3) == "```" then
            in_fence = not in_fence
        elseif not in_fence and trimmed ~= "" and trimmed:sub(1, 1) ~= "#" and trimmed:sub(1, 1) ~= "|" and trimmed:sub(1, 3) ~= "---" then
            local clean = trimmed:gsub("%[%[node:[^%]|]+|([^%]]+)%]%]", "%1")
            clean = clean:gsub("%[%[([^%]|]+)|([^%]]+)%]%]", "%2")
            clean = clean:gsub("%[%[([^%]]+)%]%]", "%1")
            clean = clean:gsub("%[([^%]]+)%]%([^%)]+%)", "%1")
            clean = clean:gsub("[`*_]", "")
            if #clean > 160 then return clean:sub(1, 157) .. "..." end
            return clean
        end
    end
    return ""
end

-- Deterministic URL/anchor slug matching the frontend Tiptap heading slugger.
function M.slugify(title: string): string
    local s = trim(title):lower()
    s = s:gsub("[^a-z0-9]+", "-")
    s = s:gsub("^%-+", ""):gsub("%-+$", "")
    if s == "" then return "section" end
    return s
end

-- Extract Markdown headings (# / ## / ### / ####) skipping fenced code blocks.
function M.extract_headings(content: string?): { { slug: string, title: string, level: integer } }
    local out: { { slug: string, title: string, level: integer } } = {}
    if type(content) ~= "string" or content == "" then return out end
    local used: { [string]: integer } = {}
    local in_fence = false
    for line in (content .. "\n"):gmatch("([^\r\n]*)\r?\n") do
        local trimmed = trim(line)
        if trimmed:sub(1, 3) == "```" then
            in_fence = not in_fence
        elseif not in_fence then
            local hashes, raw_title = trimmed:match("^(#+)%s+(.+)$")
            if hashes and raw_title and #hashes >= 1 and #hashes <= 4 then
                local clean_title = trim(raw_title:gsub("%s+#+%s*$", ""))
                if clean_title ~= "" then
                    local base = M.slugify(clean_title)
                    local count = (used[base] or 0) + 1
                    used[base] = count
                    local slug = count == 1 and base or (base .. "-" .. tostring(count))
                    out[#out + 1] = { slug = slug, title = clean_title, level = #hashes }
                    if #out >= MAX_HEADINGS then break end
                end
            end
        end
    end
    return out
end

-- Extract inline [[...]] wiki links with their enclosing section and 1-line snippet.
-- Supports:
--   [[node:<uuid>#<section-slug>|Display Label]]
--   [[node:<uuid>|Display Label]]
--   [[Page Title#Section Heading|Optional Label]]
--   [[Page Title]]
function M.extract_raw_links(content: string?): { any }
    local out: { any } = {}
    if type(content) ~= "string" or content == "" then return out end
    local used_slugs: { [string]: integer } = {}
    local cur_slug = ""
    local cur_title = ""
    local in_fence = false

    for line in (content .. "\n"):gmatch("([^\r\n]*)\r?\n") do
        local trimmed = trim(line)
        if trimmed:sub(1, 3) == "```" then
            in_fence = not in_fence
        elseif not in_fence then
            local hashes, raw_title = trimmed:match("^(#+)%s+(.+)$")
            if hashes and raw_title and #hashes >= 1 and #hashes <= 4 then
                local clean_title = trim(raw_title:gsub("%s+#+%s*$", ""))
                if clean_title ~= "" then
                    local base = M.slugify(clean_title)
                    local count = (used_slugs[base] or 0) + 1
                    used_slugs[base] = count
                    cur_slug = count == 1 and base or (base .. "-" .. tostring(count))
                    cur_title = clean_title
                end
            end

            local snippet = trimmed:gsub("%[%[node:[^%]|]+|([^%]]+)%]%]", "%1")
            snippet = snippet:gsub("%[%[([^%]|]+)|([^%]]+)%]%]", "%2")
            snippet = snippet:gsub("%[%[([^%]]+)%]%]", "%1")
            if #snippet > MAX_SNIPPET_LEN then
                snippet = snippet:sub(1, MAX_SNIPPET_LEN - 3) .. "..."
            end

            for inner in trimmed:gmatch("%[%[([^%[%]]+)%]%]") do
                local target_part, label_part = inner:match("^(.-)|(.+)$")
                if not target_part then
                    target_part = inner
                    label_part = ""
                end
                target_part = trim(target_part)
                label_part = trim(label_part)
                if target_part ~= "" then
                    local node_ref, sec_part = target_part:match("^node:([^#]+)#(.+)$")
                    local target_node_id: string? = nil
                    local target_title = ""
                    local target_sec_raw = ""
                    if node_ref then
                        target_node_id = trim(node_ref)
                        target_sec_raw = trim(sec_part)
                    else
                        local plain_node = target_part:match("^node:(.+)$")
                        if plain_node then
                            target_node_id = trim(plain_node)
                        else
                            local tp, sp = target_part:match("^(.-)#(.+)$")
                            if tp then
                                target_title = trim(tp)
                                target_sec_raw = trim(sp)
                            else
                                target_title = target_part
                            end
                        end
                    end
                    out[#out + 1] = {
                        from_section_slug = cur_slug,
                        from_section_title = cur_title,
                        target_node_id = target_node_id,
                        target_title = target_title,
                        target_section_raw = target_sec_raw,
                        link_text = label_part ~= "" and label_part or target_part,
                        context_snippet = snippet,
                    }
                    if #out >= MAX_LINKS_PER_DOC then return out end
                end
            end
        end
    end
    return out
end

-- Upsert page hierarchy / presentation attributes with strict cycle checks and
-- single-Home uniqueness per store.
function M.upsert_page_meta(store_id: string, node_id: string, opts: { [string]: any }): (any?, error?)
    if type(store_id) ~= "string" or store_id == "" or type(node_id) ~= "string" or not uuid.validate(node_id) then
        return nil, invalid("valid store_id and node_id are required")
    end
    if type(opts) ~= "table" then return nil, invalid("update payload is required") end

    local db, db_err = ops.get_db()
    if db_err or not db then return nil, db_err end
    local dialect, dt_err = ops.get_db_type(db)
    if dt_err then db:release(); return nil, dt_err end
    local tx, tx_err = db:begin()
    if tx_err or not tx then db:release(); return nil, errors.wrap(tx_err or "tx failed", "failed to begin transaction") end

    local function abort(err: any): (nil, any)
        tx:rollback()
        db:release()
        return nil, err
    end

    local nrows, n_err = tx:query(
        "SELECT id FROM kb10_nodes WHERE store_id = $1 AND id = $2 AND node_type = 'document' AND parent_id IS NULL",
        { store_id, node_id }
    )
    if n_err then return abort(errors.wrap(n_err, "failed to verify wiki page")) end
    if not nrows or #nrows == 0 then return abort(not_found("wiki page not found")) end

    local existing_rows, ex_err = tx:query(
        "SELECT parent_page_id, position, icon, is_home, pinned, headings_json FROM kb10_wiki_pages WHERE store_id = $1 AND node_id = $2",
        { store_id, node_id }
    )
    if ex_err then return abort(errors.wrap(ex_err, "failed to load wiki page metadata")) end
    local cur = (existing_rows and existing_rows[1]) or nil

    local parent_page_id: any = cur and cur.parent_page_id or nil
    if opts.parent_page_id ~= nil then
        if opts.parent_page_id == "" or opts.parent_page_id == false then
            parent_page_id = nil
        else
            local pid = trim(opts.parent_page_id)
            if not uuid.validate(pid) then return abort(invalid("parent_page_id must be a valid UUID")) end
            if pid == node_id then return abort(invalid("a page cannot be its own parent")) end
            local prows, p_err = tx:query(
                "SELECT id FROM kb10_nodes WHERE store_id = $1 AND id = $2 AND node_type = 'document' AND parent_id IS NULL",
                { store_id, pid }
            )
            if p_err then return abort(errors.wrap(p_err, "failed to verify parent page")) end
            if not prows or #prows == 0 then return abort(not_found("parent page not found")) end

            -- Cycle check: walk ancestors from pid upwards and reject if node_id is reached.
            local all_parents, ap_err = tx:query(
                "SELECT node_id, parent_page_id FROM kb10_wiki_pages WHERE store_id = $1",
                { store_id }
            )
            if ap_err then return abort(errors.wrap(ap_err, "failed to validate page hierarchy")) end
            local pmap: { [string]: string } = {}
            for _, row in ipairs(all_parents or {}) do
                if row.parent_page_id ~= nil then
                    pmap[tostring(row.node_id)] = tostring(row.parent_page_id)
                end
            end
            local walker: string? = pid
            local guard: { [string]: boolean } = {}
            while walker and not guard[walker] do
                if walker == node_id then
                    return abort(invalid("cannot move a page inside one of its own subpages"))
                end
                guard[walker] = true
                walker = pmap[walker]
            end
            parent_page_id = pid
        end
    end

    local position: integer = cur and math.floor(tonumber(cur.position) or 0) or 0
    if opts.position ~= nil then
        local pos = math.tointeger(opts.position)
        if pos == nil or pos < 0 then return abort(invalid("position must be a non-negative integer")) end
        position = pos
    end

    local icon: string = cur and tostring(cur.icon or "") or ""
    if opts.icon ~= nil then
        icon = trim(opts.icon)
        if #icon > MAX_ICON_LEN then return abort(invalid("icon name is too long")) end
    end

    local is_home = cur ~= nil and is_true(cur.is_home)
    if type(opts.is_home) == "boolean" then
        is_home = opts.is_home
        if is_home then
            -- Ensure Home is always a root-level page and clear any prior Home cleanly.
            parent_page_id = nil
            local _, clr_err = tx:execute(
                "UPDATE kb10_wiki_pages SET is_home = $1 WHERE store_id = $2 AND node_id <> $3 AND is_home = $4",
                { bool_param(dialect, false), store_id, node_id, bool_param(dialect, true) }
            )
            if clr_err then return abort(errors.wrap(clr_err, "failed to switch wiki home page")) end
        end
    end

    local pinned = cur ~= nil and is_true(cur.pinned)
    if type(opts.pinned) == "boolean" then pinned = opts.pinned end

    local headings_str = "[]"
    if cur and cur.headings_json ~= nil then
        if type(cur.headings_json) == "string" and cur.headings_json ~= "" then
            headings_str = cur.headings_json
        elseif type(cur.headings_json) == "table" then
            local enc = json.encode(cur.headings_json)
            if enc then headings_str = enc end
        end
    end

    local ts = now_iso()
    local parent_sql_val: any = parent_page_id
    if parent_sql_val == nil then
        if cur then
            local _, u_err = tx:execute(
                "UPDATE kb10_wiki_pages SET parent_page_id = NULL, position = $1, icon = $2, is_home = $3, pinned = $4, updated_at = $5 WHERE store_id = $6 AND node_id = $7",
                { position, icon, bool_param(dialect, is_home), bool_param(dialect, pinned), ts, store_id, node_id }
            )
            if u_err then return abort(errors.wrap(u_err, "failed to update wiki page metadata")) end
        else
            local h_expr = dialect == sql.type.POSTGRES and "$7::jsonb" or "$7"
            local _, i_err = tx:execute(
                "INSERT INTO kb10_wiki_pages (store_id, node_id, parent_page_id, position, icon, is_home, pinned, headings_json, updated_at) VALUES ($1, $2, NULL, $3, $4, $5, $6, " .. h_expr .. ", $8)",
                { store_id, node_id, position, icon, bool_param(dialect, is_home), bool_param(dialect, pinned), headings_str, ts }
            )
            if i_err then return abort(errors.wrap(i_err, "failed to insert wiki page metadata")) end
        end
    else
        if cur then
            local _, u_err = tx:execute(
                "UPDATE kb10_wiki_pages SET parent_page_id = $1, position = $2, icon = $3, is_home = $4, pinned = $5, updated_at = $6 WHERE store_id = $7 AND node_id = $8",
                { parent_sql_val, position, icon, bool_param(dialect, is_home), bool_param(dialect, pinned), ts, store_id, node_id }
            )
            if u_err then return abort(errors.wrap(u_err, "failed to update wiki page metadata")) end
        else
            local h_expr = dialect == sql.type.POSTGRES and "$8::jsonb" or "$8"
            local _, i_err = tx:execute(
                "INSERT INTO kb10_wiki_pages (store_id, node_id, parent_page_id, position, icon, is_home, pinned, headings_json, updated_at) VALUES ($1, $2, $3, $4, $5, $6, $7, " .. h_expr .. ", $9)",
                { store_id, node_id, parent_sql_val, position, icon, bool_param(dialect, is_home), bool_param(dialect, pinned), headings_str, ts }
            )
            if i_err then return abort(errors.wrap(i_err, "failed to insert wiki page metadata")) end
        end
    end

    local _, c_err = tx:commit()
    if c_err then return abort(errors.wrap(c_err, "failed to commit wiki page update")) end
    db:release()

    return {
        node_id = node_id,
        parent_page_id = parent_page_id,
        position = position,
        icon = icon,
        is_home = is_home,
        pinned = pinned,
        updated_at = ts,
    }, nil
end

-- Extract headings + [[Page#Section]] links from content and persist atomically:
--   1. Upserts kb10_wiki_pages.headings_json
--   2. Replaces kb10_wiki_links for from_node_id (strictly store-scoped targets!)
--   3. Syncs rolled-up links_to edges in kb10_edges (without disturbing other edge types)
function M.sync_document(store_id: string, node_id: string, content: string?): (any?, error?)
    if type(store_id) ~= "string" or store_id == "" or type(node_id) ~= "string" or not uuid.validate(node_id) then
        return nil, invalid("valid store_id and node_id are required")
    end

    local headings = M.extract_headings(content)
    local raw_links = M.extract_raw_links(content)
    local headings_json, enc_err = json.encode(headings)
    if enc_err or not headings_json then headings_json = "[]" end
    if headings_json == "{}" then headings_json = "[]" end

    local db, db_err = ops.get_db()
    if db_err or not db then return nil, db_err end
    local dialect, dt_err = ops.get_db_type(db)
    if dt_err then db:release(); return nil, dt_err end
    local tx, tx_err = db:begin()
    if tx_err or not tx then db:release(); return nil, errors.wrap(tx_err or "tx failed", "failed to begin transaction") end

    local function abort(err: any): (nil, any)
        tx:rollback()
        db:release()
        return nil, err
    end

    -- Upsert headings_json on kb10_wiki_pages (creating row if not present yet).
    local ts = now_iso()
    local ex_rows, ex_err = tx:query(
        "SELECT node_id FROM kb10_wiki_pages WHERE store_id = $1 AND node_id = $2",
        { store_id, node_id }
    )
    if ex_err then return abort(errors.wrap(ex_err, "failed to check wiki page row")) end
    if ex_rows and #ex_rows > 0 then
        local h_expr = dialect == sql.type.POSTGRES and "$1::jsonb" or "$1"
        local _, u_err = tx:execute(
            "UPDATE kb10_wiki_pages SET headings_json = " .. h_expr .. ", updated_at = $2 WHERE store_id = $3 AND node_id = $4",
            { headings_json, ts, store_id, node_id }
        )
        if u_err then return abort(errors.wrap(u_err, "failed to update wiki page headings")) end
    else
        local h_expr = dialect == sql.type.POSTGRES and "$5::jsonb" or "$5"
        local _, i_err = tx:execute(
            "INSERT INTO kb10_wiki_pages (store_id, node_id, parent_page_id, position, icon, is_home, pinned, headings_json, updated_at) VALUES ($1, $2, NULL, 0, '', $3, $4, " .. h_expr .. ", $6)",
            { store_id, node_id, bool_param(dialect, false), bool_param(dialect, false), headings_json, ts }
        )
        if i_err then return abort(errors.wrap(i_err, "failed to insert wiki page headings")) end
    end

    -- Load all document nodes in THIS store to resolve target UUIDs and titles securely.
    local doc_rows, d_err = tx:query([[
        SELECT n.id, n.metadata, wp.headings_json
        FROM kb10_nodes n
        LEFT JOIN kb10_wiki_pages wp ON wp.store_id = n.store_id AND wp.node_id = n.id
        WHERE n.store_id = $1 AND n.node_type = 'document' AND n.parent_id IS NULL
    ]], { store_id })
    if d_err then return abort(errors.wrap(d_err, "failed to load store documents for link resolution")) end

    local by_id: { [string]: { id: string, title: string, headings: { any } } } = {}
    local by_title_lower: { [string]: string } = {}
    for _, r in ipairs(doc_rows or {}) do
        local rid = tostring(r.id)
        local meta = decode_json_obj(r.metadata)
        local title = doc_title_from_meta(meta, rid:sub(1, 8))
        local hlist = rid == node_id and headings or decode_headings(r.headings_json)
        by_id[rid] = { id = rid, title = title, headings = hlist }
        local key = title:lower()
        if not by_title_lower[key] then by_title_lower[key] = rid end
    end

    -- Clear prior explicit wiki links & links_to edges for from_node_id.
    local _, del_links_err = tx:execute(
        "DELETE FROM kb10_wiki_links WHERE store_id = $1 AND from_node_id = $2",
        { store_id, node_id }
    )
    if del_links_err then return abort(errors.wrap(del_links_err, "failed to clear prior wiki links")) end

    local _, del_edges_err = tx:execute(
        "DELETE FROM kb10_edges WHERE store_id = $1 AND from_node_id = $2 AND edge_type = 'links_to'",
        { store_id, node_id }
    )
    if del_edges_err then return abort(errors.wrap(del_edges_err, "failed to clear prior links_to edges")) end

    local resolved_count = 0
    local edge_rollup: { [string]: { count: integer, sections: { any } } } = {}

    for _, raw in ipairs(raw_links) do
        local target_id: string? = nil
        if raw.target_node_id and uuid.validate(raw.target_node_id) and by_id[raw.target_node_id] then
            target_id = raw.target_node_id
        elseif raw.target_title ~= "" then
            target_id = by_title_lower[raw.target_title:lower()]
        end

        if target_id and by_id[target_id] then
            local target_doc = by_id[target_id]
            local to_slug = ""
            local to_title = ""
            if raw.target_section_raw ~= "" then
                local want_slug = M.slugify(raw.target_section_raw)
                local want_lower = raw.target_section_raw:lower()
                for _, h in ipairs(target_doc.headings) do
                    if h.slug == want_slug or tostring(h.title or ""):lower() == want_lower then
                        to_slug = tostring(h.slug or "")
                        to_title = tostring(h.title or "")
                        break
                    end
                end
                if to_slug == "" then
                    to_slug = want_slug
                    to_title = raw.target_section_raw
                end
            end

            local lid = uuid.v7()
            local _, ins_err = tx:execute([[
                INSERT INTO kb10_wiki_links
                    (id, store_id, from_node_id, from_section_slug, from_section_title,
                     to_node_id, to_section_slug, to_section_title, link_text, context_snippet, created_at)
                VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)
            ]], {
                lid, store_id, node_id,
                raw.from_section_slug, raw.from_section_title,
                target_id, to_slug, to_title,
                raw.link_text, raw.context_snippet, ts,
            })
            if ins_err then return abort(errors.wrap(ins_err, "failed to insert wiki link")) end
            resolved_count = resolved_count + 1

            if target_id ~= node_id then
                local agg = edge_rollup[target_id]
                if not agg then
                    agg = { count = 0, sections = {} }
                    edge_rollup[target_id] = agg
                end
                agg.count = agg.count + 1
                agg.sections[#agg.sections + 1] = {
                    from_section = raw.from_section_slug,
                    to_section = to_slug,
                }
            end
        end
    end

    -- Roll up aggregated page-to-page links_to edges into kb10_edges.
    local m_expr = dialect == sql.type.POSTGRES and "$6::jsonb" or "$6"
    for target_id, agg in pairs(edge_rollup) do
        local meta_json = json.encode({ sections = agg.sections }) or "{}"
        local _, e_err = tx:execute([[
            INSERT INTO kb10_edges (id, store_id, from_node_id, to_node_id, edge_type, weight, metadata)
            VALUES ($1, $2, $3, $4, 'links_to', $5, ]] .. m_expr .. [[)
        ]], { uuid.v7(), store_id, node_id, target_id, agg.count, meta_json })
        if e_err then return abort(errors.wrap(e_err, "failed to insert links_to rollup edge")) end
    end

    local _, c_err = tx:commit()
    if c_err then return abort(errors.wrap(c_err, "failed to commit wiki link sync")) end
    db:release()

    return {
        node_id = node_id,
        heading_count = #headings,
        link_count = resolved_count,
    }, nil
end

-- Sync an ingested wiki document from its persisted row, then re-sync any
-- earlier documents in the same store whose inline [[...]] text references
-- this page's title or id so out-of-order batches resolve backlinks cleanly.
function M.sync_ingested_document(store_id: string, node_id: string): (any?, error?)
    if type(store_id) ~= "string" or store_id == "" or type(node_id) ~= "string" or not uuid.validate(node_id) then
        return nil, invalid("valid store_id and node_id are required")
    end
    local db, db_err = ops.get_db()
    if db_err or not db then return nil, db_err end
    local rows, q_err = db:query([[
        SELECT content, metadata
        FROM kb10_nodes
        WHERE store_id = $1 AND id = $2 AND node_type = 'document' AND parent_id IS NULL
    ]], { store_id, node_id })
    if q_err then
        db:release()
        return nil, errors.wrap(q_err, "failed to load wiki document for sync")
    end
    if not rows or #rows == 0 then
        db:release()
        return nil, not_found("wiki document not found")
    end
    local doc_row = rows[1]
    local content = type(doc_row.content) == "string" and doc_row.content or ""
    local meta = decode_json_obj(doc_row.metadata)
    local title_lower = doc_title_from_meta(meta, ""):lower()
    local id_lower = node_id:lower()

    local candidates, c_err = db:query([[
        SELECT id, content
        FROM kb10_nodes
        WHERE store_id = $1 AND node_type = 'document' AND parent_id IS NULL
          AND id <> $2 AND content LIKE '%[[%'
    ]], { store_id, node_id })
    db:release()
    if c_err then
        return nil, errors.wrap(c_err, "failed to scan linking wiki documents")
    end

    local primary, p_err = M.sync_document(store_id, node_id, content)
    if p_err or not primary then return nil, p_err end

    local backlinks_resynced = 0
    for _, cand in ipairs(candidates or {}) do
        local c_content = type(cand.content) == "string" and cand.content or ""
        local c_lower = c_content:lower()
        local matches_title = title_lower ~= "" and c_lower:find(title_lower, 1, true) ~= nil
        local matches_id = c_lower:find(id_lower, 1, true) ~= nil
        if matches_title or matches_id then
            local _, r_err = M.sync_document(store_id, tostring(cand.id), c_content)
            if r_err then return nil, r_err end
            backlinks_resynced = backlinks_resynced + 1
        end
    end

    return {
        node_id = node_id,
        heading_count = primary.heading_count,
        link_count = primary.link_count,
        backlinks_resynced = backlinks_resynced,
    }, nil
end

-- Build the full Wiki tree payload (pages, Home, topics, and top connected sections)
-- with seamless projection for legacy concept-grouped Wikis.
function M.get_wiki_tree(
    store_id: string,
    live_editors: { [string]: integer }?,
    sug_counts: { [string]: integer }?,
    opts: { include_links: boolean? }?
): (any?, error?)
    if type(store_id) ~= "string" or store_id == "" then
        return nil, invalid("store_id is required")
    end
    local db, db_err = ops.get_db()
    if db_err or not db then return nil, db_err end

    local doc_rows, d_err = db:query([[
        SELECT n.id,
               CASE
                   WHEN wp.headings_json IS NULL OR CAST(wp.headings_json AS TEXT) IN ('', '[]')
                   THEN n.content
                   ELSE SUBSTR(COALESCE(n.content, ''), 1, 2048)
               END AS content,
               n.content_type, n.metadata, n.external_id, n.external_source,
               n.created_at, n.updated_at,
               wp.parent_page_id, wp.position, wp.icon, wp.is_home, wp.pinned, wp.headings_json,
               o.last_editor_id, o.last_editor_name, o.last_editor_kind, o.trashed_at
        FROM kb10_nodes n
        LEFT JOIN kb10_wiki_pages wp ON wp.store_id = n.store_id AND wp.node_id = n.id
        LEFT JOIN kb10_document_org o ON o.store_id = n.store_id AND o.node_id = n.id
        WHERE n.store_id = $1 AND n.node_type = 'document' AND n.parent_id IS NULL
          AND o.trashed_at IS NULL
        ORDER BY COALESCE(wp.position, 0) ASC, n.created_at ASC
    ]], { store_id })
    if d_err then db:release(); return nil, errors.wrap(d_err, "failed to query wiki pages") end

    local concept_rows, c_err = db:query([[
        SELECT id, content, metadata FROM kb10_nodes
        WHERE store_id = $1 AND node_type = 'concept'
    ]], { store_id })
    if c_err then db:release(); return nil, errors.wrap(c_err, "failed to query wiki topics") end

    local cat_rows, cat_err = db:query([[
        SELECT from_node_id, to_node_id FROM kb10_edges
        WHERE store_id = $1 AND edge_type = 'categorized_as'
    ]], { store_id })
    if cat_err then db:release(); return nil, errors.wrap(cat_err, "failed to query wiki topic links") end

    local link_rows, l_err = db:query([[
        SELECT id, from_node_id, from_section_slug, from_section_title,
               to_node_id, to_section_slug, to_section_title, link_text, context_snippet
        FROM kb10_wiki_links
        WHERE store_id = $1
        ORDER BY created_at ASC
    ]], { store_id })
    db:release()
    if l_err then return nil, errors.wrap(l_err, "failed to query wiki links") end

    -- Index topics (concepts) and document -> topic memberships.
    local root_desc = ""
    local topic_by_id: { [string]: { id: string, label: string, description: string, count: integer } } = {}
    for _, cr in ipairs(concept_rows or {}) do
        local cid = tostring(cr.id)
        local meta = decode_json_obj(cr.metadata)
        if meta.is_root == true then
            root_desc = tostring(cr.content or "")
        else
            topic_by_id[cid] = {
                id = cid,
                label = trim(meta.label) ~= "" and trim(meta.label) or cid:sub(1, 8),
                description = tostring(cr.content or ""),
                count = 0,
            }
        end
    end

    local doc_topics: { [string]: { { id: string, label: string } } } = {}
    for _, e in ipairs(cat_rows or {}) do
        local did = tostring(e.from_node_id)
        local cid = tostring(e.to_node_id)
        local t = topic_by_id[cid]
        if t then
            t.count = t.count + 1
            local list = doc_topics[did]
            if not list then list = {}; doc_topics[did] = list end
            list[#list + 1] = { id = t.id, label = t.label }
        end
    end

    -- Compute incoming/outgoing counts per page AND top connected sections.
    local in_counts: { [string]: integer } = {}
    local out_counts: { [string]: integer } = {}
    local sec_counts: { [string]: { page_id: string, slug: string, title: string, count: integer } } = {}
    for _, l in ipairs(link_rows or {}) do
        local fid = tostring(l.from_node_id)
        local tid = tostring(l.to_node_id)
        out_counts[fid] = (out_counts[fid] or 0) + 1
        in_counts[tid] = (in_counts[tid] or 0) + 1
        local tslug = tostring(l.to_section_slug or "")
        if tslug ~= "" then
            local key = tid .. "#" .. tslug
            local entry = sec_counts[key]
            if not entry then
                entry = {
                    page_id = tid,
                    slug = tslug,
                    title = tostring(l.to_section_title or tslug),
                    count = 0,
                }
                sec_counts[key] = entry
            end
            entry.count = entry.count + 1
        end
    end

    local pages: { any } = {}
    local title_by_id: { [string]: string } = {}
    local home_page: any = nil
    local live_map = live_editors or {}
    local sug_map = sug_counts or {}

    for _, r in ipairs(doc_rows or {}) do
        local nid = tostring(r.id)
        local meta = decode_json_obj(r.metadata)
        local title = doc_title_from_meta(meta, "Untitled page")
        title_by_id[nid] = title
        local headings = decode_headings(r.headings_json)
        if #headings == 0 and type(r.content) == "string" and r.content ~= "" then
            headings = M.extract_headings(r.content)
        end
        local item = {
            id = nid,
            title = title,
            parent_page_id = r.parent_page_id ~= nil and tostring(r.parent_page_id) or nil,
            position = math.floor(tonumber(r.position) or 0),
            icon = tostring(r.icon or ""),
            is_home = is_true(r.is_home),
            pinned = is_true(r.pinned),
            excerpt = doc_excerpt(r.content),
            headings = headings,
            topics = doc_topics[nid] or {},
            incoming_links = in_counts[nid] or 0,
            outgoing_links = out_counts[nid] or 0,
            content_type = tostring(r.content_type or "text/markdown"),
            external_id = r.external_id,
            external_source = r.external_source,
            metadata = meta,
            last_editor_id = r.last_editor_id,
            last_editor_name = r.last_editor_name,
            last_editor_kind = r.last_editor_kind,
            active_editors = live_map[nid] or 0,
            pending_suggestions = sug_map[nid] or 0,
            created_at = r.created_at,
            updated_at = r.updated_at,
        }
        if item.is_home then home_page = item end
        pages[#pages + 1] = item
    end

    local topics: { any } = {}
    for _, t in pairs(topic_by_id) do topics[#topics + 1] = t end
    table.sort(topics, function(a, b) return a.label < b.label end)

    local top_sections: { any } = {}
    for _, s in pairs(sec_counts) do
        if title_by_id[s.page_id] then
            top_sections[#top_sections + 1] = {
                page_id = s.page_id,
                page_title = title_by_id[s.page_id],
                section_slug = s.slug,
                section_title = s.title,
                link_count = s.count,
            }
        end
    end
    table.sort(top_sections, function(a, b)
        if a.link_count ~= b.link_count then return a.link_count > b.link_count end
        return a.section_title < b.section_title
    end)
    while #top_sections > 8 do top_sections[#top_sections] = nil end

    local result: { [string]: any } = {
        home = home_page,
        description = root_desc,
        pages = pages,
        topics = topics,
        top_sections = top_sections,
        total_links = #(link_rows or {}),
    }
    if type(opts) == "table" and opts.include_links == true then
        local links: { any } = {}
        for _, r in ipairs(link_rows or {}) do
            links[#links + 1] = {
                id = tostring(r.id),
                from_node_id = tostring(r.from_node_id),
                from_section_slug = tostring(r.from_section_slug or ""),
                from_section_title = tostring(r.from_section_title or ""),
                to_node_id = tostring(r.to_node_id),
                to_section_slug = tostring(r.to_section_slug or ""),
                to_section_title = tostring(r.to_section_title or ""),
                link_text = tostring(r.link_text or ""),
                context_snippet = tostring(r.context_snippet or ""),
            }
        end
        result.links = links
    end
    return result, nil
end

-- Fast autocomplete across Pages and # Section headings for [[ and Cmd+K search.
function M.search_link_targets(store_id: string, query: string?, limit: integer?): ({ any }?, error?)
    if type(store_id) ~= "string" or store_id == "" then
        return nil, invalid("store_id is required")
    end
    local lim = math.floor(tonumber(limit) or 25)
    if lim < 1 then lim = 1 elseif lim > 80 then lim = 80 end
    local q = trim(query or ""):lower()

    local db, db_err = ops.get_db()
    if db_err or not db then return nil, db_err end
    local rows, q_err = db:query([[
        SELECT n.id,
               CASE
                   WHEN wp.headings_json IS NULL OR CAST(wp.headings_json AS TEXT) IN ('', '[]')
                   THEN n.content
                   ELSE ''
               END AS content,
               n.metadata, wp.icon, wp.headings_json
        FROM kb10_nodes n
        LEFT JOIN kb10_wiki_pages wp ON wp.store_id = n.store_id AND wp.node_id = n.id
        LEFT JOIN kb10_document_org o ON o.store_id = n.store_id AND o.node_id = n.id
        WHERE n.store_id = $1 AND n.node_type = 'document' AND n.parent_id IS NULL
          AND o.trashed_at IS NULL
        ORDER BY n.updated_at DESC
        LIMIT 200
    ]], { store_id })
    db:release()
    if q_err then return nil, errors.wrap(q_err, "failed to search wiki link targets") end

    local items: { any } = {}
    for _, r in ipairs(rows or {}) do
        local nid = tostring(r.id)
        local meta = decode_json_obj(r.metadata)
        local title = doc_title_from_meta(meta, "Untitled page")
        local icon = tostring(r.icon or "")
        local headings = decode_headings(r.headings_json)
        if #headings == 0 and type(r.content) == "string" and r.content ~= "" then
            headings = M.extract_headings(r.content)
        end

        local page_match = (q == "") or (title:lower():find(q, 1, true) ~= nil)
        if page_match and #items < lim then
            items[#items + 1] = {
                kind = "page",
                node_id = nid,
                title = title,
                icon = icon,
            }
        end
        for _, h in ipairs(headings) do
            if #items >= lim then break end
            local htitle = tostring(h.title or "")
            local hslug = tostring(h.slug or "")
            if hslug ~= "" and htitle ~= "" then
                local combined = (title .. " " .. htitle):lower()
                if q == "" or combined:find(q, 1, true) ~= nil then
                    items[#items + 1] = {
                        kind = "section",
                        node_id = nid,
                        title = htitle,
                        parent_title = title,
                        section_slug = hslug,
                        section_title = htitle,
                        level = tonumber(h.level) or 2,
                        icon = icon,
                    }
                end
            end
        end
        if #items >= lim then break end
    end
    return items, nil
end

-- Per-page incoming backlinks, outgoing links, topics, and 1-hop local graph.
function M.get_page_connections(store_id: string, node_id: string): (any?, error?)
    if type(store_id) ~= "string" or store_id == "" or type(node_id) ~= "string" or not uuid.validate(node_id) then
        return nil, invalid("valid store_id and node_id are required")
    end

    local db, db_err = ops.get_db()
    if db_err or not db then return nil, db_err end

    local in_rows, i_err = db:query([[
        SELECT l.id, l.from_node_id, l.from_section_slug, l.from_section_title,
               l.to_section_slug, l.to_section_title, l.link_text, l.context_snippet,
               n.metadata AS peer_meta
        FROM kb10_wiki_links l
        JOIN kb10_nodes n ON n.store_id = l.store_id AND n.id = l.from_node_id
        WHERE l.store_id = $1 AND l.to_node_id = $2
        ORDER BY l.created_at DESC
    ]], { store_id, node_id })
    if i_err then db:release(); return nil, errors.wrap(i_err, "failed to load incoming wiki links") end

    local out_rows, o_err = db:query([[
        SELECT l.id, l.to_node_id, l.from_section_slug, l.from_section_title,
               l.to_section_slug, l.to_section_title, l.link_text, l.context_snippet,
               n.metadata AS peer_meta
        FROM kb10_wiki_links l
        JOIN kb10_nodes n ON n.store_id = l.store_id AND n.id = l.to_node_id
        WHERE l.store_id = $1 AND l.from_node_id = $2
        ORDER BY l.created_at ASC
    ]], { store_id, node_id })
    if o_err then db:release(); return nil, errors.wrap(o_err, "failed to load outgoing wiki links") end

    local topic_rows, t_err = db:query([[
        SELECT c.id, c.metadata
        FROM kb10_edges e
        JOIN kb10_nodes c ON c.store_id = e.store_id AND c.id = e.to_node_id
        WHERE e.store_id = $1 AND e.from_node_id = $2 AND e.edge_type = 'categorized_as'
    ]], { store_id, node_id })
    db:release()
    if t_err then return nil, errors.wrap(t_err, "failed to load page topics") end

    local incoming: { any } = {}
    local outgoing: { any } = {}
    local neighbors: { any } = {}
    local seen_neighbor: { [string]: boolean } = {}

    for _, r in ipairs(in_rows or {}) do
        local pid = tostring(r.from_node_id)
        local title = doc_title_from_meta(decode_json_obj(r.peer_meta), pid:sub(1, 8))
        incoming[#incoming + 1] = {
            id = tostring(r.id),
            page_id = pid,
            page_title = title,
            from_section_slug = tostring(r.from_section_slug or ""),
            from_section_title = tostring(r.from_section_title or ""),
            to_section_slug = tostring(r.to_section_slug or ""),
            to_section_title = tostring(r.to_section_title or ""),
            link_text = tostring(r.link_text or ""),
            context_snippet = tostring(r.context_snippet or ""),
        }
        if pid ~= node_id and not seen_neighbor[pid] then
            seen_neighbor[pid] = true
            neighbors[#neighbors + 1] = { id = pid, title = title, direction = "in" }
        end
    end

    for _, r in ipairs(out_rows or {}) do
        local pid = tostring(r.to_node_id)
        local title = doc_title_from_meta(decode_json_obj(r.peer_meta), pid:sub(1, 8))
        outgoing[#outgoing + 1] = {
            id = tostring(r.id),
            page_id = pid,
            page_title = title,
            from_section_slug = tostring(r.from_section_slug or ""),
            from_section_title = tostring(r.from_section_title or ""),
            to_section_slug = tostring(r.to_section_slug or ""),
            to_section_title = tostring(r.to_section_title or ""),
            link_text = tostring(r.link_text or ""),
            context_snippet = tostring(r.context_snippet or ""),
        }
        if pid ~= node_id and not seen_neighbor[pid] then
            seen_neighbor[pid] = true
            neighbors[#neighbors + 1] = { id = pid, title = title, direction = "out" }
        end
    end

    local topics: { any } = {}
    for _, r in ipairs(topic_rows or {}) do
        local meta = decode_json_obj(r.metadata)
        if meta.is_root ~= true then
            topics[#topics + 1] = {
                id = tostring(r.id),
                label = trim(meta.label) ~= "" and trim(meta.label) or tostring(r.id):sub(1, 8),
            }
        end
    end

    return {
        incoming = incoming,
        outgoing = outgoing,
        topics = topics,
        local_graph = {
            center_id = node_id,
            neighbors = neighbors,
        },
    }, nil
end

-- List all section-level links for a store (for GET /graph?include_sections=true).
function M.list_store_links(store_id: string): ({ any }?, error?)
    if type(store_id) ~= "string" or store_id == "" then
        return nil, invalid("store_id is required")
    end
    local db, db_err = ops.get_db()
    if db_err or not db then return nil, db_err end
    local rows, q_err = db:query([[
        SELECT id, from_node_id, from_section_slug, from_section_title,
               to_node_id, to_section_slug, to_section_title, link_text, context_snippet
        FROM kb10_wiki_links
        WHERE store_id = $1
        ORDER BY created_at ASC
    ]], { store_id })
    db:release()
    if q_err then return nil, errors.wrap(q_err, "failed to load store wiki links") end
    local out: { any } = {}
    for _, r in ipairs(rows or {}) do
        out[#out + 1] = {
            id = tostring(r.id),
            from_node_id = tostring(r.from_node_id),
            from_section_slug = tostring(r.from_section_slug or ""),
            from_section_title = tostring(r.from_section_title or ""),
            to_node_id = tostring(r.to_node_id),
            to_section_slug = tostring(r.to_section_slug or ""),
            to_section_title = tostring(r.to_section_title or ""),
            link_text = tostring(r.link_text or ""),
            context_snippet = tostring(r.context_snippet or ""),
        }
    end
    return out, nil
end

return M
