local ctx = require("ctx")
local data_error = require("data_error")
local jira = require("jira")
local transport = require("transport")
local text = require("text")

local M = {}

type Deps = { transport: any?, jira: any?, component_id: string? }

local MAX_LIMIT = 100
local DEFAULT_LIMIT = 50

local function trim(value: any): string
    if type(value) ~= "string" then return "" end
    return (value:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function escape_jql(value: string): string
    return '"' .. value:gsub("\\", "\\\\"):gsub('"', '\\"') .. '"'
end

-- Strip a trailing ORDER BY clause outside quoted string literals.
local function without_order(jql: string): string
    local quote: string? = nil
    local escaped = false
    local len = #jql
    local low = jql:lower()
    local order_pos: integer? = nil
    local i = 1
    while i <= len do
        local ch = jql:sub(i, i)
        if quote ~= nil then
            if escaped then
                escaped = false
            elseif ch == "\\" then
                escaped = true
            elseif ch == quote then
                quote = nil
            end
        else
            if ch == '"' or ch == "'" then
                quote = ch
            elseif ch:match("%s") then
                local rest = low:sub(i)
                if rest:match("^%s+order%s+by%s") then
                    order_pos = i
                end
            end
        end
        i = i + 1
    end
    if order_pos then return trim(jql:sub(1, (order_pos :: integer) - 1)) end
    return trim(jql)
end

local function scoped_jql(config: any): string
    local base = without_order(trim(config.jql))
    local project = trim(config.project_key)
    if base == "" and project ~= "" then base = "project = " .. escape_jql(project) end
    if base == "" then base = "issuekey is not EMPTY" end
    return base
end

local function build_jql(config: any, cursor: any, since: string?): string
    local clauses: { string } = { "(" .. scoped_jql(config) .. ")" }
    local start = since
    local live = cursor.phase == "live"
    if live and type(cursor.hw) == "string" and cursor.hw ~= "" then start = cursor.hw end
    if type(start) == "string" and start ~= "" then
        clauses[#clauses + 1] = "updated " .. (live and ">" or ">=") .. " " .. escape_jql(start)
    end
    return table.concat(clauses, " AND ") .. " ORDER BY updated ASC"
end

local function decode_entities(s: string): string
    return s:gsub("&nbsp;", " ")
        :gsub("&amp;", "&")
        :gsub("&lt;", "<")
        :gsub("&gt;", ">")
        :gsub("&quot;", '"')
        :gsub("&#39;", "'")
end

function M.clean_text(value: any): string
    if type(value) ~= "string" then return "" end
    local s: string = value:gsub("\r\n", "\n")
    s = s:gsub("<[bB][rR]%s*/?>", "\n")
        :gsub("</[pP]>", "\n")
        :gsub("</[dD][iI][vV]>", "\n")
        :gsub("<[^>]+>", "")
    s = decode_entities(s)
    s = s:gsub("[ \t]+\n", "\n"):gsub("\n[ \t]+", "\n"):gsub("\n\n\n+", "\n\n")
    return trim(s)
end

local function body_text(value: any): string
    if type(value) == "string" then return M.clean_text(value) end
    return text.render(value)
end

local function field_name(value: any): string?
    if type(value) == "table" then
        local name = trim((value :: any).displayName or (value :: any).name or (value :: any).emailAddress)
        if name ~= "" then return name end
    end
    return nil
end

local function issue_url(conn: any, key: string): string
    local base = trim(conn and conn.jira_base)
    base = base:gsub("/rest/api/%d+$", "")
    if base ~= "" and not base:find("api%.atlassian%.com", 1, false) then return base .. "/browse/" .. key end
    return "jira://issue/" .. key
end

local function version_of(row: any): string
    local f = type(row.fields) == "table" and row.fields or {}
    return tostring((f :: any).updated or row.updated or row.id or row.key or "")
end

local function item_from(conn: any, row: any): any
    local fields = type(row.fields) == "table" and row.fields or {}
    local key = tostring(row.key or row.id or "")
    local version = version_of(row)
    local title = M.clean_text((fields :: any).summary)
    if title == "" then title = key end
    local content = body_text((fields :: any).description)
    if content == "" then content = "# " .. title else content = "# " .. title .. "\n\n" .. content end
    local item_key = "jira:issue:" .. key
    return {
        item_key = item_key,
        dedup_key = item_key .. ":upsert:" .. version,
        op = "upsert",
        source_version = version ~= "" and version or nil,
        occurred_at = version ~= "" and version or nil,
        payload = {
            id = tostring(row.id or ""),
            key = key,
            entity = "issue",
            title = title,
            content = content,
            content_type = "text/markdown",
            source_url = issue_url(conn, key),
            properties = fields,
            created_at = type((fields :: any).created) == "string" and (fields :: any).created or nil,
            updated_at = version,
            status = type((fields :: any).status) == "table" and (fields :: any).status.name or nil,
            issue_type = type((fields :: any).issuetype) == "table" and (fields :: any).issuetype.name or nil,
            issue_priority = type((fields :: any).priority) == "table" and (fields :: any).priority.name or nil,
            assignee = field_name((fields :: any).assignee),
            reporter = field_name((fields :: any).reporter),
        },
    }
end

local function max_version(hw: any, items: { any }): string
    local max = type(hw) == "string" and hw or ""
    for _, item in ipairs(items) do
        local v = type(item.source_version) == "string" and item.source_version or ""
        if v > max then max = v end
    end
    return max
end

local function pull_page(req: any, deps: Deps?, keys_only: boolean): (any?, error?)
    req = type(req) == "table" and req or {}
    deps = type(deps) == "table" and deps or {}
    local tp = deps.transport or transport
    local api: any = deps.jira or jira
    local config = type(req.config) == "table" and req.config or {}
    local cursor: any = type(req.cursor) == "table" and req.cursor or { phase = "backfill", start_at = 0 }
    local component_id = trim(deps.component_id)
    if component_id == "" then component_id = trim(config.connection_id) end
    if component_id == "" then component_id = trim(ctx.get("component_id")) end

    local limit: integer = (tonumber(req.limit) or DEFAULT_LIMIT) :: integer
    if limit < 1 then limit = 1 end
    if limit > MAX_LIMIT then limit = MAX_LIMIT end

    local conn, cerr = tp.connect(component_id)
    if cerr and errors.is(cerr, errors.PERMISSION_DENIED) then return nil, cerr end
    if cerr or not conn then return data_error.connection(tostring(cerr or "no connection")) end

    -- A key listing pages in creation order, which edits leave unchanged.
    if keys_only and cursor.order ~= "created" then cursor = {} end
    local start_at: integer = (tonumber(cursor.start_at) or 0) :: integer
    local query: string
    if keys_only then
        query = type(cursor.query_jql) == "string" and cursor.query_jql or ("(" .. scoped_jql(config) .. ") ORDER BY created ASC")
    else
        local since: string? = nil
        if type(config.backfill_since) == "string" then since = config.backfill_since end
        query = type(cursor.query_jql) == "string" and cursor.query_jql or build_jql(config, cursor, since)
    end
    local token = type(cursor.next_page_token) == "string" and cursor.next_page_token or nil
    local res, res_err = api.search_issues(conn, query, start_at, limit, token)
    if res_err then return nil, res_err end
    if type(res) ~= "table" or not res.success then return data_error.from_result(res, "search Jira issues") end

    local data = type(res.data) == "table" and res.data or {}
    local rows = type((data :: any).issues) == "table" and (data :: any).issues or {}
    local items: { any } = {}
    local keys: { any } = {}
    for _, row in ipairs(rows :: { any }) do
        if keys_only then
            local key = tostring(row.key or row.id or "")
            local version = version_of(row)
            local item_key = "jira:issue:" .. key
            keys[#keys + 1] = { item_key = item_key, dedup_key = item_key .. ":upsert:" .. version }
        else
            items[#items + 1] = item_from(conn, row)
        end
    end

    local hw = keys_only and nil or max_version(cursor.hw, items)
    local has_more = false
    local next_cursor: any = keys_only and { start_at = 0, order = "created" } or { phase = "live", start_at = 0, hw = hw }

    if conn.deployment == "server" then
        local total = tonumber((data :: any).total)
        local next_start = start_at + #rows
        local server_more: boolean
        if total ~= nil then
            server_more = #rows > 0 and next_start < total
        elseif type((data :: any).isLast) == "boolean" then
            server_more = (data :: any).isLast == false and #rows > 0
        else
            server_more = #rows >= limit
        end
        if server_more then
            has_more = true
            next_cursor = keys_only
                and { start_at = next_start, query_jql = query, order = "created" }
                or { phase = cursor.phase or "backfill", start_at = next_start, hw = hw, query_jql = query }
        end
    else
        if type((data :: any).isLast) ~= "boolean" then
            return data_error.failure("provider_error", "Jira Cloud search response needs isLast", true, "provider")
        end
        if (data :: any).isLast == false then
            local next_token = (data :: any).nextPageToken
            if type(next_token) ~= "string" or next_token == "" or next_token == token then
                return data_error.failure("provider_error", "Jira Cloud search response needs an advancing nextPageToken", true, "provider")
            end
            has_more = true
            next_cursor = keys_only
                and { next_page_token = next_token, query_jql = query, order = "created" }
                or { phase = cursor.phase or "backfill", next_page_token = next_token, hw = hw, query_jql = query }
        end
    end

    if keys_only then
        return {
            success = true,
            keys = keys,
            next_cursor = next_cursor,
            has_more = has_more,
            retry_after_ms = (has_more and #keys == 0) and 0 or nil,
        }
    end
    return {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
        coverage = { mode = "delta" },
        retry_after_ms = (has_more and #items == 0) and 0 or nil,
    }
end

function M.pull(req: any, deps: Deps?): (any?, error?)
    return pull_page(req, deps, false)
end

function M.pull_keys(req: any, deps: Deps?): (any?, error?)
    return pull_page(req, deps, true)
end

return M
