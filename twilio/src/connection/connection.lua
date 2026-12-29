-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Live connection and kickside.twilio:client contract methods for kickside/twilio.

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

function M.get_account(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_account(id, args, deadline_str())
end

function M.list_messages(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_messages(id, args, deadline_str())
end

function M.get_message(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_message(id, args, deadline_str())
end

function M.list_calls(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_calls(id, args, deadline_str())
end

function M.get_call(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_call(id, args, deadline_str())
end

function M.list_phone_numbers(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_phone_numbers(id, args, deadline_str())
end

function M.list_verify_services(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_verify_services(id, args, deadline_str())
end

function M.send_sms(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.send_sms(id, args, deadline_str())
end

function M.start_verification(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.start_verification(id, args, deadline_str())
end

function M.check_verification(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.check_verification(id, args, deadline_str())
end

function M.cancel_call(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.cancel_call(id, args, deadline_str())
end

function M.verify_webhook_signature(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.verify_webhook_signature(id, args)
end

return M
