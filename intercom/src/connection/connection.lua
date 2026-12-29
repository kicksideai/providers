-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection and kickside.intercom:client contract methods for kickside/intercom.

local base = require("base")
local service = require("service")
local ctx = require("ctx")

local M = {}

local function deadline_str(): string?
    local d = ctx.get("deadline")
    return type(d) == "string" and d or nil
end

function M.test_connection(_args: unknown): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.test_connection(id, deadline_str())
end

function M.discover_resources(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.discover_resources(id, args, deadline_str())
end

function M.get_workspace(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_workspace(id, args, deadline_str())
end

function M.list_conversations(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_conversations(id, args, deadline_str())
end

function M.get_conversation(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_conversation(id, args, deadline_str())
end

function M.search_conversations(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.search_conversations(id, args, deadline_str())
end

function M.list_contacts(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_contacts(id, args, deadline_str())
end

function M.get_contact(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_contact(id, args, deadline_str())
end

function M.list_companies(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_companies(id, args, deadline_str())
end

function M.list_articles(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_articles(id, args, deadline_str())
end

function M.list_admins(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_admins(id, args, deadline_str())
end

function M.add_internal_note(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.add_internal_note(id, args, deadline_str())
end

function M.reply_conversation(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.reply_conversation(id, args, deadline_str())
end

function M.update_conversation_state(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.update_conversation_state(id, args, deadline_str())
end

function M.tag_conversation(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.tag_conversation(id, args, deadline_str())
end

function M.create_or_update_contact(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_or_update_contact(id, args, deadline_str())
end

return M
