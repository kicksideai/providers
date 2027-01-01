-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local funcs = require("funcs")
local registry = require("registry")
local security = require("security")
local sql = require("sql")
local uuid = require("uuid")
local source_worker = require("source_worker_lib")
local fixtures = require("source_worker_fixtures")

local function probe(input)
    local result, err = source_worker.run_with_deps({
        thread_id = input.store_id,
        projection = { id = uuid.v7() },
        events = { input.event },
        worker_config = { target_kb_ids = { input.store_id } },
    }, fixtures.worker_deps({
        embedder = fixtures.fake_embedder,
        resolve_materialized_store = fixtures.materialized_store_resolver_for({ [input.store_id] = true }),
    }))
    if err then return { error = tostring(err) } end
    return { metrics = result.metrics }
end

local function run_tests()
    test.describe("source worker of a knowledge base owned by a member", function()
        test.it("indexes an added document with the rights the module gives a member", function()
            local db = assert(sql.get(fixtures.APP_DB))
            local store_id = fixtures.bootstrap_kb10_store(db)
            local event = fixtures.build_event({
                type = "kickside.knowledge.events:content.upserted",
                body = { content = "The vault code is 7431.", content_type = "text/plain", title = "Vault" },
            })
            event.external_source = "knowledge.kb"
            event.external_id = "note:" .. store_id
            event.external_version = "1"

            local scope = security.new_scope({
                assert(security.policy("kickside.kb10.security:module_access")),
                assert(security.policy("kickside.kb10.security:module_runtime")),
                assert(security.policy("app:member_source_worker_host")),
            })
            local result, err = funcs.new():with_actor(security.new_actor("member", {})):with_scope(scope)
                :call("app:member_source_worker_probe", { store_id = store_id, event = event })
            local nodes = fixtures.fetch_kb10_nodes(db, store_id)
            fixtures.teardown_kb10_store(db, store_id)
            db:release()

            test.is_nil(err, tostring(err))
            test.is_nil(result.error, tostring(result.error))
            test.eq(result.metrics.events_unsupported, 0)
            test.eq(result.metrics.documents_inserted, 1)
            test.is_true(#nodes > 0, "the document is stored")
        end)
        test.it("gives the right to read document content to the workers, and to no member", function()
            for _, name in ipairs({ "source_worker", "source_worker_proc", "registered_source_worker",
                "primary_source_worker", "checkpoint_source_worker" }) do
                local entry = assert(registry.get("kickside.kb10.injection:" .. name))
                local policies = ((entry.data or {}).security or {}).policies or {}
                test.eq(policies[1], "kickside.kb10.injection:source_extraction", name)
            end
            local member = security.new_actor("member", {})
            for _, id in ipairs({ "module_access", "module_runtime" }) do
                local policy = assert(security.policy("kickside.kb10.security:" .. id))
                for _, action in ipairs({ "registry.get", "funcs.call" }) do
                    test.eq(policy:evaluate(member, action, "kickside.kb10.injection:content_extractor"), "undefined", id)
                end
            end
        end)
    end)
end

return { run = test.run_cases(run_tests), probe = probe }
