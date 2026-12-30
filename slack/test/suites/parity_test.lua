-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local api = require("api")
local component = require("component")
local contract = require("contract")
local funcs = require("funcs")
local pull_core = require("pull_core")
local registry = require("registry")
local security = require("security")
local test = require("test")
local uuid = require("uuid")

local NS = "kickside.slack"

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
    test.describe("Slack parity: presets, traits, approval, egress, zero-wildcard policies, client contract, source, docs", function()
        test.it("ships preset.reader and preset.operator with meta.title, meta.comment, and valid meta.tool_ids", function()
            local expected = {
                { id = NS .. ".traits:preset.reader", tools = { NS .. ".traits:slack_get" } },
                { id = NS .. ".traits:preset.operator", tools = { NS .. ".traits:slack_get", NS .. ".traits:slack_write" } },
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

        test.it("enforces zero wildcards in allow policies, approval gate on slack_write, and egress deny policies on HTTP entries", function()
            for _, pol_id in ipairs({
                NS .. ".security:module_access",
                NS .. ".security:module_runtime",
                NS .. ".security:secret_context_dispatch",
                NS .. ".security:secret_context_read",
                NS .. ".security:secret_private_dispatch",
                NS .. ".security:secret_list_dispatch",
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

            local mod_access = assert(registry.get(NS .. ".security:module_access"))
            local includes = mod_access.meta and mod_access.meta.includes or {}
            test.is_false(has_item(includes, NS .. ".security:deny_private_http"))
            test.is_false(has_item(includes, NS .. ".security:deny_plain_http"))

            local read_tool = assert(registry.get(NS .. ".traits:slack_get"))
            local write_tool = assert(registry.get(NS .. ".traits:slack_write"))
            test.is_true(read_tool.meta.public)
            test.is_true(write_tool.meta.public)
            test.is_true(type(write_tool.meta.approval) == "table" and write_tool.meta.approval.required == true and write_tool.meta.approval.approve_all == true)

            local http_entries = {
                NS .. ".traits:slack_get",
                NS .. ".traits:slack_write",
                NS .. ".connection:get_status",
                NS .. ".connection:test_connection",
                NS .. ".connection:discover_resources",
                NS .. ".connection:send_reply",
                NS .. ".connection:update_reply",
                NS .. ".connection:client_list_channels",
                NS .. ".connection:client_post_message",
                NS .. ".inbound:normalize_message",
                NS .. ".inbound:receive_message",
                NS .. ".inbound:receive_channel_message",
                NS .. ".socket:worker",
                NS .. ".source:pull_messages",
                NS .. ".source:pull_keys",
            }
            for _, id in ipairs(http_entries) do
                local entry = assert(registry.get(id), "missing " .. id)
                local policies = entry.data and entry.data.security and entry.data.security.policies or {}
                test.is_true(has_item(policies, NS .. ".security:deny_private_http"), id .. " missing deny_private_http")
                test.is_true(has_item(policies, NS .. ".security:deny_plain_http"), id .. " missing deny_plain_http")
            end
        end)

        test.it("exposes typed kickside.slack:client contract and validates runtime client handlers", function()
            local def = assert(registry.get(NS .. ":client"))
            test.eq(def.kind, "contract.definition")
            local binding = assert(registry.get(NS .. ".connection:slack_connection"))
            local has_client = false
            for _, c in ipairs(binding.data.contracts or {}) do
                if c.contract == NS .. ":client" then
                    has_client = true
                    test.eq(c.methods.list_channels, NS .. ".connection:client_list_channels")
                    test.eq(c.methods.post_message, NS .. ".connection:client_post_message")
                    test.eq(c.methods.add_reaction, NS .. ".connection:client_add_reaction")
                end
            end
            test.is_true(has_client, "slack_connection must bind kickside.slack:client")

            -- Exercise runtime client contract validation & empty-string content fallback.
            local cdef = assert(contract.get(NS .. ":client"))
            local client = assert(cdef:with_actor(actor("slack-client")):with_scope(scope()):open(
                NS .. ".connection:slack_connection", { component_id = uuid.v4() }
            ))
            local bad_chan = client:get_channel({})
            test.is_false(bad_chan.success)
            test.contains(bad_chan.error, "channel_id is required")

            local bad_msg = client:get_message({ channel_id = "C1" })
            test.is_false(bad_msg.success)
            test.contains(bad_msg.error, "message_ts")

            -- Empty string content falls back to text, then reaches transport (which fails closed on unknown component_id).
            local post_res, post_err = client:post_message({ channel_id = "C1", content = "", text = "fallback body" })
            test.is_true(post_err ~= nil or (type(post_res) == "table" and post_res.success == false and not tostring(post_res.error):find("content are required", 1, true)))

            local bad_react = client:add_reaction({ channel_id = "C1", message_ts = "1.0" })
            test.is_false(bad_react.success)
            test.contains(bad_react.error, "emoji")

            -- api.conversation_message on thread replies matches the reply ts (not parent!) even when Slack returns [parent, reply].
            local prev_http = api._http
            local seen_url: string? = nil
            local seen_body: string? = nil
            api._http = {
                request = function(_method, url, opts)
                    seen_url = url
                    seen_body = opts.body
                    return {
                        status_code = 200,
                        body = '{"ok":true,"messages":[{"ts":"1700000100.000100","text":"parent"},{"ts":"1700000200.000200","thread_ts":"1700000100.000100","text":"the reply"}]}',
                    }, nil
                end,
            }
            local rep_res, rep_err = api.conversation_message({ bot_token = "xoxb-test" }, "C1", "1700000200.000200", "1700000100.000100")
            api._http = prev_http
            test.is_nil(rep_err)
            test.is_true(rep_res.success)
            test.contains(tostring(seen_url), "conversations.replies")
            test.is_nil(tostring(seen_body):find("limit=1&", 1, true), "must not pass limit=1 to conversations.replies")
            test.eq(#rep_res.data.messages, 1)
            test.eq(rep_res.data.messages[1].ts, "1700000200.000200")
            test.eq(rep_res.data.messages[1].text, "the reply")

            -- When 10-page thread scan cap is exhausted while next_cursor remains non-empty, return thread_scan_limit_exceeded.
            local prev_http2 = api._http
            local pages_hit = 0
            api._http = {
                request = function()
                    pages_hit = pages_hit + 1
                    return {
                        status_code = 200,
                        body = '{"ok":true,"messages":[{"ts":"1700000100.000100","text":"parent"}],"response_metadata":{"next_cursor":"more-' .. tostring(pages_hit) .. '"}}',
                    }, nil
                end,
            }
            local cap_res, cap_err = api.conversation_message({ bot_token = "xoxb-test" }, "C1", "1700009999.000999", "1700000100.000100")
            api._http = prev_http2
            test.is_nil(cap_err)
            test.is_false(cap_res.success)
            test.eq(cap_res.error, "thread_scan_limit_exceeded")
            test.eq(pages_hit, 10)
        end)

        test.it("fails the key listing when the workspace plan hides older messages", function()
            local tp = {
                connect = function() return { bot_token = "xoxb-test" }, nil end,
                conversation_history = function()
                    return {
                        success = true,
                        data = {
                            ok = true,
                            is_limited = true,
                            has_more = false,
                            messages = { { type = "message", user = "U1", text = "newest", ts = "1700000300.000100" } },
                        },
                    }, nil
                end,
            }
            local request = { cursor = nil, config = { channel_id = "C123" } }
            local keys = pull_core.pull_keys(request, { transport = tp })
            test.is_false(keys.success)
            test.eq(keys.error.code, "history_unavailable")
            test.is_false(keys.error.retriable)
            test.is_nil(keys.keys)
            local page = pull_core.pull(request, { transport = tp })
            test.is_true(page.success)
            test.eq(#page.items, 1)
        end)

        test.it("handles multi-page descending conversations.history, empty final page, edited dedup_key, ambient component_id precedence, keys, and errors", function()
            local port = assert(registry.get(NS .. ".source:channel_messages"))
            test.eq(port.meta.type, "kickside.automation.port")
            local binding = assert(registry.get(port.data.binding))
            test.eq(binding.data.contracts[1].contract, "kickside.data:pullable")
            local pk_entry, pk_err = registry.get(port.data.reconcile.pull_keys)
            test.is_nil(pk_err)
            test.not_nil(pk_entry, "channel_messages pull_keys")

            local bad = pull_core.pull({ cursor = nil, config = {} }, {})
            assert_pull_page(bad, "missing_channel_id")
            test.is_false(bad.success)
            test.eq(bad.error.code, "invalid_config")

            -- 3-page descending pagination: Page 1 has newest (ts=300,250), Page 2 has older (ts=200,150),
            -- Page 3 is an empty final page -> promoted oldest MUST stay 300 (never rewound to 200 or dropped!).
            local pages_by_cursor: { [string]: any } = {
                [""] = {
                    messages = {
                        { ts = "1700000300.000100", user = "U3", text = "newest" },
                        { ts = "1700000250.000100", user = "U2", text = "mid-high" },
                    },
                    response_metadata = { next_cursor = "page-2" },
                },
                ["page-2"] = {
                    messages = {
                        { ts = "1700000200.000100", user = "U2", text = "mid-low" },
                        { ts = "1700000150.000100", user = "U1", text = "oldest-new" },
                    },
                    response_metadata = { next_cursor = "page-3" },
                },
                ["page-3"] = {
                    messages = {},
                    response_metadata = { next_cursor = "" },
                },
            }
            local seen_cid: string? = nil
            local multi_tp = {
                connect = function(cid: any)
                    seen_cid = tostring(cid or "")
                    return { bot_token = "xoxb-test" }, nil
                end,
                conversation_history = function(_conn, _channel_id, opts)
                    local key = tostring(opts.cursor or "")
                    return { success = true, data = pages_by_cursor[key] or { messages = {} } }, nil
                end,
            }

            -- Ambient component_id wins over spoofed config.connection_id.
            local p1 = pull_core.pull({ cursor = nil, config = { connection_id = "spoofed", channel_id = "C123" }, limit = 2 },
                { transport = multi_tp, component_id = "trusted-conn" })
            assert_pull_page(p1, "slack_p1")
            test.eq(seen_cid, "trusted-conn")
            test.is_true(p1.has_more)
            test.eq(p1.next_cursor.api_cursor, "page-2")
            test.eq(p1.next_cursor.pending_oldest, "1700000300.000100")

            local p2 = pull_core.pull({ cursor = p1.next_cursor, config = { channel_id = "C123" }, limit = 2 },
                { transport = multi_tp, component_id = "trusted-conn" })
            assert_pull_page(p2, "slack_p2")
            test.is_true(p2.has_more)
            test.eq(p2.next_cursor.api_cursor, "page-3")
            test.eq(p2.next_cursor.pending_oldest, "1700000300.000100")

            local p3 = pull_core.pull({ cursor = p2.next_cursor, config = { channel_id = "C123" }, limit = 2 },
                { transport = multi_tp, component_id = "trusted-conn" })
            assert_pull_page(p3, "slack_p3_empty_final")
            test.is_false(p3.has_more)
            test.eq(#p3.items, 0)
            test.eq(p3.next_cursor.oldest, "1700000300.000100")
            test.is_nil(p3.next_cursor.pending_oldest)
            test.is_nil(p3.next_cursor.api_cursor)

            -- Edited message emits same item_key but distinct dedup_key.
            local edit_tp = {
                connect = function() return { bot_token = "xoxb-test" }, nil end,
                conversation_history = function(_conn, _ch, _opts)
                    return {
                        success = true,
                        data = {
                            messages = {
                                { ts = "1700000300.000100", user = "U3", text = "newest (edited)", edited = { ts = "1700000399.000000" } },
                            },
                        },
                    }, nil
                end,
            }
            local edited_page = pull_core.pull({ cursor = nil, config = { channel_id = "C123" } }, { transport = edit_tp })
            assert_pull_page(edited_page, "slack_edited")
            test.eq(edited_page.items[1].item_key, p1.items[2].item_key)
            test.is_true(edited_page.items[1].dedup_key ~= p1.items[2].dedup_key, "edited Slack message must have distinct dedup_key")
            test.eq(edited_page.items[1].dedup_key, "slack:message:C123:1700000300.000100:1700000399.000000")

            -- pull_keys conformance + empty intermediate page with has_more=true returns retry_after_ms=0.
            local keys = pull_core.pull_keys({ cursor = nil, config = { channel_id = "C123" } }, { transport = multi_tp, component_id = "trusted-conn" })
            assert_keys_page(keys, "slack_keys")
            test.eq(#keys.keys, 2)
            test.is_true(keys.has_more)

            local empty_mid_tp = {
                connect = function() return { bot_token = "xoxb-test" }, nil end,
                conversation_history = function()
                    return { success = true, data = { messages = {}, response_metadata = { next_cursor = "next-1" } } }, nil
                end,
            }
            local empty_mid = pull_core.pull({ cursor = nil, config = { channel_id = "C123" } }, { transport = empty_mid_tp })
            assert_pull_page(empty_mid, "slack_empty_mid")
            test.eq(empty_mid.retry_after_ms, 0)
            local empty_mid_keys = pull_core.pull_keys({ cursor = nil, config = { channel_id = "C123" } }, { transport = empty_mid_tp })
            assert_keys_page(empty_mid_keys, "slack_empty_mid_keys")
            test.eq(empty_mid_keys.retry_after_ms, 0)

            -- ts_lt fractional comparison pads right ("1.2" > "1.10").
            test.is_true(pull_core.ts_lt("1700000000.10", "1700000000.2"))
            test.is_false(pull_core.ts_lt("1700000000.2", "1700000000.10"))

            -- Falsifying ambient ctx component_id precedence AND real kickside.data:pullable contract open.
            -- Register valid_cid with blank bot_token so resolving valid_cid passes component access control and fails with
            -- "missing bot_token" (provider_unavailable), whereas bogus_cid fails with permission_denied.
            local owner = actor("slack-ctx-owner")
            local comp_svc = assert(contract.get("kickside.component:component_service"):with_actor(owner):with_scope(scope()):open())
            local reg = comp_svc:register({
                impl_id = NS .. ".connection:slack_connection",
                meta = { class = "connection", provider = "slack", title = "Precedence Slack" },
                private_context = { bot_token = "", app_token = "" },
            })
            test.is_true(reg.success, tostring(reg.error))
            local valid_cid = reg.component_id
            local bogus_cid = uuid.v4()

            local pullable_def = assert(contract.get("kickside.data:pullable"))

            -- Case A: ambient component_id is bogus_cid, config.connection_id is valid_cid -> ambient MUST win (permission_denied).
            local bogus_src = assert(pullable_def:with_actor(owner):with_scope(scope()):open(
                NS .. ".source:messages_source", { component_id = bogus_cid }
            ))
            local amb_bogus, amb_bogus_err = bogus_src:pull({ cursor = nil, config = { connection_id = valid_cid, channel_id = "C123" }, limit = 5 })
            test.is_nil(amb_bogus_err)
            assert_pull_page(amb_bogus, "slack_ambient_bogus")
            test.is_false(amb_bogus.success)
            test.eq(amb_bogus.error.code, "permission_denied")

            -- Case B: ambient component_id is valid_cid, config.connection_id is bogus_cid -> ambient MUST win (reaches valid_cid's missing bot_token, NOT permission_denied).
            local valid_src = assert(pullable_def:with_actor(owner):with_scope(scope()):open(
                NS .. ".source:messages_source", { component_id = valid_cid }
            ))
            local amb_valid, amb_valid_err = valid_src:pull({ cursor = nil, config = { connection_id = bogus_cid, channel_id = "C123" }, limit = 5 })
            test.is_nil(amb_valid_err)
            assert_pull_page(amb_valid, "slack_ambient_valid_vs_bogus_cfg")
            test.is_false(amb_valid.success)
            test.eq(amb_valid.error.code, "provider_unavailable")
            test.contains(amb_valid.error.message, "bot_token")

            comp_svc:delete({ component_id = valid_cid })

            -- Rate-limit DataError conformance.
            local rate_tp = {
                connect = function() return { bot_token = "xoxb-test" }, nil end,
                conversation_history = function()
                    return { success = false, error = "ratelimited", status_code = 429 }, nil
                end,
            }
            local rate = pull_core.pull({ cursor = nil, config = { channel_id = "C123" } }, { transport = rate_tp })
            assert_pull_page(rate, "slack_rate")
            test.is_false(rate.success)
            test.eq(rate.error.code, "rate_limited")
            test.is_true(rate.error.retriable)
        end)

        test.it("ships canonical wippy.documentation.page guide without GFM pipe tables", function()
            local doc = assert(registry.get(NS .. ".docs:guide"))
            test.eq(doc.meta.type, "wippy.documentation.page")
            test.eq(doc.data.path, "connectors/slack/guide.md")
            test.eq(doc.data.document_kind, "guide")
            test.eq(doc.data.status, "stable")
            test.is_true(type(doc.data.content) == "string" and #doc.data.content > 400)
            test.is_nil((doc.data.content :: string):find("\n|%-", 1, false), "guide must not contain GFM pipe tables")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
