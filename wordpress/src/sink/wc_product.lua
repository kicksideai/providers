-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- kickside.data:writable sink for WooCommerce Products (wc_product_sink).
-- Delivery: at_most_once. Conforms strictly to round/write.lua classification:
--   * Pre-send read_only refusal -> permission_denied, retriable = false, scope = "connection"
--   * Post-2xx malformed/unconfirmable -> provider_unavailable, retriable = true, scope = "provider" (UNCERTAIN)
local api = require("api")
local output = require("output")
local transport = require("transport")
local types = require("types")
local wc = require("wc")
local writable = require("writable")

local M = {}

type Map = { [string]: unknown }

local function extract_dest_ref(req: Map): (boolean, unknown)
    if req.dest_ref ~= nil then return true, req.dest_ref end
    if type(req.dest_refs) == "table" then
        local slot = type(req.map_slot) == "string" and req.map_slot ~= "" and (req.map_slot :: string) or "default"
        local slot_entry = (req.dest_refs :: Map)[slot]
        if type(slot_entry) == "table" and (slot_entry :: Map).dest_ref ~= nil then
            return true, (slot_entry :: Map).dest_ref
        end
    end
    return false, nil
end

local function validate_dest_ref(raw: unknown, conn: types.Conn, origin: string): (integer?, types.WriteResult?)
    if type(raw) ~= "table" then
        return nil, writable.fail("WooCommerce product dest_ref must be an object", "conflict", false, "item")
    end
    local ref = raw :: Map
    if ref.entity ~= "wc_product"
        or ref.site ~= conn.site_url
        or ref.component_id ~= conn.component_id
        or ref.origin ~= origin then
        return nil, writable.fail("WooCommerce product dest_ref does not match this origin, site and connection", "conflict", false, "item")
    end
    local id = output.id(ref.id)
    if not id then
        return nil, writable.fail("WooCommerce product dest_ref.id must be a positive integer", "conflict", false, "item")
    end
    return id, nil
end

function M.write(req: unknown): types.WriteResult
    local r: Map = type(req) == "table" and (req :: Map) or {}
    local origin, origin_failed = writable.origin(r)
    if not origin then return origin_failed :: types.WriteResult end

    if r.sink_op ~= "upsert" or type(r.input) ~= "table" then
        return writable.fail("WooCommerce product upsert requires sink_op='upsert' and a product record input", "invalid_request", false, "item")
    end

    local config: Map = type(r.config) == "table" and (r.config :: Map) or {}
    local conn, conn_err = transport.bound(type(config.connection_id) == "string" and (config.connection_id :: string) or nil, true, "component_id")
    if not conn then return api.failure(nil, conn_err) end

    -- Pre-send wc_access_mode check: deterministic non-retriable connection refusal.
    if conn.wc_access_mode ~= "read_write" then
        return writable.fail(
            "WooCommerce connection is configured for read_only access; set wc_access_mode to read_write to permit product sink writes",
            "permission_denied",
            false,
            "connection"
        )
    end

    local has_ref, raw_ref = extract_dest_ref(r)
    local target_id: integer? = nil
    if has_ref then
        local valid_id, ref_fail = validate_dest_ref(raw_ref, conn, origin :: string)
        if ref_fail then return ref_fail end
        target_id = valid_id
    end

    local is_create = (target_id == nil)
    local body, body_err = wc.compile_product_body(conn, r.input :: Map, is_create)
    if not body then
        return writable.fail(body_err and body_err:message() or "Invalid WooCommerce product input", "invalid_request", false, "item")
    end

    local method = is_create and "POST" or "PUT"
    local path = is_create and "/products" or ("/products/" .. tostring(target_id))
    local deadline = type(r.deadline) == "string" and (r.deadline :: string) or nil

    local response, send_err = api.request_wc_json(conn, method, path, nil, body, deadline)
    if not response then
        return api.failure(nil, send_err)
    end
    if not response.success then
        if response.error_kind == types.ERROR_INVALID_RESPONSE then
            return writable.fail(
                "WooCommerce answered the product write with a non-JSON 2xx response",
                "provider_unavailable",
                true,
                "provider",
                { status_code = response.status_code, error_kind = response.error_kind }
            )
        end
        return api.failure(response, nil)
    end

    local projected = wc.project_product(conn, response.data)
    if not projected or (target_id ~= nil and projected.id ~= target_id) then
        -- Post-2xx ambiguous/malformed response: retriable provider_unavailable
        -- causes round/write.lua to preserve UNCERTAIN state for at_most_once delivery.
        return writable.fail(
            "WooCommerce answered the product write but its result could not be confirmed",
            "provider_unavailable",
            true,
            "provider",
            { status_code = response.status_code }
        )
    end

    local out_id = projected.id :: integer
    local ts = wc.validate_timestamp(projected.date_modified_gmt)
        or wc.validate_timestamp(projected.date_created_gmt)
        or "1970-01-01T00:00:00Z"
    local dest_version = ts .. ":" .. tostring(projected.version or "")

    return {
        success = true,
        result = is_create and "created" or "updated",
        dest_ref = {
            entity = "wc_product",
            id = out_id,
            site = conn.site_url,
            component_id = conn.component_id,
            origin = origin,
            sku = projected.sku,
            status = projected.status,
        },
        dest_version = dest_version,
    }
end

return M
