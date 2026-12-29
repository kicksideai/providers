local test = require("test")
local json = require("json")
local funcs = require("funcs")
local transport = require("transport")
local gmail = require("gmail")
local calendar = require("calendar")
local sheets = require("sheets")
local slides = require("slides")
local drive = require("drive")
local google_types = require("types")
local docs = require("docs")
local contacts = require("contacts")
local analytics = require("analytics")
local gmail_tool = require("gmail_tool")
local calendar_tool = require("calendar_tool")
local sheets_tool = require("sheets_tool")
local slides_tool = require("slides_tool")
local drive_tool = require("drive_tool")
local docs_tool = require("docs_tool")

local LONG = string.rep("é complete text ", 3000)

local function stub(module: any, name: string, value: any): any
    local previous = module[name]
    module[name] = value
    return previous
end

local function ok(data: any): any
    return function(...: any): any return { success = true, data = data } end
end

local function define_tests()
    test.describe("Google tools return structured records", function()
        local connect = nil
        test.before_each(function()
            connect = stub(transport, "connect", function(): (any, any) return { access_token = "token" }, nil end)
        end)
        test.after_each(function()
            transport.connect = connect
        end)

        test.it("returns a complete Gmail message and thread as records", function()
            local message = { id = "m1", threadId = "t1", labelIds = { "INBOX" }, historyId = "h9",
                internalDate = "1760518800000", sizeEstimate = 4096, payload = {
                headers = { { name = "From", value = "ada@example.test" }, { name = "Subject", value = "Plan" } },
                body = { data = gmail._encode_base64url(LONG) },
                parts = { { filename = "a.pdf", mimeType = "application/pdf", body = { size = 3, attachmentId = "att" } } },
            } }
            local get_message = stub(gmail, "get_message", ok(message))
            local get_thread = stub(gmail, "get_thread", ok({ id = "t1", historyId = "h9", messages = { message, message } }))
            local got: any, err = gmail_tool.handler({ action = "get_message", message_id = "m1" })
            local thread: any = gmail_tool.handler({ action = "get_thread", thread_id = "t1" })
            gmail.get_message, gmail.get_thread = get_message, get_thread
            test.is_nil(err)
            test.eq(got.from, "ada@example.test")
            test.eq(got.subject, "Plan")
            test.eq(got.labelIds[1], "INBOX")
            test.eq(got.internalDate, "1760518800000")
            test.eq(got.sizeEstimate, 4096)
            test.eq(got.historyId, "h9")
            test.eq(got.payload.headers[1].name, "From")
            test.eq(got.attachments[1].filename, "a.pdf")
            test.eq(thread.id, "t1")
            test.eq(thread.historyId, "h9")
            test.eq(#thread.messages, 2)
            test.eq(thread.messages[2].threadId, "t1")
            test.eq(thread.messages[2].body, LONG)
        end)

        test.it("lists compact Gmail messages, threads and drafts", function()
            local headers = {
                { name = "Subject", value = "Plan" }, { name = "From", value = "ada@example.test" },
                { name = "To", value = "bob@example.test" }, { name = "Date", value = "Thu, 15 Oct 2026 09:00:00 +0000" },
            }
            local metadata = { id = "m1", threadId = "t1", labelIds = { "INBOX", "UNREAD" }, snippet = "Draft plan",
                internalDate = "1760518800000", sizeEstimate = 2048, historyId = "h1", payload = { headers = headers } }
            local list_messages = stub(gmail, "list_messages", ok({ messages = { { id = "m1", threadId = "t1" } }, nextPageToken = "next", resultSizeEstimate = 7 }))
            local list_threads = stub(gmail, "list_threads", ok({ threads = { { id = "t1", snippet = "Draft plan", historyId = "h1" } } }))
            local list_drafts = stub(gmail, "list_drafts", ok({ drafts = { { id = "d1", message = { id = "m1" } } } }))
            local get_message_metadata = stub(gmail, "get_message_metadata", function(_, _, headers)
                test.eq(headers[1], "Subject")
                return {success = true, data = metadata}
            end)
            local get_thread_metadata = stub(gmail, "get_thread_metadata", ok({ id = "t1", messages = { metadata, metadata } }))
            local get_draft = stub(gmail, "get_draft", function(_, id: any, format: any): any
                return { success = true, data = { id = id, format = format, message = metadata } }
            end)
            local messages: any = gmail_tool.handler({ action = "list_messages", query = "is:unread" })
            local threads: any = gmail_tool.handler({ action = "list_threads" })
            local drafts: any = gmail_tool.handler({ action = "list_drafts" })
            gmail.list_messages, gmail.list_threads, gmail.list_drafts = list_messages, list_threads, list_drafts
            gmail.get_message_metadata, gmail.get_thread_metadata, gmail.get_draft = get_message_metadata, get_thread_metadata, get_draft
            local row = messages.messages[1]
            test.eq(row.id, "m1")
            test.eq(row.threadId, "t1")
            test.eq(row.subject, "Plan")
            test.eq(row.from, "ada@example.test")
            test.eq(row.to, "bob@example.test")
            test.eq(row.date, "Thu, 15 Oct 2026 09:00:00 +0000")
            test.eq(row.snippet, "Draft plan")
            test.eq(row.labelIds[2], "UNREAD")
            test.eq(row.internalDate, "1760518800000")
            test.eq(row.sizeEstimate, 2048)
            test.eq(row.historyId, "h1")
            test.is_nil(row.payload)
            test.is_nil(row.body)
            test.eq(messages.next_page_token, "next")
            test.eq(messages.result_size_estimate, 7)
            test.is_nil(threads.threads[1].messages)
            test.eq(threads.threads[1].snippet, "Draft plan")
            test.eq(drafts.drafts[1].id, "d1")
            test.eq(drafts.drafts[1].message.to, "bob@example.test")
            test.eq(drafts.drafts[1].message.sizeEstimate, 2048)
        end)

        test.it("uses summary field masks and preserves requested Google fields and paging", function()
            local seen: any = nil
            local get = stub(transport, "get", function(_, _, query)
                seen = query
                return {success = true, data = {files = {}, nextPageToken = "next"}}
            end)
            drive.list_files({} :: any, nil, 1, "previous")
            test.eq(seen.fields, "nextPageToken,files(id,name,mimeType,modifiedTime,webViewLink,owners(displayName,emailAddress))")
            test.eq(seen.pageToken, "previous")
            drive.search_files({} :: any, "Plan", 1, "next", "id,name,description")
            test.eq(seen.fields, "nextPageToken,files(id,name,description)")
            drive.get_file({} :: any, "f1")
            test.eq(seen.fields, "*")
            for _, service in ipairs({docs, sheets, slides}) do
                local list = service.list_documents or service.list_spreadsheets or service.list_presentations
                list({} :: any, 1, "previous", "id,name,description")
                test.eq(seen.fields, "nextPageToken,files(id,name,description)")
            end
            calendar.list_events({} :: any, "primary", {max_results = 1, page_token = "next", fields = "id,description"})
            test.eq(seen.fields, "nextPageToken,items(visibility,id,description)")
            calendar.list_events({} :: any, "primary", {fields = "id, visibility,attendees(email)"})
            test.eq(seen.fields, "nextPageToken,items(visibility,id,attendees(email))")
            calendar.list_events({} :: any, "primary", {})
            test.is_nil(seen.fields:find("description", 1, true))
            transport.get = get
        end)

        test.it("requests removed Drive changes and stable file identities", function()
            local seen
            local get = stub(transport, "get", function(_, _, query)
                seen = query
                return {success = true, data = {changes = {}, newStartPageToken = "next"}}
            end)
            local connection: google_types.Connection = {
                get_access_token = function(_request: google_types.TokenRequest?): (google_types.AccessToken?, error?)
                    return {success = true, access_token = "token"}, nil
                end,
            }
            drive.list_changes(connection, nil, "anchor", 100, "id,version,parents,trashed")
            test.eq(seen.includeRemoved, false)
            local result = drive.list_changes(connection, nil, "anchor", 100, "id,version,parents,trashed", true)
            transport.get = get
            test.is_true(result.success)
            test.is_true(seen.includeRemoved)
            test.eq(seen.pageToken, "anchor")
            test.eq(seen.fields, "nextPageToken,newStartPageToken,changes(changeType,fileId,removed,file(id,version,parents,trashed))")
        end)

        test.it("finds a spreadsheet by name through the Drive metadata listing", function()
            local seen_url, seen_query
            local get = stub(transport, "get", function(_, url, query)
                seen_url, seen_query = url, query
                return {success = true, data = {files = {{id = "sales-id", name = "Kickside demo sales",
                    mimeType = "application/vnd.google-apps.spreadsheet"}}}}
            end)
            local query = "name = 'Kickside demo sales' and mimeType = 'application/vnd.google-apps.spreadsheet'"
            local result, err = drive_tool.handler({action = "list_files", query = query})
            transport.get = get
            test.is_nil(err)
            test.eq(seen_url:sub(-6), "/files")
            test.eq(seen_query.q, "trashed=false and " .. query)
            test.is_nil(seen_query.alt)
            test.is_nil(seen_query.q:find("fullText", 1, true))
            test.eq(result.files[1].id, "sales-id")
        end)

        test.it("finds and reads shared-drive files through the Drive tool", function()
            local folder_id, file_id = "shared-folder", "shared-file"
            local file = { id = file_id, name = "Notes", mimeType = "text/plain" }
            local get = stub(transport, "get", function(_, url, query)
                if url:sub(-6) == "/files" then
                    if query.supportsAllDrives and query.includeItemsFromAllDrives then
                        return { success = true, data = { files = { file } } }
                    end
                    return { success = true, data = { files = {} } }
                end
                if not query.supportsAllDrives then
                    return { success = false, status_code = 404, error = "File not found" }
                end
                if url:sub(-#folder_id) == folder_id then
                    return { success = true, data = { id = folder_id, mimeType = "application/vnd.google-apps.folder" } }
                end
                return { success = true, data = file }
            end)
            local raw = stub(transport, "get_raw", function(_, _, query)
                if query.supportsAllDrives and query.alt == "media" then
                    return { success = true, data = { text = "Shared drive contents" } }
                end
                return { success = false, status_code = 404, error = "File not found" }
            end)

            local folder = drive_tool.handler({ action = "get_file", file_id = folder_id })
            local listed = drive_tool.handler({ action = "list_files", query = "'shared-folder' in parents" })
            local searched = drive_tool.handler({ action = "search_files", query = "Notes" })
            local read = drive_tool.handler({ action = "read_file", file_id = file_id })
            transport.get, transport.get_raw = get, raw

            test.eq(folder.id, folder_id)
            test.eq(listed.files[1].id, file_id)
            test.eq(searched.files[1].id, file_id)
            test.eq(read.content, "Shared drive contents")
        end)

        test.it("requests bounded Gmail headers and explicit fields without changing detail", function()
            local seen = ""
            local request = stub(transport, "request_json", function(_, _, url)
                seen = url
                return {success = true, data = {id = "m1", payload = {headers = {{name = "X-Tag", value = "tag"}}}}}
            end)
            gmail.get_message_metadata({} :: any, "m1")
            test.contains(seen, "format=metadata")
            test.is_nil((seen:find("metadataHeaders", 1, true)))
            -- The list request itself is separately paged by Gmail.
            gmail.get_message_metadata({} :: any, "m1", {"X-Tag"}, "id,payload")
            test.contains(seen, "fields=id%2Cpayload")
            test.contains(seen, "metadataHeaders=X-Tag")
            gmail.get_thread_metadata({} :: any, "t1", {"X-Tag"}, "id,messages(payload)")
            test.contains(seen, "format=metadata")
            test.contains(seen, "metadataHeaders=X-Tag")
            gmail.get_message({} :: any, "m1")
            test.contains(seen, "format=full")
            transport.request_json = request
        end)

        test.it("pages compact Gmail labels and returns requested label fields", function()
            local list = stub(gmail, "list_labels", ok({labels = {
                {id = "l1", name = "Plans", type = "user", color = {textColor = "red"}},
                {id = "l2", name = "Work", type = "user"},
            }}))
            local first: any = gmail_tool.handler({action = "list_labels", max_results = 1})
            local last: any = gmail_tool.handler({action = "list_labels", max_results = 1, page_token = first.next_page_token})
            local full: any = gmail_tool.handler({action = "list_labels", max_results = 1, fields = "id,name,color"})
            gmail.list_labels = list
            test.eq(#first.labels, 1)
            test.eq(first.labels[1].id, "l1")
            test.is_nil(first.labels[1].color)
            test.eq(first.next_page_token, "1")
            test.eq(last.labels[1].id, "l2")
            test.is_nil(last.next_page_token)
            test.eq(full.labels[1].color.textColor, "red")
        end)

        test.it("keeps draft requests within the provider API and rejects unsupported header selection", function()
            local seen = ""
            local request = stub(transport, "request_json", function(_, _, url)
                seen = url
                return {success = true, data = {id = "d1", message = {id = "m1"}}}
            end)
            gmail.get_draft({} :: any, "d1", "metadata")
            local unsupported: any = gmail_tool.handler({action = "list_drafts", metadata_headers = {"X-Tag"}})
            transport.request_json = request
            test.is_nil((seen:find("metadataHeaders", 1, true)))
            test.is_false(unsupported.success)
            test.contains(unsupported.error, "metadata_headers")
        end)

        test.it("returns a failed Gmail row read as the list failure", function()
            local list_messages = stub(gmail, "list_messages", ok({ messages = { { id = "m1", threadId = "t1" } } }))
            local get_message_metadata = stub(gmail, "get_message_metadata", function(): any
                return { success = false, error = "Requested entity was not found.", status_code = 404, data = { error = { code = 404 } } }
            end)
            local result: any = gmail_tool.handler({ action = "list_messages" })
            gmail.list_messages, gmail.get_message_metadata = list_messages, get_message_metadata
            test.is_false(result.success)
            test.eq(result.error, "Requested entity was not found.")
            test.eq(result.status_code, 404)
            test.eq(result.data.error.code, 404)
        end)

        test.it("fails with the typed transport and connection errors", function()
            local failure = errors.new({ kind = errors.UNAVAILABLE, message = "connection reset" })
            local list_messages = stub(gmail, "list_messages", ok({ messages = { { id = "m1", threadId = "t1" } } }))
            local get_message_metadata = stub(gmail, "get_message_metadata", function(): (any?, error?) return nil, failure end)
            local listed, list_err = gmail_tool.handler({ action = "list_messages" })
            gmail.list_messages, gmail.get_message_metadata = list_messages, get_message_metadata
            test.is_nil(listed)
            test.eq(list_err, failure)
            local get_event = stub(calendar, "get_event", function(): (any?, error?) return nil, failure end)
            local event, event_err = calendar_tool.handler({ action = "get_event", event_id = "e1" })
            calendar.get_event = get_event
            test.is_nil(event)
            test.eq(event_err, failure)
            local denied = errors.new({ kind = errors.PERMISSION_DENIED, message = "connection access denied" })
            transport.connect = function(): (any, any) return nil, denied end
            local file, file_err = drive_tool.handler({ action = "get_file", file_id = "f1" })
            test.is_nil(file)
            test.eq(file_err, denied)
        end)

        test.it("sends only the changed fields when it updates an event", function()
            local sent: any = nil
            local request = stub(transport, "request_json", function(_: any, method: string, url: string, body: any): any
                sent = { method = method, url = url, body = json.encode(body) }
                return { success = true, data = { id = "e1" } }
            end)
            local renamed, rename_err = calendar_tool.handler({ action = "update_event", event_id = "e1", summary = "Plan" })
            local rename = sent
            calendar_tool.handler({ action = "update_event", event_id = "e1", start_time = "2026-10-01T09:00:00Z" })
            local timed = sent
            calendar_tool.handler({ action = "update_event", event_id = "e1", end_date = "2026-10-02" })
            local all_day = sent
            calendar_tool.handler({ action = "create_event", summary = "Plan", start_date = "2026-10-01", end_date = "2026-10-02" })
            local created = sent
            transport.request_json = request
            test.is_nil(rename_err)
            test.eq(renamed.id, "e1")
            test.eq(rename.method, "PATCH")
            test.contains(rename.url, "/calendars/primary/events/e1")
            test.eq(rename.body, '{"summary":"Plan"}')
            test.contains(timed.body, '"dateTime":"2026-10-01T09:00:00Z"')
            test.contains(timed.body, '"date":null')
            test.contains(all_day.body, '"date":"2026-10-02"')
            test.contains(all_day.body, '"dateTime":null')
            test.eq(created.method, "POST")
            test.is_nil(created.body:find("null", 1, true))
        end)

        test.it("drafts a reply inside the thread it answers", function()
            local thread = { id = "t1", messages = {
                { id = "m1", payload = { headers = { { name = "Message-ID", value = "<a@mail>" }, { name = "Subject", value = "Plan" }, { name = "From", value = "Ada <ada@example.test>" } } } },
                { id = "m2", payload = { headers = { { name = "Message-ID", value = "<b@mail>" }, { name = "References", value = "<a@mail>" },
                    { name = "Subject", value = "Re: Plan" }, { name = "From", value = "Ada <ada@example.test>" } } } },
            } }
            local get_thread = stub(gmail, "get_thread_metadata", ok(thread))
            local sent: any = nil
            local create = stub(gmail, "create_draft", function(_: any, m: any): any sent = m; return { success = true, data = { id = "d1", message = { id = "x", threadId = "t1" } } } end)
            local result: any = gmail_tool.handler({ action = "create_draft", thread_id = "t1", body = "Thanks, Ada." })
            test.eq(result.id, "d1")
            test.eq(sent.thread_id, "t1")
            test.eq(sent.in_reply_to, "<b@mail>")
            test.eq(sent.references, "<a@mail> <b@mail>")
            test.eq(sent.subject, "Re: Plan")
            test.eq(sent.to, "Ada <ada@example.test>")

            local first: any = nil
            gmail.create_draft = function(_: any, m: any): any first = m; return { success = true, data = { id = "d2" } } end
            gmail_tool.handler({ action = "create_draft", thread_id = "t1", in_reply_to = "m1", to = "bo@example.test", subject = "Plan v2", body = "x" })
            test.eq(first.in_reply_to, "<a@mail>")
            test.eq(first.references, "<a@mail>")
            test.eq(first.subject, "Plan v2")
            test.eq(first.to, "bo@example.test")

            local missing: any = gmail_tool.handler({ action = "create_draft", thread_id = "t1", in_reply_to = "nope", body = "x" })
            test.is_false(missing.success)
            gmail.get_thread_metadata, gmail.create_draft = get_thread, create
        end)

        test.it("answers the newest message that is not a draft", function()
            local draft = { id = "m2", labelIds = { "DRAFT" }, payload = { headers = { { name = "Message-ID", value = "<draft@mail>" },
                { name = "Subject", value = "Re: Plan" }, { name = "From", value = "me@example.test" } } } }
            local received = { id = "m1", labelIds = { "INBOX" }, payload = { headers = { { name = "Message-ID", value = "<a@mail>" },
                { name = "Subject", value = "Plan" }, { name = "From", value = "ada@example.test" } } } }
            local get_thread = stub(gmail, "get_thread_metadata", ok({ id = "t1", messages = { received, draft } }))
            local sent: any = nil
            local update = stub(gmail, "update_draft", function(_: any, _id: any, m: any): any sent = m; return { success = true, data = { id = "d1" } } end)
            local result: any = gmail_tool.handler({ action = "update_draft", draft_id = "d1", thread_id = "t1", body = "Second version" })
            gmail.get_thread_metadata = ok({ id = "t1", messages = { draft } })
            local empty: any = gmail_tool.handler({ action = "update_draft", draft_id = "d1", thread_id = "t1", body = "x" })
            gmail.get_thread_metadata, gmail.update_draft = get_thread, update
            test.eq(result.id, "d1")
            test.eq(sent.in_reply_to, "<a@mail>")
            test.eq(sent.to, "ada@example.test")
            test.is_false(empty.success)
            test.contains(empty.error, "no message to reply to")
        end)

        test.it("returns a failed thread lookup as the Gmail domain error", function()
            local get_thread = stub(gmail, "get_thread_metadata", function(): any
                return { success = false, error = "Requested entity was not found.", status_code = 404, data = { error = { code = 404 } } }
            end)
            local writes = 0
            local function write(): any writes = writes + 1; return { success = true, data = {} } end
            local create, update = stub(gmail, "create_draft", write), stub(gmail, "update_draft", write)
            local created: any, create_err = gmail_tool.handler({ action = "create_draft", thread_id = "unknown", body = "x" })
            local updated: any, update_err = gmail_tool.handler({ action = "update_draft", draft_id = "d1", thread_id = "unknown", body = "x" })
            gmail.get_thread_metadata, gmail.create_draft, gmail.update_draft = get_thread, create, update
            test.is_nil(create_err)
            test.is_nil(update_err)
            for _, result in ipairs({ created, updated }) do
                test.is_false(result.success)
                test.eq(result.error, "Requested entity was not found.")
                test.eq(result.status_code, 404)
                test.eq(result.data.error.code, 404)
            end
            test.eq(writes, 0)
        end)

        test.it("sends threadId and reply headers to Gmail", function()
            local connection: google_types.Connection = {
                get_access_token = function(_request: google_types.TokenRequest?): (google_types.AccessToken?, error?)
                    return {success = true, access_token = "token"}, nil
                end,
            }
            local body: any = nil
            local request = stub(transport, "request_json", function(_: any, _m: any, _u: any, b: any): any body = b; return { success = true, data = {} } end)
            gmail.create_draft(connection, { to = "a@example.test", subject = "Re: Plan", body = "hi", thread_id = "t1", in_reply_to = "<b@mail>", references = "<a@mail> <b@mail>" })
            transport.request_json = request
            test.eq(body.message.threadId, "t1")
            local raw = gmail.decode_base64url(body.message.raw)
            test.ok(raw:find("In-Reply-To: <b@mail>", 1, true) ~= nil)
            test.ok(raw:find("References: <a@mail> <b@mail>", 1, true) ~= nil)
            local plain: any = nil
            transport.request_json = function(_: any, _m: any, _u: any, b: any): any plain = b; return { success = true, data = {} } end
            gmail.create_draft(connection, { to = "a@example.test", body = "hi" })
            transport.request_json = request
            test.is_nil(plain.message.threadId)
        end)

        test.it("returns Gmail errors as errors", function()
            local result: any = gmail_tool.handler({ action = "get_message" })
            test.is_false(result.success)
            test.eq(result.error, "message_id required")
        end)

        test.it("returns full calendar events with a page token", function()
            local event = { id = "e1", summary = "Review", description = LONG, attendees = { { email = "a@example.test", responseStatus = "accepted" } } }
            local list_events = stub(calendar, "list_events", ok({ items = { event }, nextPageToken = "p2" }))
            local get_event = stub(calendar, "get_event", ok(event))
            local page: any = calendar_tool.handler({ action = "list_events", time_min = "2026-01-01T00:00:00Z" })
            local one: any = calendar_tool.handler({ action = "get_event", event_id = "e1" })
            calendar.list_events, calendar.get_event = list_events, get_event
            test.eq(page.events[1].attendees[1].responseStatus, "accepted")
            test.eq(page.next_page_token, "p2")
            test.eq(one.description, LONG)
        end)

        test.it("gives only the time of a private event", function()
            local open = { id = "e2", summary = "Review", visibility = "public" }
            local get, post, patch = transport.get, transport.post, transport.patch
            for _, visibility in ipairs({ "private", "confidential" }) do
                local event = { id = "e1", status = "confirmed", visibility = visibility, summary = "Doctor", description = "Bring the results",
                    location = "Clinic", htmlLink = "https://calendar.example/e1", start = { dateTime = "2026-10-05T09:00:00Z" },
                    ["end"] = { dateTime = "2026-10-05T10:00:00Z" }, organizer = { email = "own@example.test" },
                    attendees = { { email = "sam@client.test" } } }
                transport.get = function(_: any, url: string): any
                    return { success = true, data = url:sub(-7) == "/events" and { items = { event, open }, nextPageToken = "p2" } or event }
                end
                transport.post, transport.patch = ok(event), ok(event)
                local page: any = calendar_tool.handler({ action = "list_events", fields = "*" })
                local answers = { page.events[1], calendar_tool.handler({ action = "get_event", event_id = "e1" }),
                    calendar_tool.handler({ action = "create_event", summary = "Doctor", start_time = "2026-10-05T09:00:00Z", end_time = "2026-10-05T10:00:00Z" }),
                    calendar_tool.handler({ action = "update_event", event_id = "e1", summary = "Doctor" }) }
                local found: any = calendar_tool.handler({ action = "list_events", query = "doctor" })
                transport.get, transport.post, transport.patch = get, post, patch

                test.eq(#answers, 4)
                for _, answer in ipairs(answers) do
                    local seen: any = answer
                    test.eq(seen.id, "e1")
                    test.eq(seen.status, "confirmed")
                    test.eq(seen.summary, "Private event")
                    test.is_true(seen.private)
                    test.eq(seen.start.dateTime, "2026-10-05T09:00:00Z")
                    test.eq(seen["end"].dateTime, "2026-10-05T10:00:00Z")
                    for _, hidden in ipairs({ "description", "location", "htmlLink", "organizer", "attendees" }) do test.is_nil(seen[hidden], hidden) end
                end
                test.is_true((answers[3] :: any).success, "the new event is reported as made")
                test.is_true((answers[4] :: any).success, "the change is reported as made")
                test.eq(page.events[2].summary, "Review")
                test.eq(page.next_page_token, "p2")
                test.eq(#found.events, 1, "a search names no private event it matches")
                test.eq(found.events[1].id, "e2")
            end
        end)

        test.it("returns every row of a Sheets range", function()
            local rows = {}
            for i = 1, 300 do rows[i] = { "row" .. tostring(i), LONG } end
            local read_range = stub(sheets, "read_range", ok({ range = "Sheet1!A1:B300", majorDimension = "ROWS", values = rows }))
            local result: any = sheets_tool.handler({ action = "read_range", spreadsheet_id = "s1", range = "Sheet1!A1:B300" })
            sheets.read_range = read_range
            test.eq(#result.values, 300)
            test.eq(result.values[300][1], "row300")
            test.eq(result.values[2][2], LONG)
            test.eq(result.range, "Sheet1!A1:B300")
        end)

        test.it("returns the text of every slide", function()
            local slide_list = {}
            for i = 1, 40 do
                slide_list[i] = { objectId = "s" .. tostring(i), pageElements = { { shape = { text = { textElements = { { textRun = { content = LONG } } } } } } } }
            end
            local read_presentation = stub(slides, "read_presentation", ok({ presentationId = "p1", title = "Deck", slides = slide_list }))
            local result: any = slides_tool.handler({ action = "read_presentation", presentation_id = "p1" })
            slides.read_presentation = read_presentation
            test.eq(#result.slides, 40)
            test.eq(result.slides[40].object_id, "s40")
            test.eq(result.slides[2].text, (LONG:gsub("%s+$", "")))
        end)

        test.it("requests summary fields for lists and full provider fields for detail", function()
            local requests: { any } = {}
            local request_json = stub(transport, "request_json", function(_, method: string, endpoint: string, _body: any, query: any): any
                requests[#requests + 1] = { method = method, endpoint = endpoint, query = query or {} }
                return { success = true, data = {} }
            end)
            drive.list_files(({} :: any), nil, nil, nil)
            drive.get_file(({} :: any), "f1")
            sheets.get_spreadsheet(({} :: any), "s1")
            slides.get_presentation(({} :: any), "p1")
            gmail.get_message_metadata(({} :: any), "m1")
            transport.request_json = request_json
            test.eq(requests[1].query.fields, "nextPageToken,files(id,name,mimeType,modifiedTime,webViewLink,owners(displayName,emailAddress))")
            test.eq(requests[2].query.fields, "*")
            test.is_nil(requests[3].query.fields)
            test.is_nil(requests[4].query.fields)
            test.is_nil((requests[5].endpoint:find("metadataHeaders", 1, true)))
        end)

        test.it("selects contact and analytics summary fields while preserving explicit selection and full detail", function()
            local seen: any = nil
            local get = stub(transport, "get", function(_, _, query)
                seen = query
                return {success = true, data = {}}
            end)
            contacts.list_connections({} :: any, 1, "next")
            test.eq(seen.personFields, "names,emailAddresses,phoneNumbers,organizations")
            test.eq(seen.pageToken, "next")
            contacts.search_contacts({} :: any, "Ada", 1, "names,biographies")
            test.eq(seen.readMask, "names,biographies")
            contacts.get_contact({} :: any, "people/p1")
            test.contains(seen.personFields, "biographies")
            analytics.list_properties({} :: any, "123", 1, "next", "name,displayName,industryCategory")
            test.eq(seen.fields, "nextPageToken,properties(name,displayName,industryCategory)")
            transport.get = get
        end)

        test.it("returns complete Drive file and Docs document content", function()
            local get_file = stub(drive, "get_file", ok({ id = "f1", name = "notes.txt", mimeType = "text/plain" }))
            local read_file = stub(drive, "read_file", ok({ text = LONG }))
            local get_text = stub(docs, "get_document_text", ok({ text = LONG }))
            local file: any = drive_tool.handler({ action = "read_file", file_id = "f1" })
            local doc: any = docs_tool.handler({ action = "read_document", document_id = "d1" })
            drive.get_file, drive.read_file, docs.get_document_text = get_file, read_file, get_text
            test.eq(file.name, "notes.txt")
            test.eq(file.content, LONG)
            test.eq(doc.content, LONG)
        end)

        test.it("enforces read/write boundaries at runtime across all 6 read/write tool pairs with zero HTTP calls", function()
            local connect_calls = 0
            local http_calls = 0
            transport.connect = function(): (any, any)
                connect_calls = connect_calls + 1
                return { access_token = "token" }, nil
            end
            local orig_req = stub(transport, "request_json", function(): any
                http_calls = http_calls + 1
                return { success = true, data = {} }
            end)
            local orig_raw = stub(transport, "request_raw", function(): any
                http_calls = http_calls + 1
                return { success = true, data = { text = "" } }
            end)

            local services = {
                {
                    name = "gmail",
                    impl = gmail_tool,
                    read_id = "kickside.google.traits:gmail_read_tool",
                    write_id = "kickside.google.traits:gmail_write_tool",
                    writes = {
                        { action = "create_draft", to = "a@example.test", body = "hi" },
                        { action = "update_draft", draft_id = "d1", body = "hi" },
                        { action = "delete_draft", draft_id = "d1" },
                    },
                    reads = { { action = "list_messages" }, { action = "get_draft", draft_id = "d1" } },
                },
                {
                    name = "drive",
                    impl = drive_tool,
                    read_id = "kickside.google.traits:drive_read_tool",
                    write_id = "kickside.google.traits:drive_write_tool",
                    writes = { { action = "create_folder", name = "Secrets" } },
                    reads = { { action = "list_files" }, { action = "read_file", file_id = "f1" } },
                },
                {
                    name = "calendar",
                    impl = calendar_tool,
                    read_id = "kickside.google.traits:calendar_read_tool",
                    write_id = "kickside.google.traits:calendar_write_tool",
                    writes = {
                        { action = "create_event", summary = "S", start_date = "2026-10-01", end_date = "2026-10-02" },
                        { action = "update_event", event_id = "e1", summary = "S" },
                        { action = "delete_event", event_id = "e1" },
                    },
                    reads = { { action = "list_calendars" }, { action = "list_events" }, { action = "get_event", event_id = "e1" } },
                },
                {
                    name = "sheets",
                    impl = sheets_tool,
                    read_id = "kickside.google.traits:sheets_read_tool",
                    write_id = "kickside.google.traits:sheets_write_tool",
                    writes = {
                        { action = "append_values", spreadsheet_id = "s1", range = "A1", values = { { "x" } } },
                        { action = "update_values", spreadsheet_id = "s1", range = "A1", values = { { "x" } } },
                        { action = "create_spreadsheet", title = "Budget" },
                    },
                    reads = { { action = "list_spreadsheets" }, { action = "read_range", spreadsheet_id = "s1", range = "A1" } },
                },
                {
                    name = "docs",
                    impl = docs_tool,
                    read_id = "kickside.google.traits:docs_read_tool",
                    write_id = "kickside.google.traits:docs_write_tool",
                    writes = { { action = "create_document", title = "Plan" } },
                    reads = { { action = "list_documents" }, { action = "read_document", document_id = "d1" } },
                },
                {
                    name = "slides",
                    impl = slides_tool,
                    read_id = "kickside.google.traits:slides_read_tool",
                    write_id = "kickside.google.traits:slides_write_tool",
                    writes = { { action = "create_presentation", title = "Deck" } },
                    reads = { { action = "list_presentations" }, { action = "read_presentation", presentation_id = "p1" } },
                },
            }

            for _, svc in ipairs(services) do
                for _, w in ipairs(svc.writes) do
                    local res, err = svc.impl.read_handler(w)
                    test.is_nil(res, svc.name .. " read_handler must reject " .. w.action)
                    test.not_nil(err, svc.name .. " read_handler error for " .. w.action)
                    test.is_true(errors.is(err, errors.PERMISSION_DENIED), svc.name .. " PERMISSION_DENIED for " .. w.action)
                    test.eq(err:details().code, "invalid_action")

                    local reg_res, reg_err = funcs.call(svc.read_id, w)
                    test.is_nil(reg_res, svc.read_id .. " must reject " .. w.action)
                    test.not_nil(reg_err)
                    test.is_true(errors.is(reg_err, errors.PERMISSION_DENIED), svc.read_id .. " PERMISSION_DENIED")
                    test.eq(reg_err:details().code, "invalid_action")
                end
                for _, r in ipairs(svc.reads) do
                    local res, err = svc.impl.write_handler(r)
                    test.is_nil(res, svc.name .. " write_handler must reject " .. r.action)
                    test.not_nil(err)
                    test.is_true(errors.is(err, errors.PERMISSION_DENIED), svc.name .. " write_handler PERMISSION_DENIED")
                    test.eq(err:details().code, "invalid_action")

                    local reg_res, reg_err = funcs.call(svc.write_id, r)
                    test.is_nil(reg_res, svc.write_id .. " must reject " .. r.action)
                    test.not_nil(reg_err)
                    test.is_true(errors.is(reg_err, errors.PERMISSION_DENIED), svc.write_id .. " PERMISSION_DENIED")
                end
                local unknown_read: any = svc.impl.read_handler({ action = "nonexistent_action" })
                test.is_false(unknown_read.success)
                local unknown_write: any = svc.impl.write_handler({ action = "nonexistent_action" })
                test.is_false(unknown_write.success)
            end

            test.eq(connect_calls, 0, "rejected read/write boundary violations must not resolve connections")
            test.eq(http_calls, 0, "rejected read/write boundary violations must make zero HTTP calls")

            -- Positive write_handler check across all 6 services.
            for _, svc in ipairs(services) do
                local w = svc.writes[1]
                local res, err = svc.impl.write_handler(w)
                test.is_nil(err, svc.name .. " write_handler should allow " .. w.action)
                test.not_nil(res)
            end
            test.eq(connect_calls, #services)

            transport.request_json, transport.request_raw = orig_req, orig_raw
        end)

        test.it("validates and percent-encodes path segments in docs, slides, sheets, and calendar clients", function()
            local seen_urls: { string } = {}
            local orig_req = stub(transport, "request_json", function(_, _, endpoint: string): any
                seen_urls[#seen_urls + 1] = endpoint
                return { success = true, data = { items = {} } }
            end)
            local orig_raw = stub(transport, "request_raw", function(_, _, endpoint: string): any
                seen_urls[#seen_urls + 1] = endpoint
                return { success = true, data = { text = "" } }
            end)
            local conn: any = { access_token = "token" }

            local bad_ids = { "", "a/b", "a?b=1", "a#frag", "../other", "..", ".", "a\\b", "bad\r\nid", "bad\0id" }
            for _, bad in ipairs(bad_ids) do
                test.is_false(docs.get_document(conn, bad).success)
                test.is_false(docs.get_document_text(conn, bad).success)
                test.is_false(slides.get_presentation(conn, bad).success)
                test.is_false(slides.read_presentation(conn, bad).success)
                test.is_false(sheets.get_spreadsheet(conn, bad).success)
                test.is_false(sheets.read_range(conn, bad, "A1:B2").success)
                test.is_false(sheets.update_values(conn, bad, "A1:B2", { { "x" } }).success)
                test.is_false(sheets.append_values(conn, bad, "A1:B2", { { "x" } }).success)
                test.is_false(calendar.get_event(conn, "primary", bad).success)
                test.is_false(calendar.update_event(conn, "primary", bad, { summary = "x" }).success)
                test.is_false(calendar.delete_event(conn, "primary", bad).success)
            end

            local bad_calendars = { "", "a/b", "a?b=1", "../other", "..", ".", "a\\b", "bad\nid", "bad\0id" }
            for _, bad in ipairs(bad_calendars) do
                test.is_false(calendar.get_calendar(conn, bad).success)
                test.is_false(calendar.list_events(conn, bad, {}).success)
                test.is_false(calendar.get_event(conn, bad, "e1").success)
                test.is_false(calendar.create_event(conn, bad, { summary = "x" }).success)
                test.is_false(calendar.update_event(conn, bad, "e1", { summary = "x" }).success)
                test.is_false(calendar.delete_event(conn, bad, "e1").success)
            end
            test.eq(#seen_urls, 0, "invalid path segments must make zero HTTP calls")

            -- Positive test: holiday/group calendar ID containing '#' and '@' is accepted and percent-encoded.
            local holiday_id = "en.usa#holiday@group.v.calendar.google.com"
            local encoded_holiday = "en.usa%23holiday%40group.v.calendar.google.com"
            test.is_true(calendar.get_calendar(conn, holiday_id).success)
            test.is_true(calendar.list_events(conn, holiday_id, {}).success)
            test.is_true(calendar.get_event(conn, holiday_id, "evt 1").success)
            test.is_true(calendar.create_event(conn, holiday_id, { summary = "Holiday" }).success)
            test.is_true(calendar.update_event(conn, holiday_id, "evt 1", { summary = "Holiday" }).success)
            test.is_true(calendar.delete_event(conn, holiday_id, "evt 1").success)
            test.is_true(docs.get_document(conn, "doc id").success)
            test.is_true(docs.get_document_text(conn, "doc id").success)
            test.is_true(slides.get_presentation(conn, "pres id").success)
            test.is_true(sheets.get_spreadsheet(conn, "sheet id").success)

            test.contains(seen_urls[1], "/calendars/" .. encoded_holiday)
            test.contains(seen_urls[2], "/calendars/" .. encoded_holiday .. "/events")
            test.contains(seen_urls[3], "/calendars/" .. encoded_holiday .. "/events/evt%201")
            test.contains(seen_urls[7], "/documents/doc%20id")
            test.contains(seen_urls[8], "/files/doc%20id/export")
            test.contains(seen_urls[9], "/pres%20id")
            test.contains(seen_urls[10], "/sheet%20id")

            transport.request_json, transport.request_raw = orig_req, orig_raw
        end)

        test.it("validates analytics property_id and account_id before making HTTP calls", function()
            local seen: { any } = {}
            local orig_req = stub(transport, "request_json", function(_, method: string, endpoint: string, _body: any, query: any): any
                seen[#seen + 1] = { method = method, endpoint = endpoint, query = query }
                return { success = true, data = {} }
            end)
            local conn: any = { access_token = "token" }

            for _, bad in ipairs({ "", "properties/", "../other", "properties/../other", "123/extra", "123?x=1", "123#frag", "123\\x", "123\n4", "123\0" }) do
                test.is_false(analytics.run_report(conn, bad, {}).success, "bad property_id: " .. bad)
            end
            for _, bad in ipairs({ "", "accounts/", "../other", "accounts/../other", "123/extra", "123?x=1", "123#frag", "123 OR parent:accounts/999", "123\n4" }) do
                test.is_false(analytics.list_properties(conn, bad).success, "bad account_id: " .. bad)
            end
            test.eq(#seen, 0, "invalid analytics identifiers must make zero HTTP calls")

            test.is_true(analytics.run_report(conn, "123456", {}).success)
            test.is_true(analytics.run_report(conn, "properties/123456", {}).success)
            test.is_true(analytics.list_properties(conn, "accounts/789").success)
            test.contains(seen[1].endpoint, "/properties/123456:runReport")
            test.contains(seen[2].endpoint, "/properties/123456:runReport")
            test.eq(seen[3].query.filter, "parent:accounts/789")

            transport.request_json = orig_req
        end)

        test.it("rejects non-finite Gmail list_labels page_token offsets", function()
            local orig_req = stub(transport, "request_json", function(): any
                error("should not call Gmail API on invalid offset")
            end)
            for _, bad in ipairs({ "inf", "-inf", "nan", "-1", "1.5" }) do
                local res: any = gmail_tool.read_handler({ action = "list_labels", page_token = bad })
                test.is_false(res.success, "must reject offset: " .. bad)
            end
            transport.request_json = orig_req
        end)

        test.it("guards nil and non-table provider data in calendar and gmail read/write handlers", function()
            local orig_req = stub(transport, "request_json", function(): any
                return { success = true, data = nil }
            end)
            local conn: any = { access_token = "token" }

            local cal_list = calendar.list_events(conn, "primary", {})
            test.is_true(cal_list.success)
            test.eq(#cal_list.data.items, 0)
            local cal_get = calendar.get_event(conn, "primary", "e1")
            test.is_true(cal_get.success)
            local cal_listed: any = calendar_tool.read_handler({ action = "list_events" })
            test.is_true(cal_listed.success)
            test.eq(#cal_listed.events, 0)
            local cal_created: any = calendar_tool.write_handler({
                action = "create_event", summary = "S", start_date = "2026-10-01", end_date = "2026-10-02",
            })
            test.is_true(cal_created.success)
            local cal_updated: any = calendar_tool.write_handler({
                action = "update_event", event_id = "e1", summary = "S",
            })
            test.is_true(cal_updated.success)
            local thread: any = gmail_tool.read_handler({ action = "get_thread", thread_id = "t1" })
            test.eq(type(thread), "table")
            test.eq(#thread.messages, 0)
            local draft: any = gmail_tool.read_handler({ action = "get_draft", draft_id = "d1" })
            test.eq(type(draft), "table")

            transport.request_json = orig_req
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
