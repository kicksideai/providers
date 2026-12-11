-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local sql = require("sql")

return require("migration").define(function()
    migration("Index WordPress destinations and record mutations", function()
        local function up_destination(db: sql.DB)
            for _, statement in ipairs({
                "ALTER TABLE kickside_wordpress_receipt ADD COLUMN destination_key TEXT",
                "ALTER TABLE kickside_wordpress_receipt ADD COLUMN audit_json TEXT",
                "CREATE UNIQUE INDEX kickside_wordpress_destination ON kickside_wordpress_receipt (destination_key)",
                "CREATE INDEX kickside_wordpress_identity ON kickside_wordpress_receipt (component_id,origin,operation,identity_hash)",
            }) do
                local _, err = db:execute(statement)
                if err then error(err) end
            end
        end
        local function down_destination(db: sql.DB)
            for _, statement in ipairs({
                "DROP INDEX kickside_wordpress_identity", "DROP INDEX kickside_wordpress_destination",
                "ALTER TABLE kickside_wordpress_receipt DROP COLUMN audit_json",
                "ALTER TABLE kickside_wordpress_receipt DROP COLUMN destination_key",
            }) do
                local _, err = db:execute(statement)
                if err then error(err) end
            end
        end
        database("postgres", function() up(up_destination) down(down_destination) end)
        database("sqlite", function() up(up_destination) down(down_destination) end)
    end)
end)
