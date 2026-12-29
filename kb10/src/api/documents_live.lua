-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Live collaboration HTTP endpoints backed by per-document kickside.kb10.engine.live:doc_room actors:
--   POST /kb10/{id}/documents/{node_id}/live/join       (READ ACL; returns snapshot/diff + head_seq)
--   POST /kb10/{id}/documents/{node_id}/live/updates    (WRITE ACL; O(|delta|) hot-path apply_update)
--   GET  /kb10/{id}/documents/{node_id}/live/updates    (READ ACL; indexed catch-up after=seq)
--   POST /kb10/{id}/documents/{node_id}/live/presence   (READ ACL; server-stamped subscriber fanout)
--   POST /kb10/{id}/documents/{node_id}/live/leave      (READ ACL; unsubscribe + arm idle exit)
--   POST /kb10/{id}/documents/{node_id}/live/settle     (WRITE ACL; settle to version + selective re-embed)

local http = require("http")
local json = require("json")
local base64 = require("base64")
local security = require("security")
local component = require("component")
local uuid = require("uuid")
local http_errors = require("http_errors")
local request = require("request")
local query_params = require("query_params")
local store = require("store")
local document_live = require("document_live")
local wiki_structure = require("wiki_structure")
local room_client = require("room_client")
local yrs = require("yrs_engine")
local trim = require("text_trim").trim

local M = {}

local MAX_JSON_ENVELOPE = 128 * 1024

local function reply_error(res: any, err: any, fallback_status: number?)
    if type(err) == "userdata" then
        local status = http_errors.classify(err)
        local details = err:details()
        if type(details) == "table" and details.code == "payload_too_large" then status = 413 end
        request.reply(res, status, {
            success = false,
            error = request.safe_error(status, err, "kb10 documents_live request failed"),
            code = type(details) == "table" and details.code or nil,
        })
        return
    end
    local status = fallback_status or http.STATUS.BAD_REQUEST
    request.reply(res, status, {
        success = false,
        error = request.safe_error(status, err, "kb10 documents_live request failed"),
    })
end

local function room_reply_status(code: any): number
    if code == "permission_denied" then return http.STATUS.FORBIDDEN end
    if code == "payload_too_large" then return 413 end
    if code == "backpressure" then return 503 end
    if code == "seq_conflict" then return http.STATUS.CONFLICT end
    if code == "invalid" or code == "invalid_crdt_update" then return http.STATUS.BAD_REQUEST end
    return http.STATUS.INTERNAL_ERROR
end

local function parse_body(req: any, max_bytes: integer?): ({ [string]: any }?, error?)
    local raw, raw_err = req:body()
    if raw_err or type(raw) ~= "string" then
        return nil, errors.new({ kind = errors.INVALID, message = "invalid request body" })
    end
    local limit = max_bytes or MAX_JSON_ENVELOPE
    if #raw > limit then
        return nil, errors.new({
            kind = errors.INVALID,
            message = "request payload exceeds limit",
            details = { code = "payload_too_large", max_bytes = limit },
        })
    end
    if trim(raw) == "" then return {}, nil end
    local decoded, dec_err = json.decode(raw)
    if dec_err or type(decoded) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "invalid JSON body" })
    end
    return decoded :: { [string]: any }, nil
end

local function resolve_target(kb_id: string, req: any): (any?, string?, error?)
    local node_id = trim(req:param("node_id"))
    if node_id == "" or not uuid.validate(node_id) then
        return nil, nil, errors.new({ kind = errors.INVALID, message = "valid node_id is required" })
    end
    local row, err = store.get_store(kb_id)
    if err or not row then
        return nil, nil, errors.new({ kind = errors.NOT_FOUND, message = "knowledge base store not found" })
    end
    return row, node_id, nil
end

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
    if name ~= "" and name ~= "You" then return name:sub(1, MAX_ACTOR_NAME_BYTES) end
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

function M.join()
    local res, kb_id, ctx_err = request.open(component.ACCESS.READ)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local req = http.request()
    local store_row, node_id, t_err = resolve_target(kb_id, req)
    if t_err or not store_row or not node_id then reply_error(res, t_err); return end
    local body, b_err = parse_body(req, MAX_JSON_ENVELOPE)
    if b_err or not body then reply_error(res, b_err); return end

    local can_write = select(1, request.validate_access(kb_id, component.ACCESS.WRITE)) == true
    local actor = security.actor()
    local actor_name = resolve_actor_name(actor, body.name)
    local state_vector = nil
    if type(body.state_vector_b64) == "string" and body.state_vector_b64 ~= "" then
        local decoded, d_err = base64.decode(body.state_vector_b64)
        if d_err or type(decoded) ~= "string" then
            reply_error(res, errors.new({ kind = errors.INVALID, message = "invalid state_vector_b64" }))
            return
        end
        state_vector = decoded
    end

    local ans, call_err = room_client.call(store_row.id, node_id, "join", {
        actor_id = actor and actor:id() or "",
        can_write = can_write,
        state_vector = state_vector,
        format = body.format == "tiptap" and "tiptap" or nil,
        name = actor_name,
        color = type(body.color) == "string" and body.color or nil,
        kind = resolve_actor_kind(actor),
    })
    if call_err or not ans then reply_error(res, call_err); return end
    if ans.ok ~= true then
        request.reply(res, room_reply_status(ans.code), { success = false, error = ans.error, code = ans.code })
        return
    end
    request.reply(res, http.STATUS.OK, {
        success = true,
        store_id = store_row.id,
        node_id = node_id,
        self_name = actor_name,
        seeded = ans.seeded == true,
        content = ans.content,
        title = ans.title,
        head_seq = ans.head_seq,
        compacted_seq = ans.compacted_seq,
        settled_version = ans.settled_version,
        can_write = ans.can_write,
        snapshot_b64 = ans.snapshot_b64,
        diff_b64 = ans.diff_b64,
        updates = ans.updates or {},
        editors = ans.editors or {},
    })
end

function M.post_update()
    local res, kb_id, ctx_err = request.open(component.ACCESS.WRITE)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local req = http.request()
    local store_row, node_id, t_err = resolve_target(kb_id, req)
    if t_err or not store_row or not node_id then reply_error(res, t_err); return end
    local body, b_err = parse_body(req, 1024 * 1024 + 65536)
    if b_err or not body then reply_error(res, b_err); return end

    local actor = security.actor()
    local actor_id = actor and actor:id() or ""

    -- Agent text edit serialized through the exact same per-document actor.
    if type(body.agent_content) == "string" then
        local ans, call_err = room_client.call(store_row.id, node_id, "apply_agent_edit", {
            actor_id = actor_id,
            can_write = true,
            content = body.agent_content,
            title = type(body.title) == "string" and body.title or nil,
            settle = body.settle == true,
        })
        if call_err or not ans then reply_error(res, call_err); return end
        if ans.ok ~= true then
            request.reply(res, room_reply_status(ans.code), { success = false, error = ans.error, code = ans.code })
            return
        end
        if body.settle == true then
            wiki_structure.sync_document(store_row.id, node_id, body.agent_content)
        end
        request.reply(res, http.STATUS.OK, {
            success = true,
            seq = ans.seq,
            noop = ans.noop == true,
            delta_bytes = ans.delta_bytes or 0,
            settled_version = ans.settled_version,
        })
        return
    end

    if type(body.update_b64) ~= "string" or body.update_b64 == "" then
        reply_error(res, errors.new({ kind = errors.INVALID, message = "update_b64 or agent_content is required" }))
        return
    end
    local raw_delta, dec_err = base64.decode(body.update_b64)
    if dec_err or type(raw_delta) ~= "string" or #raw_delta == 0 then
        reply_error(res, errors.new({ kind = errors.INVALID, message = "invalid base64 in update_b64" }))
        return
    end

    if body.seed == true then
        local force_reset = body.force == true
        if force_reset then
            local can_admin = select(1, request.validate_access(kb_id, component.ACCESS.ADMIN)) == true
            if not can_admin then
                request.reply(res, http.STATUS.FORBIDDEN, {
                    success = false,
                    error = "admin access required to force-reset live document state",
                    code = "permission_denied",
                })
                return
            end
        end
        local ans, call_err = room_client.call(store_row.id, node_id, "seed", {
            actor_id = actor_id,
            can_write = true,
            update_bytes = raw_delta,
            force = force_reset,
        })
        if call_err or not ans then reply_error(res, call_err); return end
        if ans.ok ~= true then
            request.reply(res, room_reply_status(ans.code), { success = false, error = ans.error, code = ans.code })
            return
        end
        if type(ans.content) == "string" then
            wiki_structure.sync_document(store_row.id, node_id, ans.content)
        end
        request.reply(res, http.STATUS.OK, {
            success = true,
            seeded = ans.seeded == true,
            already_seeded = ans.already_seeded == true,
            head_seq = ans.head_seq,
            snapshot_b64 = ans.snapshot_b64,
            updates = ans.updates,
        })
        return
    end

    local ans, call_err = room_client.call(store_row.id, node_id, "apply_update", {
        actor_id = actor_id,
        can_write = true,
        author_kind = resolve_actor_kind(actor),
        update_bytes = raw_delta,
    })
    if call_err or not ans then reply_error(res, call_err); return end
    if ans.ok ~= true then
        request.reply(res, room_reply_status(ans.code), { success = false, error = ans.error, code = ans.code })
        return
    end
    if type(ans.content) == "string" then
        wiki_structure.sync_document(store_row.id, node_id, ans.content)
    end
    request.reply(res, http.STATUS.OK, {
        success = true,
        seq = ans.seq,
        bytes = ans.bytes,
        block_count = ans.block_count,
        compacted = ans.compacted,
    })
end

function M.get_updates()
    local res, kb_id, ctx_err = request.open(component.ACCESS.READ)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local req = http.request()
    local store_row, node_id, t_err = resolve_target(kb_id, req)
    if t_err or not store_row or not node_id then reply_error(res, t_err); return end

    local after_seq, after_err = query_params.query_int(req, "after", 0, 0, nil)
    if after_err then query_params.bad_request(res, after_err); return end

    local catchup, err = document_live.list_updates_after(store_row.id, node_id, after_seq or 0)
    if err or not catchup then reply_error(res, err); return end

    local updates = {}
    for _, u in ipairs(catchup.updates or {}) do
        updates[#updates + 1] = {
            seq = u.seq,
            actor_id = u.actor_id,
            author_kind = u.author_kind,
            update_b64 = base64.encode(u.update_bytes),
        }
    end
    request.reply(res, http.STATUS.OK, {
        success = true,
        head_seq = catchup.head_seq,
        compacted_seq = catchup.compacted_seq,
        settled_version = catchup.settled_version,
        snapshot_b64 = catchup.snapshot and base64.encode(catchup.snapshot) or nil,
        updates = updates,
    })
end

function M.presence()
    local res, kb_id, ctx_err = request.open(component.ACCESS.READ)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local req = http.request()
    local store_row, node_id, t_err = resolve_target(kb_id, req)
    if t_err or not store_row or not node_id then reply_error(res, t_err); return end
    local body, b_err = parse_body(req, 8192)
    if b_err or not body then reply_error(res, b_err); return end

    local actor = security.actor()
    local ans, call_err = room_client.call(store_row.id, node_id, "presence", {
        actor_id = actor and actor:id() or "",
        payload = type(body.payload) == "string" and body.payload or "",
        awareness_b64 = type(body.awareness_b64) == "string" and body.awareness_b64 or nil,
        name = resolve_actor_name(actor, body.name),
        color = type(body.color) == "string" and body.color or nil,
        kind = resolve_actor_kind(actor),
    })
    if call_err or not ans then reply_error(res, call_err); return end
    if ans.ok ~= true then
        request.reply(res, room_reply_status(ans.code), { success = false, error = ans.error, code = ans.code })
        return
    end
    request.reply(res, http.STATUS.OK, { success = true })
end

function M.leave()
    local res, kb_id, ctx_err = request.open(component.ACCESS.READ)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local req = http.request()
    local store_row, node_id, t_err = resolve_target(kb_id, req)
    if t_err or not store_row or not node_id then reply_error(res, t_err); return end

    local actor = security.actor()
    local ans, call_err = room_client.call(store_row.id, node_id, "leave", {
        actor_id = actor and actor:id() or "",
    })
    if call_err or not ans then reply_error(res, call_err); return end
    request.reply(res, http.STATUS.OK, { success = true, subscribers = ans.subscribers or 0 })
end

function M.settle()
    local res, kb_id, ctx_err = request.open(component.ACCESS.WRITE)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local req = http.request()
    local store_row, node_id, t_err = resolve_target(kb_id, req)
    if t_err or not store_row or not node_id then reply_error(res, t_err); return end
    local body, b_err = parse_body(req, 1024 * 1024 + 65536)
    if b_err or not body then reply_error(res, b_err); return end

    local actor = security.actor()
    local md = type(body.markdown) == "string" and body.markdown
        or (type(body.content) == "string" and body.content or nil)
    local ans, call_err = room_client.call(store_row.id, node_id, "settle", {
        actor_id = actor and actor:id() or "",
        actor_name = resolve_actor_name(actor, body.actor_name),
        can_write = true,
        markdown = md,
        title = type(body.title) == "string" and body.title or nil,
    })
    if call_err or not ans then reply_error(res, call_err); return end
    if ans.ok ~= true then
        request.reply(res, room_reply_status(ans.code), { success = false, error = ans.error, code = ans.code })
        return
    end
    if type(ans.content) == "string" then
        wiki_structure.sync_document(store_row.id, node_id, ans.content)
    end
    request.reply(res, http.STATUS.OK, {
        success = true,
        id = node_id,
        title = ans.title,
        content = ans.content,
        version = ans.version,
        head_seq = ans.head_seq,
        external_version = ans.external_version,
    })
end

return M
