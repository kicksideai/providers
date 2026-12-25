-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped Microsoft Graph action dispatcher enforcing caller access
-- masks and separate read/write permissions.
local component = require("component")
local graph = require("graph")
local http = require("http")

local PROVIDER = "microsoft"
local OAUTH_CONTRACT = "kickside.oauth:oauth_connection_contract"
local M = {}

local READ_ACTIONS: { [string]: (string, { [string]: unknown }, { [string]: unknown }?) -> (unknown, error?) } = {
    get_profile = function(token, _p, opts) return graph.get_profile(token, opts) end,
    list_mail_folders = graph.list_mail_folders,
    list_messages = graph.list_messages,
    search_messages = function(token, p, opts)
        local merged: { [string]: unknown } = {}
        for k, v in pairs(p) do merged[k] = v end
        if type(p.query) == "string" and p.query ~= "" then merged.search = p.query end
        return graph.list_messages(token, merged, opts)
    end,
    get_message = graph.get_message,
    list_attachments = graph.list_attachments,
    list_calendars = graph.list_calendars,
    list_events = graph.list_events,
    get_event = graph.get_event,
    list_drive_items = graph.list_drive_items,
    search_drive = graph.search_drive,
    get_drive_item = graph.get_drive_item,
}

local WRITE_ACTIONS: { [string]: (string, { [string]: unknown }, { [string]: unknown }?) -> (unknown, error?) } = {
    send_mail = graph.send_mail,
    create_draft = graph.create_draft,
    move_message = graph.move_message,
    create_event = graph.create_event,
    update_event = graph.update_event,
    delete_event = graph.delete_event,
}

function M.extract_token(runtime_ctx: unknown): (string?, error?)
    if type(runtime_ctx) ~= "table" then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "connection credentials are unavailable", details = { code = "needs_reauth" } })
    end
    local c = runtime_ctx :: { access_token: string?, token: string?, api_key: string? }
    local token = c.access_token or c.token or c.api_key
    if type(token) ~= "string" or token == "" then
        return nil, nil
    end
    return token, nil
end

local function oauth_access_token(component_api: any, target: string, mask: any): (string?, error?)
    if type(component_api.open) ~= "function" then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Microsoft connection is missing an access token", details = { code = "needs_reauth" } })
    end
    local conn, open_err = component_api.open(target, mask, OAUTH_CONTRACT)
    if open_err or not conn then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Microsoft OAuth connection unavailable",
            details = { code = "needs_reauth" },
        })
    end
    local raw, tok_err = conn:get_access_token({})
    if tok_err or type(raw) ~= "table" then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Microsoft OAuth token retrieval failed",
            details = { code = "needs_reauth" },
        })
    end
    local result = raw :: { success: boolean?, is_expired: boolean?, access_token: string?, error: string? }
    if result.success == false then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Microsoft OAuth token retrieval failed; reconnect the account",
            details = { code = "needs_reauth" },
        })
    end
    if result.is_expired == true then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Microsoft OAuth token is expired; reconnect the account",
            details = { code = "needs_reauth" },
        })
    end
    if type(result.access_token) ~= "string" or result.access_token == "" then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Microsoft connection is missing an access token",
            details = { code = "needs_reauth" },
        })
    end
    return result.access_token, nil
end

function M.resolve_connection(component_api: any, selected_id: string?, need_write: boolean): (string?, string?, error?)
    local target = selected_id
    if type(target) ~= "string" or target == "" then
        local matches = component_api.query({ meta = { provider = PROVIDER, class = "connection" } })
        if type(matches) ~= "table" or #matches == 0 then
            return nil, nil, errors.new({ kind = errors.NOT_FOUND, message = "no Microsoft 365 connection available" })
        end
        if #matches > 1 then
            return nil, nil, errors.new({
                kind = errors.INVALID,
                message = "multiple Microsoft 365 connections available; specify connection_id",
            })
        end
        target = tostring(matches[1].component_id)
    end
    local mask = need_write and component_api.ACCESS.WRITE or component_api.ACCESS.READ
    local runtime_ctx, ctx_err = component_api.get_runtime_context(target, mask)
    if ctx_err or not runtime_ctx then
        return nil, nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Microsoft 365 connection access denied",
            details = { code = "denied_by_provider" },
        })
    end
    local token, terr = M.extract_token(runtime_ctx)
    if terr then return nil, nil, terr end
    if token then return target, token, nil end
    -- OAuth Microsoft 365 connections issue/refresh tokens via oauth_connection_contract.
    local oauth_tok, oerr = oauth_access_token(component_api, target :: string, mask)
    if not oauth_tok then return nil, nil, oerr end
    return target, oauth_tok, nil
end

type Deps = {
    component: any?,
    http: any?,
    base_url: string?,
}

function M.new(deps: Deps?)
    local comp = (deps and deps.component) or component
    local http_override = deps and deps.http
    local base_url = deps and deps.base_url
    return {
        run = function(action: string, params: { [string]: unknown }?, selected_id: string?, is_write: boolean, deadline: string?): ({ [string]: unknown }?, error?)
            local handler = is_write and WRITE_ACTIONS[action] or READ_ACTIONS[action]
            if not handler then
                return nil, errors.new({ kind = errors.INVALID, message = "unknown Microsoft 365 action: " .. tostring(action) })
            end
            local _, token, cerr = M.resolve_connection(comp, selected_id, is_write)
            if not token then return nil, cerr end
            local opts: { [string]: unknown } = { deadline = deadline, base_url = base_url, http = http_override }
            local data, err = handler(token, params or {}, opts)
            if err then
                local details = err:details()
                local status = type(details) == "table" and tonumber((details :: { status_code: unknown? }).status_code) or nil
                local retry_ms = type(details) == "table" and tonumber((details :: { retry_after_ms: unknown? }).retry_after_ms) or nil
                return {
                    success = false,
                    error = http.redact(err:message(), token),
                    status_code = status,
                    retry_after_ms = retry_ms,
                }, nil
            end
            local result: { [string]: unknown } = { success = true, data = data }
            if type(data) == "table" then
                local d = data :: { [string]: unknown }
                if type(d["@odata.nextLink"]) == "string" and d["@odata.nextLink"] ~= "" then
                    result.next_cursor = d["@odata.nextLink"]
                    result.has_more = true
                else
                    result.has_more = false
                end
            end
            return result, nil
        end,
    }
end

return M
