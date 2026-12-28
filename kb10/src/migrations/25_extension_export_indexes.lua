-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Composite (store_id, id) indexes on KB10 extension tables so keyset export
-- pagination ((store_id, id) > ($1, $2) ORDER BY store_id, id LIMIT $3) uses
-- an index range scan instead of full table or global primary-key scans.

local INDEXES = {
    { "idx_kb10_folders_store_id", "kb10_folders" },
    { "idx_kb10_doc_versions_store_id", "kb10_document_versions" },
    { "idx_kb10_doc_suggestions_store_id", "kb10_document_suggestions" },
    { "idx_kb10_doc_comments_store_id", "kb10_document_comments" },
    { "idx_kb10_wiki_links_store_id", "kb10_wiki_links" },
}

local function exec(db: any, stmt: string)
    local _, err = db:execute(stmt)
    if err then error(tostring(err)) end
end

return require("migration").define(function()
    migration("25 extension export indexes", function()
        for _, dialect in ipairs({ "postgres", "sqlite" }) do
            database(dialect, function()
                up(function(db)
                    for _, idx in ipairs(INDEXES) do
                        exec(db, "CREATE INDEX IF NOT EXISTS " .. idx[1] .. " ON " .. idx[2] .. " (store_id, id)")
                    end
                end)
                down(function(db)
                    for _, idx in ipairs(INDEXES) do
                        exec(db, "DROP INDEX IF EXISTS " .. idx[1])
                    end
                end)
            end)
        end
    end)
end)
