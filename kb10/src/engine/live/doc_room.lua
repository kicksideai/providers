-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Idiomatic Wippy per-document actor process (`kickside.kb10.engine.live:doc_room`).
--
-- Lifecycle:
--   1. Lazy-spawned on first join / edit for an active (store_id, node_id),
--      single-flight registered under `kickside.kb10.engine.live:doc_room:<store_id>:<node_id>`.
--   2. Warm-loads compacted yrs snapshot + uncompacted deltas + version metadata.
--   3. Single-writer `channel.select` loop serializing:
--        - join / leave / revoke_access (ACL-verified subscribers)
--        - apply_update (O(|delta|) HOT PATH: validates ONLY incoming delta via
--          yrs WASM, persists delta with UNIQUE(store_id, node_id, seq) DB fence,
--          fans out ONLY delta via realtime.notify(user_id) — NEVER broadcast!)
--        - apply_agent_edit (serialized through the exact same actor)
--        - presence (server-stamped actor_id, bounded payload, subscriber-only)
--        - settle / save (immutable kb10_document_versions + edit:<v> event ->
--          asynchronous selective chunk re-embedding)
--        - compaction timer (every COMPACT_COUNT updates or COMPACT_BYTES)
--        - settle timer (idle settle or last editor leaves)
--   4. Auto-exits cleanly on idle once subscribers == 0 and state is compacted
--      & settled -> 0 RAM, 0 CPU for closed documents.

local process = require("process")
local channel = require("channel")
local time = require("time")
local base64 = require("base64")
local contract = require("contract")
local logger = require("logger"):named("kickside.kb10.engine.live.doc_room")
local documents = require("documents")
local document_live = require("document_live")
local yrs = require("yrs_engine")
local sanitize = require("markdown_sanitize")
local thread_ingest = require("thread_ingest")
local trim = require("text_trim").trim

local TOPIC = "kickside.kb10.engine.live.doc_room.cmd"
local EVENT_UPDATE = "kickside.kb10.engine.live.doc.update"
local EVENT_PRESENCE = "kickside.kb10.engine.live.doc.presence"
local EVENT_REVOKED = "kickside.kb10.engine.live.doc.revoked"
local DEFAULT_COMPACT_COUNT = 100
local DEFAULT_COMPACT_BYTES = 256 * 1024
local HARD_MAX_PENDING_UPDATES = 256
local HARD_MAX_PENDING_BYTES = 512 * 1024
local DEFAULT_SETTLE_IDLE_MS = 120000
local DEFAULT_IDLE_EXIT_MS = 30000
local MAX_PRESENCE_BYTES = 2048

local function room_name(store_id: string, node_id: string): string
    return "kickside.kb10.engine.live:doc_room:" .. store_id .. ":" .. node_id
end

local function reply(msg: any, payload: any)
    if type(msg) == "table" and msg.reply_pid and msg.reply_topic then
        process.send(msg.reply_pid, msg.reply_topic, payload)
    end
end

-- Deliver a per-user realtime message through kickside.contract:realtime
-- (kickside.realtime:notify). Never calls broadcast(), and never looks up
-- user.* hubs directly from kb10.
local function notify_user(state: any, user_id: string, topic: string, data: any)
    if state.notify_fn then
        state.notify_fn(user_id, topic, data)
        return
    end
    local def = contract.get("kickside.contract:realtime")
    if not def then return end
    local owner = def:open()
    if not owner then return end
    local _, err = owner:notify({ user_id = user_id, topic = topic, data = data })
    if err then
        logger:warn("subscriber realtime notify failed", { user_id = user_id, topic = topic, error = tostring(err) })
    end
end

-- Fan out an event ONLY to authorized room subscribers via per-user notify
-- (NEVER global broadcast!).
local function fanout_subscribers(state: any, topic: string, data: any, exclude_user: string?)
    for user_id in pairs(state.subscribers) do
        if user_id ~= exclude_user then
            notify_user(state, user_id, topic, data)
        end
    end
end

local function subscriber_count(state: any): integer
    local n = 0
    for _ in pairs(state.subscribers) do n = n + 1 end
    return n
end

-- Cold path: merge snapshot + uncompacted deltas via yrs WASM and prune old rows.
local function run_compaction(state: any): (boolean, error?)
    if state.pending_count == 0 then return true, nil end
    local inputs: { string } = {}
    if state.snapshot ~= "" then inputs[#inputs + 1] = state.snapshot end
    for _, u in ipairs(state.pending_updates) do
        if u.update_bytes ~= "" then inputs[#inputs + 1] = u.update_bytes end
    end
    local merged, m_err = state.yrs.merge_updates(inputs, yrs.MAX_SNAPSHOT_BYTES)
    if m_err or not merged then return false, m_err end
    local ok, c_err = state.live_repo.compact(state.store_id, state.node_id, merged, state.head_seq)
    if not ok or c_err then return false, c_err end

    state.snapshot = merged
    state.compacted_seq = state.head_seq
    state.pending_updates = {}
    state.pending_count = 0
    state.pending_bytes = 0
    state.compactions = state.compactions + 1
    return true, nil
end

-- Cold path: settle current live state to an immutable kb10_document_versions
-- snapshot and emit content.upserted for asynchronous selective re-embedding.
local function run_settle(state: any, actor_id: string?, author_kind: string?, provided_md: string?, provided_title: string?): (any?, error?)
    if state.pending_count > 0 then
        local ok, c_err = run_compaction(state)
        if not ok then return nil, c_err end
    end
    local md = provided_md
    if type(md) ~= "string" then
        local text, read_err = state.yrs.read_text(state.snapshot)
        if read_err then return nil, read_err end
        md = text or ""
    end
    local clean_md = sanitize.sanitize_markdown(md :: string)
    local saved, edit_err = state.docs_repo.edit(state.store_id, state.node_id, {
        content = clean_md,
        title = provided_title,
        expected_version = state.settled_version,
        actor_id = actor_id or state.last_editor_id,
        author_kind = author_kind or "human",
    })
    if edit_err or not saved then return nil, edit_err end

    state.settled_version = saved.version
    state.settled_seq = state.head_seq
    state.dirty = false
    state.live_repo.mark_settled(state.store_id, state.node_id, saved.version, state.head_seq)

    if state.emit_settled_fn then
        state.emit_settled_fn(state.store_id, saved)
    else
        local meta: { [string]: any } = {}
        for k, v in pairs(saved.metadata or {}) do
            if k ~= "thread_event_id" and k ~= "thread_event_seq" and k ~= "external_version" and k ~= "source_ref" then
                meta[k] = v
            end
        end
        local source_ref: { [string]: any } = {}
        if type(saved.metadata) == "table" and type(saved.metadata.source_ref) == "table" then
            for k, v in pairs(saved.metadata.source_ref) do
                if k ~= "thread_event_id" and k ~= "thread_event_seq" and k ~= "external_version" then
                    source_ref[k] = v
                end
            end
        else
            source_ref.kind = "manual"
            source_ref.origin = "kickside.kb10.engine.live.doc_room"
        end
        source_ref.title = saved.title
        source_ref.content_type = saved.content_type
        source_ref.external_id = saved.external_id
        source_ref.external_version = saved.external_version
        meta.source_ref = source_ref
        meta.external_version = saved.external_version
        thread_ingest.append_content(state.store_id, {
            content = saved.content,
            content_type = saved.content_type,
            title = saved.title,
            external_id = saved.external_id,
            external_version = saved.external_version,
            metadata = meta,
            source_ref = source_ref,
        })
    end
    return saved, nil
end

local function load_state(config: any): (any?, error?)
    local store_id = trim(config.store_id)
    local node_id = trim(config.node_id)
    local docs_repo = config.docs_repo or documents
    local live_repo = config.live_repo or document_live
    local yrs_api = config.yrs or yrs

    local doc, doc_err = docs_repo.get(store_id, node_id)
    if doc_err or not doc then return nil, doc_err end

    local loaded, load_err = live_repo.load(store_id, node_id)
    if load_err or not loaded then return nil, load_err end

    local snapshot = loaded.snapshot or ""
    if not loaded.exists then
        -- First time this document opens live: seed yrs snapshot from stored Markdown.
        local seeded, seed_err = yrs_api.seed_text(doc.content or "", 1)
        if seed_err or not seeded then return nil, seed_err end
        snapshot = seeded
        local _, persist_err = live_repo.seed_snapshot(store_id, node_id, snapshot, doc.version)
        if persist_err then return nil, persist_err end
    end

    return {
        store_id = store_id,
        node_id = node_id,
        name = room_name(store_id, node_id),
        docs_repo = docs_repo,
        live_repo = live_repo,
        yrs = yrs_api,
        notify_fn = config.notify_fn,
        emit_settled_fn = config.emit_settled_fn,
        snapshot = snapshot,
        compacted_seq = loaded.compacted_seq or 0,
        head_seq = loaded.head_seq or 0,
        settled_version = doc.version or 0,
        settled_seq = loaded.settled_seq or 0,
        pending_updates = loaded.updates or {},
        pending_count = loaded.pending_count or 0,
        pending_bytes = loaded.pending_bytes or 0,
        dirty = (loaded.head_seq or 0) > (loaded.settled_seq or 0),
        last_editor_id = nil,
        subscribers = {},
        compact_count = tonumber(config.compact_count) or DEFAULT_COMPACT_COUNT,
        compact_bytes = tonumber(config.compact_bytes) or DEFAULT_COMPACT_BYTES,
        settle_idle_ms = tonumber(config.settle_idle_ms) or DEFAULT_SETTLE_IDLE_MS,
        idle_exit_ms = tonumber(config.idle_exit_ms) or DEFAULT_IDLE_EXIT_MS,
        hot_path_updates = 0,
        compactions = 0,
        agent_edits = 0,
    }, nil
end

local function handle_command(state: any, cmd: any): boolean
    local op = cmd.op

    if op == "join" then
        local user_id = trim(cmd.actor_id)
        if user_id == "" then
            reply(cmd, { ok = false, error = "actor_id is required", code = "permission_denied" })
            return false
        end
        state.subscribers[user_id] = {
            user_id = user_id,
            can_write = cmd.can_write == true,
            joined_at = time.now():unix_nano(),
        }
        -- Cold-path reconnect diff if client supplied a state_vector.
        if type(cmd.state_vector) == "string" and #cmd.state_vector > 0 then
            if state.pending_count > 0 then
                local ok, c_err = run_compaction(state)
                if not ok then
                    reply(cmd, { ok = false, error = tostring(c_err) })
                    return false
                end
            end
            local diff, diff_err = state.yrs.diff_state(state.snapshot, cmd.state_vector)
            if diff_err then
                reply(cmd, { ok = false, error = tostring(diff_err) })
                return false
            end
            reply(cmd, {
                ok = true,
                head_seq = state.head_seq,
                compacted_seq = state.compacted_seq,
                settled_version = state.settled_version,
                can_write = cmd.can_write == true,
                diff_b64 = diff and #diff > 0 and base64.encode(diff) or "",
                updates = {},
            })
            return false
        end

        local out_updates = {}
        for _, u in ipairs(state.pending_updates) do
            out_updates[#out_updates + 1] = {
                seq = u.seq,
                actor_id = u.actor_id,
                author_kind = u.author_kind,
                update_b64 = base64.encode(u.update_bytes),
            }
        end
        reply(cmd, {
            ok = true,
            head_seq = state.head_seq,
            compacted_seq = state.compacted_seq,
            settled_version = state.settled_version,
            can_write = cmd.can_write == true,
            snapshot_b64 = state.snapshot ~= "" and base64.encode(state.snapshot) or "",
            updates = out_updates,
        })
        return false
    end

    if op == "leave" then
        local user_id = trim(cmd.actor_id)
        state.subscribers[user_id] = nil
        reply(cmd, { ok = true, subscribers = subscriber_count(state) })
        return false
    end

    if op == "revoke_access" then
        local user_id = trim(cmd.target_user_id)
        if state.subscribers[user_id] then
            state.subscribers[user_id] = nil
            local notice = {
                store_id = state.store_id,
                node_id = state.node_id,
                reason = "access_revoked",
            }
            notify_user(state, user_id, EVENT_REVOKED, notice)
        end
        reply(cmd, { ok = true, evicted = user_id })
        return false
    end

    -- O(|delta|) HOT PATH: validate ONLY incoming delta bytes (NEVER touch full
    -- snapshot!), persist delta with monotonic seq DB fence, fan out ONLY delta
    -- to authorized subscribers via realtime.notify.
    if op == "apply_update" then
        local user_id = trim(cmd.actor_id)
        if user_id == "" or cmd.can_write ~= true then
            reply(cmd, { ok = false, error = "write access required", code = "permission_denied" })
            return false
        end
        local delta = cmd.update_bytes
        if type(delta) ~= "string" or #delta == 0 then
            reply(cmd, { ok = false, error = "non-empty update_bytes required", code = "invalid" })
            return false
        end

        -- Hard memory bound: if pending updates exceed hard cap, compact synchronously
        -- before accepting more deltas so a long-running room stays flat in RAM.
        if state.pending_count >= HARD_MAX_PENDING_UPDATES or state.pending_bytes >= HARD_MAX_PENDING_BYTES then
            local ok, c_err = run_compaction(state)
            if not ok then
                reply(cmd, {
                    ok = false,
                    error = "room compaction backpressure: " .. tostring(c_err),
                    code = "backpressure",
                })
                return false
            end
        end

        local summary, val_err = state.yrs.validate_update(delta, yrs.MAX_DELTA_BYTES, yrs.MAX_BLOCKS)
        if val_err or not summary then
            local details = type(val_err) == "userdata" and val_err:details() or nil
            reply(cmd, {
                ok = false,
                error = tostring(val_err or "invalid CRDT update"),
                code = type(details) == "table" and details.code or "invalid_crdt_update",
            })
            return false
        end

        local next_seq = state.head_seq + 1
        local kind = trim(cmd.author_kind)
        if kind == "" then kind = "human" end
        local appended, app_err = state.live_repo.append_update(
            state.store_id, state.node_id, next_seq, user_id, kind, delta)
        if not appended or app_err then
            reply(cmd, {
                ok = false,
                error = tostring(app_err or "failed to persist update"),
                code = (type(app_err) == "userdata" and errors.is(app_err, errors.CONFLICT)) and "seq_conflict" or "internal",
            })
            return false
        end

        state.head_seq = next_seq
        state.dirty = true
        state.last_editor_id = user_id
        state.hot_path_updates = state.hot_path_updates + 1
        state.pending_count = state.pending_count + 1
        state.pending_bytes = state.pending_bytes + #delta
        state.pending_updates[#state.pending_updates + 1] = {
            seq = next_seq,
            actor_id = user_id,
            author_kind = kind,
            update_bytes = delta,
            byte_size = #delta,
        }

        -- Fan out ONLY delta bytes + server-stamped actor_id to room subscribers.
        fanout_subscribers(state, EVENT_UPDATE, {
            store_id = state.store_id,
            node_id = state.node_id,
            seq = next_seq,
            actor_id = user_id,
            author_kind = kind,
            update_b64 = base64.encode(delta),
        }, cmd.echo_sender == true and nil or user_id)

        local compacted = false
        if state.pending_count >= state.compact_count or state.pending_bytes >= state.compact_bytes then
            local ok, c_err = run_compaction(state)
            if ok then compacted = true else logger:warn("compaction deferred", { error = tostring(c_err) }) end
        end

        reply(cmd, {
            ok = true,
            seq = next_seq,
            bytes = summary.bytes,
            block_count = summary.block_count,
            compacted = compacted,
        })
        return false
    end

    -- Agent edit serialized through the EXACT same per-document actor!
    if op == "apply_agent_edit" then
        local user_id = trim(cmd.actor_id)
        if user_id == "" or cmd.can_write ~= true then
            reply(cmd, { ok = false, error = "write access required", code = "permission_denied" })
            return false
        end
        if type(cmd.content) ~= "string" then
            reply(cmd, { ok = false, error = "content string is required", code = "invalid" })
            return false
        end
        if #cmd.content > documents.MAX_DOCUMENT_BYTES then
            reply(cmd, { ok = false, error = "content exceeds maximum document size", code = "payload_too_large" })
            return false
        end
        if state.pending_count > 0 then
            local ok, c_err = run_compaction(state)
            if not ok then
                reply(cmd, { ok = false, error = tostring(c_err) })
                return false
            end
        end
        local clean_md = sanitize.sanitize_markdown(cmd.content)
        local agent_client = 100000 + state.head_seq + 1
        local delta, diff_err = state.yrs.apply_text_edit(state.snapshot, clean_md, agent_client)
        if diff_err then
            reply(cmd, { ok = false, error = tostring(diff_err) })
            return false
        end
        if not delta or #delta == 0 then
            reply(cmd, { ok = true, seq = state.head_seq, noop = true })
            return false
        end

        local next_seq = state.head_seq + 1
        local appended, app_err = state.live_repo.append_update(
            state.store_id, state.node_id, next_seq, user_id, "agent", delta)
        if not appended or app_err then
            reply(cmd, { ok = false, error = tostring(app_err) })
            return false
        end

        state.head_seq = next_seq
        state.dirty = true
        state.last_editor_id = user_id
        state.agent_edits = state.agent_edits + 1
        state.pending_count = state.pending_count + 1
        state.pending_bytes = state.pending_bytes + #delta
        state.pending_updates[#state.pending_updates + 1] = {
            seq = next_seq,
            actor_id = user_id,
            author_kind = "agent",
            update_bytes = delta,
            byte_size = #delta,
        }

        fanout_subscribers(state, EVENT_UPDATE, {
            store_id = state.store_id,
            node_id = state.node_id,
            seq = next_seq,
            actor_id = user_id,
            author_kind = "agent",
            update_b64 = base64.encode(delta),
        }, nil)

        local settled_version = state.settled_version
        if cmd.settle == true then
            local saved, s_err = run_settle(state, user_id, "agent", clean_md, cmd.title)
            if s_err then
                reply(cmd, { ok = false, error = tostring(s_err) })
                return false
            end
            settled_version = saved.version
        end

        reply(cmd, {
            ok = true,
            seq = next_seq,
            delta_bytes = #delta,
            settled_version = settled_version,
        })
        return false
    end

    if op == "presence" then
        local user_id = trim(cmd.actor_id)
        if user_id == "" or not state.subscribers[user_id] then
            reply(cmd, { ok = false, error = "must be an authorized room subscriber", code = "permission_denied" })
            return false
        end
        local payload = type(cmd.payload) == "string" and cmd.payload or ""
        if #payload > MAX_PRESENCE_BYTES then
            reply(cmd, { ok = false, error = "presence payload exceeds 2048 bytes", code = "payload_too_large" })
            return false
        end
        -- Server-stamped actor_id prevents identity spoofing on carets/presence.
        fanout_subscribers(state, EVENT_PRESENCE, {
            store_id = state.store_id,
            node_id = state.node_id,
            actor_id = user_id,
            payload = payload,
        }, user_id)
        reply(cmd, { ok = true })
        return false
    end

    if op == "settle" then
        local user_id = trim(cmd.actor_id)
        if user_id == "" or cmd.can_write ~= true then
            reply(cmd, { ok = false, error = "write access required", code = "permission_denied" })
            return false
        end
        local saved, s_err = run_settle(state, user_id, cmd.author_kind or "human", cmd.markdown, cmd.title)
        if s_err or not saved then
            reply(cmd, { ok = false, error = tostring(s_err or "settle failed") })
            return false
        end
        reply(cmd, {
            ok = true,
            title = saved.title,
            content = saved.content,
            version = saved.version,
            head_seq = state.head_seq,
            external_version = saved.external_version,
        })
        return false
    end

    if op == "read_text" then
        local user_id = trim(cmd.actor_id)
        if user_id == "" then
            reply(cmd, { ok = false, error = "actor_id is required", code = "permission_denied" })
            return false
        end
        local current_state = state.snapshot
        if state.pending_count > 0 then
            local inputs: { string } = {}
            if state.snapshot ~= "" then inputs[#inputs + 1] = state.snapshot end
            for _, u in ipairs(state.pending_updates) do
                if u.update_bytes ~= "" then inputs[#inputs + 1] = u.update_bytes end
            end
            local merged, m_err = state.yrs.merge_updates(inputs, yrs.MAX_SNAPSHOT_BYTES)
            if m_err or not merged then
                reply(cmd, { ok = false, error = tostring(m_err or "failed to merge live state") })
                return false
            end
            current_state = merged
        end
        local text, r_err = state.yrs.read_text(current_state)
        if r_err then
            reply(cmd, { ok = false, error = tostring(r_err) })
            return false
        end
        reply(cmd, {
            ok = true,
            text = text or "",
            head_seq = state.head_seq,
            compacted_seq = state.compacted_seq,
            settled_version = state.settled_version,
        })
        return false
    end

    if op == "compact" then
        local ok, c_err = run_compaction(state)
        reply(cmd, { ok = ok, error = c_err and tostring(c_err) or nil, compacted_seq = state.compacted_seq })
        return false
    end

    if op == "stats" then
        reply(cmd, {
            ok = true,
            store_id = state.store_id,
            node_id = state.node_id,
            subscribers = subscriber_count(state),
            head_seq = state.head_seq,
            compacted_seq = state.compacted_seq,
            pending_count = state.pending_count,
            pending_bytes = state.pending_bytes,
            dirty = state.dirty,
            settled_version = state.settled_version,
            settled_seq = state.settled_seq,
            hot_path_updates = state.hot_path_updates,
            compactions = state.compactions,
            agent_edits = state.agent_edits,
        })
        return false
    end

    if op == "shutdown" then
        if state.pending_count > 0 then run_compaction(state) end
        if state.dirty then run_settle(state, state.last_editor_id, "human") end
        reply(cmd, { ok = true, stopped = true })
        return true
    end

    reply(cmd, { ok = false, error = "unknown doc_room op: " .. tostring(op) })
    return false
end

local function run(config: any)
    config = type(config) == "table" and config or {}
    local store_id = trim(config.store_id)
    local node_id = trim(config.node_id)
    local name = room_name(store_id, node_id)

    -- Single-flight consistent registration: if another spawn raced and won,
    -- exit immediately so there is strictly one actor per active document.
    local registered, reg_err = process.registry.register(name, nil, process.registry.CONSISTENT)
    if not registered then
        if config.ready_pid and config.ready_topic then
            process.send(config.ready_pid, config.ready_topic, { ok = false, already_registered = true, error = tostring(reg_err) })
        end
        return { ok = false, already_registered = true }
    end

    local state, load_err = load_state(config)
    if load_err or not state then
        process.registry.unregister(name)
        if config.ready_pid and config.ready_topic then
            process.send(config.ready_pid, config.ready_topic, { ok = false, error = tostring(load_err) })
        end
        return { ok = false, error = tostring(load_err) }
    end

    local events_ch = process.events()
    local cmd_ch = process.listen(TOPIC, { message = true })

    if config.ready_pid and config.ready_topic then
        process.send(config.ready_pid, config.ready_topic, { ok = true, pid = process.pid() })
    end

    local settle_timer: any = nil
    local idle_timer: any = nil

    local function arm_timers()
        if state.dirty then
            settle_timer = time.after(tostring(state.settle_idle_ms) .. "ms")
        else
            settle_timer = nil
        end
        if subscriber_count(state) == 0 then
            idle_timer = time.after(tostring(state.idle_exit_ms) .. "ms")
        else
            idle_timer = nil
        end
    end

    arm_timers()

    while true do
        local cases: { any } = {
            events_ch:case_receive(),
            cmd_ch:case_receive(),
        }
        if settle_timer then cases[#cases + 1] = settle_timer:case_receive() end
        if idle_timer then cases[#cases + 1] = idle_timer:case_receive() end

        local selected = channel.select(cases)
        if selected.channel == events_ch then
            local ev = selected.value
            if ev and ev.kind == process.event.CANCEL then
                if state.pending_count > 0 then run_compaction(state) end
                if state.dirty then run_settle(state, state.last_editor_id, "human") end
                break
            end
        elseif selected.channel == cmd_ch then
            local cmd = selected.value:payload():data()
            local should_exit = handle_command(state, cmd)
            if should_exit then break end
            arm_timers()
        elseif settle_timer and selected.channel == settle_timer then
            settle_timer = nil
            if state.dirty then
                local _, s_err = run_settle(state, state.last_editor_id, "human")
                if s_err then logger:warn("idle settle failed", { node_id = node_id, error = tostring(s_err) }) end
            end
            arm_timers()
        elseif idle_timer and selected.channel == idle_timer then
            idle_timer = nil
            if subscriber_count(state) == 0 then
                if state.pending_count > 0 then run_compaction(state) end
                if state.dirty then run_settle(state, state.last_editor_id, "human") end
                break
            end
        end
    end

    process.unlisten(cmd_ch)
    process.registry.unregister(name)
    return {
        ok = true,
        exited_idle = true,
        head_seq = state.head_seq,
        compacted_seq = state.compacted_seq,
        settled_version = state.settled_version,
    }
end

return { run = run, TOPIC = TOPIC, room_name = room_name }
