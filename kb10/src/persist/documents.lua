-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Durable document CRUD, immutable version history, and optimistic concurrency
-- (CAS on expected_version) over kb10_nodes + kb10_document_versions.
-- Enforces strict bounds, preserves source provenance on edits, and maintains
-- exact SQLite/PostgreSQL parity.

local sql = require("sql")
local json = require("json")
local hash = require("hash")
local uuid = require("uuid")
local ops = require("kb10_ops")
local kb10 = require("kb10")
local trim = require("text_trim").trim

local M = {}

local MAX_DOCUMENT_BYTES = 1024 * 1024
local MAX_TITLE_BYTES = 512
local MAX_VERSIONS_LIMIT = 100
local DEFAULT_VERSIONS_LIMIT = 50
local EXTERNAL_SOURCE = "knowledge.kb"

local VALID_AUTHOR_KINDS: { [string]: boolean } = {
    human = true,
    agent = true,
    import = true,
    restore = true,
    seed = true,
}

-- Source provenance keys that MUST survive human/agent edits so original file
-- viewing, source links, and extracted image references are never dropped.
local PRESERVED_PROVENANCE_KEYS = {
    "upload_id",
    "source_ref",
    "original_filename",
    "filename",
    "original_mime_type",
    "source_mime",
    "image_artifacts",
    "source_url",
    "source_label",
    "dedup_key",
    "embedding_model",
    "embedding_dimensions",
    "materialization",
}

M.MAX_DOCUMENT_BYTES = MAX_DOCUMENT_BYTES
M.MAX_TITLE_BYTES = MAX_TITLE_BYTES

local function invalid(message: string): error
    return errors.new({ kind = errors.INVALID, retryable = false, message = message })
end

local function not_found(message: string): error
    return errors.new({ kind = errors.NOT_FOUND, retryable = false, message = message })
end

local function decode_meta(raw: any): { [string]: any }
    if type(raw) == "table" then return raw :: { [string]: any } end
    if type(raw) ~= "string" or raw == "" then return {} end
    local parsed, err = json.decode(raw)
    if err or type(parsed) ~= "table" then return {} end
    return parsed :: { [string]: any }
end

local function content_sha256(content: string): (string?, error?)
    local digest, err = hash.sha256(content)
    if err or type(digest) ~= "string" or digest == "" then
        return nil, errors.new({ kind = errors.INTERNAL, message = "failed to hash document content" })
    end
    return digest, nil
end

local function edit_external_version(node_id: string, version: integer): string
    return "edit:" .. node_id .. ":" .. tostring(version)
end

local function fail_tx(tx: any, db: any, err: any): (nil, any)
    tx:rollback()
    db:release()
    return nil, err
end

local function lock_store_tx(tx: any, dialect: string, store_id: string): error?
    local lock = dialect == sql.type.POSTGRES and " FOR NO KEY UPDATE" or ""
    local rows, err = tx:query("SELECT id FROM kb10_stores WHERE id = $1" .. lock, { store_id })
    if err then return errors.wrap(err, "failed to lock document store") end
    if not rows or #rows == 0 then return not_found("knowledge base store not found") end
    return nil
end

local function write_sqlite_fts_tx(tx: any, node_id: string, content: string, node_type: string): error?
    local _, write_err = tx:execute([[INSERT OR REPLACE INTO kb10_nodes_fts (rowid, node_id, content, node_type)
        VALUES ((SELECT fts_rowid FROM kb10_nodes WHERE id = $1), $1, $2, $3)]], { node_id, content, node_type })
    if write_err then return errors.wrap(write_err, "fts update failed") end
    local _, link_err = tx:execute([[UPDATE kb10_nodes SET fts_rowid = last_insert_rowid()
        WHERE id = $1 AND fts_rowid IS NULL]], { node_id })
    if link_err then return errors.wrap(link_err, "fts ownership update failed") end
    return nil
end

local function validate_content_fields(params: any): (string?, string?, string?, string?, error?)
    if type(params) ~= "table" then return nil, nil, nil, nil, invalid("document payload is required") end
    local content = params.content
    if type(content) ~= "string" then return nil, nil, nil, nil, invalid("content must be a string") end
    if #content > MAX_DOCUMENT_BYTES then
        return nil, nil, nil, nil, errors.new({
            kind = errors.INVALID,
            retryable = false,
            message = "document content exceeds maximum size of " .. tostring(MAX_DOCUMENT_BYTES) .. " bytes",
            details = { code = "payload_too_large", max_bytes = MAX_DOCUMENT_BYTES },
        })
    end
    local title = params.title ~= nil and trim(params.title) or nil
    if title ~= nil and #title > MAX_TITLE_BYTES then
        return nil, nil, nil, nil, invalid("document title exceeds maximum size of " .. tostring(MAX_TITLE_BYTES) .. " bytes")
    end
    local content_type = trim(params.content_type)
    if content_type == "" then content_type = "text/markdown" end
    local author_kind = trim(params.author_kind)
    if author_kind == "" then author_kind = "human" end
    if not VALID_AUTHOR_KINDS[author_kind] then
        return nil, nil, nil, nil, invalid("invalid author_kind: " .. author_kind)
    end
    return content, title, content_type, author_kind, nil
end

-- Read a document root node and its current monotonic version number.
function M.get(store_id: string, node_id: string): (any?, error?)
    if type(store_id) ~= "string" or store_id == "" or type(node_id) ~= "string" or not uuid.validate(node_id) then
        return nil, invalid("valid store_id and node_id are required")
    end
    local db, db_err = ops.get_db()
    if db_err or not db then return nil, db_err end
    local rows, q_err = db:query([[SELECT id, store_id, external_source, external_id, content, content_type, metadata,
        created_at, updated_at FROM kb10_nodes
        WHERE store_id = $1 AND id = $2 AND node_type = 'document' AND parent_id IS NULL]], { store_id, node_id })
    if q_err then db:release(); return nil, errors.wrap(q_err, "failed to load document") end
    if not rows or #rows == 0 then db:release(); return nil, not_found("document not found") end
    local vrows, v_err = db:query([[SELECT COALESCE(MAX(version), 0) AS version
        FROM kb10_document_versions WHERE store_id = $1 AND node_id = $2]], { store_id, node_id })
    db:release()
    if v_err then return nil, errors.wrap(v_err, "failed to load document version") end

    ops.decode_metadata(rows)
    local row = rows[1]
    local meta = type(row.metadata) == "table" and row.metadata or {}
    local current_version: integer = math.floor(tonumber(vrows and vrows[1] and vrows[1].version) or 0)
    return {
        id = tostring(row.id),
        store_id = tostring(row.store_id),
        external_source = row.external_source,
        external_id = row.external_id,
        title = trim(meta.title or meta.filename or meta.original_filename),
        content = type(row.content) == "string" and row.content or "",
        content_type = type(row.content_type) == "string" and row.content_type or "text/markdown",
        version = current_version,
        metadata = meta,
        created_at = row.created_at,
        updated_at = row.updated_at,
    }, nil
end

-- Paginated version list (newest first) using idx_kb10_doc_versions_lookup.
function M.list_versions(store_id: string, node_id: string, limit: integer?, offset: integer?): (any?, error?)
    if type(store_id) ~= "string" or store_id == "" or type(node_id) ~= "string" or not uuid.validate(node_id) then
        return nil, invalid("valid store_id and node_id are required")
    end
    local lim = math.floor(tonumber(limit) or DEFAULT_VERSIONS_LIMIT)
    if lim < 1 then lim = 1 elseif lim > MAX_VERSIONS_LIMIT then lim = MAX_VERSIONS_LIMIT end
    local off = math.floor(tonumber(offset) or 0)
    if off < 0 then off = 0 end

    local db, db_err = ops.get_db()
    if db_err or not db then return nil, db_err end
    local doc_rows, doc_err = db:query([[SELECT id FROM kb10_nodes
        WHERE store_id = $1 AND id = $2 AND node_type = 'document' AND parent_id IS NULL]], { store_id, node_id })
    if doc_err then db:release(); return nil, errors.wrap(doc_err, "failed to verify document") end
    if not doc_rows or #doc_rows == 0 then db:release(); return nil, not_found("document not found") end

    local rows, q_err = db:query([[SELECT id, version, title, content_type, content_sha256,
        author_kind, actor_id, external_version, base_version, metadata, created_at
        FROM kb10_document_versions
        WHERE store_id = $1 AND node_id = $2
        ORDER BY version DESC LIMIT $3 OFFSET $4]], { store_id, node_id, lim, off })
    if q_err then db:release(); return nil, errors.wrap(q_err, "failed to list document versions") end
    local count_rows, c_err = db:query([[SELECT COUNT(*) AS total FROM kb10_document_versions
        WHERE store_id = $1 AND node_id = $2]], { store_id, node_id })
    db:release()
    if c_err then return nil, errors.wrap(c_err, "failed to count document versions") end

    ops.decode_metadata(rows)
    local versions = {}
    for _, row in ipairs(rows or {}) do
        versions[#versions + 1] = {
            id = tostring(row.id),
            version = tonumber(row.version),
            title = tostring(row.title or ""),
            content_type = tostring(row.content_type or "text/markdown"),
            content_sha256 = tostring(row.content_sha256 or ""),
            author_kind = tostring(row.author_kind or "human"),
            actor_id = row.actor_id,
            external_version = row.external_version,
            base_version = row.base_version and tonumber(row.base_version) or nil,
            metadata = type(row.metadata) == "table" and row.metadata or {},
            created_at = row.created_at,
        }
    end
    return {
        versions = versions,
        total = tonumber(count_rows and count_rows[1] and count_rows[1].total) or 0,
    }, nil
end

-- Read one specific immutable version snapshot including full content.
function M.get_version(store_id: string, node_id: string, version: integer): (any?, error?)
    if type(store_id) ~= "string" or store_id == "" or type(node_id) ~= "string" or not uuid.validate(node_id) then
        return nil, invalid("valid store_id and node_id are required")
    end
    local v = math.tointeger(version)
    if not v or v < 1 then return nil, invalid("version must be a positive integer") end

    local db, db_err = ops.get_db()
    if db_err or not db then return nil, db_err end
    local rows, q_err = db:query([[SELECT id, store_id, node_id, version, title, content, content_type,
        content_sha256, author_kind, actor_id, external_version, base_version, metadata, created_at
        FROM kb10_document_versions
        WHERE store_id = $1 AND node_id = $2 AND version = $3]], { store_id, node_id, v })
    db:release()
    if q_err then return nil, errors.wrap(q_err, "failed to read document version") end
    if not rows or #rows == 0 then return nil, not_found("document version not found") end

    ops.decode_metadata(rows)
    local row = rows[1]
    return {
        id = tostring(row.id),
        store_id = tostring(row.store_id),
        node_id = tostring(row.node_id),
        version = tonumber(row.version),
        title = tostring(row.title or ""),
        content = type(row.content) == "string" and row.content or "",
        content_type = tostring(row.content_type or "text/markdown"),
        content_sha256 = tostring(row.content_sha256 or ""),
        author_kind = tostring(row.author_kind or "human"),
        actor_id = row.actor_id,
        external_version = row.external_version,
        base_version = row.base_version and tonumber(row.base_version) or nil,
        metadata = type(row.metadata) == "table" and row.metadata or {},
        created_at = row.created_at,
    }, nil
end

-- Create a new editable document (version 1) in kb10_nodes + kb10_document_versions.
function M.create(store_id: string, params: any): (any?, error?)
    if type(store_id) ~= "string" or store_id == "" then return nil, invalid("store_id is required") end
    local content, title, content_type, author_kind, val_err = validate_content_fields(params)
    if val_err then return nil, val_err end
    local doc_title = (title and title ~= "") and title or "Untitled"
    local sha, sha_err = content_sha256(content :: string)
    if sha_err or not sha then return nil, sha_err end

    local node_id = uuid.v7()
    local external_id = trim(params.external_id)
    if external_id == "" then external_id = "doc:" .. node_id end
    local ext_version = edit_external_version(node_id, 1)
    local actor_id = trim(params.actor_id)
    if actor_id == "" then actor_id = nil end

    local meta: { [string]: any } = {
        role = "document",
        status = "completed",
        title = doc_title,
        source = "editor",
        external_source = EXTERNAL_SOURCE,
        external_id = external_id,
        external_version = ext_version,
        version = 1,
        content_hash = sha,
        actor_id = actor_id,
        last_edited_by = actor_id,
        last_author_kind = author_kind,
    }
    local meta_json, enc_err = json.encode(meta)
    if enc_err then return nil, errors.wrap(enc_err, "failed to encode document metadata") end

    local db, db_err = ops.get_db()
    if db_err or not db then return nil, db_err end
    local dialect, dt_err = ops.get_db_type(db)
    if dt_err then db:release(); return nil, dt_err end
    local tx, tx_err = db:begin()
    if tx_err or not tx then db:release(); return nil, errors.wrap(tx_err or "failed to begin transaction", "failed to begin transaction") end

    local lock_err = lock_store_tx(tx, dialect, store_id)
    if lock_err then return fail_tx(tx, db, lock_err) end

    local _, ins_err = tx:execute([[INSERT INTO kb10_nodes
        (id, store_id, parent_id, node_type, content, content_type, metadata, source_scope, external_source, external_id)
        VALUES ($1, $2, NULL, 'document', $3, $4, $5, '', $6, $7)]],
        { node_id, store_id, content, content_type, meta_json, EXTERNAL_SOURCE, external_id })
    if ins_err then return fail_tx(tx, db, errors.wrap(ins_err, "failed to insert document")) end

    if dialect == sql.type.SQLITE then
        local fts_err = write_sqlite_fts_tx(tx, node_id, content :: string, kb10.NODE_TYPE.DOCUMENT)
        if fts_err then return fail_tx(tx, db, fts_err) end
    end

    local ver_id = uuid.v7()
    local _, ver_err = tx:execute([[INSERT INTO kb10_document_versions
        (id, store_id, node_id, version, title, content, content_type, content_sha256,
         author_kind, actor_id, external_version, base_version, metadata)
        VALUES ($1, $2, $3, 1, $4, $5, $6, $7, $8, $9, $10, NULL, '{}')]],
        { ver_id, store_id, node_id, doc_title, content, content_type, sha, author_kind, actor_id, ext_version })
    if ver_err then return fail_tx(tx, db, errors.wrap(ver_err, "failed to record initial document version")) end

    local _, commit_err = tx:commit()
    if commit_err then return fail_tx(tx, db, errors.wrap(commit_err, "failed to commit document create")) end
    db:release()

    return {
        node_id = node_id,
        store_id = store_id,
        external_id = external_id,
        version = 1,
        base_version = nil,
        external_version = ext_version,
        content_sha256 = sha,
        title = doc_title,
        content = content,
        content_type = content_type,
        metadata = meta,
    }, nil
end

-- Edit an existing document with strict optimistic concurrency (expected_version CAS).
-- On first edit of a pre-existing imported document (current_version == 0), seeds
-- version 1 with the pre-edit text and creates version 2 for the edit.
-- Always preserves immutable source provenance (upload_id, source_ref, etc.).
function M.edit(store_id: string, node_id: string, params: any): (any?, error?)
    if type(store_id) ~= "string" or store_id == "" or type(node_id) ~= "string" or not uuid.validate(node_id) then
        return nil, invalid("valid store_id and node_id are required")
    end
    local content, req_title, content_type, author_kind, val_err = validate_content_fields(params)
    if val_err then return nil, val_err end

    local expected = math.tointeger(params.expected_version)
    if expected == nil or expected < 0 then
        return nil, invalid("expected_version must be an integer >= 0")
    end

    local sha, sha_err = content_sha256(content :: string)
    if sha_err or not sha then return nil, sha_err end

    local actor_id = trim(params.actor_id)
    if actor_id == "" then actor_id = nil end

    local db, db_err = ops.get_db()
    if db_err or not db then return nil, db_err end
    local dialect, dt_err = ops.get_db_type(db)
    if dt_err then db:release(); return nil, dt_err end
    local tx, tx_err = db:begin()
    if tx_err or not tx then db:release(); return nil, errors.wrap(tx_err or "failed to begin transaction", "failed to begin transaction") end

    local lock_err = lock_store_tx(tx, dialect, store_id)
    if lock_err then return fail_tx(tx, db, lock_err) end

    local rows, q_err = tx:query([[SELECT id, content, content_type, metadata,
        external_source, external_id, source_scope
        FROM kb10_nodes
        WHERE store_id = $1 AND id = $2 AND node_type = 'document' AND parent_id IS NULL]],
        { store_id, node_id })
    if q_err then return fail_tx(tx, db, errors.wrap(q_err, "failed to load document for edit")) end
    if not rows or #rows == 0 then return fail_tx(tx, db, not_found("document not found")) end

    local row = rows[1]
    local old_content = type(row.content) == "string" and row.content or ""
    local old_content_type = type(row.content_type) == "string" and row.content_type or "text/markdown"
    local old_meta = decode_meta(row.metadata)
    local old_title = trim(old_meta.title or old_meta.filename or old_meta.original_filename)

    local vrows, v_err = tx:query([[SELECT COALESCE(MAX(version), 0) AS version
        FROM kb10_document_versions WHERE store_id = $1 AND node_id = $2]], { store_id, node_id })
    if v_err then return fail_tx(tx, db, errors.wrap(v_err, "failed to read current document version")) end
    local current_version: integer = math.floor(tonumber(vrows and vrows[1] and vrows[1].version) or 0)

    if current_version ~= expected then
        return fail_tx(tx, db, errors.new({
            kind = errors.CONFLICT,
            retryable = false,
            message = "document was modified concurrently (expected version " .. tostring(expected)
                .. ", current version " .. tostring(current_version) .. ")",
            details = {
                code = "version_conflict",
                expected_version = expected,
                current_version = current_version,
                current_content = old_content,
                current_title = old_title,
            },
        }))
    end

    local base_version: integer = current_version
    local next_version: integer = current_version + 1
    if current_version == 0 then
        -- First edit of an imported/unversioned document: preserve its original
        -- text as immutable version 1 before recording the new edit as version 2.
        local old_sha, old_sha_err = content_sha256(old_content)
        if old_sha_err or not old_sha then return fail_tx(tx, db, old_sha_err) end
        local _, seed_err = tx:execute([[INSERT INTO kb10_document_versions
            (id, store_id, node_id, version, title, content, content_type, content_sha256,
             author_kind, actor_id, external_version, base_version, metadata)
            VALUES ($1, $2, $3, 1, $4, $5, $6, $7, 'seed', $8, $9, NULL, '{}')]],
            { uuid.v7(), store_id, node_id, old_title, old_content, old_content_type,
              old_sha, old_meta.actor_id, old_meta.external_version })
        if seed_err then return fail_tx(tx, db, errors.wrap(seed_err, "failed to seed initial document version")) end
        base_version = 1
        next_version = 2
    end

    local ext_source = trim(row.external_source)
    if ext_source == "" then ext_source = EXTERNAL_SOURCE end
    local ext_id = trim(row.external_id)
    if ext_id == "" then ext_id = trim(old_meta.external_id) end
    if ext_id == "" then ext_id = "doc:" .. node_id end
    local source_scope = row.source_scope ~= nil and tostring(row.source_scope) or ""

    local new_title = (req_title ~= nil and req_title ~= "") and req_title or old_title
    local ext_version = edit_external_version(node_id, next_version)

    -- Preserve all immutable provenance fields so View Original & source links survive edits.
    local new_meta: { [string]: any } = {}
    for _, key in ipairs(PRESERVED_PROVENANCE_KEYS) do
        if old_meta[key] ~= nil then new_meta[key] = old_meta[key] end
    end
    new_meta.role = "document"
    new_meta.status = "completed"
    new_meta.title = new_title
    new_meta.source = old_meta.source or "editor"
    new_meta.external_source = ext_source
    new_meta.external_id = ext_id
    new_meta.external_version = ext_version
    new_meta.version = next_version
    new_meta.content_hash = sha
    new_meta.actor_id = actor_id or old_meta.actor_id
    new_meta.last_edited_by = actor_id
    new_meta.last_author_kind = author_kind
    if params.restored_from_version ~= nil then
        new_meta.restored_from_version = params.restored_from_version
    end

    local ver_meta_json, vm_err = json.encode(params.restored_from_version ~= nil
        and { restored_from_version = params.restored_from_version } or {})
    if vm_err then return fail_tx(tx, db, errors.wrap(vm_err, "failed to encode version metadata")) end
    if ver_meta_json == "[]" then ver_meta_json = "{}" end

    local _, ins_ver_err = tx:execute([[INSERT INTO kb10_document_versions
        (id, store_id, node_id, version, title, content, content_type, content_sha256,
         author_kind, actor_id, external_version, base_version, metadata)
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13)]],
        { uuid.v7(), store_id, node_id, next_version, new_title, content, content_type, sha,
          author_kind, actor_id, ext_version, base_version, ver_meta_json })
    if ins_ver_err then return fail_tx(tx, db, errors.wrap(ins_ver_err, "failed to insert document version")) end

    local meta_json, enc_err = json.encode(new_meta)
    if enc_err then return fail_tx(tx, db, errors.wrap(enc_err, "failed to encode document metadata")) end

    local _, upd_err = tx:execute([[UPDATE kb10_nodes
        SET content = $1, content_type = $2, metadata = $3,
            external_source = $4, external_id = $5, source_scope = $6,
            updated_at = CURRENT_TIMESTAMP
        WHERE store_id = $7 AND id = $8]],
        { content, content_type, meta_json, ext_source, ext_id, source_scope, store_id, node_id })
    if upd_err then return fail_tx(tx, db, errors.wrap(upd_err, "failed to update document node")) end

    if dialect == sql.type.SQLITE then
        local fts_err = write_sqlite_fts_tx(tx, node_id, content :: string, kb10.NODE_TYPE.DOCUMENT)
        if fts_err then return fail_tx(tx, db, fts_err) end
    end

    local _, commit_err = tx:commit()
    if commit_err then return fail_tx(tx, db, errors.wrap(commit_err, "failed to commit document edit")) end
    db:release()

    return {
        node_id = node_id,
        store_id = store_id,
        external_id = ext_id,
        version = next_version,
        base_version = base_version,
        external_version = ext_version,
        content_sha256 = sha,
        title = new_title,
        content = content,
        content_type = content_type,
        metadata = new_meta,
    }, nil
end

-- Restore an earlier version by appending a new monotonic version carrying its
-- exact content and title (history remains strictly immutable / append-only).
function M.restore(store_id: string, node_id: string, target_version: integer, expected_version: integer, actor_id: string?): (any?, error?)
    local snap, snap_err = M.get_version(store_id, node_id, target_version)
    if snap_err or not snap then return nil, snap_err end
    return M.edit(store_id, node_id, {
        content = snap.content,
        title = snap.title,
        content_type = snap.content_type,
        expected_version = expected_version,
        actor_id = actor_id,
        author_kind = "restore",
        restored_from_version = target_version,
    })
end

return M
