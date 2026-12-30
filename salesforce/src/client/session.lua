-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- One read session on the selected connection: the shared provider client with
-- the org's own origin taken from the token answer.
local component = require("component")
local contract = require("contract")
local security = require("security")
local http = require("http")
local address = require("address")
local failure = require("failure")

local M = {}
M.VERSION = "v68.0"

local function provider_config(component_id: string): (any?, error?)
    local actor, scope = security.actor(), security.scope()
    if not actor or not scope then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Salesforce needs a signed-in person" })
    end
    local definition, definition_err = contract.get("kickside.oauth.runtime:connection")
    if not definition then return nil, definition_err end
    local reader, open_err = definition:with_actor(actor):with_scope(scope):open()
    if not reader then return nil, open_err end
    return reader:get_config({ component_id = component_id })
end

function M.open(connection_id: any, deadline: string?): (any?, error?)
    if type(connection_id) ~= "string" or connection_id == "" then return nil, failure.new("no_connection") end
    local access, access_err = component.validate_access(connection_id, component.ACCESS.READ)
    if access_err or not access or access == 0 then return nil, failure.new("not_shared") end
    local config, config_err = provider_config(connection_id)
    if not config then return nil, config_err end
    if config.provider ~= "salesforce" then return nil, failure.new("no_connection") end
    if config.connection_state ~= "connected" then return nil, failure.new("needs_reauth") end
    local origin, origin_err = address.origin(config.config.instance_url)
    if not origin then return nil, failure.new("foreign_origin", origin_err) end

    local client = http.new()
    local connection, connect_err = client.connect("salesforce", connection_id, false, deadline)
    if not connection then return nil, connect_err end

    local session = {}

    local function valid_service_path(path: any): boolean
        if type(path) ~= "string" or path:sub(1, 10) ~= "/services/" then return false end
        if path:find("[%c%s#\\]") or path:find("://", 1, true) or path:sub(1, 2) == "//" or path:find("@", 1, true) then
            return false
        end
        return path:match("^[^?]*"):find("..", 1, true) == nil
    end

    -- path starts at the org's origin: /services/...
    function session.get(path: string): (any?, error?)
        if not valid_service_path(path) then
            return nil, failure.new("invalid", "Salesforce request path must be a relative /services/ path")
        end
        local result, request_err = client.request(connection, {
            method = "GET", url = origin .. path, headers = { Accept = "application/json" },
        })
        if not result then
            if request_err and not errors.is(request_err, errors.UNAVAILABLE) and not errors.is(request_err, errors.TIMEOUT) then
                local current = provider_config(connection_id)
                if current and current.connection_state == "needs_reauth" then return nil, failure.new("needs_reauth") end
            end
            return nil, request_err
        end
        if not result.success then return nil, failure.refused(result) end
        return result.data, nil
    end

    function session.data(path: string): (any?, error?)
        return session.get("/services/data/" .. M.VERSION .. path)
    end

    return session, nil
end

return M
