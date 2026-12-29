-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Live connection and kickside.whatsapp:client contract methods for kickside/whatsapp.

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

function M.get_phone_profile(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_phone_profile(id, args, deadline_str())
end

function M.list_phone_numbers(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_phone_numbers(id, args, deadline_str())
end

function M.list_templates(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_templates(id, args, deadline_str())
end

function M.get_template(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_template(id, args, deadline_str())
end

function M.get_media_metadata(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_media_metadata(id, args, deadline_str())
end

function M.send_text(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.send_text(id, args, deadline_str())
end

function M.send_template(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.send_template(id, args, deadline_str())
end

function M.send_media(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.send_media(id, args, deadline_str())
end

function M.mark_read(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.mark_read(id, args, deadline_str())
end

function M.verify_webhook_signature(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.verify_webhook_signature(id, args)
end

function M.verify_webhook_challenge(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.verify_webhook_challenge(id, args)
end

return M
