-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Gmail REST v1 implementation of all 7 kickside.mailbox:driver methods:
-- describe, list_folders, search, get_messages, get_thread, get_attachment, changes.
local base64 = require("base64")
local component = require("component")
local ctx = require("ctx")
local gmail = require("gmail")
local json = require("json")
local time = require("time")
local transport = require("transport")
local google_types = require("types")

local PAGE_MAX = 100
local IDS_MAX = 50
local BODY_MAX = 1048576
local MAX_MESSAGE_BYTES = 26214400
local MAX_RECIPIENTS = 500
local MAX_ATTACHMENT_HTTP_BYTES = 36 * 1024 * 1024

local SCOPE_READONLY = "https://www.googleapis.com/auth/gmail.readonly"
local SCOPE_MODIFY = "https://www.googleapis.com/auth/gmail.modify"
local SCOPE_COMPOSE = "https://www.googleapis.com/auth/gmail.compose"
local SCOPE_SEND = "https://www.googleapis.com/auth/gmail.send"
local SCOPE_MAIL_ALL = "https://mail.google.com/"

local function build_part_fields(depth: integer): string
    local base = "mimeType,filename,headers,body/size,body/attachmentId"
    if depth <= 0 then return base end
    return base .. ",parts(" .. build_part_fields(depth - 1) .. ")"
end

local SUMMARY_DEPTH = 6
-- Covers nested multipart structures up to depth 6 without pulling large body/data blobs.
local SUMMARY_FIELDS = "id,threadId,labelIds,snippet,historyId,internalDate,sizeEstimate,payload(" .. build_part_fields(SUMMARY_DEPTH) .. ")"
local THREAD_SUMMARY_FIELDS = "id,historyId,messages(" .. SUMMARY_FIELDS .. ")"
local LABEL_FIELDS = "id,name,type,messagesTotal,messagesUnread"
local UNSUPPORTED_QUERY = { "body" }

local SYSTEM_FOLDERS: { [string]: { role: string, name: string } } = {
    INBOX = { role = "inbox", name = "Inbox" },
    SENT = { role = "sent", name = "Sent" },
    DRAFT = { role = "drafts", name = "Drafts" },
    TRASH = { role = "trash", name = "Trash" },
    SPAM = { role = "junk", name = "Spam" },
}

local STATE_LABELS: { [string]: boolean } = {
    UNREAD = true,
    STARRED = true,
}

local STRING_QUERY_FIELDS: { [string]: boolean } = {
    text = true,
    from = true,
    to = true,
    subject = true,
    body = true,
    since = true,
    before = true,
    label = true,
    rfc_message_id = true,
}

local BOOLEAN_QUERY_FIELDS: { [string]: boolean } = {
    unread = true,
    flagged = true,
    has_attachments = true,
}

local M = {}

local function trim(v: unknown): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function hid_gt(a: string, b: string): boolean
    local na = a:gsub("^0+", "")
    local nb = b:gsub("^0+", "")
    if #na ~= #nb then return #na > #nb end
    return na > nb
end

local function mailbox_err(kind: any, code: string, message: string, extra: { [string]: unknown }?, retryable: boolean?): error
    local details: { [string]: unknown } = { code = code }
    if type(extra) == "table" then
        for k, v in pairs(extra) do details[k] = v end
    end
    return errors.new({
        kind = kind,
        message = message,
        retryable = retryable == true,
        details = details,
    })
end

local function clamp_int(v: unknown, default: integer, min_v: integer, max_v: integer): integer
    local n = tonumber(v)
    if not n or n ~= n or n == math.huge or n == -math.huge then return default end
    local i = math.floor(n)
    if i < min_v then return min_v end
    if i > max_v then return max_v end
    return i
end

local function strip_angle_brackets(v: string?): string?
    if type(v) ~= "string" then return nil end
    local s = trim(v)
    if s == "" then return nil end
    local inner = s:match("^<(.+)>$")
    if inner and inner ~= "" then return trim(inner) end
    return s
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
    while cut > 0 do
        local b = string.byte(s, cut + 1)
        if not b or b < 0x80 or b >= 0xC0 then break end
        cut = cut - 1
    end
    local slice = s:sub(1, cut)
    while #slice > 0 and utf8.len(slice) == nil do
        slice = slice:sub(1, #slice - 1)
    end
    return slice, true
end

function M.strip_html(html: string): string
    local text = html:gsub("<[sS][cC][rR][iI][pP][tT][^>]*>.-</[sS][cC][rR][iI][pP][tT]>", " ")
    text = text:gsub("<[sS][tT][yY][lL][eE][^>]*>.-</[sS][tT][yY][lL][eE]>", " ")
    text = text:gsub("<[bB][rR]%s*/?>", "\n")
    text = text:gsub("</[pP]>", "\n\n")
    text = text:gsub("</[dD][iI][vV]>", "\n")
    text = text:gsub("</[tT][rR]>", "\n")
    text = text:gsub("<[^>]+>", "")
    text = text
        :gsub("&nbsp;", " ")
        :gsub("&amp;", "&")
        :gsub("&lt;", "<")
        :gsub("&gt;", ">")
        :gsub("&quot;", '"')
        :gsub("&#39;", "'")
        :gsub("&#x27;", "'")
    return (text:gsub("%s+$", ""))
end

-- Quote-aware comma splitter for RFC 5322 address lists ("Doe, Jane" <j@x>).
local function split_address_list(raw: string): { string }
    local parts: { string } = {}
    local cur: { string } = {}
    local in_quote = false
    local escaped = false
    for i = 1, #raw do
        local ch = raw:sub(i, i)
        if escaped then
            cur[#cur + 1] = ch
            escaped = false
        elseif ch == "\\" and in_quote then
            cur[#cur + 1] = ch
            escaped = true
        elseif ch == '"' then
            in_quote = not in_quote
            cur[#cur + 1] = ch
        elseif ch == "," and not in_quote then
            local token = trim(table.concat(cur))
            if token ~= "" then parts[#parts + 1] = token end
            cur = {}
        else
            cur[#cur + 1] = ch
        end
    end
    local tail = trim(table.concat(cur))
    if tail ~= "" then parts[#parts + 1] = tail end
    return parts
end

function M.parse_address(raw: unknown): { address: string, name: string? }?
    local s = trim(raw)
    if s == "" then return nil end
    local name_part, angle_addr = s:match("^(.-)%s*<([^<>]+)>%s*$")
    if angle_addr then
        local addr = trim(angle_addr)
        if addr == "" then return nil end
        local name = trim(name_part)
        if name:sub(1, 1) == '"' and name:sub(-1) == '"' and #name >= 2 then
            name = name:sub(2, -2):gsub('\\"', '"'):gsub("\\\\", "\\")
        end
        local out: { address: string, name: string? } = { address = addr }
        if name ~= "" then out.name = name end
        return out
    end
    local bare = strip_angle_brackets(s)
    if not bare or bare == "" then return nil end
    return { address = bare }
end

function M.parse_addresses(raw: unknown): { { address: string, name: string? } }
    local out: { { address: string, name: string? } } = {}
    if type(raw) ~= "string" or raw == "" then return out end
    for _, part in ipairs(split_address_list(raw)) do
        local parsed = M.parse_address(part)
        if parsed then out[#out + 1] = parsed end
    end
    return out
end

local function is_valid_id_segment(value: unknown): boolean
    local seg = transport.path_segment(value, "id")
    return seg ~= nil
end

local function may_have_unprojected_parts(payload: any, max_depth: integer): boolean
    local function walk(part: any, depth: integer): boolean
        if type(part) ~= "table" then return false end
        if depth >= max_depth then
            local mime = trim(part.mimeType):lower()
            if (mime:sub(1, 10) == "multipart/" or mime:sub(1, 8) == "message/") and part.parts == nil then
                return true
            end
            return false
        end
        if type(part.parts) == "table" then
            for _, child in ipairs(part.parts) do
                if walk(child, depth + 1) then return true end
            end
        end
        return false
    end
    return walk(payload, 0)
end

local function format_utc_millis(utc: any): string
    return utc:format("2006-01-02T15:04:05.000Z")
end

local function parse_moment(value: unknown): (string?, integer?, any?, boolean)
    local s = trim(value)
    if s == "" then return nil, nil, nil, false end
    local candidate = s:match("^%d%d%d%d%-%d%d%-%d%d$") and (s .. "T00:00:00Z") or s
    local parsed, perr = time.parse(time.RFC3339NANO, candidate)
    if perr or not parsed then
        parsed, perr = time.parse(time.RFC3339, candidate)
    end
    if perr or not parsed then return nil, nil, nil, false end
    local utc = parsed:utc()
    local sec = math.floor(utc:unix())
    local has_subsec = utc:after(time.unix(sec, 0):utc())
    return utc:format(time.RFC3339NANO), sec, utc, has_subsec
end

local function is_at_or_after(received_at: unknown, since_time: any?): boolean
    if since_time == nil then return true end
    local _, _, msg_time = parse_moment(received_at)
    if msg_time == nil then return false end
    return not msg_time:before(since_time)
end

local function is_strictly_before(received_at: unknown, before_time: any?): boolean
    if before_time == nil then return true end
    local _, _, msg_time = parse_moment(received_at)
    if msg_time == nil then return false end
    return msg_time:before(before_time)
end

local function format_received_at(raw: { [string]: unknown }, headers: any): string
    local ms = tonumber(raw.internalDate)
    if ms and ms == ms and ms ~= math.huge and ms ~= -math.huge then
        local whole_ms = math.floor(ms)
        local sec = math.floor(whole_ms / 1000)
        local rem_ms = whole_ms - sec * 1000
        local base = time.unix(sec, 0):utc():format("2006-01-02T15:04:05")
        return string.format("%s.%03dZ", base, rem_ms)
    end
    local date_hdr = gmail.get_header(headers, "Date")
    if type(date_hdr) == "string" and date_hdr ~= "" then
        local _, _, utc = parse_moment(date_hdr)
        if utc then return format_utc_millis(utc) end
        for _, layout in ipairs({ time.RFC1123Z, time.RFC1123, time.RFC822Z, time.RFC822 }) do
            local parsed, perr = time.parse(layout, date_hdr)
            if not perr and parsed then
                return format_utc_millis(parsed:utc())
            end
        end
    end
    return ""
end

local function parse_auth_verdict(headers: any): string
    local hdr = gmail.get_header(headers, "Authentication-Results")
    if type(hdr) ~= "string" or hdr == "" then return "unknown" end
    local low = hdr:lower()
    if low:find("dmarc=fail", 1, true) or low:find("dkim=fail", 1, true) or low:find("spf=fail", 1, true) then
        return "fail"
    end
    if low:find("dmarc=pass", 1, true) or low:find("dkim=pass", 1, true) or low:find("spf=pass", 1, true) then
        return "pass"
    end
    if low:find("dkim=none", 1, true) and low:find("spf=none", 1, true) then
        return "none"
    end
    return "unknown"
end

local function detect_kind(headers: any, subject: string): string
    local content_type = tostring(gmail.get_header(headers, "Content-Type") or ""):lower()
    local return_path = trim(gmail.get_header(headers, "Return-Path"))
    local from_hdr = tostring(gmail.get_header(headers, "From") or ""):lower()
    local low_subj = subject:lower()
    if (content_type:find("multipart/report", 1, true) and content_type:find("delivery-status", 1, true))
        or low_subj:match("^undeliverable:")
        or low_subj:match("^delivery status notification")
        or low_subj:match("^returned mail:")
        or (return_path == "<>" and (from_hdr:find("mailer-daemon", 1, true) or from_hdr:find("postmaster", 1, true)))
    then
        return "bounce"
    end
    local auto_submitted = trim(gmail.get_header(headers, "Auto-Submitted")):lower()
    local x_autoreply = trim(gmail.get_header(headers, "X-Autoreply"))
    local x_autorespond = trim(gmail.get_header(headers, "X-Autorespond"))
    if (auto_submitted ~= "" and auto_submitted ~= "no")
        or x_autoreply ~= ""
        or x_autorespond ~= ""
        or low_subj:match("^automatic reply:")
        or low_subj:match("^auto:")
        or low_subj:match("^out of office")
    then
        return "auto_reply"
    end
    if trim(gmail.get_header(headers, "List-Id")) ~= "" or trim(gmail.get_header(headers, "List-Unsubscribe")) ~= "" then
        return "list"
    end
    return "message"
end

local function parse_references(headers: any): { string }
    local refs: { string } = {}
    local raw = gmail.get_header(headers, "References")
    if type(raw) ~= "string" or raw == "" then return refs end
    for tok in raw:gmatch("%S+") do
        local cleaned = strip_angle_brackets(tok)
        if cleaned and cleaned ~= "" then refs[#refs + 1] = cleaned end
    end
    return refs
end

local function extract_part_attachments(payload: any): { { [string]: unknown } }
    local out: { { [string]: unknown } } = {}
    local inline_seq = 0
    local function scan(part: any)
        if type(part) ~= "table" then return end
        local body = type(part.body) == "table" and part.body or nil
        local filename = trim(part.filename)
        local att_id = body and type(body.attachmentId) == "string" and body.attachmentId ~= "" and body.attachmentId or nil
        local has_inline_bytes = filename ~= "" and body ~= nil
            and ((type(body.data) == "string" and body.data ~= "") or (type(body.size) == "number" and body.size > 0))
        if att_id or has_inline_bytes then
            local pheaders = type(part.headers) == "table" and part.headers or {}
            local disp = tostring(gmail.get_header(pheaders, "Content-Disposition") or ""):lower()
            local cid = strip_angle_brackets(gmail.get_header(pheaders, "Content-ID"))
            local is_inline = disp:match("^inline") ~= nil or (cid ~= nil and disp:match("^attachment") == nil)
            local id = att_id
            if not id then
                inline_seq = inline_seq + 1
                id = "inline:" .. tostring(inline_seq)
            end
            local item: { [string]: unknown } = {
                id = id,
                filename = filename ~= "" and filename or "attachment",
                content_type = trim(part.mimeType) ~= "" and trim(part.mimeType) or "application/octet-stream",
                inline = is_inline,
                kind = "file",
            }
            if body and type(body.size) == "number" and body.size >= 0 then
                item.size = math.floor(body.size)
            end
            if cid and cid ~= "" then
                item.content_id = cid
            end
            if not att_id and body and type(body.data) == "string" then
                item._inline_data = body.data
            end
            out[#out + 1] = item
        end
        if type(part.parts) == "table" then
            for _, child in ipairs(part.parts) do scan(child) end
        end
    end
    scan(payload)
    return out
end

local function public_attachments(items: { { [string]: unknown } }): { { [string]: unknown } }
    local out: { { [string]: unknown } } = {}
    for _, item in ipairs(items) do
        local copy: { [string]: unknown } = {}
        for k, v in pairs(item) do
            if k ~= "_inline_data" then copy[k] = v end
        end
        out[#out + 1] = copy
    end
    return out
end

local function extract_bodies(payload: any): (string?, string?)
    local plain: string? = nil
    local html: string? = nil
    local function walk(part: any)
        if type(part) ~= "table" then return end
        local mime = trim(part.mimeType):lower()
        local filename = trim(part.filename)
        local pheaders = type(part.headers) == "table" and part.headers or {}
        local disp = tostring(gmail.get_header(pheaders, "Content-Disposition") or ""):lower()
        local is_attachment = disp:match("^attachment") ~= nil or filename ~= ""
        local body = type(part.body) == "table" and part.body or nil
        if not is_attachment and body and type(body.data) == "string" and body.data ~= "" then
            if (mime == "text/plain" or mime == "") and plain == nil then
                plain = gmail.decode_base64url(body.data)
            elseif mime == "text/html" and html == nil then
                html = gmail.decode_base64url(body.data)
            end
        end
        if type(part.parts) == "table" then
            for _, child in ipairs(part.parts) do
                if plain ~= nil and html ~= nil then break end
                walk(child)
            end
        end
    end
    walk(payload)
    return plain, html
end

local function map_summary(raw: { [string]: unknown }): { [string]: unknown }
    local payload: any = type(raw.payload) == "table" and raw.payload or {}
    local headers: any = type(payload.headers) == "table" and payload.headers or {}
    local label_ids = type(raw.labelIds) == "table" and (raw.labelIds :: { unknown }) or {}
    local folder_ids: { string } = {}
    local labels: { string } = {}
    local unread = false
    local flagged = false
    local draft = false
    for _, raw_lid in ipairs(label_ids) do
        local lid = tostring(raw_lid)
        if lid == "UNREAD" then
            unread = true
        elseif lid == "STARRED" then
            flagged = true
        elseif lid == "DRAFT" then
            draft = true
            folder_ids[#folder_ids + 1] = lid
        elseif SYSTEM_FOLDERS[lid] then
            folder_ids[#folder_ids + 1] = lid
        elseif not STATE_LABELS[lid] then
            labels[#labels + 1] = lid
        end
    end
    local subject = tostring(gmail.get_header(headers, "Subject") or "")
    local atts = extract_part_attachments(payload)
    local summary: { [string]: unknown } = {
        id = tostring(raw.id or ""),
        folder_ids = folder_ids,
        to = M.parse_addresses(gmail.get_header(headers, "To")),
        cc = M.parse_addresses(gmail.get_header(headers, "Cc")),
        subject = subject,
        received_at = format_received_at(raw, headers),
        seen = not unread,
        flagged = flagged,
        draft = draft,
        labels = labels,
        has_attachments = #atts > 0,
        kind = detect_kind(headers, subject),
        auth = parse_auth_verdict(headers),
    }
    if type(raw.threadId) == "string" and raw.threadId ~= "" then
        summary.thread_id = raw.threadId
    end
    local msg_id = strip_angle_brackets(gmail.get_header(headers, "Message-ID"))
    if msg_id then summary.rfc_message_id = msg_id end
    local sender = M.parse_address(gmail.get_header(headers, "From"))
    if sender then summary.from = sender end
    if type(raw.sizeEstimate) == "number" and raw.sizeEstimate >= 0 then
        summary.size = math.floor(raw.sizeEstimate)
    end
    if type(raw.snippet) == "string" and raw.snippet ~= "" then
        summary.snippet = raw.snippet
    end
    return summary
end

local function quote_gmail_term(value: string): string
    local escaped = value:gsub("\\", "\\\\"):gsub('"', '\\"')
    return '"' .. escaped .. '"'
end

function M.build_query(query: unknown, opts: { omit_label: boolean? }?): (string?, error?)
    if query == nil then return nil, nil end
    if type(query) ~= "table" then
        return nil, mailbox_err(errors.INVALID, "unsupported_query", "query must be an object")
    end
    local q = query :: { [string]: unknown }
    for key, val in pairs(q) do
        if STRING_QUERY_FIELDS[key] then
            if type(val) ~= "string" then
                return nil, mailbox_err(errors.INVALID, "unsupported_query", "query field " .. tostring(key) .. " must be a string", { field = tostring(key) })
            end
            if (val :: string):find("[%c]") then
                return nil, mailbox_err(errors.INVALID, "unsupported_query", "query field " .. tostring(key) .. " must not contain control characters", { field = tostring(key) })
            end
        elseif BOOLEAN_QUERY_FIELDS[key] then
            if type(val) ~= "boolean" then
                return nil, mailbox_err(errors.INVALID, "unsupported_query", "query field " .. tostring(key) .. " must be a boolean", { field = tostring(key) })
            end
        else
            return nil, mailbox_err(errors.INVALID, "unsupported_query", "unsupported query field: " .. tostring(key), { field = tostring(key) })
        end
    end
    local parts: { string } = {}
    if type(q.from) == "string" and q.from ~= "" then
        parts[#parts + 1] = "from:" .. quote_gmail_term(q.from)
    end
    if type(q.to) == "string" and q.to ~= "" then
        parts[#parts + 1] = "to:" .. quote_gmail_term(q.to)
    end
    if type(q.subject) == "string" and q.subject ~= "" then
        parts[#parts + 1] = "subject:" .. quote_gmail_term(q.subject)
    end
    local omit_label = type(opts) == "table" and opts.omit_label == true
    if not omit_label and type(q.label) == "string" and q.label ~= "" then
        parts[#parts + 1] = "label:" .. quote_gmail_term(q.label)
    end
    if type(q.rfc_message_id) == "string" and q.rfc_message_id ~= "" then
        local cleaned = strip_angle_brackets(q.rfc_message_id) or q.rfc_message_id
        parts[#parts + 1] = "rfc822msgid:" .. quote_gmail_term(cleaned)
    end
    if type(q.since) == "string" and q.since ~= "" then
        local _, epoch = parse_moment(q.since)
        if not epoch then
            return nil, mailbox_err(errors.INVALID, "unsupported_query", "since must be a valid RFC3339 time or YYYY-MM-DD date", { field = "since" })
        end
        parts[#parts + 1] = "after:" .. tostring(epoch)
    end
    if type(q.before) == "string" and q.before ~= "" then
        local _, epoch, _, has_subsec = parse_moment(q.before)
        if not epoch then
            return nil, mailbox_err(errors.INVALID, "unsupported_query", "before must be a valid RFC3339 time or YYYY-MM-DD date", { field = "before" })
        end
        -- Gmail before:<epoch> is strictly < whole second; advance by 1s when sub-second
        -- precision is present and apply exact sub-second post-filtering in search().
        parts[#parts + 1] = "before:" .. tostring(has_subsec and (epoch + 1) or epoch)
    end
    if q.unread == true then
        parts[#parts + 1] = "is:unread"
    elseif q.unread == false then
        parts[#parts + 1] = "-is:unread"
    end
    if q.flagged == true then
        parts[#parts + 1] = "is:starred"
    elseif q.flagged == false then
        parts[#parts + 1] = "-is:starred"
    end
    if q.has_attachments == true then
        parts[#parts + 1] = "has:attachment"
    elseif q.has_attachments == false then
        parts[#parts + 1] = "-has:attachment"
    end
    if q.body ~= nil then
        return nil, mailbox_err(errors.INVALID, "unsupported_query", "body-only search is not supported by Gmail; use text instead", { field = "body" })
    end
    if type(q.text) == "string" and q.text ~= "" then
        parts[#parts + 1] = quote_gmail_term(q.text)
    end
    if #parts == 0 then return nil, nil end
    return table.concat(parts, " "), nil
end

local function encode_cursor(data: { [string]: unknown }): string
    return (base64.encode(json.encode(data)) :: string)
end

local function decode_cursor(cursor: unknown): ({ [string]: unknown }?, error?)
    if cursor == nil or cursor == "" then return nil, nil end
    if type(cursor) ~= "string" then
        return nil, mailbox_err(errors.INVALID, "unsupported_query", "cursor must be a string")
    end
    local raw, derr = base64.decode(cursor)
    if derr or type(raw) ~= "string" then
        return nil, mailbox_err(errors.INVALID, "unsupported_query", "invalid mailbox cursor")
    end
    local decoded, jerr = json.decode(raw)
    if jerr or type(decoded) ~= "table" then
        return nil, mailbox_err(errors.INVALID, "unsupported_query", "invalid mailbox cursor")
    end
    return decoded :: { [string]: unknown }, nil
end

local function parse_scopes(scopes_granted: unknown): { [string]: boolean }
    local out: { [string]: boolean } = {}
    if type(scopes_granted) ~= "string" then return out end
    local s = trim(scopes_granted)
    if s == "" then return out end
    for tok in s:gmatch("%S+") do
        out[tok] = true
    end
    return out
end

local function has_read_scope(scopes: { [string]: boolean }): boolean
    return scopes[SCOPE_READONLY] == true
        or scopes[SCOPE_MODIFY] == true
        or scopes[SCOPE_MAIL_ALL] == true
end

local function has_draft_scope(scopes: { [string]: boolean }): boolean
    return scopes[SCOPE_COMPOSE] == true
        or scopes[SCOPE_MODIFY] == true
        or scopes[SCOPE_MAIL_ALL] == true
end

local function has_send_scope(scopes: { [string]: boolean }): boolean
    return scopes[SCOPE_SEND] == true
        or scopes[SCOPE_COMPOSE] == true
        or scopes[SCOPE_MODIFY] == true
        or scopes[SCOPE_MAIL_ALL] == true
end

local function is_scope_error_body(data: any, message: string): boolean
    local low = message:lower()
    if low:find("insufficient authentication scopes", 1, true)
        or low:find("insufficient permission", 1, true)
        or low:find("insufficient_scope", 1, true)
    then
        return true
    end
    if type(data) == "table" and type(data.error) == "table" then
        local eobj = data.error
        if eobj.status == "PERMISSION_DENIED" and type(eobj.details) == "table" then
            for _, d in ipairs(eobj.details) do
                if type(d) == "table" and d.reason == "ACCESS_TOKEN_SCOPE_INSUFFICIENT" then
                    return true
                end
            end
        end
        if type(eobj.errors) == "table" then
            for _, item in ipairs(eobj.errors) do
                if type(item) == "table" and (item.reason == "insufficientPermissions" or item.reason == "ACCESS_TOKEN_SCOPE_INSUFFICIENT") then
                    return true
                end
            end
        end
    end
    return false
end

local function is_response_too_large_error(err: error): boolean
    local details = err:details()
    if type(details) == "table" then
        local c = tostring((details :: { code: unknown? }).code or "")
        if c == "message_too_large" or c == "response_too_large" or c == "body_too_large" then
            return true
        end
    end
    local msg = err:message():lower()
    return msg:find("max_response_body", 1, true) ~= nil
        or msg:find("response body", 1, true) ~= nil and (msg:find("exceed", 1, true) ~= nil or msg:find("limit", 1, true) ~= nil or msg:find("too large", 1, true) ~= nil)
        or msg:find("body too large", 1, true) ~= nil
        or msg:find("exceeds maximum", 1, true) ~= nil
        or msg:find("size limit", 1, true) ~= nil
end

local function map_transport_error(err: error): error
    local existing_details = err:details()
    if type(existing_details) == "table" and type((existing_details :: { code: unknown? }).code) == "string" then
        local c = tostring((existing_details :: { code: unknown? }).code)
        if c == "not_found" or c == "needs_reauth" or c == "scope_missing" or c == "rate_limited"
            or c == "denied_by_provider" or c == "message_too_large" or c == "unsupported_query"
            or c == "cursor_expired" or c == "not_downloadable" or c == "unavailable"
        then
            return err
        end
    end
    if errors.is(err, errors.RATE_LIMITED) then
        local extra: { [string]: unknown } = {}
        if type(existing_details) == "table" and tonumber((existing_details :: { retry_after_ms: unknown? }).retry_after_ms) then
            extra.retry_after_ms = math.floor(tonumber((existing_details :: { retry_after_ms: unknown? }).retry_after_ms) :: number)
        end
        return mailbox_err(errors.RATE_LIMITED, "rate_limited", err:message(), extra, true)
    end
    if errors.is(err, errors.PERMISSION_DENIED) then
        return mailbox_err(errors.PERMISSION_DENIED, "needs_reauth", err:message(), nil, false)
    end
    if errors.is(err, errors.NOT_FOUND) then
        return mailbox_err(errors.NOT_FOUND, "not_found", err:message(), nil, false)
    end
    if errors.is(err, errors.INVALID) then
        return mailbox_err(errors.INVALID, "unsupported_query", err:message(), nil, false)
    end
    if errors.is(err, errors.TIMEOUT) then
        return mailbox_err(errors.TIMEOUT, "unavailable", err:message(), nil, true)
    end
    return mailbox_err(errors.UNAVAILABLE, "unavailable", err:message(), nil, true)
end

local function map_result_error(res: any, fallback: string): error
    if type(res) ~= "table" then
        return mailbox_err(errors.UNAVAILABLE, "unavailable", fallback, nil, true)
    end
    local status = math.floor(tonumber(res.status_code) or 0)
    local raw_msg = type(res.error) == "string" and res.error ~= "" and res.error or fallback
    local msg = status >= 500
        and ("Gmail service temporarily unavailable (HTTP " .. tostring(status) .. ")")
        or raw_msg
    if res.error_kind == "rate_limited" or status == 429 then
        local extra: { [string]: unknown } = { status_code = status }
        local retry_ms = tonumber(res.retry_after_ms)
        if retry_ms and retry_ms >= 0 then extra.retry_after_ms = math.floor(retry_ms) end
        return mailbox_err(errors.RATE_LIMITED, "rate_limited", msg, extra, true)
    elseif status == 401 then
        return mailbox_err(errors.PERMISSION_DENIED, "needs_reauth", msg, { status_code = status }, false)
    elseif status == 403 then
        if is_scope_error_body(res.data, raw_msg) then
            return mailbox_err(errors.PERMISSION_DENIED, "scope_missing", msg, {
                status_code = status,
                missing_scopes = { SCOPE_READONLY },
            }, false)
        end
        return mailbox_err(errors.PERMISSION_DENIED, "denied_by_provider", msg, { status_code = status }, false)
    elseif status == 404 then
        return mailbox_err(errors.NOT_FOUND, "not_found", msg, { status_code = status }, false)
    elseif status == 413 then
        return mailbox_err(errors.INVALID, "message_too_large", msg, { status_code = status }, false)
    elseif status == 400 then
        return mailbox_err(errors.INVALID, "unsupported_query", msg, { status_code = status }, false)
    elseif status >= 500 then
        return mailbox_err(errors.UNAVAILABLE, "unavailable", msg, { status_code = status }, true)
    end
    return mailbox_err(errors.UNAVAILABLE, "unavailable", msg, status > 0 and { status_code = status } or nil, true)
end

local function req_options(req: { deadline: string? }?, max_response_body: number?): google_types.RequestOptions?
    local dl = (req and type(req.deadline) == "string" and req.deadline ~= "" and req.deadline)
        or (type(ctx.get("deadline")) == "string" and (ctx.get("deadline") :: string) ~= "" and (ctx.get("deadline") :: string))
        or nil
    if dl == nil and max_response_body == nil then return nil end
    return { deadline = dl, max_response_body = max_response_body }
end

type AuthContext = {
    conn: google_types.Connection,
    scopes: { [string]: boolean }?,
    account_name: string?,
}

type Deps = {
    component: any?,
    gmail: any?,
    transport: any?,
    component_id: string?,
}

function M.new(deps: Deps?)
    local comp = (deps and deps.component) or component
    local gm = (deps and deps.gmail) or gmail
    local tp = (deps and deps.transport) or transport
    local pinned_id = deps and deps.component_id

    local function not_found_connection(): error
        return mailbox_err(errors.NOT_FOUND, "not_found", "mailbox connection not found")
    end

    local function resolve_auth(): (AuthContext?, error?)
        local cid = pinned_id or ctx.get("component_id")
        if type(cid) ~= "string" or cid == "" then
            return nil, not_found_connection()
        end
        if type(comp.validate_access) == "function" then
            local _, acc_err = comp.validate_access(cid, comp.ACCESS.READ)
            if acc_err then
                if errors.is(acc_err, errors.NOT_FOUND) or errors.is(acc_err, errors.PERMISSION_DENIED) then
                    return nil, not_found_connection()
                end
                return nil, map_transport_error(acc_err)
            end
        end
        if type(comp.query) == "function" then
            local rows, qerr = comp.query({
                component_ids = { cid },
                access_mask = comp.ACCESS.READ,
                include = { meta = true },
                limit = 1,
            })
            if qerr then
                if errors.is(qerr, errors.NOT_FOUND) or errors.is(qerr, errors.PERMISSION_DENIED) then
                    return nil, not_found_connection()
                end
                return nil, map_transport_error(qerr)
            end
            if type(rows) ~= "table" or type(rows[1]) ~= "table" then
                return nil, not_found_connection()
            end
            local meta = type(rows[1].meta) == "table" and rows[1].meta or {}
            if meta.provider ~= google_types.PROVIDER then
                return nil, not_found_connection()
            end
        end
        local conn: google_types.Connection? = nil
        local open_err: error? = nil
        if type(comp.open) == "function" then
            local opened, oerr = comp.open(cid, comp.ACCESS.READ, google_types.OAUTH_CONTRACT)
            conn, open_err = opened :: google_types.Connection?, oerr
        else
            conn, open_err = tp.connect(cid, false)
        end
        if open_err or not conn then
            if open_err and (errors.is(open_err, errors.NOT_FOUND) or errors.is(open_err, errors.PERMISSION_DENIED)) then
                return nil, not_found_connection()
            end
            return nil, open_err and map_transport_error(open_err) or not_found_connection()
        end
        local scopes: { [string]: boolean }? = nil
        local account_name: string? = nil
        if type(conn.get_info) == "function" then
            local info, ierr = (conn :: google_types.ConnectionWithInfo):get_info({})
            if ierr then
                if errors.is(ierr, errors.NOT_FOUND) or errors.is(ierr, errors.PERMISSION_DENIED) then
                    return nil, not_found_connection()
                end
                return nil, map_transport_error(ierr)
            end
            if type(info) == "table" then
                if type(info.provider) == "string" and info.provider ~= "" and info.provider ~= google_types.PROVIDER then
                    return nil, not_found_connection()
                end
                if info.connection_state == google_types.NEEDS_REAUTH_STATE then
                    return nil, mailbox_err(errors.PERMISSION_DENIED, "needs_reauth", "Google connection requires reauthorization")
                end
                scopes = parse_scopes(info.scopes_granted)
                if not has_read_scope(scopes) then
                    return nil, mailbox_err(errors.PERMISSION_DENIED, "scope_missing", "Google connection is missing required Gmail read scope", {
                        missing_scopes = { SCOPE_READONLY },
                    })
                end
                local raw_info = info :: { [string]: unknown }
                if type(raw_info.account_name) == "string" and raw_info.account_name ~= "" then
                    account_name = raw_info.account_name :: string
                elseif type(raw_info.display_name) == "string" and raw_info.display_name ~= "" then
                    account_name = raw_info.display_name :: string
                end
            end
        end
        return { conn = conn, scopes = scopes, account_name = account_name }, nil
    end

    local function hydrate_summaries(conn: google_types.Connection, ids: { string }, ropts: google_types.RequestOptions?): ({ { [string]: unknown } }?, error?)
        local out: { { [string]: unknown } } = {}
        for _, id in ipairs(ids) do
            local r, err = gm.get_message(conn, id, "full", SUMMARY_FIELDS, ropts)
            if err then return nil, map_transport_error(err) end
            if type(r) ~= "table" or r.success ~= true then
                local status = type(r) == "table" and math.floor(tonumber(r.status_code) or 0) or 0
                if status ~= 404 then
                    return nil, map_result_error(r, "failed to read Gmail message metadata")
                end
            elseif type(r.data) == "table" then
                out[#out + 1] = map_summary(r.data :: { [string]: unknown })
            end
        end
        return out, nil
    end

    local function list_folder_since(
        conn: google_types.Connection,
        folder_id: string,
        since_time: any?,
        since_epoch: integer?,
        limit: integer,
        page_token: string?,
        ropts: google_types.RequestOptions?
    ): ({ { [string]: unknown } }?, string?, error?)
        local q: string? = since_epoch and ("after:" .. tostring(since_epoch)) or nil
        local listed, lerr = gm.list_messages(conn, q, limit, page_token, { folder_id }, ropts)
        if lerr then return nil, nil, map_transport_error(lerr) end
        if type(listed) ~= "table" or listed.success ~= true then
            return nil, nil, map_result_error(listed, "failed to list Gmail messages")
        end
        local data = type(listed.data) == "table" and (listed.data :: { [string]: unknown }) or {}
        local ids: { string } = {}
        for _, row in ipairs((data.messages or {}) :: { { id: unknown? } }) do
            if type(row) == "table" and type(row.id) == "string" and row.id ~= "" then
                ids[#ids + 1] = row.id
            end
        end
        local summaries, herr = hydrate_summaries(conn, ids, ropts)
        if not summaries then return nil, nil, herr end
        local filtered: { { [string]: unknown } } = {}
        for _, s in ipairs(summaries) do
            if is_at_or_after(s.received_at, since_time) then
                filtered[#filtered + 1] = s
            end
        end
        local next_token = type(data.nextPageToken) == "string" and (data.nextPageToken :: string) ~= "" and (data.nextPageToken :: string) or nil
        return filtered, next_token, nil
    end

    local function resolve_label_id(conn: google_types.Connection, wanted: string, ropts: google_types.RequestOptions?): (string?, error?)
        if type(gm.list_labels) ~= "function" then return nil, nil end
        local r, err = gm.list_labels(conn, "id,name", ropts)
        if err then return nil, map_transport_error(err) end
        if type(r) ~= "table" or r.success ~= true then
            return nil, map_result_error(r, "failed to resolve Gmail label")
        end
        local data = type(r.data) == "table" and (r.data :: { labels: { { [string]: unknown } }? }) or {}
        local wanted_low = wanted:lower()
        local name_match: string? = nil
        for _, row in ipairs(data.labels or {}) do
            if type(row) == "table" then
                local lid = trim(row.id)
                local lname = trim(row.name)
                if lid ~= "" then
                    if lid == wanted then return lid, nil end
                    if lname ~= "" and lname:lower() == wanted_low and name_match == nil then
                        name_match = lid
                    end
                end
            end
        end
        return name_match, nil
    end

    local driver = {}

    function driver:describe(req: { deadline: string? }?): ({ [string]: unknown }?, error?)
        local auth, aerr = resolve_auth()
        if not auth then return nil, aerr end
        local ropts = req_options(req)
        local r, err = gm.get_profile(auth.conn, ropts)
        if err then return nil, map_transport_error(err) end
        if type(r) ~= "table" or r.success ~= true then
            return nil, map_result_error(r, "failed to fetch Gmail profile")
        end
        local profile = type(r.data) == "table" and (r.data :: { emailAddress: unknown? }) or {}
        local address = trim(profile.emailAddress)
        if address == "" then
            return nil, mailbox_err(errors.INTERNAL, "unavailable", "Gmail profile did not include an email address")
        end
        local account: { [string]: unknown } = { address = address, aliases = {} }
        if auth.account_name then account.name = auth.account_name end
        local can_draft = auth.scopes ~= nil and has_draft_scope(auth.scopes)
        local can_send = auth.scopes ~= nil and has_send_scope(auth.scopes)
        local missing: { string } = {}
        if not can_draft and not can_send then
            missing[#missing + 1] = SCOPE_MODIFY
        elseif not can_draft then
            missing[#missing + 1] = SCOPE_COMPOSE
        elseif not can_send then
            missing[#missing + 1] = SCOPE_SEND
        end
        local out: { [string]: unknown } = {
            account = account,
            capabilities = {
                labels = true,
                threads = "native",
                server_search = "limited",
                unsupported_query = UNSUPPORTED_QUERY,
                send = can_send,
                drafts = can_draft,
                changes = true,
                aliases = false,
            },
            limits = {
                max_message_bytes = MAX_MESSAGE_BYTES,
                max_recipients = MAX_RECIPIENTS,
                page_max = PAGE_MAX,
            },
        }
        if #missing > 0 then out.missing_scopes = missing end
        return out, nil
    end

    function driver:list_folders(req: { deadline: string? }?): ({ [string]: unknown }?, error?)
        local auth, aerr = resolve_auth()
        if not auth then return nil, aerr end
        local ropts = req_options(req)
        local r, err = gm.list_labels(auth.conn, LABEL_FIELDS, ropts)
        if err then return nil, map_transport_error(err) end
        if type(r) ~= "table" or r.success ~= true then
            return nil, map_result_error(r, "failed to list Gmail labels")
        end
        local data = type(r.data) == "table" and (r.data :: { labels: { { [string]: unknown } }? }) or {}
        local folders: { { [string]: unknown } } = {}
        local seen_ids: { [string]: boolean } = {}
        for _, row in ipairs(data.labels or {}) do
            if type(row) == "table" then
                local id = trim(row.id)
                if id ~= "" and not seen_ids[id] then
                    seen_ids[id] = true
                    local sys = SYSTEM_FOLDERS[id]
                    local raw_name = trim(row.name)
                    if raw_name == "" then raw_name = id end
                    local folder: { [string]: unknown } = {
                        id = id,
                        name = sys and sys.name or raw_name,
                        path = raw_name,
                        kind = sys and "folder" or "label",
                        selectable = true,
                    }
                    if sys then folder.role = sys.role end
                    if type(row.messagesTotal) == "number" and row.messagesTotal >= 0 then
                        folder.total = math.floor(row.messagesTotal)
                    end
                    if type(row.messagesUnread) == "number" and row.messagesUnread >= 0 then
                        folder.unread = math.floor(row.messagesUnread)
                    end
                    folders[#folders + 1] = folder
                end
            end
        end
        return { folders = folders }, nil
    end

    function driver:search(req: { [string]: unknown }): ({ [string]: unknown }?, error?)
        local auth, aerr = resolve_auth()
        if not auth then return nil, aerr end
        local input = type(req) == "table" and req or {}
        local _, pre_qerr = M.build_query(input.query)
        if pre_qerr then return nil, pre_qerr end
        local folder_id: string? = nil
        if input.folder_id ~= nil then
            if type(input.folder_id) ~= "string" or input.folder_id == "" or input.folder_id:find("[%c]") then
                return nil, mailbox_err(errors.INVALID, "unsupported_query", "folder_id must be a valid non-empty string")
            end
            folder_id = input.folder_id
        end
        local cursor_state, cerr = decode_cursor(input.cursor)
        if cerr then return nil, cerr end
        local limit = clamp_int(input.limit, 25, 1, PAGE_MAX)
        local page_token = cursor_state and type(cursor_state.page_token) == "string" and (cursor_state.page_token :: string) or nil
        local ropts = req_options(input :: { deadline: string? })

        -- Resolve query.label against Gmail labels so opaque label IDs (e.g. Label_finance)
        -- and display names both filter accurately via Gmail's labelIds parameter.
        local label_ids: { string } = {}
        if folder_id then label_ids[#label_ids + 1] = folder_id end
        local label_resolved = false
        local q_table = type(input.query) == "table" and (input.query :: { [string]: unknown }) or nil
        if q_table and type(q_table.label) == "string" and (q_table.label :: string) ~= "" then
            local resolved_id, rerr = resolve_label_id(auth.conn, q_table.label :: string, ropts)
            if rerr then return nil, rerr end
            if resolved_id then
                label_resolved = true
                if resolved_id ~= folder_id then
                    label_ids[#label_ids + 1] = resolved_id
                end
            end
        end
        local q_str, qerr = M.build_query(input.query, { omit_label = label_resolved })
        if qerr then return nil, qerr end

        local listed, lerr = gm.list_messages(auth.conn, q_str, limit, page_token, #label_ids > 0 and label_ids or nil, ropts)
        if lerr then return nil, map_transport_error(lerr) end
        if type(listed) ~= "table" or listed.success ~= true then
            return nil, map_result_error(listed, "failed to search Gmail messages")
        end
        local data = type(listed.data) == "table" and (listed.data :: { [string]: unknown }) or {}
        local ids: { string } = {}
        for _, row in ipairs((data.messages or {}) :: { { id: unknown? } }) do
            if type(row) == "table" and type(row.id) == "string" and row.id ~= "" then
                ids[#ids + 1] = row.id
            end
        end
        local messages, herr = hydrate_summaries(auth.conn, ids, ropts)
        if not messages then return nil, herr end
        -- Apply exact sub-second since/before post-filtering (Gmail after:/before: only have whole-second granularity).
        local since_time: any? = nil
        local before_time: any? = nil
        if q_table then
            if type(q_table.since) == "string" and (q_table.since :: string) ~= "" then
                local _, _, st = parse_moment(q_table.since)
                since_time = st
            end
            if type(q_table.before) == "string" and (q_table.before :: string) ~= "" then
                local _, _, bt = parse_moment(q_table.before)
                before_time = bt
            end
        end
        if since_time ~= nil or before_time ~= nil then
            local filtered: { { [string]: unknown } } = {}
            for _, m in ipairs(messages) do
                if is_at_or_after(m.received_at, since_time) and is_strictly_before(m.received_at, before_time) then
                    filtered[#filtered + 1] = m
                end
            end
            messages = filtered
        end
        -- Guarantee newest-first order deterministically (fixed-width 3-digit ms RFC3339).
        table.sort(messages, function(a, b)
            local ra, rb = tostring(a.received_at), tostring(b.received_at)
            if ra ~= rb then return ra > rb end
            return tostring(a.id) > tostring(b.id)
        end)
        local page: { [string]: unknown } = {
            messages = messages,
            has_more = false,
        }
        if type(data.nextPageToken) == "string" and (data.nextPageToken :: string) ~= "" then
            page.has_more = true
            page.next_cursor = encode_cursor({ page_token = data.nextPageToken })
        end
        return page, nil
    end

    function driver:get_messages(req: { [string]: unknown }): ({ [string]: unknown }?, error?)
        local auth, aerr = resolve_auth()
        if not auth then return nil, aerr end
        local input = type(req) == "table" and req or {}
        local ids = input.ids
        if type(ids) ~= "table" then
            return nil, mailbox_err(errors.INVALID, "unsupported_query", "ids list is required")
        end
        if #(ids :: { unknown }) == 0 then
            return { messages = {}, failures = {} }, nil
        end
        local detail = input.detail == "summary" and "summary" or "body"
        local max_body_bytes = clamp_int(input.max_body_bytes, 65536, 0, BODY_MAX)
        local ropts = req_options(input :: { deadline: string? }, detail == "body" and MAX_ATTACHMENT_HTTP_BYTES or nil)
        local messages: { { [string]: unknown } } = {}
        local failures: { { id: string, code: string } } = {}
        local count = math.min(#(ids :: { unknown }), IDS_MAX)
        for i = 1, count do
            local raw_id = (ids :: { unknown })[i]
            local id = type(raw_id) == "string" and raw_id or tostring(raw_id or "")
            if not is_valid_id_segment(id) then
                failures[#failures + 1] = { id = id, code = "not_found" }
            else
                local fields = detail == "summary" and SUMMARY_FIELDS or nil
                local r, err = gm.get_message(auth.conn, id, "full", fields, ropts)
                if err then
                    if is_response_too_large_error(err) then
                        failures[#failures + 1] = { id = id, code = "message_too_large" }
                    else
                        return nil, map_transport_error(err)
                    end
                elseif type(r) ~= "table" or r.success ~= true then
                    local status = type(r) == "table" and math.floor(tonumber(r.status_code) or 0) or 0
                    if status == 404 or status == 400 then
                        failures[#failures + 1] = { id = id, code = "not_found" }
                    else
                        return nil, map_result_error(r, "failed to read Gmail message")
                    end
                else
                    local raw = type(r.data) == "table" and (r.data :: { [string]: unknown }) or {}
                    local payload: any = type(raw.payload) == "table" and raw.payload or {}
                    local headers: any = type(payload.headers) == "table" and payload.headers or {}
                    local msg = map_summary(raw)
                    msg.reply_to = M.parse_addresses(gmail.get_header(headers, "Reply-To"))
                    msg.bcc = M.parse_addresses(gmail.get_header(headers, "Bcc"))
                    local in_reply_to = strip_angle_brackets(gmail.get_header(headers, "In-Reply-To"))
                    if in_reply_to then msg.in_reply_to = in_reply_to end
                    msg.references = parse_references(headers)
                    msg.attachments = public_attachments(extract_part_attachments(payload))
                    if detail == "summary" then
                        msg.text = ""
                        msg.truncated = false
                    else
                        local plain_body, html_body = extract_bodies(payload)
                        local full_text = plain_body
                        if (full_text == nil or full_text == "") and html_body ~= nil and html_body ~= "" then
                            full_text = M.strip_html(html_body)
                        end
                        local cut_text, truncated = M.truncate_utf8(full_text or "", max_body_bytes)
                        msg.text = cut_text
                        msg.truncated = truncated
                        if html_body ~= nil and html_body ~= "" then
                            local safe_html = M.truncate_utf8(html_body, BODY_MAX)
                            msg.html = safe_html
                        end
                    end
                    messages[#messages + 1] = msg
                end
            end
        end
        return { messages = messages, failures = failures }, nil
    end

    function driver:get_thread(req: { [string]: unknown }): ({ [string]: unknown }?, error?)
        local auth, aerr = resolve_auth()
        if not auth then return nil, aerr end
        local input = type(req) == "table" and req or {}
        local thread_id = input.thread_id
        if type(thread_id) ~= "string" or thread_id == "" then
            return nil, mailbox_err(errors.INVALID, "unsupported_query", "thread_id is required")
        end
        if not is_valid_id_segment(thread_id) then
            return nil, mailbox_err(errors.NOT_FOUND, "not_found", "invalid thread_id")
        end
        local cursor_state, cerr = decode_cursor(input.cursor)
        if cerr then return nil, cerr end
        local limit = clamp_int(input.limit, 50, 1, PAGE_MAX)
        local offset = cursor_state and clamp_int(cursor_state.offset, 0, 0, 100000) or 0
        local ropts = req_options(input :: { deadline: string? })
        local r, err = gm.get_thread(auth.conn, thread_id, "full", THREAD_SUMMARY_FIELDS, nil, ropts)
        if err then return nil, map_transport_error(err) end
        if type(r) ~= "table" or r.success ~= true then
            return nil, map_result_error(r, "failed to read Gmail thread")
        end
        local data = type(r.data) == "table" and (r.data :: { messages: { { [string]: unknown } }? }) or {}
        local all: { { [string]: unknown } } = {}
        for _, row in ipairs(data.messages or {}) do
            if type(row) == "table" then
                all[#all + 1] = map_summary(row)
            end
        end
        -- Oldest-first ordering required by kickside.mailbox:driver.
        table.sort(all, function(a, b)
            local ra, rb = tostring(a.received_at), tostring(b.received_at)
            if ra ~= rb then return ra < rb end
            return tostring(a.id) < tostring(b.id)
        end)
        local slice: { { [string]: unknown } } = {}
        for i = offset + 1, math.min(#all, offset + limit) do
            slice[#slice + 1] = all[i]
        end
        local next_offset = offset + #slice
        local page: { [string]: unknown } = {
            messages = slice,
            has_more = next_offset < #all,
            total = #all,
        }
        if next_offset < #all then
            page.next_cursor = encode_cursor({ offset = next_offset })
        end
        return page, nil
    end

    function driver:get_attachment(req: { [string]: unknown }): ({ [string]: unknown }?, error?)
        local auth, aerr = resolve_auth()
        if not auth then return nil, aerr end
        local input = type(req) == "table" and req or {}
        local mid = input.message_id
        local aid = input.attachment_id
        if type(mid) ~= "string" or mid == "" or type(aid) ~= "string" or aid == "" then
            return nil, mailbox_err(errors.INVALID, "not_found", "message_id and attachment_id are required")
        end
        local is_inline_id = aid:sub(1, 7) == "inline:"
        if not is_valid_id_segment(mid) or (is_inline_id and not aid:match("^inline:%d+$")) or (not is_inline_id and not is_valid_id_segment(aid)) then
            return nil, mailbox_err(errors.NOT_FOUND, "not_found", "invalid message_id or attachment_id")
        end
        local raw_max = tonumber(input.max_bytes)
        if not raw_max or raw_max < 1 or raw_max ~= raw_max or raw_max == math.huge then
            return nil, mailbox_err(errors.INVALID, "unsupported_query", "max_bytes must be a positive integer")
        end
        local max_bytes = math.min(math.floor(raw_max), MAX_MESSAGE_BYTES)
        local ropts = req_options(input :: { deadline: string? })

        local function find_attachment_in_msg(res: any): { [string]: unknown }?
            local raw_msg = type(res.data) == "table" and (res.data :: { payload: unknown? }) or {}
            for _, att in ipairs(extract_part_attachments(raw_msg.payload)) do
                if att.id == aid then return att end
            end
            return nil
        end

        local target: { [string]: unknown }? = nil
        local needs_full = is_inline_id
        if not needs_full then
            -- Fast path: fetch projected summary structure (no unrelated body/data blobs)
            -- so attachmentId-backed parts on large (>10 MiB) messages resolve cleanly.
            local sum_res, sum_err = gm.get_message(auth.conn, mid, "full", SUMMARY_FIELDS, ropts)
            if sum_err then
                if is_response_too_large_error(sum_err) then
                    return nil, mailbox_err(errors.INVALID, "message_too_large", "attachment exceeds max_bytes limit")
                end
                return nil, map_transport_error(sum_err)
            end
            if type(sum_res) ~= "table" or sum_res.success ~= true then
                return nil, map_result_error(sum_res, "failed to read Gmail message for attachment")
            end
            target = find_attachment_in_msg(sum_res)
            if not target then
                local raw_sum = type(sum_res.data) == "table" and (sum_res.data :: { payload: unknown? }) or {}
                -- Only fall back to a full fetch if the MIME tree reached SUMMARY_DEPTH with an
                -- unprojected multipart/message container; otherwise avoid unnecessary 36 MiB downloads.
                if may_have_unprojected_parts(raw_sum.payload, SUMMARY_DEPTH) then
                    needs_full = true
                end
            end
        end
        if needs_full then
            local full_opts = req_options(input :: { deadline: string? }, MAX_ATTACHMENT_HTTP_BYTES)
            local msg_res, msg_err = gm.get_message(auth.conn, mid, "full", nil, full_opts)
            if msg_err then
                if is_response_too_large_error(msg_err) then
                    return nil, mailbox_err(errors.INVALID, "message_too_large", "attachment exceeds max_bytes limit")
                end
                return nil, map_transport_error(msg_err)
            end
            if type(msg_res) ~= "table" or msg_res.success ~= true then
                return nil, map_result_error(msg_res, "failed to read Gmail message for attachment")
            end
            target = find_attachment_in_msg(msg_res)
        end
        if not target then
            return nil, mailbox_err(errors.NOT_FOUND, "not_found", "attachment not found on message")
        end
        local declared_size = tonumber(target.size)
        if declared_size and declared_size > max_bytes then
            return nil, mailbox_err(errors.INVALID, "message_too_large", "attachment exceeds max_bytes limit")
        end

        local encoded_data: unknown = target._inline_data
        if encoded_data == nil then
            -- Base64url expands binary by ~4/3 plus JSON envelope overhead.
            local http_cap = math.min(MAX_ATTACHMENT_HTTP_BYTES, math.ceil(max_bytes * 4 / 3) + 65536)
            local att_opts = req_options(input :: { deadline: string? }, http_cap)
            local att_res, att_err = gm.get_attachment(auth.conn, mid, aid, att_opts)
            if att_err then
                if is_response_too_large_error(att_err) then
                    return nil, mailbox_err(errors.INVALID, "message_too_large", "attachment exceeds max_bytes limit")
                end
                return nil, map_transport_error(att_err)
            end
            if type(att_res) ~= "table" or att_res.success ~= true then
                return nil, map_result_error(att_res, "failed to download Gmail attachment")
            end
            local att_body = type(att_res.data) == "table" and (att_res.data :: { data: unknown?, size: unknown? }) or {}
            local body_size = tonumber(att_body.size)
            if body_size and body_size > max_bytes then
                return nil, mailbox_err(errors.INVALID, "message_too_large", "attachment exceeds max_bytes limit")
            end
            encoded_data = att_body.data
        end
        if type(encoded_data) ~= "string" then
            return nil, mailbox_err(errors.INVALID, "not_downloadable", "attachment does not carry downloadable bytes")
        end
        local content, derr = gm.decode_base64url_strict(encoded_data)
        if derr or type(content) ~= "string" then
            return nil, mailbox_err(errors.INTERNAL, "unavailable", "attachment content could not be decoded")
        end
        if #(content :: string) > max_bytes then
            return nil, mailbox_err(errors.INVALID, "message_too_large", "attachment exceeds max_bytes limit")
        end
        return {
            filename = tostring(target.filename or "attachment"),
            content_type = tostring(target.content_type or "application/octet-stream"),
            size = #(content :: string),
            content = content,
        }, nil
    end

    function driver:changes(req: { [string]: unknown }): ({ [string]: unknown }?, error?)
        local auth, aerr = resolve_auth()
        if not auth then return nil, aerr end
        local input = type(req) == "table" and req or {}
        local folder_id = trim(input.folder_id)
        if folder_id == "" or folder_id:find("[%c]") then
            return nil, mailbox_err(errors.INVALID, "unsupported_query", "folder_id is required")
        end
        local limit = clamp_int(input.limit, 50, 1, PAGE_MAX)
        local cursor_state, cerr = decode_cursor(input.cursor)
        if cerr then return nil, cerr end
        local since_rfc3339: string? = nil
        local since_epoch: integer? = nil
        local since_time: any? = nil
        if input.since ~= nil and input.since ~= "" then
            since_rfc3339, since_epoch, since_time = parse_moment(input.since)
            if not since_rfc3339 then
                return nil, mailbox_err(errors.INVALID, "unsupported_query", "since must be a valid RFC3339 time or YYYY-MM-DD date", { field = "since" })
            end
        end
        local ropts = req_options(input :: { deadline: string? })

        local function current_history_id(): (string?, error?)
            local prof, perr = gm.get_profile(auth.conn, ropts)
            if perr then return nil, map_transport_error(perr) end
            if type(prof) ~= "table" or prof.success ~= true then
                return nil, map_result_error(prof, "failed to fetch Gmail profile historyId")
            end
            local hid = type(prof.data) == "table" and tostring((prof.data :: { historyId: unknown? }).historyId or "") or ""
            if not hid:match("^%d+$") then
                return nil, mailbox_err(errors.INTERNAL, "unavailable", "Gmail profile did not include a valid numeric historyId")
            end
            return hid, nil
        end

        local function fallback_scan(gap: { reason: string, since: string? }?): ({ [string]: unknown }?, error?)
            local hid, herr = current_history_id()
            if not hid then return nil, herr end
            -- Baseline call without cursor or since establishes current historyId without replaying old mail.
            if not since_rfc3339 and not gap then
                return {
                    changes = {},
                    next_cursor = encode_cursor({ history_id = hid, folder_id = folder_id }),
                    has_more = false,
                }, nil
            end
            local summaries, next_token, lerr = list_folder_since(auth.conn, folder_id, since_time, since_epoch, limit, nil, ropts)
            if not summaries then return nil, lerr end
            local items: { { [string]: unknown } } = {}
            for _, s in ipairs(summaries) do
                items[#items + 1] = { id = tostring(s.id), kind = "added", message = s }
            end
            local has_more = next_token ~= nil
            local next_cursor: string
            if has_more then
                next_cursor = encode_cursor({
                    mode = "since_scan",
                    folder_id = folder_id,
                    since = since_rfc3339,
                    since_epoch = since_epoch,
                    page_token = next_token,
                    history_id = hid,
                })
            else
                next_cursor = encode_cursor({ history_id = hid, folder_id = folder_id })
            end
            local out: { [string]: unknown } = {
                changes = items,
                next_cursor = next_cursor,
                has_more = has_more,
            }
            if gap then out.gap = gap end
            return out, nil
        end

        if not cursor_state then
            return fallback_scan(nil)
        end

        if type(cursor_state.folder_id) == "string" and cursor_state.folder_id ~= "" and cursor_state.folder_id ~= folder_id then
            return nil, mailbox_err(errors.INVALID, "unsupported_query", "cursor belongs to a different folder_id")
        end

        if cursor_state.mode == "since_scan" then
            local hid = tostring(cursor_state.history_id or "")
            if not hid:match("^%d+$") then
                return nil, mailbox_err(errors.INVALID, "unsupported_query", "invalid Gmail since_scan historyId cursor")
            end
            local scan_since = type(cursor_state.since) == "string" and (cursor_state.since :: string) or nil
            local scan_time: any? = nil
            local scan_epoch: integer? = nil
            if scan_since and scan_since ~= "" then
                local parsed_str, parsed_ep, parsed_t = parse_moment(scan_since)
                if not parsed_str then
                    return nil, mailbox_err(errors.INVALID, "unsupported_query", "invalid Gmail since_scan timestamp cursor")
                end
                scan_since, scan_epoch, scan_time = parsed_str, parsed_ep, parsed_t
            elseif type(cursor_state.since_epoch) == "number" then
                scan_epoch = math.floor(cursor_state.since_epoch :: number)
            end
            local pt = type(cursor_state.page_token) == "string" and (cursor_state.page_token :: string) or nil
            local summaries, next_token, lerr = list_folder_since(auth.conn, folder_id, scan_time, scan_epoch, limit, pt, ropts)
            if not summaries then return nil, lerr end
            local items: { { [string]: unknown } } = {}
            for _, s in ipairs(summaries) do
                items[#items + 1] = { id = tostring(s.id), kind = "added", message = s }
            end
            local has_more = next_token ~= nil
            local next_cursor = has_more
                and encode_cursor({
                    mode = "since_scan",
                    folder_id = folder_id,
                    since = scan_since,
                    since_epoch = scan_epoch,
                    page_token = next_token,
                    history_id = hid,
                })
                or encode_cursor({ history_id = hid, folder_id = folder_id })
            return { changes = items, next_cursor = next_cursor, has_more = has_more }, nil
        end

        local start_hid = tostring(cursor_state.history_id or "")
        if not start_hid:match("^%d+$") then
            return nil, mailbox_err(errors.INVALID, "unsupported_query", "invalid Gmail historyId cursor")
        end
        local raw_anchor: string? = nil
        if cursor_state.anchor_hid ~= nil then
            if type(cursor_state.anchor_hid) ~= "string" or not (cursor_state.anchor_hid :: string):match("^%d+$") then
                return nil, mailbox_err(errors.INVALID, "unsupported_query", "invalid Gmail anchor historyId cursor")
            end
            raw_anchor = cursor_state.anchor_hid :: string
        end
        local page_token = type(cursor_state.page_token) == "string" and (cursor_state.page_token :: string) ~= ""
            and (cursor_state.page_token :: string) or nil
        local offset = clamp_int(cursor_state.offset, 0, 0, 100000)

        local hist_res, hist_err = gm.list_history(auth.conn, start_hid, {
            label_id = folder_id,
            max_results = PAGE_MAX,
            page_token = page_token,
        }, ropts)
        if hist_err then return nil, map_transport_error(hist_err) end
        if type(hist_res) ~= "table" or hist_res.success ~= true then
            local status = type(hist_res) == "table" and math.floor(tonumber(hist_res.status_code) or 0) or 0
            -- Gmail returns HTTP 404 when startHistoryId is expired or out of range.
            if status == 404 then
                local gap: { reason: string, since: string? } = { reason = "cursor_expired", since = since_rfc3339 }
                return fallback_scan(gap)
            end
            return nil, map_result_error(hist_res, "failed to read Gmail history")
        end

        local hdata = type(hist_res.data) == "table" and (hist_res.data :: { [string]: unknown }) or {}
        local resp_hid = tostring(hdata.historyId or "")
        local anchor_hid = raw_anchor or (resp_hid:match("^%d+$") and resp_hid or start_hid)
        local ordered_ids: { string } = {}
        local kind_by_id: { [string]: string } = {}

        local function record(id: unknown, kind: string)
            if type(id) ~= "string" or id == "" then return end
            local existing = kind_by_id[id]
            if not existing then
                ordered_ids[#ordered_ids + 1] = id
                kind_by_id[id] = kind
            elseif kind == "removed" then
                kind_by_id[id] = "removed"
            elseif existing == "removed" and kind == "added" then
                kind_by_id[id] = "added"
            elseif existing == "updated" and kind == "added" then
                kind_by_id[id] = "added"
            end
        end

        local function has_label(list: unknown, target: string): boolean
            if type(list) ~= "table" then return false end
            for _, l in ipairs(list :: { unknown }) do
                if tostring(l) == target then return true end
            end
            return false
        end

        for _, entry in ipairs((hdata.history or {}) :: { { [string]: unknown } }) do
            if type(entry) == "table" then
                local entry_hid = type(entry.id) == "string" and (entry.id :: string) or tostring(entry.id or "")
                local after_anchor = raw_anchor ~= nil and entry_hid:match("^%d+$") ~= nil and hid_gt(entry_hid, raw_anchor)
                if not after_anchor then
                    for _, item in ipairs((entry.messagesAdded or {}) :: { { message: { id: unknown? }? } }) do
                        if type(item) == "table" and type(item.message) == "table" then
                            record(item.message.id, "added")
                        end
                    end
                    for _, item in ipairs((entry.labelsAdded or {}) :: { { message: { id: unknown? }?, labelIds: unknown? } }) do
                        if type(item) == "table" and type(item.message) == "table" then
                            if has_label(item.labelIds, folder_id) then
                                record(item.message.id, "added")
                            else
                                record(item.message.id, "updated")
                            end
                        end
                    end
                    for _, item in ipairs((entry.labelsRemoved or {}) :: { { message: { id: unknown? }?, labelIds: unknown? } }) do
                        if type(item) == "table" and type(item.message) == "table" then
                            if has_label(item.labelIds, folder_id) then
                                record(item.message.id, "removed")
                            else
                                record(item.message.id, "updated")
                            end
                        end
                    end
                    for _, item in ipairs((entry.messagesDeleted or {}) :: { { message: { id: unknown? }? } }) do
                        if type(item) == "table" and type(item.message) == "table" then
                            record(item.message.id, "removed")
                        end
                    end
                end
            end
        end

        local slice_ids: { string } = {}
        for i = offset + 1, math.min(#ordered_ids, offset + limit) do
            slice_ids[#slice_ids + 1] = ordered_ids[i]
        end

        local changes: { { [string]: unknown } } = {}
        for _, id in ipairs(slice_ids) do
            local kind = kind_by_id[id]
            if kind == "removed" then
                changes[#changes + 1] = { id = id, kind = "removed" }
            else
                local r, err = gm.get_message(auth.conn, id, "full", SUMMARY_FIELDS, ropts)
                if err then return nil, map_transport_error(err) end
                if type(r) ~= "table" or r.success ~= true then
                    local status = type(r) == "table" and math.floor(tonumber(r.status_code) or 0) or 0
                    if status == 404 then
                        changes[#changes + 1] = { id = id, kind = "removed" }
                    else
                        return nil, map_result_error(r, "failed to hydrate Gmail history message")
                    end
                elseif type(r.data) == "table" then
                    changes[#changes + 1] = {
                        id = id,
                        kind = kind,
                        message = map_summary(r.data :: { [string]: unknown }),
                    }
                end
            end
        end

        local next_offset = offset + #slice_ids
        local next_page_token = type(hdata.nextPageToken) == "string" and (hdata.nextPageToken :: string) ~= ""
            and (hdata.nextPageToken :: string) or nil

        local has_more = false
        local next_cursor: string
        if next_offset < #ordered_ids then
            has_more = true
            next_cursor = encode_cursor({
                history_id = start_hid,
                folder_id = folder_id,
                page_token = page_token,
                offset = next_offset,
                anchor_hid = anchor_hid,
            })
        elseif next_page_token then
            has_more = true
            next_cursor = encode_cursor({
                history_id = start_hid,
                folder_id = folder_id,
                page_token = next_page_token,
                offset = 0,
                anchor_hid = anchor_hid,
            })
        else
            has_more = false
            next_cursor = encode_cursor({
                history_id = anchor_hid,
                folder_id = folder_id,
            })
        end

        return {
            changes = changes,
            next_cursor = next_cursor,
            has_more = has_more,
        }, nil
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
