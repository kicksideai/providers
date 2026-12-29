-- kickside.connection:connection handlers for a single Atlassian connection.
-- One Atlassian account/site + one credential (OAuth token, Cloud API token, or
-- Server PAT) authorizes BOTH Jira and Confluence, so there is ONE connection;
-- the Jira/Confluence agent tools resolve it and the per-product split lives at
-- the tool/resource layer. component_id arrives via ctx (context_required); the
-- transport turns it into an authenticated handle for either auth mode.
--
-- Validation/discovery hit generic REST endpoints through the transport directly
-- (no dependency on the product api libs), keeping this slice at the same layer
-- as jira/ and confluence/. Durable source flows are automation-owned: source
-- state is stored on the automation/poller, timing is cron-owned, and emitted
-- content lands in threads.

local base = require("base")
local transport = require("transport")
local atlassian_types = require("types")

local M = {}

type StatusResult = { success: boolean, status: string?, details: any?, error: string? }
type SimpleResult = { success: boolean, error: string?, details: any? }
type ResourceRow = { type: string, id: any, key: any, name: any, selectable: boolean }
type DiscoverResult = { success: boolean, resources: { ResourceRow }?, next_cursor: string?, error: string?, details: any? }

local PAGE_LIMIT = 100

local function parse_cursor(raw: any): (integer?, integer?, string?)
    if raw == nil or raw == "" then return 0, 0, nil end
    if type(raw) ~= "string" then return nil, nil, "invalid discovery cursor" end
    local j_str, c_str = (raw :: string):match("^jira:(%-?%d+)|confluence:(%-?%d+)$")
    if not j_str or not c_str then return nil, nil, "invalid discovery cursor: " .. (raw :: string) end
    local j_off, c_off = tonumber(j_str), tonumber(c_str)
    if not j_off or not c_off or j_off < -1 or c_off < -1 then
        return nil, nil, "invalid discovery cursor: " .. (raw :: string)
    end
    return math.floor(j_off) :: integer, math.floor(c_off) :: integer, nil
end

local function format_cursor(jira_next: integer?, confluence_next: integer?): string?
    if jira_next == nil and confluence_next == nil then return nil end
    return "jira:" .. tostring(jira_next or -1) .. "|confluence:" .. tostring(confluence_next or -1)
end

local component_id = base.component_id

local function open(): (atlassian_types.Conn?, error?)
    local id, err = component_id()
    if not id then return nil, err end
    return transport.connect(tostring(id))
end

function M.get_status(args: any): (StatusResult?, error?)
    return base.get_status(args)
end

-- A connection is valid if either product answers. A token may carry only one
-- product's scope, so we accept Jira OR Confluence; when neither answers, the
-- failure carries both failed Results.
function M.test_connection(args: any): (SimpleResult?, error?)
    local conn, err = open()
    if not conn then return nil, err end
    local jr, jira_err = transport.get(conn, conn.jira_base .. "/myself")
    if not jr then return nil, jira_err end
    if jr.success then return { success = true } end
    local cr, confluence_err = transport.get(conn, conn.confluence_base .. "/space?limit=1")
    if not cr then return nil, confluence_err end
    if cr.success then return { success = true } end
    return { success = false, error = tostring(jr.error or cr.error), details = { jira = jr, confluence = cr } }
end

-- List Jira projects and Confluence spaces the connection can reach; tolerate one
-- product being inaccessible. Resources are typed and marked selectable=true so
-- automation/source UIs can pick projects and spaces, with cursor pagination past 100.
function M.discover_resources(args: any, deps: any?): (DiscoverResult?, error?)
    local a = type(args) == "table" and args or {}
    local d = type(deps) == "table" and deps or {}
    local connect = d.open or open
    local get = d.get or transport.get

    local requested_type = type(a.type) == "string" and a.type ~= "" and (a.type :: string) or nil
    if requested_type and requested_type ~= "jira_project" and requested_type ~= "confluence_space" then
        return { success = true, resources = {} }
    end

    local jira_start, confluence_start, cursor_err = parse_cursor(a.cursor)
    if cursor_err then return { success = false, error = cursor_err } end

    local want_jira = (requested_type == nil or requested_type == "jira_project") and (jira_start :: integer) >= 0
    local want_confluence = (requested_type == nil or requested_type == "confluence_space") and (confluence_start :: integer) >= 0

    local conn, err = connect()
    if not conn then return nil, err end

    local resources: { ResourceRow } = {}
    local failures: { string } = {}
    local attempted = 0
    local details: { [string]: any } = {}
    local function note(product: string, result: any)
        local reason = tostring(result.error or "request failed")
        if result.status_code then reason = reason .. " (HTTP " .. tostring(result.status_code) .. ")" end
        failures[#failures + 1] = product .. ": " .. reason
    end

    local jira_next: integer? = nil
    if want_jira then
        attempted = attempted + 1
        local j_start = jira_start :: integer
        local jira_url = conn.deployment == "server"
            and (conn.jira_base .. "/project")
            or (conn.jira_base .. "/project/search?maxResults=" .. tostring(PAGE_LIMIT) .. (j_start > 0 and ("&startAt=" .. tostring(j_start)) or ""))
        local pj, jira_err = get(conn, jira_url)
        if not pj then return nil, jira_err end
        details.jira = pj
        if pj.success then
            local data: any = type(pj.data) == "table" and pj.data or {}
            local list: any = conn.deployment == "server" and pj.data or data.values
            local rows = type(list) == "table" and (list :: { any }) or {}
            for _, p in ipairs(rows) do
                if type(p) == "table" then
                    local proj: any = p
                    resources[#resources + 1] = {
                        type = "jira_project",
                        id = proj.id,
                        key = proj.key,
                        name = proj.name,
                        selectable = true,
                    }
                end
            end
            if conn.deployment ~= "server" and #rows > 0 then
                local total = tonumber(data.total)
                local start_at = tonumber(data.startAt) or j_start
                if data.isLast == false or (total ~= nil and (start_at + #rows) < total) then
                    jira_next = math.floor(start_at + #rows) :: integer
                end
            end
        else
            note("Jira", pj)
        end
    end

    local confluence_next: integer? = nil
    if want_confluence then
        attempted = attempted + 1
        local c_start = confluence_start :: integer
        local confluence_url = conn.confluence_base .. "/space?limit=" .. tostring(PAGE_LIMIT) .. (c_start > 0 and ("&start=" .. tostring(c_start)) or "")
        local sp, confluence_err = get(conn, confluence_url)
        if not sp then return nil, confluence_err end
        details.confluence = sp
        if sp.success then
            local data: any = type(sp.data) == "table" and sp.data or {}
            local rows = type(data.results) == "table" and (data.results :: { any }) or {}
            for _, s in ipairs(rows) do
                if type(s) == "table" then
                    local space: any = s
                    resources[#resources + 1] = {
                        type = "confluence_space",
                        id = space.id,
                        key = space.key,
                        name = space.name,
                        selectable = true,
                    }
                end
            end
            if #rows > 0 then
                local links = type(data._links) == "table" and data._links or nil
                local next_link = links and type((links :: any).next) == "string" and ((links :: any).next :: string) or nil
                if next_link and next_link ~= "" then
                    local next_start = tonumber(next_link:match("[?&]start=(%d+)")) or (c_start + #rows)
                    confluence_next = math.floor(next_start) :: integer
                end
            end
        else
            note("Confluence", sp)
        end
    end

    if attempted > 0 and #failures == attempted then
        return { success = false, error = table.concat(failures, "; "), details = details }
    end
    return { success = true, resources = resources, next_cursor = format_cursor(jira_next, confluence_next) }
end

function M.delete(args: any): (SimpleResult?, error?)
    return base.delete()
end

return M
