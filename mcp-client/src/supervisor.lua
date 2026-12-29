local channel = require("channel")
local time = require("time")
local logger = require("logger")
local registry = require("registry")
local log = logger:named("mcp_client.supervisor")
local NAME, WORKER = "kickside.mcp_client:supervisor.service", "kickside.mcp_client:worker"

local function worker_host(reg: any?): string
    local r = reg or registry
    local service, err = r.get(NAME)
    local data = type(service) == "table" and (service :: any).data or nil
    local host = type(data) == "table" and (data :: any).host or nil
    if err or type(host) ~= "string" or host == "" then
        error("kickside.mcp_client:process_host was not linked")
    end
    return host
end

local function worker_key(component_id: string, isolation_key: string): string
    return component_id .. "\0" .. isolation_key
end

local function is_transient_registry_error(err: any): boolean
    if err == nil then return false end
    if errors.is(err, errors.UNAVAILABLE) or errors.is(err, errors.TIMEOUT) then
        return true
    end
    local ok, retryable = pcall(function() return (err :: any):retryable() end)
    return ok and retryable == true
end

local function claim_singleton(name: string, events_ch: any, dependencies: any?): (boolean, boolean, any)
    local deps = dependencies or {}
    local proc = deps.process or process
    local chan = deps.channel or channel
    local clock = deps.time or time
    local self_pid = type(proc.pid) == "function" and tostring(proc.pid()) or ""
    local monitor_miss: any = nil
    local last_owner_pid: string? = nil
    local same_owner_retries = 0
    local transient_retries = 0
    local function wait_backoff(attempt: integer): boolean
        local delay_ms = math.min(2000, 250 * (2 ^ math.min(attempt - 1, 3)))
        local timer = clock.after(tostring(delay_ms) .. "ms")
        while true do
            local res = chan.select({ events_ch:case_receive(), timer:case_receive() })
            if not res or res.ok == false then return true end
            if res.channel == timer then return false end
            local ev = res.value
            if type(ev) == "table" and (ev.kind == proc.event.CANCEL or ev.kind == proc.event.OUTDATED) then
                return true
            end
        end
    end
    while true do
        local registered, reg_err = proc.registry.register(name, nil, proc.registry.CONSISTENT)
        if registered and not reg_err then return true, false, nil end
        local already = reg_err ~= nil and (pcall(function() return errors.is(reg_err, errors.ALREADY_EXISTS) end) and errors.is(reg_err, errors.ALREADY_EXISTS))
        if not already then
            if is_transient_registry_error(reg_err) then
                transient_retries = transient_retries + 1
                if wait_backoff(transient_retries) then return false, true, nil end
                goto continue_claim
            end
            return false, false, reg_err
        end
        local owner, lookup_err = proc.registry.lookup(name, proc.registry.CONSISTENT)
        if lookup_err and not (pcall(function() return errors.is(lookup_err, errors.NOT_FOUND) end) and errors.is(lookup_err, errors.NOT_FOUND)) then
            if is_transient_registry_error(lookup_err) then
                transient_retries = transient_retries + 1
                if wait_backoff(transient_retries) then return false, true, nil end
                goto continue_claim
            end
            return false, false, lookup_err
        end
        transient_retries = 0
        if owner then
            local owner_pid = tostring(owner)
            if owner_pid == self_pid then return true, false, nil end
            if owner_pid == last_owner_pid then
                same_owner_retries = same_owner_retries + 1
                if wait_backoff(same_owner_retries) then return false, true, nil end
            else
                last_owner_pid = owner_pid
                same_owner_retries = 0
            end
            local monitored, monitor_err = proc.monitor(owner_pid)
            if monitor_err or not monitored then
                if monitor_miss then return false, false, monitor_err or "monitor failed" end
                monitor_miss = monitor_err or true
            else
                while true do
                    local res = chan.select({ events_ch:case_receive() })
                    if not res or res.ok == false then return false, true, nil end
                    local ev = res.value
                    if type(ev) == "table" then
                        if ev.kind == proc.event.CANCEL or ev.kind == proc.event.OUTDATED then return false, true, nil end
                        if tostring(ev.from) == owner_pid and (ev.kind == proc.event.EXIT or ev.kind == proc.event.LINK_DOWN or ev.kind == proc.event.MONITOR_DOWN) then break end
                    end
                end
                monitor_miss = nil
            end
        elseif monitor_miss then
            return false, false, monitor_miss
        end
        ::continue_claim::
    end
end

local function main(_args: any)
    -- Callers on every node address the supervisor by its entry id.
    local inbox, events = process.inbox(), process.events()
    local claimed, cancelled, reg_err = claim_singleton(NAME, events)
    if cancelled then return end
    if not claimed then error("register MCP supervisor: " .. tostring(reg_err)) end
    local host = worker_host()
    local workers, pids = {}, {}
    log:info("MCP client supervisor ready")
    while true do
        local selected = channel.select({ inbox:case_receive(), events:case_receive() })
        if selected.channel == inbox then
            local message = selected.value
            if message:topic() == "request" then
                local req = message:payload():data()
                local k = worker_key(tostring(req.component_id or ""), tostring(req.isolation_key or ""))
                local pid = workers[k]
                local spawn_err
                if not pid then
                    pid, spawn_err = process.spawn_monitored(WORKER, host, { component_id = req.component_id, isolation_key = req.isolation_key })
                    if pid then process.link(pid); workers[k] = pid; pids[pid] = k end
                end
                if pid then
                    process.send(pid, "request", { operation = req.operation, args = req.args, connection_config = req.connection_config, reply_pid = message:from(), reply_topic = req.reply_topic })
                else
                    process.send(tostring(message:from()), tostring(req.reply_topic), { error = {
                        kind = errors.UNAVAILABLE, message = "could not start MCP worker: " .. tostring(spawn_err), retryable = true,
                    } })
                end
            end
        else
            local event = selected.value
            if event.kind == process.event.CANCEL then
                for _, pid in pairs(workers) do process.cancel(pid) end
                return
            end
            local dead = event.from
            local k = dead and pids[dead]
            if k then workers[k] = nil; pids[dead] = nil end
        end
    end
end

return { main = main, worker_key = worker_key, _claim_singleton = claim_singleton, _worker_host = worker_host }
