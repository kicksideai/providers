-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local fixture = require("fixture")
local json = require("json")

local function define_tests()
    test.describe("memory schema", function()
        test.it("stores typed memories in the current schema", function()
            local user = fixture.user()
            local id = fixture.memory(user)
            local added = fixture.create_claim(user, id, "Oslo")
            test.eq(fixture.items(user, id)[1].id, added.item_id)
            test.eq(fixture.count_rows("kickside_memory_run_sources", id), 0)
            local _, err = fixture.op(user, "migration_query", { database_id = "app:db",
                statement = "SELECT owner_scope_key FROM kickside_memory_cursors UNION ALL SELECT cycle FROM kickside_memory_runs" })
            test.is_nil(err, tostring(err))
        end)

        test.it("creates storage without access to other modules' databases", function()
            local user = fixture.user()
            for _, name in ipairs({"01_memory_schema", "05_memory_upgrade"}) do
                local result, err = fixture.op(user, "migrate", { name = name, id = name })
                test.is_nil(err, tostring(err))
                test.eq(result.failed, 0, result.error)
            end
            local rows, err = fixture.op(user, "migration_query", {
                statement = "SELECT id FROM kickside_memory_keys UNION ALL SELECT cycle FROM kickside_memory_runs UNION ALL SELECT embedding FROM kickside_memory_payloads",
            })
            test.is_nil(err, tostring(err))
            test.eq(#rows, 0)
            local applied, apply_err = fixture.op(user, "migrate", { name = "05_memory_upgrade", id = "05_memory_upgrade" })
            test.is_nil(apply_err, tostring(apply_err))
            test.eq(applied.failed, 0, applied.error)
            for _, name in ipairs({"05_memory_upgrade", "01_memory_schema"}) do
                local removed, remove_err = fixture.op(user, "migrate", { name = name, id = name, direction = "down" })
                test.is_nil(remove_err, tostring(remove_err))
                test.eq(removed.failed, 0, removed.error)
            end
            local remaining, remaining_err = fixture.op(user, "migration_tables", {})
            test.is_nil(remaining_err, tostring(remaining_err))
            test.eq(#remaining, 0)
            for _, name in ipairs({"01_memory_schema", "05_memory_upgrade"}) do
                local reinstalled, reinstall_err = fixture.op(user, "migrate", { name = name, id = name })
                test.is_nil(reinstall_err, tostring(reinstall_err))
                test.eq(reinstalled.failed, 0, reinstalled.error)
            end
        end)

        test.it("resumes the original consolidation job after its setup key has been deleted", function()
            local user = fixture.user()
            local component_id = fixture.memory(user)
            local db = fixture.db()
            assert(db:execute([[CREATE TABLE IF NOT EXISTS kickside_mcp_credentials
                (credential_id TEXT PRIMARY KEY, actor_id TEXT NOT NULL, whitelist_json TEXT NOT NULL)]]))
            local run = assert(db:query([[SELECT id, job_id, actor_context FROM kickside_memory_runs
                WHERE component_id=$1 AND run_type='consolidate']], {component_id}))[1]
            local previous = assert(json.decode(run.actor_context))
            previous.version = 2
            previous.credential_id = "deleted-key-for-" .. component_id
            local refusal = assert(json.encode({kind = errors.PERMISSION_DENIED, code = "subject",
                explanation = "credential not found", retryable = false}))
            assert(db:execute([[UPDATE kickside_memory_runs SET actor_context=$1, status='failed', last_error=$2
                WHERE id=$3]], {assert(json.encode(previous)), refusal, run.id}))
            assert(db:execute([[UPDATE kickside_job SET scheduled_at=NULL, wake_enabled=FALSE
                WHERE id=$1 AND status='pending']], {run.job_id}))
            db:release()

            local result, err = fixture.op(user, "migrate", {
                name = "06_workload_identity", database_id = "app:db", id = "workload-" .. component_id,
            })
            test.is_nil(err, tostring(err))
            test.eq(result.status, "complete", tostring(result.error))
            local check = fixture.db()
            local restored = assert(check:query([[SELECT r.actor_context, r.status, r.last_error, j.scheduled_at
                FROM kickside_memory_runs r JOIN kickside_job j ON j.id=r.job_id WHERE r.id=$1]], {run.id}))[1]
            check:release()
            local identity = assert(json.decode(restored.actor_context))
            test.is_nil(identity.credential_id)
            test.eq(identity.principal.id, user)
            test.not_nil(restored.scheduled_at, tostring(restored.last_error))
            local resumed = fixture.wait_runs(user, component_id, "consolidate", 1, "succeeded")[1]
            test.eq(resumed.id, run.id)
            test.eq(resumed.job_id, run.job_id)
            test.is_nil(resumed.last_error)
        end)
    end)
end
local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
