-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Microsoft Graph v1.0 implementation of all 7 kickside.mailbox:driver methods:
-- describe, list_folders, search, get_messages, get_thread, get_attachment, changes.
local base64 = require("base64")
local component = require("component")
local ctx = require("ctx")
local graph = require("graph")
local json = require("json")
local service = require("service")

local PAGE_MAX = 100
local IDS_MAX = 50
local MAX_MESSAGE_BYTES = 26214400
local MAX_RECIPIENTS = 500
local UNSUPPORTED_QUERY = { "label" }

local ROLE_MAP: { [string]: string } = {
    inbox = "inbox",
    ["sent items"] = "sent",
    sentitems = "sent",
    sent = "sent",
    drafts = "drafts",
    archive = "archive",
    ["deleted items"] = "trash",
    deleteditems = "trash",
    trash = "trash",
    ["junk email"] = "junk",
    junkemail = "junk",
    spam = "junk",
}

local M = {}

local function mailbox_err(kind: any, code: string, message: string, field: string?): error
    local details: { [string]: unknown } = { code = code }
    if field then details.field = field end
    return errors.new({ kind = kind, message = message, details = details })
end

local function clamp_limit(v: unknown, default: integer): integer
    local n = tonumber(v)
    if not n then return default end
    n = math.floor(n)
    if n < 1 then return 1 end
    if n > PAGE_MAX then return PAGE_MAX end
    return n
end

local function strip_html(html: string): string
    local text = html:gsub("<[sS][cC][rR][iI][pP][tT][^>]*>.-</[sS][cC][rR][iI][pP][tT]>", " ")
    text = text:gsub("<[sS][tT][yY][lL][eE][^>]*>.-</[sS][tT][yY][lL][eE]>", " ")
    text = text:gsub("<[bB][rR]%s*/?>", "\n")
    text = text:gsub("</[pP]>", "\n\n")
    text = text:gsub("<[^>]+>", "")
    text = text:gsub("&nbsp;", " "):gsub("&amp;", "&"):gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"')
    return (text:gsub("%s+$", ""))
end

-- Truncate s strictly on a UTF-8 character boundary so #out <= max_bytes and
-- utf8.len(out) is always valid.
function M.truncate_utf8(s: string, max_bytes: integer): (string, boolean)
    if max_bytes <= 0 then
        return "", #s > 0
    end
    if #s <= max_bytes then
        return s, false
    end
    local cut = max_bytes
    -- Walk back past any UTF-8 continuation bytes (10xxxxxx).
    while cut > 0 do
        local b = string.byte(s, cut + 1)
        if not b or b < 0x80 or b >= 0xC0 then break end
        cut = cut - 1
    end
    -- Guard against malformed sequences by stepping back to the last valid prefix.
    local slice = s:sub(1, cut)
    while #slice > 0 and utf8.len(slice) == nil do
        slice = slice:sub(1, #slice - 1)
    end
    return slice, true
end

local function map_address(raw: unknown): { address: string, name: string? }?
    if type(raw) ~= "table" then return nil end
    local obj = raw :: { emailAddress: { address: string?, name: string? }? }
    local email = obj.emailAddress
    if type(email) ~= "table" or type(email.address) ~= "string" or email.address == "" then
        return nil
    end
    local out: { address: string, name: string? } = { address = email.address }
    if type(email.name) == "string" and email.name ~= "" then out.name = email.name end
    return out
end

local function map_addresses(raw: unknown): { { address: string, name: string? } }
    local out: { { address: string, name: string? } } = {}
    if type(raw) ~= "table" then return out end
    for _, item in ipairs(raw :: { unknown }) do
        local mapped = map_address(item)
        if mapped then out[#out + 1] = mapped end
    end
    return out
end

local function detect_kind(raw: { [string]: unknown }): string
    local subject = tostring(raw.subject or ""):lower()
    if subject:match("^undeliverable:") or subject:match("^delivery status notification") then
        return "bounce"
    end
    if subject:match("^automatic reply:") or subject:match("^auto:") or subject:match("^out of office") then
        return "auto_reply"
    end
    return "message"
end

local function map_summary(raw: { [string]: unknown }): { [string]: unknown }
    local flag_obj = raw.flag
    local flagged = type(flag_obj) == "table" and (flag_obj :: { flagStatus: string? }).flagStatus == "flagged"
    local folder_ids: { string } = {}
    if type(raw.parentFolderId) == "string" and raw.parentFolderId ~= "" then
        folder_ids[1] = raw.parentFolderId
    end
    local summary: { [string]: unknown } = {
        id = tostring(raw.id or ""),
        folder_ids = folder_ids,
        to = map_addresses(raw.toRecipients),
        cc = map_addresses(raw.ccRecipients),
        subject = tostring(raw.subject or ""),
        received_at = tostring(raw.receivedDateTime or ""),
        seen = raw.isRead == true,
        flagged = flagged,
        draft = raw.isDraft == true,
        labels = {},
        has_attachments = raw.hasAttachments == true,
        kind = detect_kind(raw),
        auth = "unknown",
    }
    if type(raw.conversationId) == "string" and raw.conversationId ~= "" then
        summary.thread_id = raw.conversationId
    end
    if type(raw.internetMessageId) == "string" and raw.internetMessageId ~= "" then
        summary.rfc_message_id = raw.internetMessageId
    end
    if type(raw.bodyPreview) == "string" and raw.bodyPreview ~= "" then
        summary.snippet = raw.bodyPreview
    end
    local sender = map_address(raw.from)
    if sender then summary.from = sender end
    return summary
end

local function map_attachment(raw: { [string]: unknown }): { [string]: unknown }
    local odata_type = tostring(raw["@odata.type"] or "")
    local kind = "file"
    if odata_type:find("itemAttachment", 1, true) then
        kind = "item"
    elseif odata_type:find("referenceAttachment", 1, true) then
        kind = "link"
    end
    local att: { [string]: unknown } = {
        id = tostring(raw.id or ""),
        filename = tostring(raw.name or "attachment"),
        content_type = tostring(raw.contentType or "application/octet-stream"),
        inline = raw.isInline == true,
        kind = kind,
    }
    if type(raw.size) == "number" then att.size = math.floor(raw.size) end
    if type(raw.contentId) == "string" and raw.contentId ~= "" then att.content_id = raw.contentId end
    if kind == "link" and type(raw.sourceUrl) == "string" then att.url = raw.sourceUrl end
    return att
end

local function parse_header_refs(headers: unknown): (string?, { string })
    local in_reply_to: string? = nil
    local refs: { string } = {}
    if type(headers) ~= "table" then return in_reply_to, refs end
    for _, h in ipairs(headers :: { { name: string?, value: string? } }) do
        if type(h) == "table" and type(h.name) == "string" and type(h.value) == "string" then
            local lname = h.name:lower()
            if lname == "in-reply-to" then
                in_reply_to = h.value
            elseif lname == "references" then
                for tok in h.value:gmatch("%S+") do refs[#refs + 1] = tok end
            end
        end
    end
    return in_reply_to, refs
end

-- Build a safe Microsoft Graph OData $filter expression joined with AND.
function M.build_filter(query: { [string]: unknown }?): (string?, string?, error?)
    if type(query) ~= "table" then return nil, nil, nil end
    if query.label ~= nil then
        return nil, nil, mailbox_err(errors.INVALID, "unsupported_query", "label filter is not supported by Microsoft Graph", "label")
    end
    local parts: { string } = {}
    local search_terms: { string } = {}
    if type(query.from) == "string" and query.from ~= "" then
        parts[#parts + 1] = "from/emailAddress/address eq '" .. graph.escape_odata_string(query.from) .. "'"
    end
    if type(query.to) == "string" and query.to ~= "" then
        parts[#parts + 1] = "toRecipients/any(r:r/emailAddress/address eq '" .. graph.escape_odata_string(query.to) .. "')"
    end
    if type(query.subject) == "string" and query.subject ~= "" then
        parts[#parts + 1] = "contains(subject,'" .. graph.escape_odata_string(query.subject) .. "')"
    end
    if type(query.since) == "string" and query.since ~= "" then
        parts[#parts + 1] = "receivedDateTime ge " .. query.since
    end
    if type(query.before) == "string" and query.before ~= "" then
        parts[#parts + 1] = "receivedDateTime lt " .. query.before
    end
    if query.unread == true then
        parts[#parts + 1] = "isRead eq false"
    elseif query.unread == false then
        parts[#parts + 1] = "isRead eq true"
    end
    if query.flagged == true then
        parts[#parts + 1] = "flag/flagStatus eq 'flagged'"
    elseif query.flagged == false then
        parts[#parts + 1] = "flag/flagStatus ne 'flagged'"
    end
    if query.has_attachments == true then
        parts[#parts + 1] = "hasAttachments eq true"
    elseif query.has_attachments == false then
        parts[#parts + 1] = "hasAttachments eq false"
    end
    if type(query.rfc_message_id) == "string" and query.rfc_message_id ~= "" then
        parts[#parts + 1] = "internetMessageId eq '" .. graph.escape_odata_string(query.rfc_message_id) .. "'"
    end
    if type(query.body) == "string" and query.body ~= "" then
        search_terms[#search_terms + 1] = "body:" .. query.body
    end
    if type(query.text) == "string" and query.text ~= "" then
        search_terms[#search_terms + 1] = query.text
    end
    local filter = #parts > 0 and table.concat(parts, " and ") or nil
    local search = #search_terms > 0 and table.concat(search_terms, " ") or nil
    return filter, search, nil
end

type Deps = {
    component: any?,
    http: any?,
    base_url: string?,
    component_id: string?,
}

local function encode_cursor(data: { [string]: unknown }): string
    return base64.encode(json.encode(data))
end

local function decode_cursor(cursor: unknown): { [string]: unknown }?
    if type(cursor) ~= "string" or cursor == "" then return nil end
    local raw, derr = base64.decode(cursor)
    if derr or type(raw) ~= "string" then return nil end
    local decoded, jerr = json.decode(raw)
    if jerr or type(decoded) ~= "table" then return nil end
    return decoded :: { [string]: unknown }
end

function M.new(deps: Deps?)
    local comp = (deps and deps.component) or component
    local http_override = deps and deps.http
    local base_url = deps and deps.base_url
    local pinned_id = deps and deps.component_id

    local function auth(req: { deadline: string? }?): (string?, { [string]: unknown }?, error?)
        local cid = pinned_id or ctx.get("component_id") or ctx.get("connection_id")
        if type(cid) ~= "string" or cid == "" then
            return nil, nil, mailbox_err(errors.PERMISSION_DENIED, "denied_by_provider", "mailbox connection id is required")
        end
        local _, token, cerr = service.resolve_connection(comp, cid, false)
        if not token then return nil, nil, cerr end
        local opts: { [string]: unknown } = {
            deadline = req and req.deadline or (type(ctx.get("deadline")) == "string" and ctx.get("deadline") or nil),
            base_url = base_url,
            http = http_override,
        }
        return token, opts, nil
    end

    local driver = {}

    function driver.describe(_self: unknown, req: { deadline: string? }?): ({ [string]: unknown }?, error?)
        local token, opts, aerr = auth(req)
        if not token then return nil, aerr end
        local data, err = graph.get_profile(token, opts)
        if err then return nil, err end
        local profile = (data or {}) :: { mail: string?, userPrincipalName: string?, displayName: string? }
        local address = profile.mail
        if type(address) ~= "string" or address == "" then address = profile.userPrincipalName or "" end
        local account: { [string]: unknown } = { address = address, aliases = {} }
        if type(profile.displayName) == "string" and profile.displayName ~= "" then
            account.name = profile.displayName
        end
        return {
            account = account,
            capabilities = {
                labels = false,
                threads = "native",
                server_search = "limited",
                unsupported_query = UNSUPPORTED_QUERY,
                send = true,
                drafts = true,
                changes = true,
                aliases = false,
            },
            limits = {
                max_message_bytes = MAX_MESSAGE_BYTES,
                max_recipients = MAX_RECIPIENTS,
                page_max = PAGE_MAX,
            },
        }, nil
    end

    function driver.list_folders(_self: unknown, req: { deadline: string? }?): ({ [string]: unknown }?, error?)
        local token, opts, aerr = auth(req)
        if not token then return nil, aerr end
        local folders: { { [string]: unknown } } = {}
        local cursor: string? = nil
        local pages = 0
        repeat
            local data, err = graph.list_mail_folders(token, { limit = PAGE_MAX, cursor = cursor }, opts)
            if err then return nil, err end
            local body = (data or {}) :: { value: { { [string]: unknown } }?, ["@odata.nextLink"]: string? }
            for _, row in ipairs(body.value or {}) do
                local name = tostring(row.displayName or row.id or "Folder")
                local role = ROLE_MAP[name:lower()]
                local folder: { [string]: unknown } = {
                    id = tostring(row.id or ""),
                    name = name,
                    path = name,
                    kind = "folder",
                    selectable = true,
                }
                if role then folder.role = role end
                if type(row.totalItemCount) == "number" then folder.total = math.floor(row.totalItemCount) end
                if type(row.unreadItemCount) == "number" then folder.unread = math.floor(row.unreadItemCount) end
                folders[#folders + 1] = folder
            end
            cursor = type(body["@odata.nextLink"]) == "string" and body["@odata.nextLink"] or nil
            pages = pages + 1
        until not cursor or pages >= 10
        return { folders = folders }, nil
    end

    function driver.search(_self: unknown, req: { [string]: unknown }): ({ [string]: unknown }?, error?)
        local token, opts, aerr = auth(req :: { deadline: string? })
        if not token then return nil, aerr end
        local filter, search, ferr = M.build_filter(req.query :: { [string]: unknown }?)
        if ferr then return nil, ferr end
        local limit = clamp_limit(req.limit, 25)
        local cursor_state = decode_cursor(req.cursor)
        local params: { [string]: unknown } = {
            folder_id = req.folder_id,
            limit = limit,
            orderby = "receivedDateTime desc",
            filter = filter,
            search = search,
        }
        if cursor_state then
            if type(cursor_state.next_link) == "string" and cursor_state.next_link ~= "" then
                params.cursor_url = cursor_state.next_link
            elseif type(cursor_state.skip) == "number" then
                params.skip = cursor_state.skip
            end
        end
        local data, err = graph.list_messages(token, params, opts)
        if err then return nil, err end
        local body = (data or {}) :: { value: { { [string]: unknown } }?, ["@odata.nextLink"]: string? }
        local messages: { { [string]: unknown } } = {}
        for _, row in ipairs(body.value or {}) do
            messages[#messages + 1] = map_summary(row)
        end
        -- Guarantee newest-first order even when Graph returns $search results.
        table.sort(messages, function(a, b)
            return tostring(a.received_at) > tostring(b.received_at)
        end)
        local page: { [string]: unknown } = {
            messages = messages,
            has_more = false,
        }
        if type(body["@odata.nextLink"]) == "string" and body["@odata.nextLink"] ~= "" then
            page.has_more = true
            page.next_cursor = encode_cursor({ next_link = body["@odata.nextLink"] })
        end
        return page, nil
    end

    function driver.get_messages(_self: unknown, req: { [string]: unknown }): ({ [string]: unknown }?, error?)
        local token, opts, aerr = auth(req :: { deadline: string? })
        if not token then return nil, aerr end
        local ids = req.ids
        if type(ids) ~= "table" then
            return nil, mailbox_err(errors.INVALID, "unsupported_query", "ids list is required")
        end
        local max_body_bytes = math.floor(tonumber(req.max_body_bytes) or 65536)
        local messages: { { [string]: unknown } } = {}
        local failures: { { id: string, code: string } } = {}
        local count = math.min(#(ids :: { unknown }), IDS_MAX)
        for i = 1, count do
            local id = tostring((ids :: { unknown })[i])
            local data, err = graph.get_message(token, { id = id }, opts)
            if err then
                local details = err:details()
                local ecode = type(details) == "table" and tostring((details :: { code: unknown? }).code or "unavailable") or "unavailable"
                if ecode == "not_found" then
                    failures[#failures + 1] = { id = id, code = "not_found" }
                else
                    return nil, err
                end
            else
                local raw = (data or {}) :: { [string]: unknown }
                local msg = map_summary(raw)
                local body_obj = type(raw.body) == "table" and (raw.body :: { contentType: string?, content: string? }) or {}
                local raw_content = tostring(body_obj.content or "")
                local is_html = type(body_obj.contentType) == "string" and body_obj.contentType:lower() == "html"
                local text_body = is_html and strip_html(raw_content) or raw_content
                local truncated_text, truncated = M.truncate_utf8(text_body, max_body_bytes)
                msg.text = truncated_text
                if is_html then msg.html = raw_content end
                msg.truncated = truncated
                msg.reply_to = map_addresses(raw.replyTo)
                msg.bcc = map_addresses(raw.bccRecipients)
                local in_reply_to, refs = parse_header_refs(raw.internetMessageHeaders)
                if in_reply_to then msg.in_reply_to = in_reply_to end
                msg.references = refs
                local attachments: { { [string]: unknown } } = {}
                if raw.hasAttachments == true and req.detail ~= "summary" then
                    local att_data, att_err = graph.list_attachments(token, { message_id = id }, opts)
                    if not att_err and type(att_data) == "table" then
                        local abody = att_data :: { value: { { [string]: unknown } }? }
                        for _, arow in ipairs(abody.value or {}) do
                            attachments[#attachments + 1] = map_attachment(arow)
                        end
                    end
                end
                msg.attachments = attachments
                messages[#messages + 1] = msg
            end
        end
        return { messages = messages, failures = failures }, nil
    end

    function driver.get_thread(_self: unknown, req: { [string]: unknown }): ({ [string]: unknown }?, error?)
        local token, opts, aerr = auth(req :: { deadline: string? })
        if not token then return nil, aerr end
        local thread_id = req.thread_id
        if type(thread_id) ~= "string" or thread_id == "" then
            return nil, mailbox_err(errors.INVALID, "unsupported_query", "thread_id is required")
        end
        local limit = clamp_limit(req.limit, 50)
        local cursor_state = decode_cursor(req.cursor)
        local params: { [string]: unknown } = {
            filter = "conversationId eq '" .. graph.escape_odata_string(thread_id) .. "'",
            orderby = "receivedDateTime asc",
            limit = limit,
        }
        if cursor_state and type(cursor_state.next_link) == "string" then
            params.cursor_url = cursor_state.next_link
        end
        local data, err = graph.list_messages(token, params, opts)
        if err then return nil, err end
        local body = (data or {}) :: { value: { { [string]: unknown } }?, ["@odata.nextLink"]: string? }
        local messages: { { [string]: unknown } } = {}
        for _, row in ipairs(body.value or {}) do
            messages[#messages + 1] = map_summary(row)
        end
        table.sort(messages, function(a, b)
            return tostring(a.received_at) < tostring(b.received_at)
        end)
        local page: { [string]: unknown } = { messages = messages, has_more = false }
        if type(body["@odata.nextLink"]) == "string" and body["@odata.nextLink"] ~= "" then
            page.has_more = true
            page.next_cursor = encode_cursor({ next_link = body["@odata.nextLink"] })
        end
        return page, nil
    end

    function driver.get_attachment(_self: unknown, req: { [string]: unknown }): ({ [string]: unknown }?, error?)
        local token, opts, aerr = auth(req :: { deadline: string? })
        if not token then return nil, aerr end
        local mid = req.message_id
        local aid = req.attachment_id
        if type(mid) ~= "string" or mid == "" or type(aid) ~= "string" or aid == "" then
            return nil, mailbox_err(errors.INVALID, "not_found", "message_id and attachment_id are required")
        end
        local max_bytes = math.floor(tonumber(req.max_bytes) or MAX_MESSAGE_BYTES)
        local data, err = graph.get_attachment(token, { message_id = mid, attachment_id = aid }, opts)
        if err then return nil, err end
        local raw = (data or {}) :: { name: string?, contentType: string?, contentBytes: string?, size: number? }
        if type(raw.contentBytes) ~= "string" then
            return nil, mailbox_err(errors.INVALID, "not_downloadable", "attachment does not carry downloadable bytes")
        end
        local content, derr = base64.decode(raw.contentBytes)
        if derr or type(content) ~= "string" then
            return nil, mailbox_err(errors.INTERNAL, "unavailable", "attachment content could not be decoded")
        end
        if #content > max_bytes then
            return nil, mailbox_err(errors.INVALID, "message_too_large", "attachment exceeds max_bytes limit")
        end
        return {
            filename = tostring(raw.name or "attachment"),
            content_type = tostring(raw.contentType or "application/octet-stream"),
            size = #content,
            content = content,
        }, nil
    end

    function driver.changes(_self: unknown, req: { [string]: unknown }): ({ [string]: unknown }?, error?)
        local token, opts, aerr = auth(req :: { deadline: string? })
        if not token then return nil, aerr end
        local folder_id = tostring(req.folder_id or "inbox")
        local limit = clamp_limit(req.limit, 50)
        local cursor_state = decode_cursor(req.cursor)
        local delta_url = cursor_state and type(cursor_state.delta_url) == "string" and cursor_state.delta_url or nil
        local since = type(req.since) == "string" and req.since ~= "" and req.since or nil

        local data, err = graph.delta_messages(token, folder_id, delta_url, limit, opts)
        local gap: { reason: string, since: string? }? = nil
        if err then
            local details = err:details()
            local ecode = type(details) == "table" and tostring((details :: { code: unknown? }).code or "") or ""
            if ecode == "cursor_expired" and delta_url then
                gap = { reason = "cursor_expired", since = since }
                data, err = graph.delta_messages(token, folder_id, nil, limit, opts)
            end
            if err then return nil, err end
        end
        local body = (data or {}) :: {
            value: { { [string]: unknown } }?,
            ["@odata.nextLink"]: string?,
            ["@odata.deltaLink"]: string?,
        }
        local changes: { { [string]: unknown } } = {}
        -- When called with neither cursor nor since, establish a baseline cursor without replaying old mail.
        if delta_url or since or gap then
            for _, row in ipairs(body.value or {}) do
                local id = tostring(row.id or "")
                if row["@removed"] ~= nil then
                    changes[#changes + 1] = { id = id, kind = "removed" }
                else
                    local summary = map_summary(row)
                    local include = true
                    if since and not delta_url and tostring(summary.received_at) < since then
                        include = false
                    end
                    if include then
                        changes[#changes + 1] = { id = id, kind = "added", message = summary }
                    end
                end
            end
        end
        local next_url = body["@odata.nextLink"] or body["@odata.deltaLink"] or delta_url or ""
        local has_more = type(body["@odata.nextLink"]) == "string" and body["@odata.nextLink"] ~= ""
        local next_cursor = encode_cursor({ delta_url = next_url })
        local out: { [string]: unknown } = {
            changes = changes,
            next_cursor = next_cursor,
            has_more = has_more,
        }
        if gap then out.gap = gap end
        return out, nil
    end

    return driver
end

local default_driver = M.new()
function M.describe(req) return default_driver:describe(req) end
function M.list_folders(req) return default_driver:list_folders(req) end
function M.search(req) return default_driver:search(req) end
function M.get_messages(req) return default_driver:get_messages(req) end
function M.get_thread(req) return default_driver:get_thread(req) end
function M.get_attachment(req) return default_driver:get_attachment(req) end
function M.changes(req) return default_driver:changes(req) end

return M
