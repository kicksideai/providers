-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local component = require("component")
local ops = require("ops")
local store = require("store")
local uuid = require("uuid")

-- load_document(req, publication_id, include_metadata) -> the matching source
-- document row in one database query on one pooled connection (no TOCTOU gap
-- between finding the root id and reading its metadata).
local function load_document(req: any, publication_id: string?, include_metadata: boolean): (any?, error?)
    local _, access_err = component.validate_access(req.kb_id, component.ACCESS.WRITE)
    if access_err then return nil, access_err end
    local row, store_err = store.get_store(req.kb_id)
    if store_err then return nil, store_err end
    local binding = ops.source_binding(row.id, "knowledge.kb", req.external_id, req.kb_id)
    if not binding then return nil, errors.new({kind = errors.INVALID, message = "invalid source identity"}) end
    local db, db_err = ops.get_db()
    if db_err then return nil, db_err end
    local dialect, dialect_err = ops.get_db_type(db)
    if dialect_err then db:release(); return nil, dialect_err end
    local result, read_err
    if include_metadata then
        local rows, query_err = db:query("SELECT id, metadata FROM kb10_nodes WHERE " .. ops.SOURCE_BOUND ..
            " AND " .. ops.source_root_key(dialect) .. " = " ..
            ops.source_root_tuple(dialect, "$1, $2, $3, $4"),
            {row.id, binding.source_scope, binding.external_source, binding.external_id})
        if query_err then
            read_err = errors.wrap(query_err, "failed to read source document version")
        elseif rows and rows[1] then
            ops.decode_metadata(rows)
            result = rows[1]
        end
    else
        local id, find_err = ops.find_source_root_tx(db, dialect, row.id, binding, publication_id)
        if find_err then
            read_err = find_err
        elseif id then
            result = {id = id}
        end
    end
    local _, release_err = db:release()
    if read_err or release_err then return nil, read_err or release_err end
    return result, nil
end

local function identified(req: any): boolean
    return type(req.kb_id) == "string" and uuid.validate(req.kb_id)
        and type(req.external_id) == "string" and req.external_id ~= ""
end

local function matches(input: any): (any?, error?)
    local req = type(input) == "table" and input or {}
    if not identified(req) or type(req.publication_id) ~= "string" or not uuid.validate(req.publication_id) then
        return nil, errors.new({kind = errors.INVALID, message = "invalid Knowledge upload publication"})
    end
    local doc, err = load_document(req, req.publication_id, false)
    if err then return nil, err end
    return {current = doc ~= nil}, nil
end

-- current_version(input) -> whether a document holds the source identity, and
-- the external version of the text it holds.
local function current_version(input: any): (any?, error?)
    local req = type(input) == "table" and input or {}
    if not identified(req) then
        return nil, errors.new({kind = errors.INVALID, message = "invalid Knowledge document identity"})
    end
    local doc, err = load_document(req, nil, true)
    if err then return nil, err end
    if not doc then return {exists = false}, nil end
    local metadata = type(doc.metadata) == "table" and doc.metadata or {}
    return {exists = true, external_version = metadata.external_version}, nil
end

return {matches = matches, current_version = current_version}
