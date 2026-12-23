-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- HTTP surface for Library folders, templates, and soft-delete Trash state:
--   GET    /kb10/{id}/folders
--   POST   /kb10/{id}/folders
--   PATCH  /kb10/{id}/folders/{folder_id}
--   DELETE /kb10/{id}/folders/{folder_id}
--   PATCH  /kb10/{id}/documents/{node_id}/org

local http = require("http")
local json = require("json")
local security = require("security")
local component = require("component")
local uuid = require("uuid")
local http_errors = require("http_errors")
local request = require("request")
local store = require("store")
local library_org = require("library_org")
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

function M.list_folders()
    local res, kb_id, ctx_err = request.open(component.ACCESS.READ)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local store_row, s_err = resolve_store(kb_id)
    if s_err or not store_row then reply_error(res, s_err); return end

    local folders, err = library_org.list_folders(store_row.id)
    if err then reply_error(res, err); return end
    local counts = library_org.scope_counts(store_row.id) or { trash = 0, templates = 0 }
    request.reply(res, http.STATUS.OK, {
        success = true,
        folders = folders or {},
        scope_counts = counts,
    })
end

function M.create_folder()
    local res, kb_id, ctx_err = request.open(component.ACCESS.WRITE)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local req = http.request()
    local body, b_err = parse_json(req)
    if b_err or not body then reply_error(res, b_err); return end
    local store_row, s_err = resolve_store(kb_id)
    if s_err or not store_row then reply_error(res, s_err); return end

    local actor = security.actor()
    local folder, err = library_org.create_folder(
        store_row.id,
        type(body.name) == "string" and body.name or "",
        type(body.parent_id) == "string" and body.parent_id or nil,
        actor and actor:id() or nil
    )
    if err or not folder then reply_error(res, err); return end
    request.reply(res, http.STATUS.OK, { success = true, folder = folder })
end

function M.update_folder()
    local res, kb_id, ctx_err = request.open(component.ACCESS.WRITE)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local req = http.request()
    local folder_id = trim(req:param("folder_id"))
    if not uuid.validate(folder_id) then
        reply_error(res, errors.new({ kind = errors.INVALID, message = "valid folder_id is required" }))
        return
    end
    local body, b_err = parse_json(req)
    if b_err or not body then reply_error(res, b_err); return end
    local store_row, s_err = resolve_store(kb_id)
    if s_err or not store_row then reply_error(res, s_err); return end

    local folder, err = library_org.rename_folder(store_row.id, folder_id, type(body.name) == "string" and body.name or "")
    if err or not folder then reply_error(res, err); return end
    request.reply(res, http.STATUS.OK, { success = true, folder = folder })
end

function M.delete_folder()
    local res, kb_id, ctx_err = request.open(component.ACCESS.WRITE)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local req = http.request()
    local folder_id = trim(req:param("folder_id"))
    if not uuid.validate(folder_id) then
        reply_error(res, errors.new({ kind = errors.INVALID, message = "valid folder_id is required" }))
        return
    end
    local store_row, s_err = resolve_store(kb_id)
    if s_err or not store_row then reply_error(res, s_err); return end

    local ok, err = library_org.delete_folder(store_row.id, folder_id)
    if err or not ok then reply_error(res, err); return end
    request.reply(res, http.STATUS.OK, { success = true, deleted = folder_id })
end

function M.update_document_org()
    local res, kb_id, ctx_err = request.open(component.ACCESS.WRITE)
    if ctx_err then return nil, ctx_err end
    if not res or not kb_id then return end
    local req = http.request()
    local node_id = trim(req:param("node_id"))
    if not uuid.validate(node_id) then
        reply_error(res, errors.new({ kind = errors.INVALID, message = "valid node_id is required" }))
        return
    end
    local body, b_err = parse_json(req)
    if b_err or not body then reply_error(res, b_err); return end
    local store_row, s_err = resolve_store(kb_id)
    if s_err or not store_row then reply_error(res, s_err); return end

    local actor = security.actor()
    local org, err = library_org.update_document_org(store_row.id, node_id, {
        folder_id = body.folder_id,
        is_template = body.is_template,
        trash = body.trash == true,
        restore = body.restore == true,
        actor_id = actor and actor:id() or nil,
    })
    if err or not org then reply_error(res, err); return end
    request.reply(res, http.STATUS.OK, { success = true, org = org })
end

return M
