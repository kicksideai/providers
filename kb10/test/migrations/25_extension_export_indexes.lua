-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- from: 0.2.88
-- covers: kickside.kb10.migrations:25_extension_export_indexes

local sql = require("sql")
local test = require("test")

local STORE_ID = "01950000-0000-7000-8000-000000000025"
local DOC_A_ID = "01950000-0000-7000-8000-000000000251"
local DOC_B_ID = "01950000-0000-7000-8000-000000000252"
local FOLDER_ID = "01950000-0000-7000-8000-000000000253"
local VERSION_ID = "01950000-0000-7000-8000-000000000254"
local SUGGESTION_ID = "01950000-0000-7000-8000-000000000255"
local COMMENT_ID = "01950000-0000-7000-8000-000000000256"
local WIKI_LINK_ID = "01950000-0000-7000-8000-000000000257"

local EXPECTED_INDEXES = {
    { "idx_kb10_folders_store_id", "kb10_folders" },
    { "idx_kb10_doc_versions_store_id", "kb10_document_versions" },
    { "idx_kb10_doc_suggestions_store_id", "kb10_document_suggestions" },
    { "idx_kb10_doc_comments_store_id", "kb10_document_comments" },
    { "idx_kb10_wiki_links_store_id", "kb10_wiki_links" },
}

local function exec(db: any, stmt: string, params: { any }?)
    local _, err = db:execute(stmt, params or {})
    if err then error(tostring(err)) end
end

local function query(db: any, stmt: string, params: { any }?): { any }
    local rows, err = db:query(stmt, params or {})
    if err then error(tostring(err)) end
    return rows or {}
end

return {
    seed = function(db: any)
        exec(db, [[INSERT INTO kb10_stores (id, component_id, embedding_model)
            VALUES ($1, $1, 'text-embedding-3-small')]], { STORE_ID })

        exec(db, [[INSERT INTO kb10_nodes (id, store_id, node_type, content, content_type)
            VALUES ($1, $2, 'document', '# Doc A', 'text/markdown')]], { DOC_A_ID, STORE_ID })

        exec(db, [[INSERT INTO kb10_nodes (id, store_id, node_type, content, content_type)
            VALUES ($1, $2, 'document', '# Doc B', 'text/markdown')]], { DOC_B_ID, STORE_ID })

        exec(db, [[INSERT INTO kb10_folders (id, store_id, parent_id, name, created_by)
            VALUES ($1, $2, NULL, 'Guides', 'user-1')]], { FOLDER_ID, STORE_ID })

        exec(db, [[INSERT INTO kb10_document_versions
            (id, store_id, node_id, version, title, content, content_type, content_sha256, author_kind)
            VALUES ($1, $2, $3, 1, 'Doc A', '# Doc A', 'text/markdown', 'deadbeef', 'human')]],
            { VERSION_ID, STORE_ID, DOC_A_ID })

        exec(db, [[INSERT INTO kb10_document_suggestions
            (id, store_id, node_id, author_name, author_kind, summary, base_version, proposed_content, status)
            VALUES ($1, $2, $3, 'Reviewer', 'agent', 'Tighten intro', 1, '# Doc A v2', 'pending')]],
            { SUGGESTION_ID, STORE_ID, DOC_A_ID })

        exec(db, [[INSERT INTO kb10_document_comments
            (id, store_id, node_id, author_name, author_kind, body)
            VALUES ($1, $2, $3, 'Member', 'human', 'Looks good')]],
            { COMMENT_ID, STORE_ID, DOC_A_ID })

        exec(db, [[INSERT INTO kb10_wiki_links
            (id, store_id, from_node_id, to_node_id, link_text)
            VALUES ($1, $2, $3, $4, 'Doc B')]],
            { WIKI_LINK_ID, STORE_ID, DOC_A_ID, DOC_B_ID })
    end,

    check = function(db: any)
        local expected = {
            { "kb10_folders", FOLDER_ID },
            { "kb10_document_versions", VERSION_ID },
            { "kb10_document_suggestions", SUGGESTION_ID },
            { "kb10_document_comments", COMMENT_ID },
            { "kb10_wiki_links", WIKI_LINK_ID },
        }
        for _, item in ipairs(expected) do
            local rows = query(db, "SELECT id FROM " .. item[1] .. " WHERE store_id = $1 ORDER BY id", { STORE_ID })
            test.eq(#rows, 1, item[1])
            test.eq(tostring(rows[1].id), item[2], item[1])
        end
    end,

    upgraded = function(db: any)
        local db_type, err = db:type()
        if err then error(tostring(err)) end
        for _, idx in ipairs(EXPECTED_INDEXES) do
            local idx_rows
            if db_type == sql.type.POSTGRES then
                idx_rows = query(db, [[SELECT indexname AS name FROM pg_indexes
                    WHERE schemaname = current_schema()
                      AND tablename = $1
                      AND indexname = $2]], { idx[2], idx[1] })
            else
                idx_rows = query(db, [[SELECT name FROM sqlite_master
                    WHERE type = 'index'
                      AND tbl_name = $1
                      AND name = $2]], { idx[2], idx[1] })
            end
            test.eq(#idx_rows, 1, idx[1])
        end
    end,
}
