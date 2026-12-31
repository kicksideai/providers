-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Durable persistence for live CRDT document snapshots (kb10_document_live) and
-- append-only binary deltas (kb10_document_updates) with SQLite/PostgreSQL
-- native binary parity (BLOB / BYTEA via sql.as.binary) and DB-enforced
-- monotonic sequence fencing PRIMARY KEY (store_id, node_id, seq).

local sql = require("sql")
local uuid = require("uuid")
local ops = require("kb10_ops")
local trim = require("text_trim").trim

local M = {}

local MAX_CATCHUP_UPDATES = 2000

local function invalid(message: string): error
    return errors.new({ kind = errors.INVALID, retryable = false, message = message })
end

-- Runtime helper for BYTEA/BLOB bindings (sql.as.binary exists at runtime in
-- Wippy 0.3.66a+ even where the static sql.as stub omits the field).
local function as_binary(bytes: string): any
    local binary_fn: (string) -> any = (sql.as :: any)["binary"]
    return binary_fn(bytes)
end

local function fail_tx(tx: any, db: any, err: any): (nil, any)
    tx:rollback()
    db:release()
    return nil, err
end

local function valid_ids(store_id: any, node_id: any): boolean
    return type(store_id) == "string" and store_id ~= ""
        and type(node_id) == "string" and uuid.validate(node_id)
end

-- Load the compacted snapshot row (if any) plus all uncompacted deltas
-- (seq > compacted_seq, ordered ascending by seq).
function M.load(store_id: string, node_id: string): (any?, error?)
    if not valid_ids(store_id, node_id) then
        return nil, invalid("valid store_id and node_id are required")
    end
    local db, db_err = ops.get_db()
    if db_err or not db then return nil, db_err end

    local live_rows, l_err = db:query([[SELECT snapshot, compacted_seq, head_seq, settled_version, settled_seq
        FROM kb10_document_live WHERE store_id = $1 AND node_id = $2]], { store_id, node_id })
    if l_err then db:release(); return nil, errors.wrap(l_err, "failed to load live document state") end

    local live = live_rows and live_rows[1] or nil
    local compacted_seq = live and tonumber(live.compacted_seq) or 0
    local head_seq = live and tonumber(live.head_seq) or 0
    local settled_version = live and tonumber(live.settled_version) or 0
    local settled_seq = live and tonumber(live.settled_seq) or 0
    local snapshot = live and type(live.snapshot) == "string" and live.snapshot or ""

    local upd_rows, u_err = db:query([[SELECT seq, actor_id, author_kind, update_bytes, byte_size
        FROM kb10_document_updates
        WHERE store_id = $1 AND node_id = $2 AND seq > $3
        ORDER BY seq ASC LIMIT $4]], { store_id, node_id, compacted_seq, MAX_CATCHUP_UPDATES })
    db:release()
    if u_err then return nil, errors.wrap(u_err, "failed to load uncompacted document updates") end

    local updates = {}
    local pending_bytes = 0
    for _, r in ipairs(upd_rows or {}) do
        local s = tonumber(r.seq) or 0
        if s > head_seq then head_seq = s end
        local raw = type(r.update_bytes) == "string" and r.update_bytes or ""
        local bsize = tonumber(r.byte_size) or #raw
        pending_bytes = pending_bytes + bsize
        updates[#updates + 1] = {
            seq = s,
            actor_id = r.actor_id,
            author_kind = tostring(r.author_kind or "human"),
            update_bytes = raw,
            byte_size = bsize,
        }
    end

    return {
        exists = live ~= nil,
        snapshot = snapshot,
        compacted_seq = compacted_seq,
        head_seq = head_seq,
        settled_version = settled_version,
        settled_seq = settled_seq,
        updates = updates,
        pending_count = #updates,
        pending_bytes = pending_bytes,
    }, nil
end

-- Seed an initial compacted snapshot row if none exists yet (idempotent).
function M.seed_snapshot(store_id: string, node_id: string, snapshot: string, settled_version: integer?): (boolean?, error?)
    if not valid_ids(store_id, node_id) then return nil, invalid("valid store_id and node_id are required") end
    if type(snapshot) ~= "string" then return nil, invalid("snapshot must be binary string") end
    local sv = math.tointeger(settled_version) or 0

    local db, db_err = ops.get_db()
    if db_err or not db then return nil, db_err end
    local _, err = db:execute([[INSERT INTO kb10_document_live
        (store_id, node_id, snapshot, compacted_seq, head_seq, settled_version, settled_seq)
        VALUES ($1, $2, $3, 0, 0, $4, 0)
        ON CONFLICT (store_id, node_id) DO NOTHING]],
        { store_id, node_id, as_binary(snapshot), sv })
    db:release()
    if err then return nil, errors.wrap(err, "failed to seed live snapshot") end
    return true, nil
end

-- Race-free CAS seed: stores initial Yjs snapshot ONLY if no non-empty
-- snapshot and no deltas exist yet. Returns true if this caller won the seed,
-- false if an existing live state was already present.
function M.seed_snapshot_cas(store_id: string, node_id: string, snapshot: string, settled_version: integer?): (boolean?, error?)
    if not valid_ids(store_id, node_id) then return nil, invalid("valid store_id and node_id are required") end
    if type(snapshot) ~= "string" or #snapshot == 0 then return nil, invalid("non-empty snapshot required") end
    local sv = math.tointeger(settled_version) or 0

    local db, db_err = ops.get_db()
    if db_err or not db then return nil, db_err end
    local tx, tx_err = db:begin()
    if tx_err or not tx then db:release(); return nil, errors.wrap(tx_err or "tx begin failed", "failed to begin seed tx") end

    local ins_res, ins_err = tx:execute([[INSERT INTO kb10_document_live
        (store_id, node_id, snapshot, compacted_seq, head_seq, settled_version, settled_seq)
        VALUES ($1, $2, $3, 0, 0, $4, 0)
        ON CONFLICT (store_id, node_id) DO NOTHING]],
        { store_id, node_id, as_binary(snapshot), sv })
    if ins_err then return fail_tx(tx, db, errors.wrap(ins_err, "failed to insert live seed")) end

    local won = ins_res ~= nil and tonumber(ins_res.rows_affected) == 1
    if not won then
        local upd_res, upd_err = tx:execute([[UPDATE kb10_document_live
            SET snapshot = $1, settled_version = $2, updated_at = CURRENT_TIMESTAMP
            WHERE store_id = $3 AND node_id = $4 AND head_seq = 0 AND compacted_seq = 0 AND length(snapshot) = 0]],
            { as_binary(snapshot), sv, store_id, node_id })
        if upd_err then return fail_tx(tx, db, errors.wrap(upd_err, "failed to update empty live seed")) end
        won = upd_res ~= nil and tonumber(upd_res.rows_affected) == 1
    end

    local _, commit_err = tx:commit()
    if commit_err then return fail_tx(tx, db, errors.wrap(commit_err, "failed to commit seed")) end
    db:release()
    return won, nil
end

-- Clear live CRDT state (used when restoring a historical version so the next
-- open cleanly re-seeds from the restored Markdown snapshot).
function M.clear(store_id: string, node_id: string): (boolean?, error?)
    if not valid_ids(store_id, node_id) then return nil, invalid("valid store_id and node_id are required") end
    local db, db_err = ops.get_db()
    if db_err or not db then return nil, db_err end
    local tx, tx_err = db:begin()
    if tx_err or not tx then db:release(); return nil, tx_err end
    local _, d1 = tx:execute("DELETE FROM kb10_document_updates WHERE store_id = $1 AND node_id = $2", { store_id, node_id })
    if d1 then return fail_tx(tx, db, d1) end
    local _, d2 = tx:execute("DELETE FROM kb10_document_live WHERE store_id = $1 AND node_id = $2", { store_id, node_id })
    if d2 then return fail_tx(tx, db, d2) end
    local _, c_err = tx:commit()
    if c_err then return fail_tx(tx, db, c_err) end
    db:release()
    return true, nil
end

local function seq_conflict(seq: integer): error
    return errors.new({
        kind = errors.CONFLICT,
        retryable = true,
        message = "live update sequence conflict at seq " .. tostring(seq),
        details = { code = "seq_conflict", seq = seq },
    })
end

-- O(|delta|) hot-path durable append: inserts ONE binary delta row at `seq`
-- and advances kb10_document_live.head_seq atomically. The split-brain DB fence
-- is PRIMARY KEY (store_id, node_id, seq) for uncompacted deltas and
-- compacted_seq for the numbers whose rows compaction has merged and deleted.
function M.append_update(store_id: string, node_id: string, seq: integer, actor_id: string?, author_kind: string?, update_bytes: string): (boolean?, error?)
    if not valid_ids(store_id, node_id) then return nil, invalid("valid store_id and node_id are required") end
    local s = math.tointeger(seq)
    if not s or s < 1 then return nil, invalid("seq must be a positive integer") end
    if type(update_bytes) ~= "string" or #update_bytes == 0 then
        return nil, invalid("update_bytes must be non-empty binary string")
    end
    local kind = trim(author_kind)
    if kind == "" then kind = "human" end
    local actor = trim(actor_id)
    local actor_param: any = actor ~= "" and actor or sql.as.null()

    local db, db_err = ops.get_db()
    if db_err or not db then return nil, db_err end
    local tx, tx_err = db:begin()
    if tx_err or not tx then db:release(); return nil, errors.wrap(tx_err or "tx begin failed", "failed to begin live append tx") end

    -- Ensure parent live row exists before inserting delta.
    local _, live_err = tx:execute([[INSERT INTO kb10_document_live
        (store_id, node_id, snapshot, compacted_seq, head_seq, settled_version, settled_seq)
        VALUES ($1, $2, $3, 0, 0, 0, 0)
        ON CONFLICT (store_id, node_id) DO NOTHING]],
        { store_id, node_id, as_binary("") })
    if live_err then return fail_tx(tx, db, errors.wrap(live_err, "failed to ensure live document row")) end

    -- Monotonic sequence fence: duplicate (store_id, node_id, seq) fails here!
    local _, ins_err = tx:execute([[INSERT INTO kb10_document_updates
        (store_id, node_id, seq, actor_id, author_kind, update_bytes, byte_size)
        VALUES ($1, $2, $3, $4, $5, $6, $7)]],
        { store_id, node_id, s, actor_param, kind, as_binary(update_bytes), #update_bytes })
    if ins_err then return fail_tx(tx, db, seq_conflict(s)) end

    local res, upd_err = tx:execute([[UPDATE kb10_document_live
        SET head_seq = CASE WHEN head_seq < $1 THEN $1 ELSE head_seq END,
            updated_at = CURRENT_TIMESTAMP
        WHERE store_id = $2 AND node_id = $3 AND compacted_seq < $1]], { s, store_id, node_id })
    if upd_err then return fail_tx(tx, db, errors.wrap(upd_err, "failed to advance live head_seq")) end
    if not res or tonumber(res.rows_affected) ~= 1 then return fail_tx(tx, db, seq_conflict(s)) end

    local _, commit_err = tx:commit()
    if commit_err then return fail_tx(tx, db, errors.wrap(commit_err, "failed to commit live update")) end
    db:release()
    return true, nil
end

-- Cold-path compaction: stores the merged binary snapshot with CAS on
-- compacted_seq and head_seq, so the snapshot covers every stored delta, and
-- deletes compacted delta rows (seq <= compacted_seq).
function M.compact(store_id: string, node_id: string, snapshot: string, compacted_seq: integer): (boolean?, error?)
    if not valid_ids(store_id, node_id) then return nil, invalid("valid store_id and node_id are required") end
    local cseq = math.tointeger(compacted_seq)
    if not cseq or cseq < 0 then return nil, invalid("compacted_seq must be >= 0") end
    if type(snapshot) ~= "string" then return nil, invalid("snapshot must be binary string") end

    local db, db_err = ops.get_db()
    if db_err or not db then return nil, db_err end
    local tx, tx_err = db:begin()
    if tx_err or not tx then db:release(); return nil, errors.wrap(tx_err or "tx begin failed", "failed to begin compaction tx") end

    local res, upd_err = tx:execute([[UPDATE kb10_document_live
        SET snapshot = $1,
            compacted_seq = $2,
            head_seq = $2,
            updated_at = CURRENT_TIMESTAMP
        WHERE store_id = $3 AND node_id = $4 AND compacted_seq <= $2 AND head_seq <= $2]],
        { as_binary(snapshot), cseq, store_id, node_id })
    if upd_err then return fail_tx(tx, db, errors.wrap(upd_err, "failed to store compacted snapshot")) end
    if not res or tonumber(res.rows_affected) ~= 1 then
        return fail_tx(tx, db, errors.new({
            kind = errors.CONFLICT,
            retryable = true,
            message = "compaction superseded by a newer live sequence",
            details = { code = "compaction_conflict", compacted_seq = cseq },
        }))
    end

    local _, del_err = tx:execute([[DELETE FROM kb10_document_updates
        WHERE store_id = $1 AND node_id = $2 AND seq <= $3]], { store_id, node_id, cseq })
    if del_err then return fail_tx(tx, db, errors.wrap(del_err, "failed to prune compacted updates")) end

    local _, commit_err = tx:commit()
    if commit_err then return fail_tx(tx, db, errors.wrap(commit_err, "failed to commit compaction")) end
    db:release()
    return true, nil
end

function M.mark_settled(store_id: string, node_id: string, settled_version: integer, settled_seq: integer): (boolean?, error?)
    if not valid_ids(store_id, node_id) then return nil, invalid("valid store_id and node_id are required") end
    local db, db_err = ops.get_db()
    if db_err or not db then return nil, db_err end
    local _, err = db:execute([[UPDATE kb10_document_live
        SET settled_version = $1, settled_seq = $2, updated_at = CURRENT_TIMESTAMP
        WHERE store_id = $3 AND node_id = $4]], { settled_version, settled_seq, store_id, node_id })
    db:release()
    if err then return nil, errors.wrap(err, "failed to mark settled version") end
    return true, nil
end

-- Indexed catch-up query for reconnecting clients (uses idx_kb10_doc_updates_catchup).
function M.list_updates_after(store_id: string, node_id: string, after_seq: integer): (any?, error?)
    if not valid_ids(store_id, node_id) then return nil, invalid("valid store_id and node_id are required") end
    local after = math.tointeger(after_seq) or 0
    if after < 0 then after = 0 end

    local db, db_err = ops.get_db()
    if db_err or not db then return nil, db_err end
    local live_rows, l_err = db:query([[SELECT snapshot, compacted_seq, head_seq, settled_version
        FROM kb10_document_live WHERE store_id = $1 AND node_id = $2]], { store_id, node_id })
    if l_err then db:release(); return nil, errors.wrap(l_err, "failed to read live metadata") end
    local live = live_rows and live_rows[1] or nil
    local compacted_seq = live and tonumber(live.compacted_seq) or 0
    local head_seq = live and tonumber(live.head_seq) or 0
    local need_snapshot = live ~= nil and (after == 0 or after < compacted_seq)
    local from_seq = need_snapshot and compacted_seq or after

    local rows, u_err = db:query([[SELECT seq, actor_id, author_kind, update_bytes
        FROM kb10_document_updates
        WHERE store_id = $1 AND node_id = $2 AND seq > $3
        ORDER BY seq ASC LIMIT $4]], { store_id, node_id, from_seq, MAX_CATCHUP_UPDATES })
    db:release()
    if u_err then return nil, errors.wrap(u_err, "failed to list catch-up updates") end

    local updates = {}
    for _, r in ipairs(rows or {}) do
        updates[#updates + 1] = {
            seq = tonumber(r.seq),
            actor_id = r.actor_id,
            author_kind = tostring(r.author_kind or "human"),
            update_bytes = type(r.update_bytes) == "string" and r.update_bytes or "",
        }
    end
    return {
        head_seq = head_seq,
        compacted_seq = compacted_seq,
        settled_version = live and tonumber(live.settled_version) or 0,
        snapshot = need_snapshot and (type(live.snapshot) == "string" and live.snapshot or "") or nil,
        updates = updates,
    }, nil
end

-- Low-pressure indexed query for orphaned dirty live documents
-- (uses partial index idx_kb10_doc_live_dirty WHERE head_seq > settled_seq).
function M.list_dirty_for_reconcile(cooldown_seconds: integer?, limit: integer?): ({ any }?, error?)
    local cd = math.tointeger(cooldown_seconds)
    if cd == nil then cd = 600 end
    if cd < 0 then cd = 0 end
    local lim = math.tointeger(limit) or 10
    if lim < 1 then lim = 1 end
    if lim > 50 then lim = 50 end

    local db, db_err = ops.get_db()
    if db_err or not db then return nil, db_err end
    local db_type, type_err = ops.get_db_type(db)
    if type_err then db:release(); return nil, type_err end

    local rows, q_err
    if db_type == sql.type.POSTGRES then
        rows, q_err = db:query([[SELECT l.store_id, l.node_id, l.head_seq, l.settled_seq, l.updated_at
            FROM kb10_document_live l
            INNER JOIN kb10_nodes n
                ON n.store_id = l.store_id AND n.id = l.node_id
               AND n.node_type = 'document' AND n.parent_id IS NULL
            WHERE l.head_seq > l.settled_seq
              AND l.updated_at <= (now() - ($1 * interval '1 second'))
            ORDER BY l.updated_at ASC
            LIMIT $2]], { cd, lim })
    else
        local modifier = "-" .. tostring(cd) .. " seconds"
        rows, q_err = db:query([[SELECT l.store_id, l.node_id, l.head_seq, l.settled_seq, l.updated_at
            FROM kb10_document_live l
            INNER JOIN kb10_nodes n
                ON n.store_id = l.store_id AND n.id = l.node_id
               AND n.node_type = 'document' AND n.parent_id IS NULL
            WHERE l.head_seq > l.settled_seq
              AND l.updated_at <= datetime('now', $1)
            ORDER BY l.updated_at ASC
            LIMIT $2]], { modifier, lim })
    end
    db:release()
    if q_err then return nil, errors.wrap(q_err, "failed to list dirty live documents") end

    local out: { any } = {}
    for _, r in ipairs(rows or {}) do
        out[#out + 1] = {
            store_id = tostring(r.store_id),
            node_id = tostring(r.node_id),
            head_seq = math.floor(tonumber(r.head_seq) or 0),
            settled_seq = math.floor(tonumber(r.settled_seq) or 0),
            updated_at = r.updated_at,
        }
    end
    return out, nil
end

return M
