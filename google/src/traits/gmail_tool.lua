local transport = require("transport")
local gmail = require("gmail")
local ctx = require("ctx")
local tool_result = require("tool_result")

-- Tool arguments, mirroring the input_schema in _index.yaml.
type Args = {
    action: string,
    fields: string?,
    metadata_headers: { string }?,
    query: string?,
    message_id: string?,
    thread_id: string?,
    draft_id: string?,
    to: string?,
    cc: string?,
    bcc: string?,
    subject: string?,
    body: string?,
    html: string?,
    in_reply_to: string?,
    max_results: number?,
    page_token: string?,
}

local function connection_id(): string?
    local configured = ctx.get("connection_id")
    if type(configured) == "string" and configured ~= "" then return configured end
    return nil
end

-- Message and draft ids are enriched with summary metadata; thread lists supply a snippet.
type RowReader = (any, any, Args) -> (any?, any?, error?)

local function list_page(conn: any, data: any, key: string, read_row: RowReader, args: Args): (any?, any?, error?)
    local d: any = type(data) == "table" and data or {}
    local rows: { any } = {}
    for _, entry in ipairs(d[key] or {}) do
        local row, failed, err = read_row(conn, entry, args)
        if err then return nil, nil, err end
        if failed then return nil, failed, nil end
        rows[#rows + 1] = row
    end
    local page: any = { next_page_token = d.nextPageToken, result_size_estimate = d.resultSizeEstimate }
    page[key] = rows
    return page, nil, nil
end

local function message_row(conn: any, entry: any, args: Args): (any?, any?, error?)
    local headers = args.metadata_headers
    if not headers and not args.fields then headers = {"Subject", "From", "To", "Cc", "Date"} end
    local r, err = gmail.get_message_metadata(conn, entry.id, headers, args.fields)
    if not r then return nil, nil, err end
    if not r.success then return nil, r, nil end
    return (args.fields or args.metadata_headers) and r.data or gmail.message_row(r.data), nil, nil
end

local function thread_row(conn: any, entry: any, args: Args): (any?, any?, error?)
    if not args.fields and not args.metadata_headers then
        return {id = entry.id, snippet = entry.snippet, historyId = entry.historyId}, nil, nil
    end
    local r, err = gmail.get_thread_metadata(conn, entry.id, args.metadata_headers, args.fields)
    if not r then return nil, nil, err end
    if not r.success then return nil, r, nil end
    return r.data, nil, nil
end

local function draft_row(conn: any, entry: any, args: Args): (any?, any?, error?)
    local r, err = gmail.get_draft(conn, entry.id, args.fields and "full" or "metadata", args.fields)
    if not r then return nil, nil, err end
    if not r.success then return nil, r, nil end
    local data: any = type(r.data) == "table" and r.data or {}
    return args.fields and data or { id = data.id, message = gmail.message_row(data.message) }, nil, nil
end

local function compose(args: Args): any
    return {
        to = args.to, cc = args.cc, bcc = args.bcc,
        subject = args.subject, body = args.body, html = args.html,
    }
end

-- A failed Google answer is the tool's domain error carrying the failed Result:
-- Google's message, HTTP status and error body.
local function google_error(r: any): any
    return tool_result.domain_error(r.error, r)
end

local function is_draft(message: any): boolean
    for _, label in ipairs(message.labelIds or {}) do
        if label == "DRAFT" then return true end
    end
    return false
end

-- A reply draft: thread_id names the conversation. The draft answers its newest
-- message that is not itself a draft (or in_reply_to, a Gmail message id in that
-- thread): Message-ID and References come from that message, the Subject defaults
-- to "Re: <its subject>" and To defaults to its sender. Returns the message to
-- draft or a domain error.
local function compose_reply(conn: any, args: Args): (any?, any?, error?)
    local message: any = compose(args)
    local thread_id = args.thread_id
    if type(thread_id) ~= "string" or thread_id == "" then return message, nil, nil end
    local r, r_err = gmail.get_thread_metadata(conn, thread_id, { "Message-ID", "References", "Subject", "From", "Reply-To" })
    if not r then return nil, nil, r_err end
    if not r.success then return nil, google_error(r), nil end
    local messages: { any } = type(r.data) == "table" and r.data.messages or {}
    local answer: any = nil
    for _, m in ipairs(messages) do
        if args.in_reply_to == nil then
            if not is_draft(m) then answer = m end
        elseif m.id == args.in_reply_to then
            answer = m
        end
    end
    if answer == nil and args.in_reply_to == nil then
        return nil, tool_result.domain_error("thread " .. thread_id .. " has no message to reply to"), nil
    end
    if answer == nil then
        return nil, tool_result.domain_error("in_reply_to is not a message in thread " .. thread_id), nil
    end
    local headers = type(answer.payload) == "table" and answer.payload.headers or {}
    local id = gmail.get_header(headers, "Message-ID")
    local refs = gmail.get_header(headers, "References")
    local subject = gmail.get_header(headers, "Subject") or ""
    message.thread_id = thread_id
    if id and id ~= "" then
        message.in_reply_to = id
        message.references = (refs and refs ~= "" and (refs .. " ") or "") .. id
    end
    if message.subject == nil or message.subject == "" then
        message.subject = subject:lower():find("^re:") and subject or ("Re: " .. subject)
    end
    if message.to == nil or message.to == "" then
        message.to = gmail.get_header(headers, "Reply-To") or gmail.get_header(headers, "From")
    end
    return message, nil, nil
end

local READS: { [string]: boolean } = {
    list_messages = true,
    get_message = true,
    list_threads = true,
    get_thread = true,
    list_labels = true,
    list_drafts = true,
    get_draft = true,
}
local WRITES: { [string]: boolean } = { create_draft = true, update_draft = true, delete_draft = true }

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

    if action == "list_drafts" and input.metadata_headers ~= nil then
        return tool_result.domain_error("metadata_headers is supported for message/thread lists; the Gmail drafts API does not support it")
    end

    if action == "list_messages" then
        local r, r_err = gmail.list_messages(conn, input.query, input.max_results, input.page_token)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        local page, failed, page_err = list_page(conn, r.data, "messages", message_row, input)
        if page_err then return nil, page_err end
        if failed then return google_error(failed) end
        return tool_result.ok(page)

    elseif action == "get_message" then
        local message_id = input.message_id
        if not message_id then return tool_result.domain_error("message_id required") end
        local r, r_err = gmail.get_message(conn, message_id)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        return tool_result.ok(gmail.message_record(r.data))

    elseif action == "list_threads" then
        local r, r_err = gmail.list_threads(conn, input.query, input.max_results, input.page_token)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        local page, failed, page_err = list_page(conn, r.data, "threads", thread_row, input)
        if page_err then return nil, page_err end
        if failed then return google_error(failed) end
        return tool_result.ok(page)

    elseif action == "get_thread" then
        local thread_id = input.thread_id
        if not thread_id then return tool_result.domain_error("thread_id required") end
        local r, r_err = gmail.get_thread(conn, thread_id)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        local data: any = type(r.data) == "table" and r.data or {}
        local thread: any = {}
        for key, value in pairs(data) do thread[key] = value end
        local messages: { any } = {}
        local raw_messages = type(data.messages) == "table" and data.messages or {}
        for _, m in ipairs(raw_messages) do messages[#messages + 1] = gmail.message_record(m) end
        thread.messages = messages
        return tool_result.ok(thread)

    elseif action == "list_labels" then
        local limit = input.max_results or 10
        local offset = input.page_token == nil and 0 or tonumber(input.page_token)
        if type(limit) ~= "number" or limit < 1 or limit > 500 or limit ~= math.floor(limit) then
            return tool_result.domain_error("max_results must be an integer between 1 and 500")
        end
        if not offset or offset ~= offset or offset == math.huge or offset == -math.huge or offset < 0 or offset ~= math.floor(offset) then
            return tool_result.domain_error("page_token must be a nonnegative label offset")
        end
        local r, r_err = gmail.list_labels(conn, input.fields)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        local labels = type(r.data) == "table" and type(r.data.labels) == "table" and r.data.labels or {}
        local rows: {any} = {}
        for index = offset + 1, math.min(#labels, offset + limit) do
            local label = labels[index]
            rows[#rows + 1] = input.fields and label or {id = label.id, name = label.name, type = label.type}
        end
        return {success = true, labels = rows,
            next_page_token = offset + #rows < #labels and tostring(offset + #rows) or nil}

    elseif action == "list_drafts" then
        local r, r_err = gmail.list_drafts(conn, input.max_results, input.page_token)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        local page, failed, page_err = list_page(conn, r.data, "drafts", draft_row, input)
        if page_err then return nil, page_err end
        if failed then return google_error(failed) end
        return tool_result.ok(page)

    elseif action == "get_draft" then
        local draft_id = input.draft_id
        if not draft_id then return tool_result.domain_error("draft_id required") end
        local r, r_err = gmail.get_draft(conn, draft_id)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        local data: any = type(r.data) == "table" and r.data or {}
        local draft: any = {}
        for key, value in pairs(data) do draft[key] = value end
        draft.message = gmail.message_record(data.message)
        return tool_result.ok(draft)

    elseif action == "create_draft" then
        if not (input.to or input.subject or input.body or input.html) then
            return tool_result.domain_error("provide at least one of to, subject, body, html")
        end
        local message, failed, m_err = compose_reply(conn, input)
        if m_err then return nil, m_err end
        if failed then return failed end
        local r, r_err = gmail.create_draft(conn, message)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        return tool_result.ok(r.data)

    elseif action == "update_draft" then
        local draft_id = input.draft_id
        if not draft_id then return tool_result.domain_error("draft_id required") end
        local message, failed, m_err = compose_reply(conn, input)
        if m_err then return nil, m_err end
        if failed then return failed end
        local r, r_err = gmail.update_draft(conn, draft_id, message)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        return tool_result.ok(r.data)

    elseif action == "delete_draft" then
        local draft_id = input.draft_id
        if not draft_id then return tool_result.domain_error("draft_id required") end
        local r, r_err = gmail.delete_draft(conn, draft_id)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        return { success = true, id = draft_id, deleted = true }

    else
        return tool_result.domain_error("unknown action '" .. tostring(action) .. "'")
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
