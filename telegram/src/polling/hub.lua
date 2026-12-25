local connection = require("connection")
local channel = require("channel")
local time = require("time")
local logger = require("logger")
local env = require("env")
local component = require("component")
local registry = require("registry")
local await = require("await")
local consts = require("consts")

local WORKER_ID = "kickside.telegram.polling:worker"
local CONNECTION_PROVIDER = "telegram"
local function construct(dependencies: any): any
    local process = dependencies.process or process
    local channel = dependencies.channel or channel
    local time = dependencies.time or time
    local component = dependencies.component or component
    local migrations_ready = dependencies.migrations_ready
    local env = dependencies.env or env
    local log = logger:named("telegram.polling.hub")

    local function worker_host(): string
        local h = env.get("KICKSIDE_TELEGRAM_PROC_HOST")
        if type(h) == "string" and h ~= "" then return h end
        local service, err = registry.get("kickside.telegram.polling:polling.service")
        local data = type(service) == "table" and service.data or nil
        local host = type(data) == "table" and data.host or nil
        if err or type(host) ~= "string" or host == "" then
            error("kickside.telegram.polling:process_host was not linked")
        end
        return host
    end

    local trim = connection.trim

    local function list_connections(): ({ any }?, error?)
        local rows, err = component.list_runtime_context({
            meta = { class = "connection", provider = CONNECTION_PROVIDER },
            include = { private_context = true, meta = true },
        })
        if err then return nil, err end
        return rows :: { any }, nil
    end

    local MIGRATIONS_NAMESPACE = "kickside.component.migrations"

    -- The component tables are created by the component module's migrations,
    -- which run after the service starts on a live install.
    local function migrations_applied(): (boolean?, error?)
        return await.wait({ namespace = MIGRATIONS_NAMESPACE })
    end

    local function main(args: any)
        args = type(args) == "table" and args or {}
        local host = worker_host()
        local options_ok, options_err = process.set_options({trap_links = true})
        if not options_ok then error(options_err) end
        local events_ch, inbox = process.events(), process.inbox()
        local self_pid = type(process.pid) == "function" and tostring(process.pid()) or ""
        local monitor_miss: any = nil
        local last_owner_pid: string? = nil
        local same_owner_retries = 0
        local transient_retries = 0
        local function is_transient_registry_error(err: any): boolean
            if err == nil then return false end
            if errors.is(err, errors.UNAVAILABLE) or errors.is(err, errors.TIMEOUT) then
                return true
            end
            local ok, retryable = pcall(function() return (err :: any):retryable() end)
            return ok and retryable == true
        end
        local function wait_backoff(attempt: integer): boolean
            local delay_ms = math.min(2000, 250 * (2 ^ math.min(attempt - 1, 3)))
            local timer = time.after(tostring(delay_ms) .. "ms")
            while true do
                local res = channel.select({ events_ch:case_receive(), timer:case_receive() })
                if not res or res.ok == false then return true end
                if res.channel == timer then return false end
                local ev = res.value
                if type(ev) == "table" and (ev.kind == process.event.CANCEL or ev.kind == process.event.OUTDATED) then
                    return true
                end
            end
        end
        while true do
            local registered, reg_err = process.registry.register(consts.HUB_NAME, nil, process.registry.CONSISTENT)
            if registered and not reg_err then break end
            local already = reg_err ~= nil and (pcall(function() return errors.is(reg_err, errors.ALREADY_EXISTS) end) and errors.is(reg_err, errors.ALREADY_EXISTS))
            if not already then
                if is_transient_registry_error(reg_err) then
                    transient_retries = transient_retries + 1
                    if wait_backoff(transient_retries) then return end
                    goto continue_claim
                end
                error(reg_err)
            end
            local owner, lookup_err = process.registry.lookup(consts.HUB_NAME, process.registry.CONSISTENT)
            if lookup_err and not (pcall(function() return errors.is(lookup_err, errors.NOT_FOUND) end) and errors.is(lookup_err, errors.NOT_FOUND)) then
                if is_transient_registry_error(lookup_err) then
                    transient_retries = transient_retries + 1
                    if wait_backoff(transient_retries) then return end
                    goto continue_claim
                end
                error(lookup_err)
            end
            transient_retries = 0
            if owner then
                local owner_pid = tostring(owner)
                if owner_pid == self_pid then break end
                if owner_pid == last_owner_pid then
                    same_owner_retries = same_owner_retries + 1
                    if wait_backoff(same_owner_retries) then return end
                else
                    last_owner_pid = owner_pid
                    same_owner_retries = 0
                end
                local monitored, monitor_err = process.monitor(owner_pid)
                if monitor_err or not monitored then
                    if monitor_miss then error(monitor_err or "telegram hub monitor failed") end
                    monitor_miss = monitor_err or true
                else
                    while true do
                        local res = channel.select({ events_ch:case_receive() })
                        if not res or res.ok == false then return end
                        local ev = res.value
                        if type(ev) == "table" then
                            if ev.kind == process.event.CANCEL or ev.kind == process.event.OUTDATED then return end
                            if tostring(ev.from) == owner_pid and (ev.kind == process.event.EXIT or ev.kind == process.event.LINK_DOWN or ev.kind == process.event.MONITOR_DOWN) then break end
                        end
                    end
                    monitor_miss = nil
                end
            elseif monitor_miss then
                error(monitor_miss)
            end
            ::continue_claim::
        end

        local ready, ready_err = (migrations_ready or migrations_applied)()
        if ready_err or not ready then
            error("Telegram hub migrations not applied: " .. tostring(ready_err), 0)
        end

        local workers: any = {}
        local pids: any = {}

        local function spawn_for(conn_id: string, token: string)
            local pid, serr = process.spawn_monitored(WORKER_ID, host, {
                component_id = conn_id,
                host = host,
            })
            if not pid then
                log:warn("telegram polling worker spawn failed", { connection = conn_id, error = serr })
                error(serr)
            end
            process.link(pid)
            workers[conn_id] = { pid = pid, token = token }
            pids[pid] = conn_id
            log:info("telegram polling worker spawned", { connection = conn_id })
        end

        local function drop_worker(conn_id: string)
            local w = (workers :: any)[conn_id]
            if not w then return end
            process.cancel(w.pid :: string)
            pids[w.pid] = nil
            workers[conn_id] = nil
        end

        local function reconcile()
            local rows, cerr = list_connections()
            if cerr then error(cerr) end

            local conns: { any } = {}
            for _, row in ipairs(rows) do
                local conn_id = trim((row :: any).component_id)
                local pctx = type((row :: any).private_context) == "table" and (row :: any).private_context or {}
                local token = trim((pctx :: any).bot_token)
                if conn_id ~= "" and token ~= "" then
                    table.insert(conns, { id = conn_id, token = token })
                end
            end

            local plan = connection.plan_workers(workers, conns)
            for _, c in ipairs(plan.stop) do drop_worker(c :: string) end
            for _, c in ipairs(plan.restart) do
                local id = (c :: any).id :: string
                drop_worker(id)
                spawn_for(id, (c :: any).token :: string)
            end
            for _, c in ipairs(plan.start) do spawn_for((c :: any).id :: string, (c :: any).token :: string) end
            return true
        end

        reconcile()
        log:info("telegram polling hub started")

        while true do
            local result = channel.select({ events_ch:case_receive(), inbox:case_receive() })
            if result.channel == inbox then
                reconcile()
            elseif result.channel == events_ch then
                local event = result.value
                local kind = type(event) == "table" and (event :: any).kind or nil
                if kind == process.event.CANCEL or kind == process.event.OUTDATED then
                    for _, w in pairs(workers :: any) do process.cancel(w.pid :: string) end
                    return
                elseif kind == process.event.EXIT or kind == process.event.LINK_DOWN then
                    local dead_pid = type(event) == "table" and (event :: any).from or nil
                    local conn_id = dead_pid and pids[dead_pid] or nil
                    if conn_id then
                        pids[dead_pid] = nil
                        workers[conn_id] = nil
                        reconcile()
                    end
                end

            end
        end
    end

    return {main = main, _plan_reconcile = connection.plan_workers}
end
local M = construct({})
M.new = construct
return M
