-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local ctx = require("ctx")
local transport = require("transport")
local tool_result = require("tool_result")

-- The reader and the draft-only writer for one WordPress connection. Each
-- action owns a closed argument and payload allowlist; no caller-supplied
-- method, URL, path, status or authorization header is accepted, so the
-- writer can create and edit drafts but can never publish, schedule or delete.
type Identifier = string | number
type Request = {
    action: string,
    id: Identifier?, slug: string?,
    search: string?, status: string?, format: string?,
    category: Identifier?, tag: Identifier?,
    page: number?, limit: number?,
    payload: { [string]: any }?,
}
local M = { _transport = transport }

local LIST_FIELDS = "id,type,slug,status,link,date,modified,title,excerpt,categories,tags"
local ITEM_FIELDS = LIST_FIELDS .. ",content"
local TERM_FIELDS = "id,name,slug,count,description"
local LIST_STATUSES = { publish = true, draft = true, pending = true, future = true, private = true, any = true }
local EDITABLE_STATUSES = { draft = true, pending = true, ["auto-draft"] = true }
local DRAFT_FIELDS = { title = "string", content = "string", excerpt = "string", slug = "string", categories = "ids", tags = "ids" }

local ENTITIES: { [string]: string } = {
    ["&amp;"] = "&", ["&lt;"] = "<", ["&gt;"] = ">", ["&quot;"] = '"', ["&#039;"] = "'", ["&#39;"] = "'",
    ["&nbsp;"] = " ", ["&#8217;"] = "\226\128\153", ["&#8216;"] = "\226\128\152", ["&#8220;"] = "\226\128\156",
    ["&#8221;"] = "\226\128\157", ["&#8211;"] = "\226\128\147", ["&#8212;"] = "\226\128\148", ["&#8230;"] = "\226\128\166",
}

-- to_text turns rendered WordPress HTML into readable plain text: scripts and
-- styles dropped, block ends as line breaks, tags removed, common entities
-- decoded and whitespace collapsed.
function M.to_text(html: any): string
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

local function rendered(value: any): any
    if type(value) == "table" then return value.rendered end
    return value
end

local function shape(item: any, format: string?, with_content: boolean): any
    if type(item) ~= "table" then return item end
    local out: { [string]: any } = {
        id = item.id, type = item.type, slug = item.slug, status = item.status, link = item.link,
        date = item.date, modified = item.modified,
        title = M.to_text(rendered(item.title)),
        excerpt = M.to_text(rendered(item.excerpt)),
        categories = item.categories, tags = item.tags,
    }
    if with_content then
        local html = rendered(item.content)
        local text = M.to_text(html)
        out.word_count = word_count(text)
        out.content = format == "html" and html or text
    end
    return out
end

local function positive_integer(value: any): integer?
    local n = tonumber(value)
    if not n or n < 1 or n ~= math.floor(n) then return nil end
    return math.floor(n) :: integer
end

local function collection(action: string): string?
    if action == "list_posts" or action == "get_post" then return "/posts" end
    if action == "list_pages" or action == "get_page" then return "/pages" end
    if action == "list_categories" then return "/categories" end
    if action == "list_tags" then return "/tags" end
    return nil
end

local READ_ACTIONS = { viewer = true, list_posts = true, get_post = true, list_pages = true, get_page = true, list_categories = true, list_tags = true }
local WRITE_ACTIONS = { create_draft = true, update_draft = true }

local function connect(): (any?, error?)
    return M._transport.connect(ctx.get("connection_id"))
end

local function failure(result: any): any
    return tool_result.domain_error(result.error, { status_code = result.status_code, error_kind = result.error_kind, details = result.data })
end

local function read(args: Request): any
    local action = args.action
    if not READ_ACTIONS[action] then return tool_result.domain_error("Unsupported WordPress read action") end
    local format = args.format
    if format ~= nil and format ~= "text" and format ~= "html" then return tool_result.domain_error("format must be text or html") end
    local page, limit = tonumber(args.page) or 1, tonumber(args.limit) or 20
    if page < 1 or page ~= math.floor(page) or limit < 1 or limit > 100 or limit ~= math.floor(limit) then
        return tool_result.domain_error("page must be positive and limit must be between 1 and 100")
    end

    local path, query
    if action == "viewer" then
        path, query = "/users/me", { context = "edit", _fields = "id,name,slug,roles" }
    elseif action == "get_post" or action == "get_page" then
        local base = collection(action) :: string
        local id = args.id ~= nil and positive_integer(args.id) or nil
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
                local category = positive_integer(args.category)
                if not category then return tool_result.domain_error("category must be a positive integer") end
                query.categories = category
            end
            if args.tag ~= nil then
                local tag = positive_integer(args.tag)
                if not tag then return tool_result.domain_error("tag must be a positive integer") end
                query.tags = tag
            end
        end
    end

    local conn, connect_err = connect()
    if not conn then return nil, connect_err end
    local result, request_err = M._transport.request(conn, "GET", path, query, nil)
    if not result then return nil, request_err end
    if not result.success then return failure(result) end

    local data = result.data
    if action == "get_post" or action == "get_page" then
        if args.id == nil then
            if type(data) ~= "table" or data[1] == nil then return tool_result.domain_error("not found: no item has slug " .. tostring(args.slug)) end
            data = data[1]
        end
        return tool_result.ok({ success = true, data = shape(data, format, true) })
    end
    if action == "list_posts" or action == "list_pages" then
        local rows = {}
        for _, item in ipairs(type(data) == "table" and data or {}) do rows[#rows + 1] = shape(item, format, false) end
        data = rows
    end
    return tool_result.ok({ success = true, data = data, next_page = action ~= "viewer" and M._transport.next_page(result.headers, page) or nil })
end

-- draft_body checks a write payload against the closed draft field list.
local function draft_body(payload: any, allow_refresh: boolean): ({ [string]: any }?, string?)
    if payload == nil then payload = {} end
    if type(payload) ~= "table" then return nil, "payload must be an object" end
    local body: { [string]: any } = {}
    for key, value in pairs(payload) do
        local kind = DRAFT_FIELDS[key]
        if key == "refreshes_post_id" and allow_refresh then
            if not positive_integer(value) then return nil, "refreshes_post_id must be a positive integer" end
        elseif kind == "string" then
            if type(value) ~= "string" then return nil, key .. " must be a string" end
            body[key] = value
        elseif kind == "ids" then
            if type(value) ~= "table" then return nil, key .. " must be a list of term ids" end
            local ids = {}
            for _, item in ipairs(value) do
                local id = positive_integer(item)
                if not id then return nil, key .. " must be a list of positive integer term ids" end
                ids[#ids + 1] = id
            end
            body[key] = ids
        else
            return nil, "Unexpected payload field: " .. tostring(key)
        end
    end
    return body, nil
end

local function edit_link(conn: any, id: any): string
    return conn.site_url .. "/wp-admin/post.php?post=" .. tostring(id) .. "&action=edit"
end

local function write(args: Request): any
    local action = args.action
    if not WRITE_ACTIONS[action] then return tool_result.domain_error("Unsupported WordPress write action") end
    local body, body_err = draft_body(args.payload, action == "create_draft")
    if not body then return tool_result.domain_error(body_err) end

    local id: integer? = nil
    if action == "create_draft" then
        if type(body.title) ~= "string" or body.title == "" then return tool_result.domain_error("title is required") end
        if type(body.content) ~= "string" or body.content == "" then return tool_result.domain_error("content is required") end
        local refreshes = args.payload and positive_integer(args.payload.refreshes_post_id) or nil
        if refreshes then
            body.title = "[Refresh " .. tostring(refreshes) .. "] " .. body.title
            body.content = "<!-- Refresh draft for post " .. tostring(refreshes) .. ". Review it, then copy the changes into the live post. -->\n" .. body.content
        end
    else
        id = positive_integer(args.id)
        if not id then return tool_result.domain_error("id must be a positive integer") end
        if next(body) == nil then return tool_result.domain_error("At least one update field is required") end
    end
    body.status = "draft"

    local conn, connect_err = connect()
    if not conn then return nil, connect_err end

    if id then
        -- update_draft only edits posts that are still drafts or pending review.
        local current, current_err = M._transport.request(conn, "GET", "/posts/" .. tostring(id), { context = "edit", _fields = "id,status" }, nil)
        if not current then return nil, current_err end
        if not current.success then return failure(current) end
        local status = type(current.data) == "table" and current.data.status or nil
        if not EDITABLE_STATUSES[status] then
            return tool_result.domain_error("Only drafts can be updated; post " .. tostring(id) .. " is " .. tostring(status))
        end
        body.status = status == "pending" and "pending" or "draft"
    end

    local path = id and ("/posts/" .. tostring(id)) or "/posts"
    local result, request_err = M._transport.request(conn, "POST", path, nil, body)
    if not result then return nil, request_err end
    if not result.success then return failure(result) end
    local post = type(result.data) == "table" and result.data or {}
    return tool_result.ok({ success = true, data = {
        id = post.id, status = post.status, link = post.link,
        title = M.to_text(rendered(post.title)), edit_link = edit_link(conn, post.id),
    } })
end

function M.read(args: Request): any
    return read(type(args) == "table" and args or ({} :: any))
end

function M.write(args: Request): any
    return write(type(args) == "table" and args or ({} :: any))
end

return M
