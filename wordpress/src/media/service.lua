-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local version = require("version")
local output = require("output")
local reader = require("reader")

local effect = require("effect")
local shapes = require("shapes")
local types = require("types")

local api = require("api")
local contract = require("contract")
local M = {}
M._contract = contract
local FIELDS = "id,slug,title,caption,description,alt_text,media_type,mime_type,author,post,source_url,link,modified_gmt,status"

function M.read(args: shapes.ReadRequest)
    local conn, _, err = reader.open(args)
    if not conn then return nil, err end
    if args.action == "list" then return reader.get(conn, "/media", reader.query(args), FIELDS, nil, args.deadline) end
    local id = output.id(args.id)
    if args.action == "get" and id then return reader.get(conn, "/media/" .. tostring(id), {context = args.edit_context and "edit" or "view"}, FIELDS, nil, args.deadline) end
    return nil, errors.new({kind = errors.INVALID, message = "A WordPress media ID is required"})
end

local MIME_EXTENSIONS = {
    ["image/jpeg"] = "jpg", ["image/png"] = "png", ["image/gif"] = "gif", ["image/webp"] = "webp",
    ["image/avif"] = "avif", ["application/pdf"] = "pdf", ["text/plain"] = "txt",
    ["audio/mpeg"] = "mp3", ["video/mp4"] = "mp4",
}
local MAX_BYTES = 4 * 1024 * 1024

local function original(upload_id: string): (any?, error?)
    local definition, get_err = M._contract.get("kickside.contract:content_provider")
    if get_err then return nil, get_err end
    if not definition then
        return nil, errors.new({kind = errors.UNAVAILABLE, message = "KickSide upload content provider is unavailable"})
    end
    local instance, open_err = definition:with_context({upload_id = upload_id}):open("kickside.uploads:content_provider")
    if open_err then return nil, open_err end
    if not instance then
        return nil, errors.new({kind = errors.UNAVAILABLE, message = "KickSide upload content provider could not be opened"})
    end
    return instance:get_content({format = "raw", max_size = MAX_BYTES})
end

function M.send(conn: types.Conn, args: shapes.MediaMutation, deadline: string?)
    local has_upload, has_url = type(args.upload_id) == "string", type(args.url) == "string"
    if has_upload == has_url then return nil, errors.new({kind = errors.INVALID, message = "Provide one KickSide upload ID or public HTTPS URL"}) end
    local file, download_err
    if has_upload then
        file, download_err = original(args.upload_id :: string)
        if download_err then return nil, download_err end
    else
        if output.url_contains_secret(conn, args.url) then return nil, errors.new({kind = errors.INVALID, message = "Invalid WordPress media URL"}) end
        file, download_err = api.download(args.url, MAX_BYTES, deadline)
        if download_err then return nil, download_err end
    end
    if not file or file.truncated or type(file.content) ~= "string" or #file.content == 0 or #file.content > MAX_BYTES then
        return nil, errors.new({kind = errors.INVALID, message = "The media source is unavailable, unauthorized, or larger than 4 MiB"})
    end
    local raw_mime = file.content_type
    if type(raw_mime) ~= "string" then return nil, errors.new({kind = errors.INVALID, message = "Unsupported WordPress media content type"}) end
    local stripped = (raw_mime :: string):match("^%s*([^;%s]+)")
    local mime = stripped and (stripped :: string):lower() or ""
    local extension = MIME_EXTENSIONS[mime]
    if not extension then return nil, errors.new({kind = errors.INVALID, message = "Unsupported WordPress media content type"}) end
    local filename = args.filename or file.filename or "attachment"
    if type(filename) ~= "string" or #filename > 100 or not filename:match("^[a-zA-Z0-9_%.%-]+$")
        or output.contains_secret(conn, filename) then return nil, errors.new({kind = errors.INVALID, message = "Invalid WordPress media filename"}) end
    filename = filename:gsub("%.[%a%d]+$", "") .. "." .. extension
    local response, err = api.upload(conn, {filename = filename, mime = mime, bytes = file.content}, deadline)
    return effect.result(response, err, function(row)
        if not output.id(row.id) then return nil end
        return reader.shape(conn, row, "id,status,link,source_url,modified_gmt")
    end)
end

function M.upload(args: shapes.MediaMutation)
    local conn, err = effect.open(args)
    if not conn then return nil, err end
    return M.send(conn, args, args.deadline)
end

local function change(args: shapes.MediaMutation, delete: boolean)
    local conn, err = effect.open(args)
    if not conn then return nil, err end
    local id = output.id(args.id)
    if not id then return nil, errors.new({kind = errors.INVALID, message = "A WordPress media ID is required"}) end
    local body = {alt_text = args.alt_text, caption = args.caption, title = args.title}
    if not delete and next(body) == nil then return nil, errors.new({kind = errors.INVALID, message = "Provide media metadata to update"}) end
    return effect.change(conn, args, {path = "/media/" .. tostring(id),
        check_fields = FIELDS, fields = delete and "deleted" or FIELDS,
        method = delete and "DELETE" or "POST", query = delete and {force = true} or {},
        body = not delete and body or nil, version = function(row) return version.of(row, FIELDS) end,
    }, function(row)
        if type(row) ~= "table" then return nil end
        if delete then return row.deleted == true and {id = id, deleted = true} or nil end
        if row.id == id then return reader.shape(conn, row, FIELDS) end
        return nil
    end)
end

function M.update(args) return change(args, false) end
function M.delete(args) return change(args, true) end

return M
