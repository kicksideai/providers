-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local component = require("component")
local contract = require("contract")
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

local function mock_comp(token: string?, expected_id: string?)
    return {
        ACCESS = { READ = 1, WRITE = 2 },
        query = function()
            return { { component_id = expected_id or "ms-src-1", meta = { provider = "microsoft", class = "connection" } } }
        end,
        get_runtime_context = function(id: string, _mask: integer)
            if expected_id then test.eq(id, expected_id) end
            if not token then return nil, "denied" end
            return { component_id = id, access_token = token }, nil
        end,
    }
end

local function assert_pull_page(page: any, label: string)
    test.is_true(type(page) == "table", label .. " must be table")
    if page.success == true then
        test.is_true(type(page.items) == "table", label .. ".items required")
        test.is_true(type(page.next_cursor) == "table", label .. ".next_cursor must be table")
        test.is_true(type(page.has_more) == "boolean", label .. ".has_more must be boolean")
        test.is_nil(page.error, label .. ".error must be absent on success")
        if page.has_more == true and #page.items == 0 then
            test.is_true(type(page.retry_after_ms) == "number" and page.retry_after_ms >= 0, label .. " empty page with has_more requires retry_after_ms")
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
        test.is_true(type(page.retry_after_ms) == "number" and page.retry_after_ms >= 0, label .. " empty keys page with has_more requires retry_after_ms")
    end
    for i, k in ipairs(page.keys) do
        test.is_true(type(k.item_key) == "string" and k.item_key ~= "", label .. ".keys[" .. i .. "].item_key")
        test.is_true(type(k.dedup_key) == "string" and k.dedup_key ~= "", label .. ".keys[" .. i .. "].dedup_key")
    end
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

            local m_cal, err1 = call(NS .. ".traits:mail_read_tool", "list_events")
            test.is_nil(err1)
            test.is_false(m_cal.success)
            test.contains(m_cal.error, "not permitted")

            local m_write, err2 = call(NS .. ".traits:mail_read_tool", "send_mail")
            test.is_nil(err2)
            test.is_false(m_write.success)
            test.contains(m_write.error, "not permitted")

            local c_mail, err3 = call(NS .. ".traits:calendar_read_tool", "list_messages")
            test.is_nil(err3)
            test.is_false(c_mail.success)
            test.contains(c_mail.error, "not permitted")

            local f_cal, err4 = call(NS .. ".traits:files_read_tool", "list_calendars")
            test.is_nil(err4)
            test.is_false(f_cal.success)
            test.contains(f_cal.error, "not permitted")
        end)

        test.it("attaches deny_private_http and deny_plain_http to outbound HTTP functions only (never module_access.includes)", function()
            local mod_access = assert(registry.get(NS .. ".security:module_access"))
            local includes = mod_access.meta and mod_access.meta.includes or {}
            test.is_false(has_item(includes, NS .. ".security:deny_private_http"))
            test.is_false(has_item(includes, NS .. ".security:deny_plain_http"))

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

        test.it("exposes typed kickside.microsoft:client contract bound on connection and validates runtime client handlers", function()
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

            -- Exercise runtime client contract open & input validation / access failure.
            local user = actor("ms-client")
            local cdef = assert(contract.get(NS .. ":client"))
            local client = assert(cdef:with_actor(user):with_scope(scope()):open(NS .. ".connection:connection", { component_id = uuid.v4() }))
            local bad_read, bad_read_err = client:run_read({})
            test.is_nil(bad_read)
            test.not_nil(bad_read_err)
            test.contains(tostring(bad_read_err), "action is required")

            local bad_write, bad_write_err = client:run_write({})
            test.is_nil(bad_write)
            test.not_nil(bad_write_err)
            test.contains(tostring(bad_write_err), "action is required")

            -- Unknown component fails closed with permission denied / error rather than leaking anything.
            local prof, prof_err = client:get_profile({})
            test.is_nil(prof)
            test.not_nil(prof_err)
        end)

        test.it("enforces ambient ctx component_id precedence (falsifying) and opens kickside.data:pullable contract", function()
            local svc = assert(component.get_service())
            local reg = svc:register({
                impl_id = NS .. ".connection:connection",
                meta = { class = { "connection" }, provider = "microsoft", title = "Precedence M365" },
                -- Empty access_token makes valid_cid resolve past component access check and fail with auth_expired (needs_reauth),
                -- whereas bogus_cid fails with permission_denied (denied_by_provider). Distinct error codes falsify precedence!
                private_context = { access_token = "" },
            })
            test.is_true(reg.success, tostring(reg.error))
            local valid_cid = reg.component_id
            local bogus_cid = uuid.v4()

            local pullable_def = assert(contract.get("kickside.data:pullable"))
            local owner_actor = assert(security.actor())

            -- Case 1: ambient component_id is valid_cid, config.connection_id is bogus_cid -> resolves valid_cid -> auth_expired (not permission_denied).
            local valid_src = assert(pullable_def:with_actor(owner_actor):with_scope(scope()):open(
                NS .. ".source:events_source", { component_id = valid_cid }
            ))
            local r_valid, err_valid = valid_src:pull({ cursor = nil, config = { connection_id = bogus_cid }, limit = 5 })
            test.is_nil(err_valid)
            assert_pull_page(r_valid, "ms_ambient_valid_vs_bogus_cfg")
            test.is_false(r_valid.success)
            test.eq(r_valid.error.code, "auth_expired")

            -- Case 2: ambient component_id is bogus_cid, config.connection_id is valid_cid -> resolves bogus_cid -> permission_denied (never falls back to valid_cid).
            local bogus_src = assert(pullable_def:with_actor(owner_actor):with_scope(scope()):open(
                NS .. ".source:events_source", { component_id = bogus_cid }
            ))
            local r_bogus, err_bogus = bogus_src:pull({ cursor = nil, config = { connection_id = valid_cid }, limit = 5 })
            test.is_nil(err_bogus)
            assert_pull_page(r_bogus, "ms_ambient_bogus_vs_valid_cfg")
            test.is_false(r_bogus.success)
            test.eq(r_bogus.error.code, "permission_denied")

            svc:delete({ component_id = valid_cid })
        end)

        test.it("publishes pullable Automation Sources with conformance, versioned dedup_keys on edits, tombstones, empty-page retry_after_ms, and errors", function()
            for _, port_name in ipairs({ "messages", "events", "drive_items" }) do
                local port = assert(registry.get(NS .. ".source:" .. port_name), port_name)
                test.eq(port.meta.type, "kickside.automation.port", port_name)
                local binding = assert(registry.get(port.data.binding), port_name .. " binding")
                test.eq(binding.data.contracts[1].contract, "kickside.data:pullable", port_name)
                test.not_nil(registry.get(port.data.reconcile.pull_keys), port_name .. " pull_keys")
            end

            local edit_round = 1
            local deps = {
                component = mock_comp("ms-tok-src", "ms-src-1"),
                http = {
                    request = function(_method, url)
                        if url:find("/messages/delta", 1, true) then
                            if edit_round == 1 then
                                return {
                                    status_code = 200,
                                    body = json.encode({
                                        value = {
                                            {
                                                id = "m1",
                                                subject = "Quarterly Update",
                                                bodyPreview = "Summary",
                                                receivedDateTime = "2026-04-01T10:00:00Z",
                                                lastModifiedDateTime = "2026-04-01T10:00:00Z",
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
                            elseif edit_round == 2 then
                                return {
                                    status_code = 200,
                                    body = json.encode({
                                        value = {
                                            {
                                                id = "m1",
                                                subject = "Quarterly Update",
                                                bodyPreview = "Summary",
                                                receivedDateTime = "2026-04-01T10:00:00Z",
                                                lastModifiedDateTime = "2026-04-01T11:30:00Z",
                                                from = { emailAddress = { address = "ada@contoso.com", name = "Ada" } },
                                                isRead = true,
                                            },
                                        },
                                        ["@odata.deltaLink"] = "https://graph.microsoft.com/v1.0/me/mailFolders/inbox/messages/delta?$deltatoken=tok2",
                                    }),
                                }
                            else
                                -- Filtered-out-only page (all @removed) with nextLink -> keys_only has 0 keys + has_more=true.
                                return {
                                    status_code = 200,
                                    body = json.encode({
                                        value = { { id = "m3", ["@removed"] = { reason = "deleted" } } },
                                        ["@odata.nextLink"] = "https://graph.microsoft.com/v1.0/me/mailFolders/inbox/messages/delta?$skiptoken=p2",
                                    }),
                                }
                            end
                        end
                        if url:find("/me/events", 1, true) then
                            return {
                                status_code = 200,
                                body = json.encode({
                                    value = {
                                        {
                                            id = "ev1",
                                            subject = edit_round == 1 and "Design Review" or "Design Review (Moved)",
                                            lastModifiedDateTime = edit_round == 1 and "2026-04-01T08:00:00Z" or "2026-04-01T09:15:00Z",
                                            start = { dateTime = "2026-04-02T15:00:00", timeZone = "UTC" },
                                            ["end"] = { dateTime = "2026-04-02T16:00:00", timeZone = "UTC" },
                                        },
                                    },
                                    ["@odata.nextLink"] = edit_round == 1 and "https://graph.microsoft.com/v1.0/me/events?$skip=1" or nil,
                                }),
                            }
                        end
                        if url:find("/me/drive/root/children", 1, true) then
                            return {
                                status_code = 200,
                                body = json.encode({
                                    value = {
                                        {
                                            id = "f1",
                                            name = "Specs.pdf",
                                            size = edit_round == 1 and 2048 or 4096,
                                            lastModifiedDateTime = edit_round == 1 and "2026-04-01T12:00:00Z" or "2026-04-01T14:00:00Z",
                                            file = { mimeType = "application/pdf" },
                                        },
                                    },
                                }),
                            }
                        end
                        return { status_code = 404, body = json.encode({ error = { code = "ItemNotFound", message = "not found" } }) }
                    end,
                },
            }

            local msg_v1 = pull_core.pull("messages", { cursor = nil, config = { connection_id = "ms-src-1" }, limit = 20 }, deps)
            assert_pull_page(msg_v1, "msg_v1")
            test.is_true(msg_v1.success)
            test.is_false(msg_v1.has_more)
            test.eq(#msg_v1.items, 2)
            test.eq(msg_v1.items[1].item_key, "microsoft:message:m1")
            test.eq(msg_v1.items[1].dedup_key, "microsoft:message:m1:2026-04-01T10:00:00Z")
            test.eq(msg_v1.items[2].op, "delete")
            test.eq(msg_v1.items[2].dedup_key, "microsoft:message:m2:delete:deleted")
            test.is_nil((msg_v1.items[2].dedup_key :: string):find("http", 1, true), "tombstone dedup_key must not embed ephemeral URLs")
            test.is_nil((msg_v1.items[2].dedup_key :: string):find("deltatoken", 1, true), "tombstone dedup_key must not embed deltaLink")

            local ev_v1 = pull_core.pull("events", { cursor = nil, config = { connection_id = "ms-src-1" } }, deps)
            assert_pull_page(ev_v1, "ev_v1")
            test.is_true(ev_v1.has_more)
            test.eq(ev_v1.items[1].dedup_key, "microsoft:event:ev1:2026-04-01T08:00:00Z")

            local drv_v1 = pull_core.pull("drive_items", { cursor = nil, config = { connection_id = "ms-src-1" } }, deps)
            assert_pull_page(drv_v1, "drv_v1")
            test.eq(drv_v1.items[1].dedup_key, "microsoft:drive_item:f1:2026-04-01T12:00:00Z")

            -- Round 2: edited records emit the same item_key but a distinct dedup_key so automation re-delivers them.
            edit_round = 2
            local msg_v2 = pull_core.pull("messages", { cursor = msg_v1.next_cursor, config = { connection_id = "ms-src-1" }, limit = 20 }, deps)
            assert_pull_page(msg_v2, "msg_v2")
            test.eq(msg_v2.items[1].item_key, msg_v1.items[1].item_key)
            test.is_true(msg_v2.items[1].dedup_key ~= msg_v1.items[1].dedup_key, "edited message must get new dedup_key")

            local ev_v2 = pull_core.pull("events", { cursor = nil, config = { connection_id = "ms-src-1" } }, deps)
            assert_pull_page(ev_v2, "ev_v2")
            test.eq(ev_v2.items[1].item_key, ev_v1.items[1].item_key)
            test.is_true(ev_v2.items[1].dedup_key ~= ev_v1.items[1].dedup_key, "edited event must get new dedup_key")

            local drv_v2 = pull_core.pull("drive_items", { cursor = nil, config = { connection_id = "ms-src-1" } }, deps)
            assert_pull_page(drv_v2, "drv_v2")
            test.eq(drv_v2.items[1].item_key, drv_v1.items[1].item_key)
            test.is_true(drv_v2.items[1].dedup_key ~= drv_v1.items[1].dedup_key, "edited drive_item must get new dedup_key")

            -- Round 3: pull_keys page with all rows filtered out and has_more=true includes retry_after_ms = 0.
            edit_round = 3
            local empty_keys = pull_core.pull_keys("messages", { cursor = nil, config = { connection_id = "ms-src-1" } }, deps)
            assert_keys_page(empty_keys, "empty_keys")
            test.is_true(empty_keys.has_more)
            test.eq(#empty_keys.keys, 0)
            test.eq(empty_keys.retry_after_ms, 0)

            -- Verify next_cursor.url is cleared (never retains stale cursor_url) when Graph omits both nextLink and deltaLink.
            local stale_deps = {
                component = mock_comp("ms-tok-src", "ms-src-1"),
                http = {
                    request = function()
                        return { status_code = 200, body = json.encode({ value = {} }) }
                    end,
                },
            }
            local cleared = pull_core.pull("messages", {
                cursor = { url = "https://graph.microsoft.com/v1.0/me/mailFolders/inbox/messages/delta?$deltatoken=stale" },
                config = { connection_id = "ms-src-1" },
            }, stale_deps)
            assert_pull_page(cleared, "ms_cleared_cursor")
            test.is_true(cleared.success)
            test.is_false(cleared.has_more)
            test.is_nil(cleared.next_cursor.url)

            -- Structured DataError on 429 rate limit.
            local rate_deps = {
                component = mock_comp("ms-tok-src", "ms-src-1"),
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
            assert_pull_page(rate_res, "rate_res")
            test.is_false(rate_res.success)
            test.eq(rate_res.error.code, "rate_limited")
            test.is_true(rate_res.error.retriable)
            test.eq(rate_res.error.retry_after_ms, 5000)
        end)

        test.it("ships canonical wippy.documentation.page guide without GFM pipe tables", function()
            local doc = assert(registry.get(NS .. ".docs:guide"))
            test.eq(doc.meta.type, "wippy.documentation.page")
            test.eq(doc.data.path, "connectors/microsoft/guide.md")
            test.eq(doc.data.document_kind, "guide")
            test.eq(doc.data.status, "stable")
            test.is_true(type(doc.data.title) == "string" and doc.data.title ~= "")
            test.is_true(type(doc.data.content) == "string" and #doc.data.content > 500)
            test.is_nil((doc.data.content :: string):find("\n|%-", 1, false), "guide must not contain GFM pipe tables")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
