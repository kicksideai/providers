-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local canonical = require("canonical")
local json = require("json")
local registry = require("registry")
local security = require("security")
local sql = require("sql")
local time = require("time")
local types = require("types")
local client_types = require("client_types")

local M = {}

local function failure(kind: string, code: string, message: string): error
    return errors.new({kind = kind, retryable = false, message = message, details = {code = code}})
end

function M.actor(): string?
    local actor = security.actor()
    if actor and actor:id() ~= "" then return actor:id() end
    return nil
end

local function database(): (sql.DB?, error?)
    local entry, err = registry.get("kickside.wordpress.persist:db")
    if err then return nil, err end
    local db_id = entry and entry.meta and entry.meta.db_id
    if type(db_id) ~= "string" or db_id == "" then
        return nil, failure(errors.UNAVAILABLE, "dependency_missing", "WordPress receipt storage is unavailable")
    end
    return sql.get(db_id)
end

local function replay(row: types.Row, payload_hash: string): (types.Reservation?, error?)
    if row.payload_hash ~= payload_hash then
        return nil, failure(errors.CONFLICT, "idempotency_conflict", "WordPress delivery identity or key was already used with different input")
    end
    if type(row.result_json) ~= "string" then
        return nil, failure(errors.CONFLICT, "effect_pending", "WordPress delivery is uncertain and will not be sent again")
    end
    return {key = row.delivery_key, stored = row.result_json}
end

local function find_delivery(db: sql.DB, key: string): (types.Row?, error?)
    local rows, err = db:query([[
        SELECT delivery_key,payload_hash,result_json FROM kickside_wordpress_receipt WHERE delivery_key=$1
    ]], {key})
    return rows and (rows[1] :: types.Row?), err
end

local function find_destination(db: sql.DB, component_id: string, request: types.Identity, identity: string): (types.Row?, error?)
    local rows, err = db:query([[
        SELECT delivery_key,payload_hash,result_json FROM kickside_wordpress_receipt
        WHERE component_id=$1 AND origin=$2 AND operation=$3 AND identity_hash=$4
        ORDER BY created_at, delivery_key LIMIT 1
    ]], {component_id, request.origin, request.operation, identity})
    return rows and (rows[1] :: types.Row?), err
end

local function reserve(db: sql.DB, conn: client_types.Conn, request: types.Request, body: unknown): (types.Reservation?, error?)
    local actor = M.actor()
    if not actor then return nil, failure(errors.PERMISSION_DENIED, "permission_denied", "A live KickSide actor is required") end
    local key = canonical.hash({conn.site_url, conn.component_id, request.origin, request.operation, request.idempotency_key})
    local identity = canonical.hash(request.identity_key)
    local payload_hash = canonical.hash({request.identity_key, body})
    if not key or not payload_hash or not identity then
        return nil, failure(errors.INVALID, "invalid_request", "Could not fingerprint WordPress delivery")
    end
    local row, read_err = find_delivery(db, key)
    if read_err then return nil, read_err end
    if row then return replay(row, payload_hash) end

    local destination_key
    if request.stable then
        -- Also recognize receipts created before the uniqueness constraint.
        row, read_err = find_destination(db, conn.component_id, request, identity)
        if read_err then return nil, read_err end
        if row then return replay(row, payload_hash) end
        destination_key = canonical.hash({conn.component_id, request.origin, request.operation, identity})
        if not destination_key then
            return nil, failure(errors.INVALID, "invalid_request", "Could not fingerprint WordPress destination")
        end
    end
    local inserted, err = db:query([[
        INSERT INTO kickside_wordpress_receipt
            (delivery_key,payload_hash,component_id,actor_id,origin,operation,identity_hash,created_at,destination_key)
        VALUES ($1,$2,$3,$4,$5,$6,$7,$8,NULLIF($9,'')) ON CONFLICT DO NOTHING
        RETURNING delivery_key
    ]], {key, payload_hash, conn.component_id, actor, request.origin, request.operation, identity,
        time.now():utc():format(time.RFC3339), destination_key or ""})
    if err then return nil, err end
    if #inserted == 1 then return {key = key} end

    row, read_err = find_delivery(db, key)
    if read_err then return nil, read_err end
    if not row and request.stable then
        row, read_err = find_destination(db, conn.component_id, request, identity)
        if read_err then return nil, read_err end
    end
    if row then return replay(row, payload_hash) end
    return nil, failure(errors.UNAVAILABLE, "provider_unavailable", "Could not read WordPress delivery receipt")
end

function M.reserve(conn: client_types.Conn, request: types.Request, body: unknown): (types.Reservation?, error?)
    local db, db_err = database()
    if not db then return nil, db_err end
    local reservation, err = reserve(db, conn, request, body)
    db:release()
    return reservation, err
end

function M.destination(conn: client_types.Conn, request: types.Identity): (string?, error?)
    local identity = canonical.hash(request.identity_key)
    if not identity then return nil, failure(errors.INVALID, "invalid_request", "Invalid WordPress destination identity") end
    local db, db_err = database()
    if not db then return nil, db_err end
    local row, err = find_destination(db, conn.component_id, request, identity)
    db:release()
    if err then return nil, err end
    if not row then return nil, failure(errors.NOT_FOUND, "not_found", "WordPress destination identity does not exist") end
    if not row.result_json then
        return nil, failure(errors.CONFLICT, "effect_pending", "WordPress destination receipt is uncertain")
    end
    return row.result_json
end

function M.abandon(key: string): boolean
    local db = database()
    if not db then return false end
    local deleted, err = db:query([[
        DELETE FROM kickside_wordpress_receipt WHERE delivery_key=$1 AND result_json IS NULL RETURNING delivery_key
    ]], {key})
    db:release()
    return err == nil and deleted ~= nil and #deleted == 1
end

function M.settle(key: string, result: unknown, audit: types.Audit?): boolean
    local encoded, encode_err = json.encode(result)
    if encode_err or not encoded then return false end
    local audit_json, audit_err = json.encode(audit or {})
    if audit_err or not audit_json then return false end
    local db = database()
    if not db then return false end
    local updated, err = db:query([[
        UPDATE kickside_wordpress_receipt SET result_json=$1,audit_json=$2
        WHERE delivery_key=$3 AND result_json IS NULL RETURNING delivery_key
    ]], {encoded, audit_json, key})
    db:release()
    return err == nil and updated ~= nil and #updated == 1
end

return M
