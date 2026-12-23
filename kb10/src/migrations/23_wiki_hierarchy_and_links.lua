-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Wiki page hierarchy (nested pages, ordering, editable Home, icons, pins,
-- cached heading outlines) and section-level explicit wiki links ([[Page#Section]]).
-- Additive extension tables only so upgrading existing stores runs instantaneously
-- and leaves Document Libraries completely unaffected.

return require("migration").define(function()
    migration("23 wiki hierarchy and links", function()
        database("postgres", function()
            up(function(db)
                local _, p_err = db:execute([=[
                    CREATE TABLE kb10_wiki_pages (
                        store_id text NOT NULL REFERENCES kb10_stores(id) ON DELETE CASCADE,
                        node_id uuid NOT NULL REFERENCES kb10_nodes(id) ON DELETE CASCADE,
                        parent_page_id uuid REFERENCES kb10_nodes(id) ON DELETE SET NULL,
                        position integer NOT NULL DEFAULT 0,
                        icon text NOT NULL DEFAULT '',
                        is_home boolean NOT NULL DEFAULT false,
                        pinned boolean NOT NULL DEFAULT false,
                        headings_json jsonb NOT NULL DEFAULT '[]'::jsonb,
                        updated_at timestamp with time zone NOT NULL DEFAULT now(),
                        CONSTRAINT kb10_wiki_pages_pkey PRIMARY KEY (store_id, node_id)
                    )
                ]=])
                if p_err then error(tostring(p_err)) end
                local _, pi1 = db:execute([=[
                    CREATE INDEX idx_kb10_wiki_pages_tree
                        ON kb10_wiki_pages (store_id, parent_page_id, position, node_id)
                ]=])
                if pi1 then error(tostring(pi1)) end
                local _, pi2 = db:execute([=[
                    CREATE UNIQUE INDEX idx_kb10_wiki_pages_home
                        ON kb10_wiki_pages (store_id) WHERE is_home = true
                ]=])
                if pi2 then error(tostring(pi2)) end

                local _, l_err = db:execute([=[
                    CREATE TABLE kb10_wiki_links (
                        id uuid NOT NULL,
                        store_id text NOT NULL REFERENCES kb10_stores(id) ON DELETE CASCADE,
                        from_node_id uuid NOT NULL REFERENCES kb10_nodes(id) ON DELETE CASCADE,
                        from_section_slug text NOT NULL DEFAULT '',
                        from_section_title text NOT NULL DEFAULT '',
                        to_node_id uuid NOT NULL REFERENCES kb10_nodes(id) ON DELETE CASCADE,
                        to_section_slug text NOT NULL DEFAULT '',
                        to_section_title text NOT NULL DEFAULT '',
                        link_text text NOT NULL DEFAULT '',
                        context_snippet text NOT NULL DEFAULT '',
                        created_at timestamp with time zone NOT NULL DEFAULT now(),
                        CONSTRAINT kb10_wiki_links_pkey PRIMARY KEY (id)
                    )
                ]=])
                if l_err then error(tostring(l_err)) end
                local _, li1 = db:execute([=[
                    CREATE INDEX idx_kb10_wiki_links_from
                        ON kb10_wiki_links (store_id, from_node_id)
                ]=])
                if li1 then error(tostring(li1)) end
                local _, li2 = db:execute([=[
                    CREATE INDEX idx_kb10_wiki_links_to
                        ON kb10_wiki_links (store_id, to_node_id, to_section_slug)
                ]=])
                if li2 then error(tostring(li2)) end
            end)
            down(function(db)
                local _, e1 = db:execute("DROP TABLE kb10_wiki_links")
                if e1 then error(tostring(e1)) end
                local _, e2 = db:execute("DROP TABLE kb10_wiki_pages")
                if e2 then error(tostring(e2)) end
            end)
        end)

        database("sqlite", function()
            up(function(db)
                local _, p_err = db:execute([=[
                    CREATE TABLE kb10_wiki_pages (
                        store_id       TEXT NOT NULL REFERENCES kb10_stores(id) ON DELETE CASCADE,
                        node_id        TEXT NOT NULL REFERENCES kb10_nodes(id) ON DELETE CASCADE,
                        parent_page_id TEXT REFERENCES kb10_nodes(id) ON DELETE SET NULL,
                        position       INTEGER NOT NULL DEFAULT 0,
                        icon           TEXT NOT NULL DEFAULT '',
                        is_home        INTEGER NOT NULL DEFAULT 0 CHECK (is_home IN (0, 1)),
                        pinned         INTEGER NOT NULL DEFAULT 0 CHECK (pinned IN (0, 1)),
                        headings_json  TEXT NOT NULL DEFAULT '[]',
                        updated_at     TEXT NOT NULL DEFAULT (datetime('now')),
                        PRIMARY KEY (store_id, node_id)
                    )
                ]=])
                if p_err then error(tostring(p_err)) end
                local _, pi1 = db:execute([=[
                    CREATE INDEX idx_kb10_wiki_pages_tree
                        ON kb10_wiki_pages (store_id, parent_page_id, position, node_id)
                ]=])
                if pi1 then error(tostring(pi1)) end
                local _, pi2 = db:execute([=[
                    CREATE UNIQUE INDEX idx_kb10_wiki_pages_home
                        ON kb10_wiki_pages (store_id) WHERE is_home = 1
                ]=])
                if pi2 then error(tostring(pi2)) end

                local _, l_err = db:execute([=[
                    CREATE TABLE kb10_wiki_links (
                        id                 TEXT PRIMARY KEY,
                        store_id           TEXT NOT NULL REFERENCES kb10_stores(id) ON DELETE CASCADE,
                        from_node_id       TEXT NOT NULL REFERENCES kb10_nodes(id) ON DELETE CASCADE,
                        from_section_slug  TEXT NOT NULL DEFAULT '',
                        from_section_title TEXT NOT NULL DEFAULT '',
                        to_node_id         TEXT NOT NULL REFERENCES kb10_nodes(id) ON DELETE CASCADE,
                        to_section_slug    TEXT NOT NULL DEFAULT '',
                        to_section_title   TEXT NOT NULL DEFAULT '',
                        link_text          TEXT NOT NULL DEFAULT '',
                        context_snippet    TEXT NOT NULL DEFAULT '',
                        created_at         TEXT NOT NULL DEFAULT (datetime('now'))
                    )
                ]=])
                if l_err then error(tostring(l_err)) end
                local _, li1 = db:execute([=[
                    CREATE INDEX idx_kb10_wiki_links_from
                        ON kb10_wiki_links (store_id, from_node_id)
                ]=])
                if li1 then error(tostring(li1)) end
                local _, li2 = db:execute([=[
                    CREATE INDEX idx_kb10_wiki_links_to
                        ON kb10_wiki_links (store_id, to_node_id, to_section_slug)
                ]=])
                if li2 then error(tostring(li2)) end
            end)
            down(function(db)
                local _, e1 = db:execute("DROP TABLE kb10_wiki_links")
                if e1 then error(tostring(e1)) end
                local _, e2 = db:execute("DROP TABLE kb10_wiki_pages")
                if e2 then error(tostring(e2)) end
            end)
        end)
    end)
end)
