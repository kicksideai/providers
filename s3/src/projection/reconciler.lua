-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Single-writer node-local actor & periodic reconciler for kickside/s3 projected storage.
-- Because registry.overlay and env.storage.memory are node-local and env.set requires the
-- env.variable entry to exist before overlay deletion, ALL node-local mutations
-- (sync_connection, remove_connection, reconcile_once / prune_orphans) are strictly
-- serialized through this single process registered under process.registry.LOCAL.

local channel = require("channel")
local events = require("events")
local logger = require("logger")
local time = require("time")
local component = require("component")
local storage_projection = require("storage_projection")

local M = {}
M._component = component
M._projection = storage_projection
M._events = events
M.HUB_NAME = "kickside.s3.projection.reconciler"
M.REQUEST_TOPIC = "projection.request"
M.EVENT_SYSTEM = "kickside.s3.projection"
M.EVENT_KIND = "reconcile"
M.PAGE_SIZE = 100
M.RECONCILE_INTERVAL = "60s"

local log = logger:named("kickside.s3.projection.reconciler")

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function parse_bool(v: any, default_val: boolean): boolean
    if type(v) == "boolean" then return v end
    if type(v) == "string" then
        local lower = trim(v):lower()
        if lower == "true" or lower == "1" then return true end
        if lower == "false" or lower == "0" then return false end
    end
    return default_val
end

local function wait_backoff(events_ch: any, attempt: integer): string?
    local delay_ms = math.min(2000, 250 * (2 ^ math.min(attempt - 1, 3)))
    local timer = time.after(tostring(delay_ms) .. "ms")
    while true do
        local res = channel.select({ events_ch:case_receive(), timer:case_receive() })
        if not res or res.ok == false then return "cancel" end
        if res.channel == timer then return nil end
        local ev = res.value
        if type(ev) == "table" then
            if ev.kind == process.event.OUTDATED then return "outdated" end
            if ev.kind == process.event.CANCEL then return "cancel" end
        end
    end
end

function M.register_hub_local(): (boolean, error?)
    local registered, reg_err = process.registry.register(M.HUB_NAME, nil, process.registry.LOCAL)
    if reg_err or not registered then
        return false, reg_err or errors.new({ kind = errors.INTERNAL, message = "local hub registration failed" })
    end
    return true, nil
end

local function list_all_s3_connections(): ({ any }?, error?)
    local all_rows: { any } = {}
    local after_id: string? = nil

    while true do
        local filter: { [string]: any } = {
            meta = { class = "connection", provider = "s3" },
            include = { private_context = true, meta = true },
            order_by = { field = "component_id", direction = "ASC" },
            limit = M.PAGE_SIZE,
        }
        if after_id then
            filter.after_component_id = after_id
        end

        local page, err = M._component.list_runtime_context(filter)
        if err then return nil, err end
        local rows = type(page) == "table" and (page :: { any }) or {}
        if #rows == 0 then break end

        local last_id: string? = nil
        for _, row in ipairs(rows) do
            all_rows[#all_rows + 1] = row
            if type(row) == "table" then
                local cid = (row :: { [string]: any }).component_id or (row :: { [string]: any }).id
                if type(cid) == "string" and cid ~= "" then
                    last_id = cid
                end
            end
        end

        if #rows < M.PAGE_SIZE or not last_id or last_id == after_id then
            break
        end
        after_id = last_id
    end

    return all_rows, nil
end

-- Internal actor-only reconcile pass (executes directly inside the single-writer actor
-- or under explicit least-privilege probe / unit-test mocks).
function M._reconcile_once_locked(): ({ projected: integer, removed: integer, sync_errors: integer, last_error: string? }?, error?)
    local pre_existing_owners: { [string]: boolean }? = nil
    if type(M._projection.list_projected_connection_ids) == "function" then
        local owners, o_err = M._projection.list_projected_connection_ids()
        if o_err then return nil, o_err end
        pre_existing_owners = owners
    end

    local rows, err = list_all_s3_connections()
    if err or not rows then return nil, err end

    local sync_fn = M._projection._sync_connection_locked or M._projection.sync_connection
    local prune_fn = M._projection._prune_orphans_locked or M._projection.prune_orphans

    local active_projected: { [string]: boolean } = {}
    local projected_count = 0
    local sync_errors = 0
    local last_error: string? = nil

    for _, row in ipairs(rows :: { any }) do
        if type(row) == "table" then
            local rt = row :: { [string]: any }
            local cid = rt.component_id or rt.id
            local is_deleting = rt.deleting_at ~= nil and rt.deleting_at ~= ""
            local pctx = type(rt.private_context) == "table" and rt.private_context or nil
            if type(cid) == "string" and cid ~= "" and pctx and not is_deleting then
                local cfg: { [string]: any } = {}
                for k, v in pairs(pctx :: { [string]: any }) do cfg[k] = v end
                local opted_in = parse_bool(cfg.project_storage_entry, false)
                local res, s_err = sync_fn(cid, cfg)
                if s_err then
                    if errors.is(s_err, errors.INVALID) then
                        log:warn("projected S3 connection configuration invalid; stale entries will be pruned", {
                            component_id = cid,
                            error = tostring(s_err),
                        })
                    else
                        if opted_in then
                            active_projected[cid] = true
                            sync_errors = sync_errors + 1
                            last_error = tostring(s_err)
                        end
                        log:warn("failed to project S3 connection (transient)", {
                            component_id = cid,
                            error = tostring(s_err),
                        })
                    end
                elseif res and res.projected then
                    active_projected[cid] = true
                    projected_count = projected_count + 1
                end
            end
        end
    end

    local removed_count = 0
    if sync_errors == 0 then
        local pruned, p_err = prune_fn(active_projected, pre_existing_owners)
        if p_err then return nil, p_err end
        removed_count = (pruned and type(pruned.deleted_ids) == "table") and #pruned.deleted_ids or 0
    else
        log:warn("skipping orphan pruning due to sync errors during S3 projection reconcile", {
            sync_errors = sync_errors,
        })
    end

    return { projected = projected_count, removed = removed_count, sync_errors = sync_errors, last_error = last_error }, nil
end

-- Public reconcile entrypoint: routes through the single-writer node-local actor
-- (executing directly only inside the actor or when unit-test mocks are installed).
function M.reconcile_once(): ({ projected: integer, removed: integer, sync_errors: integer, last_error: string? }?, error?)
    if M._component ~= component or M._projection ~= storage_projection or storage_projection.is_inside_reconciler_actor() then
        return M._reconcile_once_locked()
    end
    return storage_projection.call_actor({ op = "reconcile" })
end

local function error_reply(request_id: any, err: any): { [string]: any }
    local ok_kind, kind = pcall(function() return (err :: any):kind() end)
    local ok_retry, retryable = pcall(function() return (err :: any):retryable() end)
    return {
        success = false,
        request_id = request_id,
        error = tostring(err),
        error_kind = (ok_kind and type(kind) == "string" and kind ~= "") and kind or errors.INTERNAL,
        retryable = (ok_retry and retryable == true),
    }
end

local function send_reply(msg: { [string]: any }, reply: { [string]: any })
    if type(msg.reply_pid) ~= "string" or msg.reply_pid == ""
        or type(msg.reply_topic) ~= "string" or msg.reply_topic == "" then
        return
    end
    local sent, send_err = process.send(msg.reply_pid, msg.reply_topic, reply)
    if not sent then
        log:warn("S3 projection actor reply undelivered; caller may have exited", {
            reply_pid = msg.reply_pid,
            error = tostring(send_err),
            success = reply.success,
        })
    end
end

local function load_authoritative_s3_row(component_id: string): (any?, error?)
    local rows, err = M._component.list_runtime_context({
        component_ids = { component_id },
        include = { private_context = true, meta = true },
        limit = 1,
    })
    if err then return nil, err end
    if type(rows) ~= "table" then return nil, nil end
    return (rows :: { any })[1], nil
end

local function is_live_s3_connection_row(row: any): (boolean, { [string]: any }?)
    if type(row) ~= "table" then return false, nil end
    local rt = row :: { [string]: any }
    if rt.deleting_at ~= nil and rt.deleting_at ~= "" then
        return false, nil
    end
    local meta = type(rt.meta) == "table" and (rt.meta :: { [string]: any }) or nil
    if not meta or meta.class ~= "connection" or meta.provider ~= "s3" then
        return false, nil
    end
    local pctx = type(rt.private_context) == "table" and (rt.private_context :: { [string]: any }) or nil
    if not pctx then return false, nil end
    local cfg: { [string]: any } = {}
    for k, v in pairs(pctx) do cfg[k] = v end
    return true, cfg
end

local function handle_request(msg: any)
    if type(msg) ~= "table" then return end
    local req = msg :: { [string]: any }
    local op = req.op
    local res: any = nil
    local err: error? = nil

    if op == "sync" then
        local cid = trim(req.component_id)
        if cid == "" then
            err = errors.new({ kind = errors.INVALID, message = "component_id is required for sync" })
        else
            -- DB-authoritative sync: re-read the encrypted DB row inside the actor
            -- (never accepting plaintext cfg/secrets over IPC!).
            local row, load_err = load_authoritative_s3_row(cid)
            if load_err then
                err = load_err
            else
                local live, cfg = is_live_s3_connection_row(row)
                if not live or not cfg then
                    local rem, rem_err = M._projection._remove_connection_locked(cid, nil)
                    if rem_err then
                        err = rem_err
                    else
                        res = {
                            projected = false,
                            deleted_ids = rem and rem.deleted_ids or {},
                        }
                    end
                else
                    res, err = M._projection._sync_connection_locked(cid, cfg)
                end
            end
        end
    elseif op == "remove" then
        local cid = trim(req.component_id)
        if cid == "" then
            err = errors.new({ kind = errors.INVALID, message = "component_id is required for remove" })
        else
            -- DB-authoritative remove guard: refuse to remove an active, non-deleting,
            -- opted-in connection (prevents spoofed IPC nukes; deletable:delete runs after
            -- component teardown sets deleting_at, and disabling projection uses op="sync").
            local row, load_err = load_authoritative_s3_row(cid)
            if load_err then
                err = load_err
            else
                local live, cfg = is_live_s3_connection_row(row)
                if live and cfg and parse_bool(cfg.project_storage_entry, false) then
                    err = errors.new({
                        kind = errors.PERMISSION_DENIED,
                        message = "Refusing to remove active projected S3 connection that is neither deleting nor opted out",
                    })
                else
                    res, err = M._projection._remove_connection_locked(cid, nil)
                end
            end
        end
    elseif op == "reconcile" then
        res, err = M._reconcile_once_locked()
    else
        err = errors.new({ kind = errors.INVALID, message = "Unknown S3 projection actor op: " .. tostring(op) })
    end

    if err then
        send_reply(req, error_reply(req.request_id, err))
    else
        send_reply(req, {
            success = true,
            request_id = req.request_id,
            data = res,
        })
    end
end

function M.main(): any
    local opted, options_err = process.set_options({ upgradable = true })
    if options_err or not opted then
        log:error("S3 projection reconciler upgrade opt-in failed", {
            error = tostring(options_err),
        })
        return 1
    end

    local reg_sub, reg_sub_err = M._events.subscribe("registry", "registry.commit")
    if reg_sub_err or not reg_sub then
        log:error("S3 projection reconciler failed to subscribe to registry.commit", {
            error = tostring(reg_sub_err),
        })
        return 1
    end

    local wake_sub, wake_sub_err = M._events.subscribe(M.EVENT_SYSTEM, M.EVENT_KIND)
    if wake_sub_err or not wake_sub then
        reg_sub:close()
        log:error("S3 projection reconciler failed to subscribe to reconcile events", {
            system = M.EVENT_SYSTEM,
            kind = M.EVENT_KIND,
            error = tostring(wake_sub_err),
        })
        return 1
    end

    local ticker, ticker_err = time.ticker(M.RECONCILE_INTERVAL)
    if ticker_err or not ticker then
        wake_sub:close()
        reg_sub:close()
        log:error("S3 projection reconciler failed to create periodic ticker", {
            interval = M.RECONCILE_INTERVAL,
            error = tostring(ticker_err),
        })
        return 1
    end

    local events_ch = process.events()
    local req_ch = process.listen(M.REQUEST_TOPIC)
    local msg_ch = process.listen("reconcile", { message = true })

    local function cleanup()
        ticker:stop()
        process.unlisten(msg_ch)
        process.unlisten(req_ch)
        wake_sub:close()
        reg_sub:close()
    end

    if type(process) == "table" and type(process.registry) == "table" and type(process.registry.register) == "function" then
        local registered, reg_err = M.register_hub_local()
        if not registered then
            cleanup()
            log:error("S3 projection reconciler failed to register LOCAL hub name; exiting for supervisor restart", {
                hub = M.HUB_NAME,
                error = tostring(reg_err),
            })
            return 1
        end
    end

    local attempts = 0
    while attempts < 5 do
        attempts = attempts + 1
        local stats, err = M._reconcile_once_locked()
        if not err and stats then
            log:info("reconciled projected S3 storage entries", stats)
            break
        end
        log:warn("S3 projection boot reconcile retry", { attempt = attempts, error = tostring(err) })
        local stop_kind = wait_backoff(events_ch, attempts)
        if stop_kind == "outdated" then
            cleanup()
            return process.upgrade()
        elseif stop_kind ~= nil then
            cleanup()
            return 0
        end
    end

    local reg_ch = reg_sub:channel()
    local wake_ch = wake_sub:channel()
    local tick_ch = ticker:response()

    while true do
        local r = channel.select({
            events_ch:case_receive(),
            req_ch:case_receive(),
            msg_ch:case_receive(),
            wake_ch:case_receive(),
            reg_ch:case_receive(),
            tick_ch:case_receive(),
        })
        if r.channel == events_ch then
            local ev = r.value
            if ev and (ev.kind == process.event.CANCEL or ev.kind == process.event.OUTDATED) then
                cleanup()
                if ev.kind == process.event.OUTDATED then
                    return process.upgrade()
                end
                return 0
            end
        elseif r.channel == req_ch then
            handle_request(r.value)
        elseif r.channel == msg_ch or r.channel == wake_ch or r.channel == reg_ch or r.channel == tick_ch then
            -- Coalesce burst wake/commit/tick notifications before reconciling (matching scope_service.lua).
            -- Keep req_ch untouched so serialized RPC requests are always handled in order.
            while true do
                local drained = time.after("1ms")
                local q = channel.select({
                    msg_ch:case_receive(),
                    wake_ch:case_receive(),
                    reg_ch:case_receive(),
                    tick_ch:case_receive(),
                    drained:case_receive(),
                })
                if not q or q.channel == drained then break end
            end
            local stats, err = M._reconcile_once_locked()
            if err then
                log:warn("S3 projection reconcile failed", { error = tostring(err) })
            elseif stats and (stats.projected > 0 or stats.removed > 0) then
                log:info("reconciled projected S3 storage entries", stats)
            end
        end
    end
end

return M
