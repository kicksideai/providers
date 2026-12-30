-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local component = require("component")
local contract = require("contract")
local funcs = require("funcs")
local pull_core = require("pull_core")
local registry = require("registry")
local security = require("security")
local test = require("test")
local uuid = require("uuid")

local NS = "kickside.notion"

local function has_item(list: any, expected: string): boolean
    for _, item in ipairs(list or {}) do
        if item == expected then return true end
    end
    return false
end

local function scope(): any
    return assert(security.new_scope({ assert(security.policy("app:user")) }))
end

local function actor(prefix: string): any
    return assert(security.new_actor(prefix .. "-" .. uuid.v7(), {}))
end

local function assert_pull_page(page: any, label: string)
    test.is_true(type(page) == "table", label .. " must be table")
    if page.success == true then
        test.is_true(type(page.items) == "table", label .. ".items required")
        test.is_true(type(page.next_cursor) == "table", label .. ".next_cursor must be table")
        test.is_true(type(page.has_more) == "boolean", label .. ".has_more must be boolean")
        test.is_nil(page.error, label .. ".error must be absent on success")
        if page.has_more == true and #page.items == 0 then
            test.is_true(type(page.retry_after_ms) == "number" and page.retry_after_ms >= 0, label .. " empty page requires retry_after_ms")
        end
        for i, item in ipairs(page.items) do
            test.is_true(type(item.item_key) == "string" and item.item_key ~= "", label .. ".items[" .. i .. "].item_key")
            test.is_true(type(item.dedup_key) == "string" and item.dedup_key ~= "", label .. ".items[" .. i .. "].dedup_key")
            test.is_true(item.op == "upsert" or item.op == "delete", label .. ".items[" .. i .. "].op")
            if item.op == "upsert" then
                test.is_true(type(item.payload) == "table", label .. ".items[" .. i .. "].payload")
            end
        end
    else
        test.is_false(page.success, label .. ".success must be boolean")
        test.is_true(type(page.error) == "table", label .. ".error required")
        test.is_true(type(page.error.code) == "string" and page.error.code ~= "", label .. ".error.code")
        test.is_true(type(page.error.message) == "string", label .. ".error.message")
        test.is_true(type(page.error.retriable) == "boolean", label .. ".error.retriable")
        test.is_true(type(page.error.scope) == "string" and page.error.scope ~= "", label .. ".error.scope")
        test.is_nil(page.items, label .. ".items must be absent on failure")
        test.is_nil(page.next_cursor, label .. ".next_cursor must be absent on failure")
        test.is_nil(page.has_more, label .. ".has_more must be absent on failure")
    end
end

local function assert_keys_page(page: any, label: string)
    test.is_true(type(page) == "table" and page.success == true, label .. " keys success")
    test.is_true(type(page.keys) == "table", label .. ".keys")
    test.is_true(type(page.next_cursor) == "table", label .. ".next_cursor")
    test.is_true(type(page.has_more) == "boolean", label .. ".has_more")
    if page.has_more == true and #page.keys == 0 then
        test.is_true(type(page.retry_after_ms) == "number" and page.retry_after_ms >= 0, label .. " empty keys page requires retry_after_ms")
    end
    for i, k in ipairs(page.keys) do
        test.is_true(type(k.item_key) == "string" and k.item_key ~= "", label .. ".keys[" .. i .. "].item_key")
        test.is_true(type(k.dedup_key) == "string" and k.dedup_key ~= "", label .. ".keys[" .. i .. "].dedup_key")
    end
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

        test.it("enforces zero wildcards in allow policies and attaches egress deny policies to HTTP functions only (never module_access.includes)", function()
            local mod_access = assert(registry.get(NS .. ".security:module_access"))
            local includes = mod_access.meta and mod_access.meta.includes or {}
            test.is_false(has_item(includes, NS .. ".security:deny_private_http"))
            test.is_false(has_item(includes, NS .. ".security:deny_plain_http"))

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

        test.it("exposes typed kickside.notion:client contract bound on connection and validates runtime client handlers", function()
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

            -- Exercise runtime client contract validation & fail-closed behavior.
            local cdef = assert(contract.get(NS .. ":client"))
            local client = assert(cdef:with_actor(actor("notion-client")):with_scope(scope()):open(
                NS .. ".connection:connection", { component_id = uuid.v4() }
            ))
            local r1, err1 = client:run_read({})
            test.is_nil(r1)
            test.not_nil(err1)
            test.contains(tostring(err1), "action is required")

            local r2, err2 = client:run_write({})
            test.is_nil(r2)
            test.not_nil(err2)
            test.contains(tostring(err2), "action is required")

            -- Unknown component fails closed on search.
            local s_res, s_err = client:search({})
            test.is_true(s_err ~= nil or (type(s_res) == "table" and s_res.success == false))
        end)

        test.it("leaves cleanup off the pages source and refuses its published key listing", function()
            local port = assert(registry.get(NS .. ".source:pages"))
            test.is_nil(port.data.reconcile)
            local answer, err = funcs.call(NS .. ".source:pull_pages_keys", { config = {}, component_id = "c1", limit = 100 })
            test.is_nil(err)
            test.is_false(answer.success)
            test.eq(answer.error.code, "invalid_request")
            test.is_false(answer.error.retriable)
            test.is_nil(answer.keys)
        end)

        test.it("fails the row listing when the query is cut off at the result limit", function()
            local driver = {
                run = function()
                    return { success = true, has_more = false, data = {
                        object = "list",
                        results = { { object = "page", id = "row-10000", last_edited_time = "2026-04-01T08:00:00.000Z" } },
                        has_more = false,
                        request_status = { type = "incomplete", incomplete_reason = "query_result_limit_reached" },
                    } }, nil
                end,
            }
            local request = { config = { data_source_id = "ds-99" } }
            local keys = pull_core.pull_keys("data_source_items", request, { driver = driver })
            test.is_false(keys.success)
            test.eq(keys.error.code, "history_unavailable")
            test.is_false(keys.error.retriable)
            test.is_nil(keys.keys)
            local page = pull_core.pull("data_source_items", request, { driver = driver })
            test.is_true(page.success)
            test.eq(#page.items, 1)
        end)

        test.it("publishes pullable pages and data_source_items sources with watermark, versioned dedup_keys, ambient ctx precedence, empty-page retry_after_ms, and errors", function()
            for _, port_name in ipairs({ "pages", "data_source_items" }) do
                local port = assert(registry.get(NS .. ".source:" .. port_name), port_name)
                test.eq(port.meta.type, "kickside.automation.port", port_name)
                local binding = assert(registry.get(port.data.binding), port_name .. " binding")
                test.eq(binding.data.contracts[1].contract, "kickside.data:pullable", port_name)
            end
            local rows_port = assert(registry.get(NS .. ".source:data_source_items"))
            test.not_nil(registry.get(rows_port.data.reconcile.pull_keys), "data_source_items pull_keys")

            local round = 1
            local seen_cid: string? = nil
            local fake_driver = {
                run = function(action: string, params: any, cid: any, is_write: boolean)
                    seen_cid = tostring(cid or "")
                    test.is_false(is_write)
                    if action == "search" then
                        if round == 1 and params.start_cursor == nil then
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
                        elseif round == 1 and params.start_cursor == "cur-page-2" then
                            return {
                                success = true,
                                has_more = false,
                                data = {
                                    results = {
                                        {
                                            id = "p-3",
                                            object = "page",
                                            last_edited_time = "2026-04-01T08:00:00.000Z",
                                            archived = false,
                                            properties = {
                                                Name = { type = "title", title = { { plain_text = "Older Note" } } },
                                            },
                                        },
                                    },
                                },
                            }, nil
                        elseif round == 2 then
                            -- Round 2: p-1 edited to 11:00; p-same edited at exact same minute as since (10:00) MUST still emit (strict <);
                            -- p-3 at 08:00 (< 10:00) stops pagination cleanly.
                            return {
                                success = true,
                                has_more = true,
                                next_cursor = "cur-should-stop",
                                data = {
                                    results = {
                                        {
                                            id = "p-1",
                                            object = "page",
                                            url = "https://www.notion.so/p1",
                                            last_edited_time = "2026-04-01T11:00:00.000Z",
                                            archived = false,
                                            properties = {
                                                Name = { type = "title", title = { { plain_text = "Architecture Spec v2" } } },
                                            },
                                        },
                                        {
                                            id = "p-same-min",
                                            object = "page",
                                            url = "https://www.notion.so/p-same",
                                            last_edited_time = "2026-04-01T10:00:00.000Z",
                                            archived = false,
                                            properties = {
                                                Name = { type = "title", title = { { plain_text = "Edited Same Minute" } } },
                                            },
                                        },
                                        {
                                            id = "p-3",
                                            object = "page",
                                            last_edited_time = "2026-04-01T08:00:00.000Z",
                                            archived = false,
                                        },
                                    },
                                },
                            }, nil
                        else
                            -- Round 3: page containing only archived rows with has_more=true -> pull_keys returns 0 keys + retry_after_ms=0.
                            return {
                                success = true,
                                has_more = true,
                                next_cursor = "cur-page-next",
                                data = {
                                    results = {
                                        { id = "p-old", object = "page", archived = true, last_edited_time = "2026-04-01T07:00:00.000Z" },
                                    },
                                },
                            }, nil
                        end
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
                                        last_edited_time = round == 1 and "2026-04-02T08:00:00.000Z" or "2026-04-02T12:30:00.000Z",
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

            -- Ambient component_id wins over spoofed config.connection_id.
            local p1 = pull_core.pull("pages", { cursor = nil, config = { connection_id = "spoofed" }, limit = 25 },
                { driver = fake_driver, component_id = "trusted-notion" })
            assert_pull_page(p1, "notion_p1")
            test.eq(seen_cid, "trusted-notion")
            test.is_true(p1.has_more)
            test.eq(p1.next_cursor.start_cursor, "cur-page-2")
            test.eq(p1.next_cursor.pending_since, "2026-04-01T10:00:00.000Z")
            test.eq(p1.items[1].item_key, "notion:page:p-1")
            test.eq(p1.items[1].dedup_key, "notion:page:p-1:2026-04-01T10:00:00.000Z")
            test.eq(p1.items[2].item_key, "notion:page:p-2")
            test.eq(p1.items[2].op, "delete")
            test.eq(p1.items[2].dedup_key, "notion:page:p-2:delete:2026-04-01T09:00:00.000Z")

            local p2 = pull_core.pull("pages", { cursor = p1.next_cursor, config = {} },
                { driver = fake_driver, component_id = "trusted-notion" })
            assert_pull_page(p2, "notion_p2")
            test.is_false(p2.has_more)
            test.eq(p2.next_cursor.since, "2026-04-01T10:00:00.000Z")
            test.is_nil(p2.next_cursor.pending_since)

            -- Round 2: edited page emits distinct dedup_key, same-minute page (== since) is NOT skipped, and stops at < since.
            round = 2
            local p3 = pull_core.pull("pages", { cursor = p2.next_cursor, config = {} },
                { driver = fake_driver, component_id = "trusted-notion" })
            assert_pull_page(p3, "notion_p3_incremental")
            test.is_false(p3.has_more)
            test.eq(#p3.items, 2)
            test.eq(p3.items[1].item_key, p1.items[1].item_key)
            test.is_true(p3.items[1].dedup_key ~= p1.items[1].dedup_key, "edited Notion page must have distinct dedup_key")
            test.eq(p3.items[2].item_key, "notion:page:p-same-min")
            test.eq(p3.next_cursor.since, "2026-04-01T11:00:00.000Z")

            -- Data source items edit changes dedup_key too.
            round = 1
            local ds1 = pull_core.pull("data_source_items", { cursor = nil, config = { data_source_id = "ds-99" } }, { driver = fake_driver })
            assert_pull_page(ds1, "notion_ds1")
            round = 2
            local ds2 = pull_core.pull("data_source_items", { cursor = nil, config = { data_source_id = "ds-99" } }, { driver = fake_driver })
            assert_pull_page(ds2, "notion_ds2")
            test.eq(ds2.items[1].item_key, ds1.items[1].item_key)
            test.is_true(ds2.items[1].dedup_key ~= ds1.items[1].dedup_key, "edited data_source item must have distinct dedup_key")

            -- Round 3: pull_keys empty filtered page with has_more=true includes retry_after_ms=0.
            round = 3
            local archived_driver = {
                run = function()
                    return { success = true, has_more = true, next_cursor = "cur-next",
                        data = { results = { { id = "p-old", object = "page", archived = true } } } }, nil
                end,
            }
            local empty_keys = pull_core.pull_keys("data_source_items", { cursor = nil, config = { data_source_id = "ds-99" } }, { driver = archived_driver })
            assert_keys_page(empty_keys, "notion_empty_keys")
            test.is_true(empty_keys.has_more)
            test.eq(#empty_keys.keys, 0)
            test.eq(empty_keys.retry_after_ms, 0)

            -- Missing data_source_id returns invalid_config DataError.
            local bad_ds = pull_core.pull("data_source_items", { cursor = nil, config = {} }, { driver = fake_driver })
            assert_pull_page(bad_ds, "notion_bad_ds")
            test.is_false(bad_ds.success)
            test.eq(bad_ds.error.code, "invalid_config")

            -- Falsifying ambient ctx component_id precedence AND real kickside.data:pullable contract open.
            local svc = assert(component.get_service())
            local reg = svc:register({
                impl_id = NS .. ".connection:connection",
                meta = { class = "connection", provider = "notion", title = "Precedence Notion" },
                -- Empty api_key makes valid_cid resolve past access check and fail with invalid_config/missing token,
                -- whereas bogus_cid fails with permission_denied/not_found; distinct messages falsify precedence.
                private_context = { api_key = "" },
            })
            test.is_true(reg.success, tostring(reg.error))
            local valid_cid = reg.component_id
            local bogus_cid = uuid.v4()

            local pullable_def = assert(contract.get("kickside.data:pullable"))
            local owner_actor = assert(security.actor())

            -- Case 1: ambient valid_cid + spoofed bogus_cid in config -> resolves valid_cid (empty api_key -> OAuth contract open failure on connection binding, NOT "Select exactly one accessible").
            local valid_src = assert(pullable_def:with_actor(owner_actor):with_scope(scope()):open(
                NS .. ".source:pages_source", { component_id = valid_cid }
            ))
            local r_valid, err_valid = valid_src:pull({ cursor = nil, config = { connection_id = bogus_cid }, limit = 5 })
            test.is_nil(err_valid)
            assert_pull_page(r_valid, "notion_ambient_valid")
            test.is_false(r_valid.success)
            test.eq(r_valid.error.code, "invalid_config")
            test.contains(r_valid.error.message, "kickside.oauth:oauth_connection_contract")

            -- Case 2: ambient bogus_cid + valid_cid in config -> resolves bogus_cid -> invalid_config ("Select exactly one accessible notion connection", never falls back to valid_cid).
            local bogus_src = assert(pullable_def:with_actor(owner_actor):with_scope(scope()):open(
                NS .. ".source:pages_source", { component_id = bogus_cid }
            ))
            local r_bogus, err_bogus = bogus_src:pull({ cursor = nil, config = { connection_id = valid_cid }, limit = 5 })
            test.is_nil(err_bogus)
            assert_pull_page(r_bogus, "notion_ambient_bogus")
            test.is_false(r_bogus.success)
            test.eq(r_bogus.error.code, "invalid_config")
            test.contains(r_bogus.error.message, "Select exactly one accessible notion connection")

            svc:delete({ component_id = valid_cid })

            -- Rate-limit DataError conformance.
            local rate_driver = {
                run = function()
                    return { success = false, error = "rate limited", status_code = 429, retry_after_ms = 3000 }, nil
                end,
            }
            local rate = pull_core.pull("pages", { cursor = nil, config = {} }, { driver = rate_driver })
            assert_pull_page(rate, "notion_rate")
            test.is_false(rate.success)
            test.eq(rate.error.code, "rate_limited")
            test.is_true(rate.error.retriable)
            test.eq(rate.error.retry_after_ms, 3000)
        end)

        test.it("ships canonical wippy.documentation.page guide without GFM pipe tables", function()
            local doc = assert(registry.get(NS .. ".docs:guide"))
            test.eq(doc.meta.type, "wippy.documentation.page")
            test.eq(doc.data.path, "connectors/notion/guide.md")
            test.eq(doc.data.document_kind, "guide")
            test.eq(doc.data.status, "stable")
            test.is_true(type(doc.data.content) == "string" and #doc.data.content > 400)
            test.is_nil((doc.data.content :: string):find("\n|%-", 1, false), "guide must not contain GFM pipe tables")
        end)
    end)
end

return { run = test.run_cases(define_tests) }
