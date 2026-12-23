-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Partial index over dirty live CRDT documents (head_seq > settled_seq) so the
-- low-pressure startup + daily reconciliation sweeper answers in <1ms with zero
-- table scans when documents are clean (0 index entries at rest).

return require("migration").define(function()
    migration("24 document live dirty index", function()
        database("postgres", function()
            up(function(db)
                local _, err = db:execute([=[
                    CREATE INDEX IF NOT EXISTS idx_kb10_doc_live_dirty
                        ON kb10_document_live (updated_at ASC)
                        WHERE head_seq > settled_seq
                ]=])
                if err then error(tostring(err)) end
            end)
            down(function(db)
                local _, err = db:execute("DROP INDEX IF EXISTS idx_kb10_doc_live_dirty")
                if err then error(tostring(err)) end
            end)
        end)

        database("sqlite", function()
            up(function(db)
                local _, err = db:execute([=[
                    CREATE INDEX IF NOT EXISTS idx_kb10_doc_live_dirty
                        ON kb10_document_live (updated_at ASC)
                        WHERE head_seq > settled_seq
                ]=])
                if err then error(tostring(err)) end
            end)
            down(function(db)
                local _, err = db:execute("DROP INDEX IF EXISTS idx_kb10_doc_live_dirty")
                if err then error(tostring(err)) end
            end)
        end)
    end)
end)
