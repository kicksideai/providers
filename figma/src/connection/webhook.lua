-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Secret-isolated Figma Webhooks v2 passcode verification (ZERO outbound HTTP,
-- ZERO service import). Compares incoming webhook payload `passcode` against
-- the stored connection or admin-protected workspace `webhook_passcode` using
-- crypto.constant_time_compare.

local ctx = require("ctx")
local crypto = require("crypto")
local contract = require("contract")
local json = require("json")
local security = require("security")
local base = require("base")
local component = require("component")
local url_guard = require("url_guard")

local M = {}

local OAUTH_CONTRACT = "kickside.oauth:oauth_connection_contract"
local SETTINGS_CONTRACT = "kickside.settings:settings"
local OAUTH_SETTINGS_NS = "kickside.figma.oauth"

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function is_transient_error(err: any): boolean
    return errors.is(err, errors.UNAVAILABLE)
        or errors.is(err, errors.TIMEOUT)
        or errors.is(err, errors.INTERNAL)
end

local function resolve_connection_id(args: { [string]: any }): (string?, error?)
    local bound = trim(ctx.get("component_id"))
    local supplied = trim(args.connection_id)
    if bound ~= "" then
        if supplied ~= "" and supplied ~= bound then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "connection_id does not match the bound component_id",
            })
        end
        return bound, nil
    end
    if supplied ~= "" then
        return supplied, nil
    end
    return base.component_id()
end

local function read_workspace_webhook_passcode(): (string?, error?)
    local def, def_err = contract.get(SETTINGS_CONTRACT)
    if def_err or not def then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Figma workspace settings unavailable: " .. tostring(def_err or "settings contract not found"),
        })
    end
    local inst, open_err = (def :: any):open()
    if open_err or not inst then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Figma workspace settings unavailable: " .. tostring(open_err or "failed to open settings contract"),
        })
    end
    local res, get_err = inst:get_namespace({ namespace = OAUTH_SETTINGS_NS })
    if get_err or type(res) ~= "table" then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Figma workspace settings unavailable: " .. tostring(get_err or "invalid settings response"),
        })
    end
    local rt = res :: { [string]: any }
    if rt.success ~= true or type(rt.values) ~= "table" then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Figma workspace settings unavailable: " .. tostring(rt.error or "settings read failed"),
        })
    end
    local raw = (rt.values :: { [string]: any }).webhook_passcode
    if raw == nil or (type(raw) == "string" and trim(raw) == "") then
        return nil, nil
    end
    return url_guard.validate_webhook_passcode(raw)
end

local function extract_provided_passcode(args: { [string]: any }): (string?, string?)
    if args.passcode ~= nil then
        if type(args.passcode) ~= "string" then
            return nil, "passcode must be a string"
        end
        if args.passcode == "" then
            return nil, "passcode must not be empty"
        end
        return args.passcode, nil
    end
    local payload = args.payload
    if type(payload) == "string" then
        local decoded, err = json.decode(payload)
        if err or type(decoded) ~= "table" then
            return nil, "payload must be a valid JSON object"
        end
        payload = decoded
    end
    if type(payload) == "table" then
        local pc = (payload :: { [string]: any }).passcode
        if type(pc) ~= "string" or pc == "" then
            return nil, "webhook payload is missing a non-empty passcode field"
        end
        return pc, nil
    end
    return nil, "either passcode or payload containing passcode is required"
end

-- Verifies a Figma Webhooks v2 passcode in constant time.
-- Returns { success = true, verified = boolean, error? = string } without
-- ever echoing the expected or provided passcode.
function M.verify_webhook_passcode(input: any): (any?, error?)
    if not security.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Figma webhook verification requires an authenticated caller" })
    end
    local args = type(input) == "table" and (input :: { [string]: any }) or {}
    local connection_id, cid_err = resolve_connection_id(args)
    if not connection_id then return nil, cid_err end

    local rctx, r_err = component.get_runtime_context(connection_id :: string, component.ACCESS.READ)
    if r_err then
        if errors.is(r_err, errors.NOT_FOUND) or errors.is(r_err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "Figma connection not found or inaccessible" })
        end
        return nil, r_err
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Figma connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }

    local is_oauth = cfg.access_token == nil
    if not is_oauth then
        if type(cfg.access_token) ~= "string" or trim(cfg.access_token) == "" then
            return nil, errors.new({ kind = errors.INVALID, message = "Figma connection has an invalid or empty access_token" })
        end
    else
        local opened, open_err = component.open(connection_id :: string, component.ACCESS.READ, OAUTH_CONTRACT)
        if open_err then
            if is_transient_error(open_err) then
                return nil, errors.new({
                    kind = errors.UNAVAILABLE,
                    retryable = true,
                    message = "Figma OAuth service temporarily unavailable: " .. tostring(open_err),
                })
            end
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Figma OAuth connection unavailable; reconnect Figma",
                details = { code = "needs_reauth" },
            })
        end
        if not opened or type((opened :: any).get_info) ~= "function" then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Figma OAuth connection unavailable; reconnect Figma",
                details = { code = "needs_reauth" },
            })
        end
        local info, info_err = (opened :: any):get_info({})
        if info_err then
            if is_transient_error(info_err) then
                return nil, errors.new({
                    kind = errors.UNAVAILABLE,
                    retryable = true,
                    message = "Figma OAuth connection info temporarily unavailable: " .. tostring(info_err),
                })
            end
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Figma OAuth connection unavailable; reconnect Figma",
                details = { code = "needs_reauth" },
            })
        end
        if type(info) ~= "table" or (info :: { [string]: any }).error ~= nil then
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                retryable = true,
                message = "Figma OAuth connection info unavailable",
            })
        end
        local it = info :: { [string]: any }
        if it.provider ~= "figma" then
            return nil, errors.new({ kind = errors.INVALID, message = "Figma OAuth connection provider mismatch" })
        end
        if it.connection_state == "needs_reauth" or it.connection_state == "disabled" then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Figma OAuth connection requires re-authorization",
                details = { code = "needs_reauth" },
            })
        end
    end

    local expected: string? = nil
    if cfg.webhook_passcode ~= nil then
        local valid_wp, wp_err = url_guard.validate_webhook_passcode(cfg.webhook_passcode)
        if wp_err then return nil, wp_err end
        expected = valid_wp
    elseif is_oauth then
        local ws_wp, ws_err = read_workspace_webhook_passcode()
        if ws_err then return nil, ws_err end
        expected = ws_wp
    end

    if not expected or expected == "" then
        return {
            success = false,
            valid = false,
            verified = false,
            error = "Figma webhook_passcode is not configured on this connection",
        }, nil
    end

    local provided, p_err = extract_provided_passcode(args)
    if not provided then
        return {
            success = false,
            valid = false,
            verified = false,
            error = p_err or "missing webhook passcode",
        }, nil
    end

    local matched = crypto.constant_time_compare(expected :: string, provided :: string) == true
    return {
        success = matched,
        valid = matched,
        verified = matched,
        error = not matched and "Figma webhook passcode mismatch" or nil,
    }, nil
end

return M
