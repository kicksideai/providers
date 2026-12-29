-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Secret-isolated Calendly webhook signature verifier.
-- Verifies Calendly-Webhook-Signature header format:
--   t=<unix_seconds>,v1=<hmac_sha256_hex(t .. "." .. payload, signing_key)>
-- with replay window tolerance check and crypto.constant_time_compare.
-- ZERO outbound HTTP client imports or HTTP egress policies; exclusive holder
-- of settings_admin_read so OAuth connections can resolve workspace
-- webhook_signing_key without exposing admin secrets to tools/sources/sink.

local contract = require("contract")
local crypto = require("crypto")
local hash = require("hash")
local security = require("security")
local time = require("time")
local base = require("base")
local component = require("component")

local M = {}
M._component = component
M._contract = contract

local OAUTH_CONTRACT = "kickside.oauth:oauth_connection_contract"
local SETTINGS_CONTRACT = "kickside.settings:settings"
local OAUTH_SETTINGS_NS = "kickside.calendly.oauth"
local DEFAULT_TOLERANCE_SECONDS = 300
local MAX_TOLERANCE_SECONDS = 600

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

-- Parses Calendly-Webhook-Signature header: t=<unix>,v1=<64-hex>
local function parse_signature_header(raw: string): (string?, number?, { string }?)
    local t_str: string? = nil
    local v1_sigs: { string } = {}
    for part in (raw .. ","):gmatch("([^,]*),") do
        local item = trim(part)
        if item ~= "" then
            local k, v = item:match("^([A-Za-z0-9_]+)=(.+)$")
            if k == "t" then
                if t_str ~= nil then return nil, nil, nil end
                local tv = trim(v)
                if not tv:match("^[0-9]+$") or #tv > 16 then return nil, nil, nil end
                t_str = tv
            elseif k == "v1" then
                local sv = string.lower(trim(v))
                if #sv ~= 64 or not sv:match("^[0-9a-f]+$") then return nil, nil, nil end
                v1_sigs[#v1_sigs + 1] = sv
            end
        end
    end
    if not t_str or #v1_sigs == 0 then
        return nil, nil, nil
    end
    local ts = tonumber(t_str)
    if not ts or ts <= 0 or ts ~= math.floor(ts) then
        return nil, nil, nil
    end
    return t_str, ts, v1_sigs
end

local function read_workspace_signing_key(): (string?, error?)
    local def, def_err = M._contract.get(SETTINGS_CONTRACT)
    if def_err or not def then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Calendly webhook settings unavailable: " .. tostring(def_err or "settings contract not found"),
        })
    end
    local inst, open_err = (def :: any):open()
    if open_err or not inst then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Calendly webhook settings unavailable: " .. tostring(open_err or "failed to open settings contract"),
        })
    end
    local res, get_err = inst:get({ namespace = OAUTH_SETTINGS_NS, key = "webhook_signing_key" })
    if get_err or type(res) ~= "table" then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Calendly webhook signing key read failed: " .. tostring(get_err or "invalid settings response"),
        })
    end
    local rt = res :: { [string]: any }
    if rt.success ~= true then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Calendly webhook signing key read failed: " .. tostring(rt.error or "access denied"),
        })
    end
    if type(rt.value) ~= "string" or trim(rt.value) == "" then
        return nil, invalid("Calendly webhook_signing_key is not configured")
    end
    return trim(rt.value), nil
end

local function resolve_signing_key(connection_id: string): (string?, error?)
    if not security.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Calendly webhook verification requires an authenticated caller" })
    end
    local cmp = M._component
    local rctx, err = cmp.get_runtime_context(connection_id, cmp.ACCESS.READ)
    if err then
        if errors.is(err, errors.NOT_FOUND) or errors.is(err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "Calendly connection not found or inaccessible" })
        end
        return nil, err
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Calendly connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }
    local is_oauth = cfg.access_token == nil

    if not is_oauth then
        if type(cfg.access_token) ~= "string" or trim(cfg.access_token) == "" then
            return nil, invalid("Calendly connection has an invalid or empty access_token")
        end
        if type(cfg.webhook_signing_key) ~= "string" or trim(cfg.webhook_signing_key) == "" then
            return nil, invalid("Calendly connection does not have webhook_signing_key configured")
        end
        return trim(cfg.webhook_signing_key), nil
    end

    -- Verify authoritative OAuth provider & connection_state via opened:get_info({})
    if type(cmp.open) ~= "function" then
        return nil, invalid("Calendly OAuth connection cannot be opened")
    end
    local opened, open_err = cmp.open(connection_id, cmp.ACCESS.READ, OAUTH_CONTRACT)
    if open_err then
        if is_transient_error(open_err) then
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                retryable = true,
                message = "Calendly OAuth service temporarily unavailable: " .. tostring(open_err),
            })
        end
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Calendly OAuth connection unavailable; reconnect Calendly",
            details = { code = "needs_reauth" },
        })
    end
    if not opened or type((opened :: any).get_info) ~= "function" then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Calendly OAuth connection unavailable; reconnect Calendly",
            details = { code = "needs_reauth" },
        })
    end
    local info, info_err = (opened :: any):get_info({})
    if info_err then
        if is_transient_error(info_err) then
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                retryable = true,
                message = "Calendly OAuth connection info temporarily unavailable: " .. tostring(info_err),
            })
        end
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Calendly OAuth connection unavailable; reconnect Calendly",
            details = { code = "needs_reauth" },
        })
    end
    if type(info) ~= "table" or (info :: { [string]: any }).error ~= nil then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Calendly OAuth connection info unavailable",
        })
    end
    local it = info :: { [string]: any }
    if it.provider ~= "calendly" then
        return nil, invalid("Calendly OAuth connection provider mismatch")
    end
    if it.connection_state == "needs_reauth" or it.connection_state == "disabled" then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Calendly OAuth connection requires re-authorization",
            details = { code = "needs_reauth" },
        })
    end

    if type(cfg.webhook_signing_key) == "string" and trim(cfg.webhook_signing_key) ~= "" then
        return trim(cfg.webhook_signing_key), nil
    end
    return read_workspace_signing_key()
end

-- Pure cryptographic check helper exposed for direct unit testing.
function M.verify_with_key(
    signing_key: string,
    payload: string,
    signature_header: string,
    tolerance_seconds: number?,
    now_unix: number?
): (any?, error?)
    if type(signing_key) ~= "string" or trim(signing_key) == "" then
        return nil, invalid("Calendly webhook_signing_key is required")
    end
    if type(payload) ~= "string" then
        return nil, invalid("Webhook payload must be a raw string")
    end
    if type(signature_header) ~= "string" or trim(signature_header) == "" then
        return {
            success = true,
            valid = false,
            reason = "missing_signature_header",
            algorithm = "hmac-sha256",
        }, nil
    end

    local tol = DEFAULT_TOLERANCE_SECONDS
    if tolerance_seconds ~= nil then
        if type(tolerance_seconds) ~= "number" or tolerance_seconds ~= tolerance_seconds
            or tolerance_seconds < 0 or tolerance_seconds > MAX_TOLERANCE_SECONDS then
            return nil, invalid("tolerance_seconds must be a number between 0 and " .. tostring(MAX_TOLERANCE_SECONDS))
        end
        tol = tolerance_seconds
    end

    local t_str, ts, v1_sigs = parse_signature_header(signature_header)
    if not t_str or not ts or not v1_sigs then
        return {
            success = true,
            valid = false,
            reason = "malformed_signature_header",
            algorithm = "hmac-sha256",
        }, nil
    end

    local now_sec = type(now_unix) == "number" and now_unix or time.now():unix()
    if math.abs(now_sec - (ts :: number)) > tol then
        return {
            success = true,
            valid = false,
            reason = "timestamp_outside_tolerance",
            algorithm = "hmac-sha256",
            timestamp = ts,
        }, nil
    end

    local signed_payload = (t_str :: string) .. "." .. payload
    local expected, h_err = hash.hmac_sha256(signed_payload, trim(signing_key))
    if h_err or type(expected) ~= "string" then
        return nil, errors.new({ kind = errors.INTERNAL, message = "Failed to compute HMAC-SHA256 webhook signature" })
    end
    local expected_lower = string.lower(expected :: string)

    local matched = false
    for _, provided in ipairs(v1_sigs :: { string }) do
        if crypto.constant_time_compare(expected_lower, provided) == true then
            matched = true
        end
    end

    return {
        success = true,
        valid = matched,
        reason = matched and nil or "signature_mismatch",
        algorithm = "hmac-sha256",
        timestamp = ts,
    }, nil
end

function M.verify_webhook_signature(args: any): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local conn_id, cid_err = base.component_id()
    if not conn_id then
        return nil, cid_err
    end
    local signing_key, key_err = resolve_signing_key(conn_id :: string)
    if not signing_key then return nil, key_err end

    -- NEVER honor caller-supplied now_unix on the live contract method; always
    -- enforce the real server clock (time.now():unix()) for replay protection.
    local sig = a.signature_header ~= nil and a.signature_header or a.signature
    return M.verify_with_key(
        signing_key :: string,
        a.payload,
        type(sig) == "string" and sig or "",
        a.tolerance_seconds,
        nil
    )
end

return M
