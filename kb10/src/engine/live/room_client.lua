-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Single-flight lazy-spawn RPC client for kickside.kb10.engine.live:doc_room actors.

local process = require("process")
local channel = require("channel")
local time = require("time")
local uuid = require("uuid")
local registry = require("registry")

local M = {}

local ROOM_PROCESS = "kickside.kb10.engine.live:doc_room"
local CMD_TOPIC = "kickside.kb10.engine.live.doc_room.cmd"
local PROCESS_CONFIG_ENTRY = "kickside.kb10.engine.live:process_config"
local DEFAULT_HOST = "app:processes"
local DEFAULT_TIMEOUT = "10s"

local function resolve_host(override: any?): string
    if type(override) == "string" and override ~= "" then return override end
    local entry = registry.get(PROCESS_CONFIG_ENTRY)
    if type(entry) == "table" and type(entry.meta) == "table" and type(entry.meta.host) == "string" and entry.meta.host ~= "" then
        return entry.meta.host
    end
    return DEFAULT_HOST
end

function M.room_name(store_id: string, node_id: string): string
    return "kickside.kb10.engine.live:doc_room:" .. store_id .. ":" .. node_id
end

-- Lookup an active doc_room actor or lazily spawn one (single-flight safe).
function M.ensure_room(store_id: string, node_id: string, opts: any?): (any?, error?)
    local o = type(opts) == "table" and opts or {}
    local name = M.room_name(store_id, node_id)
    local existing = process.registry.lookup(name)
    if existing then return existing, nil end

    local ready_topic = "kickside.kb10.engine.live.doc_room.ready." .. uuid.v7()
    local ready_ch = process.listen(ready_topic, { message = true })
    local host = resolve_host(o.host)
    local spawn_cfg = {
        store_id = store_id,
        node_id = node_id,
        ready_pid = process.pid(),
        ready_topic = ready_topic,
        compact_count = o.compact_count,
        compact_bytes = o.compact_bytes,
        settle_idle_ms = o.settle_idle_ms,
        idle_exit_ms = o.idle_exit_ms,
        presence_ttl_ms = o.presence_ttl_ms,
        presence_sweep_ms = o.presence_sweep_ms,
    }
    local pid, spawn_err = process.spawn(ROOM_PROCESS, host, spawn_cfg)
    if spawn_err or not pid then
        process.unlisten(ready_ch)
        -- Another caller may have won the registration race simultaneously.
        local raced = process.registry.lookup(name)
        if raced then return raced, nil end
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "failed to spawn doc_room: " .. tostring(spawn_err),
        })
    end

    local selected = channel.select({
        ready_ch:case_receive(),
        time.after(o.timeout or DEFAULT_TIMEOUT):case_receive(),
    })
    process.unlisten(ready_ch)
    if selected.channel ~= ready_ch then
        return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "doc_room startup timed out" })
    end
    local ready = selected.value:payload():data()
    if type(ready) == "table" and ready.ok == true then
        return ready.pid or pid, nil
    end
    if type(ready) == "table" and ready.already_registered == true then
        local winner = process.registry.lookup(name)
        if winner then return winner, nil end
    end
    return nil, errors.new({
        kind = errors.INTERNAL,
        message = tostring(type(ready) == "table" and ready.error or "doc_room failed to start"),
    })
end

-- Send a command to the document's actor and await its serialized reply.
-- Supports EVENTUAL conflict-exit compensation: if a losing/stale doc_room
-- hits a DB sequence/CAS conflict or exits during gossip convergence,
-- room_client re-resolves the winning (or freshly warm-loaded) actor and
-- transparently retries up to max_retries times.
local function send_once(pid: any, op: string, payload: any?, timeout: string): (any?, error?)
    local reply_topic = "kickside.kb10.engine.live.doc_room.reply." .. uuid.v7()
    local reply_ch = process.listen(reply_topic, { message = true })
    local msg: { [string]: any } = {
        op = op,
        reply_pid = process.pid(),
        reply_topic = reply_topic,
    }
    if type(payload) == "table" then
        for k, v in pairs(payload) do msg[k] = v end
    end

    local _, send_err = process.send(pid, CMD_TOPIC, msg)
    if send_err then
        process.unlisten(reply_ch)
        return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "doc_room send failed: " .. tostring(send_err) })
    end

    local selected = channel.select({
        reply_ch:case_receive(),
        time.after(timeout):case_receive(),
    })
    process.unlisten(reply_ch)
    if selected.channel ~= reply_ch then
        return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "doc_room call timed out: " .. op })
    end
    return selected.value:payload():data(), nil
end

function M.call(store_id: string, node_id: string, op: string, payload: any?, opts: any?): (any?, error?)
    local o = type(opts) == "table" and opts or {}
    local timeout = tostring(o.timeout or DEFAULT_TIMEOUT)
    local max_retries = math.floor(tonumber(o.max_conflict_retries) or 2)
    if max_retries < 0 then max_retries = 0 end

    local last_ans: any = nil
    local last_err: error? = nil
    for attempt = 0, max_retries do
        local pid, room_err = M.ensure_room(store_id, node_id, o)
        if room_err or not pid then
            last_err = room_err
            if attempt < max_retries then
                time.sleep("30ms")
            end
        else
            local ans, call_err = send_once(pid, op, payload, timeout)
            if call_err then
                last_err = call_err
                if attempt < max_retries and errors.is(call_err, errors.UNAVAILABLE) then
                    time.sleep("30ms")
                else
                    return nil, call_err
                end
            elseif type(ans) == "table" and ans.ok == false and ans.conflict == true and ans.retryable == true then
                last_ans = ans
                if attempt < max_retries then
                    -- Wait briefly for the exiting stale actor to unregister
                    -- before resolving the winning / fresh warm-loaded actor.
                    local rname = M.room_name(store_id, node_id)
                    for _ = 1, 10 do
                        local cur = process.registry.lookup(rname)
                        if cur ~= pid then break end
                        time.sleep("15ms")
                    end
                else
                    return ans, nil
                end
            else
                return ans, nil
            end
        end
    end
    if last_ans ~= nil then return last_ans, nil end
    return nil, last_err
end

-- Non-spawning RPC: sends a command ONLY if a doc_room actor is already active.
function M.call_if_active(store_id: string, node_id: string, op: string, payload: any?, timeout: string?): (any?, error?)
    local pid = process.registry.lookup(M.room_name(store_id, node_id))
    if not pid then return nil, nil end

    local reply_topic = "kickside.kb10.engine.live.doc_room.reply." .. uuid.v7()
    local reply_ch = process.listen(reply_topic, { message = true })
    local msg: { [string]: any } = {
        op = op,
        reply_pid = process.pid(),
        reply_topic = reply_topic,
    }
    if type(payload) == "table" then
        for k, v in pairs(payload) do msg[k] = v end
    end
    local _, send_err = process.send(pid, CMD_TOPIC, msg)
    if send_err then
        process.unlisten(reply_ch)
        return nil, nil
    end
    local selected = channel.select({
        reply_ch:case_receive(),
        time.after(timeout or "500ms"):case_receive(),
    })
    process.unlisten(reply_ch)
    if selected.channel ~= reply_ch then return nil, nil end
    return selected.value:payload():data(), nil
end

-- Non-spawning batch peek for Library table rows: inspects ONLY active doc_room
-- actors already in the process registry (0 spawns, 0 overhead on idle docs).
function M.peek_editors(store_id: string, node_ids: { string }): { [string]: integer }
    local out: { [string]: integer } = {}
    for _, nid in ipairs(node_ids) do
        local ans = M.call_if_active(store_id, nid, "stats", nil, "250ms")
        if type(ans) == "table" and ans.ok == true and tonumber(ans.subscribers) and tonumber(ans.subscribers) > 0 then
            out[nid] = tonumber(ans.subscribers) :: integer
        end
    end
    return out
end

return M
