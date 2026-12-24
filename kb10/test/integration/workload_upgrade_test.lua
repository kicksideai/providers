-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local uuid = require("uuid")
local funcs = require("funcs")
local sql = require("sql")
local security = require("security")
local json = require("json")
local owner = require("projection_owner")
local store = require("store")

local function upgrade_cases()
    test.describe("KB10 projection workload upgrade", function()
        test.it("indexes 8 waiting documents through the original source, digest and graph jobs", function()
            local process, time = require("process"), require("time")
            local models = require("models")
            local kb, user, missing = uuid.v7(), uuid.v7(), uuid.v7()
            local threads = owner.create(user,kb,"kickside.kb10:embeddable","kickside.kb10:embeddable",{class="knowledge_base"})
            assert(store.create_store(kb,kb,{summary_model=false,chunk_enrichment_model=false}))
            local db = assert(sql.get("app:db"))
            local scheduler
            local ok, failure = pcall(function()
                assert(db:execute([[CREATE TABLE IF NOT EXISTS kb10_checkpoint_model
                    (model TEXT PRIMARY KEY,online INTEGER NOT NULL,calls INTEGER NOT NULL,failures INTEGER NOT NULL)]]))
                assert(db:execute("INSERT INTO kb10_checkpoint_model VALUES ($1,1,0,0)",{kb}))
                assert(models.upsert_card({name=kb,provider_id="app:checkpoint_model_provider",provider_model=kb,
                    capabilities={"embed"},dimensions=512,max_tokens=4096}))
                local rows = assert(db:query([[SELECT c.id,c.cursor_key,c.job_id,c.execution_identity_json,p.id AS projection_id,
                    p.actor_context FROM kickside_projection_cursor c JOIN kickside_projection p ON p.id=c.projection_id
                    WHERE c.thread_id=$1]],{kb}))
                test.eq(#rows,3)
                local originals = {}
                local function legacy(raw)
                    local value = assert(json.decode(raw))
                    value.credential_id = missing
                    return assert(json.encode(value))
                end
                assert(db:execute([[CREATE TABLE IF NOT EXISTS kickside_mcp_credentials
                    (credential_id TEXT PRIMARY KEY,actor_id TEXT NOT NULL,whitelist_json TEXT NOT NULL)]]))
                local actor = assert(security.new_actor(user,{security_groups={"app:user"}}))
                local scope = assert(security.named_scope("wippy.security:process"))
                local exec = funcs.new():with_actor(actor):with_scope(scope):with_context({kb_id=kb})
                for i=1,8 do
                    local result = assert(exec:call("app:agent_embed_content",{external_id="upgrade-" .. i,
                        external_version="1",title="Pending document " .. i, content="Upgrade document number " .. i}))
                    assert(result.success,tostring(result.error))
                end
                local refusals = {"credential not found","credential expired","credential revoked"}
                for index, row in ipairs(rows) do
                    originals[row.cursor_key] = row.job_id
                    local stopped = assert(db:execute([[UPDATE kickside_projection_cursor SET status='invalid',
                        execution_identity_json=$1,last_error=$2 WHERE id=$3]],
                        {legacy(row.execution_identity_json),refusals[index],row.id}))
                    test.eq(tonumber(stopped.rows_affected),1)
                    assert(db:execute("UPDATE kickside_projection SET state='invalid',actor_context=$1 WHERE id=$2",
                        {legacy(row.actor_context),row.projection_id}))
                    local parked = assert(db:execute([[UPDATE kickside_job SET scheduled_at=NULL,wake_enabled=FALSE
                        WHERE id=$1 AND status='pending']], {row.job_id}))
                    test.eq(tonumber(parked.rows_affected),1)
                end
                scheduler = assert(process.spawn_monitored("kickside.core.jobs.service:worker","app:processes"))
                local start_deadline = time.now():add("8s")
                while not (process.registry.lookup("kickside.core.jobs.worker_pool", process.registry.LOCAL)
                    or process.registry.lookup("kickside.core.jobs.worker_pool", process.registry.CONSISTENT)) do
                    if time.now():after(start_deadline) then error("test Jobs pool did not register") end
                    time.sleep("10ms")
                end
                -- Allow the pool's initial dispatch to finish with the jobs parked.
                time.sleep("400ms")
                for pass=1,2 do
                    local applied = assert(funcs.call("kickside.core.migrations:24_workload_identity",
                        {database_id="app:db",id=uuid.v7()}))
                    test.eq(applied.status,"complete",tostring(applied.error))
                end
                local deadline = time.now():add("75s")
                repeat
                    rows = assert(db:query([[SELECT c.cursor_key,c.last_seq,c.last_error,c.job_id,c.status,
                        t.event_count FROM kickside_projection_cursor c JOIN kickside_thread t ON t.id=c.thread_id
                        WHERE c.thread_id=$1]],{kb}))
                    local ready = #rows == 3
                    for _, row in ipairs(rows) do
                        test.eq(row.job_id,originals[row.cursor_key])
                        ready = ready and row.status == "active" and tonumber(row.last_seq) == tonumber(row.event_count)
                    end
                    if ready then break end
                    if time.now():after(deadline) then error("KB upgrade cursors: " .. assert(json.encode(rows))) end
                    time.sleep("100ms")
                until false
                local counts = assert(db:query([[SELECT COUNT(*) AS n,COUNT(DISTINCT external_id) AS distinct_documents FROM kb10_nodes WHERE node_type='document'
                    AND store_id IN (SELECT id FROM kb10_stores WHERE component_id=$1)]],{kb}))
                test.eq(tonumber(counts[1].n),8)
                test.eq(tonumber(counts[1].distinct_documents),8)
            end)
            if scheduler then process.terminate(scheduler) end
            assert(store.delete_store(kb))
            assert(models.delete_card(kb))
            assert(db:execute("DELETE FROM kb10_checkpoint_model WHERE model=$1",{kb}))
            assert(threads:purge({component_id=kb}))
            owner.cleanup(db,user,kb)
            db:release()
            if not ok then error(failure) end
        end)
    end)
end

return {run = test.run_cases(upgrade_cases)}
