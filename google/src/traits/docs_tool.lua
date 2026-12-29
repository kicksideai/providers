local transport = require("transport")
local docs = require("docs")
local ctx = require("ctx")
local tool_result = require("tool_result")

type Args = {
    action: string,
    fields: string?,
    document_id: string?,
    title: string?,
    max_results: number?,
    page_token: string?,
}

local function connection_id(): string?
    local configured = ctx.get("connection_id")
    if type(configured) == "string" and configured ~= "" then return configured end
    return nil
end

-- A failed Google answer is the tool's domain error carrying the failed Result:
-- Google's message, HTTP status and error body.
local function google_error(r: any): any
    return tool_result.domain_error(r.error, r)
end

local READS: { [string]: boolean } = { list_documents = true, get_document = true, read_document = true }
local WRITES: { [string]: boolean } = { create_document = true }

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

    if action == "list_documents" then
        local r, r_err = docs.list_documents(conn, input.max_results, input.page_token, input.fields)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        local data: any = type(r.data) == "table" and r.data or {}
        return { success = true, documents = type(data.files) == "table" and data.files or {}, next_page_token = data.nextPageToken }

    elseif action == "get_document" then
        local document_id = input.document_id
        if not document_id then return tool_result.domain_error("document_id required") end
        local r, r_err = docs.get_document(conn, document_id)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        return tool_result.ok(r.data)

    elseif action == "read_document" then
        local document_id = input.document_id
        if not document_id then return tool_result.domain_error("document_id required") end
        local r, r_err = docs.get_document_text(conn, document_id)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        local data: any = type(r.data) == "table" and r.data or {}
        return { success = true, document_id = document_id, content = (data.text or "") :: string }

    elseif action == "create_document" then
        local title = input.title
        if not title then return tool_result.domain_error("title required") end
        local r, r_err = docs.create_document(conn, title)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        return tool_result.ok(r.data)

    else
        return tool_result.domain_error("unknown action '" .. tostring(action) ..
            "'. Use: list_documents, get_document, read_document, create_document")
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
