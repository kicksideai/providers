local channel = require("channel")
local time = require("time")
local logger = require("logger")
local log = logger:named("mcp_client.supervisor")
local NAME, WORKER, HOST = "kickside.mcp_client:supervisor.service", "kickside.mcp_client:worker", "app:processes"

local function worker_key(component_id: string, isolation_key: string): string
    return component_id .. "\0" .. isolation_key
end

local function claim_singleton(name: string, events_ch: any): (boolean, boolean, any)
    local self_pid = type(process.pid) == "function" and tostring(process.pid()) or ""
    local monitor_miss: any = nil
    local last_owner_pid: string? = nil
    local same_owner_retries = 0
    while true do
        local registered, reg_err = process.registry.register(name, nil, process.registry.CONSISTENT)
        if registered and not reg_err then return true, false, nil end
        local already = reg_err ~= nil and (pcall(function() return errors.is(reg_err, errors.ALREADY_EXISTS) end) and errors.is(reg_err, errors.ALREADY_EXISTS) or string.lower(tostring(reg_err)):find("already", 1, true) ~= nil)
        if not already then return false, false, reg_err end
        local owner, lookup_err = process.registry.lookup(name, process.registry.CONSISTENT)
        if lookup_err and not (pcall(function() return errors.is(lookup_err, errors.NOT_FOUND) end) and errors.is(lookup_err, errors.NOT_FOUND)) then
            return false, false, lookup_err
        end
        if owner then
            local owner_pid = tostring(owner)
            if owner_pid == self_pid then return true, false, nil end
            if owner_pid == last_owner_pid then
                same_owner_retries = same_owner_retries + 1
                local delay_ms = math.min(2000, 250 * (2 ^ math.min(same_owner_retries - 1, 3)))
                local timer = time.after(tostring(delay_ms) .. "ms")
                while true do
                    local res = channel.select({ events_ch:case_receive(), timer:case_receive() })
                    if not res.ok then return false, true, nil end
                    if res.channel == timer then break end
                    local ev = res.value
                    if type(ev) == "table" and ev.kind == process.event.CANCEL then return false, true, nil end
                end
            else
                last_owner_pid = owner_pid
                same_owner_retries = 0
            end
            local monitored, monitor_err = process.monitor(owner_pid)
            if monitor_err or not monitored then
                if monitor_miss then return false, false, monitor_err or "monitor failed" end
                monitor_miss = monitor_err or true
            else
                while true do
                    local res = channel.select({ events_ch:case_receive() })
                    if not res.ok then return false, true, nil end
                    local ev = res.value
                    if type(ev) == "table" then
                        if ev.kind == process.event.CANCEL then return false, true, nil end
                        if tostring(ev.from) == owner_pid and (ev.kind == process.event.EXIT or ev.kind == process.event.LINK_DOWN or ev.kind == process.event.MONITOR_DOWN) then break end
                    end
                end
                monitor_miss = nil
            end
        elseif monitor_miss then
            return false, false, monitor_miss
        end
    end
end

local function main(_args: any)
    -- Callers on every node address the supervisor by its entry id.
    local inbox, events = process.inbox(), process.events()
    local claimed, cancelled, reg_err = claim_singleton(NAME, events)
    if cancelled then return end
    if not claimed then error("register MCP supervisor: " .. tostring(reg_err)) end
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
                    pid, spawn_err = process.spawn_monitored(WORKER, HOST, { component_id = req.component_id, isolation_key = req.isolation_key })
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

return { main = main, worker_key = worker_key }
