-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local pull_core = require("pull_core")
local registry = require("registry")
local test = require("test")

local NS = "kickside.notion"

local function has_item(list: any, expected: string): boolean
    for _, item in ipairs(list or {}) do
        if item == expected then return true end
    end
    return false
end

local function define_tests()
    test.describe("Notion parity: presets, traits, egress, exact-ID policies, client contract, sources, docs", function()
        test.it("ships preset.reader and preset.operator with meta.title, meta.comment, and valid meta.tool_ids", function()
            local expected = {
                { id = NS .. ".traits:preset.reader", tools = { NS .. ".traits:read_tool" } },
                { id = NS .. ".traits:preset.operator", tools = { NS .. ".traits:read_tool", NS .. ".traits:write_tool" } },
            }
            for _, spec in ipairs(expected) do
                local preset = assert(registry.get(spec.id), "missing " .. spec.id)
                test.eq(preset.meta.type, "mcp.preset", spec.id)
                test.is_true(type(preset.meta.title) == "string" and preset.meta.title ~= "", spec.id)
                test.is_true(type(preset.meta.comment) == "string" and preset.meta.comment ~= "", spec.id)
                local tids = preset.meta.tool_ids
                test.is_true(type(tids) == "table" and #tids == #spec.tools, spec.id .. " tool_ids")
                for i, tid in ipairs(spec.tools) do
                    test.eq(tids[i], tid)
                    local tool = assert(registry.get(tid))
                    test.eq(tool.meta.type, "tool")
                end
            end
        end)

        test.it("ships reader, writer, and manager traits with tabler icons, picker, and zero missing tools", function()
            for _, name in ipairs({ "reader", "writer", "manager" }) do
                local trait = assert(registry.get(NS .. ".traits:" .. name), name)
                test.eq(trait.meta.type, "agent.trait", name)
                test.is_true(trait.meta.public, name)
                test.eq(trait.meta.provider, "notion", name)
                test.eq(trait.meta.web_component, "kickside-connection-trait-picker", name)
                test.is_true(type(trait.meta.icon) == "string" and trait.meta.icon:sub(1, 7) == "tabler:", name)
                test.is_true(type(trait.data.prompt) == "string" and #trait.data.prompt > 20, name)
                for _, tid in ipairs(trait.data.tools) do
                    test.not_nil(registry.get(tid), name .. " -> " .. tostring(tid))
                end
            end
        end)

        test.it("enforces zero wildcards in allow policies and attaches egress deny policies to outbound HTTP functions", function()
            for _, pol_id in ipairs({
                NS .. ".security:module_access",
                NS .. ".security:module_runtime",
                NS .. ".security:secret_context_dispatch",
                NS .. ".security:secret_context_read",
            }) do
                local pol = assert(registry.get(pol_id), pol_id)
                local pdata = pol.data and pol.data.policy or (pol :: any).policy
                local resources = pdata and pdata.resources
                if type(resources) == "string" then
                    test.is_nil(resources:find("*", 1, true), "wildcard forbidden in " .. pol_id)
                elseif type(resources) == "table" then
                    for _, r in ipairs(resources) do
                        test.is_nil(tostring(r):find("*", 1, true), "wildcard forbidden in " .. pol_id .. ": " .. tostring(r))
                    end
                end
            end

            local http_fns = {
                NS .. ".traits:read_tool",
                NS .. ".traits:write_tool",
                NS .. ".connection:test_connection",
                NS .. ".connection:discover_resources",
                NS .. ".connection:client_run_read",
                NS .. ".connection:client_run_write",
                NS .. ".connection:client_search",
                NS .. ".connection:client_create_page",
                NS .. ".source:pull_pages",
                NS .. ".source:pull_pages_keys",
                NS .. ".source:pull_data_source_items",
                NS .. ".source:pull_data_source_items_keys",
            }
            for _, fn_id in ipairs(http_fns) do
                local entry = assert(registry.get(fn_id), "missing " .. fn_id)
                local policies = entry.data and entry.data.security and entry.data.security.policies or {}
                test.is_true(has_item(policies, NS .. ".security:deny_private_http"), fn_id .. " missing deny_private_http")
                test.is_true(has_item(policies, NS .. ".security:deny_plain_http"), fn_id .. " missing deny_plain_http")
            end
        end)

        test.it("exposes typed kickside.notion:client contract bound on connection", function()
            local def = assert(registry.get(NS .. ":client"))
            test.eq(def.kind, "contract.definition")
            local binding = assert(registry.get(NS .. ".connection:connection"))
            local has_client = false
            for _, c in ipairs(binding.data.contracts or {}) do
                if c.contract == NS .. ":client" then
                    has_client = true
                    test.eq(c.methods.search, NS .. ".connection:client_search")
                    test.eq(c.methods.get_page_markdown, NS .. ".connection:client_get_page_markdown")
                    test.eq(c.methods.create_page, NS .. ".connection:client_create_page")
                    test.eq(c.methods.run_read, NS .. ".connection:client_run_read")
                    test.eq(c.methods.run_write, NS .. ".connection:client_run_write")
                end
            end
            test.is_true(has_client, "connection binding must implement kickside.notion:client")
        end)

        test.it("publishes pullable pages and data_source_items sources with pagination, tombstones, keys, and errors", function()
            for _, port_name in ipairs({ "pages", "data_source_items" }) do
                local port = assert(registry.get(NS .. ".source:" .. port_name), port_name)
                test.eq(port.meta.type, "kickside.automation.port", port_name)
                local binding = assert(registry.get(port.data.binding), port_name .. " binding")
                test.eq(binding.data.contracts[1].contract, "kickside.data:pullable", port_name)
                test.not_nil(registry.get(port.data.reconcile.pull_keys), port_name .. " pull_keys")
            end

            local fake_driver = {
                run = function(action: string, params: any, _cid: any, is_write: boolean)
                    test.is_false(is_write)
                    if action == "search" then
                        return {
                            success = true,
                            has_more = true,
                            next_cursor = "cur-page-2",
                            data = {
                                results = {
                                    {
                                        id = "p-1",
                                        object = "page",
                                        url = "https://www.notion.so/p1",
                                        last_edited_time = "2026-04-01T10:00:00.000Z",
                                        archived = false,
                                        properties = {
                                            Name = { type = "title", title = { { plain_text = "Architecture Spec" } } },
                                        },
                                    },
                                    {
                                        id = "p-2",
                                        object = "page",
                                        last_edited_time = "2026-04-01T09:00:00.000Z",
                                        in_trash = true,
                                    },
                                },
                            },
                        }, nil
                    end
                    if action == "query_data_source" then
                        test.eq(params.data_source_id, "ds-99")
                        return {
                            success = true,
                            has_more = false,
                            data = {
                                results = {
                                    {
                                        id = "row-1",
                                        object = "page",
                                        last_edited_time = "2026-04-02T08:00:00.000Z",
                                        archived = false,
                                        properties = {
                                            Title = { type = "title", title = { { plain_text = "Q2 Roadmap" } } },
                                        },
                                    },
                                },
                            },
                        }, nil
                    end
                    return { success = false, error = "unexpected action", status_code = 400 }, nil
                end,
            }

            local pages = pull_core.pull("pages", { cursor = nil, config = { connection_id = "n-1" }, limit = 25 }, { driver = fake_driver })
            test.is_true(pages.success)
            test.is_true(pages.has_more)
            test.eq(pages.next_cursor.start_cursor, "cur-page-2")
            test.eq(#pages.items, 2)
            test.eq(pages.items[1].item_key, "notion:page:p-1")
            test.eq(pages.items[1].op, "upsert")
            test.eq(pages.items[1].payload.title, "Architecture Spec")
            test.eq(pages.items[2].item_key, "notion:page:p-2")
            test.eq(pages.items[2].op, "delete")

            local pkeys = pull_core.pull_keys("pages", { cursor = nil, config = { connection_id = "n-1" } }, { driver = fake_driver })
            test.is_true(pkeys.success)
            test.eq(#pkeys.keys, 1)
            test.eq(pkeys.keys[1].item_key, "notion:page:p-1")

            local bad_ds = pull_core.pull("data_source_items", { cursor = nil, config = { connection_id = "n-1" } }, { driver = fake_driver })
            test.is_false(bad_ds.success)
            test.eq(bad_ds.error.code, "invalid_config")

            local ds_page = pull_core.pull("data_source_items", { cursor = nil, config = { connection_id = "n-1", data_source_id = "ds-99" } }, { driver = fake_driver })
            test.is_true(ds_page.success)
            test.is_false(ds_page.has_more)
            test.eq(ds_page.items[1].item_key, "notion:data_source:ds-99:row-1")
            test.eq(ds_page.items[1].payload.title, "Q2 Roadmap")
            test.eq(ds_page.items[1].payload.data_source_id, "ds-99")

            local rate_driver = {
                run = function()
                    return { success = false, error = "rate limited", status_code = 429, retry_after_ms = 3000 }, nil
                end,
            }
            local rate = pull_core.pull("pages", { cursor = nil, config = { connection_id = "n-1" } }, { driver = rate_driver })
            test.is_false(rate.success)
            test.eq(rate.error.code, "rate_limited")
            test.is_true(rate.error.retriable)
            test.eq(rate.error.retry_after_ms, 3000)
        end)

        test.it("ships canonical wippy.documentation.page guide", function()
            local doc = assert(registry.get(NS .. ".docs:guide"))
            test.eq(doc.meta.type, "wippy.documentation.page")
            test.eq(doc.data.path, "connectors/notion/guide.md")
            test.eq(doc.data.document_kind, "guide")
            test.eq(doc.data.status, "stable")
            test.is_true(type(doc.data.content) == "string" and #doc.data.content > 400)
        end)
    end)
end

return { run = test.run_cases(define_tests) }
