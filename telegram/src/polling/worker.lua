local text_trim = require("text_trim").trim
local component = require("component")
local time = require("time")
local channel = require("channel")
local logger = require("logger")
local api = require("api")

local M = {}

local DM_DISPATCH_PROC_ID = "kickside.telegram.polling:dm_dispatch_proc"
local CHANNEL_DISPATCH_PROC_ID = "kickside.telegram.polling:channel_dispatch_proc"
local log = logger:named("telegram.polling.worker")

local function trim(value: any): string
    if type(value) ~= "string" then value = tostring(value or "") end
    return text_trim(value)
end

local function chat_type(update: any): string
    local msg = type(update) == "table" and ((update :: any).message or (update :: any).channel_post) or nil
    local chat = type(msg) == "table" and (msg :: any).chat or nil
    return type(chat) == "table" and trim((chat :: any).type) or ""
end

local function dispatch(args: any, update: any): boolean
    local proc_id = chat_type(update) == "private" and DM_DISPATCH_PROC_ID or CHANNEL_DISPATCH_PROC_ID
    local pid, err = process.spawn(proc_id, args.host :: string, {
        component_id = args.component_id,
        update = update,
    })
    if not pid then
        log:warn("telegram update dispatch spawn failed", { error = tostring(err), component_id = args.component_id })
        return false
    end
    return true
end

local function is_cancel(event: any): boolean
    return type(event) == "table" and (event :: any).kind == process.event.CANCEL
end

local function wait_or_stop(events_ch: any, duration: string): boolean
    local timer = time.after(duration)
    while true do
        local r = channel.select({ events_ch:case_receive(), timer:case_receive() })
        if r.channel == timer then return false end
        if is_cancel(r.value) then return true end
    end
end

local function ensure_webhook_deleted(client: any, conn: any, events_ch: any, wait_fn: any): boolean
    while true do
        local res, err = client.delete_webhook(conn)
        if err == nil and type(res) == "table" and (res :: any).success == true then
            return true
        end
        local detail = err ~= nil and tostring(err)
            or (type(res) == "table" and tostring((res :: any).error or "unknown") or "unknown")
        log:warn("telegram deleteWebhook failed; retrying before polling", {
            component_id = conn.component_id,
            error = detail,
        })
        if wait_fn(events_ch, "5s") then return false end
    end
end

local function load_persisted_offset(component_id: string): number?
    if component_id == "" then return nil end
    local rows, err = component.query({
        component_ids = { component_id },
        include = { meta = true },
        limit = 1,
    })
    if err or type(rows) ~= "table" or type(rows[1]) ~= "table" then return nil end
    local meta = (rows[1] :: any).meta
    local raw = type(meta) == "table" and tonumber((meta :: any).polling_offset) or nil
    if raw and raw == raw and raw >= 0 and raw < math.huge and raw == math.floor(raw) then
        return raw
    end
    return nil
end

local function save_persisted_offset(component_id: string, offset: number): (boolean, any?)
    if component_id == "" then return false, "component_id is empty" end
    return component.set_runtime_meta(component_id, { polling_offset = offset })
end

function M._run_loop(conn: any, args: any, events_ch: any, deps: any?): number?
    local d = type(deps) == "table" and deps or {}
    local client = d.api or api
    local dispatch_fn = d.dispatch or dispatch
    local wait_fn = d.wait_or_stop or wait_or_stop
    local load_offset_fn = d.load_offset or load_persisted_offset
    local save_offset_fn = d.save_offset or save_persisted_offset
    local offset: number? = d.initial_offset
    if offset == nil then
        offset = load_offset_fn(conn.component_id)
    end
    local persisted_offset: number? = offset

    if not ensure_webhook_deleted(client, conn, events_ch, wait_fn) then
        return offset
    end
    log:info("telegram polling worker started", { component_id = conn.component_id, initial_offset = offset })

    while true do
        local poll_ch = channel.new(1)
        coroutine.spawn(function()
            local res, err = client.get_updates(conn, { offset = offset, timeout = 25 })
            poll_ch:send({ result = res, err = err })
        end)

        -- Wait until the in-flight getUpdates completes or CANCEL arrives.
        -- Non-CANCEL events must NOT break out of this select and spawn a second
        -- concurrent getUpdates call (which triggers Telegram 409 Conflict).
        local payload: any = nil
        local cancelled = false
        while true do
            local selected = channel.select({ events_ch:case_receive(), poll_ch:case_receive() })
            if selected.channel == events_ch then
                if is_cancel(selected.value) then
                    cancelled = true
                    break
                end
            else
                payload = type(selected.value) == "table" and (selected.value :: any) or {}
                break
            end
        end
        if cancelled then break end

        local result = payload.result
        local poll_err = payload.err
        if poll_err ~= nil or type(result) ~= "table" or result.success ~= true then
            local status = type(result) == "table" and tonumber((result :: any).status_code) or nil
            local detail = poll_err ~= nil and tostring(poll_err)
                or (type(result) == "table" and tostring(result.error or "unknown") or "unknown")
            log:warn("telegram getUpdates failed", { error = detail, status_code = status })
            if wait_fn(events_ch, "5s") then break end
            if status == 409 then
                if not ensure_webhook_deleted(client, conn, events_ch, wait_fn) then break end
            end
        else
            local updates = type(result.data) == "table" and result.data or {}
            for _, update in ipairs(updates) do
                if not dispatch_fn(args, update) then
                    break
                end
                local update_id = type(update) == "table" and tonumber((update :: any).update_id) or nil
                if update_id then offset = update_id + 1 end
            end
            if offset ~= nil and offset ~= persisted_offset then
                local saved, save_err = save_offset_fn(conn.component_id, offset)
                if saved then
                    persisted_offset = offset
                else
                    log:warn("telegram polling offset persist failed", {
                        component_id = conn.component_id,
                        offset = offset,
                        error = tostring(save_err),
                    })
                end
            end
        end
    end

    log:info("telegram polling worker stopped", { component_id = conn.component_id })
    return offset
end

function M.main(args: any)
    args = type(args) == "table" and args or {}
    local context, context_err = component.get_private_runtime_context(args.component_id)
    if context_err then return nil, context_err end
    local token = trim(context and context.bot_token)
    if token == "" then
        log:error("telegram polling worker requires a bot_token")
        return
    end
    local conn = { component_id = trim(args.component_id), bot_token = token }
    local events_ch = process.events()
    M._run_loop(conn, args, events_ch)
end

M._chat_type = chat_type

return M
