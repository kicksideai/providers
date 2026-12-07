-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local funcs = require("funcs")
local identity = require("identity")
local sql = require("sql")
local uuid = require("uuid")

return test.run_cases(function()
    test.describe("maintenance identity upgrade", function()
        test.it("restores unfinished work under its recorded owner and leaves the completed record intact", function()
            local run, kb, ledger = uuid.v7(), uuid.v7(), uuid.v7()
            local principal = {kind = "user", id = uuid.v7()}
            local prior = {version = 2, principal = principal, authorized_by = principal, component_id = kb,
                credential_id = uuid.v7(), link_id = uuid.v7(), captured_at = "2026-11-23T11:15:45Z"}
            local encoded = assert(identity.to_row(prior))
            local db = assert(sql.get("app:db"))
            assert(db:execute([[CREATE TABLE IF NOT EXISTS kickside_mcp_credentials
                (credential_id TEXT PRIMARY KEY, actor_id TEXT NOT NULL, whitelist_json TEXT NOT NULL)]]))
            assert(db:execute([[INSERT INTO kb10_maintenance_runs
                (id,component_id,run_type,created_at,heartbeat_at,job_id,status,finished_at,actor_id,actor_context)
                VALUES ($1,$2,'reembed',$3,$3,'job-1','running',NULL,$4,$5),
                       ($6,$2,'reembed',$3,$3,'job-0','succeeded',$3,$4,$5)]],
                {run,kb,prior.captured_at,encoded.actor_id,encoded.actor_context,run .. "-old"}))
            assert(db:release())
            local result = assert(funcs.call("kickside.kb10.migrations:18_maintenance_workload_identity",
                {database_id = "app:db", id = ledger}))
            test.eq(result.status, "complete", tostring(result.error))
            db = assert(sql.get("app:db"))
            local rows = assert(db:query("SELECT * FROM kb10_maintenance_runs WHERE component_id=$1 ORDER BY id", {kb}))
            assert(db:execute("DELETE FROM kb10_maintenance_runs WHERE component_id=$1", {kb}))
            assert(db:execute("DELETE FROM _migrations WHERE id=$1", {ledger}))
            assert(db:release())
            local restored = assert(identity.from_row(rows[1].actor_id, rows[1].actor_context))
            test.is_nil(restored.credential_id)
            test.eq(restored.principal.id, principal.id)
            test.eq(restored.component_id, kb)
            test.eq(restored.link_id, prior.link_id)
            test.eq(rows[1].job_id, "job-1")
            test.eq(rows[1].status, "running")
            test.eq(rows[2].actor_context, encoded.actor_context)
        end)
    end)
end)
