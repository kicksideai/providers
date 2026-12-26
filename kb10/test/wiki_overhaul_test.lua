-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- TDD tests for migration 23 (Wiki page hierarchy & section-level explicit links)
-- across SQLite and PostgreSQL: heading/link extraction, cycle-safe reparenting,
-- single-Home uniqueness, store isolation, links_to rollup, legacy concept-Wiki
-- projection, backlinks/connections, search, and store deletion cascades.

local test = require("test")
local uuid = require("uuid")
local store = require("store")
local documents = require("documents")
local wiki_structure = require("wiki_structure")
local ops = require("ops")

local function create_wiki_store(name: string): (string, string)
    local comp_id = uuid.v7()
    local sid, err = store.create_store(comp_id, "text-embedding-3-small", {}, {
        kb_type = "wiki",
        name = name,
        is_graph = true,
    })
    test.is_nil(err)
    test.not_nil(sid)
    return comp_id, sid :: string
end

local function define_tests()
    test.describe("Wiki heading and [[Page#Section]] link extraction", function()
        test.it("extracts headings with unique slugs and skips fenced code blocks", function()
            local md = table.concat({
                "# Discount Policy",
                "",
                "Intro paragraph.",
                "",
                "## Approval Matrix",
                "",
                "```markdown",
                "## Not A Real Heading",
                "See [[Fake Page#Fake Section]] inside code.",
                "```",
                "",
                "### Approval Matrix",
                "See [[node:11111111-1111-4111-8111-111111111111#escalation|Pricing Tiers -> Escalation]].",
                "Also check [[Enterprise Playbook#Discovery Questions]].",
            }, "\n")

            local headings = wiki_structure.extract_headings(md)
            test.eq(#headings, 3)
            test.eq(headings[1].slug, "discount-policy")
            test.eq(headings[1].level, 1)
            test.eq(headings[2].slug, "approval-matrix")
            test.eq(headings[2].level, 2)
            test.eq(headings[3].slug, "approval-matrix-2")
            test.eq(headings[3].level, 3)

            local links = wiki_structure.extract_raw_links(md)
            test.eq(#links, 2)
            test.eq(links[1].from_section_slug, "approval-matrix-2")
            test.eq(links[1].target_node_id, "11111111-1111-4111-8111-111111111111")
            test.eq(links[1].target_section_raw, "escalation")
            test.eq(links[1].link_text, "Pricing Tiers -> Escalation")
            test.eq(links[2].target_title, "Enterprise Playbook")
            test.eq(links[2].target_section_raw, "Discovery Questions")
        end)
    end)

    test.describe("Wiki hierarchy, cycle guard, single-Home, and store cascade", function()
        test.it("enforces cycle-safe reparenting, single Home page, and cleans up on store delete", function()
            local comp_id, sid = create_wiki_store("HierarchyWiki")

            local home_doc, e1 = documents.create(sid, { title = "Handbook Home", content = "# Handbook Home\n\nWelcome.", actor_id = "user-ann" })
            test.is_nil(e1)
            local parent_doc, e2 = documents.create(sid, { title = "Pricing", content = "# Pricing\n\n## Tiers\n\nStarter and Enterprise.", actor_id = "user-ann" })
            test.is_nil(e2)
            local child_doc, e3 = documents.create(sid, { title = "Discounts", content = "# Discounts\n\n## Who Decides\n\nUp to 15%.", actor_id = "user-ann" })
            test.is_nil(e3)

            local m1, u1 = wiki_structure.upsert_page_meta(sid, home_doc.node_id, { is_home = true, pinned = true, icon = "tabler:home" })
            test.is_nil(u1)
            test.is_true(m1.is_home)
            test.is_true(m1.pinned)

            local m2, u2 = wiki_structure.upsert_page_meta(sid, parent_doc.node_id, { position = 1, pinned = true })
            test.is_nil(u2)
            test.eq(m2.position, 1)

            local m3, u3 = wiki_structure.upsert_page_meta(sid, child_doc.node_id, { parent_page_id = parent_doc.node_id, position = 0 })
            test.is_nil(u3)
            test.eq(m3.parent_page_id, parent_doc.node_id)

            -- Cycle rejection: parent cannot become child of its own child, nor self.
            local _, self_err = wiki_structure.upsert_page_meta(sid, parent_doc.node_id, { parent_page_id = parent_doc.node_id })
            test.not_nil(self_err)
            test.is_true(errors.is(self_err, errors.INVALID))

            local _, cyc_err = wiki_structure.upsert_page_meta(sid, parent_doc.node_id, { parent_page_id = child_doc.node_id })
            test.not_nil(cyc_err)
            test.is_true(errors.is(cyc_err, errors.INVALID))

            -- Single-Home switch: promoting child_doc to Home clears home_doc.is_home and lifts child_doc to root!
            local m4, u4 = wiki_structure.upsert_page_meta(sid, child_doc.node_id, { is_home = true })
            test.is_nil(u4)
            test.is_true(m4.is_home)
            test.is_nil(m4.parent_page_id)

            local tree, t_err = wiki_structure.get_wiki_tree(sid)
            test.is_nil(t_err)
            test.not_nil(tree.home)
            test.eq(tree.home.id, child_doc.node_id)
            local home_count = 0
            for _, p in ipairs(tree.pages) do
                if p.is_home then home_count = home_count + 1 end
            end
            test.eq(home_count, 1)

            -- Store delete cascades kb10_wiki_pages and kb10_wiki_links cleanly.
            local _, del_err = store.delete_store(comp_id)
            test.is_nil(del_err)
            local db = assert(ops.get_db())
            local prows = assert(db:query("SELECT COUNT(*) AS n FROM kb10_wiki_pages WHERE store_id = $1", { sid }))
            local lrows = assert(db:query("SELECT COUNT(*) AS n FROM kb10_wiki_links WHERE store_id = $1", { sid }))
            db:release()
            test.eq(tonumber(prows[1].n), 0)
            test.eq(tonumber(lrows[1].n), 0)
        end)
    end)

    test.describe("Section links, backlinks, links_to rollup, search, and store isolation", function()
        test.it("syncs section links, enforces store isolation, projects legacy concepts, and rolls up links_to edges", function()
            local comp_a, sid_a = create_wiki_store("SalesWikiA")
            local comp_b, sid_b = create_wiki_store("PrivateWikiB")

            local secret_doc, se = documents.create(sid_b, { title = "Secret B", content = "# Secret B\n\n## Hidden\n\nPrivate.", actor_id = "user-b" })
            test.is_nil(se)
            wiki_structure.sync_document(sid_b, secret_doc.node_id, secret_doc.content)

            -- Create a concept topic in Store A to verify legacy concept-Wiki projection.
            local topic_id, tc_err = store.insert_node(sid_a, {
                node_type = "concept",
                content = "Commercial pricing rules",
                metadata = { label = "Commercial", concept_type = "topic" },
            })
            test.is_nil(tc_err)

            local p_discounts, d1_err = documents.create(sid_a, {
                title = "Discount Policy",
                content = "# Discount Policy\n\n## Who Decides\n\nReps up to 10%, VP Sales up to 25%.\n\n## Multi-Year\n\nRequire finance review.",
                actor_id = "user-ann",
            })
            test.is_nil(d1_err)
            wiki_structure.sync_document(sid_a, p_discounts.node_id, p_discounts.content)

            local _, cat_err = store.insert_edge(sid_a, {
                from_node_id = p_discounts.node_id,
                to_node_id = topic_id,
                edge_type = "categorized_as",
            })
            test.is_nil(cat_err)

            -- Page 2 links to Discount Policy#who-decides AND attempts a cross-store link to secret_doc (must be ignored!).
            local playbook_md = table.concat({
                "# Enterprise Playbook",
                "",
                "## Negotiation",
                "Before quoting off-list, follow [[node:" .. p_discounts.node_id .. "#who-decides|Discount Policy -> Who Decides]].",
                "Cross-store probe: [[node:" .. secret_doc.node_id .. "#hidden|Leaked]].",
            }, "\n")
            local p_playbook, d2_err = documents.create(sid_a, {
                title = "Enterprise Playbook",
                content = playbook_md,
                actor_id = "user-ben",
            })
            test.is_nil(d2_err)
            local sync_res, sync_err = wiki_structure.sync_document(sid_a, p_playbook.node_id, playbook_md)
            test.is_nil(sync_err)
            test.eq(sync_res.link_count, 1) -- cross-store link MUST NOT resolve!

            -- Verify incoming connections on Discount Policy.
            local conn, c_err = wiki_structure.get_page_connections(sid_a, p_discounts.node_id)
            test.is_nil(c_err)
            test.eq(#conn.incoming, 1)
            test.eq(conn.incoming[1].page_id, p_playbook.node_id)
            test.eq(conn.incoming[1].from_section_slug, "negotiation")
            test.eq(conn.incoming[1].to_section_slug, "who-decides")
            test.eq(#conn.topics, 1)
            test.eq(conn.topics[1].label, "Commercial")
            test.eq(#conn.local_graph.neighbors, 1)

            -- Verify rolled-up links_to edge exists in kb10_edges.
            local db = assert(ops.get_db())
            local erows = assert(db:query(
                "SELECT from_node_id, to_node_id, weight FROM kb10_edges WHERE store_id = $1 AND edge_type = 'links_to'",
                { sid_a }
            ))
            db:release()
            test.eq(#erows, 1)
            test.eq(tostring(erows[1].from_node_id), p_playbook.node_id)
            test.eq(tostring(erows[1].to_node_id), p_discounts.node_id)
            test.eq(tonumber(erows[1].weight), 1)

            -- Verify search_link_targets finds both page and section in Store A, never Store B.
            local results, sr_err = wiki_structure.search_link_targets(sid_a, "who decides", 20)
            test.is_nil(sr_err)
            test.is_true(#results >= 1)
            local found_sec = false
            for _, item in ipairs(results) do
                test.is_true(item.node_id ~= secret_doc.node_id)
                if item.kind == "section" and item.section_slug == "who-decides" then
                    found_sec = true
                end
            end
            test.is_true(found_sec)

            -- Verify get_wiki_tree surfaces top_sections and topics cleanly, and include_links returns links in one pass.
            local tree, tr_err = wiki_structure.get_wiki_tree(sid_a, nil, nil, { include_links = true })
            test.is_nil(tr_err)
            test.eq(#tree.pages, 2)
            test.eq(#tree.topics, 1)
            test.eq(#tree.top_sections, 1)
            test.eq(tree.top_sections[1].section_slug, "who-decides")
            test.eq(tree.total_links, 1)
            test.not_nil(tree.links)
            test.eq(#tree.links, 1)
            test.eq(tree.links[1].to_section_slug, "who-decides")

            -- Verify large synced documents still return accurate excerpt + headings under bounded content projection.
            local long_body = "# Large Spec\n\nSummary line before long body.\n\n" .. string.rep("x", 4096) .. "\n\n## Deep Tail Heading\n\nTail text."
            local p_long, dl_err = documents.create(sid_a, {
                title = "Large Spec",
                content = long_body,
                actor_id = "user-ann",
            })
            test.is_nil(dl_err)
            wiki_structure.sync_document(sid_a, p_long.node_id, long_body)
            local tree_after, ta_err = wiki_structure.get_wiki_tree(sid_a)
            test.is_nil(ta_err)
            local found_long = nil
            for _, p in ipairs(tree_after.pages) do
                if p.id == p_long.node_id then found_long = p; break end
            end
            test.not_nil(found_long)
            test.eq(found_long.excerpt, "Summary line before long body.")
            test.eq(#found_long.headings, 2)
            test.eq(found_long.headings[2].slug, "deep-tail-heading")

            local tail_hits, th_err = wiki_structure.search_link_targets(sid_a, "deep tail", 10)
            test.is_nil(th_err)
            test.eq(#tail_hits, 1)
            test.eq(tail_hits[1].section_slug, "deep-tail-heading")

            -- Verify list_store_links returns exact section-level links for Graph view.
            local all_links, al_err = wiki_structure.list_store_links(sid_a)
            test.is_nil(al_err)
            test.eq(#all_links, 1)
            test.eq(all_links[1].to_section_slug, "who-decides")

            store.delete_store(comp_a)
            store.delete_store(comp_b)
        end)
    end)
end

local function run()
    return test.run_cases(define_tests)
end

return { run = run }
