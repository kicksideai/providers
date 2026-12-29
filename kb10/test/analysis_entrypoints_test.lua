-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local registry = require("registry")
local contract = require("contract")
local security = require("security")
local uuid = require("uuid")
local sql = require("sql")
local store = require("store")
local materializer = require("materializer")
local models = require("models")
local kb_answer = require("kb_answer")
local source_worker = require("source_worker")
local digest = require("digest")

local function grant_analysis_access(component_id: string)
    local db = assert(sql.get("app:db"))
    assert(db:execute([[INSERT INTO kickside_components
        (component_id, impl_id, private_context, created_at, updated_at)
        VALUES ($1, 'kickside.kb10:embeddable', '{}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)]], { component_id }))
    assert(db:execute([[INSERT INTO kickside_component_access
        (access_id, subject_type, subject_id, component_id, source_component_id, access_mask, created_at)
        VALUES ($1, 'user', 'analysis-test', $2, $3, 1, CURRENT_TIMESTAMP)]], { uuid.v7(), component_id, component_id }))
    assert(select(2, db:release()) == nil)
end

local function revoke_analysis_access(component_id: string)
    local db = assert(sql.get("app:db"))
    db:execute("DELETE FROM kickside_component_access WHERE component_id = $1", { component_id })
    db:execute("DELETE FROM kickside_components WHERE component_id = $1", { component_id })
    db:release()
end

local function define_tests()
    test.describe("analysis availability through engine descriptors", function()
        for _, mode in ipairs({ "legacy", "configured", "model-limited", "length", "length-error", "invalid", "rewrite-length", "rewrite-invalid" }) do
            test.it("handles a 45-passage rerank request with " .. mode, function()
                local id = uuid.v7()
                local model = "rerank-" .. id
                local rewrite = mode == "rewrite-length" or mode == "rewrite-invalid"
                local ok, failure = pcall(function()
                    assert(models.upsert_card({ name = model, class = {}, provider_id = "app.analysis:provider",
                        provider_model = mode, capabilities = { "embed", "structured_output" },
                        dimensions = 512, max_tokens = 32768, output_tokens = mode == "model-limited" and 256 or 2048 }))
                    local config = { analysis_model = model, enable_reranking = false }
                    if rewrite then config.analysis_model = false end
                    assert(store.create_store(id, model, config, { kb_type = "document" }))
                    grant_analysis_access(id)
                    local document = assert(store.insert_node(id, { node_type = "document", content = "Reference" }))
                    for index = 1, 45 do
                        local kind = index == 45 and "summary" or "chunk"
                        local node = assert(store.insert_node(id, { node_type = kind, parent_id = document,
                            content = "Reference passage " .. tostring(index) }))
                        local vector = { 1, index / 45 }
                        for i = 3, 512 do vector[i] = 0 end
                        assert(store.insert_embedding(id, node, kind, document, vector))
                    end
                    local definition = assert(contract.get("kickside.contract:queryable"))
                    local descriptor = assert(registry.get("kickside.kb10:engine_document"))
                    local engine = assert(definition:with_actor(security.new_actor("analysis-test", {}))
                        :with_scope(security.named_scope("wippy.security:process"))
                        :open(descriptor.meta.query_binding, { component_id = id }))
                    local baseline = assert(engine:query({ query = "horizon", limit = 45 }))
                    test.eq(baseline.count, 45)
                    config.analysis_model = model
                    config.enable_reranking = not rewrite
                    if mode == "configured" then config.rerank_candidate_count = 32 end
                    assert(store.update_config(id, config))
                    if mode == "legacy" then test.is_nil(assert(store.get_store(id)).config.rerank_candidate_count) end
                    local degraded = mode == "length" or mode == "length-error" or mode == "invalid" or rewrite
                    local result, err = engine:query({ query = "horizon", limit = degraded and 45 or 8 })
                    test.is_nil(err, tostring(err))
                    test.is_true(result.success)
                    if degraded then
                        local diagnostic = rewrite and result.retrieval.analysis or result.retrieval.rerank
                        test.eq(diagnostic.status, "degraded")
                        test.eq(diagnostic.reason, (mode == "invalid" or mode == "rewrite-invalid") and "invalid_output" or "length")
                        test.eq(result.count, baseline.count)
                        for index, item in ipairs(result.items) do test.eq(item.id, baseline.items[index].id) end
                    else
                        local count = mode == "configured" and 32 or mode == "model-limited" and 24 or 40
                        test.eq(result.retrieval.rerank.candidate_count, count)
                        test.eq(result.items[1].id, baseline.items[count].id)
                        test.eq(result.next_offset, 8)
                        local second = assert(engine:query({ query = "horizon", limit = 8, offset = 8 }))
                        test.eq(second.items[1].id, baseline.items[count - 8].id)
                    end
                end)
                revoke_analysis_access(id)
                test.is_nil(select(2, store.delete_store(id)))
                test.is_nil(select(2, models.delete_card(model)))
                if not ok then error(failure) end
            end)
        end
        for _, mode in ipairs({ "summary-length", "batch-length", "batch-good", "digest-length", "digest-invalid" }) do
            test.it("handles " .. mode .. " from a routed ingest model", function()
                local id = uuid.v7()
                local model = "ingest-budget-" .. id
                local ok, failure = pcall(function()
                    assert(models.upsert_card({ name = model, class = {}, provider_id = "app.analysis:provider",
                        provider_model = mode, capabilities = { "generate" }, max_tokens = 32768, output_tokens = 4096 }))
                    if mode == "summary-length" then
                        local summary, err = source_worker.default_summarizer("Source text", model, 2400, "")
                        test.is_nil(summary)
                        test.contains(tostring(err), "length")
                    elseif mode == "batch-length" then
                        local prefixes, err = source_worker.default_batch_enricher("Source text", "Summary", { "Chunk" }, model)
                        test.is_nil(prefixes)
                        test.contains(tostring(err), "length")
                    elseif mode == "batch-good" then
                        local chunks = {}
                        for i = 1, 40 do chunks[i] = "Chunk " .. tostring(i) end
                        local prefixes, err = source_worker.default_batch_enricher("Source text", "Summary", chunks, model)
                        test.is_nil(err, tostring(err))
                        test.eq(#prefixes, 40)
                        test.eq(prefixes[40], "Context")
                    else
                        assert(store.create_store(id, "class:embed", { summary_model = model }, { kb_type = "document" }))
                        local document = assert(store.insert_node(id, { node_type = "document", content = "Source text" }))
                        assert(store.insert_node(id, { node_type = "summary", parent_id = document, content = "Original content" }))
                        assert(store.set_descriptions(id, "Prior tagline", "Prior description"))
                        local result, err = digest.run_for_component(id)
                        test.is_nil(result)
                        test.contains(tostring(err), mode == "digest-length" and "length" or "invalid")
                        test.eq(assert(store.get_store(id)).auto_description, "Prior description")
                    end
                end)
                if mode == "digest-length" or mode == "digest-invalid" then test.is_nil(select(2, store.delete_store(id))) end
                test.is_nil(select(2, models.delete_card(model)))
                if not ok then error(failure) end
            end)
        end
        for _, kind in ipairs({ "document", "wiki" }) do
            test.it("retrieves, analyzes and preserves model errors for " .. kind, function()
                local id = uuid.v7()
                local name = "analysis-" .. id
                local configured = "class:" .. name
                local function card(classes: any, provider_model: string)
                    local _, err = models.upsert_card({ name = name, class = classes,
                        provider_id = "app.analysis:provider", provider_model = provider_model,
                        capabilities = { "generate", "structured_output", "embed" },
                        dimensions = 512, max_tokens = 4096, output_tokens = 1024 })
                    test.is_nil(err)
                end
                local ok, failure = pcall(function()
                    card({}, "available")
                    local _, create_err = store.create_store(id, name, { analysis_model = configured },
                        { kb_type = kind, is_graph = kind == "wiki" })
                    test.is_nil(create_err)
                    grant_analysis_access(id)
                    local descriptor, descriptor_err = registry.get("kickside.kb10:engine_" .. kind)
                    test.is_nil(descriptor_err)
                    local definition, definition_err = contract.get("kickside.contract:queryable")
                    test.is_nil(definition_err)
                    local engine, open_err = definition:with_actor(security.new_actor("analysis-test", {}))
                        :with_scope(security.named_scope("wippy.security:process"))
                        :open(descriptor.meta.query_binding, { component_id = id })
                    test.is_nil(open_err)
                    local function ask_unavailable()
                        local previous = kb_answer._kb_search
                        kb_answer._kb_search = {
                            config = function()
                                local row, err = store.get_store(id)
                                return row and row.config, descriptor.meta, err
                            end,
                            query = function(_, opts) return engine:query(opts) end,
                        }
                        local asked, result, err = pcall(kb_answer.ask, id, { query = "reference" })
                        kb_answer._kb_search = previous
                        if not asked then error(result) end
                        test.is_nil(result)
                        test.is_true(errors.is(err, errors.UNAVAILABLE), tostring(err))
                        test.contains(tostring(err), "No models found for class: " .. name)
                    end
                    local empty, empty_err = engine:query({ query = "reference" })
                    test.is_nil(empty_err)
                    test.eq(empty.count, 0)
                    test.eq(empty.retrieval.analysis.reason, "no_models_for_class")
                    ask_unavailable()
                    local lineage = { external_source = "test", external_id = "reference", external_version = "1",
                        thread_event_id = uuid.v7(), thread_event_seq = 1,
                        source_ref = { thread_id = id, external_source = "test", external_id = "reference", external_version = "1" } }
                    lineage.source_ref.thread_event_id = lineage.thread_event_id
                    lineage.source_ref.thread_event_seq = lineage.thread_event_seq
                    local vector = {}
                    for i = 1, 512 do vector[i] = i == 1 and 1 or 0 end
                    local children = {}
                    for _, node_type in ipairs({ "summary", "chunk" }) do
                        children[#children + 1] = { node = { node_type = node_type, content = "Reference passage",
                            content_type = "text/plain", metadata = lineage }, embedding = vector }
                    end
                    local _, seed_err = materializer.replace_document(materializer, { store_id = id,
                        document = { node_type = "document", content = "Reference passage", content_type = "text/plain", metadata = lineage },
                        children = children })
                    test.is_nil(seed_err)
                    local result, err = engine:query({ query = "reference" })
                    test.is_nil(err)
                    test.is_true(result.success)
                    test.eq(result.items[1].content, "Reference passage")
                    test.eq(result.retrieval.strategy, "plain")
                    test.eq(result.retrieval.analysis.status, "unavailable")
                    test.eq(result.retrieval.analysis.model, configured)
                    ask_unavailable()
                    card({ name }, "available")
                    result, err = engine:query({ query = "reference" })
                    test.is_nil(err)
                    test.is_true(result.success)
                    test.eq(result.items[1].content, "Reference passage")
                    test.is_nil(result.retrieval)
                    card({ name }, "unavailable")
                    for _, identifier in ipairs({ configured, name, "missing-" .. id }) do
                        local _, update_err = store.update_config(id, { analysis_model = identifier })
                        test.is_nil(update_err)
                        result, err = engine:query({ query = "reference" })
                        test.is_nil(result)
                        test.not_nil(err)
                        test.contains(tostring(err), "document analysis failed")
                    end
                end)
                revoke_analysis_access(id)
                local _, delete_err = store.delete_store(id)
                test.is_nil(delete_err)
                local _, card_err = models.delete_card(name)
                test.is_nil(card_err)
                if not ok then error(failure) end
            end)
        end
    end)
end
local cases = test.run_cases(define_tests)
return { run = function(options) return cases(options) end }
