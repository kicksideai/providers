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
local document_live = require("document_live")
local library_org = require("library_org")
local document_collab = require("document_collab")
local wiki_structure = require("wiki_structure")
local room_client = require("room_client")
local thread_ingest = require("thread_ingest")
local trim = require("text_trim").trim

local M = {}

local MAX_ACTOR_NAME_BYTES = 128

local function resolve_actor_name(actor: any, body_name: any): string?
    if actor then
        local meta = actor:meta()
        if type(meta) == "table" then
            local mname = trim(tostring(meta.name or meta.display_name or meta.email or ""))
            if mname ~= "" then return mname:sub(1, MAX_ACTOR_NAME_BYTES) end
        end
    end
    local name = type(body_name) == "string" and trim(body_name) or ""
    if name ~= "" and name ~= "You" and name ~= "Member" then return name:sub(1, MAX_ACTOR_NAME_BYTES) end
    return nil
end

local function resolve_actor_kind(actor: any): string
    if actor then
        local meta = actor:meta()
        if type(meta) == "table" and (meta.kind == "agent" or meta.is_agent == true or meta.type == "agent") then
            return "agent"
        end
        local aid = actor:id()
        if type(aid) == "string" and aid:sub(1, 6) == "agent:" then
            return "agent"
        end
    end
    return "human"
end

local function reply_error(res: any, err: any)
    local status = http_errors.classify(err)
    local details = type(err) == "userdata" and err:details() or nil
    if type(details) == "table" and details.code == "payload_too_large" then
        status = 413
    end
    local msg = request.safe_error(status, err, "kb10 documents request failed")
    local body: { [string]: any } = { success = false, error = msg }
    if type(details) == "table" then
        if details.code then body.code = details.code end
        if status < 500 then
            if details.current_version ~= nil then body.current_version = details.current_version end
            if details.expected_version ~= nil then body.expected_version = details.expected_version end
            if details.current_content ~= nil then body.current_content = details.current_content end
            if details.current_title ~= nil then body.current_title = details.current_title end
        end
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
    local actor_id = actor and actor:id() or nil
    local actor_kind = resolve_actor_kind(actor)
    local actor_name = resolve_actor_name(actor, body.actor_name)
    local content = body.content
    local title = body.title
    if type(body.template_id) == "string" and uuid.validate(trim(body.template_id)) then
        local tpl, tpl_err = documents.get(store_row.id, trim(body.template_id))
        if tpl_err or not tpl then reply_error(res, tpl_err or errors.new({ kind = errors.NOT_FOUND, message = "template not found" })); return end
        if type(content) ~= "string" or content == "" then content = tpl.content end
        if type(title) ~= "string" or trim(title) == "" then title = tpl.title end
    end
    local saved, create_err = documents.create(store_row.id, {
        title = title,
        content = content,
        content_type = body.content_type,
        external_id = body.external_id,
        author_kind = actor_kind,
        actor_id = actor_id,
    })
    if create_err or not saved then reply_error(res, create_err); return end

    local org_opts: { [string]: any } = {
        last_editor_id = actor_id,
        last_editor_name = actor_name,
        last_editor_kind = actor_kind,
    }
    if type(body.folder_id) == "string" and trim(body.folder_id) ~= "" then
        org_opts.folder_id = trim(body.folder_id)
    end
    if type(body.is_template) == "boolean" then
        org_opts.is_template = body.is_template
    end
    local org_row = library_org.update_document_org(store_row.id, saved.node_id, org_opts)

    -- Optional Wiki topic placement: attach the newly created page directly to
    -- the requested non-root concept so it appears under that topic right away.
    local attached_concept_id: string? = nil
    if type(body.concept_id) == "string" then
        local cid = trim(body.concept_id)
        if cid ~= "" and uuid.validate(cid) then
            local target = store.get_node(store_row.id, cid)
            local target_meta = type(target) == "table" and type(target.metadata) == "table" and target.metadata or {}
            if type(target) == "table" and target.node_type == "concept" and target_meta.is_root ~= true then
                local edge_id = store.insert_edge(store_row.id, {
                    from_node_id = saved.node_id,
                    to_node_id = cid,
                    edge_type = "categorized_as",
                    metadata = { manual = true },
                })
                if edge_id then attached_concept_id = cid end
            end
        end
    end

    -- Optional Wiki page hierarchy metadata + deterministic heading/link sync.
    local wiki_meta: any = nil
    if body.parent_page_id ~= nil or body.position ~= nil or body.icon ~= nil or body.is_home ~= nil or body.pinned ~= nil then
        wiki_meta = wiki_structure.upsert_page_meta(store_row.id, saved.node_id, {
            parent_page_id = body.parent_page_id,
            position = body.position,
            icon = body.icon,
            is_home = body.is_home,
            pinned = body.pinned,
        })
    end
    wiki_structure.sync_document(store_row.id, saved.node_id, saved.content)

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
            concept_id = attached_concept_id,
            parent_page_id = wiki_meta and wiki_meta.parent_page_id or nil,
            position = wiki_meta and wiki_meta.position or 0,
            icon = wiki_meta and wiki_meta.icon or "",
            is_home = wiki_meta and wiki_meta.is_home == true or false,
            pinned = wiki_meta and wiki_meta.pinned == true or false,
            folder_id = org_row and org_row.folder_id or nil,
            is_template = org_row and org_row.is_template == true or false,
            trashed_at = org_row and org_row.trashed_at or nil,
            last_editor_name = org_row and org_row.last_editor_name or nil,
            last_editor_kind = org_row and org_row.last_editor_kind or nil,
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
    local org = library_org.get_document_org(store_row.id, node_id)
    local sug_counts = document_collab.batch_pending_suggestion_counts(store_row.id, { node_id })
    if type(org) == "table" then
        doc.folder_id = org.folder_id
        doc.is_template = org.is_template == true
        doc.trashed_at = org.trashed_at
        doc.last_editor_id = org.last_editor_id
        doc.last_editor_name = org.last_editor_name
        doc.last_editor_kind = org.last_editor_kind
    end
    doc.pending_suggestions = sug_counts and sug_counts[node_id] or 0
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
    local actor_id = actor and actor:id() or nil
    local actor_kind = resolve_actor_kind(actor)
    local actor_name = resolve_actor_name(actor, body.actor_name)
    local saved, edit_err = documents.edit(store_row.id, node_id, {
        title = body.title,
        content = body.content,
        content_type = body.content_type,
        expected_version = body.expected_version,
        author_kind = actor_kind,
        actor_id = actor_id,
    })
    if edit_err or not saved then reply_error(res, edit_err); return end
    library_org.touch_editor(store_row.id, node_id, actor_id, actor_name, actor_kind)
    wiki_structure.sync_document(store_row.id, node_id, saved.content)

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
    local actor_id = actor and actor:id() or nil
    local saved, rest_err = documents.restore(store_row.id, node_id, target_version, expected_version, actor_id)
    if rest_err or not saved then reply_error(res, rest_err); return end

    library_org.touch_editor(store_row.id, node_id, actor_id, resolve_actor_name(actor, body.actor_name), resolve_actor_kind(actor))
    wiki_structure.sync_document(store_row.id, node_id, saved.content)
    -- Reset live CRDT room / stored live state so open & subsequent editors pick up the restored content.
    document_live.clear(store_row.id, node_id)
    room_client.call_if_active(store_row.id, node_id, "reset_live", {
        content = saved.content,
        title = saved.title,
        version = saved.version,
    })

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
