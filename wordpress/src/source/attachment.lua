-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local account = require("account")
local api = require("api")
local output = require("output")
local snapshot = require("snapshot")
local records = require("records")
local types = require("types")
local transport = require("transport")

local M = {}
type Map = {[string]: unknown}

local function invalid(message: string): error
    return errors.new({kind = errors.INVALID, message = message})
end

local function current(req: types.AttachmentRequest): (types.SourceRecord?, error?)
    local ref = type(req.ref) == "table" and req.ref or {}
    local id, kind = output.id(ref.id), ref.kind
    local path = records.path(kind)
    if not id or not kind or type(ref.version) ~= "string" then return nil, invalid("Invalid WordPress attachment reference") end
    local conn, err = transport.connect(req.component_id)
    if not conn then return nil, err end
    local auth_err = account.authenticate(conn, req.deadline)
    if auth_err then return nil, auth_err end
    if conn.site_url ~= ref.site then return nil, invalid("WordPress attachment belongs to another site") end
    if not path then return snapshot.current(conn, ref, req.deadline) end
    local result, request_err = api.request_json(conn, "GET", path .. "/" .. tostring(id), { _fields = records.FIELDS }, nil, req.deadline)
    if not result then return nil, request_err end
    if not result.success then return nil, api.response_error(result) end
    if type(result.data) ~= "table" or result.data.id ~= id or not records.published(result.data) then
        return nil, errors.new({kind = errors.NOT_FOUND, message = "WordPress attachment is no longer publicly available"})
    end
    local data, record_err = records.compile(conn, kind, result.data)
    if not data then return nil, record_err end
    if data.version ~= ref.version then return nil, invalid("WordPress attachment changed since it was listed") end
    return data
end

function M.fetch(req: types.AttachmentRequest): (Map?, error?)
    local data, err = current(req)
    if not data then return nil, err end
    local filename = "wordpress-" .. tostring(data.id)
    if data.file_url then
        local file, download_err = api.download(data.file_url, 4 * 1024 * 1024, req.deadline)
        if not file or not file.content_type or file.content_type ~= data.mime then
            return nil, download_err or errors.new({kind = errors.UNAVAILABLE, message = "WordPress media type changed"})
        end
        local path = data.file_url:match("^[^?#]+") or ""
        local extension = path:match("%.([a-zA-Z0-9]+)$")
        return {bytes = file.content, filename = filename .. (extension and "." .. extension or ""),
            content_type = file.content_type, source_url = data.source_url}
    end
    return {bytes = data.bytes, filename = filename .. ".txt", content_type = "text/plain", source_url = data.source_url}
end

function M.verify(req: types.AttachmentRequest): (Map?, error?)
    local data, err = current(req)
    if not data then return nil, err end
    return {current = true}
end

return M
