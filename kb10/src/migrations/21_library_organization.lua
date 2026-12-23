-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Library folder hierarchy, templates, Trash soft-delete metadata, and
-- last-editor attribution. Stored in dedicated extension tables so upgrading
-- existing customer bases with 10,000+ documents runs instantaneously.

return require("migration").define(function()
    migration("21 library organization", function()
        database("postgres", function()
            up(function(db)
                local _, f_err = db:execute([=[
                    CREATE TABLE kb10_folders (
                        id uuid NOT NULL,
                        store_id text NOT NULL REFERENCES kb10_stores(id) ON DELETE CASCADE,
                        parent_id uuid REFERENCES kb10_folders(id) ON DELETE CASCADE,
                        name text NOT NULL,
                        created_by text,
                        created_at timestamp with time zone NOT NULL DEFAULT now(),
                        updated_at timestamp with time zone NOT NULL DEFAULT now(),
                        CONSTRAINT kb10_folders_pkey PRIMARY KEY (id)
                    )
                ]=])
                if f_err then error(tostring(f_err)) end
                local _, fi_err = db:execute([=[
                    CREATE INDEX idx_kb10_folders_store_parent
                        ON kb10_folders (store_id, parent_id, name)
                ]=])
                if fi_err then error(tostring(fi_err)) end

                local _, o_err = db:execute([=[
                    CREATE TABLE kb10_document_org (
                        store_id text NOT NULL REFERENCES kb10_stores(id) ON DELETE CASCADE,
                        node_id uuid NOT NULL REFERENCES kb10_nodes(id) ON DELETE CASCADE,
                        folder_id uuid REFERENCES kb10_folders(id) ON DELETE SET NULL,
                        is_template boolean NOT NULL DEFAULT false,
                        trashed_at timestamp with time zone,
                        trashed_by text,
                        last_editor_id text,
                        last_editor_name text,
                        last_editor_kind text NOT NULL DEFAULT 'human'
                            CHECK (last_editor_kind IN ('human', 'agent', 'import', 'system')),
                        updated_at timestamp with time zone NOT NULL DEFAULT now(),
                        CONSTRAINT kb10_document_org_pkey PRIMARY KEY (store_id, node_id)
                    )
                ]=])
                if o_err then error(tostring(o_err)) end
                local _, oi1 = db:execute([=[
                    CREATE INDEX idx_kb10_doc_org_folder
                        ON kb10_document_org (store_id, folder_id, trashed_at)
                ]=])
                if oi1 then error(tostring(oi1)) end
                local _, oi2 = db:execute([=[
                    CREATE INDEX idx_kb10_doc_org_template
                        ON kb10_document_org (store_id, is_template, trashed_at)
                ]=])
                if oi2 then error(tostring(oi2)) end
            end)
            down(function(db)
                local _, err1 = db:execute("DROP TABLE kb10_document_org")
                if err1 then error(tostring(err1)) end
                local _, err2 = db:execute("DROP TABLE kb10_folders")
                if err2 then error(tostring(err2)) end
            end)
        end)

        database("sqlite", function()
            up(function(db)
                local _, f_err = db:execute([=[
                    CREATE TABLE kb10_folders (
                        id         TEXT PRIMARY KEY,
                        store_id   TEXT NOT NULL REFERENCES kb10_stores(id) ON DELETE CASCADE,
                        parent_id  TEXT REFERENCES kb10_folders(id) ON DELETE CASCADE,
                        name       TEXT NOT NULL,
                        created_by TEXT,
                        created_at TEXT NOT NULL DEFAULT (datetime('now')),
                        updated_at TEXT NOT NULL DEFAULT (datetime('now'))
                    )
                ]=])
                if f_err then error(tostring(f_err)) end
                local _, fi_err = db:execute([=[
                    CREATE INDEX idx_kb10_folders_store_parent
                        ON kb10_folders (store_id, parent_id, name)
                ]=])
                if fi_err then error(tostring(fi_err)) end

                local _, o_err = db:execute([=[
                    CREATE TABLE kb10_document_org (
                        store_id         TEXT NOT NULL REFERENCES kb10_stores(id) ON DELETE CASCADE,
                        node_id          TEXT NOT NULL REFERENCES kb10_nodes(id) ON DELETE CASCADE,
                        folder_id        TEXT REFERENCES kb10_folders(id) ON DELETE SET NULL,
                        is_template      INTEGER NOT NULL DEFAULT 0 CHECK (is_template IN (0, 1)),
                        trashed_at       TEXT,
                        trashed_by       TEXT,
                        last_editor_id   TEXT,
                        last_editor_name TEXT,
                        last_editor_kind TEXT NOT NULL DEFAULT 'human'
                            CHECK (last_editor_kind IN ('human', 'agent', 'import', 'system')),
                        updated_at       TEXT NOT NULL DEFAULT (datetime('now')),
                        PRIMARY KEY (store_id, node_id)
                    )
                ]=])
                if o_err then error(tostring(o_err)) end
                local _, oi1 = db:execute([=[
                    CREATE INDEX idx_kb10_doc_org_folder
                        ON kb10_document_org (store_id, folder_id, trashed_at)
                ]=])
                if oi1 then error(tostring(oi1)) end
                local _, oi2 = db:execute([=[
                    CREATE INDEX idx_kb10_doc_org_template
                        ON kb10_document_org (store_id, is_template, trashed_at)
                ]=])
                if oi2 then error(tostring(oi2)) end
            end)
            down(function(db)
                local _, err1 = db:execute("DROP TABLE kb10_document_org")
                if err1 then error(tostring(err1)) end
                local _, err2 = db:execute("DROP TABLE kb10_folders")
                if err2 then error(tostring(err2)) end
            end)
        end)
    end)
end)
