-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped Microsoft Teams service enforcing caller actor, component
-- READ / WRITE ACLs, strict NOT_FOUND hiding, and validated serviceUrl origins.

local security = require("security")
local component = require("component")
local url_guard = require("url_guard")
local auth = require("auth")
local api = require("api")

local M = {}
M._component = component
M._auth = auth
M._api = api

local DEFAULT_SERVICE_URL = "https://smba.trafficmanager.net/amer"

local function load_connection(connection_id: any, write: boolean): (any?, error?)
    if not security.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Microsoft Teams requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or connection_id == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Teams connection_id is required" })
    end
    local cmp = M._component
    local required = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, err = cmp.get_runtime_context(connection_id, required)
    if err or type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Teams connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }
    local raw_svc = (type(cfg.service_url) == "string" and cfg.service_url ~= "") and cfg.service_url or url_guard.default_service_url()
    local service_url, u_err = url_guard.validate_service_url(raw_svc)
    if not service_url then return nil, u_err end

    return {
        connection_id = connection_id,
        tenant_id = type(cfg.tenant_id) == "string" and cfg.tenant_id or "botframework.com",
        app_id = type(cfg.app_id) == "string" and cfg.app_id or "",
        app_secret = type(cfg.app_secret) == "string" and cfg.app_secret or "",
        service_url = service_url :: string,
        webhook_secret = type(cfg.webhook_secret) == "string" and cfg.webhook_secret or nil,
        allowed_tenants = type(cfg.allowed_tenants) == "string" and cfg.allowed_tenants or nil,
    }, nil
end

local CONNECTIONS_PAGE_SIZE = 100

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function check_unique_app_id(connection_id: string, app_id: string): error?
    local target = trim(app_id):lower()
    if target == "" then return nil end
    local after_id: string? = nil
    while true do
        local filter: { [string]: any } = {
            meta = { class = "connection", provider = "teams" },
            include = { private_context = true },
            order_by = { field = "component_id", direction = "asc" },
            limit = CONNECTIONS_PAGE_SIZE,
        }
        if after_id and after_id ~= "" then
            filter.after_component_id = after_id
        end
        local rows, err = M._component.list_runtime_context(filter)
        if err then return err end
        if type(rows) ~= "table" or #rows == 0 then break end
        local list = rows :: { any }
        local next_after: string? = nil
        for _, row in ipairs(list) do
            if type(row) == "table" then
                local rt = row :: { [string]: any }
                local comp_id = trim(rt.component_id)
                if comp_id ~= "" then
                    next_after = comp_id
                end
                if comp_id ~= connection_id then
                    local pctx = type(rt.private_context) == "table" and (rt.private_context :: { [string]: any }) or {}
                    if trim(pctx.app_id):lower() == target then
                        return errors.new({
                            kind = errors.CONFLICT,
                            details = { status_code = 409, code = "duplicate_app_id" },
                            message = "A Microsoft Teams connection with this app_id already exists",
                        })
                    end
                end
            end
        end
        if #list < CONNECTIONS_PAGE_SIZE or not next_after or next_after == after_id then
            break
        end
        after_id = next_after
    end
    return nil
end

M.check_unique_app_id = check_unique_app_id

function M.test_connection(connection_id: any): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local uniq_err = check_unique_app_id(conn.connection_id, conn.app_id)
    if uniq_err then return nil, uniq_err end
    local token, t_err = M._auth.get_token({
        tenant_id = conn.tenant_id,
        app_id = conn.app_id,
        app_secret = conn.app_secret,
    })
    if not token then return nil, t_err end
    return {
        success = true,
        service_url = conn.service_url,
        tenant_id = conn.tenant_id,
        app_id = conn.app_id,
    }, nil
end

function M.list_conversations(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local res, r_err = M._api.get_conversations(conn, conn.service_url, type(a.cursor) == "string" and a.cursor or nil, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or {}
    local rows = type(data.conversations) == "table" and (data.conversations :: { any }) or {}
    local out: { any } = {}
    for _, row in ipairs(rows) do
        if type(row) == "table" then
            local rt = row :: { [string]: any }
            out[#out + 1] = {
                id = tostring(rt.id or ""),
                name = tostring(rt.name or rt.id or ""),
                is_group = rt.isGroup == true,
                conversation_type = type(rt.conversationType) == "string" and rt.conversationType or nil,
            }
        end
    end
    return {
        success = true,
        conversations = out,
        next_cursor = type(data.continuationToken) == "string" and data.continuationToken ~= "" and data.continuationToken or nil,
    }, nil
end

-- Ensures a caller-supplied service_url cannot redirect the connection's live
-- Entra Bearer token to a different origin than the connection's configured URL.
local function resolve_service_url(conn: any, override: any): (string?, error?)
    if type(override) ~= "string" or override == "" then
        return conn.service_url, nil
    end
    local validated, u_err = url_guard.validate_service_url(override)
    if not validated then return nil, u_err end
    if not url_guard.same_origin(validated, conn.service_url) then
        return nil, errors.new({
            kind = errors.INVALID,
            message = "Teams service_url must match the connection's configured origin",
        })
    end
    return validated, nil
end

function M.read_conversation(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local conv_id = a.conversation_id
    local svc_url, s_err = resolve_service_url(conn, a.service_url)
    if not svc_url then return nil, s_err end
    local res, r_err = M._api.get_members(conn, svc_url, conv_id, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    return {
        success = true,
        conversation_id = conv_id,
        members = type(res.data) == "table" and res.data or {},
    }, nil
end

function M.send_message(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local svc_url, s_err = resolve_service_url(conn, a.service_url)
    if not svc_url then return nil, s_err end
    local res, r_err = M._api.send_activity(conn, svc_url, a.conversation_id, a.text, type(a.reply_to_id) == "string" and a.reply_to_id or nil, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or {}
    return {
        success = true,
        message_id = type(data.id) == "string" and data.id or nil,
        conversation_id = a.conversation_id,
    }, nil
end

function M.update_message(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local svc_url, s_err = resolve_service_url(conn, a.service_url)
    if not svc_url then return nil, s_err end
    return M._api.update_activity(conn, svc_url, a.conversation_id, a.message_id, a.text, deadline)
end

return M
