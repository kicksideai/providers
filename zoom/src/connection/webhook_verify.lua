-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Secret-isolated Zoom webhook signature verification and endpoint.url_validation
-- challenge helpers. Zero HTTP egress policies, zero service/api import.
-- settings_admin_read is attached ONLY to these two handlers so webhook_secret_token
-- is never reachable from tools, sources, sink, or live HTTP handlers.

local crypto = require("crypto")
local time = require("time")
local contract = require("contract")
local security = require("security")
local base = require("base")
local component = require("component")

local M = {}

local OAUTH_CONTRACT = "kickside.oauth:oauth_connection_contract"
local SETTINGS_CONTRACT = "kickside.settings:settings"
local OAUTH_SETTINGS_NS = "kickside.zoom.oauth"
local DEFAULT_REPLAY_WINDOW_SECONDS = 300
local MAX_REPLAY_WINDOW_SECONDS = 3600

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

local function is_transient_error(err: any): boolean
    return errors.is(err, errors.UNAVAILABLE)
        or errors.is(err, errors.TIMEOUT)
        or errors.is(err, errors.INTERNAL)
end

local function read_oauth_webhook_secret(): (string?, error?)
    local def, def_err = contract.get(SETTINGS_CONTRACT)
    if def_err or not def then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Zoom webhook settings unavailable: " .. tostring(def_err or "settings contract not found"),
        })
    end
    local inst, open_err = (def :: any):open()
    if open_err or not inst then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Zoom webhook settings unavailable: " .. tostring(open_err or "failed to open settings contract"),
        })
    end
    local res, get_err = inst:get({ namespace = OAUTH_SETTINGS_NS, key = "webhook_secret_token" })
    if get_err or type(res) ~= "table" then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Zoom webhook settings unavailable: " .. tostring(get_err or "invalid settings response"),
        })
    end
    local rt = res :: { [string]: any }
    if rt.success ~= true then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Zoom webhook secret read failed: " .. tostring(rt.error or "unknown error"),
        })
    end
    local secret = type(rt.value) == "string" and trim(rt.value) or ""
    if secret == "" then return nil, nil end
    return secret, nil
end

local function resolve_webhook_secret(connection_id: string): (string?, error?)
    if not security.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Zoom webhook verification requires an authenticated caller" })
    end
    local rctx, err = component.get_runtime_context(connection_id, component.ACCESS.READ)
    if err then
        if errors.is(err, errors.NOT_FOUND) or errors.is(err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "Zoom connection not found or inaccessible" })
        end
        return nil, err
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Zoom connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }
    local is_oauth = cfg.access_token == nil

    if not is_oauth then
        if type(cfg.access_token) ~= "string" or trim(cfg.access_token) == "" then
            return nil, invalid("Zoom connection has an invalid or empty access_token")
        end
        local secret = type(cfg.webhook_secret_token) == "string" and trim(cfg.webhook_secret_token) or ""
        if secret == "" then
            return nil, invalid("Zoom webhook_secret_token is not configured on this connection")
        end
        return secret, nil
    end

    -- OAuth connection: verify authoritative provider & state via opened:get_info({})
    local opened, open_err = component.open(connection_id, component.ACCESS.READ, OAUTH_CONTRACT)
    if open_err then
        if is_transient_error(open_err) then
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                retryable = true,
                message = "Zoom OAuth service temporarily unavailable: " .. tostring(open_err),
            })
        end
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Zoom OAuth connection unavailable; reconnect Zoom",
            details = { code = "needs_reauth" },
        })
    end
    if not opened or type((opened :: any).get_info) ~= "function" then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Zoom OAuth connection unavailable; reconnect Zoom",
            details = { code = "needs_reauth" },
        })
    end
    local info, info_err = (opened :: any):get_info({})
    if info_err then
        if is_transient_error(info_err) then
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                retryable = true,
                message = "Zoom OAuth connection info temporarily unavailable: " .. tostring(info_err),
            })
        end
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Zoom OAuth connection unavailable; reconnect Zoom",
            details = { code = "needs_reauth" },
        })
    end
    if type(info) ~= "table" or (info :: { [string]: any }).error ~= nil then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Zoom OAuth connection info unavailable",
        })
    end
    local it = info :: { [string]: any }
    if it.provider ~= "zoom" then
        return nil, invalid("Zoom OAuth connection provider mismatch")
    end
    if it.connection_state == "needs_reauth" or it.connection_state == "disabled" then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Zoom OAuth connection requires re-authorization",
            details = { code = "needs_reauth" },
        })
    end

    -- Prefer per-connection private_context secret if present, else workspace admin secret setting.
    local pc_secret = type(cfg.webhook_secret_token) == "string" and trim(cfg.webhook_secret_token) or ""
    if pc_secret ~= "" then
        return pc_secret, nil
    end
    local ws_secret, ws_err = read_oauth_webhook_secret()
    if ws_err then return nil, ws_err end
    if not ws_secret or ws_secret == "" then
        return nil, invalid("Zoom webhook_secret_token is not configured in workspace settings")
    end
    return ws_secret, nil
end

local function parse_timestamp_seconds(raw: any): (string?, number?)
    if type(raw) == "number" then
        if raw ~= math.floor(raw) or raw < 0 or raw > 4102444800 then return nil, nil end
        return string.format("%.0f", raw), raw
    end
    if type(raw) == "string" then
        local s = trim(raw)
        if not s:match("^[0-9]+$") or #s > 12 then return nil, nil end
        local n = tonumber(s)
        if not n or n ~= math.floor(n) or n < 0 or n > 4102444800 then return nil, nil end
        return s, n
    end
    return nil, nil
end

local function verify_with_secret(secret: string, args: { [string]: any }): ({ [string]: any }?, error?)
    local raw_body = args.raw_body ~= nil and args.raw_body or args.body
    if type(raw_body) ~= "string" then
        return nil, invalid("raw_body must be a string")
    end
    local signature = trim(args.signature)
    if signature == "" then
        return { success = true, valid = false, reason = "missing_signature" }, nil
    end
    local ts_str, ts_num = parse_timestamp_seconds(args.timestamp)
    if not ts_str or not ts_num then
        return { success = true, valid = false, reason = "invalid_timestamp" }, nil
    end

    local max_age = DEFAULT_REPLAY_WINDOW_SECONDS
    if args.max_age_seconds ~= nil then
        local ma = tonumber(args.max_age_seconds)
        if type(args.max_age_seconds) ~= "number" or not ma or ma ~= math.floor(ma) or ma < 1 or ma > MAX_REPLAY_WINDOW_SECONDS then
            return nil, invalid("max_age_seconds must be an integer between 1 and 3600")
        end
        max_age = ma
    end

    local now_sec = math.floor(time.now():unix_nano() / 1000000000)
    if math.abs(now_sec - (ts_num :: number)) > max_age then
        return {
            success = true,
            valid = false,
            reason = "timestamp_out_of_window",
            timestamp = ts_num,
        }, nil
    end

    local lower_sig = string.lower(signature)
    if #lower_sig ~= 67 or not lower_sig:match("^v0=[0-9a-f]+$") then
        return { success = true, valid = false, reason = "malformed_signature" }, nil
    end

    local message = "v0:" .. (ts_str :: string) .. ":" .. (raw_body :: string)
    local digest = crypto.hmac.sha256(secret, message)
    if type(digest) ~= "string" or digest == "" then
        return nil, errors.new({ kind = errors.INTERNAL, message = "Failed to compute HMAC-SHA256 webhook signature" })
    end
    local expected = "v0=" .. string.lower(digest)
    local ok = crypto.constant_time_compare(expected, lower_sig) == true
    return {
        success = true,
        valid = ok,
        reason = ok and "ok" or "signature_mismatch",
        timestamp = ts_num,
    }, nil
end

function M.verify_webhook_signature(args: any): (any?, error?)
    local id, id_err = base.component_id()
    if not id then return nil, id_err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local secret, s_err = resolve_webhook_secret(id)
    if not secret then return nil, s_err end
    return verify_with_secret(secret, a)
end

-- Computes Zoom endpoint.url_validation response:
--   encryptedToken = hex(HMAC-SHA256(webhook_secret_token, plainToken))
-- Strictly allowlists plain_token to ^[A-Za-z0-9_%-%+/=]+$ (forbidding ':', '{',
-- '}', '"', and any 'v0:<ts>:<body>' prefix) to prevent cross-protocol HMAC-SHA256
-- signing-oracle forgery of x-zm-signature headers.
function M.create_url_validation_response(args: any): (any?, error?)
    local id, id_err = base.component_id()
    if not id then return nil, id_err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local plain_token = a.plain_token ~= nil and a.plain_token or a.plainToken
    if type(plain_token) ~= "string" then
        return nil, invalid("plain_token must be a string")
    end
    if plain_token:find("[%c%s]") then
        return nil, invalid("plain_token must not contain whitespace or control characters")
    end
    local pt = trim(plain_token)
    if pt == "" or #pt > 256 then
        return nil, invalid("plain_token must be between 1 and 256 characters")
    end
    if not pt:match("^[A-Za-z0-9_%-%+/=]+$") then
        return nil, invalid("plain_token must match ^[A-Za-z0-9_\\-+/=]+$ (colons and JSON punctuation are forbidden)")
    end

    local secret, s_err = resolve_webhook_secret(id)
    if not secret then return nil, s_err end

    local encrypted = crypto.hmac.sha256(secret, pt)
    if type(encrypted) ~= "string" or encrypted == "" then
        return nil, errors.new({ kind = errors.INTERNAL, message = "Failed to compute Zoom URL validation encryptedToken" })
    end
    return {
        success = true,
        plainToken = pt,
        encryptedToken = string.lower(encrypted),
    }, nil
end

return M
