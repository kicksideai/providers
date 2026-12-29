-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection and kickside.docusign:client contract handlers for HTTP API methods.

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

function M.list_envelopes(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_envelopes(id, args, deadline_str())
end

function M.get_envelope(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_envelope(id, args, deadline_str())
end

function M.list_recipients(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_recipients(id, args, deadline_str())
end

function M.list_documents(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_documents(id, args, deadline_str())
end

function M.create_envelope_from_template(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_envelope_from_template(id, args, deadline_str())
end

function M.send_draft_envelope(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.send_draft_envelope(id, args, deadline_str())
end

function M.void_envelope(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.void_envelope(id, args, deadline_str())
end

function M.resend_envelope(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.resend_envelope(id, args, deadline_str())
end

return M
