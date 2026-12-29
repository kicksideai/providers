-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- HTTP surface for document edit suggestions (Accept/Decline) and comments:
--   GET  /kb10/{id}/documents/{node_id}/suggestions
--   POST /kb10/{id}/documents/{node_id}/suggestions
--   POST /kb10/{id}/documents/{node_id}/suggestions/{suggestion_id}/resolve
--   GET  /kb10/{id}/documents/{node_id}/comments
--   POST /kb10/{id}/documents/{node_id}/comments
--   POST /kb10/{id}/documents/{node_id}/comments/{comment_id}/resolve

local http = require("http")
local json = require("json")
local security = require("security")
local component = require("component")
local uuid = require("uuid")
local http_errors = require("http_errors")
local request = require("request")
local store = require("store")
local documents = require("documents")
local document_collab = require("document_collab")
local library_org = require("library_org")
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
    if name ~= "" and name ~= "Member" and name ~= "You" then return name:sub(1, MAX_ACTOR_NAME_BYTES) end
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
    local msg = request.safe_error(status, err, "kb10 document_collab request failed")
    request.reply(res, status, { success = false, error = msg })
end

local function parse_json(req: any, max_bytes: integer?): ({ [string]: any }?, error?)
    local raw, r_err = req:body()
    if r_err or type(raw) ~= "string" then
        return nil, errors.new({ kind = errors.INVALID, message = "invalid request body" })
    end
    local limit = max_bytes or (1024 * 1024 + 65536)
    if #raw > limit then
        return nil, errors.new({ kind = errors.INVALID, message = "request body exceeds limit" })
    end
    if trim(raw) == "" then return {}, nil end
    local decoded, d_err = json.decode(raw)
    if d_err or type(decoded) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "invalid JSON body" })
    end
    return decoded :: { [string]: any }, nil
end

local function resolve_target(kb_id: string, req: any): (any?, string?, error?)
    local node_id = trim(req:param("node_id"))
    if not uuid.validate(node_id) then
        return nil, nil, errors.new({ kind = errors.INVALID, message = "valid node_id is required" })
    end
    local row, err = store.get_store(kb_id)
    if err or not row then
        return nil, nil, errors.new({ kind = errors.NOT_FOUND, message = "knowledge base store not found" })
    end
    return row, node_id, nil
end

local function queue_settled(kb_id: string, saved: any)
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
    thread_ingest.append_content(kb_id, {
        content = saved.content,
        content_type = saved.content_type,
        title = saved.title,
        external_id = saved.external_id,
        external_version = saved.external_version,
        metadata = meta,
        source_ref = source_ref,
    })
end

function M.list_suggestions()
    local res, kb_id, ctx_err = request.open(component.ACCESS.READ)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local req = http.request()
    local store_row, node_id, t_err = resolve_target(kb_id, req)
    if t_err or not store_row or not node_id then reply_error(res, t_err); return end
    local status_filter = trim(req:query("status"))
    local rows, err = document_collab.list_suggestions(store_row.id, node_id, status_filter ~= "" and status_filter or nil)
    if err then reply_error(res, err); return end
    request.reply(res, http.STATUS.OK, { success = true, suggestions = rows or {} })
end

function M.create_suggestion()
    local res, kb_id, ctx_err = request.open(component.ACCESS.WRITE)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local req = http.request()
    local store_row, node_id, t_err = resolve_target(kb_id, req)
    if t_err or not store_row or not node_id then reply_error(res, t_err); return end
    local body, b_err = parse_json(req)
    if b_err or not body then reply_error(res, b_err); return end
    local doc, doc_err = documents.get(store_row.id, node_id)
    if doc_err or not doc then reply_error(res, doc_err); return end

    local actor = security.actor()
    local sug, err = document_collab.create_suggestion(store_row.id, node_id, {
        author_id = actor and actor:id() or nil,
        author_name = resolve_actor_name(actor, body.author_name),
        author_kind = resolve_actor_kind(actor),
        summary = body.summary,
        base_version = tonumber(body.base_version) or doc.version or 0,
        proposed_content = body.proposed_content,
    })
    if err or not sug then reply_error(res, err); return end
    request.reply(res, http.STATUS.OK, { success = true, suggestion = sug })
end

function M.resolve_suggestion()
    local res, kb_id, ctx_err = request.open(component.ACCESS.WRITE)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local req = http.request()
    local store_row, node_id, t_err = resolve_target(kb_id, req)
    if t_err or not store_row or not node_id then reply_error(res, t_err); return end
    local suggestion_id = trim(req:param("suggestion_id"))
    if not uuid.validate(suggestion_id) then
        reply_error(res, errors.new({ kind = errors.INVALID, message = "valid suggestion_id is required" }))
        return
    end
    local body, b_err = parse_json(req, 65536)
    if b_err or not body then reply_error(res, b_err); return end

    local actor = security.actor()
    local actor_id = actor and actor:id() or nil
    local decision = trim(type(body.decision) == "string" and body.decision or "")
    local resolved, err = document_collab.resolve_suggestion(store_row.id, node_id, suggestion_id, decision, actor_id)
    if err or not resolved then reply_error(res, err); return end

    local saved_doc = nil
    if decision == "accept" and body.apply_edit ~= false then
        local current, get_err = documents.get(store_row.id, node_id)
        if not get_err and current then
            local next_content = type(body.merged_content) == "string" and body.merged_content or resolved.proposed_content
            local saved, edit_err = documents.edit(store_row.id, node_id, {
                content = next_content,
                expected_version = current.version,
                actor_id = actor_id,
                author_kind = resolved.author_kind == "agent" and "agent" or "human",
            })
            if not edit_err and saved then
                library_org.touch_editor(store_row.id, node_id, actor_id, resolved.author_name, resolved.author_kind)
                queue_settled(kb_id, saved)
                saved_doc = {
                    id = saved.node_id,
                    version = saved.version,
                    content = saved.content,
                    title = saved.title,
                }
            end
        end
    end

    request.reply(res, http.STATUS.OK, {
        success = true,
        suggestion = resolved,
        document = saved_doc,
    })
end

function M.list_comments()
    local res, kb_id, ctx_err = request.open(component.ACCESS.READ)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local req = http.request()
    local store_row, node_id, t_err = resolve_target(kb_id, req)
    if t_err or not store_row or not node_id then reply_error(res, t_err); return end
    local include_resolved = req:query("include_resolved") == "true"
    local rows, err = document_collab.list_comments(store_row.id, node_id, include_resolved)
    if err then reply_error(res, err); return end
    request.reply(res, http.STATUS.OK, { success = true, comments = rows or {} })
end

function M.create_comment()
    local res, kb_id, ctx_err = request.open(component.ACCESS.WRITE)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local req = http.request()
    local store_row, node_id, t_err = resolve_target(kb_id, req)
    if t_err or not store_row or not node_id then reply_error(res, t_err); return end
    local body, b_err = parse_json(req, 32768)
    if b_err or not body then reply_error(res, b_err); return end
    local actor = security.actor()
    local comment, err = document_collab.create_comment(store_row.id, node_id, {
        author_id = actor and actor:id() or nil,
        author_name = resolve_actor_name(actor, body.author_name),
        author_kind = resolve_actor_kind(actor),
        body = body.body,
        anchor_quote = body.anchor_quote,
    })
    if err or not comment then reply_error(res, err); return end
    request.reply(res, http.STATUS.OK, { success = true, comment = comment })
end

function M.resolve_comment()
    local res, kb_id, ctx_err = request.open(component.ACCESS.WRITE)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local req = http.request()
    local store_row, node_id, t_err = resolve_target(kb_id, req)
    if t_err or not store_row or not node_id then reply_error(res, t_err); return end
    local comment_id = trim(req:param("comment_id"))
    if not uuid.validate(comment_id) then
        reply_error(res, errors.new({ kind = errors.INVALID, message = "valid comment_id is required" }))
        return
    end
    local body, b_err = parse_json(req, 4096)
    if b_err or not body then reply_error(res, b_err); return end
    local actor = security.actor()
    local resolved = body.resolved ~= false
    local ok, err = document_collab.resolve_comment(store_row.id, node_id, comment_id, resolved, actor and actor:id() or nil)
    if err or not ok then reply_error(res, err); return end
    request.reply(res, http.STATUS.OK, { success = true, id = comment_id, resolved = resolved })
end

return M
