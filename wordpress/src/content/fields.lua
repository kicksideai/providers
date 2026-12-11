-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local shapes = require("shapes")
local output = require("output")
local time = require("time")
local M = {}

local function plain(value: string): string
    return (value:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

local function text(value: unknown, max: number): boolean
    return type(value) == "string" and #value <= max
end

function M.term_ids(value: unknown): boolean
    if type(value) ~= "table" or #value > 100 then return false end
    for i, id in pairs(value) do
        if not output.id(i) or i > #value or not output.id(id) then return false end
    end
    return true
end

local function invalid(message: string): error
    return errors.new({kind = errors.INVALID, message = message})
end

function M.compile(input: shapes.ContentInput?, status: string?, partial: boolean?): (shapes.RemoteRecord?, error?)
    if type(input) ~= "table" or (not partial and (input.title == nil or input.content == nil))
        or (input.title ~= nil and (not text(input.title, 512) or input.title == ""))
        or (input.content ~= nil and not text(input.content, 131072))
        or (not partial and input.content == "") then
        return nil, invalid("A title and content within the WordPress limits are required")
    end
    if input.categories ~= nil or input.tags ~= nil then
        return nil, invalid("Use the WordPress term assignment operation")
    end
    local format = input.format or "text"
    if format ~= "text" and format ~= "html" then return nil, invalid("WordPress content format must be text or html") end
    local body = {status = status}
    if input.title ~= nil then body.title = plain(input.title) end
    if input.content ~= nil then body.content = format == "text" and plain(input.content) or input.content end
    for field, limit in pairs({excerpt = 2048, slug = 200, template = 200}) do
        if input[field] ~= nil then
            if not text(input[field], limit) then return nil, invalid("Invalid WordPress " .. field) end
            body[field] = field == "excerpt" and plain(input[field]) or input[field]
        end
    end
    for _, field in ipairs({"featured_media", "parent", "author", "refreshes_post_id"}) do
        if input[field] ~= nil then
            if not output.id(input[field]) then return nil, invalid("Invalid WordPress " .. field) end
            if field ~= "refreshes_post_id" then body[field] = input[field] end
        end
    end
    if input.sticky ~= nil then
        if type(input.sticky) ~= "boolean" then return nil, invalid("WordPress sticky must be a boolean") end
        body.sticky = input.sticky
    end
    if status == "future" then
        if type(input.date_gmt) ~= "string" or not input.date_gmt:match("^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%dZ?$") then
            return nil, invalid("Scheduled content needs date_gmt in UTC")
        end
        local gmt = input.date_gmt:gsub("Z$", "")
        local scheduled = time.parse(time.RFC3339, gmt .. "Z")
        if not scheduled or scheduled:unix() < time.now():unix() + 300 then
            return nil, invalid("Schedule WordPress content at least five minutes in the future")
        end
        body.date_gmt = gmt
    elseif input.date_gmt ~= nil then
        return nil, invalid("date_gmt is only accepted for scheduled content")
    end
    return body
end

return M
