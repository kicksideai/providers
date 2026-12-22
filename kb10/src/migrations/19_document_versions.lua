-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Immutable per-document version snapshots for visual/agent editing and history.
-- Both SQLite and PostgreSQL dialects mirror kb10_nodes.id typing (TEXT vs uuid).

return require("migration").define(function()
    migration("19 document versions", function()
        database("postgres", function()
            up(function(db)
                local _, err = db:execute([=[
                    CREATE TABLE kb10_document_versions (
                        id uuid NOT NULL PRIMARY KEY,
                        store_id text NOT NULL REFERENCES kb10_stores(id) ON DELETE CASCADE,
                        node_id uuid NOT NULL REFERENCES kb10_nodes(id) ON DELETE CASCADE,
                        version integer NOT NULL CHECK (version >= 1),
                        title text NOT NULL DEFAULT '',
                        content text NOT NULL DEFAULT '',
                        content_type text NOT NULL DEFAULT 'text/markdown',
                        content_sha256 text NOT NULL,
                        author_kind text NOT NULL DEFAULT 'human'
                            CHECK (author_kind IN ('human', 'agent', 'import', 'restore', 'seed')),
                        actor_id text,
                        external_version text,
                        base_version integer,
                        metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
                        created_at timestamp with time zone NOT NULL DEFAULT now(),
                        CONSTRAINT kb10_document_versions_store_node_version_key
                            UNIQUE (store_id, node_id, version)
                    )
                ]=])
                if err then error(tostring(err)) end
                local _, idx_err = db:execute([=[
                    CREATE INDEX idx_kb10_doc_versions_lookup
                        ON kb10_document_versions (store_id, node_id, version DESC)
                ]=])
                if idx_err then error(tostring(idx_err)) end
            end)
            down(function(db)
                local _, err = db:execute("DROP TABLE kb10_document_versions")
                if err then error(tostring(err)) end
            end)
        end)

        database("sqlite", function()
            up(function(db)
                local _, err = db:execute([=[
                    CREATE TABLE kb10_document_versions (
                        id               TEXT PRIMARY KEY,
                        store_id         TEXT NOT NULL REFERENCES kb10_stores(id) ON DELETE CASCADE,
                        node_id          TEXT NOT NULL REFERENCES kb10_nodes(id) ON DELETE CASCADE,
                        version          INTEGER NOT NULL CHECK (version >= 1),
                        title            TEXT NOT NULL DEFAULT '',
                        content          TEXT NOT NULL DEFAULT '',
                        content_type     TEXT NOT NULL DEFAULT 'text/markdown',
                        content_sha256   TEXT NOT NULL,
                        author_kind      TEXT NOT NULL DEFAULT 'human'
                            CHECK (author_kind IN ('human', 'agent', 'import', 'restore', 'seed')),
                        actor_id         TEXT,
                        external_version TEXT,
                        base_version     INTEGER,
                        metadata         TEXT NOT NULL DEFAULT '{}',
                        created_at       TEXT NOT NULL DEFAULT (datetime('now')),
                        UNIQUE (store_id, node_id, version)
                    )
                ]=])
                if err then error(tostring(err)) end
                local _, idx_err = db:execute([=[
                    CREATE INDEX idx_kb10_doc_versions_lookup
                        ON kb10_document_versions (store_id, node_id, version DESC)
                ]=])
                if idx_err then error(tostring(idx_err)) end
            end)
            down(function(db)
                local _, err = db:execute("DROP TABLE kb10_document_versions")
                if err then error(tostring(err)) end
            end)
        end)
    end)
end)
