local logger = require("logger")
local time = require("time")
local channel = require("channel")
local process = require("process")
local errors = require("errors")
local agent_context = require("agent_context")
local treatment = require("treatment")
local model_budget = require("model_budget")
local text_limits = require("text_limits")
local kb_types = require("kb_types")
local engines = require("engines")
local node_store = require("node_store")
local wiki_structure = require("wiki_structure")
local execution_identity = require("execution_identity")
local enrichment_consts = require("enrichment_consts")

local log = logger:named("kb.enrichment")
local CONCEPT_PLACEMENT_FUNC = "kickside.kb10.graph:concept_placement"
-- Runs under the KB owner identity to write the enrichment attention flags onto
-- the KB's public component meta; the enrichment process actor has no write grant
-- on the KB.
local ENRICHMENT_STATE_FUNC = "kickside.kb10.graph:enrichment_state"

local function store_for_component(component_id: string): (any, any, any, string?)
    local row, err = node_store:get_store({ component_id = component_id })
    if err or not row then return nil, nil, nil, tostring(err or "knowledge base not found") end
    return node_store, row, engines.resolve(row.kb_type), nil
end

local DEBOUNCE_DELAY = "5s"
-- Treatment (graph dedup) is heavier and per-KB, not per-document, so it coalesces
-- a whole ingest session behind a much larger window than per-document enrichment.
local TREATMENT_DEBOUNCE = "120s"
local MAX_FALLBACK_CHUNKS = 200

local function frozen_identity(identity_row: any): (any?, string?)
    if type(identity_row) ~= "table" then
        return nil, "execution_identity is required"
    end
    local row = identity_row :: { actor_id: any, actor_context: any }
    local frozen, row_err = execution_identity.from_row(row.actor_id, row.actor_context)
    if row_err or not frozen then
        return nil, "execution identity: " .. tostring(row_err)
    end
    return frozen, nil
end

local function run_concept_placement(store_id: string, component_id: string, document_node_id: string, store_data: any, engine: any, user_id: string?, identity_row: any): (boolean, any?)
    local config = engines.apply_default_config(store_data.config, engine)
    local extraction_model = config.extraction_model :: string?
    local embedding_model = store_data.embedding_model :: string

    local args: { [string]: any } = {
        store_id = store_id,
        component_id = component_id,
        document_node_id = document_node_id,
        embedding_model = embedding_model,
        extraction_model = extraction_model,
        user_id = user_id,
        graph_link_depth = tonumber(config.depth),
    }

    local result, err
    local frozen, frozen_err = frozen_identity(identity_row)
    if not frozen then
        log:error("graph placement missing execution identity", { component_id = component_id, error = tostring(frozen_err) })
        return false, tostring(frozen_err or "execution_identity is required")
    end
    result, err = execution_identity.run_as(frozen, CONCEPT_PLACEMENT_FUNC, args, { deferred_owner = "kickside.kb10.graph:enrichment_service" })

    if err then
        log:error("concept placement failed", { store_id = store_id, error = err })
        return false, err
    else
        log:info("concept placement completed", {
            store_id = store_id,
            document_node_id = document_node_id,
            action = result and result.action,
        })
    end

    return true, nil
end

local function run_agent_enrichment(store, store_id, component_id, document_node_id, store_data, user_id, ctx, run_flow): (boolean, any?)
    local enrichment_agent_id = store_data.enrichment_agent_id
    local embedding_model = store_data.embedding_model

    local doc_node, doc_err = store:get_node({ store_id = store_id, node_id = document_node_id })
    if doc_err then
        log:error("document node not found", { store_id = store_id, node_id = document_node_id, error = doc_err })
        return false, tostring(doc_err)
    end

    local content = doc_node.content or ""
    if content == "" then
        local chunks, chunk_err = store:browse_nodes({ store_id = store_id, opts = {
            parent_id = document_node_id, node_type = kb_types.NODE_TYPE.CHUNK,
            limit = MAX_FALLBACK_CHUNKS + 1, include_content = true,
        } })
        if chunk_err then return false, tostring(chunk_err) end
        if chunks and #chunks > MAX_FALLBACK_CHUNKS then
            return false, "graph enrichment reached the fallback chunk limit"
        end
        local content_parts = {}
        for _, chunk in ipairs(chunks or {}) do
            if chunk.content then table.insert(content_parts, chunk.content) end
        end
        content = table.concat(content_parts, "\n\n")
    end
    if content == "" then
        log:warn("no content to enrich", { store_id = store_id, node_id = document_node_id })
        return false, "no content to enrich"
    end

    local title = ""
    if doc_node.metadata and doc_node.metadata.title then
        title = doc_node.metadata.title
    end

    local agent_ctx = ctx or agent_context.new()

    local agent_id = "user_agent:" .. enrichment_agent_id
    local agent, agent_err = agent_ctx:load_agent(agent_id)
    if not agent then
        log:error("failed to load enrichment agent", {
            store_id = store_id,
            agent_id = enrichment_agent_id,
            error = agent_err
        })
        -- A NOT_FOUND load failure means the configured enrichment_agent_id no longer
        -- resolves (deleted/unresolvable). The caller detects this kind to fall back to
        -- default placement instead of losing graph enrichment for the KB.
        return false, (errors.new({
            message = "enrichment agent unresolved: " .. tostring(agent_err or enrichment_agent_id),
            kind = errors.NOT_FOUND,
        }) :: any)
    end

    local user_message = "Analyze the following document and extract concepts, entities, and relationships into the knowledge graph.\n\n"
    if title ~= "" then
        user_message = user_message .. "Document: " .. title .. "\n\n"
    end
    local content_limit, budget_err = model_budget.input_bytes(agent.model, agent.max_tokens,
        #user_message + #(agent.system_prompt or "") + 1024)
    if not content_limit then return false, budget_err end
    if #content > content_limit then
        log:info("graph enrichment preview limited by model context", { store_id = store_id, input_bytes = content_limit })
        content = text_limits.prefix(content, content_limit)
    end
    if content == "" then return false, "model context has no room for graph enrichment content" end
    user_message = user_message .. content

    local result, run_err = run_flow({
        enrichment_agent_id = enrichment_agent_id, message = user_message,
        store_id = store_id, component_id = component_id, embedding_model = embedding_model,
    })

    if model_budget.is_length(result, run_err) then
        return false, "graph enrichment stopped at the model output limit (length)"
    end
    if run_err or not result or result.success == false then
        local failure = run_err or (result and result.error)
        if type(failure) == "table" then failure = failure.message or failure.reason end
        return false, tostring(failure or "graph enrichment did not complete")
    end

    log:info("agent enrichment completed", { store_id = store_id, document_node_id = document_node_id })
    return true, nil
end

-- set_enrichment_state surfaces the enrichment attention flags on the KB's public
-- component meta (or clears them after a successful pass), so a failed graph pass
-- is visible on the KB surface rather than silently swallowed. The write runs
-- under the KB owner identity (the enrichment process actor holds no grant on the
-- KB). state carries the enrichment_state function's args minus component_id:
-- { error = reason } | { enrichment_agent_id = id } | { clear = "error" | "all" }.
local function set_enrichment_state(component_id: string, state: any, identity_row: any): (boolean?, string?)
    local frozen, frozen_err = frozen_identity(identity_row)
    if not frozen then
        return nil, frozen_err
    end
    local payload: { [string]: any } = { component_id = component_id }
    if type(state) == "table" then
        for key, value in pairs(state :: { [string]: any }) do
            payload[key] = value
        end
    end
    local _, err = execution_identity.run_as(frozen, ENRICHMENT_STATE_FUNC, payload, { deferred_owner = "kickside.kb10.graph:enrichment_service" })
    if err then
        return nil, tostring(err)
    end
    return true, nil
end

local function run_enrichment(store_id: string, component_id: string, document_node_id: string, user_id: string?, identity_row: any, deps: any?): (boolean?, any?)
    deps = type(deps) == "table" and deps or {}
    local load_store = deps.store_for_component or store_for_component
    local run_agent = deps.run_agent_enrichment or run_agent_enrichment
    local run_default = deps.run_concept_placement or run_concept_placement
    local mark_state = deps.set_enrichment_state or set_enrichment_state
    local sync_wiki = deps.sync_wiki_document or wiki_structure.sync_ingested_document

    local store, store_data, engine, store_err = load_store(component_id)
    if store_err then
        return nil, store_err
    end

    -- Whether this store gets a concept-graph pass is declared by its engine
    -- (is_graph), resolved from kb_type — not a hardcoded type check, so wiki and
    -- any future graph-shaped engine enrich without editing this guard.
    if not (engine and engine.is_graph) then
        return true, nil
    end

    -- Extract headings and [[Page#Section]] wiki links for ingested wiki docs
    -- (e.g. via EmbedToKB / uploads) before running concept placement.
    if store_data.kb_type == "wiki" then
        local _, sync_err = sync_wiki(store_id, document_node_id)
        if sync_err then
            log:warn("wiki link sync failed during enrichment", {
                store_id = store_id,
                document_node_id = document_node_id,
                error = tostring(sync_err),
            })
        end
    end

    local enrichment_agent_id = store_data.enrichment_agent_id
    local ok = true
    local err = nil
    local agent_dangling = false
    if enrichment_agent_id and enrichment_agent_id ~= "" then
        local function run_flow(args: any): (any, any)
            local frozen, frozen_err = frozen_identity(identity_row)
            if not frozen then return nil, frozen_err end
            return execution_identity.run_as(frozen, "kickside.kb10.graph:enrichment_flow", args,
                { deferred_owner = "kickside.kb10.graph:enrichment_service" })
        end
        ok, err = run_agent(store, store_id, component_id, document_node_id, store_data, user_id, nil, run_flow)
        -- A deleted/unresolvable custom enrichment agent must not permanently stop
        -- graph enrichment: surface the stale reference on the KB and continue with
        -- the default concept placement instead of the custom agent.
        if not ok and errors.is(err, errors.NOT_FOUND) then
            log:warn("custom enrichment agent unresolved; falling back to default placement", {
                component_id = component_id,
                enrichment_agent_id = enrichment_agent_id,
            })
            agent_dangling = true
            local _, state_err = mark_state(component_id, { enrichment_agent_id = enrichment_agent_id }, identity_row)
            if state_err then return nil, state_err end
            ok, err = run_default(store_id, component_id, document_node_id, store_data, engine, user_id, identity_row)
        end
    else
        ok, err = run_default(store_id, component_id, document_node_id, store_data, engine, user_id, identity_row)
    end
    if not ok then
        log:warn("graph enrichment step failed", { component_id = component_id, error = tostring(err) })
        local _, state_err = mark_state(component_id, { error = tostring(err) }, identity_row)
        if state_err then return nil, tostring(err) .. "; enrichment state: " .. state_err end
        return nil, err
    else
        -- A successful pass retires the standing failure flag. The agent-missing
        -- flags persist while the dangling agent reference remains configured; a
        -- pass that ran the configured agent clears them too.
        local _, state_err = mark_state(component_id, { clear = agent_dangling and "error" or "all" }, identity_row)
        if state_err then return nil, state_err end
        return true, nil
    end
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

local function main()
    local events_ch = process.events()
    local claimed, cancelled, reg_err = claim_singleton(enrichment_consts.PROCESS, events_ch)
    if cancelled then return end
    if not claimed then error(reg_err) end
    local msg_ch = process.listen(enrichment_consts.TOPIC, { message = true })

    local pending = {}

    log:info("enrichment service started")

    while true do
        local cases = {
            events_ch:case_receive(),
            msg_ch:case_receive(),
        }

        for _, entry in pairs(pending) do
            cases[#cases + 1] = entry.timer:case_receive()
        end

        local result = channel.select(cases)

        if result.channel == events_ch then
            local event = result.value
            if event.kind == process.event.CANCEL then
                process.unlisten(msg_ch)
                log:info("enrichment service stopping")
                return
            end
        elseif result.channel == msg_ch then
            local data = result.value:payload():data()
            local store_id = type(data.store_id) == "string" and data.store_id or nil
            local component_id = type(data.component_id) == "string" and data.component_id or nil
            local document_node_id = type(data.document_node_id) == "string" and data.document_node_id or nil
            local user_id = type(data.user_id) == "string" and data.user_id or nil

            if data.kind == "treat" then
                -- Graph treatment (dedup): debounce per-KB with a large window so it
                -- runs once per ingest session, not per document.
                local kb = type(component_id) == "string" and component_id or nil
                if kb and kb ~= "" then
                    local key = kb .. ":treat"
                    local entry = pending[key]
                    if entry then
                        entry.timer = time.after(TREATMENT_DEBOUNCE)
                        if data.execution_identity then entry.execution_identity = data.execution_identity end
                    else
                        pending[key] = {
                            timer = time.after(TREATMENT_DEBOUNCE),
                            kind = "treat",
                            store_id = store_id,
                            component_id = kb,
                            user_id = user_id,
                            forced = data.forced == true,
                            execution_identity = data.execution_identity,
                        }
                        log:debug("treatment debounce started", { kb_id = kb })
                    end
                end
            elseif store_id and store_id ~= "" and component_id and component_id ~= "" and document_node_id and document_node_id ~= "" then
                local key = store_id .. ":" .. document_node_id
                local entry = pending[key]
                if entry then
                    entry.timer = time.after(DEBOUNCE_DELAY)
                    if data.execution_identity then entry.execution_identity = data.execution_identity end
                    log:debug("enrichment debounce reset", { store_id = store_id })
                else
                    pending[key] = {
                        timer = time.after(DEBOUNCE_DELAY),
                        kind = "enrich",
                        store_id = store_id,
                        component_id = component_id,
                        document_node_id = document_node_id,
                        user_id = user_id,
                        execution_identity = data.execution_identity,
                    }
                    log:debug("enrichment debounce started", { store_id = store_id })
                end
            end
        else
            for key, entry in pairs(pending) do
                if result.channel == entry.timer then
                    pending[key] = nil
                    if entry.kind == "treat" then
                        log:info("treatment debounce fired", { kb_id = entry.component_id })
                        local kb_id = type(entry.component_id) == "string" and entry.component_id or ""
                        local ok, err = pcall(treatment.run_for_component, kb_id, { force = entry.forced == true })
                        if not ok then
                            log:error("treatment failed", { kb_id = entry.component_id, error = tostring(err) })
                        end
                    else
                        log:info("enrichment debounce fired", { store_id = entry.store_id, document_node_id = entry.document_node_id })
                        local ok, err = run_enrichment( entry.store_id, entry.component_id, entry.document_node_id, entry.user_id, entry.execution_identity)
                        if not ok then
                            log:error("enrichment failed", { store_id = entry.store_id, error = tostring(err) })
                        end
                    end
                    break
                end
            end
        end
    end
end

return {
    main = main,
    _claim_singleton = claim_singleton,
    _run_concept_placement = run_concept_placement,
    _run_agent_enrichment = run_agent_enrichment,
    _run_enrichment = run_enrichment,
}
