-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local funcs = require("funcs")
local json = require("json")
local pull_core = require("pull_core")
local registry = require("registry")
local security = require("security")
local test = require("test")
local uuid = require("uuid")

local NS = "kickside.microsoft"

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

local function mock_comp(token: string?)
    return {
        ACCESS = { READ = 1, WRITE = 2 },
        query = function()
            return { { component_id = "ms-src-1", meta = { provider = "microsoft", class = "connection" } } }
        end,
        get_runtime_context = function(id: string, _mask: integer)
            if not token then return nil, "denied" end
            return { component_id = id, access_token = token }, nil
        end,
    }
end

local function define_tests()
    test.describe("Microsoft 365 parity: presets, domain traits, egress, client contract, sources, docs", function()
        test.it("ships all 5 MCP presets with meta.title, meta.comment, and valid meta.tool_ids", function()
            local expected_presets = {
                { id = NS .. ".mcp:reader", tools = { NS .. ".traits:read_tool" } },
                { id = NS .. ".mcp:operator", tools = { NS .. ".traits:read_tool", NS .. ".traits:write_tool" } },
                { id = NS .. ".mcp:mail_reader", tools = { NS .. ".traits:mail_read_tool" } },
                { id = NS .. ".mcp:calendar_reader", tools = { NS .. ".traits:calendar_read_tool" } },
                { id = NS .. ".mcp:files_reader", tools = { NS .. ".traits:files_read_tool" } },
            }
            for _, spec in ipairs(expected_presets) do
                local preset = assert(registry.get(spec.id), "missing preset " .. spec.id)
                test.eq(preset.meta.type, "mcp.preset", spec.id)
                test.is_true(type(preset.meta.title) == "string" and preset.meta.title ~= "", spec.id .. " title")
                test.is_true(type(preset.meta.comment) == "string" and preset.meta.comment ~= "", spec.id .. " comment")
                local tids = preset.meta.tool_ids
                test.is_true(type(tids) == "table" and #tids == #spec.tools, spec.id .. " tool_ids count")
                for i, tid in ipairs(spec.tools) do
                    test.eq(tids[i], tid, spec.id .. " tool_id[" .. tostring(i) .. "]")
                    local tool_entry = assert(registry.get(tid), "missing tool " .. tid)
                    test.eq(tool_entry.meta.type, "tool", tid)
                end
            end
        end)

        test.it("ships role-tiered and domain-scoped agent traits with tabler icons and zero missing tools", function()
            for _, name in ipairs({ "reader", "operator", "manager", "mail_reader", "calendar_reader", "files_reader" }) do
                local trait = assert(registry.get(NS .. ".traits:" .. name), name)
                test.eq(trait.meta.type, "agent.trait", name)
                test.is_true(trait.meta.public, name)
                test.eq(trait.meta.provider, "microsoft", name)
                test.eq(trait.meta.web_component, "kickside-connection-trait-picker", name)
                test.is_true(type(trait.meta.icon) == "string" and trait.meta.icon:sub(1, 7) == "tabler:", name)
                test.is_true(type(trait.data.prompt) == "string" and #trait.data.prompt > 20, name)
                test.is_true(type(trait.data.tools) == "table" and #trait.data.tools > 0, name)
                for _, tid in ipairs(trait.data.tools) do
                    test.not_nil(registry.get(tid), name .. " -> " .. tostring(tid))
                end
            end
        end)

        test.it("enforces domain action allowlists before resolving credentials on domain read tools", function()
            local user = actor("ms-domain")
            local call = function(tool_id: string, action: string)
                return funcs.new():with_actor(user):with_scope(scope()):call(tool_id, { action = action, params = {} })
            end

            -- Mail reader rejects calendar, files, and write actions.
            local m_cal, err1 = call(NS .. ".traits:mail_read_tool", "list_events")
            test.is_nil(err1)
            test.is_false(m_cal.success)
            test.contains(m_cal.error, "not permitted")

            local m_write, err2 = call(NS .. ".traits:mail_read_tool", "send_mail")
            test.is_nil(err2)
            test.is_false(m_write.success)
            test.contains(m_write.error, "not permitted")

            -- Calendar reader rejects mail & files.
            local c_mail, err3 = call(NS .. ".traits:calendar_read_tool", "list_messages")
            test.is_nil(err3)
            test.is_false(c_mail.success)
            test.contains(c_mail.error, "not permitted")

            -- Files reader rejects mail & calendar.
            local f_cal, err4 = call(NS .. ".traits:files_read_tool", "list_calendars")
            test.is_nil(err4)
            test.is_false(f_cal.success)
            test.contains(f_cal.error, "not permitted")
        end)

        test.it("attaches deny_private_http and deny_plain_http to every outbound HTTP function", function()
            local http_fns = {
                NS .. ".traits:read_tool",
                NS .. ".traits:write_tool",
                NS .. ".traits:mail_read_tool",
                NS .. ".traits:calendar_read_tool",
                NS .. ".traits:files_read_tool",
                NS .. ".connection:test_connection",
                NS .. ".connection:discover_resources",
                NS .. ".connection:client_run_read",
                NS .. ".connection:client_run_write",
                NS .. ".connection:client_send_mail",
                NS .. ".mailbox:describe",
                NS .. ".mailbox:list_folders",
                NS .. ".mailbox:search",
                NS .. ".mailbox:get_messages",
                NS .. ".mailbox:get_thread",
                NS .. ".mailbox:get_attachment",
                NS .. ".mailbox:changes",
                NS .. ".source:pull_messages",
                NS .. ".source:pull_messages_keys",
                NS .. ".source:pull_events",
                NS .. ".source:pull_events_keys",
                NS .. ".source:pull_drive_items",
                NS .. ".source:pull_drive_items_keys",
            }
            for _, fn_id in ipairs(http_fns) do
                local entry = assert(registry.get(fn_id), "missing " .. fn_id)
                local policies = entry.data and entry.data.security and entry.data.security.policies or {}
                test.is_true(has_item(policies, NS .. ".security:deny_private_http"), fn_id .. " missing deny_private_http")
                test.is_true(has_item(policies, NS .. ".security:deny_plain_http"), fn_id .. " missing deny_plain_http")
            end
        end)

        test.it("exposes typed kickside.microsoft:client contract bound on connection", function()
            local def = assert(registry.get(NS .. ":client"))
            test.eq(def.kind, "contract.definition")
            local binding = assert(registry.get(NS .. ".connection:connection"))
            local bound_client = false
            for _, c in ipairs(binding.data.contracts or {}) do
                if c.contract == NS .. ":client" then
                    bound_client = true
                    test.eq(c.methods.get_profile, NS .. ".connection:client_get_profile")
                    test.eq(c.methods.send_mail, NS .. ".connection:client_send_mail")
                    test.eq(c.methods.run_read, NS .. ".connection:client_run_read")
                    test.eq(c.methods.run_write, NS .. ".connection:client_run_write")
                end
            end
            test.is_true(bound_client, "connection binding must implement kickside.microsoft:client")
        end)

        test.it("publishes pullable Automation Sources and handles delta sync, tombstones, pagination, keys, and errors", function()
            for _, port_name in ipairs({ "messages", "events", "drive_items" }) do
                local port = assert(registry.get(NS .. ".source:" .. port_name), port_name)
                test.eq(port.meta.type, "kickside.automation.port", port_name)
                local binding = assert(registry.get(port.data.binding), port_name .. " binding")
                test.eq(binding.data.contracts[1].contract, "kickside.data:pullable", port_name)
                test.not_nil(registry.get(port.data.reconcile.pull_keys), port_name .. " pull_keys")
            end

            -- Delta mail sync: upsert + @removed tombstone + nextLink pagination.
            local deps = {
                component = mock_comp("ms-tok-src"),
                http = {
                    request = function(_method, url)
                        if url:find("/messages/delta", 1, true) then
                            return {
                                status_code = 200,
                                body = json.encode({
                                    value = {
                                        {
                                            id = "m1",
                                            subject = "Quarterly Update",
                                            bodyPreview = "Summary",
                                            receivedDateTime = "2026-04-01T10:00:00Z",
                                            from = { emailAddress = { address = "ada@contoso.com", name = "Ada" } },
                                            isRead = false,
                                        },
                                        {
                                            id = "m2",
                                            ["@removed"] = { reason = "deleted" },
                                        },
                                    },
                                    ["@odata.deltaLink"] = "https://graph.microsoft.com/v1.0/me/mailFolders/inbox/messages/delta?$deltatoken=tok1",
                                }),
                            }
                        end
                        if url:find("/me/events", 1, true) then
                            return {
                                status_code = 200,
                                body = json.encode({
                                    value = {
                                        { id = "ev1", subject = "Design Review", start = { dateTime = "2026-04-02T15:00:00", timeZone = "UTC" }, ["end"] = { dateTime = "2026-04-02T16:00:00", timeZone = "UTC" } },
                                    },
                                    ["@odata.nextLink"] = "https://graph.microsoft.com/v1.0/me/events?$skip=1",
                                }),
                            }
                        end
                        if url:find("/me/drive/root/children", 1, true) then
                            return {
                                status_code = 200,
                                body = json.encode({
                                    value = {
                                        { id = "f1", name = "Specs.pdf", size = 2048, lastModifiedDateTime = "2026-04-01T12:00:00Z", file = { mimeType = "application/pdf" } },
                                    },
                                }),
                            }
                        end
                        return { status_code = 404, body = json.encode({ error = { code = "ItemNotFound", message = "not found" } }) }
                    end,
                },
            }

            local msg_page = pull_core.pull("messages", { cursor = nil, config = { connection_id = "ms-src-1" }, limit = 20 }, deps)
            test.is_true(msg_page.success)
            test.is_false(msg_page.has_more)
            test.eq(#msg_page.items, 2)
            test.eq(msg_page.items[1].item_key, "microsoft:message:m1")
            test.eq(msg_page.items[1].op, "upsert")
            test.eq(msg_page.items[1].payload.from_address, "ada@contoso.com")
            test.eq(msg_page.items[2].item_key, "microsoft:message:m2")
            test.eq(msg_page.items[2].op, "delete")
            test.contains(tostring(msg_page.next_cursor.url), "deltatoken=tok1")

            local msg_keys = pull_core.pull_keys("messages", { cursor = nil, config = { connection_id = "ms-src-1" } }, deps)
            test.is_true(msg_keys.success)
            test.eq(#msg_keys.keys, 1)
            test.eq(msg_keys.keys[1].item_key, "microsoft:message:m1")

            local ev_page = pull_core.pull("events", { cursor = nil, config = { connection_id = "ms-src-1" } }, deps)
            test.is_true(ev_page.success)
            test.is_true(ev_page.has_more)
            test.eq(ev_page.items[1].item_key, "microsoft:event:ev1")
            test.eq(ev_page.next_cursor.url, "https://graph.microsoft.com/v1.0/me/events?$skip=1")

            local drv_page = pull_core.pull("drive_items", { cursor = nil, config = { connection_id = "ms-src-1" } }, deps)
            test.is_true(drv_page.success)
            test.is_false(drv_page.has_more)
            test.eq(drv_page.items[1].item_key, "microsoft:drive_item:f1")
            test.eq(drv_page.items[1].payload.mime_type, "application/pdf")

            -- Structured DataError on 429 rate limit.
            local rate_deps = {
                component = mock_comp("ms-tok-src"),
                http = {
                    request = function()
                        return {
                            status_code = 429,
                            headers = { ["Retry-After"] = "5" },
                            body = json.encode({ error = { code = "TooManyRequests", message = "slow down" } }),
                        }
                    end,
                },
            }
            local rate_res = pull_core.pull("events", { cursor = nil, config = { connection_id = "ms-src-1" } }, rate_deps)
            test.is_false(rate_res.success)
            test.eq(rate_res.error.code, "rate_limited")
            test.is_true(rate_res.error.retriable)
            test.eq(rate_res.error.retry_after_ms, 5000)
        end)

        test.it("ships canonical wippy.documentation.page guide", function()
            local doc = assert(registry.get(NS .. ".docs:guide"))
            test.eq(doc.meta.type, "wippy.documentation.page")
            test.eq(doc.data.path, "connectors/microsoft/guide.md")
            test.eq(doc.data.document_kind, "guide")
            test.eq(doc.data.status, "stable")
            test.is_true(type(doc.data.title) == "string" and doc.data.title ~= "")
            test.is_true(type(doc.data.content) == "string" and #doc.data.content > 500)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
