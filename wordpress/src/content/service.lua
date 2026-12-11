-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local types = require("types")
local ctx = require("ctx")
local transport = require("transport")
local tool_result = require("tool_result")

local api = require("api")
local output = require("output")

type Request = {
    format: string?,
    action: string,
    id: number?, slug: string?,
    search: string?, status: string?,
    category: number?, tag: number?,
    page: number?, limit: number?,
}
local M = { _transport = transport }

local LIST_FIELDS = "id,type,slug,status,link,date_gmt,modified_gmt,title,excerpt,categories,tags"
local ITEM_FIELDS = LIST_FIELDS .. ",content"
local TERM_FIELDS = "id,name,slug,count,description"
local LIST_STATUSES = { publish = true, draft = true, pending = true, future = true, private = true }
local TEXT_LIMIT = 128 * 1024

local ENTITIES: { [string]: string } = {
    ["&amp;"] = "&", ["&lt;"] = "<", ["&gt;"] = ">", ["&quot;"] = '"', ["&#039;"] = "'", ["&#39;"] = "'",
    ["&nbsp;"] = " ", ["&#8217;"] = "\226\128\153", ["&#8216;"] = "\226\128\152", ["&#8220;"] = "\226\128\156",
    ["&#8221;"] = "\226\128\157", ["&#8211;"] = "\226\128\147", ["&#8212;"] = "\226\128\148", ["&#8230;"] = "\226\128\166",
}

-- to_text turns rendered WordPress HTML into readable plain text: scripts and
-- styles dropped, block ends as line breaks, tags removed, common entities
-- decoded and whitespace collapsed.
function M.to_text(html: unknown): string
    if type(html) ~= "string" or html == "" then return "" end
    local s = html :: string
    s = s:gsub("<[Ss][Cc][Rr][Ii][Pp][Tt].-</[Ss][Cc][Rr][Ii][Pp][Tt]>", " ")
    s = s:gsub("<[Ss][Tt][Yy][Ll][Ee].-</[Ss][Tt][Yy][Ll][Ee]>", " ")
    s = s:gsub("<!%-%-.-%-%->", " ")
    s = s:gsub("<[Bb][Rr]%s*/?>", "\n")
    s = s:gsub("</[%w]+%s*>", function(tag: string): string
        local name = (tag:match("</(%w+)") or ""):lower()
        if name == "p" or name == "div" or name == "li" or name == "tr" or name == "blockquote" or name:match("^h%d$") then return "\n" end
        return ""
    end)
    s = s:gsub("<[^>]*>", "")
    s = s:gsub("%[/?[%a][%w_%-]*[^%]\n]*%]", "")
    s = s:gsub("&#?%w+;", function(entity: string): string return ENTITIES[entity] or entity end)
    s = s:gsub("[ \t\r]+", " ")
    s = s:gsub(" *\n *", "\n")
    s = s:gsub("\n\n+", "\n\n")
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function word_count(text: string): integer
    local n = 0
    for _ in text:gmatch("%S+") do n = n + 1 end
    return n
end

local function rendered(value: unknown): unknown
    if type(value) == "table" then return value.rendered end
    return value
end

local function safe_text(conn: types.Conn, value: unknown, limit: number): string
    if type(value) ~= "string" or output.contains_secret(conn, value) then return "" end
    return output.visible(conn, M.to_text(value), limit)
end

local function ids(value: unknown): { integer }?
    if type(value) ~= "table" then return nil end
    local result: { integer } = {}
    for index, item in ipairs(value) do
        local id = output.id(item)
        if id then result[#result + 1] = id end
        if index >= 100 then break end
    end
    return result
end

local function shape(conn: types.Conn, item: table, with_content: boolean)
    if type(item) ~= "table" or not output.id(item.id) then return nil end
    if (type(item.content) == "table" and item.content.protected == true)
        or (type(item.excerpt) == "table" and item.excerpt.protected == true) then return nil end
    local out: table = {
        id = item.id,
        type = output.visible(conn, item.type, 30),
        slug = output.visible(conn, item.slug, 256),
        status = output.visible(conn, item.status, 30),
        link = api.link(conn, output.visible(conn, item.link, 2048)),
        date = output.visible(conn, item.date_gmt, 30),
        modified = output.visible(conn, item.modified_gmt, 30),
        title = safe_text(conn, rendered(item.title), 512),
        excerpt = safe_text(conn, rendered(item.excerpt), 2048),
        categories = ids(item.categories), tags = ids(item.tags),
    }
    if with_content then
        local text = safe_text(conn, rendered(item.content), TEXT_LIMIT)
        out.word_count, out.content = word_count(text), text
    end
    return out
end

local function collection(action: string): string?
    if action == "list_posts" or action == "get_post" then return "/posts" end
    if action == "list_pages" or action == "get_page" then return "/pages" end
    if action == "list_categories" then return "/categories" end
    if action == "list_tags" then return "/tags" end
    return nil
end

local READ_ACTIONS = { viewer = true, list_posts = true, get_post = true, list_pages = true, get_page = true, list_categories = true, list_tags = true }

local function connect(args: table): (types.Conn?, error?)
    local id = ctx.get("connection_id")
    if id ~= nil and args.connection_id ~= nil and id ~= args.connection_id then
        return nil, errors.new({kind = errors.INVALID, message = "WordPress connection does not match its bound context"})
    end
    return M._transport.connect(id or args.connection_id)
end

local function failure(result: table)
    return tool_result.domain_error(result.error, { status_code = result.status_code, error_kind = result.error_kind, retry_after_ms = result.retry_after_ms })
end

local function read(args: Request)
    local action = args.action
    if not READ_ACTIONS[action] then return tool_result.domain_error("Unsupported WordPress read action") end
    if args.format ~= nil then return tool_result.domain_error("WordPress reads return plain text") end
    local page, limit = tonumber(args.page) or 1, tonumber(args.limit) or 20
    if page < 1 or page ~= math.floor(page) or limit < 1 or limit > 100 or limit ~= math.floor(limit) then
        return tool_result.domain_error("page must be positive and limit must be between 1 and 100")
    end

    local path, query
    if action == "viewer" then
        path, query = "/users/me", { context = "view", _fields = "id,name,slug" }
    elseif action == "get_post" or action == "get_page" then
        local base = collection(action) :: string
        local id = args.id ~= nil and output.id(args.id) or nil
        if args.id ~= nil and not id then return tool_result.domain_error("id must be a positive integer") end
        local slug = type(args.slug) == "string" and args.slug ~= "" and args.slug or nil
        if not id and not slug then return tool_result.domain_error("id or slug is required") end
        if id then
            path, query = base .. "/" .. tostring(id), { _fields = ITEM_FIELDS }
        else
            path, query = base, { slug = slug, _fields = ITEM_FIELDS }
            if args.status ~= nil then
                if not LIST_STATUSES[args.status] then return tool_result.domain_error("Unsupported status filter") end
                query.status = args.status
            end
        end
    else
        path = collection(action) :: string
        local is_terms = action == "list_categories" or action == "list_tags"
        query = { page = page, per_page = limit, search = args.search, _fields = is_terms and TERM_FIELDS or LIST_FIELDS }
        if not is_terms then
            local status = args.status or "publish"
            if not LIST_STATUSES[status] then return tool_result.domain_error("Unsupported status filter") end
            query.status = status
            if args.category ~= nil then
                local category = output.id(args.category)
                if not category then return tool_result.domain_error("category must be a positive integer") end
                query.categories = category
            end
            if args.tag ~= nil then
                local tag = output.id(args.tag)
                if not tag then return tool_result.domain_error("tag must be a positive integer") end
                query.tags = tag
            end
        end
    end

    local conn, connect_err = connect(args)
    if not conn then return nil, connect_err end
    local result, request_err = M._transport.request(conn, "GET", path, query, nil)
    if not result then return nil, request_err end
    if not result.success then return failure(result) end

    local data = result.data
    if action == "viewer" then
        if type(data) ~= "table" or not output.id(data.id) then
            return tool_result.domain_error("WordPress returned no authenticated user")
        end
        return tool_result.ok({ success = true, data = {
            id = data.id, name = safe_text(conn, data.name, 256), slug = output.visible(conn, data.slug, 256),
        } })
    end
    if action == "get_post" or action == "get_page" then
        if args.id == nil then
            if type(data) ~= "table" or data[1] == nil then return tool_result.domain_error("not found: no item has slug ") end
            data = data[1]
        end
        local item = shape(conn, data, true)
        if item == nil then return tool_result.domain_error("WordPress content is unavailable or password protected") end
        return tool_result.ok({ success = true, data = item })
    end
    local rows = {}
    if type(data) ~= "table" then return tool_result.domain_error("Invalid WordPress collection response") end
    for _, item in ipairs(data) do
        if action == "list_posts" or action == "list_pages" then
            local row = shape(conn, item, false)
            if row then rows[#rows + 1] = row end
        elseif type(item) == "table" and output.id(item.id) then
            rows[#rows + 1] = {
                id = item.id, name = safe_text(conn, item.name, 256), slug = output.visible(conn, item.slug, 256),
                description = safe_text(conn, item.description, 1024), count = output.id(item.count) or 0,
            }
        end
    end
    return tool_result.ok({ success = true, data = rows, next_page = M._transport.next_page(result.headers, page) })
end

function M.read(args: Request)
    return read(type(args) == "table" and args or ({} :: Request))
end

return M
