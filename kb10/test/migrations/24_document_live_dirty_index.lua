-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- from: 0.2.78
-- covers: kickside.kb10.migrations:24_document_live_dirty_index

local sql = require("sql")
local test = require("test")

local STORE_ID = "01950000-0000-7000-8000-000000000001"
local DIRTY_NODE_ID = "01950000-0000-7000-8000-000000000011"
local CLEAN_NODE_ID = "01950000-0000-7000-8000-000000000012"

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
            VALUES ($1, $2, 'document', '# Dirty Spec', 'text/markdown')]], { DIRTY_NODE_ID, STORE_ID })

        exec(db, [[INSERT INTO kb10_nodes (id, store_id, node_type, content, content_type)
            VALUES ($1, $2, 'document', '# Clean Spec', 'text/markdown')]], { CLEAN_NODE_ID, STORE_ID })

        exec(db, [[INSERT INTO kb10_document_live
            (store_id, node_id, compacted_seq, head_seq, settled_version, settled_seq)
            VALUES ($1, $2, 1, 3, 1, 1)]], { STORE_ID, DIRTY_NODE_ID })

        exec(db, [[INSERT INTO kb10_document_live
            (store_id, node_id, compacted_seq, head_seq, settled_version, settled_seq)
            VALUES ($1, $2, 2, 2, 2, 2)]], { STORE_ID, CLEAN_NODE_ID })
    end,

    check = function(db: any)
        local all_rows = query(db, [[SELECT node_id, head_seq, settled_seq
            FROM kb10_document_live WHERE store_id = $1 ORDER BY node_id ASC]], { STORE_ID })
        test.eq(#all_rows, 2)

        local dirty_rows = query(db, [[SELECT node_id, head_seq, settled_seq
            FROM kb10_document_live
            WHERE store_id = $1 AND head_seq > settled_seq
            ORDER BY updated_at ASC]], { STORE_ID })
        test.eq(#dirty_rows, 1)
        test.eq(tostring(dirty_rows[1].node_id), DIRTY_NODE_ID)
        test.eq(tonumber(dirty_rows[1].head_seq), 3)
        test.eq(tonumber(dirty_rows[1].settled_seq), 1)
    end,

    upgraded = function(db: any)
        local db_type, err = db:type()
        if err then error(tostring(err)) end
        local idx_rows
        if db_type == sql.type.POSTGRES then
            idx_rows = query(db, [[SELECT indexname AS name FROM pg_indexes
                WHERE schemaname = current_schema()
                  AND tablename = 'kb10_document_live'
                  AND indexname = 'idx_kb10_doc_live_dirty']])
        else
            idx_rows = query(db, [[SELECT name FROM sqlite_master
                WHERE type = 'index'
                  AND tbl_name = 'kb10_document_live'
                  AND name = 'idx_kb10_doc_live_dirty']])
        end
        test.eq(#idx_rows, 1)
    end,
}
