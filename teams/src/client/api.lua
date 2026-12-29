-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Microsoft Teams Bot Framework v3 REST client with strict serviceUrl validation,
-- bounded responses, and secret/token redaction.

local http_client = require("http_client")
local json = require("json")
local time = require("time")
local url_guard = require("url_guard")
local auth = require("auth")

local M = {}
M._http = http_client

M.MAX_RESPONSE_BYTES = 512 * 1024
M.MAX_MESSAGE_LENGTH = 28000
M.DEFAULT_TIMEOUT = "20s"

local function redact(text: string, secrets: { string }): string
    local out = text
    for _, s in ipairs(secrets) do
        if type(s) == "string" and #s >= 4 then
            local esc = s:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
            out = out:gsub(esc, "[REDACTED]")
        end
    end
    return out
end

local function resolve_timeout(deadline: string?): string?
    if type(deadline) ~= "string" or deadline == "" then return M.DEFAULT_TIMEOUT end
    local parsed, err = time.parse(time.RFC3339, deadline)
    if err or not parsed then return M.DEFAULT_TIMEOUT end
    local rem = parsed:sub(time.now()):seconds()
    if rem <= 0 then return nil end
    return tostring(math.max(1, math.min(30, math.floor(rem)))) .. "s"
end

local function request(conn: any, method: string, url: string, body: any?, deadline: string?): (any?, error?)
    local timeout = resolve_timeout(deadline)
    if not timeout then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Teams request deadline elapsed", retryable = true })
    end
    local token, tok_err = auth.get_token({
        tenant_id = conn.tenant_id,
        app_id = conn.app_id,
        app_secret = conn.app_secret,
    })
    if not token then return nil, tok_err end

    local secrets: { string } = { conn.app_secret, token :: string }
    local headers: { [string]: string } = {
        ["Authorization"] = "Bearer " .. (token :: string),
        ["Accept"] = "application/json",
        ["User-Agent"] = "kickside-teams-provider",
    }
    local opts: { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string } = {
        headers = headers,
        timeout = timeout,
        max_response_body = M.MAX_RESPONSE_BYTES,
    }
    if body ~= nil then
        local enc, enc_err = json.encode(body)
        if enc_err then return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode Teams activity JSON" }) end
        opts.body = enc
        headers["Content-Type"] = "application/json"
    end

    local reply, req_err = M._http.request(method, url, opts)
    if req_err then
        if errors.is(req_err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Teams request blocked by outbound security policy" })
        end
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Teams transport failed: " .. redact(tostring(req_err), secrets) })
    end
    if not reply then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Teams returned no response" })
    end
    local status = tonumber(reply.status_code) or 0
    if status >= 300 and status < 400 then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Teams API redirects are not permitted" })
    end
    if type(reply.url) == "string" and reply.url ~= "" then
        if not url_guard.same_origin(reply.url, url) then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Teams API redirected to an untrusted origin" })
        end
    end
    local raw = type(reply.body) == "string" and (reply.body :: string) or ""
    local safe_raw = redact(raw, secrets)
    local parsed: any = nil
    if safe_raw ~= "" then
        local d, d_err = json.decode(safe_raw)
        if not d_err then parsed = d end
    end
    if status < 200 or status >= 300 then
        local details: any = nil
        if status >= 400 and status < 500 and type(parsed) == "table"
            and type((parsed :: any).error) == "table"
            and type(((parsed :: any).error :: any).code) == "string" then
            details = { code = (((parsed :: any).error :: any).code :: string):sub(1, 64) }
        end
        return {
            success = false,
            status_code = status,
            error = "Teams API error (HTTP " .. tostring(status) .. ")",
            details = details,
        }, nil
    end
    return {
        success = true,
        status_code = status,
        data = parsed,
    }, nil
end

function M.send_activity(conn: any, service_url: string, conversation_id: string, text: string, reply_to_id: string?, deadline: string?): (any?, error?)
    local base, u_err = url_guard.validate_service_url(service_url)
    if not base then return nil, u_err end
    local cid, c_err = url_guard.validate_path_id(conversation_id, "conversation_id")
    if not cid then return nil, c_err end
    if type(text) ~= "string" or text == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Message text is required" })
    end
    if #text > M.MAX_MESSAGE_LENGTH then
        return nil, errors.new({ kind = errors.INVALID, message = "Teams message exceeds maximum length (28000 bytes)" })
    end
    local payload: { [string]: any } = {
        type = "message",
        text = text,
        textFormat = "markdown",
    }
    local path = "/v3/conversations/" .. url_guard.encode_component(cid :: string) .. "/activities"
    if type(reply_to_id) == "string" and reply_to_id ~= "" then
        local rid, r_err = url_guard.validate_path_id(reply_to_id, "reply_to_id")
        if not rid then return nil, r_err end
        payload.replyToId = rid
        path = path .. "/" .. url_guard.encode_component(rid :: string)
    end
    return request(conn, "POST", (base :: string) .. path, payload, deadline)
end

function M.update_activity(conn: any, service_url: string, conversation_id: string, activity_id: string, text: string, deadline: string?): (any?, error?)
    local base, u_err = url_guard.validate_service_url(service_url)
    if not base then return nil, u_err end
    local cid, c_err = url_guard.validate_path_id(conversation_id, "conversation_id")
    if not cid then return nil, c_err end
    local aid, a_err = url_guard.validate_path_id(activity_id, "activity_id")
    if not aid then return nil, a_err end
    if type(text) ~= "string" or text == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Message text is required" })
    end
    if #text > M.MAX_MESSAGE_LENGTH then
        return nil, errors.new({ kind = errors.INVALID, message = "Teams message exceeds maximum length (28000 bytes)" })
    end
    local url = (base :: string) .. "/v3/conversations/" .. url_guard.encode_component(cid :: string)
        .. "/activities/" .. url_guard.encode_component(aid :: string)
    return request(conn, "PUT", url, { id = aid, type = "message", text = text, textFormat = "markdown" }, deadline)
end

function M.get_conversations(conn: any, service_url: string, continuation_token: string?, deadline: string?): (any?, error?)
    local base, u_err = url_guard.validate_service_url(service_url)
    if not base then return nil, u_err end
    local url = (base :: string) .. "/v3/conversations"
    if type(continuation_token) == "string" and continuation_token ~= "" then
        url = url .. "?continuationToken=" .. url_guard.encode_component(continuation_token)
    end
    return request(conn, "GET", url, nil, deadline)
end

function M.get_members(conn: any, service_url: string, conversation_id: string, deadline: string?): (any?, error?)
    local base, u_err = url_guard.validate_service_url(service_url)
    if not base then return nil, u_err end
    local cid, c_err = url_guard.validate_path_id(conversation_id, "conversation_id")
    if not cid then return nil, c_err end
    local url = (base :: string) .. "/v3/conversations/" .. url_guard.encode_component(cid :: string) .. "/members"
    return request(conn, "GET", url, nil, deadline)
end

return M
