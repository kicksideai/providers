-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local types = require("types")
local api = require("api")
local text = require("text")
local hash = require("hash")
local output = require("output")

local M = {}

M.FIELDS = "id,type,status,modified_gmt,link,title,content"
M.KEY_FIELDS = "id,type,status,content.protected"

function M.path(kind: unknown): string?
    if kind == "post" then return "/posts" end
    if kind == "page" then return "/pages" end
    return nil
end

function M.timestamp(raw: unknown): string?
    if type(raw) ~= "string" or not raw:match("^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%dZ?$") then return nil end
    if raw:sub(-1) == "Z" then return raw end
    return raw .. "Z"
end

function M.key(site: string, kind: string, id: integer): string
    return site .. "#" .. kind .. ":" .. tostring(id)
end

function M.published(item: {[string]: unknown}): boolean
    return item.status == "publish" and type(item.content) == "table" and item.content.protected == false
end

function M.compile(conn: types.Conn, kind: string, item: {[string]: unknown}): (types.SourceRecord?, error?)
    local id, modified = output.id(item.id), M.timestamp(item.modified_gmt)
    if not id or not modified or item.type ~= kind or not M.published(item)
        or type(item.content.rendered) ~= "string" then
        return nil, errors.new({ kind = errors.INVALID, message = "Invalid WordPress published record" })
    end
    local link = api.link(conn, output.visible(conn, item.link, 2048))
        or conn.site_url .. (kind == "post" and "/?p=" or "/?page_id=") .. tostring(id)
    local title_html = type(item.title) == "table" and item.title.rendered or ""
    local function plain(value: string, limit: number): string
        return output.visible(conn, text.to_text(output.visible(conn, value, 4 * 1024 * 1024)), limit)
    end
    local title = plain(title_html, 512)
    local body = plain(item.content.rendered, 128 * 1024)
    local bytes = title .. "\n\n" .. body
    local digest, digest_err = hash.sha256(bytes .. "\0" .. link)
    if not digest then return nil, digest_err end
    return {
        id = id, version = modified .. ":" .. digest, bytes = bytes, title = title, source_url = link,
        modified = modified, key = M.key(conn.site_url, kind, id),
    }
end

return M
