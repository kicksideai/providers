-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Persistence for document edit suggestions (agent / human proposed edits with
-- Accept / Decline) and document comments.

local sql = require("sql")
local uuid = require("uuid")
local time = require("time")
local ops = require("kb10_ops")
local trim = require("text_trim").trim

local M = {}

local MAX_SUMMARY_BYTES = 512
local MAX_PROPOSED_BYTES = 1024 * 1024
local MAX_COMMENT_BYTES = 8192
local MAX_QUOTE_BYTES = 512

local function now_iso(): string
    return time.now():utc():format(time.RFC3339)
end

local function is_true(v: any): boolean
    return v == true or v == 1 or v == "1" or v == "t" or v == "true"
end

local function bool_param(db_type: string, v: boolean): any
    if db_type == sql.type.POSTGRES then return v end
    return v and 1 or 0
end

local function null_or_str(v: any): any
    if type(v) == "string" and trim(v) ~= "" then return trim(v) end
    return sql.as.null()
end

function M.list_suggestions(store_id: string, node_id: string, status_filter: string?): ({ any }?, error?)
    if not uuid.validate(node_id) then
        return nil, errors.new({ kind = errors.INVALID, message = "valid node_id is required" })
    end
    local db, err = ops.get_db()
    if err or not db then return nil, err end
    local query = [[
        SELECT id, store_id, node_id, author_id, author_name, author_kind, summary,
               base_version, proposed_content, status, resolved_by, resolved_at, created_at
        FROM kb10_document_suggestions
        WHERE store_id = $1 AND node_id = $2
    ]]
    local params: { any } = { store_id, node_id }
    if status_filter == "pending" or status_filter == "accepted" or status_filter == "declined" then
        query = query .. " AND status = $3"
        params[#params + 1] = status_filter
    end
    query = query .. " ORDER BY created_at DESC"
    local rows, q_err = db:query(query, params)
    db:release()
    if q_err then return nil, errors.wrap(q_err, "failed to list suggestions") end

    local out: { any } = {}
    for _, r in ipairs(rows or {}) do
        out[#out + 1] = {
            id = r.id,
            store_id = r.store_id,
            node_id = r.node_id,
            author_id = r.author_id,
            author_name = r.author_name,
            author_kind = r.author_kind,
            summary = r.summary,
            base_version = tonumber(r.base_version) or 0,
            proposed_content = r.proposed_content,
            status = r.status,
            resolved_by = r.resolved_by,
            resolved_at = r.resolved_at,
            created_at = r.created_at,
        }
    end
    return out, nil
end

function M.create_suggestion(store_id: string, node_id: string, opts: any): (any?, error?)
    if not uuid.validate(node_id) then
        return nil, errors.new({ kind = errors.INVALID, message = "valid node_id is required" })
    end
    local req = type(opts) == "table" and opts or {}
    local proposed = type(req.proposed_content) == "string" and req.proposed_content or ""
    if trim(proposed) == "" or #proposed > MAX_PROPOSED_BYTES then
        return nil, errors.new({ kind = errors.INVALID, message = "proposed_content must be non-empty and <= 1 MB" })
    end
    local summary = trim(type(req.summary) == "string" and req.summary or "Suggested edit"):sub(1, MAX_SUMMARY_BYTES)
    local author_kind = (req.author_kind == "human" or req.author_kind == "import" or req.author_kind == "system")
        and req.author_kind or "agent"
    local author_name = trim(type(req.author_name) == "string" and req.author_name or (author_kind == "agent" and "Agent" or "Member"))
    if author_name == "" then author_name = "Agent" end
    local base_version = tonumber(req.base_version) or 0
    if base_version < 0 then base_version = 0 end

    local db, err = ops.get_db()
    if err or not db then return nil, err end
    local id = uuid.v7()
    local ts = now_iso()
    local _, ins_err = db:execute([[
        INSERT INTO kb10_document_suggestions
            (id, store_id, node_id, author_id, author_name, author_kind, summary,
             base_version, proposed_content, status, created_at)
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, 'pending', $10)
    ]], {
        id, store_id, node_id, null_or_str(req.author_id), author_name, author_kind,
        summary, base_version, proposed, ts,
    })
    db:release()
    if ins_err then return nil, errors.wrap(ins_err, "failed to create suggestion") end
    return {
        id = id,
        store_id = store_id,
        node_id = node_id,
        author_id = req.author_id,
        author_name = author_name,
        author_kind = author_kind,
        summary = summary,
        base_version = base_version,
        proposed_content = proposed,
        status = "pending",
        created_at = ts,
    }, nil
end

function M.resolve_suggestion(store_id: string, node_id: string, suggestion_id: string, decision: string, actor_id: string?): (any?, error?)
    if not uuid.validate(node_id) or not uuid.validate(suggestion_id) then
        return nil, errors.new({ kind = errors.INVALID, message = "valid node_id and suggestion_id are required" })
    end
    local next_status = decision == "accept" and "accepted" or (decision == "decline" and "declined" or nil)
    if not next_status then
        return nil, errors.new({ kind = errors.INVALID, message = "decision must be accept or decline" })
    end
    local db, err = ops.get_db()
    if err or not db then return nil, err end
    local rows, r_err = db:query([[
        SELECT id, author_id, author_name, author_kind, summary, base_version, proposed_content, status, created_at
        FROM kb10_document_suggestions
        WHERE store_id = $1 AND node_id = $2 AND id = $3
    ]], { store_id, node_id, suggestion_id })
    if r_err then db:release(); return nil, r_err end
    local row = rows and rows[1]
    if not row then
        db:release()
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "suggestion not found" })
    end
    if row.status ~= "pending" then
        db:release()
        return nil, errors.new({ kind = errors.CONFLICT, message = "suggestion is already " .. tostring(row.status) })
    end
    local ts = now_iso()
    local _, u_err = db:execute([[
        UPDATE kb10_document_suggestions
        SET status = $1, resolved_by = $2, resolved_at = $3
        WHERE store_id = $4 AND node_id = $5 AND id = $6 AND status = 'pending'
    ]], { next_status, null_or_str(actor_id), ts, store_id, node_id, suggestion_id })
    db:release()
    if u_err then return nil, errors.wrap(u_err, "failed to resolve suggestion") end
    return {
        id = row.id,
        store_id = store_id,
        node_id = node_id,
        author_id = row.author_id,
        author_name = row.author_name,
        author_kind = row.author_kind,
        summary = row.summary,
        base_version = tonumber(row.base_version) or 0,
        proposed_content = row.proposed_content,
        status = next_status,
        resolved_by = actor_id,
        resolved_at = ts,
        created_at = row.created_at,
    }, nil
end

function M.list_comments(store_id: string, node_id: string, include_resolved: boolean?): ({ any }?, error?)
    if not uuid.validate(node_id) then
        return nil, errors.new({ kind = errors.INVALID, message = "valid node_id is required" })
    end
    local db, err = ops.get_db()
    if err or not db then return nil, err end
    local db_type, dt_err = ops.get_db_type(db)
    if dt_err then db:release(); return nil, dt_err end
    local query = [[
        SELECT id, store_id, node_id, author_id, author_name, author_kind, body,
               anchor_quote, resolved, resolved_by, resolved_at, created_at
        FROM kb10_document_comments
        WHERE store_id = $1 AND node_id = $2
    ]]
    if not include_resolved then
        query = query .. (db_type == sql.type.POSTGRES and " AND resolved = FALSE" or " AND resolved = 0")
    end
    query = query .. " ORDER BY created_at DESC"
    local rows, q_err = db:query(query, { store_id, node_id })
    db:release()
    if q_err then return nil, errors.wrap(q_err, "failed to list comments") end
    local out: { any } = {}
    for _, r in ipairs(rows or {}) do
        out[#out + 1] = {
            id = r.id,
            store_id = r.store_id,
            node_id = r.node_id,
            author_id = r.author_id,
            author_name = r.author_name,
            author_kind = r.author_kind,
            body = r.body,
            anchor_quote = (type(r.anchor_quote) == "string" and r.anchor_quote ~= "") and r.anchor_quote or nil,
            resolved = is_true(r.resolved),
            resolved_by = r.resolved_by,
            resolved_at = r.resolved_at,
            created_at = r.created_at,
        }
    end
    return out, nil
end

function M.create_comment(store_id: string, node_id: string, opts: any): (any?, error?)
    if not uuid.validate(node_id) then
        return nil, errors.new({ kind = errors.INVALID, message = "valid node_id is required" })
    end
    local req = type(opts) == "table" and opts or {}
    local body = trim(type(req.body) == "string" and req.body or "")
    if body == "" or #body > MAX_COMMENT_BYTES then
        return nil, errors.new({ kind = errors.INVALID, message = "comment body must be 1..8192 bytes" })
    end
    local author_kind = (req.author_kind == "agent" or req.author_kind == "system") and req.author_kind or "human"
    local author_name = trim(type(req.author_name) == "string" and req.author_name or "Member")
    if author_name == "" then author_name = "Member" end
    local quote = type(req.anchor_quote) == "string" and trim(req.anchor_quote):sub(1, MAX_QUOTE_BYTES) or nil

    local db, err = ops.get_db()
    if err or not db then return nil, err end
    local db_type, dt_err = ops.get_db_type(db)
    if dt_err then db:release(); return nil, dt_err end
    local id = uuid.v7()
    local ts = now_iso()
    local _, ins_err = db:execute([[
        INSERT INTO kb10_document_comments
            (id, store_id, node_id, author_id, author_name, author_kind, body, anchor_quote, resolved, created_at)
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
    ]], {
        id, store_id, node_id, null_or_str(req.author_id), author_name, author_kind,
        body, null_or_str(quote), bool_param(db_type, false), ts,
    })
    db:release()
    if ins_err then return nil, errors.wrap(ins_err, "failed to create comment") end
    return {
        id = id,
        store_id = store_id,
        node_id = node_id,
        author_id = req.author_id,
        author_name = author_name,
        author_kind = author_kind,
        body = body,
        anchor_quote = quote,
        resolved = false,
        created_at = ts,
    }, nil
end

function M.resolve_comment(store_id: string, node_id: string, comment_id: string, resolved: boolean, actor_id: string?): (boolean?, error?)
    if not uuid.validate(node_id) or not uuid.validate(comment_id) then
        return nil, errors.new({ kind = errors.INVALID, message = "valid node_id and comment_id are required" })
    end
    local db, err = ops.get_db()
    if err or not db then return nil, err end
    local db_type, dt_err = ops.get_db_type(db)
    if dt_err then db:release(); return nil, dt_err end
    local ts = resolved and now_iso() or nil
    local res, u_err = db:execute([[
        UPDATE kb10_document_comments
        SET resolved = $1, resolved_by = $2, resolved_at = $3
        WHERE store_id = $4 AND node_id = $5 AND id = $6
    ]], { bool_param(db_type, resolved), resolved and null_or_str(actor_id) or sql.as.null(), null_or_str(ts), store_id, node_id, comment_id })
    db:release()
    if u_err then return nil, errors.wrap(u_err, "failed to update comment") end
    if tonumber(res and res.rows_affected or 0) == 0 then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "comment not found" })
    end
    return true, nil
end

function M.batch_pending_suggestion_counts(store_id: string, node_ids: { string }): ({ [string]: integer }?, error?)
    local out: { [string]: integer } = {}
    if #node_ids == 0 then return out, nil end
    local db, err = ops.get_db()
    if err or not db then return nil, err end
    local params: { any } = { store_id }
    for _, id in ipairs(node_ids) do params[#params + 1] = id end
    local rows, q_err = db:query([[
        SELECT node_id, COUNT(*) AS cnt
        FROM kb10_document_suggestions
        WHERE store_id = $1 AND status = 'pending' AND node_id IN (]] .. ops.placeholders(#node_ids, 2) .. [[)
        GROUP BY node_id
    ]], params)
    db:release()
    if q_err then return nil, errors.wrap(q_err, "failed to count pending suggestions") end
    for _, r in ipairs(rows or {}) do
        out[r.node_id] = tonumber(r.cnt) or 0
    end
    return out, nil
end

return M
