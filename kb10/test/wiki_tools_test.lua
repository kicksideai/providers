-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Tests for the read-only Wiki browsing MCP tools (ListWikiPages / ReadWikiPage /
-- GetWikiLinks): access enforcement, kb_id disambiguation, cross-KB isolation,
-- tree ordering, pagination, trashed-page filtering, section extraction, and
-- incoming/outgoing [[Page#Section]] backlinks.

local test = require("test")
local registry = require("registry")
local uuid = require("uuid")
local store = require("store")
local documents = require("documents")
local library_org = require("library_org")
local wiki_structure = require("wiki_structure")
local wiki_tools = require("wiki_tools")
local access_stub = require("access_stub")

local function create_wiki(name: string): (string, string)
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

local function create_doc(sid: string, title: string, content: string): string
    local doc, err = documents.create(sid, {
        title = title,
        content = content,
        content_type = "text/markdown",
    })
    test.is_nil(err)
    test.not_nil(doc)
    return tostring((doc :: { node_id: any }).node_id)
end

local function define_tests()
    test.describe("kb10 wiki MCP tools", function()
        test.it("registers the public wiki_reader agent trait with all three read-only wiki tools", function()
            local trait = assert(registry.get("kickside.kb10.traits:wiki_reader"))
            test.eq(trait.meta.type, "agent.trait")
            test.is_true(trait.meta.public)
            test.eq(trait.meta.web_component, "wc-kb-picker")
            test.eq(#trait.data.tools, 3)
            local expected = {
                "kickside.kb10.traits:wiki_list_pages_tool",
                "kickside.kb10.traits:wiki_read_page_tool",
                "kickside.kb10.traits:wiki_links_tool",
            }
            for i, id in ipairs(expected) do
                test.eq(trait.data.tools[i], id)
                local entry = assert(registry.get(id), id)
                test.eq(entry.meta.type, "tool")
                test.is_true(entry.meta.public, id .. " must set meta.public: true")
            end
            for _, id in ipairs({
                "kickside.kb10.traits:kb_get_node_tool",
                "kickside.kb10.traits:kb_browse_tool",
                "kickside.kb10.traits:kb_graph_tool",
                "kickside.kb10.traits:kb_summaries_tool",
            }) do
                local entry = assert(registry.get(id), id)
                test.eq(entry.meta.type, "tool")
                test.is_true(entry.meta.public, id .. " must set meta.public: true")
            end
        end)

        test.it("requires kb_id and supports multi-KB disambiguation", function()
            access_stub.allow_all()
            local r1, err1 = wiki_tools.list_pages({}, {})
            test.is_nil(err1)
            test.is_false(r1.success)
            test.eq(r1.error, "kb_id is required")

            local r2, err2 = wiki_tools.read_page({ page_id = uuid.v7() }, { kb_ids = { "kb-a", "kb-b" } })
            test.is_nil(err2)
            test.is_false(r2.success)
            test.eq(#r2.kb_ids, 2)

            local r3, err3 = wiki_tools.get_links({ page_id = uuid.v7() }, {})
            test.is_nil(err3)
            test.is_false(r3.success)
        end)

        test.it("enforces component READ access before touching store data", function()
            local kb_id = create_wiki("Secret Wiki")
            access_stub.deny(kb_id)

            local r1, e1 = wiki_tools.list_pages({ kb_id = kb_id }, {})
            test.is_nil(r1); test.not_nil(e1)
            test.eq(e1:kind(), errors.PERMISSION_DENIED)

            local r2, e2 = wiki_tools.read_page({ kb_id = kb_id, page_id = uuid.v7() }, {})
            test.is_nil(r2); test.not_nil(e2)
            test.eq(e2:kind(), errors.PERMISSION_DENIED)

            local r3, e3 = wiki_tools.get_links({ kb_id = kb_id, page_id = uuid.v7() }, {})
            test.is_nil(r3); test.not_nil(e3)
            test.eq(e3:kind(), errors.PERMISSION_DENIED)

            access_stub.allow_all()
        end)

        test.it("lists hierarchy in sidebar order, filters children, paginates, and hides trashed pages", function()
            access_stub.allow_all()
            local kb_id, sid = create_wiki("Team Handbook")

            local home_id = create_doc(sid, "Welcome", "# Welcome\n\nStart here.")
            local guide_id = create_doc(sid, "Onboarding", "# Onboarding\n\n## Day One\nSetup laptop.\n\n## Week One\nShip a PR.")
            local child_id = create_doc(sid, "Security Setup", "# Security Setup\n\nEnable MFA.")
            local trash_id = create_doc(sid, "Old Draft", "# Old Draft\n\nDeprecated.")

            local _, h_err = wiki_structure.upsert_page_meta(sid, home_id, { is_home = true, position = 0 })
            test.is_nil(h_err)
            local _, g_err = wiki_structure.upsert_page_meta(sid, guide_id, { position = 1, pinned = true })
            test.is_nil(g_err)
            local _, c_err = wiki_structure.upsert_page_meta(sid, child_id, { parent_page_id = guide_id, position = 0 })
            test.is_nil(c_err)
            local _, tr_err = library_org.update_document_org(sid, trash_id, { trash = true })
            test.is_nil(tr_err)

            local out, err = wiki_tools.list_pages({ kb_id = kb_id }, {})
            test.is_nil(err)
            test.is_true(type(out) == "string")
            local text = out :: string
            test.is_true(text:find("# Wiki pages (3 of 3)", 1, true) ~= nil, text)
            test.is_true(text:find("[home]", 1, true) ~= nil, text)
            test.is_true(text:find("[pinned]", 1, true) ~= nil, text)
            test.is_true(text:find("  - " .. child_id, 1, true) ~= nil, text)
            test.is_nil((text:find("Old Draft", 1, true)), "trashed page must be excluded")
            local guide_pos = text:find(guide_id, 1, true)
            local child_pos = text:find(child_id, 1, true)
            test.is_true(guide_pos ~= nil and child_pos ~= nil and guide_pos < child_pos)

            local kids, k_err = wiki_tools.list_pages({ kb_id = kb_id, parent_page_id = guide_id }, {})
            test.is_nil(k_err)
            test.is_true((kids :: string):find(child_id, 1, true) ~= nil)
            test.is_nil(((kids :: string):find(home_id, 1, true)))

            local page1, p1_err = wiki_tools.list_pages({ kb_id = kb_id, limit = 2, offset = 0 }, {})
            test.is_nil(p1_err)
            test.is_true((page1 :: string):find("offset=2", 1, true) ~= nil)
        end)

        test.it("reads full page with section index, extracts a single section, and rejects invalid/missing sections", function()
            access_stub.allow_all()
            local kb_id, sid = create_wiki("Policy Wiki")
            local md = table.concat({
                "# Pricing Policy",
                "",
                "Overview text.",
                "",
                "## Approval Matrix",
                "",
                "Managers approve up to 15%.",
                "",
                "```markdown",
                "## Not A Heading",
                "Code sample stays inside Approval Matrix.",
                "```",
                "",
                "### Regional Exceptions",
                "",
                "EMEA requires VP sign-off.",
                "",
                "## Renewal Terms",
                "",
                "Standard 12-month renewal.",
            }, "\n")
            local page_id = create_doc(sid, "Pricing Policy", md)

            local full, f_err = wiki_tools.read_page({ kb_id = kb_id, page_id = page_id }, {})
            test.is_nil(f_err)
            local ft = full :: string
            test.is_true(ft:find("## Sections", 1, true) ~= nil)
            test.is_true(ft:find("#approval-matrix", 1, true) ~= nil)
            test.is_true(ft:find("#regional-exceptions", 1, true) ~= nil)
            test.is_true(ft:find("#renewal-terms", 1, true) ~= nil)
            test.is_true(ft:find("Standard 12-month renewal.", 1, true) ~= nil)

            local sec, s_err = wiki_tools.read_page({ kb_id = kb_id, page_id = page_id, section = "approval-matrix" }, {})
            test.is_nil(s_err)
            local st = sec :: string
            test.is_true(st:find("Managers approve up to 15%.", 1, true) ~= nil)
            test.is_true(st:find("Code sample stays inside Approval Matrix.", 1, true) ~= nil)
            test.is_true(st:find("EMEA requires VP sign-off.", 1, true) ~= nil, "subsection belongs to parent section")
            test.is_nil((st:find("Standard 12-month renewal.", 1, true)), "next sibling section must not leak")

            local by_title, bt_err = wiki_tools.read_page({ kb_id = kb_id, page_id = page_id, section = "Renewal Terms" }, {})
            test.is_nil(bt_err)
            test.is_true((by_title :: string):find("Standard 12-month renewal.", 1, true) ~= nil)

            local _, bad_sec_err = wiki_tools.read_page({ kb_id = kb_id, page_id = page_id, section = "does-not-exist" }, {})
            test.not_nil(bad_sec_err)
            test.eq(bad_sec_err:kind(), errors.NOT_FOUND)

            local _, bad_id_err = wiki_tools.read_page({ kb_id = kb_id, page_id = "not-a-uuid" }, {})
            test.not_nil(bad_id_err)
            test.eq(bad_id_err:kind(), errors.INVALID)
        end)

        test.it("returns incoming backlinks, outgoing links, and enforces cross-KB isolation", function()
            access_stub.allow_all()
            local kb_a, sid_a = create_wiki("Wiki A")
            local _, sid_b = create_wiki("Wiki B")

            local target_id = create_doc(sid_a, "Pricing Tiers", "# Pricing Tiers\n\n## Escalation\nContact sales ops.")
            local source_id = create_doc(
                sid_a,
                "Discount Guide",
                "# Discount Guide\n\n## Rules\nSee [[node:" .. target_id .. "#escalation|Escalation Path]] for exceptions."
            )
            local foreign_id = create_doc(sid_b, "Private Page", "# Private Page\n\nSecret.")

            local _, sync_err = wiki_structure.sync_document(sid_a, source_id,
                "# Discount Guide\n\n## Rules\nSee [[node:" .. target_id .. "#escalation|Escalation Path]] for exceptions.")
            test.is_nil(sync_err)

            local t_links, tl_err = wiki_tools.get_links({ kb_id = kb_a, page_id = target_id }, {})
            test.is_nil(tl_err)
            local tlt = t_links :: string
            test.is_true(tlt:find("## Incoming backlinks (1)", 1, true) ~= nil, tlt)
            test.is_true(tlt:find(source_id, 1, true) ~= nil, tlt)
            test.is_true(tlt:find("Escalation Path", 1, true) ~= nil, tlt)
            test.is_true(tlt:find("#escalation", 1, true) ~= nil, tlt)

            local s_links, sl_err = wiki_tools.get_links({ kb_id = kb_a, page_id = source_id }, {})
            test.is_nil(sl_err)
            local slt = s_links :: string
            test.is_true(slt:find("## Outgoing links (1)", 1, true) ~= nil, slt)
            test.is_true(slt:find(target_id, 1, true) ~= nil, slt)

            -- Cross-KB isolation: foreign_id from Wiki B must NOT be readable via Wiki A.
            local _, x_read_err = wiki_tools.read_page({ kb_id = kb_a, page_id = foreign_id }, {})
            test.not_nil(x_read_err)
            test.eq(x_read_err:kind(), errors.NOT_FOUND)

            local _, x_links_err = wiki_tools.get_links({ kb_id = kb_a, page_id = foreign_id }, {})
            test.not_nil(x_links_err)
            test.eq(x_links_err:kind(), errors.NOT_FOUND)
        end)

        test.it("sync_ingested_document resolves out-of-order wiki title links and backlinks", function()
            access_stub.allow_all()
            local kb_id, sid = create_wiki("Docs Wiki")

            -- Source page arrives BEFORE its target page exists (like batch EmbedToKB).
            local src_content = "# Overview\n\nSee [[Contracts and Ports|Contracts]] for details."
            local src_id = create_doc(sid, "Overview", src_content)
            local first_res, first_err = wiki_structure.sync_ingested_document(sid, src_id)
            test.is_nil(first_err)
            test.eq(first_res.link_count, 0)

            -- Target page arrives second; syncing it must back-fill src -> tgt link.
            local tgt_content = "# Contracts and Ports\n\n## Automation ports\nPort rules."
            local tgt_id = create_doc(sid, "Contracts and Ports", tgt_content)
            local second_res, second_err = wiki_structure.sync_ingested_document(sid, tgt_id)
            test.is_nil(second_err)
            test.eq(second_res.backlinks_resynced, 1)

            local t_links, tl_err = wiki_tools.get_links({ kb_id = kb_id, page_id = tgt_id }, {})
            test.is_nil(tl_err)
            local tlt = t_links :: string
            test.is_true(tlt:find("## Incoming backlinks (1)", 1, true) ~= nil, tlt)
            test.is_true(tlt:find(src_id, 1, true) ~= nil, tlt)

            local s_links, sl_err = wiki_tools.get_links({ kb_id = kb_id, page_id = src_id }, {})
            test.is_nil(sl_err)
            local slt = s_links :: string
            test.is_true(slt:find("## Outgoing links (1)", 1, true) ~= nil, slt)
            test.is_true(slt:find(tgt_id, 1, true) ~= nil, slt)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
