-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local canonical = require("canonical")
local json = require("json")
local registry = require("registry")
local security = require("security")
local sql = require("sql")
local time = require("time")

local M = {}

function M.actor(): string?
    local actor = security.actor()
    if actor and actor:id() ~= "" then return actor:id() end
    return nil
end

local function database(): any
    local entry = registry.get("kickside.wordpress.persist:db")
    if entry and entry.meta and type(entry.meta.db_id) == "string" then
        return sql.get(entry.meta.db_id)
    end
    return nil
end

function M.reserve(conn: any, request: any, body: any): (any?, string?)
    local actor = M.actor()
    if not actor then return nil, "A live KickSide actor is required" end
    local key = canonical.hash({conn.site_url, conn.component_id, request.origin, request.operation, request.idempotency_key})
    local identity_hash = canonical.hash(request.identity_key)
    local payload_hash = canonical.hash({request.identity_key, body})
    if not key or not payload_hash or not identity_hash then return nil, "Could not fingerprint WordPress delivery" end
    local db = database()
    if not db then return nil, "WordPress receipt storage is unavailable" end
    local inserted, err = db:query([[
        INSERT INTO kickside_wordpress_receipt
            (delivery_key,payload_hash,component_id,actor_id,origin,operation,identity_hash,created_at)
        VALUES ($1,$2,$3,$4,$5,$6,$7,$8) ON CONFLICT (delivery_key) DO NOTHING
        RETURNING delivery_key
    ]], {key, payload_hash, conn.component_id, actor, request.origin, request.operation, identity_hash,
        time.now():utc():format(time.RFC3339)})
    if err or not inserted then return nil, "Could not reserve WordPress delivery" end
    if #inserted == 1 then return {key = key} end
    local rows, read_err = db:query("SELECT payload_hash,result_json FROM kickside_wordpress_receipt WHERE delivery_key=$1", {key})
    local row = not read_err and rows and rows[1]
    if not row then return nil, "Could not read WordPress delivery receipt" end
    if row.payload_hash ~= payload_hash then return nil, "WordPress idempotency key was already used with different input" end
    if type(row.result_json) ~= "string" then return nil, "WordPress delivery is uncertain and will not be sent again" end
    local result = json.decode(row.result_json)
    if type(result) ~= "table" then return nil, "Could not read WordPress delivery receipt" end
    return {key = key, result = result}
end

function M.settle(key: string, result: any): boolean
    local db = database()
    local encoded = json.encode(result)
    if not db or not encoded then return false end
    local updated, err = db:query([[
        UPDATE kickside_wordpress_receipt SET result_json=$1
        WHERE delivery_key=$2 AND result_json IS NULL RETURNING delivery_key
    ]], {encoded, key})
    return err == nil and updated ~= nil and #updated == 1
end

return M
