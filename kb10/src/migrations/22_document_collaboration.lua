-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Agent/collaborator edit suggestions and document comments for the visual
-- editor sidebar.

return require("migration").define(function()
    migration("22 document collaboration", function()
        database("postgres", function()
            up(function(db)
                local _, s_err = db:execute([=[
                    CREATE TABLE kb10_document_suggestions (
                        id uuid NOT NULL,
                        store_id text NOT NULL REFERENCES kb10_stores(id) ON DELETE CASCADE,
                        node_id uuid NOT NULL REFERENCES kb10_nodes(id) ON DELETE CASCADE,
                        author_id text,
                        author_name text NOT NULL DEFAULT 'Agent',
                        author_kind text NOT NULL DEFAULT 'agent'
                            CHECK (author_kind IN ('human', 'agent', 'import', 'system')),
                        summary text NOT NULL DEFAULT '',
                        base_version integer NOT NULL DEFAULT 0 CHECK (base_version >= 0),
                        proposed_content text NOT NULL,
                        status text NOT NULL DEFAULT 'pending'
                            CHECK (status IN ('pending', 'accepted', 'declined')),
                        resolved_by text,
                        resolved_at timestamp with time zone,
                        created_at timestamp with time zone NOT NULL DEFAULT now(),
                        CONSTRAINT kb10_document_suggestions_pkey PRIMARY KEY (id)
                    )
                ]=])
                if s_err then error(tostring(s_err)) end
                local _, si_err = db:execute([=[
                    CREATE INDEX idx_kb10_doc_suggestions_doc
                        ON kb10_document_suggestions (store_id, node_id, status, created_at DESC)
                ]=])
                if si_err then error(tostring(si_err)) end

                local _, c_err = db:execute([=[
                    CREATE TABLE kb10_document_comments (
                        id uuid NOT NULL,
                        store_id text NOT NULL REFERENCES kb10_stores(id) ON DELETE CASCADE,
                        node_id uuid NOT NULL REFERENCES kb10_nodes(id) ON DELETE CASCADE,
                        author_id text,
                        author_name text NOT NULL DEFAULT 'Member',
                        author_kind text NOT NULL DEFAULT 'human'
                            CHECK (author_kind IN ('human', 'agent', 'system')),
                        body text NOT NULL,
                        anchor_quote text,
                        resolved boolean NOT NULL DEFAULT false,
                        resolved_by text,
                        resolved_at timestamp with time zone,
                        created_at timestamp with time zone NOT NULL DEFAULT now(),
                        CONSTRAINT kb10_document_comments_pkey PRIMARY KEY (id)
                    )
                ]=])
                if c_err then error(tostring(c_err)) end
                local _, ci_err = db:execute([=[
                    CREATE INDEX idx_kb10_doc_comments_doc
                        ON kb10_document_comments (store_id, node_id, resolved, created_at DESC)
                ]=])
                if ci_err then error(tostring(ci_err)) end
            end)
            down(function(db)
                local _, err1 = db:execute("DROP TABLE kb10_document_comments")
                if err1 then error(tostring(err1)) end
                local _, err2 = db:execute("DROP TABLE kb10_document_suggestions")
                if err2 then error(tostring(err2)) end
            end)
        end)

        database("sqlite", function()
            up(function(db)
                local _, s_err = db:execute([=[
                    CREATE TABLE kb10_document_suggestions (
                        id               TEXT PRIMARY KEY,
                        store_id         TEXT NOT NULL REFERENCES kb10_stores(id) ON DELETE CASCADE,
                        node_id          TEXT NOT NULL REFERENCES kb10_nodes(id) ON DELETE CASCADE,
                        author_id        TEXT,
                        author_name      TEXT NOT NULL DEFAULT 'Agent',
                        author_kind      TEXT NOT NULL DEFAULT 'agent'
                            CHECK (author_kind IN ('human', 'agent', 'import', 'system')),
                        summary          TEXT NOT NULL DEFAULT '',
                        base_version     INTEGER NOT NULL DEFAULT 0 CHECK (base_version >= 0),
                        proposed_content TEXT NOT NULL,
                        status           TEXT NOT NULL DEFAULT 'pending'
                            CHECK (status IN ('pending', 'accepted', 'declined')),
                        resolved_by      TEXT,
                        resolved_at      TEXT,
                        created_at       TEXT NOT NULL DEFAULT (datetime('now'))
                    )
                ]=])
                if s_err then error(tostring(s_err)) end
                local _, si_err = db:execute([=[
                    CREATE INDEX idx_kb10_doc_suggestions_doc
                        ON kb10_document_suggestions (store_id, node_id, status, created_at DESC)
                ]=])
                if si_err then error(tostring(si_err)) end

                local _, c_err = db:execute([=[
                    CREATE TABLE kb10_document_comments (
                        id           TEXT PRIMARY KEY,
                        store_id     TEXT NOT NULL REFERENCES kb10_stores(id) ON DELETE CASCADE,
                        node_id      TEXT NOT NULL REFERENCES kb10_nodes(id) ON DELETE CASCADE,
                        author_id    TEXT,
                        author_name  TEXT NOT NULL DEFAULT 'Member',
                        author_kind  TEXT NOT NULL DEFAULT 'human'
                            CHECK (author_kind IN ('human', 'agent', 'system')),
                        body         TEXT NOT NULL,
                        anchor_quote TEXT,
                        resolved     INTEGER NOT NULL DEFAULT 0 CHECK (resolved IN (0, 1)),
                        resolved_by  TEXT,
                        resolved_at  TEXT,
                        created_at   TEXT NOT NULL DEFAULT (datetime('now'))
                    )
                ]=])
                if c_err then error(tostring(c_err)) end
                local _, ci_err = db:execute([=[
                    CREATE INDEX idx_kb10_doc_comments_doc
                        ON kb10_document_comments (store_id, node_id, resolved, created_at DESC)
                ]=])
                if ci_err then error(tostring(ci_err)) end
            end)
            down(function(db)
                local _, err1 = db:execute("DROP TABLE kb10_document_comments")
                if err1 then error(tostring(err1)) end
                local _, err2 = db:execute("DROP TABLE kb10_document_suggestions")
                if err2 then error(tostring(err2)) end
            end)
        end)
    end)
end)
