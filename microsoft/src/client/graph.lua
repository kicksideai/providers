-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Microsoft Graph v1.0 domain operations for Profile, Outlook Mail, Calendar, and OneDrive.
local base64 = require("base64")
local http = require("http")

local M = {}

local function req_string(params: { [string]: unknown }, key: string): (string?, error?)
    local v = params[key]
    if type(v) ~= "string" or v == "" then
        return nil, errors.new({ kind = errors.INVALID, message = key .. " is required" })
    end
    return v, nil
end

local function opt_int(v: unknown, default: integer, min_v: integer, max_v: integer): integer
    local n = tonumber(v)
    if not n then return default end
    n = math.floor(n)
    if n < min_v then return min_v end
    if n > max_v then return max_v end
    return n
end

function M.escape_odata_string(value: string): string
    return (value:gsub("'", "''"))
end

function M.escape_search_term(value: string): string
    return (value:gsub('"', '\\"'):gsub("[%c]", " "))
end

function M.safe_id(value: string): string
    return http.url_encode(value)
end

-- Profile
function M.get_profile(token: string, opts: { [string]: unknown }?): (unknown, error?)
    local data, _, err = http.request("GET", "/me", token, {
        query = { ["$select"] = "id,displayName,mail,userPrincipalName" },
        deadline = opts and opts.deadline :: string?,
        base_url = opts and opts.base_url :: string?,
        http = opts and opts.http :: any,
    })
    return data, err
end

-- Mail (read)
function M.list_mail_folders(token: string, params: { [string]: unknown }?, opts: { [string]: unknown }?): (unknown, error?)
    local p = params or {}
    local query: { [string]: unknown } = {
        ["$top"] = opt_int(p.top or p.limit, 100, 1, 100),
        ["$select"] = "id,displayName,parentFolderId,childFolderCount,unreadItemCount,totalItemCount,isHidden",
    }
    if type(p.cursor) == "string" and p.cursor ~= "" then
        local data, _, err = http.request("GET", p.cursor, token, opts :: any)
        return data, err
    end
    local data, _, err = http.request("GET", "/me/mailFolders", token, {
        query = query,
        deadline = opts and opts.deadline :: string?,
        base_url = opts and opts.base_url :: string?,
        http = opts and opts.http :: any,
    })
    return data, err
end

function M.list_messages(token: string, params: { [string]: unknown }?, opts: { [string]: unknown }?): (unknown, error?)
    local p = params or {}
    local path = "/me/messages"
    if type(p.folder_id) == "string" and p.folder_id ~= "" then
        path = "/me/mailFolders/" .. M.safe_id(p.folder_id) .. "/messages"
    end
    local query: { [string]: unknown } = {
        ["$top"] = opt_int(p.top or p.limit, 25, 1, 100),
        ["$orderby"] = type(p.orderby) == "string" and p.orderby or "receivedDateTime desc",
        ["$select"] = "id,conversationId,internetMessageId,parentFolderId,subject,bodyPreview,from,toRecipients,ccRecipients,receivedDateTime,isRead,isDraft,flag,hasAttachments,importance,categories",
    }
    if type(p.filter) == "string" and p.filter ~= "" then
        query["$filter"] = p.filter
    end
    if type(p.search) == "string" and p.search ~= "" then
        query["$search"] = '"' .. M.escape_search_term(p.search) .. '"'
        -- Graph does not allow $orderby with $search.
        query["$orderby"] = nil
    end
    if type(p.skip) == "number" and p.skip > 0 then
        query["$skip"] = math.floor(p.skip)
    end
    local headers: { [string]: string } = {}
    if type(p.search) == "string" and p.search ~= "" then
        headers.ConsistencyLevel = "eventual"
    end
    if type(p.cursor_url) == "string" and p.cursor_url ~= "" then
        local data, _, err = http.request("GET", p.cursor_url, token, {
            headers = headers,
            deadline = opts and opts.deadline :: string?,
            base_url = opts and opts.base_url :: string?,
            http = opts and opts.http :: any,
        })
        return data, err
    end
    local data, _, err = http.request("GET", path, token, {
        query = query,
        headers = headers,
        deadline = opts and opts.deadline :: string?,
        base_url = opts and opts.base_url :: string?,
        http = opts and opts.http :: any,
    })
    return data, err
end

function M.get_message(token: string, params: { [string]: unknown }, opts: { [string]: unknown }?): (unknown, error?)
    local id, id_err = req_string(params, "id")
    if not id then return nil, id_err end
    local data, _, err = http.request("GET", "/me/messages/" .. M.safe_id(id), token, {
        query = {
            ["$select"] = "id,conversationId,internetMessageId,parentFolderId,subject,body,bodyPreview,from,toRecipients,ccRecipients,bccRecipients,replyTo,receivedDateTime,isRead,isDraft,flag,hasAttachments,categories,internetMessageHeaders",
        },
        deadline = opts and opts.deadline :: string?,
        base_url = opts and opts.base_url :: string?,
        http = opts and opts.http :: any,
    })
    return data, err
end

function M.list_attachments(token: string, params: { [string]: unknown }, opts: { [string]: unknown }?): (unknown, error?)
    local id, id_err = req_string(params, "message_id")
    if not id then id, id_err = req_string(params, "id") end
    if not id then return nil, id_err end
    local data, _, err = http.request("GET", "/me/messages/" .. M.safe_id(id) .. "/attachments", token, {
        query = { ["$select"] = "id,name,contentType,size,isInline,contentId" },
        deadline = opts and opts.deadline :: string?,
        base_url = opts and opts.base_url :: string?,
        http = opts and opts.http :: any,
    })
    return data, err
end

function M.get_attachment(token: string, params: { [string]: unknown }, opts: { [string]: unknown }?): (unknown, error?)
    local mid, merr = req_string(params, "message_id")
    if not mid then return nil, merr end
    local aid, aerr = req_string(params, "attachment_id")
    if not aid then return nil, aerr end
    local data, _, err = http.request("GET", "/me/messages/" .. M.safe_id(mid) .. "/attachments/" .. M.safe_id(aid), token, {
        deadline = opts and opts.deadline :: string?,
        base_url = opts and opts.base_url :: string?,
        http = opts and opts.http :: any,
    })
    return data, err
end

function M.delta_messages(token: string, folder_id: string, delta_url: string?, limit: integer?, opts: { [string]: unknown }?): (unknown, error?)
    if type(delta_url) == "string" and delta_url ~= "" then
        local data, _, err = http.request("GET", delta_url, token, {
            deadline = opts and opts.deadline :: string?,
            base_url = opts and opts.base_url :: string?,
            http = opts and opts.http :: any,
        })
        return data, err
    end
    local path = "/me/mailFolders/" .. M.safe_id(folder_id) .. "/messages/delta"
    local data, _, err = http.request("GET", path, token, {
        query = {
            ["$top"] = opt_int(limit, 50, 1, 100),
            ["$select"] = "id,conversationId,internetMessageId,parentFolderId,subject,bodyPreview,from,toRecipients,ccRecipients,receivedDateTime,lastModifiedDateTime,isRead,isDraft,flag,hasAttachments,categories",
        },
        deadline = opts and opts.deadline :: string?,
        base_url = opts and opts.base_url :: string?,
        http = opts and opts.http :: any,
    })
    return data, err
end

-- Mail (write — approval required)
local function recipient_list(list: unknown): { { emailAddress: { address: string, name: string? } } }
    local out: { { emailAddress: { address: string, name: string? } } } = {}
    if type(list) == "string" and list ~= "" then
        out[1] = { emailAddress = { address = list } }
        return out
    end
    if type(list) ~= "table" then return out end
    for _, item in ipairs(list :: { unknown }) do
        if type(item) == "string" and item ~= "" then
            out[#out + 1] = { emailAddress = { address = item } }
        elseif type(item) == "table" then
            local rec = item :: { address: string?, name: string? }
            if type(rec.address) == "string" and rec.address ~= "" then
                out[#out + 1] = { emailAddress = { address = rec.address, name = rec.name } }
            end
        end
    end
    return out
end

local function build_mail_payload(params: { [string]: unknown }): ({ [string]: unknown }?, error?)
    local subject, serr = req_string(params, "subject")
    if not subject then return nil, serr end
    local to = recipient_list(params.to)
    if #to == 0 then
        return nil, errors.new({ kind = errors.INVALID, message = "at least one recipient in to is required" })
    end
    local content_type = tostring(params.content_type or "Text")
    if content_type:lower() == "html" or content_type:lower() == "text/html" then
        content_type = "HTML"
    else
        content_type = "Text"
    end
    local msg: { [string]: unknown } = {
        subject = subject,
        body = { contentType = content_type, content = tostring(params.body or "") },
        toRecipients = to,
    }
    local cc = recipient_list(params.cc)
    if #cc > 0 then msg.ccRecipients = cc end
    local bcc = recipient_list(params.bcc)
    if #bcc > 0 then msg.bccRecipients = bcc end
    if type(params.attachments) == "table" then
        local atts: { { [string]: unknown } } = {}
        for _, att in ipairs(params.attachments :: { { name: string?, content_type: string?, content_base64: string?, content: string? } }) do
            if type(att) == "table" and type(att.name) == "string" then
                local bytes = att.content_base64 or (att.content and base64.encode(att.content))
                if bytes then
                    atts[#atts + 1] = {
                        ["@odata.type"] = "#microsoft.graph.fileAttachment",
                        name = att.name,
                        contentType = att.content_type or "application/octet-stream",
                        contentBytes = bytes,
                    }
                end
            end
        end
        if #atts > 0 then msg.attachments = atts end
    end
    return msg, nil
end

function M.send_mail(token: string, params: { [string]: unknown }, opts: { [string]: unknown }?): (unknown, error?)
    local msg, merr = build_mail_payload(params)
    if not msg then return nil, merr end
    local data, _, err = http.request("POST", "/me/sendMail", token, {
        body = { message = msg, saveToSentItems = params.save_to_sent_items ~= false },
        deadline = opts and opts.deadline :: string?,
        base_url = opts and opts.base_url :: string?,
        http = opts and opts.http :: any,
    })
    return data, err
end

function M.create_draft(token: string, params: { [string]: unknown }, opts: { [string]: unknown }?): (unknown, error?)
    local msg, merr = build_mail_payload(params)
    if not msg then return nil, merr end
    local data, _, err = http.request("POST", "/me/messages", token, {
        body = msg,
        deadline = opts and opts.deadline :: string?,
        base_url = opts and opts.base_url :: string?,
        http = opts and opts.http :: any,
    })
    return data, err
end

function M.move_message(token: string, params: { [string]: unknown }, opts: { [string]: unknown }?): (unknown, error?)
    local id, id_err = req_string(params, "id")
    if not id then return nil, id_err end
    local dest, dest_err = req_string(params, "destination_folder_id")
    if not dest then return nil, dest_err end
    local data, _, err = http.request("POST", "/me/messages/" .. M.safe_id(id) .. "/move", token, {
        body = { destinationId = dest },
        deadline = opts and opts.deadline :: string?,
        base_url = opts and opts.base_url :: string?,
        http = opts and opts.http :: any,
    })
    return data, err
end

-- Calendar
function M.list_calendars(token: string, params: { [string]: unknown }?, opts: { [string]: unknown }?): (unknown, error?)
    local p = params or {}
    local data, _, err = http.request("GET", "/me/calendars", token, {
        query = {
            ["$top"] = opt_int(p.top or p.limit, 50, 1, 100),
            ["$select"] = "id,name,color,isDefaultCalendar,canEdit,owner",
        },
        deadline = opts and opts.deadline :: string?,
        base_url = opts and opts.base_url :: string?,
        http = opts and opts.http :: any,
    })
    return data, err
end

function M.list_events(token: string, params: { [string]: unknown }?, opts: { [string]: unknown }?): (unknown, error?)
    local p = params or {}
    if type(p.cursor_url) == "string" and p.cursor_url ~= "" then
        local data, _, err = http.request("GET", p.cursor_url, token, {
            deadline = opts and opts.deadline :: string?,
            base_url = opts and opts.base_url :: string?,
            http = opts and opts.http :: any,
        })
        return data, err
    end
    local path = "/me/events"
    if type(p.calendar_id) == "string" and p.calendar_id ~= "" then
        path = "/me/calendars/" .. M.safe_id(p.calendar_id) .. "/events"
    end
    local query: { [string]: unknown } = {
        ["$top"] = opt_int(p.top or p.limit, 25, 1, 100),
        ["$orderby"] = "start/dateTime asc",
        ["$select"] = "id,subject,start,end,location,organizer,attendees,isAllDay,webLink,bodyPreview,lastModifiedDateTime",
    }
    if type(p.filter) == "string" and p.filter ~= "" then
        query["$filter"] = p.filter
    end
    local data, _, err = http.request("GET", path, token, {
        query = query,
        deadline = opts and opts.deadline :: string?,
        base_url = opts and opts.base_url :: string?,
        http = opts and opts.http :: any,
    })
    return data, err
end

function M.get_event(token: string, params: { [string]: unknown }, opts: { [string]: unknown }?): (unknown, error?)
    local id, id_err = req_string(params, "id")
    if not id then return nil, id_err end
    local data, _, err = http.request("GET", "/me/events/" .. M.safe_id(id), token, {
        deadline = opts and opts.deadline :: string?,
        base_url = opts and opts.base_url :: string?,
        http = opts and opts.http :: any,
    })
    return data, err
end

function M.create_event(token: string, params: { [string]: unknown }, opts: { [string]: unknown }?): (unknown, error?)
    local subject, serr = req_string(params, "subject")
    if not subject then return nil, serr end
    local start_time, sterr = req_string(params, "start_time")
    if not start_time then return nil, sterr end
    local end_time, eterr = req_string(params, "end_time")
    if not end_time then return nil, eterr end
    local tz = type(params.time_zone) == "string" and params.time_zone or "UTC"
    local body: { [string]: unknown } = {
        subject = subject,
        start = { dateTime = start_time, timeZone = tz },
        ["end"] = { dateTime = end_time, timeZone = tz },
    }
    if type(params.body) == "string" and params.body ~= "" then
        body.body = { contentType = "Text", content = params.body }
    end
    if type(params.location) == "string" and params.location ~= "" then
        body.location = { displayName = params.location }
    end
    if type(params.attendees) == "table" then
        local attendees: { { [string]: unknown } } = {}
        for _, a in ipairs(params.attendees :: { unknown }) do
            if type(a) == "string" and a ~= "" then
                attendees[#attendees + 1] = { emailAddress = { address = a }, type = "required" }
            end
        end
        body.attendees = attendees
    end
    local path = "/me/events"
    if type(params.calendar_id) == "string" and params.calendar_id ~= "" then
        path = "/me/calendars/" .. M.safe_id(params.calendar_id) .. "/events"
    end
    local data, _, err = http.request("POST", path, token, {
        body = body,
        deadline = opts and opts.deadline :: string?,
        base_url = opts and opts.base_url :: string?,
        http = opts and opts.http :: any,
    })
    return data, err
end

function M.update_event(token: string, params: { [string]: unknown }, opts: { [string]: unknown }?): (unknown, error?)
    local id, id_err = req_string(params, "id")
    if not id then return nil, id_err end
    local body: { [string]: unknown } = {}
    local tz = type(params.time_zone) == "string" and params.time_zone or "UTC"
    if type(params.subject) == "string" then body.subject = params.subject end
    if type(params.start_time) == "string" then body.start = { dateTime = params.start_time, timeZone = tz } end
    if type(params.end_time) == "string" then body["end"] = { dateTime = params.end_time, timeZone = tz } end
    if type(params.location) == "string" then body.location = { displayName = params.location } end
    if type(params.body) == "string" then body.body = { contentType = "Text", content = params.body } end
    if next(body) == nil then
        return nil, errors.new({ kind = errors.INVALID, message = "at least one field to update is required" })
    end
    local data, _, err = http.request("PATCH", "/me/events/" .. M.safe_id(id), token, {
        body = body,
        deadline = opts and opts.deadline :: string?,
        base_url = opts and opts.base_url :: string?,
        http = opts and opts.http :: any,
    })
    return data, err
end

function M.delete_event(token: string, params: { [string]: unknown }, opts: { [string]: unknown }?): (unknown, error?)
    local id, id_err = req_string(params, "id")
    if not id then return nil, id_err end
    local data, _, err = http.request("DELETE", "/me/events/" .. M.safe_id(id), token, {
        deadline = opts and opts.deadline :: string?,
        base_url = opts and opts.base_url :: string?,
        http = opts and opts.http :: any,
    })
    return data, err
end

-- OneDrive
function M.list_drive_items(token: string, params: { [string]: unknown }?, opts: { [string]: unknown }?): (unknown, error?)
    local p = params or {}
    if type(p.cursor_url) == "string" and p.cursor_url ~= "" then
        local data, _, err = http.request("GET", p.cursor_url, token, {
            deadline = opts and opts.deadline :: string?,
            base_url = opts and opts.base_url :: string?,
            http = opts and opts.http :: any,
        })
        return data, err
    end
    local path = "/me/drive/root/children"
    if type(p.folder_id) == "string" and p.folder_id ~= "" then
        path = "/me/drive/items/" .. M.safe_id(p.folder_id) .. "/children"
    end
    local data, _, err = http.request("GET", path, token, {
        query = {
            ["$top"] = opt_int(p.top or p.limit, 50, 1, 100),
            ["$select"] = "id,name,size,lastModifiedDateTime,webUrl,folder,file,parentReference",
        },
        deadline = opts and opts.deadline :: string?,
        base_url = opts and opts.base_url :: string?,
        http = opts and opts.http :: any,
    })
    return data, err
end

function M.search_drive(token: string, params: { [string]: unknown }, opts: { [string]: unknown }?): (unknown, error?)
    local q, qerr = req_string(params, "query")
    if not q then return nil, qerr end
    local escaped = M.escape_odata_string(q)
    local path = "/me/drive/root/search(q='" .. http.url_encode(escaped) .. "')"
    local data, _, err = http.request("GET", path, token, {
        query = {
            ["$top"] = opt_int(params.top or params.limit, 25, 1, 100),
            ["$select"] = "id,name,size,lastModifiedDateTime,webUrl,folder,file,parentReference",
        },
        deadline = opts and opts.deadline :: string?,
        base_url = opts and opts.base_url :: string?,
        http = opts and opts.http :: any,
    })
    return data, err
end

function M.get_drive_item(token: string, params: { [string]: unknown }, opts: { [string]: unknown }?): (unknown, error?)
    local id, id_err = req_string(params, "id")
    if not id then return nil, id_err end
    local data, _, err = http.request("GET", "/me/drive/items/" .. M.safe_id(id), token, {
        query = {
            ["$select"] = "id,name,size,lastModifiedDateTime,webUrl,folder,file,parentReference,description",
        },
        deadline = opts and opts.deadline :: string?,
        base_url = opts and opts.base_url :: string?,
        http = opts and opts.http :: any,
    })
    return data, err
end

return M
