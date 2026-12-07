-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local identity = require("execution_identity")
local legacy = require("legacy_workload")
local ops = require("ops")

return require("migration").define(function()
    migration("18 restore execution authority for unfinished KB maintenance", function()
        for _, engine in ipairs({"postgres", "sqlite"}) do
            database(engine, function()
                up(function(tx, checkpoint)
                    local rows = assert(tx:query([[SELECT id, actor_id, actor_context FROM kb10_maintenance_runs
                        WHERE finished_at IS NULL AND actor_context LIKE '%"credential_id"%']]
                        .. (checkpoint and " AND id > $1" or "") .. " ORDER BY id LIMIT 100"
                        .. (engine == "postgres" and " FOR UPDATE" or ""), checkpoint and {checkpoint} or {}))
                    if #rows == 0 then return end
                    local restore = legacy.page(tx, ops.db_id())
                    for _, row in ipairs(rows) do
                        local prior = assert(identity.from_row(row.actor_id, row.actor_context))
                        if prior.credential_id then
                            local restored = restore(prior)
                            local encoded = assert(identity.to_row(restored))
                            local changed = assert(tx:execute("UPDATE kb10_maintenance_runs SET actor_context=$1 WHERE id=$2",
                                {encoded.actor_context, row.id}))
                            assert(tonumber(changed.rows_affected) == 1, "maintenance run disappeared during upgrade")
                        end
                    end
                    if #rows == 100 then return tostring(rows[#rows].id) end
                end, "batch")
                -- A data-only upgrade. Keep identities detached from setup keys on rollback.
                down(function() end)
            end)
        end
    end)
end)
