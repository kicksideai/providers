-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Live CRDT document collaboration state and append-only binary delta log.
-- Designed for O(|delta|) hot-path appends with a DB-enforced monotonic sequence
-- PRIMARY KEY (store_id, node_id, seq) fence against multi-node split-brain.

return require("migration").define(function()
    migration("20 document live crdt", function()
        database("postgres", function()
            up(function(db)
                local _, err = db:execute([=[
                    CREATE TABLE kb10_document_live (
                        store_id text NOT NULL REFERENCES kb10_stores(id) ON DELETE CASCADE,
                        node_id uuid NOT NULL REFERENCES kb10_nodes(id) ON DELETE CASCADE,
                        snapshot bytea NOT NULL DEFAULT ''::bytea,
                        compacted_seq bigint NOT NULL DEFAULT 0 CHECK (compacted_seq >= 0),
                        head_seq bigint NOT NULL DEFAULT 0 CHECK (head_seq >= compacted_seq),
                        settled_version integer NOT NULL DEFAULT 0 CHECK (settled_version >= 0),
                        settled_seq bigint NOT NULL DEFAULT 0 CHECK (settled_seq >= 0),
                        updated_at timestamp with time zone NOT NULL DEFAULT now(),
                        CONSTRAINT kb10_document_live_pkey PRIMARY KEY (store_id, node_id)
                    )
                ]=])
                if err then error(tostring(err)) end
                local _, u_err = db:execute([=[
                    CREATE TABLE kb10_document_updates (
                        store_id text NOT NULL REFERENCES kb10_stores(id) ON DELETE CASCADE,
                        node_id uuid NOT NULL REFERENCES kb10_nodes(id) ON DELETE CASCADE,
                        seq bigint NOT NULL CHECK (seq >= 1),
                        actor_id text,
                        author_kind text NOT NULL DEFAULT 'human'
                            CHECK (author_kind IN ('human', 'agent', 'system')),
                        update_bytes bytea NOT NULL,
                        byte_size integer NOT NULL CHECK (byte_size >= 0),
                        created_at timestamp with time zone NOT NULL DEFAULT now(),
                        CONSTRAINT kb10_document_updates_pkey PRIMARY KEY (store_id, node_id, seq)
                    )
                ]=])
                if u_err then error(tostring(u_err)) end
                local _, idx_err = db:execute([=[
                    CREATE INDEX idx_kb10_doc_updates_catchup
                        ON kb10_document_updates (store_id, node_id, seq ASC)
                ]=])
                if idx_err then error(tostring(idx_err)) end
            end)
            down(function(db)
                local _, err = db:execute("DROP TABLE kb10_document_updates")
                if err then error(tostring(err)) end
                local _, err2 = db:execute("DROP TABLE kb10_document_live")
                if err2 then error(tostring(err2)) end
            end)
        end)

        database("sqlite", function()
            up(function(db)
                local _, err = db:execute([=[
                    CREATE TABLE kb10_document_live (
                        store_id        TEXT NOT NULL REFERENCES kb10_stores(id) ON DELETE CASCADE,
                        node_id         TEXT NOT NULL REFERENCES kb10_nodes(id) ON DELETE CASCADE,
                        snapshot        BLOB NOT NULL DEFAULT X'',
                        compacted_seq   INTEGER NOT NULL DEFAULT 0 CHECK (compacted_seq >= 0),
                        head_seq        INTEGER NOT NULL DEFAULT 0 CHECK (head_seq >= compacted_seq),
                        settled_version INTEGER NOT NULL DEFAULT 0 CHECK (settled_version >= 0),
                        settled_seq     INTEGER NOT NULL DEFAULT 0 CHECK (settled_seq >= 0),
                        updated_at      TEXT NOT NULL DEFAULT (datetime('now')),
                        PRIMARY KEY (store_id, node_id)
                    )
                ]=])
                if err then error(tostring(err)) end
                local _, u_err = db:execute([=[
                    CREATE TABLE kb10_document_updates (
                        store_id     TEXT NOT NULL REFERENCES kb10_stores(id) ON DELETE CASCADE,
                        node_id      TEXT NOT NULL REFERENCES kb10_nodes(id) ON DELETE CASCADE,
                        seq          INTEGER NOT NULL CHECK (seq >= 1),
                        actor_id     TEXT,
                        author_kind  TEXT NOT NULL DEFAULT 'human'
                            CHECK (author_kind IN ('human', 'agent', 'system')),
                        update_bytes BLOB NOT NULL,
                        byte_size    INTEGER NOT NULL CHECK (byte_size >= 0),
                        created_at   TEXT NOT NULL DEFAULT (datetime('now')),
                        PRIMARY KEY (store_id, node_id, seq)
                    )
                ]=])
                if u_err then error(tostring(u_err)) end
                local _, idx_err = db:execute([=[
                    CREATE INDEX idx_kb10_doc_updates_catchup
                        ON kb10_document_updates (store_id, node_id, seq ASC)
                ]=])
                if idx_err then error(tostring(idx_err)) end
            end)
            down(function(db)
                local _, err = db:execute("DROP TABLE kb10_document_updates")
                if err then error(tostring(err)) end
                local _, err2 = db:execute("DROP TABLE kb10_document_live")
                if err2 then error(tostring(err2)) end
            end)
        end)
    end)
end)
