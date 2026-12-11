-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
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
function M.connect(component_id: string?, write: boolean?): (types.Conn?, error?)
    if type(component_id) ~= "string" or component_id == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "WordPress connection component_id is required" })
    end
    local ctx, err = credential_context(component_id :: string, write)
    if err then return nil, errors.wrap(err, "read WordPress connection") end
    ctx = type(ctx) == "table" and ctx or {}

    local username, password = ctx.username, ctx.application_password
    if type(username) ~= "string" or username == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "WordPress credential connection is missing username" })
    end
    if type(password) ~= "string" or password == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "WordPress credential connection is missing application_password" })
    end
    local site_url, site_err = api.normalize_site_url(ctx.site_url)
    if site_err or not site_url then return nil, site_err end

    return ({
        component_id = component_id :: string,
        mode = types.MODE_CREDENTIAL,
        site_url = site_url :: string,
        username = username :: string,
        application_password = password :: string,
        review_required = ctx.review_required == true,
    } :: types.Conn), nil
end

M.request = api.request_json
M.current_user = api.current_user
M.list_post_types = api.list_post_types
M.next_page = api.next_page

return M
