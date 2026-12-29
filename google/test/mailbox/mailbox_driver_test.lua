-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive test suite for the Gmail kickside.mailbox:driver implementation:
-- 1. Full driver_suite.lua contract conformance with strict reply schema checks
-- 2. Gmail historyId incremental sync, idempotent limit=1 paging, updated/removed events, and 404 expiry recovery
-- 3. Pre-download & post-decode attachment size caps and invalid base64 rejection
-- 4. Live contract.get("kickside.mailbox:driver") dispatch under least-privilege policies (SQLite & Postgres)
-- 5. ACL/foreign-provider NOT_FOUND hiding, scope enforcement, needs_reauth, 429/5xx handling & token redaction
-- 6. Exact-ID security policies (zero wildcards), service-only egress policies, and connector docs guide
local base64 = require("base64")
local component = require("component")
local connection_manager = require("connection_manager")
local contract = require("contract")
local driver_lib = require("driver_lib")
local funcs = require("funcs")
local gmail = require("gmail")
local json = require("json")
local registry = require("registry")
local security = require("security")
local test = require("test")
local time = require("time")
local uuid = require("uuid")

local PDF_BYTES = "%PDF-1.4\n\0\1\2\255\254 end"
local LONG_TEXT = string.rep("Grüße ", 200)
local SCOPE_READONLY = "https://www.googleapis.com/auth/gmail.readonly"
local SCOPE_MODIFY = "https://www.googleapis.com/auth/gmail.modify"

local function b64url(s: string): string
    local enc = base64.encode(s) :: string
    return (enc:gsub("+", "-"):gsub("/", "_"):gsub("=+$", ""))
end

local function has_item(list: any, expected: string): boolean
    for _, item in ipairs(list or {}) do
        if item == expected then return true end
    end
    return false
end

-- Canonical reply shape validator mirroring kickside.mailbox.domain:reply.
local KINDS = { message = true, bounce = true, auto_reply = true, list = true }
local VERDICTS = { pass = true, fail = true, none = true, unknown = true }
local ATTACHMENTS = { file = true, item = true, link = true }
local CHANGES = { added = true, updated = true, removed = true }
local ROLES = { inbox = true, sent = true, drafts = true, trash = true, junk = true, archive = true, all = true }

local function check_fields(value: { [string]: unknown }, kind: string, names: { string }): string?
    for _, name in ipairs(names) do
        if type(value[name]) ~= kind then return name .. " is not a " .. kind end
    end
    return nil
end

local function check_each(value: unknown, name: string, fn: (unknown) -> string?): string?
    if type(value) ~= "table" then return name .. " is not a list" end
    for idx, item in ipairs(value :: { unknown }) do
        if type(item) ~= "table" then return name .. "[" .. tostring(idx) .. "] is not a record" end
        local p = fn(item)
        if p then return name .. "[" .. tostring(idx) .. "]: " .. p end
    end
    return nil
end

local function check_summary(v: { [string]: unknown }): string?
    if v.id == "" then return "id is empty" end
    if not KINDS[tostring(v.kind)] then return "kind is unknown" end
    if not VERDICTS[tostring(v.auth)] then return "auth is unknown" end
    return check_fields(v, "string", { "id", "subject", "received_at" })
        or check_fields(v, "boolean", { "seen", "flagged", "draft" })
        or check_fields(v, "table", { "folder_ids", "to", "cc", "labels" })
end

local function check_attachment(v: { [string]: unknown }): string?
    if not ATTACHMENTS[tostring(v.kind)] then return "kind is unknown" end
    if v.kind == "link" and type(v.url) ~= "string" then return "link has no url" end
    return check_fields(v, "string", { "id", "filename", "content_type" })
        or check_fields(v, "boolean", { "inline" })
end

local function check_message(v: { [string]: unknown }): string?
    return check_summary(v)
        or check_fields(v, "string", { "text" })
        or check_fields(v, "boolean", { "truncated" })
        or check_fields(v, "table", { "reply_to", "bcc", "references" })
        or check_each(v.attachments, "attachments", function(item) return check_attachment(item :: { [string]: unknown }) end)
end

local function check_more(v: { [string]: unknown }): string?
    if type(v.has_more) ~= "boolean" then return "has_more is not boolean" end
    if v.has_more == true and type(v.next_cursor) ~= "string" then return "has_more without next_cursor" end
    return nil
end

local function reply_problem(method: string, value: unknown): string?
    if type(value) ~= "table" then return "answer is not a record" end
    local v = value :: { [string]: unknown }
    if method == "describe" then
        if type(v.account) ~= "table" or type(v.limits) ~= "table" or type(v.capabilities) ~= "table" then
            return "account, limits and capabilities are required"
        end
        return check_fields(v.account :: { [string]: unknown }, "string", { "address" })
            or check_fields(v.limits :: { [string]: unknown }, "number", { "max_message_bytes", "page_max" })
            or check_fields(v.capabilities :: { [string]: unknown }, "boolean", { "labels", "send", "drafts", "changes", "aliases" })
            or check_fields(v.capabilities :: { [string]: unknown }, "table", { "unsupported_query" })
    elseif method == "list_folders" then
        return check_each(v.folders, "folders", function(item)
            local f = item :: { [string]: unknown }
            if f.role ~= nil and not ROLES[tostring(f.role)] then return "role is unknown" end
            if f.kind ~= "folder" and f.kind ~= "label" then return "kind is unknown" end
            return check_fields(f, "string", { "id", "name", "path" }) or check_fields(f, "boolean", { "selectable" })
        end)
    elseif method == "search" or method == "get_thread" then
        return check_more(v) or check_each(v.messages, "messages", function(item) return check_summary(item :: { [string]: unknown }) end)
    elseif method == "get_messages" then
        return check_each(v.messages, "messages", function(item) return check_message(item :: { [string]: unknown }) end)
            or check_each(v.failures, "failures", function(item) return check_fields(item :: { [string]: unknown }, "string", { "id", "code" }) end)
    elseif method == "get_attachment" then
        if type(v.content) == "string" and v.size ~= #(v.content :: string) then return "size differs from content" end
        return check_fields(v, "string", { "filename", "content_type", "content" })
    elseif method == "changes" then
        if type(v.next_cursor) ~= "string" then return "next_cursor is required" end
        if v.gap ~= nil and type(v.gap) ~= "table" then return "gap is not a record" end
        return check_more(v) or check_each(v.changes, "changes", function(item)
            local c = item :: { [string]: unknown }
            if not CHANGES[tostring(c.kind)] then return "kind is unknown" end
            if c.kind == "added" and type(c.message) ~= "table" then return "added message is missing" end
            return check_fields(c, "string", { "id" })
        end)
    end
    return "unknown method " .. method
end

type SampleOpts = {
    from: string?,
    to: string?,
    subject: string?,
    text: string?,
    html: string?,
    seen: boolean?,
    flagged: boolean?,
    labels: { string }?,
    in_reply_to: string?,
    attached: boolean?,
    att_declared_size: integer?,
    att_omit_size: boolean?,
    att_bad_b64: boolean?,
    inline_attached: boolean?,
    deep_attached: boolean?,
    thread: string?,
    received_at: string?,
    received_ms_offset: integer?,
    extra_headers: { { name: string, value: string } }?,
}

local function make_gmail_msg(num: integer, opts: SampleOpts)
    local id = "gm-" .. tostring(num)
    local rfc_id = "<sample-" .. tostring(num) .. "@example.test>"
    local received = opts.received_at or string.format("2026-03-%02dT09:00:00Z", num)
    local parsed = assert(time.parse(time.RFC3339, received))
    local ms_offset = opts.received_ms_offset or 0
    local epoch_sec = math.floor(parsed:unix())
    local internal_ms = tostring(epoch_sec * 1000 + ms_offset)
    local received_fixed = string.format("%s.%03dZ", time.unix(epoch_sec, 0):utc():format("2006-01-02T15:04:05"), ms_offset)

    local headers: { { name: string, value: string } } = {
        { name = "From", value = opts.from or '"Ada, Lovelace" <ada@example.test>' },
        { name = "To", value = opts.to or "me@example.test" },
        { name = "Subject", value = opts.subject or ("Note " .. tostring(num)) },
        { name = "Message-ID", value = rfc_id },
        { name = "Date", value = received },
    }
    if opts.in_reply_to then
        headers[#headers + 1] = { name = "In-Reply-To", value = "<" .. opts.in_reply_to .. ">" }
        headers[#headers + 1] = { name = "References", value = "<" .. opts.in_reply_to .. ">" }
    end
    if opts.extra_headers then
        for _, h in ipairs(opts.extra_headers) do
            headers[#headers + 1] = h
        end
    end

    local label_ids: { string } = { "INBOX" }
    if opts.seen == false then label_ids[#label_ids + 1] = "UNREAD" end
    if opts.flagged == true then label_ids[#label_ids + 1] = "STARRED" end
    if opts.labels then
        for _, l in ipairs(opts.labels) do label_ids[#label_ids + 1] = l end
    end

    local parts: { any } = {}
    if opts.html and not opts.text then
        parts[#parts + 1] = {
            mimeType = "text/html",
            body = { size = #opts.html, data = b64url(opts.html) },
        }
    else
        local txt = opts.text or ("Plain text " .. tostring(num))
        parts[#parts + 1] = {
            mimeType = "text/plain",
            body = { size = #txt, data = b64url(txt) },
        }
        if opts.html then
            parts[#parts + 1] = {
                mimeType = "text/html",
                body = { size = #opts.html, data = b64url(opts.html) },
            }
        end
    end

    local att_map: { [string]: { size: integer, data: string } } = {}
    if opts.attached then
        local aid = "att-" .. tostring(num)
        local att_body: { [string]: unknown } = { attachmentId = aid }
        if not opts.att_omit_size then
            att_body.size = opts.att_declared_size or #PDF_BYTES
        end
        parts[#parts + 1] = {
            mimeType = "application/pdf",
            filename = "plan.pdf",
            headers = { { name = "Content-Disposition", value = 'attachment; filename="plan.pdf"' } },
            body = att_body,
        }
        att_map[aid] = {
            size = #PDF_BYTES,
            data = opts.att_bad_b64 and "!!!not-valid-base64!!!" or b64url(PDF_BYTES),
        }
    end
    if opts.inline_attached then
        parts[#parts + 1] = {
            mimeType = "text/plain",
            filename = "inline-note.txt",
            headers = { { name = "Content-Disposition", value = 'inline; filename="inline-note.txt"' } },
            body = { size = #"inline-bytes-ok", data = b64url("inline-bytes-ok") },
        }
    end
    if opts.deep_attached then
        local aid = "att-deep-" .. tostring(num)
        -- Depth 4: payload (0) -> related (1) -> alternative (2) -> mixed (3) -> attachment (4)
        parts[#parts + 1] = {
            mimeType = "multipart/related",
            parts = {
                {
                    mimeType = "multipart/alternative",
                    parts = {
                        {
                            mimeType = "multipart/mixed",
                            parts = {
                                {
                                    mimeType = "application/pdf",
                                    filename = "deep-plan.pdf",
                                    headers = { { name = "Content-Disposition", value = 'attachment; filename="deep-plan.pdf"' } },
                                    body = { size = #PDF_BYTES, attachmentId = aid },
                                },
                            },
                        },
                    },
                },
            },
        }
        att_map[aid] = { size = #PDF_BYTES, data = b64url(PDF_BYTES) }
    end

    local preview_src = opts.text or ("Plain text " .. tostring(num))
    return {
        id = id,
        threadId = opts.thread or ("th-" .. tostring(num)),
        labelIds = label_ids,
        snippet = preview_src:sub(1, 80),
        internalDate = internal_ms,
        sizeEstimate = #preview_src + 256,
        payload = {
            mimeType = "multipart/mixed",
            headers = headers,
            parts = parts,
        },
        _received_at = received_fixed,
        _received_epoch = epoch_sec,
        _text = preview_src,
        _attachments = att_map,
    }
end

local function make_gmail_backend(backend_opts: { scopes: string?, provider: string?, state: string?, history_page_size: integer? }?)
    local bopts = backend_opts or {}
    local messages: { any } = {
        make_gmail_msg(1, { subject = "Budget for spring", text = "The number is in the plan.", thread = "th-budget", labels = { "Label_finance" } }),
        make_gmail_msg(2, { from = "grace@example.test", subject = "Re: Budget for spring", in_reply_to = "sample-1@example.test", thread = "th-budget" }),
        make_gmail_msg(3, { seen = false, subject = "Привет, мир", text = "Текст письма", flagged = true }),
        make_gmail_msg(4, { attached = true, subject = "The plan" }),
        make_gmail_msg(5, { seen = false, text = LONG_TEXT }),
        make_gmail_msg(6, { from = "grace@example.test", html = "<script>alert(1)</script><p>Hello &amp; welcome<br/>Line 2</p>" }),
        make_gmail_msg(7, {
            extra_headers = {
                { name = "Auto-Submitted", value = "auto-replied" },
                { name = "Authentication-Results", value = "mx.google.com; dkim=pass; spf=pass" },
            },
        }),
    }

    local current_hid = 100
    local min_valid_hid = 100
    local history_log: { { hid: integer, kind: string, msg_id: string, label_ids: { string }?, folder_id: string? } } = {}
    local attachment_download_calls = 0

    local function deliver(msg: any)
        current_hid = current_hid + 1
        messages[#messages + 1] = msg
        local fid = type(msg.labelIds) == "table" and msg.labelIds[1] or "INBOX"
        history_log[#history_log + 1] = { hid = current_hid, kind = "added", msg_id = msg.id, folder_id = fid }
    end

    local function mark_updated(msg_id: string)
        current_hid = current_hid + 1
        local m = nil
        for _, row in ipairs(messages) do
            if row.id == msg_id then m = row break end
        end
        local fid = m and type(m.labelIds) == "table" and m.labelIds[1] or "INBOX"
        history_log[#history_log + 1] = { hid = current_hid, kind = "updated", msg_id = msg_id, label_ids = { "STARRED" }, folder_id = fid }
    end

    local function remove_msg(msg_id: string)
        current_hid = current_hid + 1
        local fid = "INBOX"
        for i, m in ipairs(messages) do
            if m.id == msg_id then
                fid = type(m.labelIds) == "table" and m.labelIds[1] or "INBOX"
                table.remove(messages, i)
                break
            end
        end
        history_log[#history_log + 1] = { hid = current_hid, kind = "removed", msg_id = msg_id, folder_id = fid }
    end

    local function expire_history()
        current_hid = current_hid + 10
        min_valid_hid = current_hid
    end

    local function project_part(part: any, include_data: boolean, remaining_depth: integer): any
        if type(part) ~= "table" then return part end
        local out: { [string]: any } = {
            mimeType = part.mimeType,
            filename = part.filename,
            headers = part.headers,
        }
        if type(part.body) == "table" then
            local b: { [string]: any } = {
                size = part.body.size,
                attachmentId = part.body.attachmentId,
            }
            if include_data then b.data = part.body.data end
            out.body = b
        end
        if remaining_depth > 0 and type(part.parts) == "table" then
            local children: { any } = {}
            for _, child in ipairs(part.parts) do
                children[#children + 1] = project_part(child, include_data, remaining_depth - 1)
            end
            out.parts = children
        end
        return out
    end

    local function project_msg(m: any, fields: string?): any
        if type(fields) ~= "string" or fields == "" then return m end
        local include_data = fields:find("body/data", 1, true) ~= nil
        local depth = 0
        for _ in fields:gmatch("parts%(") do depth = depth + 1 end
        local copy: { [string]: any } = {
            id = m.id,
            threadId = m.threadId,
            labelIds = m.labelIds,
            snippet = m.snippet,
            historyId = m.historyId,
            internalDate = m.internalDate,
            sizeEstimate = m.sizeEstimate,
        }
        if type(m.payload) == "table" then
            copy.payload = project_part(m.payload, include_data, depth)
        end
        return copy
    end

    local function has_any_attachment(part: any): boolean
        if type(part) ~= "table" then return false end
        if type(part.body) == "table" and (part.body.attachmentId or (type(part.filename) == "string" and part.filename ~= "")) then
            return true
        end
        if type(part.parts) == "table" then
            for _, child in ipairs(part.parts) do
                if has_any_attachment(child) then return true end
            end
        end
        return false
    end
    local function find_msg(id: string): any?
        for _, m in ipairs(messages) do
            if m.id == id then return m end
        end
        return nil
    end

    local function has_label(m: any, lid: string): boolean
        for _, l in ipairs(m.labelIds or {}) do
            if l == lid then return true end
        end
        return false
    end

    local LABEL_NAMES_BY_ID: { [string]: string } = {
        INBOX = "INBOX",
        SENT = "SENT",
        DRAFT = "DRAFT",
        TRASH = "TRASH",
        SPAM = "SPAM",
        Label_finance = "Work/Finance",
    }

    local function has_label_name(m: any, wanted_name: string): boolean
        local low = wanted_name:lower()
        for _, lid in ipairs(m.labelIds or {}) do
            local lname = LABEL_NAMES_BY_ID[tostring(lid)]
            if lname and lname:lower() == low then return true end
        end
        return false
    end

    local function match_query(m: any, q: string?): boolean
        if not q or q == "" then return true end
        local headers = m.payload.headers
        local from_h = (gmail.get_header(headers, "From") or ""):lower()
        local to_h = (gmail.get_header(headers, "To") or ""):lower()
        local subj_h = (gmail.get_header(headers, "Subject") or ""):lower()
        local mid_h = (gmail.get_header(headers, "Message-ID") or ""):lower()
        local body_l = tostring(m._text or ""):lower()

        local rem = q
        for val in q:gmatch('from:"([^"]+)"') do
            if not from_h:find(val:lower(), 1, true) then return false end
            rem = rem:gsub('from:"[^"]+"', "", 1)
        end
        for val in q:gmatch('to:"([^"]+)"') do
            if not to_h:find(val:lower(), 1, true) then return false end
            rem = rem:gsub('to:"[^"]+"', "", 1)
        end
        for val in q:gmatch('subject:"([^"]+)"') do
            if not subj_h:find(val:lower(), 1, true) then return false end
            rem = rem:gsub('subject:"[^"]+"', "", 1)
        end
        for val in q:gmatch('label:"([^"]+)"') do
            -- Real Gmail REST API v1 matches q=label: by label NAME (e.g. "Work/Finance"), NEVER opaque ID ("Label_finance").
            if not has_label_name(m, val) then return false end
            rem = rem:gsub('label:"[^"]+"', "", 1)
        end
        for val in q:gmatch('rfc822msgid:"([^"]+)"') do
            if not mid_h:find(val:lower(), 1, true) then return false end
            rem = rem:gsub('rfc822msgid:"[^"]+"', "", 1)
        end
        for val in q:gmatch("after:(%d+)") do
            local ep = tonumber(val) :: number
            if m._received_epoch < ep then return false end
            rem = rem:gsub("after:%d+", "", 1)
        end
        for val in q:gmatch("before:(%d+)") do
            local ep = tonumber(val) :: number
            if m._received_epoch >= ep then return false end
            rem = rem:gsub("before:%d+", "", 1)
        end
        if q:find("%-is:unread") then
            if has_label(m, "UNREAD") then return false end
            rem = rem:gsub("%-is:unread", "")
        elseif q:find("is:unread", 1, true) then
            if not has_label(m, "UNREAD") then return false end
            rem = rem:gsub("is:unread", "")
        end
        if q:find("%-is:starred") then
            if has_label(m, "STARRED") then return false end
            rem = rem:gsub("%-is:starred", "")
        elseif q:find("is:starred", 1, true) then
            if not has_label(m, "STARRED") then return false end
            rem = rem:gsub("is:starred", "")
        end
        if q:find("%-has:attachment") then
            if has_any_attachment(m.payload) then return false end
            rem = rem:gsub("%-has:attachment", "")
        elseif q:find("has:attachment", 1, true) then
            if not has_any_attachment(m.payload) then return false end
            rem = rem:gsub("has:attachment", "")
        end
        for free in rem:gmatch('"([^"]+)"') do
            local fl = free:lower()
            if not body_l:find(fl, 1, true) and not subj_h:find(fl, 1, true) then
                return false
            end
        end
        return true
    end

    local mock_gmail = {
        get_header = gmail.get_header,
        decode_base64url = gmail.decode_base64url,
        decode_base64url_strict = gmail.decode_base64url_strict,
        get_profile = function()
            return {
                success = true,
                status_code = 200,
                data = {
                    emailAddress = "me@example.test",
                    messagesTotal = #messages,
                    threadsTotal = #messages,
                    historyId = tostring(current_hid),
                },
            }, nil
        end,
        list_labels = function()
            return {
                success = true,
                status_code = 200,
                data = {
                    labels = {
                        { id = "INBOX", name = "INBOX", type = "system", messagesTotal = #messages, messagesUnread = 2 },
                        { id = "SENT", name = "SENT", type = "system", messagesTotal = 0, messagesUnread = 0 },
                        { id = "DRAFT", name = "DRAFT", type = "system", messagesTotal = 0, messagesUnread = 0 },
                        { id = "TRASH", name = "TRASH", type = "system", messagesTotal = 0, messagesUnread = 0 },
                        { id = "SPAM", name = "SPAM", type = "system", messagesTotal = 0, messagesUnread = 0 },
                        { id = "Label_finance", name = "Work/Finance", type = "user", messagesTotal = 1, messagesUnread = 0 },
                    },
                },
            }, nil
        end,
        list_messages = function(_conn: any, q: string?, max_results: number?, page_token: string?, label_ids: { string }?)
            local filtered: { any } = {}
            for _, m in ipairs(messages) do
                local ok = true
                if label_ids then
                    for _, lid in ipairs(label_ids) do
                        if not has_label(m, lid) then ok = false break end
                    end
                end
                if ok and match_query(m, q) then
                    filtered[#filtered + 1] = m
                end
            end
            table.sort(filtered, function(a, b) return a._received_at > b._received_at end)
            local limit = math.floor(max_results or 25)
            local start_idx = tonumber(page_token) and (math.floor(tonumber(page_token) :: number) + 1) or 1
            local page: { any } = {}
            for i = start_idx, math.min(#filtered, start_idx + limit - 1) do
                page[#page + 1] = { id = filtered[i].id, threadId = filtered[i].threadId }
            end
            local last_idx = start_idx + #page - 1
            local resp: { [string]: unknown } = {
                messages = page,
                resultSizeEstimate = #filtered,
            }
            if last_idx < #filtered then
                resp.nextPageToken = tostring(last_idx)
            end
            return { success = true, status_code = 200, data = resp }, nil
        end,
        get_message = function(_conn: any, id: string, _format: string?, fields: string?, _ropts: any?)
            local m = find_msg(id)
            if not m then
                return { success = false, status_code = 404, error = "Requested entity was not found." }, nil
            end
            return { success = true, status_code = 200, data = project_msg(m, fields) }, nil
        end,
        get_thread = function(_conn: any, thread_id: string, _format: string?, fields: string?)
            local matched: { any } = {}
            for _, m in ipairs(messages) do
                if m.threadId == thread_id then matched[#matched + 1] = project_msg(m, fields) end
            end
            if #matched == 0 then
                return { success = false, status_code = 404, error = "Requested entity was not found." }, nil
            end
            return { success = true, status_code = 200, data = { id = thread_id, historyId = tostring(current_hid), messages = matched } }, nil
        end,
        get_attachment = function(_conn: any, mid: string, aid: string)
            attachment_download_calls = attachment_download_calls + 1
            local m = find_msg(mid)
            if m and m._attachments[aid] then
                return { success = true, status_code = 200, data = m._attachments[aid] }, nil
            end
            return { success = false, status_code = 404, error = "Attachment not found" }, nil
        end,
        list_history = function(_conn: any, start_hid: string, opts: { label_id: string?, max_results: number?, page_token: string? }?)
            local sid = tonumber(start_hid) or 0
            if sid < min_valid_hid then
                return { success = false, status_code = 404, error = "Requested entity was not found." }, nil
            end
            local hopts = type(opts) == "table" and opts or {}
            local wanted_label = type(hopts.label_id) == "string" and hopts.label_id ~= "" and hopts.label_id or nil
            local all_entries: { any } = {}
            for _, ev in ipairs(history_log) do
                if ev.hid > sid and (not wanted_label or ev.folder_id == wanted_label) then
                    if ev.kind == "added" then
                        all_entries[#all_entries + 1] = {
                            id = tostring(ev.hid),
                            messagesAdded = { { message = { id = ev.msg_id } } },
                        }
                    elseif ev.kind == "updated" then
                        all_entries[#all_entries + 1] = {
                            id = tostring(ev.hid),
                            labelsAdded = { { message = { id = ev.msg_id }, labelIds = ev.label_ids or { "STARRED" } } },
                        }
                    elseif ev.kind == "removed" then
                        all_entries[#all_entries + 1] = {
                            id = tostring(ev.hid),
                            messagesDeleted = { { message = { id = ev.msg_id } } },
                        }
                    end
                end
            end
            local page_limit = bopts.history_page_size or math.floor(tonumber(hopts.max_results) or 100)
            local start_idx = tonumber(hopts.page_token) and (math.floor(tonumber(hopts.page_token) :: number) + 1) or 1
            local page_entries: { any } = {}
            for i = start_idx, math.min(#all_entries, start_idx + page_limit - 1) do
                page_entries[#page_entries + 1] = all_entries[i]
            end
            local last_idx = start_idx + #page_entries - 1
            local resp: { [string]: unknown } = {
                history = page_entries,
                historyId = tostring(current_hid),
            }
            if last_idx < #all_entries then
                resp.nextPageToken = tostring(last_idx)
            end
            return {
                success = true,
                status_code = 200,
                data = resp,
            }, nil
        end,
    }

    local function make_comp(allowed: boolean, provider_override: string?, scopes_override: any?, state_override: string?, omit_get_info: boolean?)
        return {
            ACCESS = { READ = 1, WRITE = 2 },
            validate_access = function()
                if not allowed then return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "denied" }) end
                return true, nil
            end,
            query = function()
                if not allowed then return {}, nil end
                return { { component_id = "gm-conn-1", meta = { provider = provider_override or bopts.provider or "google", class = "connection" } } }, nil
            end,
            open = function()
                if not allowed then return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "denied" }) end
                local conn: { [string]: any } = {
                    component_id = "gm-conn-1",
                    get_access_token = function()
                        return { success = true, access_token = "mock-tok", token_type = "Bearer" }, nil
                    end,
                }
                if not omit_get_info then
                    conn.get_info = function()
                        local granted = scopes_override
                        if scopes_override == "USE_NIL" then
                            granted = nil
                        elseif scopes_override == nil then
                            granted = bopts.scopes or SCOPE_READONLY
                        end
                        return {
                            component_id = "gm-conn-1",
                            provider = provider_override or bopts.provider or "google",
                            connection_state = state_override or bopts.state or "connected",
                            scopes_granted = granted,
                        }, nil
                    end
                end
                return conn, nil
            end,
        }
    end

    return {
        driver = driver_lib.new({ component = make_comp(true), gmail = mock_gmail, component_id = "gm-conn-1" }),
        stranger = driver_lib.new({ component = make_comp(false), gmail = mock_gmail, component_id = "gm-conn-1" }),
        foreign = driver_lib.new({ component = make_comp(true, "microsoft"), gmail = mock_gmail, component_id = "gm-conn-1" }),
        no_scope = driver_lib.new({ component = make_comp(true, "google", "openid https://www.googleapis.com/auth/drive.readonly"), gmail = mock_gmail, component_id = "gm-conn-1" }),
        empty_scope = driver_lib.new({ component = make_comp(true, "google", ""), gmail = mock_gmail, component_id = "gm-conn-1" }),
        nil_scope = driver_lib.new({ component = make_comp(true, "google", "USE_NIL"), gmail = mock_gmail, component_id = "gm-conn-1" }),
        no_info_driver = driver_lib.new({ component = make_comp(true, "google", nil, nil, true), gmail = mock_gmail, component_id = "gm-conn-1" }),
        modify_driver = driver_lib.new({ component = make_comp(true, "google", SCOPE_MODIFY), gmail = mock_gmail, component_id = "gm-conn-1" }),
        reauth_driver = driver_lib.new({ component = make_comp(true, "google", SCOPE_READONLY, "needs_reauth"), gmail = mock_gmail, component_id = "gm-conn-1" }),
        deliver = deliver,
        mark_updated = mark_updated,
        remove_msg = remove_msg,
        expire_history = expire_history,
        get_att_downloads = function(): integer return attachment_download_calls end,
        mock_gmail = mock_gmail,
        make_comp = make_comp,
    }
end

-- Seed helpers called via funcs.call under actor context for live DB tests.
local function seed_connection(input: any): (string?, any?)
    return connection_manager.register_authorized_connection({
        provider_name = input.provider_name or "google",
        connection_name = input.connection_name or "Gmail Mailbox Fixture",
        oauth_connection = {
            access_token = input.access_token or "mailbox-live-tok",
            refresh_token = "fixture-gmail-refresh-secret",
            id_token = "fixture-gmail-id-secret",
            client_credentials = { client_id = "fixture-gmail-cid", client_secret = "fixture-gmail-csecret" },
            scopes_granted = input.scopes_granted or SCOPE_READONLY,
            connection_state = input.connection_state or "connected",
            token_type = "Bearer",
        },
        user_context = {},
    })
end

local function seed_foreign(): (string?, any?)
    local svc = assert(component.get_service())
    local reg = svc:register({
        impl_id = "app.mailbox:foreign_connection",
        meta = { class = { "connection" }, provider = "microsoft", title = "Foreign M365" },
        private_context = { access_token = "foreign-tok" },
    })
    if not reg or reg.success ~= true then
        return nil, tostring(reg and reg.error or "failed to register foreign connection")
    end
    return reg.component_id, nil
end

local function share_read(input: { component_id: string, user_id: string }): (boolean?, any?)
    local svc = assert(component.get_service())
    local res, err = svc:grant_subtree({
        root_component_id = input.component_id,
        subject = { subject_type = "user", subject_id = input.user_id },
        access_mask = component.ACCESS.READ,
    })
    if err then return nil, err end
    return res ~= nil and res.success == true, nil
end

local function define_tests()
    test.describe("Gmail kickside.mailbox:driver contract suite", function()
        test.it("passes describe, scopes reporting, list_folders, pagination, and all 12 search query fields", function()
            local b = make_gmail_backend()

            local about, derr = b.driver:describe({})
            test.is_nil(derr)
            test.is_nil(reply_problem("describe", about))
            test.eq(about.account.address, "me@example.test")
            test.is_true(about.capabilities.labels)
            test.eq(about.capabilities.threads, "native")
            test.eq(about.capabilities.server_search, "limited")
            test.eq(#about.capabilities.unsupported_query, 1)
            test.eq(about.capabilities.unsupported_query[1], "body")
            test.is_true(about.capabilities.changes)
            test.is_false(about.capabilities.send)
            test.is_false(about.capabilities.drafts)
            test.not_nil(about.missing_scopes)
            test.eq(about.missing_scopes[1], SCOPE_MODIFY)
            test.is_true(about.limits.page_max >= 1 and about.limits.page_max <= 100)

            -- When scope metadata is absent (no get_info), describe still fails closed on send/drafts.
            local ni_about, ni_err = b.no_info_driver:describe({})
            test.is_nil(ni_err)
            test.is_false(ni_about.capabilities.send)
            test.is_false(ni_about.capabilities.drafts)
            test.not_nil(ni_about.missing_scopes)
            test.eq(ni_about.missing_scopes[1], SCOPE_MODIFY)

            local mod_about, mderr = b.modify_driver:describe({})
            test.is_nil(mderr)
            test.is_nil(reply_problem("describe", mod_about))
            test.is_true(mod_about.capabilities.send)
            test.is_true(mod_about.capabilities.drafts)
            test.is_nil(mod_about.missing_scopes)

            local fl, ferr = b.driver:list_folders({})
            test.is_nil(ferr)
            test.is_nil(reply_problem("list_folders", fl))
            local seen_f: { [string]: boolean } = {}
            local inboxes = 0
            local has_user_label = false
            for _, f in ipairs(fl.folders) do
                test.is_nil(seen_f[f.id], "duplicate folder id " .. tostring(f.id))
                seen_f[f.id] = true
                if f.role == "inbox" then
                    inboxes = inboxes + 1
                    test.eq(f.kind, "folder")
                end
                if f.id == "Label_finance" then
                    has_user_label = true
                    test.eq(f.kind, "label")
                    test.eq(f.path, "Work/Finance")
                end
            end
            test.eq(inboxes, 1)
            test.is_true(has_user_label)

            -- Paginate newest-first, each message once.
            local seen_m: { [string]: boolean } = {}
            local count = 0
            local cursor: string? = nil
            local last_ts: string? = nil
            repeat
                local page, serr = b.driver:search({ query = {}, folder_id = "INBOX", limit = 3, cursor = cursor })
                test.is_nil(serr)
                test.is_nil(reply_problem("search", page))
                test.is_nil(page.total, "search must omit Gmail approximate resultSizeEstimate")
                test.is_true(#page.messages <= 3)
                for _, m in ipairs(page.messages) do
                    test.is_nil(seen_m[m.id])
                    test.is_true(last_ts == nil or m.received_at <= last_ts)
                    seen_m[m.id], last_ts, count = true, m.received_at, count + 1
                end
                cursor = page.has_more and page.next_cursor or nil
            until not cursor or count > 20
            test.eq(count, 7)

            -- Individual search fields (all canonical query fields).
            local by_from = assert(b.driver:search({ query = { from = "grace@example.test" }, folder_id = "INBOX", limit = 50 }))
            test.eq(#by_from.messages, 2)
            local by_to = assert(b.driver:search({ query = { to = "me@example.test" }, folder_id = "INBOX", limit = 50 }))
            test.eq(#by_to.messages, 7)
            local by_subj = assert(b.driver:search({ query = { subject = "spring" }, folder_id = "INBOX", limit = 50 }))
            test.eq(#by_subj.messages, 2)
            -- body-only search is honestly refused naming field="body" (Gmail has no body-only operator).
            local by_body, body_err = b.driver:search({ query = { body = "number" }, folder_id = "INBOX", limit = 50 })
            test.is_nil(by_body)
            test.not_nil(body_err)
            test.eq(body_err:details().code, "unsupported_query")
            test.eq(body_err:details().field, "body")
            local by_text = assert(b.driver:search({ query = { text = "Budget" }, folder_id = "INBOX", limit = 50 }))
            test.eq(#by_text.messages, 2)
            local by_since = assert(b.driver:search({ query = { since = "2026-03-06T00:00:00Z" }, folder_id = "INBOX", limit = 50 }))
            test.eq(#by_since.messages, 2)
            local by_before = assert(b.driver:search({ query = { before = "2026-03-02T00:00:00Z" }, folder_id = "INBOX", limit = 50 }))
            test.eq(#by_before.messages, 1)
            local by_unread = assert(b.driver:search({ query = { unread = true }, folder_id = "INBOX", limit = 50 }))
            test.eq(#by_unread.messages, 2)
            local by_flagged = assert(b.driver:search({ query = { flagged = true }, folder_id = "INBOX", limit = 50 }))
            test.eq(#by_flagged.messages, 1)
            local by_att = assert(b.driver:search({ query = { has_attachments = true }, folder_id = "INBOX", limit = 50 }))
            test.eq(#by_att.messages, 1)
            -- Both opaque Gmail label ID ("Label_finance") and display name ("Work/Finance") filter via labelIds!
            local by_label_id = assert(b.driver:search({ query = { label = "Label_finance" }, folder_id = "INBOX", limit = 50 }))
            test.eq(#by_label_id.messages, 1)
            test.eq(by_label_id.messages[1].id, "gm-1")
            local by_label_name = assert(b.driver:search({ query = { label = "Work/Finance" }, folder_id = "INBOX", limit = 50 }))
            test.eq(#by_label_name.messages, 1)
            test.eq(by_label_name.messages[1].id, "gm-1")
            local by_rfc = assert(b.driver:search({ query = { rfc_message_id = "sample-1@example.test" }, folder_id = "INBOX", limit = 50 }))
            test.eq(#by_rfc.messages, 1)

            -- Unknown query field, control characters, and wrong query field types refused cleanly.
            local bad_f, bad_ferr = b.driver:search({ query = { bogus = "x" }, limit = 10 })
            test.is_nil(bad_f)
            test.not_nil(bad_ferr)
            test.eq(bad_ferr:details().code, "unsupported_query")
            test.eq(bad_ferr:details().field, "bogus")

            local bad_ctl, bad_cerr = b.driver:search({ query = { from = "a@b.c\r\nBcc: evil" }, limit = 10 })
            test.is_nil(bad_ctl)
            test.not_nil(bad_cerr)
            test.eq(bad_cerr:details().code, "unsupported_query")

            for _, bad_case in ipairs({
                { query = { from = 123 }, field = "from" },
                { query = { unread = "true" }, field = "unread" },
                { query = { flagged = 1 }, field = "flagged" },
                { query = { has_attachments = "yes" }, field = "has_attachments" },
            }) do
                local br, berr = b.driver:search({ query = bad_case.query, limit = 10 })
                test.is_nil(br)
                test.not_nil(berr)
                test.is_true(errors.is(berr, errors.INVALID))
                test.eq(berr:details().code, "unsupported_query")
                test.eq(berr:details().field, bad_case.field)
            end
        end)

        test.it("preserves UTF-8, keeps unread untouched, strips HTML safely, truncates on UTF-8 boundaries, and reports partial failures", function()
            local b = make_gmail_backend()
            local res = assert(b.driver:get_messages({ ids = { "gm-3", "gm-missing" }, detail = "body", max_body_bytes = 65536 }))
            test.is_nil(reply_problem("get_messages", res))
            test.eq(#res.messages, 1)
            test.eq(res.messages[1].subject, "Привет, мир")
            test.eq(res.messages[1].text, "Текст письма")
            test.is_false(res.messages[1].truncated)
            test.is_false(res.messages[1].seen)
            test.is_true(res.messages[1].flagged)
            test.eq(res.messages[1].from.name, "Ada, Lovelace")
            test.eq(res.messages[1].from.address, "ada@example.test")
            test.eq(#res.failures, 1)
            test.eq(res.failures[1].id, "gm-missing")
            test.eq(res.failures[1].code, "not_found")

            -- UTF-8 safe truncation on multi-byte characters.
            local cut = assert(b.driver:get_messages({ ids = { "gm-5" }, detail = "body", max_body_bytes = 101 }))
            test.is_nil(reply_problem("get_messages", cut))
            test.is_true(cut.messages[1].truncated)
            test.is_true(#cut.messages[1].text <= 101)
            local ulen = utf8.len(cut.messages[1].text)
            test.not_nil(ulen)
            test.eq(LONG_TEXT:sub(1, #cut.messages[1].text), cut.messages[1].text)

            -- HTML-only message strips <script> and decodes entities; auto_reply & auth verdict parsed.
            local html_res = assert(b.driver:get_messages({ ids = { "gm-6", "gm-7" }, detail = "body", max_body_bytes = 65536 }))
            test.is_nil(reply_problem("get_messages", html_res))
            test.is_nil((html_res.messages[1].text:find("alert", 1, true)))
            test.is_true(html_res.messages[1].text:find("Hello & welcome", 1, true) ~= nil)
            test.eq(html_res.messages[2].kind, "auto_reply")
            test.eq(html_res.messages[2].auth, "pass")

            -- Summary detail returns empty text with truncated = false.
            local sum_res = assert(b.driver:get_messages({ ids = { "gm-5" }, detail = "summary", max_body_bytes = 0 }))
            test.is_nil(reply_problem("get_messages", sum_res))
            test.eq(sum_res.messages[1].text, "")
            test.is_false(sum_res.messages[1].truncated)

            -- Empty ids list returns empty messages/failures per contract schema.
            local empty_res, empty_err = b.driver:get_messages({ ids = {}, detail = "body", max_body_bytes = 1024 })
            test.is_nil(empty_err)
            test.is_nil(reply_problem("get_messages", empty_res))
            test.eq(#empty_res.messages, 0)
            test.eq(#empty_res.failures, 0)

            -- Invalid / path-traversal IDs in a mixed batch record per-item not_found failures
            -- WITHOUT aborting valid siblings or returning retryable UNAVAILABLE!
            local trav_res, trav_err = b.driver:get_messages({
                ids = { "gm-1", "../etc/passwd", "bad/id", "id?x=1" },
                detail = "body",
                max_body_bytes = 4096,
            })
            test.is_nil(trav_err)
            test.is_nil(reply_problem("get_messages", trav_res))
            test.eq(#trav_res.messages, 1)
            test.eq(trav_res.messages[1].id, "gm-1")
            test.eq(#trav_res.failures, 3)
            test.eq(trav_res.failures[1].id, "../etc/passwd")
            test.eq(trav_res.failures[1].code, "not_found")
            test.eq(trav_res.failures[2].id, "bad/id")
            test.eq(trav_res.failures[2].code, "not_found")
            test.eq(trav_res.failures[3].id, "id?x=1")
            test.eq(trav_res.failures[3].code, "not_found")

            -- Invalid / path-traversal IDs in get_thread and get_attachment fail non-retryably (NOT UNAVAILABLE).
            local bad_th, bad_th_err = b.driver:get_thread({ thread_id = "../evil", limit = 10 })
            test.is_nil(bad_th)
            test.not_nil(bad_th_err)
            test.is_true(errors.is(bad_th_err, errors.NOT_FOUND))
            test.is_true(bad_th_err:retryable() == false)
            test.eq(bad_th_err:details().code, "not_found")

            local bad_att1, bad_att1_err = b.driver:get_attachment({ message_id = "../evil", attachment_id = "att-1", max_bytes = 1024 })
            test.is_nil(bad_att1)
            test.is_true(errors.is(bad_att1_err, errors.NOT_FOUND))
            test.is_true(bad_att1_err:retryable() == false)

            local bad_att2, bad_att2_err = b.driver:get_attachment({ message_id = "gm-4", attachment_id = "att/../../x", max_bytes = 1024 })
            test.is_nil(bad_att2)
            test.is_true(errors.is(bad_att2_err, errors.NOT_FOUND))
            test.is_true(bad_att2_err:retryable() == false)

            -- Fixed-width 3-digit ms RFC3339 timestamps preserve exact sort order for same-second messages
            -- in BOTH search() (newest-first) and get_thread() (oldest-first), plus sub-second since/before filtering!
            local b_ms = make_gmail_backend()
            b_ms.deliver(make_gmail_msg(15, { thread = "th-ms", received_at = "2026-03-15T09:00:00Z", received_ms_offset = 0, subject = "SameSec" }))
            b_ms.deliver(make_gmail_msg(16, { thread = "th-ms", received_at = "2026-03-15T09:00:00Z", received_ms_offset = 500, subject = "SameSec" }))
            b_ms.deliver(make_gmail_msg(17, { thread = "th-ms", received_at = "2026-03-15T09:00:00Z", received_ms_offset = 700, subject = "SameSec" }))

            local ms_search = assert(b_ms.driver:search({ query = { subject = "SameSec" }, folder_id = "INBOX", limit = 10 }))
            test.eq(#ms_search.messages, 3)
            test.eq(ms_search.messages[1].received_at, "2026-03-15T09:00:00.700Z")
            test.eq(ms_search.messages[2].received_at, "2026-03-15T09:00:00.500Z")
            test.eq(ms_search.messages[3].received_at, "2026-03-15T09:00:00.000Z")

            local ms_thread = assert(b_ms.driver:get_thread({ thread_id = "th-ms", limit = 10 }))
            test.eq(#ms_thread.messages, 3)
            test.eq(ms_thread.messages[1].received_at, "2026-03-15T09:00:00.000Z")
            test.eq(ms_thread.messages[2].received_at, "2026-03-15T09:00:00.500Z")
            test.eq(ms_thread.messages[3].received_at, "2026-03-15T09:00:00.700Z")

            -- Sub-second search() since & before post-filtering.
            local ms_since = assert(b_ms.driver:search({
                query = { subject = "SameSec", since = "2026-03-15T09:00:00.500Z" },
                folder_id = "INBOX",
                limit = 10,
            }))
            test.eq(#ms_since.messages, 2)
            test.eq(ms_since.messages[1].id, "gm-17")
            test.eq(ms_since.messages[2].id, "gm-16")

            local ms_before = assert(b_ms.driver:search({
                query = { subject = "SameSec", since = "2026-03-15T09:00:00Z", before = "2026-03-15T09:00:00.500Z" },
                folder_id = "INBOX",
                limit = 10,
            }))
            test.eq(#ms_before.messages, 1)
            test.eq(ms_before.messages[1].id, "gm-15")
        end)

        test.it("orders threads oldest-first with pagination and enforces pre-download and post-decode attachment size caps", function()
            local b = make_gmail_backend()
            local t1 = assert(b.driver:get_thread({ thread_id = "th-budget", limit = 1 }))
            test.is_nil(reply_problem("get_thread", t1))
            test.eq(#t1.messages, 1)
            test.eq(t1.messages[1].rfc_message_id, "sample-1@example.test")
            test.is_true(t1.has_more)
            local t2 = assert(b.driver:get_thread({ thread_id = "th-budget", limit = 5, cursor = t1.next_cursor }))
            test.is_nil(reply_problem("get_thread", t2))
            test.eq(#t2.messages, 1)
            test.eq(t2.messages[1].rfc_message_id, "sample-2@example.test")
            test.is_false(t2.has_more)

            local msg = assert(b.driver:get_messages({ ids = { "gm-4" }, detail = "body", max_body_bytes = 65536 }))
            test.eq(#msg.messages[1].attachments, 1)
            local att_id = msg.messages[1].attachments[1].id

            -- Pre-download size cap rejects BEFORE calling get_attachment!
            local before_calls = b.get_att_downloads()
            local too_big, big_err = b.driver:get_attachment({ message_id = "gm-4", attachment_id = att_id, max_bytes = 5 })
            test.is_nil(too_big)
            test.not_nil(big_err)
            test.eq(big_err:details().code, "message_too_large")
            test.eq(b.get_att_downloads(), before_calls, "pre-download size check must prevent attachment download")

            -- Exact binary bytes within max_bytes.
            local att = assert(b.driver:get_attachment({ message_id = "gm-4", attachment_id = att_id, max_bytes = 1000 }))
            test.is_nil(reply_problem("get_attachment", att))
            test.eq(att.filename, "plan.pdf")
            test.eq(att.content_type, "application/pdf")
            test.eq(att.size, #PDF_BYTES)
            test.eq(att.content, PDF_BYTES)

            -- Missing attachment on a shallow message returns not_found after ONLY 1 summary fetch
            -- (no unnecessary 36 MiB full-body fallback!).
            local shallow_msg_calls = 0
            local shallow_gmail: { [string]: any } = {}
            for k, v in pairs(b.mock_gmail) do shallow_gmail[k] = v end
            shallow_gmail.get_message = function(conn: any, id: string, fmt: string?, fields: string?, ropts: any?)
                shallow_msg_calls = shallow_msg_calls + 1
                test.not_nil(fields, "missing attachment on shallow message must never fall back to fields=nil")
                return b.mock_gmail.get_message(conn, id, fmt, fields, ropts)
            end
            local shallow_drv = driver_lib.new({ component = b.make_comp(true), gmail = shallow_gmail, component_id = "gm-conn-1" })
            local miss, miss_err = shallow_drv:get_attachment({ message_id = "gm-4", attachment_id = "att-nope", max_bytes = 1000 })
            test.is_nil(miss)
            test.eq(miss_err:details().code, "not_found")
            test.eq(shallow_msg_calls, 1)

            -- Post-decode size cap when Gmail lies about declared part size (declared 1 byte, actual #PDF_BYTES).
            b.deliver(make_gmail_msg(18, { attached = true, att_declared_size = 1 }))
            local post_big, post_err = b.driver:get_attachment({ message_id = "gm-18", attachment_id = "att-18", max_bytes = 5 })
            test.is_nil(post_big)
            test.eq(post_err:details().code, "message_too_large")

            -- Corrupt base64url attachment rejected cleanly.
            b.deliver(make_gmail_msg(19, { attached = true, att_bad_b64 = true }))
            local bad_b64, b64_err = b.driver:get_attachment({ message_id = "gm-19", attachment_id = "att-19", max_bytes = 1000 })
            test.is_nil(bad_b64)
            test.eq(b64_err:details().code, "unavailable")

            -- Inline body.data attachment (no attachmentId) resolves consistently across search,
            -- get_messages(summary/body), and get_attachment even under strict Gmail fields projection.
            b.deliver(make_gmail_msg(26, { inline_attached = true, subject = "Inline note" }))
            local s_inl = assert(b.driver:search({ query = { rfc_message_id = "sample-26@example.test" }, folder_id = "INBOX", limit = 10 }))
            test.eq(#s_inl.messages, 1)
            test.is_true(s_inl.messages[1].has_attachments)
            local m_inl_sum = assert(b.driver:get_messages({ ids = { "gm-26" }, detail = "summary", max_body_bytes = 0 }))
            test.eq(#m_inl_sum.messages[1].attachments, 1)
            test.eq(m_inl_sum.messages[1].attachments[1].id, "inline:1")
            local m_inl_body = assert(b.driver:get_messages({ ids = { "gm-26" }, detail = "body", max_body_bytes = 4096 }))
            test.eq(#m_inl_body.messages[1].attachments, 1)
            test.eq(m_inl_body.messages[1].attachments[1].id, "inline:1")
            local att_inl, att_inl_err = b.driver:get_attachment({ message_id = "gm-26", attachment_id = "inline:1", max_bytes = 1000 })
            test.is_nil(att_inl_err)
            test.is_nil(reply_problem("get_attachment", att_inl))
            test.eq(att_inl.filename, "inline-note.txt")
            test.eq(att_inl.content, "inline-bytes-ok")

            -- Depth-4 nested MIME attachment resolves consistently across search, get_thread,
            -- get_messages(summary/body), and get_attachment under strict fields projection.
            b.deliver(make_gmail_msg(27, { deep_attached = true, thread = "th-deep", subject = "Deep MIME" }))
            local s_deep = assert(b.driver:search({ query = { rfc_message_id = "sample-27@example.test" }, folder_id = "INBOX", limit = 10 }))
            test.eq(#s_deep.messages, 1)
            test.is_true(s_deep.messages[1].has_attachments)
            local th_deep = assert(b.driver:get_thread({ thread_id = "th-deep", limit = 10 }))
            test.eq(#th_deep.messages, 1)
            test.is_true(th_deep.messages[1].has_attachments)
            local m_deep_sum = assert(b.driver:get_messages({ ids = { "gm-27" }, detail = "summary", max_body_bytes = 0 }))
            test.eq(#m_deep_sum.messages[1].attachments, 1)
            test.eq(m_deep_sum.messages[1].attachments[1].id, "att-deep-27")
            local att_deep, att_deep_err = b.driver:get_attachment({ message_id = "gm-27", attachment_id = "att-deep-27", max_bytes = 1000 })
            test.is_nil(att_deep_err)
            test.is_nil(reply_problem("get_attachment", att_deep))
            test.eq(att_deep.filename, "deep-plan.pdf")
            test.eq(att_deep.content, PDF_BYTES)

            -- When Gmail omits part.body.size and http_client rejects response exceeding max_response_body,
            -- get_attachment maps the transport error cleanly to message_too_large (not unavailable).
            b.deliver(make_gmail_msg(28, { attached = true, att_omit_size = true }))
            local cap_gmail: { [string]: any } = {}
            for k, v in pairs(b.mock_gmail) do cap_gmail[k] = v end
            cap_gmail.get_attachment = function()
                return nil, errors.new({
                    kind = errors.UNAVAILABLE,
                    message = "Google GET request failed: response body exceeds maximum allowed size",
                    retryable = true,
                })
            end
            local cap_drv = driver_lib.new({ component = b.make_comp(true), gmail = cap_gmail, component_id = "gm-conn-1" })
            local cap_res, cap_err = cap_drv:get_attachment({ message_id = "gm-28", attachment_id = "att-28", max_bytes = 1024 })
            test.is_nil(cap_res)
            test.not_nil(cap_err)
            test.is_true(errors.is(cap_err, errors.INVALID))
            test.eq(cap_err:details().code, "message_too_large")

            -- get_attachment on an attachmentId-backed part of a >10 MiB full message uses SUMMARY_FIELDS
            -- and succeeds without ever requesting fields=nil!
            local big_msg_gmail: { [string]: any } = {}
            for k, v in pairs(b.mock_gmail) do big_msg_gmail[k] = v end
            big_msg_gmail.get_message = function(conn: any, id: string, fmt: string?, fields: string?, ropts: any?)
                if fields == nil then
                    return nil, errors.new({
                        kind = errors.UNAVAILABLE,
                        message = "Google GET request failed: response body exceeds maximum allowed size",
                        retryable = true,
                    })
                end
                return b.mock_gmail.get_message(conn, id, fmt, fields, ropts)
            end
            local big_msg_drv = driver_lib.new({ component = b.make_comp(true), gmail = big_msg_gmail, component_id = "gm-conn-1" })
            local big_att, big_att_err = big_msg_drv:get_attachment({ message_id = "gm-4", attachment_id = "att-4", max_bytes = 1000 })
            test.is_nil(big_att_err)
            test.eq(big_att.content, PDF_BYTES)

            -- Oversized inline attachment hitting response-size limit during full get_message maps to message_too_large.
            local big_inl, big_inl_err = big_msg_drv:get_attachment({ message_id = "gm-26", attachment_id = "inline:1", max_bytes = 1000 })
            test.is_nil(big_inl)
            test.not_nil(big_inl_err)
            test.is_true(errors.is(big_inl_err, errors.INVALID))
            test.eq(big_inl_err:details().code, "message_too_large")

            -- get_messages(detail="body") sets 36 MiB max_response_body and records message_too_large in failures if exceeded.
            local seen_body_cap: number? = nil
            local cap_msg_gmail: { [string]: any } = {}
            for k, v in pairs(b.mock_gmail) do cap_msg_gmail[k] = v end
            cap_msg_gmail.get_message = function(_conn: any, id: string, _fmt: string?, _fields: string?, ropts: any?)
                seen_body_cap = type(ropts) == "table" and ropts.max_response_body or nil
                if id == "gm-4" then
                    return nil, errors.new({
                        kind = errors.UNAVAILABLE,
                        message = "Google GET request failed: response body exceeds maximum allowed size",
                        retryable = true,
                    })
                end
                return b.mock_gmail.get_message(_conn, id, _fmt, _fields, ropts)
            end
            local cap_msg_drv = driver_lib.new({ component = b.make_comp(true), gmail = cap_msg_gmail, component_id = "gm-conn-1" })
            local cm_res = assert(cap_msg_drv:get_messages({ ids = { "gm-1", "gm-4" }, detail = "body", max_body_bytes = 4096 }))
            test.eq(seen_body_cap, 36 * 1024 * 1024)
            test.eq(#cm_res.messages, 1)
            test.eq(#cm_res.failures, 1)
            test.eq(cm_res.failures[1].id, "gm-4")
            test.eq(cm_res.failures[1].code, "message_too_large")
        end)

        test.it("supports historyId baseline, since scan, idempotent limit=1 incremental sync, updated/removed events, and 404 expiry recovery", function()
            local b = make_gmail_backend()

            -- Baseline without cursor or since lists 0 old mail.
            local base = assert(b.driver:changes({ folder_id = "INBOX", limit = 10 }))
            test.is_nil(reply_problem("changes", base))
            test.eq(#base.changes, 0)
            test.is_false(base.has_more)

            -- Without cursor, with since lists only mail >= since (including sub-second RFC3339 precision!).
            local since_page = assert(b.driver:changes({ folder_id = "INBOX", since = "2026-03-07T00:00:00Z", limit = 50 }))
            test.is_nil(reply_problem("changes", since_page))
            test.eq(#since_page.changes, 1)
            test.eq(since_page.changes[1].message.rfc_message_id, "sample-7@example.test")

            -- Sub-second RFC3339 since (09:00:00.500Z) MUST exclude sample-7 received at 09:00:00Z!
            local subsec_page = assert(b.driver:changes({ folder_id = "INBOX", since = "2026-03-07T09:00:00.500Z", limit = 50 }))
            test.is_nil(reply_problem("changes", subsec_page))
            test.eq(#subsec_page.changes, 0, "sub-second since must exclude earlier whole-second message")

            -- Multi-page since_scan continuation (limit=1 across 2 matching messages: sample-6 & sample-7).
            local ss1 = assert(b.driver:changes({ folder_id = "INBOX", since = "2026-03-06T00:00:00Z", limit = 1 }))
            test.is_nil(reply_problem("changes", ss1))
            test.eq(#ss1.changes, 1)
            test.is_true(ss1.has_more)
            local ss2 = assert(b.driver:changes({ folder_id = "INBOX", cursor = ss1.next_cursor, limit = 1 }))
            test.is_nil(reply_problem("changes", ss2))
            test.eq(#ss2.changes, 1)
            test.is_false(ss2.has_more)
            local ss_cur = assert(json.decode(assert(base64.decode(ss2.next_cursor))))
            test.is_nil(ss_cur.mode)
            test.eq(ss_cur.history_id, "100")

            -- Malformed history_id inside since_scan cursor fails closed.
            local bad_ss_cur = base64.encode(json.encode({ mode = "since_scan", folder_id = "INBOX", history_id = "bad-hid" }))
            local bad_ss_res, bad_ss_err = b.driver:changes({ folder_id = "INBOX", cursor = bad_ss_cur, limit = 10 })
            test.is_nil(bad_ss_res)
            test.not_nil(bad_ss_err)
            test.is_true(errors.is(bad_ss_err, errors.INVALID))
            test.eq(bad_ss_err:details().code, "unsupported_query")

            -- Deliver 3 new messages, page with limit=1 and prove strict cursor idempotency.
            b.deliver(make_gmail_msg(20, {}))
            b.deliver(make_gmail_msg(21, {}))
            b.deliver(make_gmail_msg(22, {}))

            local cur = base.next_cursor
            local collected: { string } = {}
            for _ = 1, 10 do
                local p = assert(b.driver:changes({ folder_id = "INBOX", cursor = cur, limit = 1 }))
                test.is_nil(reply_problem("changes", p))
                local p_again = assert(b.driver:changes({ folder_id = "INBOX", cursor = cur, limit = 1 }))
                test.eq(#p.changes, #p_again.changes)
                if #p.changes > 0 then
                    test.eq(p.changes[1].id, p_again.changes[1].id)
                    collected[#collected + 1] = p.changes[1].message.rfc_message_id
                end
                cur = p.next_cursor
                if not p.has_more then break end
            end
            table.sort(collected)
            test.eq(table.concat(collected, " "), "sample-20@example.test sample-21@example.test sample-22@example.test")

            local empty = assert(b.driver:changes({ folder_id = "INBOX", cursor = cur, limit = 10 }))
            test.eq(#empty.changes, 0)

            -- Updated & removed events.
            b.mark_updated("gm-20")
            b.remove_msg("gm-21")
            local mut = assert(b.driver:changes({ folder_id = "INBOX", cursor = empty.next_cursor, limit = 10 }))
            test.is_nil(reply_problem("changes", mut))
            test.eq(#mut.changes, 2)
            test.eq(mut.changes[1].kind, "updated")
            test.eq(mut.changes[1].id, "gm-20")
            test.eq(mut.changes[2].kind, "removed")
            test.eq(mut.changes[2].id, "gm-21")

            -- Cursor tied to wrong folder_id is rejected.
            local wrong_f, wrong_ferr = b.driver:changes({ folder_id = "SENT", cursor = mut.next_cursor, limit = 10 })
            test.is_nil(wrong_f)
            test.eq(wrong_ferr:details().code, "unsupported_query")

            -- Anchor historyId across multi-page iteration: mutating an already-returned message
            -- between Page 1 and Page 2 must NOT drop the concurrent mutation!
            local b_anc = make_gmail_backend()
            local anc_base = assert(b_anc.driver:changes({ folder_id = "INBOX", limit = 10 }))
            b_anc.deliver(make_gmail_msg(30, {})) -- historyId 101
            b_anc.deliver(make_gmail_msg(31, {})) -- historyId 102
            local anc_p1 = assert(b_anc.driver:changes({ folder_id = "INBOX", cursor = anc_base.next_cursor, limit = 1 }))
            test.is_nil(reply_problem("changes", anc_p1))
            test.eq(#anc_p1.changes, 1)
            test.eq(anc_p1.changes[1].id, "gm-30")
            test.eq(anc_p1.changes[1].kind, "added")
            test.is_true(anc_p1.has_more)

            -- Concurrent mutation of M1 (gm-30) at historyId 103 between Page 1 and Page 2.
            b_anc.remove_msg("gm-30") -- historyId 103

            local anc_p2 = assert(b_anc.driver:changes({ folder_id = "INBOX", cursor = anc_p1.next_cursor, limit = 1 }))
            test.is_nil(reply_problem("changes", anc_p2))
            test.eq(#anc_p2.changes, 1)
            test.eq(anc_p2.changes[1].id, "gm-31")
            test.eq(anc_p2.changes[1].kind, "added")
            test.is_false(anc_p2.has_more)
            local decoded_p2_cur = assert(json.decode(assert(base64.decode(anc_p2.next_cursor))))
            test.eq(decoded_p2_cur.history_id, "102", "final page must anchor next_cursor to page-1 historyId 102")

            -- Follow-up poll from Page 2's next_cursor MUST deliver gm-30's 103 removal event!
            local anc_p3 = assert(b_anc.driver:changes({ folder_id = "INBOX", cursor = anc_p2.next_cursor, limit = 10 }))
            test.is_nil(reply_problem("changes", anc_p3))
            test.eq(#anc_p3.changes, 1)
            test.eq(anc_p3.changes[1].id, "gm-30")
            test.eq(anc_p3.changes[1].kind, "removed")
            test.is_false(anc_p3.has_more)

            -- Malformed anchor_hid in cursor fails closed.
            local bad_anchor_cursor = base64.encode(json.encode({ history_id = "100", folder_id = "INBOX", anchor_hid = "not-a-number" }))
            local bad_anc_res, bad_anc_err = b_anc.driver:changes({ folder_id = "INBOX", cursor = bad_anchor_cursor, limit = 10 })
            test.is_nil(bad_anc_res)
            test.not_nil(bad_anc_err)
            test.is_true(errors.is(bad_anc_err, errors.INVALID))
            test.eq(bad_anc_err:details().code, "unsupported_query")

            -- Multi-page history.list nextPageToken + anchor_hid continuation (history_page_size = 1):
            -- Page 1 uses nextPageToken (not offset) and anchors at 102; concurrent mutation of gm-40 at 103
            -- is delivered on the follow-up poll from Page 2's anchored cursor!
            local b_pt = make_gmail_backend({ history_page_size = 1 })
            local pt_base = assert(b_pt.driver:changes({ folder_id = "INBOX", limit = 10 }))
            b_pt.deliver(make_gmail_msg(28, {})) -- hid 101
            b_pt.deliver(make_gmail_msg(29, {})) -- hid 102
            local pt_p1 = assert(b_pt.driver:changes({ folder_id = "INBOX", cursor = pt_base.next_cursor, limit = 10 }))
            test.is_nil(reply_problem("changes", pt_p1))
            test.eq(#pt_p1.changes, 1)
            test.eq(pt_p1.changes[1].id, "gm-28")
            test.is_true(pt_p1.has_more)
            local dec_pt1 = assert(json.decode(assert(base64.decode(pt_p1.next_cursor))))
            test.not_nil(dec_pt1.page_token, "history_page_size=1 must exercise nextPageToken cursor branch")
            test.eq(dec_pt1.anchor_hid, "102")

            b_pt.remove_msg("gm-28") -- hid 103 concurrent mutation

            local pt_p2 = assert(b_pt.driver:changes({ folder_id = "INBOX", cursor = pt_p1.next_cursor, limit = 10 }))
            test.is_nil(reply_problem("changes", pt_p2))
            test.eq(#pt_p2.changes, 1)
            test.eq(pt_p2.changes[1].id, "gm-29")
            test.is_true(pt_p2.has_more, "page 3 exists in history_log (103), skipped by anchor filter on next page")
            local pt_p3 = assert(b_pt.driver:changes({ folder_id = "INBOX", cursor = pt_p2.next_cursor, limit = 10 }))
            test.is_nil(reply_problem("changes", pt_p3))
            test.eq(#pt_p3.changes, 0)
            test.is_false(pt_p3.has_more)
            local dec_pt3 = assert(json.decode(assert(base64.decode(pt_p3.next_cursor))))
            test.eq(dec_pt3.history_id, "102")

            local pt_next = assert(b_pt.driver:changes({ folder_id = "INBOX", cursor = pt_p3.next_cursor, limit = 10 }))
            test.is_nil(reply_problem("changes", pt_next))
            test.eq(#pt_next.changes, 1)
            test.eq(pt_next.changes[1].id, "gm-28")
            test.eq(pt_next.changes[1].kind, "removed")

            -- Non-numeric historyId returned by Gmail /profile is rejected cleanly (never encoded into cursor).
            local bad_prof_gmail: { [string]: any } = {}
            for k, v in pairs(b.mock_gmail) do bad_prof_gmail[k] = v end
            bad_prof_gmail.get_profile = function()
                return { success = true, status_code = 200, data = { emailAddress = "me@example.test", historyId = "not-numeric" } }, nil
            end
            local bad_prof_drv = driver_lib.new({ component = b.make_comp(true), gmail = bad_prof_gmail, component_id = "gm-conn-1" })
            local bp_res, bp_err = bad_prof_drv:changes({ folder_id = "INBOX", limit = 10 })
            test.is_nil(bp_res)
            test.not_nil(bp_err)
            test.is_true(errors.is(bp_err, errors.INTERNAL))
            test.eq(bp_err:details().code, "unavailable")

            -- Simulate Gmail HTTP 404 expired historyId and verify gap recovery from since.
            b.expire_history()
            b.deliver(make_gmail_msg(25, {}))
            local recovered = assert(b.driver:changes({
                folder_id = "INBOX",
                cursor = mut.next_cursor,
                since = "2026-03-25T00:00:00Z",
                limit = 50,
            }))
            test.is_nil(reply_problem("changes", recovered))
            test.not_nil(recovered.gap)
            test.eq(recovered.gap.reason, "cursor_expired")
            test.eq(recovered.gap.since, "2026-03-25T00:00:00Z")
            local found_25 = false
            for _, ch in ipairs(recovered.changes) do
                if ch.kind == "added" and ch.message.rfc_message_id == "sample-25@example.test" then
                    found_25 = true
                end
            end
            test.is_true(found_25)
        end)

        test.it("hides unauthorized and foreign-provider connections as NOT_FOUND and fails closed on missing scopes or needs_reauth", function()
            local b = make_gmail_backend()
            for _, drv in ipairs({ b.stranger, b.foreign }) do
                for _, call_fn in ipairs({
                    function() return drv:describe({}) end,
                    function() return drv:list_folders({}) end,
                    function() return drv:search({ query = {}, limit = 5 }) end,
                    function() return drv:get_messages({ ids = { "gm-1" }, detail = "body", max_body_bytes = 1024 }) end,
                    function() return drv:get_thread({ thread_id = "th-budget", limit = 5 }) end,
                    function() return drv:get_attachment({ message_id = "gm-4", attachment_id = "att-4", max_bytes = 1024 }) end,
                    function() return drv:changes({ folder_id = "INBOX", limit = 5 }) end,
                }) do
                    local ans, err = call_fn()
                    test.is_nil(ans)
                    test.not_nil(err)
                    test.is_true(errors.is(err, errors.NOT_FOUND))
                    test.eq(err:details().code, "not_found")
                end
            end

            -- Missing, empty-string (""), and nil scopes_granted ALL fail closed with scope_missing!
            for _, scope_drv in ipairs({ b.no_scope, b.empty_scope, b.nil_scope }) do
                local ns_res, ns_err = scope_drv:describe({})
                test.is_nil(ns_res)
                test.not_nil(ns_err)
                test.is_true(errors.is(ns_err, errors.PERMISSION_DENIED))
                test.eq(ns_err:details().code, "scope_missing")
            end

            local ra_res, ra_err = b.reauth_driver:describe({})
            test.is_nil(ra_res)
            test.not_nil(ra_err)
            test.is_true(errors.is(ra_err, errors.PERMISSION_DENIED))
            test.eq(ra_err:details().code, "needs_reauth")

            -- Transient DB/infrastructure failures in validate_access and query MUST NOT be masked as NOT_FOUND.
            local va_db_drv = driver_lib.new({
                component = {
                    ACCESS = { READ = 1, WRITE = 2 },
                    validate_access = function()
                        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "database connection reset", retryable = true })
                    end,
                },
                gmail = b.mock_gmail,
                component_id = "gm-conn-1",
            })
            local va_res, va_err = va_db_drv:describe({})
            test.is_nil(va_res)
            test.not_nil(va_err)
            test.is_true(errors.is(va_err, errors.UNAVAILABLE))
            test.eq(va_err:details().code, "unavailable")

            local q_db_drv = driver_lib.new({
                component = {
                    ACCESS = { READ = 1, WRITE = 2 },
                    validate_access = function() return true, nil end,
                    query = function()
                        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "database timeout", retryable = true })
                    end,
                },
                gmail = b.mock_gmail,
                component_id = "gm-conn-1",
            })
            local q_res, q_err = q_db_drv:describe({})
            test.is_nil(q_res)
            test.not_nil(q_err)
            test.is_true(errors.is(q_err, errors.UNAVAILABLE))
            test.eq(q_err:details().code, "unavailable")
        end)

        test.it("dispatches live via contract.get(kickside.mailbox:driver) under least-privilege policies with ACL, foreign-provider, scope, 429, 5xx, 401, 403, and 404 history recovery", function()
            local impls, impl_err = contract.find_implementations("kickside.mailbox:driver")
            test.is_nil(impl_err)
            test.is_true(has_item(impls, "kickside.google.mailbox:driver"), "kickside.google.mailbox:driver must register under kickside.mailbox:driver")

            local owner = security.new_actor("mbx-owner-" .. uuid.v7(), {})
            local reader = security.new_actor("mbx-reader-" .. uuid.v7(), {})
            local stranger = security.new_actor("mbx-stranger-" .. uuid.v7(), {})
            local admin_scope = security.named_scope("wippy.security:process")

            local owner_caller = funcs.new():with_actor(owner):with_scope(admin_scope)

            -- Seed real Google OAuth connection with gmail.readonly and share READ to reader.
            local conn_id, seed_err = owner_caller:call("app.mailbox:seed_connection", {
                access_token = "mailbox-live-tok",
                scopes_granted = SCOPE_READONLY,
            })
            test.is_nil(seed_err, tostring(seed_err))
            test.not_nil(conn_id)

            local shared, share_err = owner_caller:call("app.mailbox:share_read", {
                component_id = conn_id,
                user_id = reader:id(),
            })
            test.is_nil(share_err, tostring(share_err))
            test.is_true(shared)

            -- Seed real foreign-provider connection (provider = microsoft) owned by owner.
            local foreign_id, f_err = owner_caller:call("app.mailbox:seed_foreign", {})
            test.is_nil(f_err, tostring(f_err))
            test.not_nil(foreign_id)

            -- Build TRUE least-privilege member scope from real platform module policies + kickside.google.security:module_access
            -- (ZERO wildcard kickside.google* policy, ZERO access to gated Google tools or client_secret).
            local lp_scope = assert(security.new_scope({
                assert(security.policy("kickside.google.security:module_access")),
                assert(security.policy("kickside.google.security:module_runtime")),
                assert(security.policy("kickside.component.security:module_access")),
                assert(security.policy("kickside.component.security:module_runtime")),
                assert(security.policy("kickside.oauth.security:module_access")),
                assert(security.policy("kickside.oauth.security:module_runtime")),
                assert(security.policy("kickside.connection.security:module_access")),
                assert(security.policy("kickside.connection.security:module_runtime")),
                assert(security.policy("app.mailbox:least_priv_runtime")),
                assert(security.policy("app.mailbox:least_priv_security_frame")),
                assert(security.policy("app.mailbox:least_priv_contract_methods")),
                assert(security.policy("app.mailbox:least_priv_db")),
            }))
            test.eq(lp_scope:evaluate(reader, "funcs.call", "kickside.google.traits:search_console_read_tool"), "undefined")
            test.eq(lp_scope:evaluate(reader, "registry.get", "kickside.google:client_secret"), "undefined")

            local cdef = assert(contract.get("kickside.mailbox:driver"))
            local function open_for(actor: any, cid: string): any
                return assert(cdef:with_actor(actor):with_scope(lp_scope):with_context({ component_id = cid }):open("kickside.google.mailbox:driver"))
            end

            -- 1. Authorized reader executes all 7 methods live through contract.get!
            local live = open_for(reader, conn_id)
            local desc, desc_err = live:describe({})
            test.is_nil(desc_err, tostring(desc_err))
            test.is_nil(reply_problem("describe", desc))
            test.eq(desc.account.address, "me@example.test")
            test.is_false(desc.capabilities.send)

            local folders, f_lerr = live:list_folders({})
            test.is_nil(f_lerr, tostring(f_lerr))
            test.is_nil(reply_problem("list_folders", folders))
            test.is_true(#folders.folders >= 5)

            local searched, s_lerr = live:search({ query = { from = "ada@example.test" }, folder_id = "INBOX", limit = 10 })
            test.is_nil(s_lerr, tostring(s_lerr))
            test.is_nil(reply_problem("search", searched))
            test.eq(#searched.messages, 1)
            test.eq(searched.messages[1].rfc_message_id, "live-1@example.test")

            local msgs, m_lerr = live:get_messages({ ids = { "gm-1" }, detail = "body", max_body_bytes = 4096 })
            test.is_nil(m_lerr, tostring(m_lerr))
            test.is_nil(reply_problem("get_messages", msgs))
            test.eq(msgs.messages[1].text, "The number is in the plan.")
            test.eq(msgs.messages[1].auth, "pass")

            local th, t_lerr = live:get_thread({ thread_id = "th-1", limit = 10 })
            test.is_nil(t_lerr, tostring(t_lerr))
            test.is_nil(reply_problem("get_thread", th))
            test.eq(#th.messages, 1)

            local att, a_lerr = live:get_attachment({ message_id = "gm-1", attachment_id = "att-live-1", max_bytes = 1024 })
            test.is_nil(a_lerr, tostring(a_lerr))
            test.is_nil(reply_problem("get_attachment", att))
            test.eq(att.content, PDF_BYTES)

            local ch_base, cb_lerr = live:changes({ folder_id = "INBOX", limit = 10 })
            test.is_nil(cb_lerr, tostring(cb_lerr))
            test.is_nil(reply_problem("changes", ch_base))
            test.eq(#ch_base.changes, 0)

            -- 2. Stranger without access is hidden as NOT_FOUND.
            local stranger_drv = open_for(stranger, conn_id)
            local st_res, st_err = stranger_drv:describe({})
            test.is_nil(st_res)
            test.not_nil(st_err)
            test.is_true(errors.is(st_err, errors.NOT_FOUND))
            test.eq(st_err:details().code, "not_found")

            -- 3. Foreign-provider connection (even owned by caller!) is hidden as NOT_FOUND.
            local foreign_drv = open_for(owner, foreign_id)
            local fg_res, fg_err = foreign_drv:describe({})
            test.is_nil(fg_res)
            test.not_nil(fg_err)
            test.is_true(errors.is(fg_err, errors.NOT_FOUND))
            test.eq(fg_err:details().code, "not_found")

            -- 4. Non-existent component_id is hidden as NOT_FOUND.
            local bogus_drv = open_for(owner, uuid.v4())
            local bg_res, bg_err = bogus_drv:describe({})
            test.is_nil(bg_res)
            test.is_true(errors.is(bg_err, errors.NOT_FOUND))
            test.eq(bg_err:details().code, "not_found")

            -- 5. Connection without Gmail scope fails closed with scope_missing (ZERO HTTP calls).
            local no_scope_id = assert(owner_caller:call("app.mailbox:seed_connection", {
                access_token = "should-never-hit-http",
                scopes_granted = "openid https://www.googleapis.com/auth/userinfo.email",
            }))
            local ns_res, ns_err = open_for(owner, no_scope_id):describe({})
            test.is_nil(ns_res)
            test.is_true(errors.is(ns_err, errors.PERMISSION_DENIED))
            test.eq(ns_err:details().code, "scope_missing")

            -- 6. HTTP 429 -> retryable rate_limited with retry_after_ms.
            local rl_id = assert(owner_caller:call("app.mailbox:seed_connection", {
                access_token = "mailbox-429-tok",
                scopes_granted = SCOPE_READONLY,
            }))
            local rl_res, rl_err = open_for(owner, rl_id):describe({})
            test.is_nil(rl_res)
            test.not_nil(rl_err)
            test.is_true(errors.is(rl_err, errors.RATE_LIMITED))
            test.is_true(rl_err:retryable() == true)
            test.eq(rl_err:details().code, "rate_limited")
            test.eq(rl_err:details().retry_after_ms, 3000)

            -- 7. HTTP 503 -> retryable unavailable with raw 5xx HTML body AND Bearer token completely scrubbed.
            local err5_id = assert(owner_caller:call("app.mailbox:seed_connection", {
                access_token = "mailbox-500-tok",
                scopes_granted = SCOPE_READONLY,
            }))
            local e5_res, e5_err = open_for(owner, err5_id):describe({})
            test.is_nil(e5_res)
            test.not_nil(e5_err)
            test.is_true(errors.is(e5_err, errors.UNAVAILABLE))
            test.is_true(e5_err:retryable() == true)
            test.eq(e5_err:details().code, "unavailable")
            local e5_text = tostring(e5_err)
            test.is_nil((e5_text:find("mailbox-500-tok", 1, true)), "5xx error must never leak Bearer token")
            test.is_nil((e5_text:find("secret-stack-trace", 1, true)), "5xx error must never echo raw 5xx body")

            -- 8. Connection needs_reauth -> needs_reauth; HTTP 401 (after retry) -> needs_reauth;
            --    HTTP 403 insufficientPermissions -> scope_missing; HTTP 403 other -> denied_by_provider.
            local reauth_id = assert(owner_caller:call("app.mailbox:seed_connection", {
                access_token = "mailbox-401-tok",
                scopes_granted = SCOPE_READONLY,
                connection_state = "needs_reauth",
            }))
            local _, reauth_err = open_for(owner, reauth_id):describe({})
            test.is_true(errors.is(reauth_err, errors.PERMISSION_DENIED))
            test.eq(reauth_err:details().code, "needs_reauth")

            -- Direct HTTP 401 (second-attempt rejection) maps cleanly to needs_reauth.
            local d401 = driver_lib.new({
                component = {
                    ACCESS = { READ = 1, WRITE = 2 },
                    validate_access = function() return true, nil end,
                    query = function() return { { component_id = "c401", meta = { provider = "google" } } }, nil end,
                    open = function() return { component_id = "c401" }, nil end,
                },
                gmail = {
                    get_profile = function()
                        return { success = false, status_code = 401, error = "Invalid Credentials" }, nil
                    end,
                },
                component_id = "c401",
            })
            local _, e401_err = d401:describe({})
            test.is_true(errors.is(e401_err, errors.PERMISSION_DENIED))
            test.eq(e401_err:details().code, "needs_reauth")

            local e403s_id = assert(owner_caller:call("app.mailbox:seed_connection", { access_token = "mailbox-403-scope-tok", scopes_granted = SCOPE_READONLY }))
            local _, e403s_err = open_for(owner, e403s_id):describe({})
            test.eq(e403s_err:details().code, "scope_missing")

            local e403d_id = assert(owner_caller:call("app.mailbox:seed_connection", { access_token = "mailbox-403-denied-tok", scopes_granted = SCOPE_READONLY }))
            local _, e403d_err = open_for(owner, e403d_id):describe({})
            test.eq(e403d_err:details().code, "denied_by_provider")

            -- 9. Live HTTP 404 expired historyId recovery via contract.get!
            local exp_id = assert(owner_caller:call("app.mailbox:seed_connection", {
                access_token = "mailbox-expired-history-tok",
                scopes_granted = SCOPE_READONLY,
            }))
            local stale_cursor = base64.encode(json.encode({ history_id = "10", folder_id = "INBOX" }))
            local rec, rec_err = open_for(owner, exp_id):changes({
                folder_id = "INBOX",
                cursor = stale_cursor,
                since = "2026-03-01T00:00:00Z",
                limit = 10,
            })
            test.is_nil(rec_err, tostring(rec_err))
            test.is_nil(reply_problem("changes", rec))
            test.not_nil(rec.gap)
            test.eq(rec.gap.reason, "cursor_expired")
            test.eq(#rec.changes, 1)
            test.eq(rec.changes[1].message.rfc_message_id, "live-1@example.test")
        end)

        test.it("enforces exact-ID security policies with zero wildcards, service-only egress policies on mailbox functions, and ships docs guide without GFM pipe tables", function()
            local mod_access = assert(registry.get("kickside.google.security:module_access"))
            local mod_runtime = assert(registry.get("kickside.google.security:module_runtime"))
            for _, pol in ipairs({ mod_access, mod_runtime }) do
                for _, res in ipairs(pol.data.policy.resources) do
                    test.is_nil((tostring(res):find("*", 1, true)), "policy must not contain wildcard resource: " .. tostring(res))
                    test.is_true(res ~= "kickside.google:client_secret", "client_secret must not be granted by module policy")
                    test.is_true(res ~= "kickside.google.traits:search_console_read_tool", "search_console_read_tool must remain gated")
                    test.is_true(res ~= "kickside.google.traits:sheets_import_tool", "sheets_import_tool must remain gated")
                end
            end

            local includes = mod_access.meta and mod_access.meta.includes or {}
            test.is_false(has_item(includes, "kickside.google.security:deny_private_http"))
            test.is_false(has_item(includes, "kickside.google.security:deny_plain_http"))

            for _, pol_id in ipairs({
                "kickside.google.security:deny_private_http",
                "kickside.google.security:deny_plain_http",
            }) do
                local pe = assert(registry.get(pol_id), "missing " .. pol_id)
                test.is_true(pe.meta.private == true, pol_id .. " must be private")
                test.is_true(pe.meta.service_only == true, pol_id .. " must be service_only")
            end

            for _, fn_id in ipairs({
                "kickside.google.mailbox:describe",
                "kickside.google.mailbox:list_folders",
                "kickside.google.mailbox:search",
                "kickside.google.mailbox:get_messages",
                "kickside.google.mailbox:get_thread",
                "kickside.google.mailbox:get_attachment",
                "kickside.google.mailbox:changes",
            }) do
                local entry = assert(registry.get(fn_id), "missing " .. fn_id)
                local pols = entry.data and entry.data.security and entry.data.security.policies or {}
                test.is_true(has_item(pols, "kickside.google.security:deny_private_http"), fn_id .. " missing deny_private_http")
                test.is_true(has_item(pols, "kickside.google.security:deny_plain_http"), fn_id .. " missing deny_plain_http")
            end

            local doc = assert(registry.get("kickside.google.docs:guide"))
            test.eq(doc.meta.type, "wippy.documentation.page")
            test.eq(doc.data.path, "connectors/google/guide.md")
            test.eq(doc.data.document_kind, "guide")
            test.eq(doc.data.status, "stable")
            test.is_true(type(doc.data.content) == "string" and #(doc.data.content :: string) > 400)
            test.is_nil(((doc.data.content :: string):find("\n|%-", 1, false)), "guide must not contain GFM pipe tables")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return {
    run = function(options) return run_cases(options) end,
    seed_connection = seed_connection,
    seed_foreign = seed_foreign,
    share_read = share_read,
}
