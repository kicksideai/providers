-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- HTTP surface for editable Library/Wiki documents and immutable version history:
--   POST /kb10/{id}/documents                       (create v1 + queue index)
--   GET  /kb10/{id}/documents/{node_id}             (read current document + version)
--   PUT  /kb10/{id}/documents/{node_id}             (edit with expected_version CAS + queue re-index)
--   GET  /kb10/{id}/documents/{node_id}/versions    (paginated history or ?version=N)
--   POST /kb10/{id}/documents/{node_id}/restore     (restore target_version as new version)
--
-- All endpoints enforce component READ/WRITE access, UUID validation, store
-- scoping (no cross-KB node_id access), payload size bounds, and optimistic
-- concurrency (409 CONFLICT with latest version/content on stale writes).

local http = require("http")
local json = require("json")
local security = require("security")
local component = require("component")
local uuid = require("uuid")
local http_errors = require("http_errors")
local request = require("request")
local query_params = require("query_params")
local store = require("store")
local documents = require("documents")
local thread_ingest = require("thread_ingest")
local trim = require("text_trim").trim

local M = {}

local function reply_error(res: any, err: any)
    local status, classification = http_errors.classify(err)
    local details = type(err) == "userdata" and err:details() or nil
    if type(details) == "table" and details.code == "payload_too_large" then
        status = 413
    end
    local msg = classification.kind ~= nil and err:message() or tostring(err or "request failed")
    local body: { [string]: any } = { success = false, error = msg }
    if type(details) == "table" then
        if details.code then body.code = details.code end
        if details.current_version ~= nil then body.current_version = details.current_version end
        if details.expected_version ~= nil then body.expected_version = details.expected_version end
        if details.current_content ~= nil then body.current_content = details.current_content end
        if details.current_title ~= nil then body.current_title = details.current_title end
    end
    request.reply(res, status, body)
end

local function parse_json_body(req: any): ({ [string]: any }?, error?)
    local raw, raw_err = req:body()
    if raw_err or type(raw) ~= "string" then
        return nil, errors.new({ kind = errors.INVALID, message = "invalid request body" })
    end
    -- Reject obviously oversized JSON bodies before decoding (content limit + envelope).
    if #raw > documents.MAX_DOCUMENT_BYTES + 65536 then
        return nil, errors.new({
            kind = errors.INVALID,
            message = "request body exceeds maximum document size",
            details = { code = "payload_too_large", max_bytes = documents.MAX_DOCUMENT_BYTES },
        })
    end
    local decoded, dec_err = json.decode(raw)
    if dec_err or type(decoded) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "invalid JSON body" })
    end
    return decoded :: { [string]: any }, nil
end

local function resolve_store(kb_id: string): (any?, error?)
    local row, err = store.get_store(kb_id)
    if err or not row then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "knowledge base store not found" })
    end
    return row, nil
end

local function valid_node_id(req: any): (string?, error?)
    local node_id = trim(req:param("node_id"))
    if node_id == "" or not uuid.validate(node_id) then
        return nil, errors.new({ kind = errors.INVALID, message = "valid node_id is required" })
    end
    return node_id, nil
end

-- Queue a settled content.upserted event carrying preserved source provenance
-- (stripping stale per-event thread_event_id/seq so the new settled event
-- passes source_worker lineage checks) so selective re-embedding updates ONLY
-- changed chunks.
local function queue_settled(kb_id: string, saved: any): (any?, error?)
    local meta: { [string]: any } = {}
    for k, v in pairs(saved.metadata or {}) do
        if k ~= "thread_event_id" and k ~= "thread_event_seq" and k ~= "external_version" and k ~= "source_ref" then
            meta[k] = v
        end
    end
    local source_ref: { [string]: any } = {}
    if type(saved.metadata) == "table" and type(saved.metadata.source_ref) == "table" then
        for k, v in pairs(saved.metadata.source_ref) do
            if k ~= "thread_event_id" and k ~= "thread_event_seq" and k ~= "external_version" then
                source_ref[k] = v
            end
        end
    else
        source_ref.kind = "manual"
        source_ref.origin = "kb10.documents"
    end
    source_ref.title = saved.title
    source_ref.content_type = saved.content_type
    source_ref.external_id = saved.external_id
    source_ref.external_version = saved.external_version
    meta.source_ref = source_ref
    meta.external_version = saved.external_version
    return thread_ingest.append_content(kb_id, {
        content = saved.content,
        content_type = saved.content_type,
        title = saved.title,
        external_id = saved.external_id,
        external_version = saved.external_version,
        metadata = meta,
        source_ref = source_ref,
    })
end

function M.create()
    local res, kb_id, ctx_err = request.open(component.ACCESS.WRITE)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local req = http.request()
    local body, body_err = parse_json_body(req)
    if body_err or not body then reply_error(res, body_err); return end
    local store_row, store_err = resolve_store(kb_id)
    if store_err or not store_row then reply_error(res, store_err); return end

    local actor = security.actor()
    local saved, create_err = documents.create(store_row.id, {
        title = body.title,
        content = body.content,
        content_type = body.content_type,
        external_id = body.external_id,
        author_kind = body.author_kind or "human",
        actor_id = actor and actor:id() or nil,
    })
    if create_err or not saved then reply_error(res, create_err); return end

    local queued, queue_err = queue_settled(kb_id, saved)
    request.reply(res, http.STATUS.OK, {
        success = true,
        document = {
            id = saved.node_id,
            external_id = saved.external_id,
            title = saved.title,
            content = saved.content,
            content_type = saved.content_type,
            version = saved.version,
            external_version = saved.external_version,
            content_sha256 = saved.content_sha256,
            metadata = saved.metadata,
        },
        indexed_queued = queue_err == nil and queued ~= nil,
    })
end

function M.get()
    local res, kb_id, ctx_err = request.open(component.ACCESS.READ)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local req = http.request()
    local node_id, id_err = valid_node_id(req)
    if id_err or not node_id then reply_error(res, id_err); return end
    local store_row, store_err = resolve_store(kb_id)
    if store_err or not store_row then reply_error(res, store_err); return end

    local doc, doc_err = documents.get(store_row.id, node_id)
    if doc_err or not doc then reply_error(res, doc_err); return end
    request.reply(res, http.STATUS.OK, { success = true, document = doc })
end

function M.update()
    local res, kb_id, ctx_err = request.open(component.ACCESS.WRITE)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local req = http.request()
    local node_id, id_err = valid_node_id(req)
    if id_err or not node_id then reply_error(res, id_err); return end
    local body, body_err = parse_json_body(req)
    if body_err or not body then reply_error(res, body_err); return end
    local store_row, store_err = resolve_store(kb_id)
    if store_err or not store_row then reply_error(res, store_err); return end

    local actor = security.actor()
    local saved, edit_err = documents.edit(store_row.id, node_id, {
        title = body.title,
        content = body.content,
        content_type = body.content_type,
        expected_version = body.expected_version,
        author_kind = body.author_kind or "human",
        actor_id = actor and actor:id() or nil,
    })
    if edit_err or not saved then reply_error(res, edit_err); return end

    local queued, queue_err = queue_settled(kb_id, saved)
    request.reply(res, http.STATUS.OK, {
        success = true,
        document = {
            id = saved.node_id,
            external_id = saved.external_id,
            title = saved.title,
            content = saved.content,
            content_type = saved.content_type,
            version = saved.version,
            base_version = saved.base_version,
            external_version = saved.external_version,
            content_sha256 = saved.content_sha256,
            metadata = saved.metadata,
        },
        indexed_queued = queue_err == nil and queued ~= nil,
    })
end

function M.versions()
    local res, kb_id, ctx_err = request.open(component.ACCESS.READ)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local req = http.request()
    local node_id, id_err = valid_node_id(req)
    if id_err or not node_id then reply_error(res, id_err); return end
    local store_row, store_err = resolve_store(kb_id)
    if store_err or not store_row then reply_error(res, store_err); return end

    local raw_ver = trim(req:query("version"))
    if raw_ver ~= "" then
        local v = tonumber(raw_ver)
        if not v or v ~= math.floor(v) or v < 1 then
            query_params.bad_request(res, "version must be a positive integer")
            return
        end
        local snap, snap_err = documents.get_version(store_row.id, node_id, v :: integer)
        if snap_err or not snap then reply_error(res, snap_err); return end
        request.reply(res, http.STATUS.OK, { success = true, version = snap })
        return
    end

    local limit, lim_err = query_params.query_int(req, "limit", 50, 1, 100)
    if lim_err then query_params.bad_request(res, lim_err); return end
    local offset, off_err = query_params.query_int(req, "offset", 0, 0, nil)
    if off_err then query_params.bad_request(res, off_err); return end

    local page, list_err = documents.list_versions(store_row.id, node_id, limit, offset)
    if list_err or not page then reply_error(res, list_err); return end
    request.reply(res, http.STATUS.OK, {
        success = true,
        versions = page.versions,
        count = #page.versions,
        total = page.total,
    })
end

function M.restore()
    local res, kb_id, ctx_err = request.open(component.ACCESS.WRITE)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local req = http.request()
    local node_id, id_err = valid_node_id(req)
    if id_err or not node_id then reply_error(res, id_err); return end
    local body, body_err = parse_json_body(req)
    if body_err or not body then reply_error(res, body_err); return end
    local store_row, store_err = resolve_store(kb_id)
    if store_err or not store_row then reply_error(res, store_err); return end

    local target_version = math.tointeger(body.target_version or body.version)
    local expected_version = math.tointeger(body.expected_version)
    if not target_version or target_version < 1 then
        reply_error(res, errors.new({ kind = errors.INVALID, message = "target_version must be a positive integer" }))
        return
    end
    if expected_version == nil or expected_version < 0 then
        reply_error(res, errors.new({ kind = errors.INVALID, message = "expected_version must be an integer >= 0" }))
        return
    end

    local actor = security.actor()
    local saved, rest_err = documents.restore(store_row.id, node_id, target_version, expected_version, actor and actor:id() or nil)
    if rest_err or not saved then reply_error(res, rest_err); return end

    local queued, queue_err = queue_settled(kb_id, saved)
    request.reply(res, http.STATUS.OK, {
        success = true,
        document = {
            id = saved.node_id,
            external_id = saved.external_id,
            title = saved.title,
            content = saved.content,
            content_type = saved.content_type,
            version = saved.version,
            base_version = saved.base_version,
            restored_from_version = target_version,
            external_version = saved.external_version,
            content_sha256 = saved.content_sha256,
            metadata = saved.metadata,
        },
        indexed_queued = queue_err == nil and queued ~= nil,
    })
end

return M
