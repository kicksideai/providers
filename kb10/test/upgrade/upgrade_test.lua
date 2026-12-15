-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local contract = require("contract")
local funcs = require("funcs")
local registry = require("registry")
local security = require("security")
local sql = require("sql")
local time = require("time")
local models = require("models")
local store = require("store")
local test = require("test")
local migration_runner = require("migration_runner")

local OWNER = "published-kb10-upgrade-owner"
local MODEL = "published-kb10-upgrade-model"
local KINDS = { "document", "wiki" }
local ROW_KEYS_MIGRATION = "kickside.kb10.migrations:10_sqlite_search_row_keys"

local function check_migrations(expect_postgres_pending)
    local report = migration_runner.setup("app:db"):status()
    test.is_nil(report.error)
    local pending = expect_postgres_pending and report.db_type == sql.type.POSTGRES
    local row_keys_status, pending_count = nil, 0
    for _, migration in ipairs(report.migrations) do
        if migration.id == ROW_KEYS_MIGRATION then
            row_keys_status = migration.status
        end
        if migration.id:match("^kickside%.kb10%.migrations:") and migration.status == "pending" then
            pending_count = pending_count + 1
        end
    end
    test.eq(row_keys_status, pending and "pending" or "applied", ROW_KEYS_MIGRATION)
    test.eq(pending_count, pending and 1 or 0, "pending KB10 migrations")
end

local function scope()
    return assert(security.named_scope("wippy.security:process"))
end

local function actor()
    return assert(security.new_actor(OWNER, { security_groups = { "app:user" } }))
end

local function knowledge(method, args)
    return assert(funcs.new():with_actor(actor()):with_scope(scope())
        :call("kickside.knowledge.registry:" .. method, args))
end

local function open(contract_id, binding, id)
    return assert(assert(contract.get(contract_id)):with_actor(actor()):with_scope(scope())
        :open(binding, { component_id = id }))
end

local function engine(kind)
    return assert(registry.get("kickside.kb10:engine_" .. kind)).meta
end

local function wait_for(description, check)
    local deadline = time.now():add("45s")
    repeat
        local result = check()
        if result then return result end
        time.sleep("100ms")
    until time.now():after(deadline)
    error("Timed out waiting for " .. description)
end

local function upload(id, binding, kind, number)
    local title = "Horizon " .. kind .. " " .. number
    local text = title .. "\n\n" .. string.rep("Horizon reference passage. ", 350)
    local result = assert(open("kickside.contract:embeddable", binding, id):embed_content({
        title = title, content = text, content_type = "text/plain",
    }))
    test.eq(result.status, "queued", tostring(result.error))
end

local function wait_for_digest(id, kind, documents, tokens)
    local prefix = "Horizon digest of " .. documents .. " at "
    local row = wait_for(kind .. " digest for " .. documents .. " documents", function()
        local current = assert(store.get_store(id))
        if (current.auto_description or ""):sub(1, #prefix) == prefix then return current end
    end)
    if tokens then test.eq(row.auto_description, prefix .. tokens .. " tokens") end
    test.eq(assert(store.count_nodes(row.id, { scope = "documents" })), documents)
end

local seed = test.run_cases(function()
    test.describe("Published KB10", function()
        test.it("reports the expected migration status on 0.2.66", function()
            check_migrations(true)
        end)
        test.it("persists two knowledge bases and their indexed documents", function()
            local db = assert(sql.get("app:db"))
            assert(db:execute("INSERT INTO app_users (user_id,email,password_hash) VALUES ($1,$2,'!fixture')",
                { OWNER, OWNER .. "@test.invalid" }))
            assert(db:execute("INSERT INTO app_user_groups (user_id,group_id) VALUES ($1,'app:user')", { OWNER }))
            db:release()
            assert(models.upsert_card({ name = MODEL, class = {}, provider_id = "app.analysis:provider",
                provider_model = "published-upgrade", capabilities = { "embed", "generate", "structured_output" },
                dimensions = 512, max_tokens = 32768, output_tokens = 4096 }))

            for _, kind in ipairs(KINDS) do
                local descriptor = engine(kind)
                local defaults = descriptor.default_config
                local config = {}
                for key, value in pairs(defaults) do config[key] = value end
                config.chunk_size = 200
                config.chunk_overlap = 0
                config.summary_model = MODEL
                config.chunk_enrichment_model = false
                config.analysis_model = MODEL
                config.enable_reranking = kind == "wiki"
                -- Keep exercising the retired setting after a release omits it from its defaults.
                config.digest_max_tokens = 1000
                local id = knowledge("kb_create", { name = "Upgrade " .. kind, kb_type = kind,
                    embedding_model = MODEL, config = config }).component_id
                local stored = assert(store.get_store(id)).config
                test.eq(stored.rerank_candidate_count, defaults.rerank_candidate_count)
                for key, value in pairs(config) do test.eq(stored[key], value, key) end

                for number = 1, 2 do upload(id, descriptor.embed_binding, kind, number) end
                wait_for_digest(id, kind, 2, defaults.digest_max_tokens)
            end

            db = assert(sql.get("app:db"))
            assert(db:execute([[CREATE TABLE kb10_upgrade_fixture AS
                SELECT component_id, CAST(config AS TEXT) AS config, auto_description FROM kb10_stores]]))
            db:release()
        end)
    end)
end)

local function check_query(queryable, kind, rerank)
    local result = assert(queryable:query({ query = "Horizon " .. kind, limit = 8 }))
    test.is_true(result.success)
    test.eq(result.count, 8)
    for _, item in ipairs(result.items) do test.contains(item.content, "Horizon") end
    local diagnostic = result.retrieval and result.retrieval.rerank
    if rerank then
        test.not_nil(diagnostic)
        test.eq(diagnostic.status, "applied", tostring(diagnostic.reason or "rerank status"))
        test.eq(diagnostic.candidate_count, 40)
    else
        test.is_nil(diagnostic)
    end
end

local function finish_maintenance(maintenance, scheduled)
    test.is_true(scheduled.scheduled)
    local run = wait_for(scheduled.run.run_type .. " job", function()
        local latest = assert(maintenance:maintenance_status({}))[scheduled.run.run_type]
        if latest and latest.id == scheduled.run.id and not latest.in_flight then return latest end
    end)
    test.eq(run.status, "succeeded", tostring(run.last_error))
    return run
end

local verify = test.run_cases(function()
    test.describe("Upgraded KB10", function()
        test.it("has applied every KB10 migration after the update", function()
            check_migrations(false)
        end)
        for _, kind in ipairs(KINDS) do
            test.it("queries and maintains the existing " .. kind .. " base", function()
                local descriptor = engine(kind)
                test.eq(descriptor.default_config.rerank_candidate_count, 40)
                test.is_nil(descriptor.default_config.digest_max_tokens)
                local id = knowledge("kb_find", { name = "Upgrade " .. kind }).component_id
                local with_rerank = kind == "wiki"
                local row = assert(store.get_store(id))
                local db = assert(sql.get("app:db"))
                local seeded = assert(db:query("SELECT config, auto_description FROM kb10_upgrade_fixture WHERE component_id = $1",
                    { id }))[1]
                db:release()
                test.eq(row.config_snapshot, seeded.config)
                test.eq(row.auto_description, seeded.auto_description)
                test.eq(assert(store.count_nodes(row.id, { scope = "documents" })), 2)
                local config = row.config
                test.eq(config.enable_reranking, with_rerank)
                local queryable = open("kickside.contract:queryable", descriptor.query_binding, id)
                check_query(queryable, kind, with_rerank)
                config.enable_reranking = not with_rerank
                assert(store.update_config(id, config))
                local updated = assert(store.get_store(id)).config
                test.eq(updated.rerank_candidate_count, config.rerank_candidate_count)
                test.eq(updated.digest_max_tokens, 1000)
                check_query(queryable, kind, not with_rerank)

                local maintenance = open("kickside.knowledge:maintainable", descriptor.maintenance_binding, id)
                local summaries = finish_maintenance(maintenance, assert(maintenance:schedule_resummarize({})))
                test.eq(summaries.resummarized, 2)
                local embeddings = finish_maintenance(maintenance, assert(maintenance:schedule_reembed({})))
                test.is_true(embeddings.embedded >= 40)

                upload(id, descriptor.embed_binding, kind, 3)
                wait_for_digest(id, kind, 3, 624)
            end)
        end
    end)
end)

return { seed = seed, verify = verify }
