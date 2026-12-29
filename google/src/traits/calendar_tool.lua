local transport = require("transport")
local calendar = require("calendar")
local time = require("time")
local json = require("json")
local ctx = require("ctx")
local tool_result = require("tool_result")

type Args = {
    action: string,
    fields: string?,
    calendar_id: string?,
    event_id: string?,
    time_min: string?,
    time_max: string?,
    query: string?,
    max_results: number?,
    summary: string?,
    description: string?,
    location: string?,
    start_time: string?,
    end_time: string?,
    start_date: string?,
    end_date: string?,
    attendees: { string }?,
    page_token: string?,
}

local function connection_id(): string?
    local configured = ctx.get("connection_id")
    if type(configured) == "string" and configured ~= "" then return configured end
    return nil
end

local function build_event(args: Args): any
    local body: { [string]: any } = {}
    if args.summary then body.summary = args.summary end
    if args.description then body.description = args.description end
    if args.location then body.location = args.location end
    if args.start_time then body.start = { dateTime = args.start_time }
    elseif args.start_date then body.start = { date = args.start_date } end
    if args.end_time then body["end"] = { dateTime = args.end_time }
    elseif args.end_date then body["end"] = { date = args.end_date } end
    if args.attendees and #args.attendees > 0 then
        local list: { any } = {}
        for _, email in ipairs(args.attendees) do list[#list + 1] = { email = email } end
        body.attendees = list
    end
    return body
end

-- An event time holds either a date or a dateTime: setting one removes the other.
local function event_changes(args: Args): any
    local body = build_event(args)
    for _, name in ipairs({ "start", "end" }) do
        local moment = body[name]
        if moment then
            if moment.dateTime then moment.date = json.null else moment.dateTime = json.null end
        end
    end
    return body
end

-- A failed Google answer is the tool's domain error carrying the failed Result:
-- Google's message, HTTP status and error body.
local function google_error(r: any): any
    return tool_result.domain_error(r.error, r)
end

-- The event as Google keeps it now, and that the write succeeded.
local function written(event: any): any
    local record: { [string]: any } = {}
    if type(event) == "table" then
        for k, v in pairs(event) do record[k] = v end
    end
    record.success = true
    return tool_result.ok(record)
end

local READS: { [string]: boolean } = { list_calendars = true, list_events = true, get_event = true }
local WRITES: { [string]: boolean } = { create_event = true, update_event = true, delete_event = true }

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

    local calendar_id = input.calendar_id

    if action == "list_calendars" then
        local r, r_err = calendar.list_calendars(conn, input.max_results, input.page_token, input.fields)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        local data: any = type(r.data) == "table" and r.data or {}
        return { success = true, calendars = type(data.items) == "table" and data.items or {}, next_page_token = data.nextPageToken }

    elseif action == "list_events" then
        local time_min = input.time_min
        if not time_min or time_min == "" then time_min = time.now():format(time.RFC3339NANO) end
        local r, r_err = calendar.list_events(conn, calendar_id, {
            fields = input.fields,
            time_min = time_min,
            time_max = input.time_max,
            max_results = input.max_results or 10,
            page_token = input.page_token,
            q = input.query,
            order_by = "startTime",
            single_events = true,
        })
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        local data: any = type(r.data) == "table" and r.data or {}
        return { success = true, events = type(data.items) == "table" and data.items or {}, next_page_token = data.nextPageToken }

    elseif action == "get_event" then
        local event_id = input.event_id
        if not event_id then return tool_result.domain_error("event_id required") end
        local r, r_err = calendar.get_event(conn, calendar_id, event_id)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        return tool_result.ok(r.data)

    elseif action == "create_event" then
        if not input.summary then return tool_result.domain_error("summary required") end
        if not (input.start_time or input.start_date) then return tool_result.domain_error("start_time or start_date required") end
        if not (input.end_time or input.end_date) then return tool_result.domain_error("end_time or end_date required") end
        local r, r_err = calendar.create_event(conn, calendar_id, build_event(input))
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        return written(r.data)

    elseif action == "update_event" then
        local event_id = input.event_id
        if not event_id then return tool_result.domain_error("event_id required") end
        local r, r_err = calendar.update_event(conn, calendar_id, event_id, event_changes(input))
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        return written(r.data)

    elseif action == "delete_event" then
        local event_id = input.event_id
        if not event_id then return tool_result.domain_error("event_id required") end
        local r, r_err = calendar.delete_event(conn, calendar_id, event_id)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        return { success = true, id = event_id, deleted = true }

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
