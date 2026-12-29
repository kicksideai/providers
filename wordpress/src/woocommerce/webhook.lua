-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Secret-isolated WooCommerce webhook signature verification (X-WC-Webhook-Signature)
-- and pure webhook payload normalizer. Zero HTTP client imports or egress policies.
local base64 = require("base64")
local component = require("component")
local crypto = require("crypto")
local ctx = require("ctx")
local hash = require("hash")
local json = require("json")
local trim = require("text_trim").trim

local M = {}
M._component = component

type Map = { [string]: unknown }
local MAX_PAYLOAD_BYTES = 2 * 1024 * 1024

local function header_lookup(headers: unknown, target: string): string?
    if type(headers) ~= "table" then return nil end
    local wanted = target:lower()
    for k, v in pairs(headers :: Map) do
        if type(k) == "string" and (k :: string):lower() == wanted then
            if type(v) == "string" then return trim(v :: string) end
            if type(v) == "table" then
                local first = (v :: { unknown })[1]
                if type(first) == "string" then return trim(first :: string) end
            end
            return nil
        end
    end
    return nil
end

local function load_webhook_secret(connection_id: unknown): (string?, error?)
    local bound = ctx.get("connection_id")
    if bound ~= nil and connection_id ~= nil and connection_id ~= bound then
        return nil, errors.new({ kind = errors.INVALID, message = "WordPress connection does not match its bound context" })
    end
    local id = bound or connection_id
    if type(id) ~= "string" or id == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "WordPress connection_id is required" })
    end
    local cmp = M._component
    local runtime_ctx, err = cmp.get_runtime_context(id :: string, cmp.ACCESS.READ)
    if err then return nil, errors.wrap(err, "read WordPress connection webhook secret") end
    if type(runtime_ctx) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce wc_webhook_secret is not configured on this connection" })
    end
    local secret = (runtime_ctx :: Map).wc_webhook_secret
    if type(secret) ~= "string" or trim(secret :: string) == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce wc_webhook_secret is not configured on this connection" })
    end
    return secret :: string, nil
end

function M.verify_signature(webhook_secret: string, payload: string, signature: unknown): (boolean, error?)
    if type(webhook_secret) ~= "string" or trim(webhook_secret) == "" then
        return false, errors.new({ kind = errors.INVALID, message = "WooCommerce wc_webhook_secret is required" })
    end
    if type(payload) ~= "string" or #payload > MAX_PAYLOAD_BYTES then
        return false, errors.new({ kind = errors.INVALID, message = "Webhook payload must be a string up to 2 MiB" })
    end
    if type(signature) ~= "string" then
        return false, errors.new({ kind = errors.INVALID, message = "Webhook signature must be a string" })
    end
    local provided = trim(signature :: string)
    if provided == "" then return false, nil end

    local raw_mac, h_err = hash.hmac_sha256(payload, webhook_secret, true)
    if h_err or type(raw_mac) ~= "string" then
        return false, errors.new({ kind = errors.INTERNAL, message = "Failed to compute WooCommerce HMAC-SHA256 signature" })
    end
    local expected_b64, b_err = base64.encode(raw_mac :: string)
    if b_err or type(expected_b64) ~= "string" then
        return false, errors.new({ kind = errors.INTERNAL, message = "Failed to base64-encode WooCommerce webhook signature" })
    end
    return crypto.constant_time_compare(expected_b64 :: string, provided) == true, nil
end

function M.normalize_wc_webhook_payload(args: unknown): (Map?, error?)
    if type(args) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "normalize_wc_webhook_payload arguments must be an object" })
    end
    local a = args :: Map
    local headers = a.headers
    local topic = header_lookup(headers, "x-wc-webhook-topic")
    local resource = header_lookup(headers, "x-wc-webhook-resource")
    local event = header_lookup(headers, "x-wc-webhook-event")
    local delivery_id = header_lookup(headers, "x-wc-webhook-delivery-id")
    local webhook_id = header_lookup(headers, "x-wc-webhook-id")
    local source = header_lookup(headers, "x-wc-webhook-source")

    if (not resource or not event) and type(topic) == "string" then
        local r_part, e_part = (topic :: string):match("^([%w_%-]+)%.([%w_%-]+)$")
        if r_part and e_part then
            resource = resource or r_part
            event = event or e_part
        end
    end

    local raw_payload = a.payload
    if type(raw_payload) == "string" then
        if #(raw_payload :: string) > MAX_PAYLOAD_BYTES then
            return nil, errors.new({ kind = errors.INVALID, message = "Webhook payload exceeds 2 MiB limit" })
        end
        local ping_id = (raw_payload :: string):match("^webhook_id=(%d+)$")
        if ping_id then
            return {
                success = true,
                is_ping = true,
                webhook_id = math.tointeger(tonumber(ping_id)),
                topic = topic,
                resource = resource,
                event = event,
                delivery_id = delivery_id,
                source = source,
            }, nil
        end
        local decoded, d_err = json.decode(raw_payload :: string)
        if d_err or type(decoded) ~= "table" then
            return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce webhook payload is not valid JSON object" })
        end
        raw_payload = decoded
    elseif type(raw_payload) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "Webhook payload must be a JSON string or object" })
    end

    local data = raw_payload :: Map
    local entity_id = type(data.id) == "number" and math.tointeger(data.id) or nil
    if entity_id ~= nil and (entity_id :: integer) <= 0 then entity_id = nil end
    local status = type(data.status) == "string" and (data.status :: string) or nil
    local updated_at = type(data.date_modified_gmt) == "string" and (data.date_modified_gmt :: string)
        or (type(data.date_created_gmt) == "string" and (data.date_created_gmt :: string) or nil)

    return {
        success = true,
        is_ping = false,
        topic = topic,
        resource = resource,
        event = event,
        delivery_id = delivery_id,
        webhook_id = webhook_id and math.tointeger(tonumber(webhook_id)) or nil,
        source = source,
        entity_id = entity_id,
        status = status,
        updated_at = updated_at,
        payload = data,
    }, nil
end

function M.verify_wc_webhook_signature(args: unknown): (Map?, error?)
    if type(args) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "verify_wc_webhook_signature arguments must be an object" })
    end
    local a = args :: Map
    if type(a.payload) ~= "string" then
        return nil, errors.new({ kind = errors.INVALID, message = "payload must be a raw string" })
    end
    local signature = a.signature
    if signature == nil and type(a.headers) == "table" then
        signature = header_lookup(a.headers, "x-wc-webhook-signature")
    end
    if type(signature) ~= "string" then
        return nil, errors.new({ kind = errors.INVALID, message = "signature (X-WC-Webhook-Signature) must be a string" })
    end

    local secret, s_err = load_webhook_secret(a.connection_id)
    if s_err or not secret then return nil, s_err end

    local valid, v_err = M.verify_signature(secret :: string, a.payload :: string, signature)
    if v_err then return nil, v_err end

    local out: Map = {
        success = true,
        valid = valid,
    }
    if valid and a.normalize == true then
        local normalized, n_err = M.normalize_wc_webhook_payload({ payload = a.payload, headers = a.headers })
        if not n_err and normalized then
            out.normalized = normalized
        end
    end
    return out, nil
end

return M
