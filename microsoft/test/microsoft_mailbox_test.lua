-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Exercises every kickside.mailbox:driver contract case (matching driver_suite.lua)
-- against an in-memory mock Microsoft Graph v1.0 mailbox backend.
local base64 = require("base64")
local json = require("json")
local test = require("test")
local driver_lib = require("driver")

local PDF_BYTES = "%PDF-1.4\n\0\1\2\255\254 end"
local LONG_TEXT = string.rep("Grüße ", 200)

local function make_sample(num: integer, opts: { from: string?, subject: string?, text: string?, seen: boolean?, in_reply_to: string?, attached: boolean?, thread: string? })
    local id = "msg-" .. tostring(num)
    local rfc_id = "sample-" .. tostring(num) .. "@example.test"
    local received = string.format("2026-03-%02dT09:00:00Z", num)
    local headers = {}
    if opts.in_reply_to then
        headers[1] = { name = "In-Reply-To", value = opts.in_reply_to }
    end
    local attachments = {}
    if opts.attached then
        attachments[1] = {
            ["@odata.type"] = "#microsoft.graph.fileAttachment",
            id = "att-" .. tostring(num),
            name = "plan.pdf",
            contentType = "application/pdf",
            size = #PDF_BYTES,
            isInline = false,
            contentBytes = base64.encode(PDF_BYTES),
        }
    end
    return {
        id = id,
        conversationId = opts.thread or ("conv-" .. tostring(num)),
        internetMessageId = rfc_id,
        parentFolderId = "fld-inbox",
        subject = opts.subject or ("Note " .. tostring(num)),
        bodyPreview = (opts.text or ("Plain text " .. tostring(num))):sub(1, 80),
        body = { contentType = "text", content = opts.text or ("Plain text " .. tostring(num)) },
        from = { emailAddress = { address = opts.from or "ada@example.test", name = "Ada" } },
        toRecipients = { { emailAddress = { address = "me@example.test" } } },
        ccRecipients = {},
        bccRecipients = {},
        replyTo = {},
        receivedDateTime = received,
        isRead = opts.seen ~= false,
        isDraft = false,
        flag = { flagStatus = "notFlagged" },
        hasAttachments = opts.attached == true,
        internetMessageHeaders = headers,
        _attachments = attachments,
    }
end

local function make_backend()
    local messages = {
        make_sample(1, { subject = "Budget for spring", text = "The number is in the plan.", thread = "conv-budget" }),
        make_sample(2, { from = "grace@example.test", subject = "Re: Budget for spring", in_reply_to = "sample-1@example.test", thread = "conv-budget" }),
        make_sample(3, { seen = false, subject = "Привет, мир", text = "Текст письма" }),
        make_sample(4, { attached = true, subject = "The plan" }),
        make_sample(5, { seen = false, text = LONG_TEXT }),
        make_sample(6, { from = "grace@example.test" }),
        make_sample(7, {}),
    }
    local gen = 1
    local valid_delta_tokens: { [string]: integer } = {}
    local function deliver(sample_msg)
        messages[#messages + 1] = sample_msg
    end
    local function lose_position()
        gen = gen + 1
    end

    local function url_decode(s: string): string
        return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16) :: integer) end))
    end
    local function parse_query(qstr: string): { [string]: string }
        local out: { [string]: string } = {}
        for pair in qstr:gmatch("[^&]+") do
            local k, v = pair:match("^([^=]+)=(.*)$")
            if k and v then out[url_decode(k)] = url_decode(v) end
        end
        return out
    end
    local function filter_msgs(list, filter: string?, search: string?)
        local out = {}
        for _, m in ipairs(list) do
            local ok = true
            if filter and filter ~= "" then
                local from_eq = filter:match("from/emailAddress/address eq '([^']+)'")
                if from_eq and m.from.emailAddress.address ~= from_eq then ok = false end
                local subj_sub = filter:match("contains%(subject,'([^']+)'%)")
                if subj_sub and not m.subject:lower():find(subj_sub:lower(), 1, true) then ok = false end
                local since_v = filter:match("receivedDateTime ge (%S+)")
                if since_v and m.receivedDateTime < since_v then ok = false end
                local before_v = filter:match("receivedDateTime lt (%S+)")
                if before_v and m.receivedDateTime >= before_v then ok = false end
                if filter:find("isRead eq false", 1, true) and m.isRead then ok = false end
                if filter:find("hasAttachments eq true", 1, true) and not m.hasAttachments then ok = false end
                local rfc_eq = filter:match("internetMessageId eq '([^']+)'")
                if rfc_eq and m.internetMessageId ~= rfc_eq then ok = false end
                local conv_eq = filter:match("conversationId eq '([^']+)'")
                if conv_eq and m.conversationId ~= conv_eq then ok = false end
            end
            if ok and search and search ~= "" then
                local term = search:gsub('^"', ""):gsub('"$', ""):gsub("^body:", ""):lower()
                if not m.body.content:lower():find(term, 1, true) and not m.subject:lower():find(term, 1, true) then
                    ok = false
                end
            end
            if ok then out[#out + 1] = m end
        end
        return out
    end
    local function find_msg(id: string)
        for _, m in ipairs(messages) do
            if m.id == id then return m end
        end
        return nil
    end

    local http = {
        request = function(method: string, url: string, opts)
            test.eq(method, "GET")
            test.eq(opts.headers.Authorization, "Bearer graph-mbx-tok")
            local path, qstr = url:match("^https://graph%.microsoft%.com/v1%.0([^?]+)%??(.*)$")
            local q = parse_query(qstr or "")

            if path == "/me" then
                return { status_code = 200, body = json.encode({ id = "u1", mail = "me@example.test", displayName = "Me" }) }
            end
            if path == "/me/mailFolders" then
                return {
                    status_code = 200,
                    body = json.encode({
                        value = {
                            { id = "fld-inbox", displayName = "Inbox", totalItemCount = #messages, unreadItemCount = 2 },
                            { id = "fld-sent", displayName = "Sent Items", totalItemCount = 0, unreadItemCount = 0 },
                            { id = "fld-drafts", displayName = "Drafts", totalItemCount = 0, unreadItemCount = 0 },
                            { id = "fld-trash", displayName = "Deleted Items", totalItemCount = 0, unreadItemCount = 0 },
                        },
                    }),
                }
            end
            if path and path:match("/messages/delta$") then
                local tok_gen = tonumber(q.deltaGen)
                if q.deltaGen and (not tok_gen or tok_gen ~= gen) then
                    return { status_code = 410, body = json.encode({ error = { code = "SyncStateNotFound", message = "expired" } }) }
                end
                local start_idx = tonumber(q.startIdx) or (#messages + 1)
                local top = tonumber(q["$top"]) or 50
                if not q.deltaGen then
                    local delta_url = "https://graph.microsoft.com/v1.0" .. path .. "?deltaGen=" .. tostring(gen) .. "&startIdx=" .. tostring(#messages + 1) .. "&$top=" .. tostring(top)
                    valid_delta_tokens[delta_url] = #messages
                    local vals = {}
                    for i = 1, #messages do vals[#vals + 1] = messages[i] end
                    return { status_code = 200, body = json.encode({ value = vals, ["@odata.deltaLink"] = delta_url }) }
                end
                local vals = {}
                local last_i = start_idx - 1
                for i = start_idx, math.min(#messages, start_idx + top - 1) do
                    vals[#vals + 1] = messages[i]
                    last_i = i
                end
                local has_more = last_i < #messages
                local next_url = "https://graph.microsoft.com/v1.0" .. path .. "?deltaGen=" .. tostring(gen) .. "&startIdx=" .. tostring(last_i + 1) .. "&$top=" .. tostring(top)
                local resp: { [string]: unknown } = { value = vals }
                if has_more then
                    resp["@odata.nextLink"] = next_url
                else
                    resp["@odata.deltaLink"] = next_url
                end
                return { status_code = 200, body = json.encode(resp) }
            end
            if path == "/me/messages" or (path and path:match("^/me/mailFolders/[^/]+/messages$")) then
                local filtered = filter_msgs(messages, q["$filter"], q["$search"])
                local order = q["$orderby"] or "receivedDateTime desc"
                table.sort(filtered, function(a, b)
                    if order:find("asc", 1, true) then return a.receivedDateTime < b.receivedDateTime end
                    return a.receivedDateTime > b.receivedDateTime
                end)
                local top = tonumber(q["$top"]) or 50
                local skip = tonumber(q["$skip"]) or 0
                local page = {}
                for i = skip + 1, math.min(#filtered, skip + top) do
                    page[#page + 1] = filtered[i]
                end
                local resp: { [string]: unknown } = { value = page }
                if skip + top < #filtered then
                    local next_q = "$top=" .. tostring(top) .. "&$skip=" .. tostring(skip + top)
                    if q["$filter"] then next_q = next_q .. "&$filter=" .. q["$filter"] end
                    resp["@odata.nextLink"] = "https://graph.microsoft.com/v1.0" .. path .. "?" .. next_q
                end
                return { status_code = 200, body = json.encode(resp) }
            end
            local att_mid: string? = nil
            local att_id: string? = nil
            if path then
                att_mid, att_id = path:match("^/me/messages/([^/]+)/attachments/([^/]+)$")
            end
            if att_mid and att_id then
                local m = find_msg(att_mid)
                if m then
                    for _, a in ipairs(m._attachments) do
                        if a.id == att_id then return { status_code = 200, body = json.encode(a) } end
                    end
                end
                return { status_code = 404, body = json.encode({ error = { code = "ErrorItemNotFound", message = "missing attachment" } }) }
            end
            local list_att_mid = path and path:match("^/me/messages/([^/]+)/attachments$")
            if list_att_mid then
                local m = find_msg(list_att_mid)
                if not m then return { status_code = 404, body = json.encode({ error = { code = "ErrorItemNotFound", message = "missing" } }) } end
                local meta = {}
                for _, a in ipairs(m._attachments) do
                    meta[#meta + 1] = {
                        ["@odata.type"] = a["@odata.type"],
                        id = a.id, name = a.name, contentType = a.contentType, size = a.size, isInline = a.isInline,
                    }
                end
                return { status_code = 200, body = json.encode({ value = meta }) }
            end
            local mid = path and path:match("^/me/messages/([^/]+)$")
            if mid then
                local m = find_msg(mid)
                if not m then return { status_code = 404, body = json.encode({ error = { code = "ErrorItemNotFound", message = "missing" } }) } end
                return { status_code = 200, body = json.encode(m) }
            end
            return { status_code = 404, body = json.encode({ error = { code = "ErrorItemNotFound", message = "unknown path " .. tostring(path) } }) }
        end,
    }
    local function comp(allowed: boolean)
        return {
            ACCESS = { READ = 1, WRITE = 2 },
            get_runtime_context = function()
                if not allowed then return nil, "forbidden" end
                return { component_id = "mbx-1", access_token = "graph-mbx-tok" }, nil
            end,
        }
    end
    return {
        driver = driver_lib.new({ component = comp(true), http = http, component_id = "mbx-1" }),
        stranger = driver_lib.new({ component = comp(false), http = http, component_id = "mbx-1" }),
        deliver = deliver,
        lose_position = lose_position,
    }
end

local function define_tests()
    test.describe("Microsoft 365 kickside.mailbox:driver contract", function()
        test.it("passes describe, list_folders, pagination, search filters, and unsupported label refusal", function()
            local b = make_backend()
            local about, derr = b.driver:describe({})
            test.is_nil(derr)
            test.eq(about.account.address, "me@example.test")
            test.eq(about.capabilities.threads, "native")
            test.is_true(about.limits.page_max <= 100)

            local fl, ferr = b.driver:list_folders({})
            test.is_nil(ferr)
            local inboxes = 0
            for _, f in ipairs(fl.folders) do
                if f.role == "inbox" then inboxes = inboxes + 1 end
            end
            test.eq(inboxes, 1)

            -- Pagination newest-first, each message once.
            local seen, count, cursor, last = {}, 0, nil, nil
            repeat
                local page, serr = b.driver:search({ query = {}, folder_id = "fld-inbox", limit = 3, cursor = cursor })
                test.is_nil(serr)
                test.is_true(#page.messages <= 3)
                for _, m in ipairs(page.messages) do
                    test.is_nil(seen[m.id])
                    test.is_true(last == nil or m.received_at <= last)
                    seen[m.id], last, count = true, m.received_at, count + 1
                end
                cursor = page.has_more and page.next_cursor or nil
            until not cursor or count > 20
            test.eq(count, 7)

            -- Individual search fields.
            local by_from = assert(b.driver:search({ query = { from = "grace@example.test" }, folder_id = "fld-inbox", limit = 50 }))
            test.eq(#by_from.messages, 2)
            local by_subj = assert(b.driver:search({ query = { subject = "spring" }, folder_id = "fld-inbox", limit = 50 }))
            test.eq(#by_subj.messages, 2)
            local by_body = assert(b.driver:search({ query = { body = "number" }, folder_id = "fld-inbox", limit = 50 }))
            test.eq(#by_body.messages, 1)
            local by_unread = assert(b.driver:search({ query = { unread = true }, folder_id = "fld-inbox", limit = 50 }))
            test.eq(#by_unread.messages, 2)
            local by_att = assert(b.driver:search({ query = { has_attachments = true }, folder_id = "fld-inbox", limit = 50 }))
            test.eq(#by_att.messages, 1)

            -- Unsupported label filter refused cleanly naming the field.
            local bad, berr = b.driver:search({ query = { label = "important" }, folder_id = "fld-inbox", limit = 50 })
            test.is_nil(bad)
            test.not_nil(berr)
            test.eq(berr:details().code, "unsupported_query")
            test.eq(berr:details().field, "label")
        end)

        test.it("preserves UTF-8, keeps unread, truncates cleanly on char boundaries, and reports missing IDs", function()
            local b = make_backend()
            local res = assert(b.driver:get_messages({ ids = { "msg-3", "msg-missing" }, detail = "body", max_body_bytes = 65536 }))
            test.eq(#res.messages, 1)
            test.eq(res.messages[1].subject, "Привет, мир")
            test.eq(res.messages[1].text, "Текст письма")
            test.is_false(res.messages[1].truncated)
            test.is_false(res.messages[1].seen)
            test.eq(#res.failures, 1)
            test.eq(res.failures[1].id, "msg-missing")
            test.eq(res.failures[1].code, "not_found")

            local cut = assert(b.driver:get_messages({ ids = { "msg-5" }, detail = "body", max_body_bytes = 101 }))
            test.is_true(cut.messages[1].truncated)
            test.is_true(#cut.messages[1].text <= 101)
            local ulen = utf8.len(cut.messages[1].text)
            test.not_nil(ulen)
            test.eq(LONG_TEXT:sub(1, #cut.messages[1].text), cut.messages[1].text)
        end)

        test.it("lists threads oldest-first and returns exact attachment bytes within max_bytes", function()
            local b = make_backend()
            local thread = assert(b.driver:get_thread({ thread_id = "conv-budget", limit = 50 }))
            test.eq(#thread.messages, 2)
            test.eq(thread.messages[1].rfc_message_id, "sample-1@example.test")

            local msg = assert(b.driver:get_messages({ ids = { "msg-4" }, detail = "body", max_body_bytes = 65536 }))
            test.eq(#msg.messages[1].attachments, 1)
            local att_id = msg.messages[1].attachments[1].id
            local att = assert(b.driver:get_attachment({ message_id = "msg-4", attachment_id = att_id, max_bytes = 1000 }))
            test.eq(att.filename, "plan.pdf")
            test.eq(att.size, #PDF_BYTES)
            test.eq(att.content, PDF_BYTES)

            local too_big, big_err = b.driver:get_attachment({ message_id = "msg-4", attachment_id = att_id, max_bytes = 5 })
            test.is_nil(too_big)
            test.eq(big_err:details().code, "message_too_large")

            local miss, miss_err = b.driver:get_attachment({ message_id = "msg-4", attachment_id = "att-nope", max_bytes = 1000 })
            test.is_nil(miss)
            test.eq(miss_err:details().code, "not_found")
        end)

        test.it("handles baseline, since, idempotent delta paging, 410 gap recovery, and stranger denial", function()
            local b = make_backend()
            local base = assert(b.driver:changes({ folder_id = "fld-inbox", limit = 1 }))
            test.eq(#base.changes, 0)

            local since = assert(b.driver:changes({ folder_id = "fld-inbox", since = "2026-03-07T00:00:00Z", limit = 50 }))
            test.eq(#since.changes, 1)
            test.eq(since.changes[1].message.rfc_message_id, "sample-7@example.test")

            b.deliver(make_sample(20, {}))
            b.deliver(make_sample(21, {}))
            local p1 = assert(b.driver:changes({ folder_id = "fld-inbox", cursor = base.next_cursor, limit = 1 }))
            local p1_again = assert(b.driver:changes({ folder_id = "fld-inbox", cursor = base.next_cursor, limit = 1 }))
            test.eq(p1.changes[1].id, p1_again.changes[1].id)
            test.is_true(p1.has_more)
            local p2 = assert(b.driver:changes({ folder_id = "fld-inbox", cursor = p1.next_cursor, limit = 1 }))
            test.eq(#p2.changes, 1)
            test.is_false(p2.has_more)
            local empty = assert(b.driver:changes({ folder_id = "fld-inbox", cursor = p2.next_cursor, limit = 10 }))
            test.eq(#empty.changes, 0)

            -- Simulate expired delta token (HTTP 410).
            b.lose_position()
            local gap_page = assert(b.driver:changes({ folder_id = "fld-inbox", cursor = empty.next_cursor, since = "2026-03-20T00:00:00Z", limit = 50 }))
            test.not_nil(gap_page.gap)
            test.eq(gap_page.gap.reason, "cursor_expired")

            -- Stranger without access is refused on every entry point.
            for _, fn in ipairs({
                function() return b.stranger:describe({}) end,
                function() return b.stranger:list_folders({}) end,
                function() return b.stranger:search({ query = {}, limit = 5 }) end,
            }) do
                local ans, err = fn()
                test.is_nil(ans)
                test.not_nil(err)
            end
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
