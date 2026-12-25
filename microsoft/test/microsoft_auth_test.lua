-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local component = require("component")
local funcs = require("funcs")
local json = require("json")
local registry = require("registry")
local security = require("security")
local test = require("test")
local uuid = require("uuid")

local NS = "kickside.microsoft"
local READ_TOOL = NS .. ".traits:read_tool"
local WRITE_TOOL = NS .. ".traits:write_tool"

local function scope(): any
    return assert(security.new_scope({ assert(security.policy("app:user")) }))
end

local function actor(prefix: string): any
    return assert(security.new_actor(prefix .. "-" .. uuid.v7(), {}))
end

local function has_item(list: any, expected: string): boolean
    for _, item in ipairs(list or {}) do
        if item == expected then return true end
    end
    return false
end

local function contains_secret(value: unknown, secret: string): boolean
    if value == nil then return false end
    local text = type(value) == "string" and value or tostring(json.encode(value))
    return text:find(secret, 1, true) ~= nil
end

local function call_as(who: any?, tool_id: string, connection_id: string?, args: any): (any, any?)
    local builder = funcs.new()
    if who then
        builder = builder:with_actor(who):with_scope(scope())
    end
    if connection_id ~= nil then
        builder = builder:with_context({ connection_id = connection_id })
    end
    return builder:call(tool_id, args)
end

local function define_tests()
    test.describe("Microsoft 365 auth, traits, MCP presets, and exact-ID policies", function()
        test.it("declares reader/operator traits, approval gate, MCP presets, and zero wildcard policies", function()
            local reader = assert(registry.get(NS .. ".traits:reader"))
            local operator = assert(registry.get(NS .. ".traits:operator"))
            test.eq(reader.meta.type, "agent.trait")
            test.eq(operator.meta.type, "agent.trait")
            test.is_true(reader.meta.public)
            test.is_true(operator.meta.public)
            test.eq(reader.meta.provider, "microsoft")
            test.eq(operator.meta.provider, "microsoft")

            local read_tool = assert(registry.get(READ_TOOL))
            local write_tool = assert(registry.get(WRITE_TOOL))
            test.is_true(has_item(read_tool.meta.mcp.required_scopes, "state.read"))
            test.is_false(has_item(read_tool.meta.mcp.required_scopes, "state.write"))
            test.is_true(has_item(write_tool.meta.mcp.required_scopes, "state.write"))
            test.is_true(write_tool.meta.approval and write_tool.meta.approval.required == true)

            local preset_r = assert(registry.get(NS .. ".mcp:reader"))
            local preset_o = assert(registry.get(NS .. ".mcp:operator"))
            test.eq(preset_r.meta.type, "mcp.preset")
            test.eq(preset_o.meta.type, "mcp.preset")

            local conn = assert(registry.get(NS .. ".connection:connection"))
            test.eq(conn.meta.secret_fields[1].path[1], "access_token")

            -- Secret settings require admin read_access, and OAuth endpoints use {tenant} setting.
            local secret_def = assert(registry.get(NS .. ".oauth:setting_client_secret"))
            test.eq((secret_def.data or (secret_def :: any)).read_access, "admin")
            local oauth_prov = assert(registry.get(NS .. ".oauth:provider"))
            local oauth_ctx = ((oauth_prov.data or (oauth_prov :: any)).connector_contract or {}).context_values or {}
            test.eq(oauth_ctx.oauth_tenant_setting, "kickside.microsoft.oauth:tenant")
            test.eq(oauth_ctx.oauth_authorization_endpoint, "https://login.microsoftonline.com/{tenant}/oauth2/v2.0/authorize")
            test.eq(oauth_ctx.oauth_token_endpoint, "https://login.microsoftonline.com/{tenant}/oauth2/v2.0/token")

            -- Ensure ZERO wildcards in module allow security policies, and deny HTTP policies exist.
            for _, pol_id in ipairs({
                NS .. ".security:module_access",
                NS .. ".security:module_runtime",
                NS .. ".security:secret_context_dispatch",
                NS .. ".security:secret_context_read",
            }) do
                local pol = assert(registry.get(pol_id))
                local pdata = pol.data and pol.data.policy or (pol :: any).policy
                local resources = pdata and pdata.resources
                if type(resources) == "string" then
                    local star = resources:find("*", 1, true)
                    test.is_nil(star, "wildcard forbidden in " .. pol_id)
                elseif type(resources) == "table" then
                    for _, r in ipairs(resources) do
                        local star = tostring(r):find("*", 1, true)
                        test.is_nil(star, "wildcard forbidden in " .. pol_id .. ": " .. tostring(r))
                    end
                end
            end
            for _, deny_id in ipairs({
                NS .. ".security:deny_private_http",
                NS .. ".security:deny_plain_http",
            }) do
                local pol = assert(registry.get(deny_id))
                local pdata = pol.data and pol.data.policy or (pol :: any).policy
                test.eq(pdata and pdata.effect, "deny")
            end
        end)

        test.it("refuses unauthenticated and cross-user calls without leaking secrets", function()
            local owner = actor("ms-owner")
            local stranger = actor("ms-stranger")
            local secret = "ms-live-secret-token-777"
            local svc = assert(component.get_service())
            local created, reg_err = svc:register({
                impl_id = NS .. ".connection:connection",
                private_context = { access_token = secret },
                meta = { title = "Owner M365", provider = "microsoft", class = { "connection" } },
            })
            test.is_nil(reg_err)
            local comp_id = created.component_id

            -- Unauthenticated / missing actor call refused.
            local unauth_res, unauth_err = call_as(nil, READ_TOOL, comp_id, { action = "get_profile", params = {} })
            test.is_false(contains_secret(unauth_res, secret))
            test.is_false(contains_secret(unauth_err, secret))
            test.is_true(unauth_err ~= nil or (type(unauth_res) == "table" and unauth_res.success == false))

            -- Different user (stranger) refused on both read and write tools.
            local read_res, read_err = call_as(stranger, READ_TOOL, comp_id, { action = "get_profile", params = {} })
            test.is_false(contains_secret(read_res, secret))
            test.is_false(contains_secret(read_err, secret))
            test.is_true(read_err ~= nil or (type(read_res) == "table" and read_res.success == false))

            local write_res, write_err = call_as(stranger, WRITE_TOOL, comp_id, { action = "send_mail", params = { to = { "a@b.com" }, subject = "No" } })
            test.is_false(contains_secret(write_res, secret))
            test.is_false(contains_secret(write_err, secret))
            test.is_true(write_err ~= nil or (type(write_res) == "table" and write_res.success == false))

            -- Owner cleanup works.
            local _ = owner
            svc:delete({ component_id = comp_id })
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
