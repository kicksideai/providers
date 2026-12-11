-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local sql = require("sql")
return require("migration").define(function()
    migration("Create WordPress delivery receipts", function()
        local function create(db: sql.DB)
            local _, err = db:execute([[
                CREATE TABLE IF NOT EXISTS kickside_wordpress_receipt (
                    delivery_key TEXT PRIMARY KEY,
                    payload_hash TEXT NOT NULL,
                    component_id TEXT NOT NULL,
                    actor_id TEXT NOT NULL,
                    origin TEXT NOT NULL,
                    operation TEXT NOT NULL,
                    identity_hash TEXT NOT NULL,
                    created_at TEXT NOT NULL,
                    result_json TEXT
                )
            ]])
            if err then error(err) end
        end
        local function drop(db: sql.DB)
            local _, err = db:execute("DROP TABLE kickside_wordpress_receipt")
            if err then error(err) end
        end
        database("postgres", function() up(create) down(drop) end)
        database("sqlite", function() up(create) down(drop) end)
    end)
end)
