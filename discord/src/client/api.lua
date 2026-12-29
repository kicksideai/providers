local redaction = require("credential_redaction")
local capacity_http = require("capacity_http")
local http_client = require("http_client")
local json = require("json")
local time = require("time")
local types = require("types")

local M = {}
M._http = http_client :: any

-- Discord REST rate limits answer with 429 + a retry window. We honour it with a
-- bounded retry so a burst (e.g. an agent sending several messages) backs off
-- rather than hammering and risking a global limit / Cloudflare ban.
local MAX_RETRIES = 3
local DEFAULT_TIMEOUT_SECS = 30
local MAX_RESPONSE_BODY = 10 * 1024 * 1024

local function resolve_timeout(deadline: any): (string?, error?)
    if type(deadline) ~= "string" or deadline == "" then
        return tostring(DEFAULT_TIMEOUT_SECS) .. "s", nil
    end
    local parsed, parse_err = time.parse(time.RFC3339, deadline)
    if parse_err or not parsed then
        return nil, errors.new({ kind = errors.INVALID, message = "Invalid caller deadline" })
    end
    local remaining = math.min(DEFAULT_TIMEOUT_SECS, math.floor(parsed:sub(time.now()):seconds()))
    if remaining < 1 then
        return nil, errors.new({ kind = errors.TIMEOUT, message = "Discord request deadline elapsed" })
    end
    return tostring(remaining) .. "s", nil
end

-- retry_after_ms(response): the 429 wait from the JSON body's retry_after
-- (seconds, possibly fractional) or the Retry-After header, clamped to a sane
-- ceiling. Pure, so it is unit-tested.
function M.retry_after_ms(response: any): number
    local secs: number? = nil
    if response and type((response :: any).body) == "string" and (response :: any).body ~= "" then
        local parsed = json.decode((response :: any).body :: string)
        if type(parsed) == "table" and type((parsed :: any).retry_after) == "number" then
            secs = ((parsed :: any).retry_after :: number)
        end
    end
    if secs == nil and response and type((response :: any).headers) == "table" then
        local h = (response :: any).headers["Retry-After"] or (response :: any).headers["retry-after"]
        secs = tonumber(h)
    end
    local ms = math.floor((secs or 1) * 1000)
    if ms < 0 then ms = 0 end
    if ms > 60000 then ms = 60000 end
    return ms
end

local function encode_segment(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end
M.encode_segment = encode_segment

local function build_url(path: string, query: { [string]: any }?): string
    local url = types.api_base() .. path
    if query and next(query) then
        local params: { string } = {}
        for key, value in pairs(query) do
            if value ~= nil then
                params[#params + 1] = tostring(key) .. "=" .. encode_segment(tostring(value))
            end
        end
        if #params > 0 then url = url .. "?" .. table.concat(params, "&") end
    end
    return url
end
M.build_url = build_url

function M.headers(bot_token: string): { [string]: string }
    return {
        ["Authorization"] = "Bot " .. bot_token,
        ["Accept"] = "application/json",
        ["Content-Type"] = "application/json",
        ["User-Agent"] = "KickSide Discord Provider (https://wippy.ai, 0.1.0)",
    }
end

-- extract_error(response) -> (message, status_code, body): bounded Discord error
-- summary. Suppresses raw 5xx and non-JSON upstream bodies so internal/proxy
-- payloads are never forwarded to callers.
local function status_error_message(status_code: integer): string
    if status_code == 401 then return "unauthorized" end
    if status_code == 403 then return "forbidden" end
    if status_code == 404 then return "not found" end
    if status_code == 429 then return "rate limited" end
    if status_code >= 500 then return "Discord server error (HTTP " .. tostring(status_code) .. ")" end
    if status_code > 0 then return "Discord request failed (HTTP " .. tostring(status_code) .. ")" end
    return "request failed"
end

function M.extract_error(response: any): (string, integer, any)
    local status_code = (response and response.status_code or 0) :: integer
    local fallback = status_error_message(status_code)
    if status_code >= 500 then
        return fallback, status_code, nil
    end

    local message = fallback
    local data: any = nil
    if response and type(response.body) == "string" and response.body ~= "" then
        local parsed: any = json.decode(response.body :: string)
        if type(parsed) == "table" then
            if type(parsed.code) == "number" then
                data = { code = parsed.code }
            end
            local raw_msg = type(parsed.message) == "string" and parsed.message
                or (type(parsed.error) == "string" and parsed.error or nil)
            if raw_msg and raw_msg ~= "" then
                message = raw_msg:sub(1, 200)
            end
        end
    end
    return message, status_code, data
end

-- A Discord answer is a Result (failed answers carry Discord's message, status and
-- error body); a request that cannot be encoded or sent is a typed error.
-- A payload with files goes out as multipart: the message as payload_json and
-- each file as files[n], announced in its attachments.
local function set_body(opts: any, body: any): error?
    local files = type(body) == "table" and body.files or nil
    local message = body
    if files then
        local parts: { any } = {}
        local attachments: { any } = {}
        message = {}
        for key, value in pairs(body) do
            if key ~= "files" then message[key] = value end
        end
        for index, file in ipairs(files :: { any }) do
            parts[index] = { name = "files[" .. tostring(index - 1) .. "]", filename = file.filename,
                content = file.content, content_type = file.content_type }
            attachments[index] = { id = index - 1, filename = file.filename }
        end
        message.attachments = attachments
        opts.files = parts
        opts.headers["Content-Type"] = nil
    end
    local encoded, encode_err = json.encode(message)
    if encode_err then return errors.wrap(encode_err, "Discord request body is not serializable") end
    if files then
        opts.form = { payload_json = encoded :: string }
    else
        opts.body = encoded :: string
    end
    return nil
end

local send_request = capacity_http.wrap(function(conn: types.Conn, method: string, path: string, body: any?, query: { [string]: any }?, max_retries: number): (types.Result?, error?)
    if conn.component_id then max_retries = 0 end
    local timeout_str, timeout_err = resolve_timeout((conn :: any).deadline)
    if timeout_err or not timeout_str then return nil, timeout_err end
    local opts: { headers: { [string]: string }, body: string?, form: { [string]: string }?, files: { any }?, timeout: string, max_response_body: number } = {
        headers = M.headers(conn.bot_token),
        timeout = timeout_str,
        max_response_body = MAX_RESPONSE_BODY,
    }
    if body ~= nil then
        local body_err = set_body(opts, body)
        if body_err then return nil, body_err end
    end

    local url = build_url(path, query)
    for attempt = 0, max_retries do
        local redact = redaction.new(conn.bot_token)
        local response, err = M._http.request(method, url, opts)
        if err then return nil, redact.wrap(err, "Discord " .. method .. " " .. path .. " request failed") end

        if response and response.status_code >= 200 and response.status_code < 300 then
            local data: any = nil
            if response.body and response.body ~= "" then
                local parsed, decode_err = json.decode(response.body :: string)
                if decode_err or parsed == nil then
                    data = response.body
                else
                    data = parsed
                end
            end
            return { success = true, data = data, status_code = response.status_code :: integer }
        end

        -- 429: honour the rate-limit window and retry a bounded number of times.
        if response and response.status_code == 429 and attempt < max_retries then
            time.sleep(tostring(M.retry_after_ms(response)) .. "ms")
        else
            local message, code, error_body = M.extract_error(response)
            local result: types.Result = { success = false, error = redact.text(message), status_code = code, data = redact.value(error_body) }
            -- A final 429 carries the provider wait so no-retry callers can hand
            -- it to a durable scheduler (the data-sync poller's retry_after_ms).
            if code == 429 then result.retry_after_ms = M.retry_after_ms(response) end
            return result
        end
    end

    return { success = false, error = "rate limited after retries", status_code = 429 }
end)

-- Every channel route passes here, so a connection that names its channels
-- reaches no other one.
local function do_request(conn: types.Conn, method: string, path: string, body: any?, query: { [string]: any }?, max_retries: number): (types.Result?, error?)
    local channel_id = path:match("^/channels/([^/]+)")
    if channel_id and not types.channel_allowed(conn.channel_ids, channel_id) then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, retryable = false,
            message = "This Discord connection may not use channel " .. channel_id,
            details = { reason = "channel_not_allowed" } })
    end
    return send_request(conn, method, path, body, query, max_retries)
end

function M.request_json(conn: types.Conn, method: string, path: string, body: any?, query: { [string]: any }?): (types.Result?, error?)
    return do_request(conn, method, path, body, query, MAX_RETRIES)
end

-- Single-attempt request for durable callers (data-sync source/sink): a 429 is
-- returned immediately with retry_after_ms instead of sleeping in-process, so the
-- engine reschedules past the wait.
function M.request_json_once(conn: types.Conn, method: string, path: string, body: any?, query: { [string]: any }?): (types.Result?, error?)
    return do_request(conn, method, path, body, query, 0)
end

function M.get(conn: types.Conn, path: string, query: { [string]: any }?): (types.Result?, error?)
    return M.request_json(conn, "GET", path, nil, query)
end

function M.post(conn: types.Conn, path: string, body: any?): (types.Result?, error?)
    return M.request_json(conn, "POST", path, body, nil)
end

function M.patch(conn: types.Conn, path: string, body: any?): (types.Result?, error?)
    return M.request_json(conn, "PATCH", path, body, nil)
end

function M.test_connection(conn: types.Conn): (types.Result?, error?)
    return M.get(conn, "/users/@me", nil)
end

function M.get_application(conn: types.Conn): (types.Result?, error?)
    return M.get(conn, "/oauth2/applications/@me", nil)
end

-- Discord pages guilds with limit (1-200, default 200) and an after id cursor.
function M.list_current_user_guilds(conn: types.Conn, opts: { limit: number?, after: string? }?): (types.Result?, error?)
    local o = opts or {}
    local query: { [string]: any } = {}
    if o.limit ~= nil then
        local n = math.floor(tonumber(o.limit) or 200)
        if n < 1 then n = 1 elseif n > 200 then n = 200 end
        query.limit = tostring(n)
    end
    if type(o.after) == "string" and o.after ~= "" then query.after = o.after end
    return M.get(conn, "/users/@me/guilds", query)
end

function M.list_guild_channels(conn: types.Conn, guild_id: string): (types.Result?, error?)
    local result, err = M.get(conn, "/guilds/" .. encode_segment(guild_id) .. "/channels", nil)
    if err or not result or not result.success or not conn.channel_ids or type(result.data) ~= "table" then
        return result, err
    end
    local listed: { any } = {}
    for _, channel in ipairs(result.data :: { any }) do
        if types.channel_allowed(conn.channel_ids, tostring(channel.id)) then listed[#listed + 1] = channel end
    end
    result.data = listed
    return result, nil
end

function M.send_channel_message(conn: types.Conn, channel_id: string, payload: any): (types.Result?, error?)
    return M.post(conn, "/channels/" .. encode_segment(channel_id) .. "/messages", payload)
end

function M.edit_channel_message(conn: types.Conn, channel_id: string, message_id: string, payload: any): (types.Result?, error?)
    return M.patch(conn, "/channels/" .. encode_segment(channel_id) .. "/messages/" .. encode_segment(message_id), payload)
end

function M.get_guild(conn: types.Conn, guild_id: string): (types.Result?, error?)
    return M.get(conn, "/guilds/" .. encode_segment(guild_id), { with_counts = "true" } :: { [string]: any })
end

function M.get_channel(conn: types.Conn, channel_id: string): (types.Result?, error?)
    return M.get(conn, "/channels/" .. encode_segment(channel_id), nil)
end

function M.get_channel_message(conn: types.Conn, channel_id: string, message_id: string): (types.Result?, error?)
    return M.get(conn, "/channels/" .. encode_segment(channel_id) .. "/messages/" .. encode_segment(message_id), nil)
end

-- Recent messages, newest first. Discord caps limit at 100; before is the
-- message id cursor for older pages.
function M.get_channel_messages(conn: types.Conn, channel_id: string, limit: any, before: string?): (types.Result?, error?)
    local n = tonumber(limit) or 20
    if n < 1 then n = 1 elseif n > 100 then n = 100 end
    local query: { [string]: any } = { limit = tostring(math.floor(n)) }
    if type(before) == "string" and before ~= "" then query.before = before end
    return M.get(conn, "/channels/" .. encode_segment(channel_id) .. "/messages", query)
end

-- Message listing for the data-sync source: single attempt (no in-process 429
-- sleep) with optional `after` (forward pagination) or `before` (backward edit
-- sweep) snowflake anchor. Discord caps limit at 100 and answers newest-first.
function M.list_channel_messages(conn: types.Conn, channel_id: string, opts: { limit: number?, after: string?, before: string? }?): (types.Result?, error?)
    local o = opts or {}
    local n = tonumber(o.limit) or 50
    if n < 1 then n = 1 elseif n > 100 then n = 100 end
    local query: { [string]: any } = { limit = tostring(math.floor(n)) }
    if type(o.after) == "string" and o.after ~= "" then query.after = o.after end
    if type(o.before) == "string" and o.before ~= "" then query.before = o.before end
    return M.request_json_once(conn, "GET", "/channels/" .. encode_segment(channel_id) .. "/messages", nil, query)
end

-- Single-attempt write variants for the data-sync sink; a 429 surfaces
-- retry_after_ms instead of sleeping.
function M.send_channel_message_once(conn: types.Conn, channel_id: string, payload: any): (types.Result?, error?)
    return M.request_json_once(conn, "POST", "/channels/" .. encode_segment(channel_id) .. "/messages", payload, nil)
end

function M.edit_channel_message_once(conn: types.Conn, channel_id: string, message_id: string, payload: any): (types.Result?, error?)
    return M.request_json_once(conn, "PATCH", "/channels/" .. encode_segment(channel_id) .. "/messages/" .. encode_segment(message_id), payload, nil)
end

function M.delete_channel_message(conn: types.Conn, channel_id: string, message_id: string): (types.Result?, error?)
    return M.request_json_once(conn, "DELETE", "/channels/" .. encode_segment(channel_id) .. "/messages/" .. encode_segment(message_id), nil, nil)
end

-- Add the bot's reaction to a message. `emoji` is a unicode char or a custom
-- "name:id"; it is path-encoded for the reactions route.
function M.add_reaction(conn: types.Conn, channel_id: string, message_id: string, emoji: string): (types.Result?, error?)
    return M.request_json(conn, "PUT",
        "/channels/" .. encode_segment(channel_id)
        .. "/messages/" .. encode_segment(message_id)
        .. "/reactions/" .. encode_segment(emoji) .. "/@me", nil, nil)
end

-- Show the bot's typing indicator (~10s) while composing a reply.
function M.trigger_typing(conn: types.Conn, channel_id: string): (types.Result?, error?)
    return M.request_json(conn, "POST", "/channels/" .. encode_segment(channel_id) .. "/typing", nil, nil)
end


return M
