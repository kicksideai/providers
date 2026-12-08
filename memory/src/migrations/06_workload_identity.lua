-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local json = require("json")
local sql = require("sql")
local identity = require("execution_identity")
local legacy = require("legacy_workload")
local memory_db = require("memory_db")
local jobs = require("jobs_wake")
local migrator = require("migration")

local function stopped_by_setup_key(row)
    if row.run_type ~= "consolidate" or row.status ~= "failed" or not row.job_id or not row.last_error then
        return false
    end
    local failure = json.decode(row.last_error)
    if type(failure) ~= "table" or failure.kind ~= errors.PERMISSION_DENIED or failure.code ~= "subject" then
        return false
    end
    local message = failure.explanation
    return message == "credential not found" or message == "credential expired" or message == "credential revoked"
end

local upgrade = migrator.define(function()
    migration("06 restore Memory run workload identities", function()
        for _, engine in ipairs({"postgres", "sqlite"}) do
            database(engine, function()
                up(function(tx, after)
                    local pg = engine == "postgres"
                    local rows = assert(tx:query([[SELECT id, actor_id, actor_context, run_type, status, job_id, last_error
                        FROM kickside_memory_runs WHERE actor_context LIKE '%"credential_id"%'
                        AND (status IN ('scheduled','running','failed') OR (run_type='consolidate' AND status='succeeded'))]]
                        .. (after and " AND id>$1" or "") .. " ORDER BY id LIMIT 100"
                        .. (pg and " FOR UPDATE" or ""), after and {after} or {}))
                    if #rows == 0 then return end
                    local restore = legacy.page(tx, assert(memory_db.db_id()))
                    for _, row in ipairs(rows) do
                        local prior = assert(identity.from_row(row.actor_id, row.actor_context))
                        if prior.credential_id then
                            local restored = assert(identity.to_row(restore(prior)))
                            local updated = assert(tx:execute("UPDATE kickside_memory_runs SET actor_context=$1 WHERE id=$2",
                                {restored.actor_context, row.id}))
                            assert(tonumber(updated.rows_affected) == 1, "Memory run disappeared during migration")
                            if stopped_by_setup_key(row) then
                                assert(jobs.wake_job(tx, row.job_id, {control = true}, pg and sql.type.POSTGRES or sql.type.SQLITE))
                            end
                        end
                    end
                    if #rows == 100 then return rows[#rows].id end
                end, "batch")
                -- Keep admitted authority independent of setup credentials on rollback.
                down(function() end)
            end)
        end
    end)
end)

local function migrate(options: any): (any?, error?)
    local result, err = upgrade(options)
    if result and result.status == "complete" and (not options or options.direction ~= "down") then
        -- A running pool needs the same post-commit notification as normal enrollment.
        local _, notify_err = jobs.nudge_workers(nil, nil)
        if notify_err then error(notify_err) end
    end
    return result, err
end

return { migrate = migrate }
