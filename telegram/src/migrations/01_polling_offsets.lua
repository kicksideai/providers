-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Durable per-connection Telegram polling offset table.
-- Kept separate from component public metadata so background workers require no
-- authenticated actor and offset advances never emit component lifecycle events.

return require("migration").define(function()
    migration("01 telegram polling offsets", function()
        database("postgres", function()
            up(function(db)
                local _, err = db:execute([[
                    CREATE TABLE IF NOT EXISTS kickside_telegram_polling_offsets (
                        component_id    TEXT PRIMARY KEY,
                        polling_offset  BIGINT NOT NULL,
                        updated_at      TEXT NOT NULL
                    )
                ]])
                if err then error(tostring(err)) end
            end)
            down(function(db)
                local _, err = db:execute([[DROP TABLE IF EXISTS kickside_telegram_polling_offsets]])
                if err then error(tostring(err)) end
            end)
        end)

        database("sqlite", function()
            up(function(db)
                local _, err = db:execute([[
                    CREATE TABLE IF NOT EXISTS kickside_telegram_polling_offsets (
                        component_id    TEXT PRIMARY KEY,
                        polling_offset  INTEGER NOT NULL,
                        updated_at      TEXT NOT NULL
                    )
                ]])
                if err then error(tostring(err)) end
            end)
            down(function(db)
                local _, err = db:execute([[DROP TABLE IF EXISTS kickside_telegram_polling_offsets]])
                if err then error(tostring(err)) end
            end)
        end)
    end)
end)
