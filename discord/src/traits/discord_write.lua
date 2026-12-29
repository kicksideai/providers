local ctx = require("ctx")
local transport = require("transport")
local api = require("api")
local types = require("types")
local tool_result = require("tool_result")
local files = require("files")

-- DiscordWrite -- write access for agents: send_message, add_reaction,
-- trigger_typing. The connection arrives in the trait context (ctx.connection_id),
-- same as DiscordRead.
local M = {}
M._transport = transport :: any
M._api = api :: any
M._files = files :: any

local VALID = { send_message = true, add_reaction = true, trigger_typing = true }

local trim = require("text_trim").trim

local function open(): (any?, error?)
    return M._transport.connect(ctx.get("connection_id") :: string?, true)
end

-- A failed Discord answer is the tool's domain error carrying only safe
-- status diagnostics (never raw 5xx or arbitrary upstream bodies).
local function discord_error(r: any): any
    local status = tonumber(type(r) == "table" and r.status_code or nil) or 0
    local extra: { [string]: any } = {}
    if status > 0 then extra.status_code = status end
    if status >= 400 and status < 500 and type(r) == "table" and type(r.data) == "table" and type(r.data.code) == "number" then
        extra.data = { code = r.data.code }
    end
    local msg = status >= 500 and ("Discord server error (HTTP " .. tostring(status) .. ")")
        or (type(r) == "table" and r.error or "Discord request failed")
    return tool_result.domain_error(msg, extra)
end

function M.handler(args: any): (any?, error?)
    args = type(args) == "table" and args or {}
    local action = trim(args.action)
    if action == "" then return tool_result.domain_error("action is required (send_message, add_reaction, trigger_typing)") end
    if not VALID[action] then return tool_result.domain_error("unknown action '" .. action .. "'") end

    local channel_id = trim(args.channel_id)
    if channel_id == "" then return tool_result.domain_error("channel_id is required") end

    local content = trim(args.content or args.text)
    local upload_ids = action == "send_message" and args.upload_ids or nil
    if action == "send_message" then
        if upload_ids ~= nil and type(upload_ids) ~= "table" then
            return tool_result.domain_error("upload_ids must be a list of upload ids")
        end
        if content == "" and (type(upload_ids) ~= "table" or #upload_ids == 0) then
            return tool_result.domain_error("content is required for send_message without upload_ids")
        end
        if #content > types.MESSAGE_MAX_LENGTH then
            return tool_result.domain_error("message exceeds " .. tostring(types.MESSAGE_MAX_LENGTH) .. " characters")
        end
    elseif action == "add_reaction" then
        if trim(args.message_id) == "" then return tool_result.domain_error("message_id is required for add_reaction") end
        if trim(args.emoji) == "" then return tool_result.domain_error("emoji is required for add_reaction") end
    end

    local conn, conn_err = open()
    if conn_err then return nil, conn_err end

    if action == "send_message" then
        local payload: { [string]: any } = { content = content }
        if upload_ids ~= nil and not (type(upload_ids) == "table" and #upload_ids == 0) then
            local loaded, refusal, load_err = M._files.load(upload_ids)
            if refusal then return tool_result.domain_error(refusal) end
            if load_err then return nil, load_err end
            payload.files = loaded
        end
        local r, err = M._api.send_channel_message(conn, channel_id, payload)
        if err then return nil, err end
        if not r.success then return discord_error(r) end
        if type(r.data) ~= "table" or r.data.id == nil then
            return tool_result.domain_error("Discord returned an unexpected response payload")
        end
        return { success = true, action = action, result = "created", channel_id = channel_id,
            message_id = r.data.id, message = r.data }

    elseif action == "add_reaction" then
        local r, err = M._api.add_reaction(conn, channel_id, trim(args.message_id), trim(args.emoji))
        if err then return nil, err end
        if not r.success then return discord_error(r) end
        return { success = true, action = action, result = "updated", channel_id = channel_id, message_id = trim(args.message_id), emoji = trim(args.emoji) }
    end

    -- trigger_typing
    local r, err = M._api.trigger_typing(conn, channel_id)
    if err then return nil, err end
    if not r.success then return discord_error(r) end
    return { success = true, action = action, result = "rendered", channel_id = channel_id }
end

return M
