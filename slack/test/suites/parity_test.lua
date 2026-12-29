-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local pull_core = require("pull_core")
local registry = require("registry")
local test = require("test")

local NS = "kickside.slack"

local function has_item(list: any, expected: string): boolean
    for _, item in ipairs(list or {}) do
        if item == expected then return true end
    end
    return false
end

local function define_tests()
    test.describe("Slack parity: presets, traits, approval, egress, client contract, source, docs", function()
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

        test.it("declares approval gate on slack_write and egress deny policies on outbound HTTP entries", function()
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

        test.it("exposes typed kickside.slack:client contract bound on slack_connection", function()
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
        end)

        test.it("publishes pullable channel_messages source and handles forward cursors, edits, keys, and errors", function()
            local port = assert(registry.get(NS .. ".source:channel_messages"))
            test.eq(port.meta.type, "kickside.automation.port")
            local binding = assert(registry.get(port.data.binding))
            test.eq(binding.data.contracts[1].contract, "kickside.data:pullable")
            test.not_nil(registry.get(port.data.reconcile.pull_keys))

            local bad = pull_core.pull({ cursor = nil, config = {} }, {})
            test.is_false(bad.success)
            test.eq(bad.error.code, "invalid_config")

            local fake_tp = {
                connect = function() return { bot_token = "xoxb-test" }, nil end,
                conversation_history = function(_conn, channel_id, opts)
                    test.eq(channel_id, "C123")
                    if opts.oldest == "1700000002.000100" then
                        return { success = true, data = { messages = {} } }, nil
                    end
                    return {
                        success = true,
                        data = {
                            messages = {
                                { ts = "1700000002.000100", user = "U2", text = "second", edited = { ts = "1700000005.000000" } },
                                { ts = "1700000001.000100", user = "U1", text = "first" },
                            },
                        },
                    }, nil
                end,
            }

            local page = pull_core.pull({ cursor = nil, config = { connection_id = "c1", channel_id = "C123" }, limit = 20 }, { transport = fake_tp })
            test.is_true(page.success)
            test.is_false(page.has_more)
            test.eq(#page.items, 2)
            test.eq(page.items[1].item_key, "slack:message:C123:1700000001.000100")
            test.eq(page.items[2].item_key, "slack:message:C123:1700000002.000100")
            test.eq(page.items[2].source_version, "1700000005.000000")
            test.eq(page.next_cursor.oldest, "1700000002.000100")

            local keys = pull_core.pull_keys({ cursor = nil, config = { connection_id = "c1", channel_id = "C123" } }, { transport = fake_tp })
            test.is_true(keys.success)
            test.eq(#keys.keys, 2)
            test.eq(keys.keys[1].item_key, "slack:message:C123:1700000001.000100")

            local rate_tp = {
                connect = function() return { bot_token = "xoxb-test" }, nil end,
                conversation_history = function()
                    return { success = false, error = "ratelimited", status_code = 429 }, nil
                end,
            }
            local rate = pull_core.pull({ cursor = nil, config = { connection_id = "c1", channel_id = "C123" } }, { transport = rate_tp })
            test.is_false(rate.success)
            test.eq(rate.error.code, "rate_limited")
            test.is_true(rate.error.retriable)
        end)

        test.it("ships canonical wippy.documentation.page guide", function()
            local doc = assert(registry.get(NS .. ".docs:guide"))
            test.eq(doc.meta.type, "wippy.documentation.page")
            test.eq(doc.data.path, "connectors/slack/guide.md")
            test.eq(doc.data.document_kind, "guide")
            test.eq(doc.data.status, "stable")
            test.is_true(type(doc.data.content) == "string" and #doc.data.content > 400)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
