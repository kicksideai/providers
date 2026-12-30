-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection and reply_provider contract methods for kickside/teams.

local base = require("base")
local service = require("service")
local ctx = require("ctx")

local M = {}

M.delete = base.delete

local function deadline_str(): string?
    local d = ctx.get("deadline")
    return type(d) == "string" and d or nil
end

function M.test_connection(_args: unknown): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.test_connection(id)
end

function M.get_status(_args: unknown): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    local res, r_err = service.test_connection(id)
    if not res then return nil, r_err end
    return { success = true, status = "ok", details = res }
end

function M.discover_resources(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    local page, p_err = service.list_conversations(id, args, deadline_str())
    if not page then return nil, p_err end
    if not page.success then return page, nil end
    local resources: { any } = {}
    for _, c in ipairs(page.conversations or {}) do
        resources[#resources + 1] = {
            type = "teams_conversation",
            id = c.id,
            name = c.name,
            selectable = true,
            is_im = c.conversation_type == "personal",
        }
    end
    return { success = true, resources = resources, next_cursor = page.next_cursor }
end

function M.send_reply(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local res, r_err = service.send_message(id, {
        conversation_id = a.resource_id or a.conversation_id,
        text = a.content or a.text,
        reply_to_id = a.reply_to_id,
        service_url = a.service_url,
    }, deadline_str())
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    return { success = true, message_id = res.message_id, resource_id = a.resource_id or a.conversation_id }
end

function M.update_reply(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    return service.update_message(id, {
        conversation_id = a.resource_id or a.conversation_id,
        message_id = a.message_id,
        text = a.content or a.text,
        service_url = a.service_url,
    }, deadline_str())
end

function M.send_status(_args: unknown): (any?, error?)
    return { success = true, rendered = false }
end

return M
