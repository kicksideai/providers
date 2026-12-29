-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local base64 = require("base64")
local http_client = require("http_client")
local json = require("json")

local function b64url(s: string): string
    local enc = base64.encode(s) :: string
    return (enc:gsub("+", "-"):gsub("/", "_"):gsub("=+$", ""))
end

local LIVE_PDF = "%PDF-1.4\n\0\1\2\255\254 end"

local function url_decode(s: string): string
    return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16) :: integer) end))
end

local function count_parts_depth(fields: string): integer
    local depth = 0
    for _ in fields:gmatch("parts%(") do depth = depth + 1 end
    return depth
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

local function project_message(msg: any, fields: string?): any
    if type(fields) ~= "string" or fields == "" then return msg end
    local include_data = fields:find("body/data", 1, true) ~= nil
    local depth = count_parts_depth(fields)
    local copy: { [string]: any } = {
        id = msg.id,
        threadId = msg.threadId,
        labelIds = msg.labelIds,
        snippet = msg.snippet,
        historyId = msg.historyId,
        internalDate = msg.internalDate,
        sizeEstimate = msg.sizeEstimate,
    }
    if type(msg.payload) == "table" then
        copy.payload = project_part(msg.payload, include_data, depth)
    end
    return copy
end

local function handle_gmail_mailbox_fixture(endpoint: string, auth: string): any?
    if auth == "Bearer mailbox-429-tok" then
        return {
            status_code = 429,
            headers = { ["Retry-After"] = "3" },
            body = json.encode({ error = { code = 429, message = "Rate Limit Exceeded" } }),
        }
    end
    if auth == "Bearer mailbox-500-tok" then
        return {
            status_code = 503,
            body = "<html><body>Internal upstream crash token=mailbox-500-tok Bearer mailbox-500-tok secret-stack-trace</body></html>",
        }
    end
    if auth == "Bearer mailbox-401-tok" then
        return {
            status_code = 401,
            body = json.encode({ error = { code = 401, message = "Invalid Credentials" } }),
        }
    end
    if auth == "Bearer mailbox-403-scope-tok" then
        return {
            status_code = 403,
            body = json.encode({
                error = {
                    code = 403,
                    status = "PERMISSION_DENIED",
                    message = "Request had insufficient authentication scopes.",
                    errors = { { reason = "insufficientPermissions" } },
                },
            }),
        }
    end
    if auth == "Bearer mailbox-403-denied-tok" then
        return {
            status_code = 403,
            body = json.encode({
                error = {
                    code = 403,
                    message = "Mail service not enabled for user",
                    errors = { { reason = "forbidden" } },
                },
            }),
        }
    end
    if auth ~= "Bearer mailbox-live-tok" and auth ~= "Bearer mailbox-expired-history-tok" then
        return nil
    end

    local path = endpoint:match("^https://gmail%.googleapis%.com/gmail/v1/users/me([^?]*)") or ""
    local qstr = endpoint:match("%?(.*)$") or ""
    local raw_fields = qstr:match("fields=([^&]+)")
    local fields = raw_fields and url_decode(raw_fields) or nil

    local msg1 = {
        id = "gm-1",
        threadId = "th-1",
        labelIds = { "INBOX", "UNREAD", "Label_work" },
        snippet = "Budget plan",
        historyId = "500",
        internalDate = "1772355600000",
        sizeEstimate = 1200,
        payload = {
            mimeType = "multipart/mixed",
            headers = {
                { name = "From", value = '"Ada, Lovelace" <ada@example.test>' },
                { name = "To", value = "me@example.test" },
                { name = "Cc", value = "team@example.test" },
                { name = "Subject", value = "Budget for spring" },
                { name = "Message-ID", value = "<live-1@example.test>" },
                { name = "Authentication-Results", value = "mx.google.com; dkim=pass; spf=pass; dmarc=pass" },
            },
            parts = {
                {
                    mimeType = "text/plain",
                    body = { size = 26, data = b64url("The number is in the plan.") },
                },
                {
                    mimeType = "application/pdf",
                    filename = "plan.pdf",
                    headers = { { name = "Content-Disposition", value = 'attachment; filename="plan.pdf"' } },
                    body = { size = #LIVE_PDF, attachmentId = "att-live-1" },
                },
            },
        },
    }

    if path == "/profile" then
        return {
            status_code = 200,
            body = json.encode({
                emailAddress = "me@example.test",
                messagesTotal = 1,
                threadsTotal = 1,
                historyId = "500",
            }),
        }
    end
    if path == "/labels" then
        return {
            status_code = 200,
            body = json.encode({
                labels = {
                    { id = "INBOX", name = "INBOX", type = "system", messagesTotal = 1, messagesUnread = 1 },
                    { id = "SENT", name = "SENT", type = "system", messagesTotal = 0, messagesUnread = 0 },
                    { id = "DRAFT", name = "DRAFT", type = "system", messagesTotal = 0, messagesUnread = 0 },
                    { id = "TRASH", name = "TRASH", type = "system", messagesTotal = 0, messagesUnread = 0 },
                    { id = "SPAM", name = "SPAM", type = "system", messagesTotal = 0, messagesUnread = 0 },
                    { id = "Label_work", name = "Work/Finance", type = "user", messagesTotal = 1, messagesUnread = 1 },
                },
            }),
        }
    end
    if path == "/messages" then
        return {
            status_code = 200,
            body = json.encode({
                messages = { { id = "gm-1", threadId = "th-1" } },
                resultSizeEstimate = 1,
            }),
        }
    end
    if path == "/messages/gm-1" then
        return { status_code = 200, body = json.encode(project_message(msg1, fields)) }
    end
    if path == "/messages/gm-1/attachments/att-live-1" then
        return {
            status_code = 200,
            body = json.encode({ size = #LIVE_PDF, data = b64url(LIVE_PDF) }),
        }
    end
    if path == "/threads/th-1" then
        local msgs = { project_message(msg1, fields) }
        return {
            status_code = 200,
            body = json.encode({ id = "th-1", historyId = "500", messages = msgs }),
        }
    end
    if path == "/history" then
        if auth == "Bearer mailbox-expired-history-tok" then
            return {
                status_code = 404,
                body = json.encode({ error = { code = 404, message = "Requested entity was not found." } }),
            }
        end
        if qstr:find("startHistoryId=400", 1, true) then
            return {
                status_code = 200,
                body = json.encode({
                    historyId = "500",
                    history = {
                        { id = "450", messagesAdded = { { message = { id = "gm-1", threadId = "th-1" } } } },
                    },
                }),
            }
        end
        return {
            status_code = 200,
            body = json.encode({ historyId = "500" }),
        }
    end
    return { status_code = 404, body = json.encode({ error = { code = 404, message = "Not Found" } }) }
end

return {request = function(method: string, endpoint: string, options: any): (any?, error?)
    if endpoint:match("^https://127%.0%.0%.1:%d+/search%-console/") then
        endpoint = endpoint:gsub("^https:", "http:")
    end
    if endpoint:find("transport-error.example", 1, true) then
        return nil, errors.new({kind = errors.UNAVAILABLE, message = "Fixture transport unavailable for " .. options.headers.Authorization, retryable = true,
            details = {code = "fixture_transport_unavailable", retry_after_ms = 250,
                upstream = options.headers.Authorization}})
    end
    if endpoint:find("deadline.example", 1, true) then
        return {status_code = 200, body = json.encode({timeout = options.timeout, max_response_body = options.max_response_body})}, nil
    end
    if endpoint:find("private.example", 1, true) then
        endpoint = endpoint:gsub("127%.0%.0%.1", "127.0.0.2"):gsub("private%.example", "empty.example")
    end
    if endpoint:find("https://sheets.googleapis.com/", 1, true) == 1 then
        if endpoint:find("/values/", 1, true) then
            return {status_code = 200, body = json.encode({range = "Sheet1!A1:A2", values = {{"Value"}, {"imported"}}})}, nil
        end
        return {status_code = 200, body = json.encode({sheets = {{data = {{rowData = {}}}}}})}, nil
    end
    if endpoint:find("https://gmail.googleapis.com/gmail/v1/users/me/", 1, true) == 1 then
        local auth = type(options) == "table" and type(options.headers) == "table" and tostring(options.headers.Authorization or "") or ""
        local res = handle_gmail_mailbox_fixture(endpoint, auth)
        if res then return res, nil end
    end
    if endpoint:find("https://transport-ads-fixture.example/", 1, true) == 1 then
        local headers = type(options) == "table" and type(options.headers) == "table" and options.headers or {}
        if endpoint:find("/echo", 1, true) then
            return {
                status_code = 200,
                body = json.encode({
                    authorization = headers.Authorization,
                    developer_token = headers["developer-token"],
                    login_customer_id = headers["login-customer-id"],
                    timeout = options.timeout,
                }),
            }, nil
        end
        if endpoint:find("/err-timeout", 1, true) then
            local dev_tok = tostring(headers["developer-token"] or "")
            local url_enc = dev_tok:gsub("[^%w%-%_%.%~]", function(b) return string.format("%%%02X", string.byte(b)) end)
            local json_esc = dev_tok:gsub("/", "\\/")
            return nil, errors.new({
                kind = errors.TIMEOUT,
                retryable = true,
                message = "request timed out raw=" .. dev_tok .. " enc=" .. url_enc .. " esc=" .. json_esc,
                details = {
                    code = "upstream_timeout",
                    leaked_raw = dev_tok,
                    leaked_enc = url_enc,
                    leaked_esc = json_esc,
                    retry_after_ms = 1500,
                },
            })
        end
        if endpoint:find("/err-ratelimit", 1, true) then
            local dev_tok = tostring(headers["developer-token"] or "")
            local lower_enc = dev_tok:gsub("[^%w%-%_%.%~]", function(b) return string.format("%%%02x", string.byte(b)) end)
            return nil, errors.new({
                kind = errors.RATE_LIMITED,
                retryable = true,
                message = "throttled for " .. dev_tok .. " and " .. lower_enc,
                details = { code = "rate_limited", retry_after_ms = 4200, secret_ref = lower_enc },
            })
        end
        if endpoint:find("/http-403", 1, true) then
            local dev_tok = tostring(headers["developer-token"] or "")
            local url_enc = dev_tok:gsub("[^%w%-%_%.%~]", function(b) return string.format("%%%02X", string.byte(b)) end)
            local json_esc = dev_tok:gsub("/", "\\/")
            return {
                status_code = 403,
                body = '{"error":{"code":403,"message":"Invalid raw ' .. dev_tok .. ' enc ' .. url_enc .. ' esc ' .. json_esc .. '"}}',
            }, nil
        end
    end
    if endpoint:find("https://googleads.googleapis.com/v26/", 1, true) == 1 then
        local headers = type(options) == "table" and type(options.headers) == "table" and options.headers or {}
        if headers.Authorization ~= "Bearer ads-live-tok" or headers["developer-token"] ~= "ads-live-dev-tok-999" then
            return {
                status_code = 401,
                body = json.encode({ error = { code = 401, message = "Unauthorized" } }),
            }, nil
        end
        if endpoint == "https://googleads.googleapis.com/v26/customers:listAccessibleCustomers" then
            return {
                status_code = 200,
                body = json.encode({ resourceNames = { "customers/1234567890" } }),
            }, nil
        end
        if endpoint == "https://googleads.googleapis.com/v26/customers/1234567890/googleAds:search" then
            return {
                status_code = 200,
                body = json.encode({
                    results = {
                        {
                            campaign = {
                                resourceName = "customers/1234567890/campaigns/555",
                                id = "555",
                                name = "Live Narrow Campaign",
                                status = "ENABLED",
                                startDateTime = "2026-01-01 00:00:00",
                            },
                            campaignBudget = {
                                resourceName = "customers/1234567890/campaignBudgets/777",
                                id = "777",
                                amountMicros = "25000000",
                            },
                        },
                    },
                }),
            }, nil
        end
        if endpoint == "https://googleads.googleapis.com/v26/customers/1234567890/campaigns:mutate" then
            return {
                status_code = 200,
                body = json.encode({
                    results = { { resourceName = "customers/1234567890/campaigns/555" } },
                }),
            }, nil
        end
        if endpoint == "https://googleads.googleapis.com/v26/customers/1234567890/campaignBudgets:mutate" then
            return {
                status_code = 200,
                body = json.encode({
                    results = { { resourceName = "customers/1234567890/campaignBudgets/777" } },
                }),
            }, nil
        end
    end
    if endpoint:find("googleapis.com", 1, true) then error("Unexpected Google HTTP request in test") end
    return http_client.request(method, endpoint, options)
end}
