-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local component = require("component")
local config = require("config")

local M = {}

function M.probe_oauth_open(args: any): (any?, error?)
    local id = type(args) == "table" and (args :: { [string]: any }).component_id or ""
    local inst, err = component.open(id, component.ACCESS.READ, "kickside.oauth:oauth_connection_contract")
    if err or not inst then
        return nil, err
    end
    -- Verify contract.call policy on both get_info and get_access_token under narrow scope.
    local info_res, info_err = (inst :: any):get_info({})
    if info_err then
        return nil, info_err
    end
    local tok_res, tok_err = (inst :: any):get_access_token({})
    if tok_err then
        return nil, tok_err
    end
    return {
        opened = true,
        info_call_dispatched = (type(info_res) == "table"),
        info_provider = type(info_res) == "table" and (info_res :: { [string]: any }).provider or nil,
        info_state = type(info_res) == "table" and (info_res :: { [string]: any }).connection_state or nil,
        token_call_dispatched = (type(tok_res) == "table"),
    }, nil
end

function M.probe_load_connection(args: any): (any?, error?)
    local id = type(args) == "table" and (args :: { [string]: any }).component_id or ""
    local write = type(args) == "table" and (args :: { [string]: any }).write == true or false
    local conn, err = config.load_connection(id, write)
    if err or not conn then
        return nil, err
    end
    return {
        loaded = true,
        auth_mode = conn.auth_mode,
        access_mode = conn.access_mode,
        timeout_seconds = conn.timeout_seconds,
        has_webhook_key = (conn :: any).webhook_key ~= nil,
    }, nil
end

return M
