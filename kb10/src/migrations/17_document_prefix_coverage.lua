-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local sql = require("sql")

local function execute(db: sql.Transaction, stmt: string)
    local _, err = db:execute(stmt)
    if err then error(err) end
end

return require("migration").define(function()
    migration("17 document prefix coverage", function()
        for _, dialect in ipairs({"sqlite", "postgres"}) do
            database(dialect, function()
                up(function(db: sql.Transaction)
                    -- Existing documents have no authoritative baseline. A complete
                    -- replacement initializes both counters in the generation's transaction.
                    execute(db, "ALTER TABLE kb10_nodes ADD COLUMN contextual_prefix_chunks INTEGER CHECK (contextual_prefix_chunks >= 0)")
                    execute(db, [[ALTER TABLE kb10_nodes ADD COLUMN contextual_prefix_total_chunks INTEGER
                        CHECK ((contextual_prefix_chunks IS NULL) = (contextual_prefix_total_chunks IS NULL)
                            AND (contextual_prefix_total_chunks IS NULL OR
                                (node_type = 'document' AND contextual_prefix_total_chunks >= contextual_prefix_chunks)))]])
                end)
                down(function(db: sql.Transaction)
                    execute(db, "ALTER TABLE kb10_nodes DROP COLUMN contextual_prefix_total_chunks")
                    execute(db, "ALTER TABLE kb10_nodes DROP COLUMN contextual_prefix_chunks")
                end)
            end)
        end
    end)
end)
