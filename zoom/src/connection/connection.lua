-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Live HTTP connection and kickside.zoom:client contract methods for kickside/zoom.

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

function M.get_user(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_user(id, args, deadline_str())
end

function M.list_users(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_users(id, args, deadline_str())
end

function M.list_meetings(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_meetings(id, args, deadline_str())
end

function M.get_meeting(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_meeting(id, args, deadline_str())
end

function M.list_recordings(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_recordings(id, args, deadline_str())
end

function M.get_recording(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_recording(id, args, deadline_str())
end

function M.list_past_participants(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_past_participants(id, args, deadline_str())
end

function M.list_webinars(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_webinars(id, args, deadline_str())
end

function M.create_meeting(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_meeting(id, args, deadline_str())
end

function M.update_meeting(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.update_meeting(id, args, deadline_str())
end

function M.delete_meeting(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.delete_meeting(id, args, deadline_str())
end

function M.add_meeting_registrant(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.add_meeting_registrant(id, args, deadline_str())
end

return M
