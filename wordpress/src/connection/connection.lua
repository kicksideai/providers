-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local base = require("base")
local transport = require("transport")
local types = require("types")

local M = {}
M._base = base
M._transport = transport

type StatusResult = { success: boolean, status: string?, details: any?, error: string? }
type SimpleResult = { success: boolean, error: string?, status_code: integer?, details: any? }
type ResourceRow = {
    type: string,
    id: string,
    key: string,
    name: string,
    description: string?,
    url: string?,
    selectable: boolean,
    metadata: { rest_base: string? },
}
type DiscoverResult = { success: boolean, resources: { ResourceRow }?, next_cursor: string?, error: string?, status_code: integer?, details: any? }

local POST_TYPE = "wordpress_post_type"

local function open(): (types.Conn?, error?)
    local id, err = M._base.component_id()
    if not id then return nil, err end
    return M._transport.connect(tostring(id))
end

-- A failed WordPress answer: its message, HTTP status and error body.
local function wordpress_failure(result: any): any
    return { success = false, error = result.error, status_code = result.status_code, details = result.data }
end

-- test_connection authenticates as the stored user. GET /users/me answers
-- 401 for a wrong username or application password, which proves the
-- credential is checked rather than the public REST API answering.
function M.test_connection(_args: any): (SimpleResult?, error?)
    local conn, err = open()
    if not conn then return nil, err end
    local result, request_err = M._transport.current_user(conn)
    if not result then return nil, request_err end
    if not result.success then return wordpress_failure(result) end
    return { success = true }
end

function M.get_status(args: any): (StatusResult?, error?)
    return M._base.get_status(args)
end

local function optional_string(value: any): string?
    if type(value) == "string" and value ~= "" then return value end
    return nil
end

-- discover_resources lists the site's REST-visible post types (posts, pages
-- and any custom types). They form one flat, unpaginated list, so a
-- parent_id or cursor yields no rows.
function M.discover_resources(args: any): (DiscoverResult?, error?)
    args = type(args) == "table" and args or {}
    local kind = optional_string(args.type)
    if kind and kind ~= POST_TYPE then return { success = true, resources = {} } end
    if optional_string(args.parent_id) or optional_string(args.cursor) then return { success = true, resources = {} } end

    local conn, err = open()
    if not conn then return nil, err end
    local result, request_err = M._transport.list_post_types(conn)
    if not result then return nil, request_err end
    if not result.success then return wordpress_failure(result) end

    local search = type(args.q) == "string" and M._base.trim(args.q):lower() or ""
    local slugs: { string } = {}
    for slug, item in pairs(type(result.data) == "table" and result.data or {}) do
        if type(slug) == "string" and type(item) == "table" and optional_string(item.rest_base) then
            slugs[#slugs + 1] = slug
        end
    end
    table.sort(slugs)
    local resources: { ResourceRow } = {}
    for _, slug in ipairs(slugs) do
        local item = result.data[slug]
        local name = optional_string(item.name) or slug
        if search == "" or slug:lower():find(search, 1, true) or (name :: string):lower():find(search, 1, true) then
            resources[#resources + 1] = {
                type = POST_TYPE,
                id = slug,
                key = slug,
                name = name :: string,
                description = optional_string(item.description),
                url = conn.site_url,
                selectable = true,
                metadata = { rest_base = optional_string(item.rest_base) },
            }
        end
    end
    return { success = true, resources = resources }
end

function M.delete(_args: any): ({ success: boolean }?, error?)
    return M._base.delete()
end

return M
