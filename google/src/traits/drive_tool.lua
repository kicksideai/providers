local transport = require("transport")
local drive = require("drive")
local ctx = require("ctx")
local tool_result = require("tool_result")

type Args = {
    action: string,
    fields: string?,
    query: string?,
    file_id: string?,
    name: string?,
    parent_id: string?,
    max_results: number?,
    page_token: string?,
}

local function connection_id(): string?
    local configured = ctx.get("connection_id")
    if type(configured) == "string" and configured ~= "" then return configured end
    return nil
end

local function file_list(data: any): any
    local d: any = type(data) == "table" and data or {}
    return { files = type(d.files) == "table" and d.files or {}, next_page_token = d.nextPageToken }
end

-- A failed Google answer is the tool's domain error carrying the failed Result:
-- Google's message, HTTP status and error body.
local function google_error(r: any): any
    return tool_result.domain_error(r.error, r)
end

local READS: { [string]: boolean } = {
    list_files = true,
    search_files = true,
    get_file = true,
    read_file = true,
}
local WRITES: { [string]: boolean } = { create_folder = true }

local function dispatch(args: Args, mode: string?): (any?, error?)
    local input: any = type(args) == "table" and args or {}
    local action = input.action
    if mode == "read" then
        if type(action) == "string" and WRITES[action] then
            return tool_result.fail(errors.PERMISSION_DENIED,
                "write action '" .. action .. "' is not permitted on read-only tool",
                { code = "invalid_action", action = action })
        end
        if type(action) ~= "string" or not READS[action] then
            return tool_result.domain_error("unknown read action '" .. tostring(action) .. "'",
                { code = "invalid_action" })
        end
    elseif mode == "write" then
        if type(action) == "string" and READS[action] then
            return tool_result.fail(errors.PERMISSION_DENIED,
                "read action '" .. action .. "' is not permitted on write tool",
                { code = "invalid_action", action = action })
        end
        if type(action) ~= "string" or not WRITES[action] then
            return tool_result.domain_error("unknown write action '" .. tostring(action) .. "'",
                { code = "invalid_action" })
        end
    end

    local is_write = mode == "write" or (mode == nil and type(action) == "string" and WRITES[action] == true)
    local conn, err = transport.connect(connection_id(), is_write)
    if not conn then return nil, err end

    if action == "list_files" then
        local r, r_err = drive.list_files(conn, input.query, input.max_results, input.page_token, input.fields)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        return tool_result.ok(file_list(r.data))

    elseif action == "search_files" then
        local query = input.query
        if not query then return tool_result.domain_error("query required (search text)") end
        local r, r_err = drive.search_files(conn, query, input.max_results, input.page_token, input.fields)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        return tool_result.ok(file_list(r.data))

    elseif action == "get_file" then
        local file_id = input.file_id
        if not file_id then return tool_result.domain_error("file_id required") end
        local r, r_err = drive.get_file(conn, file_id)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        return tool_result.ok(r.data)

    elseif action == "read_file" then
        local file_id = input.file_id
        if not file_id then return tool_result.domain_error("file_id required") end
        local meta, meta_err = drive.get_file(conn, file_id)
        if not meta then return nil, meta_err end
        if not meta.success then return google_error(meta) end
        local meta_data: any = type(meta.data) == "table" and meta.data or {}
        local mime: string = (meta_data.mimeType or "") :: string
        local r, r_err = drive.read_file(conn, file_id, mime)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        local r_data: any = type(r.data) == "table" and r.data or {}
        return { success = true, id = file_id, name = meta_data.name, mime_type = mime,
            content = (r_data.text or "") :: string }

    elseif action == "create_folder" then
        local name = input.name
        if not name then return tool_result.domain_error("name required") end
        local r, r_err = drive.create_folder(conn, name, input.parent_id)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        return tool_result.ok(r.data)

    else
        return tool_result.domain_error("unknown action '" .. tostring(action) ..
            "'. Use: list_files, search_files, get_file, read_file, create_folder")
    end
end

local function handler(args: Args): (any?, error?)
    return dispatch(args, nil)
end

local function read_handler(args: Args): (any?, error?)
    return dispatch(args, "read")
end

local function write_handler(args: Args): (any?, error?)
    return dispatch(args, "write")
end

return { handler = handler, read_handler = read_handler, write_handler = write_handler }
