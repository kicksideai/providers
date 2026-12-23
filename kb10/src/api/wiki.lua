-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- HTTP surface for Wiki page hierarchy, section-link autocomplete, and backlinks:
--   GET   /kb10/{id}/wiki/tree
--   PATCH /kb10/{id}/wiki/pages/{node_id}
--   GET   /kb10/{id}/wiki/links/search?q=...
--   GET   /kb10/{id}/wiki/pages/{node_id}/connections

local http = require("http")
local json = require("json")
local component = require("component")
local uuid = require("uuid")
local http_errors = require("http_errors")
local request = require("request")
local query_params = require("query_params")
local store = require("store")
local wiki_structure = require("wiki_structure")
local document_collab = require("document_collab")
local room_client = require("room_client")
local trim = require("text_trim").trim

local M = {}

local function reply_error(res: any, err: any)
    local status, cls = http_errors.classify(err)
    local msg = cls.kind ~= nil and err:message() or tostring(err or "request failed")
    request.reply(res, status, { success = false, error = msg })
end

local function parse_json(req: any): ({ [string]: any }?, error?)
    local raw, r_err = req:body()
    if r_err or type(raw) ~= "string" then
        return nil, errors.new({ kind = errors.INVALID, message = "invalid request body" })
    end
    if #raw > 32768 then
        return nil, errors.new({ kind = errors.INVALID, message = "request body too large" })
    end
    if trim(raw) == "" then return {}, nil end
    local decoded, d_err = json.decode(raw)
    if d_err or type(decoded) ~= "table" then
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

function M.tree()
    local res, kb_id, ctx_err = request.open(component.ACCESS.READ)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local store_row, s_err = resolve_store(kb_id)
    if s_err or not store_row then reply_error(res, s_err); return end

    local tree, t_err = wiki_structure.get_wiki_tree(store_row.id)
    if t_err or not tree then reply_error(res, t_err); return end

    local doc_ids: { string } = {}
    for _, p in ipairs(tree.pages or {}) do
        doc_ids[#doc_ids + 1] = p.id
    end
    if #doc_ids > 0 then
        local sug_map = document_collab.batch_pending_suggestion_counts(store_row.id, doc_ids) or {}
        local live_map = room_client.peek_editors(store_row.id, doc_ids) or {}
        for _, p in ipairs(tree.pages or {}) do
            p.pending_suggestions = sug_map[p.id] or 0
            p.active_editors = live_map[p.id] or 0
        end
    end

    request.reply(res, http.STATUS.OK, {
        success = true,
        home = tree.home,
        description = tree.description,
        pages = tree.pages,
        topics = tree.topics,
        top_sections = tree.top_sections,
        total_links = tree.total_links,
    })
end

function M.update_page()
    local res, kb_id, ctx_err = request.open(component.ACCESS.WRITE)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local req = http.request()
    local node_id = trim(req:param("node_id"))
    if node_id == "" or not uuid.validate(node_id) then
        reply_error(res, errors.new({ kind = errors.INVALID, message = "valid node_id is required" }))
        return
    end
    local body, b_err = parse_json(req)
    if b_err or not body then reply_error(res, b_err); return end
    local store_row, s_err = resolve_store(kb_id)
    if s_err or not store_row then reply_error(res, s_err); return end

    local page, u_err = wiki_structure.upsert_page_meta(store_row.id, node_id, body)
    if u_err or not page then reply_error(res, u_err); return end
    request.reply(res, http.STATUS.OK, { success = true, page = page })
end

function M.search_links()
    local res, kb_id, ctx_err = request.open(component.ACCESS.READ)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local req = http.request()
    local q = req:query("q") or ""
    local limit, l_err = query_params.query_int(req, "limit", 25, 1, 80)
    if l_err then query_params.bad_request(res, l_err); return end
    local store_row, s_err = resolve_store(kb_id)
    if s_err or not store_row then reply_error(res, s_err); return end

    local items, err = wiki_structure.search_link_targets(store_row.id, q, limit)
    if err or not items then reply_error(res, err); return end
    request.reply(res, http.STATUS.OK, { success = true, items = items, count = #items })
end

function M.page_connections()
    local res, kb_id, ctx_err = request.open(component.ACCESS.READ)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local req = http.request()
    local node_id = trim(req:param("node_id"))
    if node_id == "" or not uuid.validate(node_id) then
        reply_error(res, errors.new({ kind = errors.INVALID, message = "valid node_id is required" }))
        return
    end
    local store_row, s_err = resolve_store(kb_id)
    if s_err or not store_row then reply_error(res, s_err); return end

    local conn, c_err = wiki_structure.get_page_connections(store_row.id, node_id)
    if c_err or not conn then reply_error(res, c_err); return end
    request.reply(res, http.STATUS.OK, {
        success = true,
        incoming = conn.incoming,
        outgoing = conn.outgoing,
        topics = conn.topics,
        local_graph = conn.local_graph,
    })
end

return M
