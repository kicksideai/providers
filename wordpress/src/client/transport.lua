-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local ctx = require("ctx")
local component = require("component")
local api = require("api")
local types = require("types")

local M = {}
M._component = component

local function credential_context(component_id: string, write: boolean?): (types.CredentialContext?, error?)
    local cmp = M._component
    local ctx, err = cmp.get_runtime_context(component_id, write and cmp.ACCESS.WRITE or cmp.ACCESS.READ)
    if err then return nil, err end
    return ctx :: types.CredentialContext?, nil
end

-- connect resolves a WordPress connection component into a Conn. The stored
-- credential carries the site address, the WordPress username and an
-- application password.
function M.bound(component_id: string?, write: boolean?, context_key: string?): (types.Conn?, error?)
    local bound = ctx.get(context_key or "connection_id")
    if bound ~= nil and component_id ~= nil and component_id ~= bound then
        return nil, errors.new({kind = errors.INVALID, message = "WordPress connection does not match its bound context"})
    end
    return M.connect(bound or component_id, write)
end

function M.connect(component_id: string?, write: boolean?): (types.Conn?, error?)
    if type(component_id) ~= "string" or component_id == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "WordPress connection component_id is required" })
    end
    local ctx, err = credential_context(component_id :: string, write)
    if err then return nil, errors.wrap(err, "read WordPress connection") end
    ctx = type(ctx) == "table" and ctx or {}

    local username, password = ctx.username, ctx.application_password
    if type(username) ~= "string" or username == "" or username:find("[:%c]") then
        return nil, errors.new({ kind = errors.INVALID, message = "WordPress credential connection is missing username" })
    end
    if type(password) ~= "string" or password == "" or password:find("%c") then
        return nil, errors.new({ kind = errors.INVALID, message = "WordPress credential connection is missing application_password" })
    end
    local site_url, site_err = api.normalize_site_url(ctx.site_url)
    if site_err or not site_url then return nil, site_err end

    local wc_key: string? = nil
    local wc_secret: string? = nil
    if ctx.wc_consumer_key ~= nil and ctx.wc_consumer_key ~= "" then
        if type(ctx.wc_consumer_key) ~= "string" or (ctx.wc_consumer_key :: string):find("[:%c]") then
            return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce consumer key is invalid" })
        end
        wc_key = ctx.wc_consumer_key :: string
    end
    if ctx.wc_consumer_secret ~= nil and ctx.wc_consumer_secret ~= "" then
        if type(ctx.wc_consumer_secret) ~= "string" or (ctx.wc_consumer_secret :: string):find("%c") then
            return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce consumer secret is invalid" })
        end
        wc_secret = ctx.wc_consumer_secret :: string
    end
    if (wc_key ~= nil) ~= (wc_secret ~= nil) then
        return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce consumer key and consumer secret must both be set together" })
    end

    local wc_access_mode = "read_only"
    if ctx.wc_access_mode ~= nil and ctx.wc_access_mode ~= "" then
        if ctx.wc_access_mode ~= "read_only" and ctx.wc_access_mode ~= "read_write" then
            return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce wc_access_mode must be read_only or read_write" })
        end
        wc_access_mode = ctx.wc_access_mode :: string
    end

    return ({
        component_id = component_id :: string,
        mode = types.MODE_CREDENTIAL,
        site_url = site_url :: string,
        username = username :: string,
        application_password = password :: string,
        wc_consumer_key = wc_key,
        wc_consumer_secret = wc_secret,
        wc_access_mode = wc_access_mode,
    } :: types.Conn), nil
end

M.request = api.request_json
M.current_user = api.current_user
M.list_post_types = api.list_post_types
M.next_page = api.next_page

return M
