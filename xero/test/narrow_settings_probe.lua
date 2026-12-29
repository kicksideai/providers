-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local contract = require("contract")
local security = require("security")
local config = require("config")

local M = {}

function M.probe_settings(): (any?, error?)
    local ws, ws_err = config.read_workspace_settings()
    if ws_err or not ws then
        return nil, ws_err
    end

    -- Also verify raw get_namespace under settings_read ALONE omits read_access: admin secrets.
    local def = assert(contract.get(config.SETTINGS_CONTRACT))
    local inst = assert((def :: any):with_actor(security.actor()):with_scope(security.scope()):open())
    local raw_res, raw_err = (inst :: any):get_namespace({ namespace = config.SETTINGS_NAMESPACE })
    if raw_err then
        return nil, raw_err
    end
    local vals = (raw_res :: { [string]: any }).values :: { [string]: any }
    return {
        access_mode = ws.access_mode,
        timeout_seconds = ws.timeout_seconds,
        client_id_visible = vals.client_id ~= nil,
        client_secret_visible = vals.client_secret ~= nil,
        webhook_key_visible = vals.webhook_key ~= nil,
    }, nil
end

return M
