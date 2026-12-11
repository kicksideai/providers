-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local ctx = require("ctx")
local writable = require("writable")
local output = require("output")
local reader = require("reader")
local result = require("result")

local effect = require("effect")

local api = require("api")
local contract = require("contract")
local hash = require("hash")
local M = {}
local FIELDS = "id,slug,title,caption,description,alt_text,media_type,mime_type,author,post,source_url,link,modified_gmt"

function M.read(args: any): any
    local conn, _, err = reader.open(args)
    if not conn then return result.domain_error(tostring(err)) end
    if args.action == "list" then return reader.get(conn, "/media", reader.query(args), FIELDS) end
    local id = output.id(args.id)
    if args.action == "get" and id then return reader.get(conn, "/media/" .. tostring(id), {}, FIELDS) end
    return result.domain_error("A WordPress media ID is required")
end

local MIME_EXTENSIONS = {
    ["image/jpeg"] = "jpg", ["image/png"] = "png", ["image/gif"] = "gif", ["image/webp"] = "webp",
    ["image/avif"] = "avif", ["application/pdf"] = "pdf", ["text/plain"] = "txt",
    ["audio/mpeg"] = "mp3", ["video/mp4"] = "mp4",
}
local MAX_BYTES = 4 * 1024 * 1024

local function original(upload_id: string): any
    local definition = contract.get("kickside.contract:content_provider")
    if not definition then return nil end
    local instance = definition:with_context({upload_id = upload_id}):open("kickside.uploads:content_provider")
    if not instance then return nil end
    return instance:get_content({format = "raw", max_size = MAX_BYTES})
end

local function upload(args: any, delivery: any?): any
    local conn, viewer, err = effect.open(args)
    if not conn then return result.domain_error(err) end
    if delivery and delivery.dest_ref ~= nil and (type(delivery.dest_ref) ~= "table"
        or delivery.dest_ref.site ~= conn.site_url or delivery.dest_ref.component_id ~= conn.component_id
        or delivery.dest_ref.origin ~= delivery.origin) then
        return result.domain_error("WordPress destination belongs to another origin, site or connection")
    end
    local denied = effect.allowed(viewer, "upload_files")
    if denied then return denied end
    local has_upload, has_url = type(args.upload_id) == "string", type(args.url) == "string"
    if has_upload == has_url then return result.domain_error("Provide one KickSide upload ID or public HTTPS URL") end
    local file
    if has_upload then file = original(args.upload_id)
    else
        if output.contains_secret(conn, args.url) then return result.domain_error("Invalid WordPress media URL") end
        file = api.download(args.url, MAX_BYTES)
    end
    if not file or file.truncated or type(file.content) ~= "string" or #file.content == 0 or #file.content > MAX_BYTES then
        return result.domain_error("The media source is unavailable, unauthorized, or larger than 4 MiB")
    end
    local extension = MIME_EXTENSIONS[file.content_type]
    if not extension then return result.domain_error("Unsupported WordPress media content type") end
    local filename = args.filename or file.filename or "attachment"
    if type(filename) ~= "string" or #filename > 100 or not filename:match("^[a-zA-Z0-9_%.%-]+$")
        or output.contains_secret(conn, filename) then return result.domain_error("Invalid WordPress media filename") end
    filename = filename:gsub("%.[%a%d]+$", "") .. "." .. extension
    local fingerprint = hash.sha256(file.content)
    if not fingerprint then return result.domain_error("Could not fingerprint WordPress media") end
    return effect.perform(conn, args, "upload_media", "/media", {filename, file.content_type, fingerprint}, function()
        return api.upload(conn, {filename = filename, mime = file.content_type, bytes = file.content})
    end, function(row: any)
        if type(row) ~= "table" or not output.id(row.id) then return nil end
        local record = reader.shape(conn, row, "id,status,link,source_url,modified_gmt")
        record.site = conn.site_url
        return record
    end, delivery)
end

function M.upload(args: any): any
    return upload(args)
end

function M.upload_sink(req: any): any
    local origin, failed = writable.origin(req)
    if not origin then return failed end
    if req.sink_op ~= "upsert" or type(req.identity_key) ~= "string" or req.identity_key == ""
        or #req.identity_key > 2048 or type(req.input) ~= "table" then
        return writable.fail("A WordPress media upsert requires a delivery identity and source")
    end
    local config = type(req.config) == "table" and req.config or {}
    local id = ctx.get("component_id")
    if id ~= nil and config.connection_id ~= nil and id ~= config.connection_id then
        return writable.fail("WordPress connection does not match its binding context")
    end
    local result = upload({connection_id = id or config.connection_id, upload_id = req.input.upload_id,
        url = req.input.url, filename = req.input.filename, idempotency_key = req.idempotency_key},
        {origin = origin, identity_key = req.identity_key, dest_ref = req.dest_ref})
    if not result.success then return writable.fail(result.error, "wordpress_media_delivery") end
    local data = result.data
    return {success = true, replayed = result.replayed, dest_ref = {origin = origin, component_id = id or config.connection_id,
        site = data.site, id = data.id, url = data.source_url}, dest_version = data.modified_gmt}
end

return M
