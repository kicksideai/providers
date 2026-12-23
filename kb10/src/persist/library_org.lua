-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Persistence for Library folders, templates, Trash soft-delete state, and
-- last-editor attribution (kb10_folders + kb10_document_org).

local sql = require("sql")
local uuid = require("uuid")
local time = require("time")
local ops = require("kb10_ops")
local trim = require("text_trim").trim

local M = {}

local MAX_FOLDER_NAME_BYTES = 160
local MAX_EDITOR_NAME_BYTES = 160

local function now_iso(): string
    return time.now():utc():format(time.RFC3339)
end

local function is_true(v: any): boolean
    return v == true or v == 1 or v == "1" or v == "t" or v == "true"
end

local function valid_kind(kind: any): string
    if kind == "agent" or kind == "import" or kind == "system" then return kind end
    return "human"
end

local function bool_param(db_type: string, v: boolean): any
    if db_type == sql.type.POSTGRES then return v end
    return v and 1 or 0
end

local function null_or_str(v: any): any
    if type(v) == "string" and trim(v) ~= "" then return trim(v) end
    return sql.as.null()
end

function M.list_folders(store_id: string): ({ any }?, error?)
    local db, err = ops.get_db()
    if err or not db then return nil, err end
    local db_type, dt_err = ops.get_db_type(db)
    if dt_err then db:release(); return nil, dt_err end

    local not_template = db_type == sql.type.POSTGRES and "o.is_template = FALSE" or "o.is_template = 0"
    local rows, q_err = db:query([[
        SELECT f.id, f.store_id, f.parent_id, f.name, f.created_by, f.created_at, f.updated_at,
               (SELECT COUNT(*) FROM kb10_document_org o
                WHERE o.store_id = f.store_id AND o.folder_id = f.id
                  AND o.trashed_at IS NULL AND ]] .. not_template .. [[) AS document_count
        FROM kb10_folders f
        WHERE f.store_id = $1
        ORDER BY f.name ASC, f.id ASC
    ]], { store_id })
    db:release()
    if q_err then return nil, errors.wrap(q_err, "failed to list folders") end

    local out: { any } = {}
    for _, r in ipairs(rows or {}) do
        out[#out + 1] = {
            id = r.id,
            store_id = r.store_id,
            parent_id = (type(r.parent_id) == "string" and r.parent_id ~= "") and r.parent_id or nil,
            name = r.name,
            created_by = r.created_by,
            created_at = r.created_at,
            updated_at = r.updated_at,
            document_count = tonumber(r.document_count) or 0,
        }
    end
    return out, nil
end

function M.create_folder(store_id: string, name: string, parent_id: string?, actor_id: string?): (any?, error?)
    local clean_name = trim(name)
    if clean_name == "" or #clean_name > MAX_FOLDER_NAME_BYTES then
        return nil, errors.new({ kind = errors.INVALID, message = "folder name must be 1..160 bytes" })
    end
    if parent_id ~= nil and trim(parent_id) ~= "" and not uuid.validate(trim(parent_id)) then
        return nil, errors.new({ kind = errors.INVALID, message = "invalid parent_id" })
    end
    local clean_parent = (type(parent_id) == "string" and trim(parent_id) ~= "") and trim(parent_id) or nil

    local db, err = ops.get_db()
    if err or not db then return nil, err end
    if clean_parent then
        local prows, p_err = db:query("SELECT id FROM kb10_folders WHERE store_id = $1 AND id = $2",
            { store_id, clean_parent })
        if p_err or not prows or not prows[1] then
            db:release()
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "parent folder not found" })
        end
    end

    local id = uuid.v7()
    local ts = now_iso()
    local _, ins_err = db:execute([[
        INSERT INTO kb10_folders (id, store_id, parent_id, name, created_by, created_at, updated_at)
        VALUES ($1, $2, $3, $4, $5, $6, $7)
    ]], { id, store_id, null_or_str(clean_parent), clean_name, null_or_str(actor_id), ts, ts })
    db:release()
    if ins_err then return nil, errors.wrap(ins_err, "failed to create folder") end
    return {
        id = id,
        store_id = store_id,
        parent_id = clean_parent,
        name = clean_name,
        created_by = actor_id,
        created_at = ts,
        updated_at = ts,
        document_count = 0,
    }, nil
end

function M.rename_folder(store_id: string, folder_id: string, name: string): (any?, error?)
    if not uuid.validate(folder_id) then
        return nil, errors.new({ kind = errors.INVALID, message = "valid folder_id is required" })
    end
    local clean_name = trim(name)
    if clean_name == "" or #clean_name > MAX_FOLDER_NAME_BYTES then
        return nil, errors.new({ kind = errors.INVALID, message = "folder name must be 1..160 bytes" })
    end
    local db, err = ops.get_db()
    if err or not db then return nil, err end
    local ts = now_iso()
    local res, up_err = db:execute([[
        UPDATE kb10_folders SET name = $1, updated_at = $2
        WHERE store_id = $3 AND id = $4
    ]], { clean_name, ts, store_id, folder_id })
    db:release()
    if up_err then return nil, errors.wrap(up_err, "failed to rename folder") end
    if tonumber(res and res.rows_affected or 0) == 0 then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "folder not found" })
    end
    return { id = folder_id, store_id = store_id, name = clean_name, updated_at = ts }, nil
end

function M.delete_folder(store_id: string, folder_id: string): (boolean?, error?)
    if not uuid.validate(folder_id) then
        return nil, errors.new({ kind = errors.INVALID, message = "valid folder_id is required" })
    end
    local db, err = ops.get_db()
    if err or not db then return nil, err end
    local tx, tx_err = db:begin()
    if tx_err or not tx then db:release(); return nil, tx_err end

    local rows, r_err = tx:query("SELECT parent_id FROM kb10_folders WHERE store_id = $1 AND id = $2",
        { store_id, folder_id })
    if r_err then tx:rollback(); db:release(); return nil, r_err end
    if not rows or not rows[1] then
        tx:rollback(); db:release()
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "folder not found" })
    end
    local parent = rows[1].parent_id
    local parent_val = (type(parent) == "string" and parent ~= "") and parent or sql.as.null()

    -- Re-parent child folders and documents cleanly so no document is ever orphaned.
    local _, u1 = tx:execute("UPDATE kb10_folders SET parent_id = $1 WHERE store_id = $2 AND parent_id = $3",
        { parent_val, store_id, folder_id })
    if u1 then tx:rollback(); db:release(); return nil, u1 end
    local _, u2 = tx:execute("UPDATE kb10_document_org SET folder_id = $1 WHERE store_id = $2 AND folder_id = $3",
        { parent_val, store_id, folder_id })
    if u2 then tx:rollback(); db:release(); return nil, u2 end
    local _, d_err = tx:execute("DELETE FROM kb10_folders WHERE store_id = $1 AND id = $2", { store_id, folder_id })
    if d_err then tx:rollback(); db:release(); return nil, d_err end

    local _, c_err = tx:commit()
    db:release()
    if c_err then return nil, c_err end
    return true, nil
end

function M.update_document_org(store_id: string, node_id: string, opts: any): (any?, error?)
    if not uuid.validate(node_id) then
        return nil, errors.new({ kind = errors.INVALID, message = "valid node_id is required" })
    end
    local req = type(opts) == "table" and opts or {}
    local db, err = ops.get_db()
    if err or not db then return nil, err end
    local db_type, dt_err = ops.get_db_type(db)
    if dt_err then db:release(); return nil, dt_err end

    local nrows, n_err = db:query("SELECT id FROM kb10_nodes WHERE store_id = $1 AND id = $2 AND node_type = 'document'",
        { store_id, node_id })
    if n_err or not nrows or not nrows[1] then
        db:release()
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "document not found" })
    end

    local cur_rows, cur_err = db:query([[
        SELECT folder_id, is_template, trashed_at, trashed_by, last_editor_id, last_editor_name, last_editor_kind
        FROM kb10_document_org WHERE store_id = $1 AND node_id = $2
    ]], { store_id, node_id })
    if cur_err then db:release(); return nil, cur_err end
    local cur = cur_rows and cur_rows[1] or nil

    local folder_id: string? = cur and (type(cur.folder_id) == "string" and cur.folder_id ~= "" and cur.folder_id or nil) or nil
    if req.folder_id ~= nil then
        if req.folder_id == "" or req.folder_id == false then
            folder_id = nil
        elseif type(req.folder_id) == "string" and uuid.validate(trim(req.folder_id)) then
            local fid = trim(req.folder_id)
            local frows, f_err = db:query("SELECT id FROM kb10_folders WHERE store_id = $1 AND id = $2", { store_id, fid })
            if f_err or not frows or not frows[1] then
                db:release()
                return nil, errors.new({ kind = errors.NOT_FOUND, message = "target folder not found" })
            end
            folder_id = fid
        else
            db:release()
            return nil, errors.new({ kind = errors.INVALID, message = "invalid folder_id" })
        end
    end

    local is_template = cur and is_true(cur.is_template) or false
    if type(req.is_template) == "boolean" then is_template = req.is_template end

    local trashed_at: any = cur and cur.trashed_at or nil
    local trashed_by: any = cur and cur.trashed_by or nil
    local ts = now_iso()
    if req.trash == true then
        trashed_at = ts
        trashed_by = trim(req.actor_id)
    elseif req.restore == true then
        trashed_at = nil
        trashed_by = nil
    end

    local last_editor_id = cur and cur.last_editor_id or nil
    local last_editor_name = cur and cur.last_editor_name or nil
    local last_editor_kind = cur and cur.last_editor_kind or "human"
    if type(req.last_editor_id) == "string" and trim(req.last_editor_id) ~= "" then
        last_editor_id = trim(req.last_editor_id)
    end
    if type(req.last_editor_name) == "string" and trim(req.last_editor_name) ~= "" then
        last_editor_name = trim(req.last_editor_name):sub(1, MAX_EDITOR_NAME_BYTES)
    end
    if req.last_editor_kind ~= nil then
        last_editor_kind = valid_kind(req.last_editor_kind)
    end

    local _, up_err = db:execute([[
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
        store_id,
        node_id,
        null_or_str(folder_id),
        bool_param(db_type, is_template),
        null_or_str(trashed_at),
        null_or_str(trashed_by),
        null_or_str(last_editor_id),
        null_or_str(last_editor_name),
        last_editor_kind,
        ts,
    })
    db:release()
    if up_err then return nil, errors.wrap(up_err, "failed to update document organization") end

    return {
        node_id = node_id,
        folder_id = folder_id,
        is_template = is_template,
        trashed_at = (type(trashed_at) == "string" and trashed_at ~= "") and trashed_at or nil,
        trashed_by = (type(trashed_by) == "string" and trashed_by ~= "") and trashed_by or nil,
        last_editor_id = last_editor_id,
        last_editor_name = last_editor_name,
        last_editor_kind = last_editor_kind,
        updated_at = ts,
    }, nil
end

function M.touch_editor(store_id: string, node_id: string, actor_id: string?, actor_name: string?, author_kind: string?)
    if not uuid.validate(node_id) then return end
    M.update_document_org(store_id, node_id, {
        last_editor_id = actor_id,
        last_editor_name = actor_name,
        last_editor_kind = valid_kind(author_kind),
    })
end

function M.batch_org_meta(store_id: string, node_ids: { string }): ({ [string]: any }?, error?)
    local out: { [string]: any } = {}
    if #node_ids == 0 then return out, nil end
    local db, err = ops.get_db()
    if err or not db then return nil, err end
    local params: { any } = { store_id }
    for _, id in ipairs(node_ids) do params[#params + 1] = id end
    local rows, q_err = db:query([[
        SELECT node_id, folder_id, is_template, trashed_at, trashed_by,
               last_editor_id, last_editor_name, last_editor_kind
        FROM kb10_document_org
        WHERE store_id = $1 AND node_id IN (]] .. ops.placeholders(#node_ids, 2) .. [[)
    ]], params)
    db:release()
    if q_err then return nil, errors.wrap(q_err, "failed to load document org metadata") end
    for _, r in ipairs(rows or {}) do
        out[r.node_id] = {
            folder_id = (type(r.folder_id) == "string" and r.folder_id ~= "") and r.folder_id or nil,
            is_template = is_true(r.is_template),
            trashed_at = (type(r.trashed_at) == "string" and r.trashed_at ~= "") and r.trashed_at or nil,
            trashed_by = (type(r.trashed_by) == "string" and r.trashed_by ~= "") and r.trashed_by or nil,
            last_editor_id = (type(r.last_editor_id) == "string" and r.last_editor_id ~= "") and r.last_editor_id or nil,
            last_editor_name = (type(r.last_editor_name) == "string" and r.last_editor_name ~= "") and r.last_editor_name or nil,
            last_editor_kind = r.last_editor_kind or "human",
        }
    end
    return out, nil
end

function M.list_scope_node_ids(store_id: string, mode: string, folder_id: string?): ({ string }?, error?)
    local db, err = ops.get_db()
    if err or not db then return nil, err end
    local db_type, dt_err = ops.get_db_type(db)
    if dt_err then db:release(); return nil, dt_err end
    local rows, q_err
    if mode == "trash" then
        rows, q_err = db:query([[
            SELECT node_id FROM kb10_document_org
            WHERE store_id = $1 AND trashed_at IS NOT NULL
            ORDER BY trashed_at DESC
        ]], { store_id })
    elseif mode == "templates" then
        local tpl_cond = db_type == sql.type.POSTGRES and "is_template = TRUE" or "is_template = 1"
        rows, q_err = db:query([[
            SELECT node_id FROM kb10_document_org
            WHERE store_id = $1 AND trashed_at IS NULL AND ]] .. tpl_cond .. [[
            ORDER BY updated_at DESC
        ]], { store_id })
    elseif mode == "folder" and folder_id and uuid.validate(folder_id) then
        local not_tpl = db_type == sql.type.POSTGRES and "is_template = FALSE" or "is_template = 0"
        rows, q_err = db:query([[
            SELECT node_id FROM kb10_document_org
            WHERE store_id = $1 AND folder_id = $2 AND trashed_at IS NULL AND ]] .. not_tpl .. [[
            ORDER BY updated_at DESC
        ]], { store_id, folder_id })
    else
        db:release()
        return {}, nil
    end
    db:release()
    if q_err then return nil, q_err end
    local ids: { string } = {}
    for _, r in ipairs(rows or {}) do ids[#ids + 1] = r.node_id end
    return ids, nil
end

function M.get_document_org(store_id: string, node_id: string): (any?, error?)
    if not uuid.validate(node_id) then return nil, nil end
    local batch, err = M.batch_org_meta(store_id, { node_id })
    if err or not batch then return nil, err end
    return batch[node_id], nil
end

function M.scope_counts(store_id: string): (any?, error?)
    local db, err = ops.get_db()
    if err or not db then return nil, err end
    local db_type, dt_err = ops.get_db_type(db)
    if dt_err then db:release(); return nil, dt_err end
    local tpl_cond = db_type == sql.type.POSTGRES and "is_template = TRUE" or "is_template = 1"
    local rows, q_err = db:query([[
        SELECT
            SUM(CASE WHEN trashed_at IS NOT NULL THEN 1 ELSE 0 END) AS trash_count,
            SUM(CASE WHEN trashed_at IS NULL AND ]] .. tpl_cond .. [[ THEN 1 ELSE 0 END) AS template_count
        FROM kb10_document_org
        WHERE store_id = $1
    ]], { store_id })
    db:release()
    if q_err then return nil, errors.wrap(q_err, "failed to count organization scopes") end
    local r = rows and rows[1] or {}
    return {
        trash = tonumber(r.trash_count) or 0,
        templates = tonumber(r.template_count) or 0,
    }, nil
end

return M
