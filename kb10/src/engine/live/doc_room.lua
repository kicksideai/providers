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
local library_org = require("library_org")
local yrs = require("yrs_engine")
local sanitize = require("markdown_sanitize")
local thread_ingest = require("thread_ingest")
local trim = require("text_trim").trim

local TOPIC = "kickside.kb10.engine.live.doc_room.cmd"
local EVENT_UPDATE = "kickside.kb10.engine.live.doc.update"
local EVENT_PRESENCE = "kickside.kb10.engine.live.doc.presence"
local EVENT_REVOKED = "kickside.kb10.engine.live.doc.revoked"
local EVENT_RESET = "kickside.kb10.engine.live.doc.reset"
local DEFAULT_COMPACT_COUNT = 100
local DEFAULT_COMPACT_BYTES = 256 * 1024
local HARD_MAX_PENDING_UPDATES = 256
local HARD_MAX_PENDING_BYTES = 512 * 1024
local DEFAULT_SETTLE_IDLE_MS = 120000
local DEFAULT_IDLE_EXIT_MS = 30000
local DEFAULT_PRESENCE_TTL_MS = 90000
local MAX_PRESENCE_BYTES = 4096

local function room_name(store_id: string, node_id: string): string
    return "kickside.kb10.engine.live:doc_room:" .. store_id .. ":" .. node_id
end

local function is_conflict_err(err: any): boolean
    return type(err) == "userdata" and errors.is(err, errors.CONFLICT)
end

local function has_ownership(state: any): boolean
    local owner = process.registry.lookup(state.name)
    return owner == nil or owner == process.pid()
end

local function safe_unregister(name: string)
    local owner = process.registry.lookup(name)
    if owner == nil or owner == process.pid() then
        process.registry.unregister(name, process.registry.EVENTUAL)
    end
end

local function normalize_version_author_kind(kind: any): string
    if kind == "agent" then return "agent" end
    return "human"
end

local function reply(msg: any, payload: any)
    if type(msg) == "table" and msg.reply_pid and msg.reply_topic then
        process.send(msg.reply_pid, msg.reply_topic, payload)
    end
end

local function reply_conflict_exit(cmd: any, reason: string): boolean
    reply(cmd, {
        ok = false,
        conflict = true,
        retryable = true,
        code = "room_conflict",
        error = reason,
    })
    return true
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

local function list_editors(state: any): { any }
    local out: { any } = {}
    for _, sub in pairs(state.subscribers) do
        out[#out + 1] = {
            actor_id = sub.user_id,
            name = sub.name,
            color = sub.color,
            kind = sub.kind or "human",
            can_write = sub.can_write == true,
        }
    end
    table.sort(out, function(a, b) return tostring(a.actor_id) < tostring(b.actor_id) end)
    return out
end

local function encode_pending(state: any): { any }
    local out: { any } = {}
    for _, u in ipairs(state.pending_updates) do
        out[#out + 1] = {
            seq = u.seq,
            actor_id = u.actor_id,
            author_kind = u.author_kind,
            update_b64 = base64.encode(u.update_bytes),
        }
    end
    return out
end

local function touch_subscriber(state: any, user_id: string)
    local sub = state.subscribers[user_id]
    if sub then
        sub.last_seen_ns = time.now():unix_nano()
    end
end

-- Evict subscribers whose tab crashed or dropped network without calling /live/leave.
-- Returns the number of evicted subscribers.
local function evict_stale_subscribers(state: any): integer
    local ttl_ms = tonumber(state.presence_ttl_ms) or DEFAULT_PRESENCE_TTL_MS
    if ttl_ms <= 0 then return 0 end
    local cutoff_ns = time.now():unix_nano() - (ttl_ms * 1000000)
    local evicted: { string } = {}
    for uid, sub in pairs(state.subscribers) do
        local seen = tonumber(sub.last_seen_ns) or tonumber(sub.joined_at) or 0
        if seen > 0 and seen < cutoff_ns then
            evicted[#evicted + 1] = uid
        end
    end
    if #evicted == 0 then return 0 end
    for _, uid in ipairs(evicted) do
        state.subscribers[uid] = nil
    end
    state.stale_evictions = (state.stale_evictions or 0) + #evicted
    if subscriber_count(state) > 0 then
        fanout_subscribers(state, EVENT_PRESENCE, {
            store_id = state.store_id,
            node_id = state.node_id,
            event = "expired",
            editors = list_editors(state),
        }, nil)
    end
    return #evicted
end

local function ensure_legacy_text_seed(state: any): (boolean, error?)
    if state.seeded then return true, nil end
    local seeded, seed_err = state.yrs.seed_text(state.doc_content or "", 1)
    if seed_err or not seeded then return false, seed_err end
    local _, persist_err = state.live_repo.seed_snapshot(state.store_id, state.node_id, seeded, state.settled_version)
    if persist_err then return false, persist_err end
    state.snapshot = seeded
    state.seeded = true
    state.live_format = "text"
    return true, nil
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
local function run_settle(state: any, actor_id: string?, author_kind: string?, provided_md: string?, provided_title: string?, actor_name: string?, is_reconcile: boolean?): (any?, error?)
    if state.pending_count > 0 then
        local ok, c_err = run_compaction(state)
        if not ok then return nil, c_err end
    end
    local md = provided_md
    if type(md) ~= "string" then
        -- Serialize Markdown via yrs-wasm read_markdown (supports both Tiptap
        -- Y.XmlFragment("default") and legacy Y.Text("content")). Fall back to
        -- read_text only for custom test doubles that omit read_markdown.
        local reader = state.yrs.read_markdown or state.yrs.read_text
        local text, read_err = reader(state.snapshot)
        if read_err then return nil, read_err end
        -- Belt-and-suspenders guard: never overwrite non-empty settled Markdown
        -- with "" if a Tiptap fragment decoded empty unexpectedly.
        if (not text or text == "") and #state.snapshot > 0 and state.doc_content ~= "" and state.live_format == "tiptap" then
            state.dirty = false
            return {
                version = state.settled_version,
                title = state.doc_title,
                content = state.doc_content,
                preserved_tiptap_live = true,
            }, nil
        end
        md = text or ""
    end
    local clean_md = sanitize.sanitize_markdown(md :: string)
    -- If a background reconciliation pass discovers the serialized Markdown is
    -- byte-identical to the already-settled content, advance settled_seq
    -- without creating a duplicate version or unnecessary re-embed.
    if is_reconcile == true and provided_title == nil and clean_md == state.doc_content then
        state.settled_seq = state.head_seq
        state.dirty = false
        state.live_repo.mark_settled(state.store_id, state.node_id, state.settled_version, state.head_seq)
        return {
            version = state.settled_version,
            title = state.doc_title,
            content = state.doc_content,
            unchanged = true,
        }, nil
    end
    local effective_actor = (is_reconcile == true and state.last_editor_id) or actor_id or state.last_editor_id
    local effective_kind = normalize_version_author_kind(
        (is_reconcile == true and state.last_author_kind) or author_kind or state.last_author_kind
    )
    local saved, edit_err = state.docs_repo.edit(state.store_id, state.node_id, {
        content = clean_md,
        title = provided_title,
        expected_version = state.settled_version,
        actor_id = effective_actor,
        author_kind = effective_kind,
    })
    if edit_err or not saved then return nil, edit_err end

    state.settled_version = saved.version
    state.settled_seq = state.head_seq
    state.doc_content = saved.content or clean_md
    state.doc_title = saved.title or state.doc_title
    state.dirty = false
    state.live_repo.mark_settled(state.store_id, state.node_id, saved.version, state.head_seq)
    if state.org_repo and state.org_repo.touch_editor then
        local resolved_name = actor_name
        if (not resolved_name or resolved_name == "") and effective_actor and state.subscribers[effective_actor] then
            resolved_name = state.subscribers[effective_actor].name
        end
        state.org_repo.touch_editor(state.store_id, state.node_id, effective_actor, resolved_name, effective_kind)
    end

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
    local is_seeded = (loaded.exists == true and #snapshot > 0) or (loaded.head_seq or 0) > 0
    local detected_format = "unknown"
    if #snapshot > 0 then
        local legacy_txt = yrs_api.read_text(snapshot)
        if type(legacy_txt) == "string" and #legacy_txt > 0 then
            detected_format = "text"
        elseif (doc.content or "") ~= "" then
            detected_format = "tiptap"
        end
    end

    local last_editor_id: string? = nil
    local last_author_kind: string = "human"
    local pending_list = loaded.updates or {}
    if #pending_list > 0 then
        local tail = pending_list[#pending_list]
        if type(tail.actor_id) == "string" and tail.actor_id ~= "" then
            last_editor_id = tail.actor_id
        end
        last_author_kind = normalize_version_author_kind(tail.author_kind)
    end

    return {
        store_id = store_id,
        node_id = node_id,
        name = room_name(store_id, node_id),
        docs_repo = docs_repo,
        live_repo = live_repo,
        org_repo = config.org_repo or library_org,
        yrs = yrs_api,
        notify_fn = config.notify_fn,
        emit_settled_fn = config.emit_settled_fn,
        doc_content = doc.content or "",
        doc_title = doc.title or "",
        seeded = is_seeded,
        live_format = detected_format,
        snapshot = snapshot,
        compacted_seq = loaded.compacted_seq or 0,
        head_seq = loaded.head_seq or 0,
        settled_version = doc.version or 0,
        settled_seq = loaded.settled_seq or 0,
        pending_updates = pending_list,
        pending_count = loaded.pending_count or 0,
        pending_bytes = loaded.pending_bytes or 0,
        dirty = (loaded.head_seq or 0) > (loaded.settled_seq or 0),
        last_dirty_ns = time.now():unix_nano(),
        last_editor_id = last_editor_id,
        last_author_kind = last_author_kind,
        subscribers = {},
        compact_count = tonumber(config.compact_count) or DEFAULT_COMPACT_COUNT,
        compact_bytes = tonumber(config.compact_bytes) or DEFAULT_COMPACT_BYTES,
        settle_idle_ms = tonumber(config.settle_idle_ms) or DEFAULT_SETTLE_IDLE_MS,
        idle_exit_ms = tonumber(config.idle_exit_ms) or DEFAULT_IDLE_EXIT_MS,
        presence_ttl_ms = tonumber(config.presence_ttl_ms) or DEFAULT_PRESENCE_TTL_MS,
        presence_sweep_ms = tonumber(config.presence_sweep_ms) or math.max(50, math.floor((tonumber(config.presence_ttl_ms) or DEFAULT_PRESENCE_TTL_MS) / 3)),
        hot_path_updates = 0,
        compactions = 0,
        agent_edits = 0,
        stale_evictions = 0,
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
        local sub_name = trim(type(cmd.name) == "string" and cmd.name or "")
        local sub_color = trim(type(cmd.color) == "string" and cmd.color or "")
        local sub_kind = (cmd.kind == "agent") and "agent" or "human"
        local now_ns = time.now():unix_nano()
        evict_stale_subscribers(state)
        state.subscribers[user_id] = {
            user_id = user_id,
            name = sub_name ~= "" and sub_name or nil,
            color = sub_color ~= "" and sub_color or nil,
            kind = sub_kind,
            can_write = cmd.can_write == true,
            joined_at = now_ns,
            last_seen_ns = now_ns,
        }
        local editors = list_editors(state)
        fanout_subscribers(state, EVENT_PRESENCE, {
            store_id = state.store_id,
            node_id = state.node_id,
            actor_id = user_id,
            event = "joined",
            editors = editors,
        }, user_id)

        -- Tiptap / Y.XmlFragment clients use race-free client-side CAS seeding
        -- on first open; legacy Y.Text callers auto-seed here seamlessly.
        if not state.seeded and cmd.format ~= "tiptap" then
            local ok, s_err = ensure_legacy_text_seed(state)
            if not ok then
                reply(cmd, { ok = false, error = tostring(s_err) })
                return false
            end
        end

        -- Cold-path reconnect diff if client supplied a state_vector.
        if state.seeded and type(cmd.state_vector) == "string" and #cmd.state_vector > 0 then
            if state.pending_count > 0 then
                local ok, c_err = run_compaction(state)
                if not ok then
                    if is_conflict_err(c_err) then
                        return reply_conflict_exit(cmd, tostring(c_err))
                    end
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
                seeded = state.seeded,
                head_seq = state.head_seq,
                compacted_seq = state.compacted_seq,
                settled_version = state.settled_version,
                can_write = cmd.can_write == true,
                diff_b64 = diff and #diff > 0 and base64.encode(diff) or "",
                updates = {},
                editors = editors,
            })
            return false
        end

        reply(cmd, {
            ok = true,
            seeded = state.seeded,
            content = state.doc_content,
            title = state.doc_title,
            head_seq = state.head_seq,
            compacted_seq = state.compacted_seq,
            settled_version = state.settled_version,
            can_write = cmd.can_write == true,
            snapshot_b64 = state.snapshot ~= "" and base64.encode(state.snapshot) or "",
            updates = encode_pending(state),
            editors = editors,
        })
        return false
    end

    -- Race-free first-open CAS seed for Tiptap Y.XmlFragment("default"), with
    -- explicit force migration when upgrading a legacy Y.Text-only live snapshot.
    if op == "seed" then
        local user_id = trim(cmd.actor_id)
        if user_id == "" or cmd.can_write ~= true then
            reply(cmd, { ok = false, error = "write access required", code = "permission_denied" })
            return false
        end
        local force_migrate = cmd.force == true
        if state.seeded and not force_migrate then
            reply(cmd, {
                ok = true,
                already_seeded = true,
                head_seq = state.head_seq,
                compacted_seq = state.compacted_seq,
                settled_version = state.settled_version,
                snapshot_b64 = state.snapshot ~= "" and base64.encode(state.snapshot) or "",
                updates = encode_pending(state),
            })
            return false
        end
        local bytes = cmd.update_bytes
        if type(bytes) ~= "string" or #bytes == 0 then
            reply(cmd, { ok = false, error = "non-empty seed update required", code = "invalid" })
            return false
        end
        local _, val_err = state.yrs.validate_update(bytes, yrs.MAX_SNAPSHOT_BYTES, yrs.MAX_BLOCKS * 4)
        if val_err then
            reply(cmd, { ok = false, error = tostring(val_err), code = "invalid_crdt_update" })
            return false
        end
        if force_migrate and state.seeded then
            local _, clr_err = state.live_repo.clear(state.store_id, state.node_id)
            if clr_err then
                reply(cmd, { ok = false, error = tostring(clr_err) })
                return false
            end
            state.snapshot = ""
            state.compacted_seq = 0
            state.head_seq = 0
            state.pending_updates = {}
            state.pending_count = 0
            state.pending_bytes = 0
            state.seeded = false
        end
        local won, seed_err = state.live_repo.seed_snapshot_cas(state.store_id, state.node_id, bytes, state.settled_version)
        if seed_err then
            reply(cmd, { ok = false, error = tostring(seed_err) })
            return false
        end
        if won then
            state.snapshot = bytes
            state.seeded = true
            state.live_format = "tiptap"
            touch_subscriber(state, user_id)
            reply(cmd, { ok = true, seeded = true, head_seq = state.head_seq, settled_version = state.settled_version })
            return false
        end
        -- Another actor/node won the DB CAS race; reload winner state.
        local reloaded = state.live_repo.load(state.store_id, state.node_id)
        if reloaded then
            state.snapshot = reloaded.snapshot or ""
            state.compacted_seq = reloaded.compacted_seq or 0
            state.head_seq = reloaded.head_seq or 0
            state.pending_updates = reloaded.updates or {}
            state.pending_count = reloaded.pending_count or 0
            state.pending_bytes = reloaded.pending_bytes or 0
            state.seeded = #state.snapshot > 0 or state.head_seq > 0
        end
        reply(cmd, {
            ok = true,
            already_seeded = true,
            head_seq = state.head_seq,
            snapshot_b64 = state.snapshot ~= "" and base64.encode(state.snapshot) or "",
            updates = encode_pending(state),
        })
        return false
    end

    if op == "leave" then
        local user_id = trim(cmd.actor_id)
        state.subscribers[user_id] = nil
        fanout_subscribers(state, EVENT_PRESENCE, {
            store_id = state.store_id,
            node_id = state.node_id,
            actor_id = user_id,
            event = "left",
            editors = list_editors(state),
        }, user_id)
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

        if not has_ownership(state) then
            return reply_conflict_exit(cmd, "doc_room ownership superseded before update")
        end
        -- Hard memory bound: if pending updates exceed hard cap, compact synchronously
        -- before accepting more deltas so a long-running room stays flat in RAM.
        if state.pending_count >= HARD_MAX_PENDING_UPDATES or state.pending_bytes >= HARD_MAX_PENDING_BYTES then
            local ok, c_err = run_compaction(state)
            if not ok then
                if is_conflict_err(c_err) then
                    return reply_conflict_exit(cmd, "compaction conflict; exiting to converge on winning room")
                end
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
            if is_conflict_err(app_err) then
                -- EVENTUAL split-spawn compensation: DB sequence fence detected
                -- a concurrent writer. Exit cleanly so room_client retries
                -- against the winning / freshly warm-loaded doc_room.
                return reply_conflict_exit(cmd, tostring(app_err))
            end
            reply(cmd, {
                ok = false,
                error = tostring(app_err or "failed to persist update"),
                code = "internal",
            })
            return false
        end

        state.head_seq = next_seq
        state.seeded = true
        state.dirty = true
        state.last_dirty_ns = time.now():unix_nano()
        state.last_editor_id = user_id
        state.last_author_kind = normalize_version_author_kind(kind)
        touch_subscriber(state, user_id)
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
        if not has_ownership(state) then
            return reply_conflict_exit(cmd, "doc_room ownership superseded before agent edit")
        end
        if not state.seeded then
            local ok, s_err = ensure_legacy_text_seed(state)
            if not ok then
                reply(cmd, { ok = false, error = tostring(s_err) })
                return false
            end
        end
        if state.pending_count > 0 then
            local ok, c_err = run_compaction(state)
            if not ok then
                if is_conflict_err(c_err) then
                    return reply_conflict_exit(cmd, tostring(c_err))
                end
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
            local settled_version = state.settled_version
            if cmd.settle == true and state.dirty then
                local saved, s_err = run_settle(state, user_id, "agent", clean_md, cmd.title)
                if s_err or not saved then
                    if is_conflict_err(s_err) then
                        return reply_conflict_exit(cmd, tostring(s_err))
                    end
                    reply(cmd, { ok = false, error = tostring(s_err or "settle failed") })
                    return false
                end
                settled_version = saved.version
            end
            reply(cmd, { ok = true, seq = state.head_seq, noop = true, settled_version = settled_version })
            return false
        end

        local next_seq = state.head_seq + 1
        local appended, app_err = state.live_repo.append_update(
            state.store_id, state.node_id, next_seq, user_id, "agent", delta)
        if not appended or app_err then
            if is_conflict_err(app_err) then
                return reply_conflict_exit(cmd, tostring(app_err))
            end
            reply(cmd, { ok = false, error = tostring(app_err) })
            return false
        end

        state.head_seq = next_seq
        state.seeded = true
        state.live_format = "text"
        state.dirty = true
        state.last_dirty_ns = time.now():unix_nano()
        state.last_editor_id = user_id
        state.last_author_kind = "agent"
        touch_subscriber(state, user_id)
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
            if s_err or not saved then
                if is_conflict_err(s_err) then
                    return reply_conflict_exit(cmd, tostring(s_err))
                end
                reply(cmd, { ok = false, error = tostring(s_err or "settle failed") })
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
        local awareness_b64 = type(cmd.awareness_b64) == "string" and cmd.awareness_b64 or ""
        if #payload > MAX_PRESENCE_BYTES or #awareness_b64 > MAX_PRESENCE_BYTES then
            reply(cmd, { ok = false, error = "presence payload exceeds 4096 bytes", code = "payload_too_large" })
            return false
        end
        local sub = state.subscribers[user_id]
        sub.last_seen_ns = time.now():unix_nano()
        if type(cmd.name) == "string" and trim(cmd.name) ~= "" then sub.name = trim(cmd.name) end
        if type(cmd.color) == "string" and trim(cmd.color) ~= "" then sub.color = trim(cmd.color) end
        if cmd.kind == "agent" or cmd.kind == "human" then sub.kind = cmd.kind end
        -- Server-stamped actor_id prevents identity spoofing on carets/presence.
        fanout_subscribers(state, EVENT_PRESENCE, {
            store_id = state.store_id,
            node_id = state.node_id,
            actor_id = user_id,
            name = sub.name,
            color = sub.color,
            kind = sub.kind,
            awareness_b64 = awareness_b64 ~= "" and awareness_b64 or nil,
            payload = payload,
            editors = list_editors(state),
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
        if not has_ownership(state) then
            return reply_conflict_exit(cmd, "doc_room ownership superseded before settle")
        end
        touch_subscriber(state, user_id)
        local md = type(cmd.markdown) == "string" and cmd.markdown
            or (type(cmd.content) == "string" and cmd.content or nil)
        local saved, s_err = run_settle(state, user_id, cmd.author_kind or "human", md, cmd.title, cmd.actor_name)
        if s_err or not saved then
            if is_conflict_err(s_err) then
                return reply_conflict_exit(cmd, tostring(s_err))
            end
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

    -- Reset live CRDT state after a Restore or direct server content replacement
    -- so connected editors cleanly re-hydrate from the restored Markdown.
    if op == "reset_live" then
        state.live_repo.clear(state.store_id, state.node_id)
        state.snapshot = ""
        state.seeded = false
        state.compacted_seq = 0
        state.head_seq = 0
        state.pending_updates = {}
        state.pending_count = 0
        state.pending_bytes = 0
        state.dirty = false
        if type(cmd.content) == "string" then state.doc_content = cmd.content end
        if type(cmd.title) == "string" then state.doc_title = cmd.title end
        if tonumber(cmd.version) then state.settled_version = tonumber(cmd.version) end
        state.settled_seq = 0
        fanout_subscribers(state, EVENT_RESET, {
            store_id = state.store_id,
            node_id = state.node_id,
            version = state.settled_version,
            content = state.doc_content,
            title = state.doc_title,
        }, nil)
        reply(cmd, { ok = true, version = state.settled_version })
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
        local reader = state.yrs.read_markdown or state.yrs.read_text
        local text, r_err = reader(current_state)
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

    -- Low-pressure reconciliation op invoked by doc_reconciler for orphaned
    -- dirty documents (head_seq > settled_seq). Skips immediately if any active
    -- editor is currently connected so live sessions are never disrupted.
    if op == "reconcile" then
        if not has_ownership(state) then
            return reply_conflict_exit(cmd, "doc_room ownership superseded before reconcile")
        end
        local subs = subscriber_count(state)
        if subs > 0 then
            reply(cmd, {
                ok = true,
                skipped = true,
                reason = "active_editors",
                subscribers = subs,
            })
            return false
        end
        if not state.dirty and state.head_seq <= state.settled_seq then
            reply(cmd, {
                ok = true,
                skipped = true,
                reason = "already_settled",
                settled_version = state.settled_version,
                settled_seq = state.settled_seq,
            })
            return false
        end
        local actor = trim(cmd.actor_id) ~= "" and trim(cmd.actor_id) or "system:reconciler"
        local saved, s_err = run_settle(state, actor, state.last_author_kind or "human", nil, nil, nil, true)
        if s_err or not saved then
            if is_conflict_err(s_err) then
                return reply_conflict_exit(cmd, tostring(s_err))
            end
            reply(cmd, { ok = false, error = tostring(s_err or "reconcile settle failed") })
            return false
        end
        reply(cmd, {
            ok = true,
            reconciled = true,
            version = saved.version,
            settled_seq = state.settled_seq,
            unchanged = saved.unchanged == true,
            content_bytes = #(saved.content or ""),
        })
        return false
    end

    if op == "compact" then
        local ok, c_err = run_compaction(state)
        if not ok and is_conflict_err(c_err) then
            return reply_conflict_exit(cmd, tostring(c_err))
        end
        reply(cmd, { ok = ok, error = c_err and tostring(c_err) or nil, compacted_seq = state.compacted_seq })
        return false
    end

    if op == "stats" then
        reply(cmd, {
            ok = true,
            store_id = state.store_id,
            node_id = state.node_id,
            subscribers = subscriber_count(state),
            editors = list_editors(state),
            seeded = state.seeded,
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
            stale_evictions = state.stale_evictions or 0,
            live_format = state.live_format,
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

    -- Ephemeral session-driven registration uses EVENTUAL scope (avoiding Raft
    -- CONSISTENT consensus churn per document open/close). Rare split-spawn
    -- windows during gossip convergence are fenced by DB PRIMARY KEY
    -- (store_id, node_id, seq) + CAS, triggering conflict-exit compensation so
    -- room_client transparently retries against the winning actor.
    local registered, reg_err = process.registry.register(name, nil, process.registry.EVENTUAL)
    if not registered then
        if config.ready_pid and config.ready_topic then
            process.send(config.ready_pid, config.ready_topic, { ok = false, already_registered = true, error = tostring(reg_err) })
        end
        return { ok = false, already_registered = true }
    end

    local state, load_err = load_state(config)
    if load_err or not state then
        safe_unregister(name)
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
    local sweep_timer: any = nil

    -- Allocate at most ONE pending timer per kind so rapid editing bursts never
    -- accumulate hundreds of live Go runtime timer channels.
    local function ensure_timers()
        if state.dirty then
            if not settle_timer then
                settle_timer = time.after(tostring(state.settle_idle_ms) .. "ms")
            end
        else
            settle_timer = nil
        end
        if subscriber_count(state) == 0 then
            sweep_timer = nil
            if not idle_timer then
                idle_timer = time.after(tostring(state.idle_exit_ms) .. "ms")
            end
        else
            idle_timer = nil
            if not sweep_timer and state.presence_ttl_ms > 0 then
                sweep_timer = time.after(tostring(state.presence_sweep_ms) .. "ms")
            end
        end
    end

    ensure_timers()

    while true do
        local cases: { any } = {
            events_ch:case_receive(),
            cmd_ch:case_receive(),
        }
        if settle_timer then cases[#cases + 1] = settle_timer:case_receive() end
        if idle_timer then cases[#cases + 1] = idle_timer:case_receive() end
        if sweep_timer then cases[#cases + 1] = sweep_timer:case_receive() end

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
            ensure_timers()
        elseif sweep_timer and selected.channel == sweep_timer then
            sweep_timer = nil
            evict_stale_subscribers(state)
            ensure_timers()
        elseif settle_timer and selected.channel == settle_timer then
            settle_timer = nil
            if state.dirty then
                local elapsed_ms = math.floor((time.now():unix_nano() - (state.last_dirty_ns or 0)) / 1000000)
                if elapsed_ms < state.settle_idle_ms then
                    local remain = math.max(50, state.settle_idle_ms - elapsed_ms)
                    settle_timer = time.after(tostring(remain) .. "ms")
                else
                    local _, s_err = run_settle(state, state.last_editor_id, "human")
                    if s_err then logger:warn("idle settle failed", { node_id = node_id, error = tostring(s_err) }) end
                end
            end
            ensure_timers()
        elseif idle_timer and selected.channel == idle_timer then
            idle_timer = nil
            evict_stale_subscribers(state)
            if subscriber_count(state) == 0 then
                if state.pending_count > 0 then run_compaction(state) end
                if state.dirty then run_settle(state, state.last_editor_id, "human") end
                break
            end
            ensure_timers()
        end
    end

    process.unlisten(cmd_ch)
    safe_unregister(name)
    return {
        ok = true,
        exited_idle = true,
        head_seq = state.head_seq,
        compacted_seq = state.compacted_seq,
        settled_version = state.settled_version,
    }
end

return { run = run, TOPIC = TOPIC, room_name = room_name }
