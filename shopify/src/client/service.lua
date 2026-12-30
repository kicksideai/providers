-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped Shopify service enforcing caller authentication, component
-- READ/WRITE ACLs, strict NOT_FOUND hiding (preserving transient storage errors),
-- exact 64-bit Shopify ID preservation (zero float64 tonumber conversion),
-- fail-closed 2xx response shape validation, server-side read_only refusal,
-- strict input type validation, confirm=true on high-impact mutations,
-- application-level pre-flight deduplication and order-currency + max_refund_amount
-- guardrails on cancel_order/create_refund, and constant-time Base64 HMAC-SHA256.

local security = require("security")
local component = require("component")
local hash = require("hash")
local base64 = require("base64")
local url_guard = require("url_guard")
local api = require("api")
local sales = require("sales")

local M = {}
M._component = component
M._api = api

local LOCATIONS_PER_REQUEST = 50
local DEFAULT_MAX_REFUND_AMOUNT = 500
local DEFAULT_TIMEOUT_SECONDS = 20
local MAX_SUMMARY_PAGES = 4
local MAX_REFUND_DEDUP_PAGES = 10

local VALID_CANCEL_REASONS: { [string]: boolean } = {
    customer = true,
    fraud = true,
    inventory = true,
    declined = true,
    other = true,
}

local VALID_PRODUCT_STATUSES: { [string]: boolean } = {
    active = true,
    archived = true,
    draft = true,
}

local VALID_ORDER_STATUSES: { [string]: boolean } = {
    any = true,
    open = true,
    closed = true,
    cancelled = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

local function invalid_response(status: number?, msg: string, unrepeatable: boolean?): { [string]: any }
    return {
        success = false,
        status_code = status or 200,
        error_code = "invalid_response",
        retryable = unrepeatable ~= true,
        error = msg,
    }
end

local function is_json_array(v: any): boolean
    if type(v) ~= "table" then return false end
    local t = v :: { [any]: any }
    local n = #t
    local count = 0
    for k, _ in pairs(t) do
        count = count + 1
        if type(k) ~= "number" or k < 1 or k > n or k ~= math.floor(k) then
            return false
        end
    end
    return count == n
end

-- Orders positive decimal ID strings by value without float conversion.
local function id_after(id: string, other: string): boolean
    if #id ~= #other then return #id > #other end
    return id > other
end

local function parse_int_range(raw: any, label: string, min_val: number, max_val: number): (number?, error?)
    if type(raw) == "boolean" then
        return nil, invalid(label .. " must be an integer between " .. tostring(min_val) .. " and " .. tostring(max_val))
    end
    local n = tonumber(raw)
    if not n or n ~= n or n == math.huge or n == -math.huge or n ~= math.floor(n) or n < min_val or n > max_val then
        return nil, invalid(label .. " must be an integer between " .. tostring(min_val) .. " and " .. tostring(max_val))
    end
    return math.floor(n), nil
end

local function parse_optional_string(raw: any, label: string, max_len: number?): (string?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a string")
    end
    local v = trim(raw)
    if v == "" then return nil, nil end
    if max_len and #v > max_len then
        return nil, invalid(label .. " exceeds maximum length of " .. tostring(max_len))
    end
    return v, nil
end

local function parse_optional_bool(raw: any, label: string): (boolean?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "boolean" then
        return nil, invalid(label .. " must be a boolean")
    end
    return raw, nil
end

local function clamp_timeout_seconds(v: any): number
    local n = tonumber(v)
    if not n or n ~= n then return DEFAULT_TIMEOUT_SECONDS end
    if n < 5 then return 5 end
    if n > 120 then return 120 end
    return math.floor(n)
end

-- Shallow-copies an array of objects, converting specified numeric Shopify ID fields
-- into exact 64-bit JSON integer literals via api.int64 without float64 loss.
-- Returns api.empty_array() when the input array is empty so JSON serialization
-- always emits "[]" rather than "{}".
local function box_nested_ids(list: { any }, id_fields: { string }, list_label: string): (any?, error?)
    if #list == 0 then
        return M._api.empty_array(), nil
    end
    local out: { any } = {}
    for idx, entry in ipairs(list) do
        if type(entry) ~= "table" or is_json_array(entry) then
            return nil, invalid(list_label .. "[" .. tostring(idx) .. "] must be an object")
        end
        local copy: { [string]: any } = {}
        for k, v in pairs(entry :: { [string]: any }) do
            copy[k] = v
        end
        for _, field in ipairs(id_fields) do
            if copy[field] ~= nil then
                local valid_id, id_err = url_guard.validate_numeric_id(copy[field], list_label .. "." .. field)
                if not valid_id then return nil, id_err end
                copy[field] = M._api.int64(valid_id :: string)
            end
        end
        out[idx] = copy
    end
    return out, nil
end

local function load_connection(connection_id: any, write: boolean): (any?, error?)
    if not security.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Shopify requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or connection_id == "" then
        return nil, invalid("Shopify connection_id is required")
    end
    local cmp = M._component
    local required = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, err = cmp.get_runtime_context(connection_id, required)
    if err then
        if errors.is(err, errors.NOT_FOUND) or errors.is(err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "Shopify connection not found or inaccessible" })
        end
        return nil, err
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Shopify connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }
    local shop_domain, d_err = url_guard.validate_shop_domain(cfg.shop_domain)
    if not shop_domain then
        return nil, d_err
    end
    local access_token = type(cfg.access_token) == "string" and trim(cfg.access_token) or ""
    if access_token == "" then
        return nil, invalid("Shopify connection is missing an access_token")
    end
    local api_version, v_err = url_guard.validate_api_version(cfg.api_version)
    if not api_version then
        return nil, v_err
    end

    local access_mode = cfg.access_mode == "read_write" and "read_write" or "read_only"
    if write and access_mode ~= "read_write" then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Connection is configured in read-only mode" })
    end

    local max_refund = DEFAULT_MAX_REFUND_AMOUNT
    local max_refund_raw: any = tostring(DEFAULT_MAX_REFUND_AMOUNT)
    if cfg.max_refund_amount ~= nil and cfg.max_refund_amount ~= "" then
        local parsed = tonumber(cfg.max_refund_amount)
        if not parsed or parsed ~= parsed or parsed == math.huge or parsed <= 0 then
            return nil, invalid("Connection max_refund_amount must be a positive number")
        end
        max_refund = parsed
        max_refund_raw = cfg.max_refund_amount
    end

    local webhook_secret = type(cfg.webhook_secret) == "string" and trim(cfg.webhook_secret) or ""

    return {
        connection_id = connection_id,
        shop_domain = shop_domain :: string,
        access_token = access_token,
        api_version = api_version :: string,
        access_mode = access_mode,
        max_refund_amount = max_refund,
        max_refund_amount_raw = max_refund_raw,
        webhook_secret = webhook_secret,
        timeout_seconds = clamp_timeout_seconds(cfg.timeout_seconds),
    }, nil
end

-- Validates connection configuration (credentials, shop_domain, api_version, access_mode,
-- max_refund_amount) and host endpoint_api override without exposing secrets.
function M.validate_connection(connection_id: any, write: boolean): (boolean, error?)
    local conn, err = load_connection(connection_id, write)
    if not conn then return false, err end
    local _, u_err = url_guard.build_admin_url(conn.shop_domain, conn.api_version, "/products.json", nil)
    if u_err then return false, u_err end
    return true, nil
end

local function normalize_shop(raw: any): { [string]: any }
    local s = type(raw) == "table" and (raw :: { [string]: any }) or {}
    return {
        id = s.id ~= nil and tostring(s.id) or "",
        name = type(s.name) == "string" and s.name or "",
        email = type(s.email) == "string" and s.email or nil,
        domain = type(s.domain) == "string" and s.domain or nil,
        myshopify_domain = type(s.myshopify_domain) == "string" and s.myshopify_domain or nil,
        currency = type(s.currency) == "string" and s.currency or nil,
        money_format = type(s.money_format) == "string" and s.money_format or nil,
        plan_name = type(s.plan_name) == "string" and s.plan_name or nil,
        country_code = type(s.country_code) == "string" and s.country_code or nil,
        iana_timezone = type(s.iana_timezone) == "string" and s.iana_timezone or nil,
    }
end

local function normalize_product(raw: any): { [string]: any }
    local p = type(raw) == "table" and (raw :: { [string]: any }) or {}
    local variants: { any } = {}
    if type(p.variants) == "table" then
        for _, v in ipairs(p.variants :: { any }) do
            if type(v) == "table" then
                local vt = v :: { [string]: any }
                variants[#variants + 1] = {
                    id = vt.id ~= nil and tostring(vt.id) or "",
                    title = type(vt.title) == "string" and vt.title or nil,
                    sku = type(vt.sku) == "string" and vt.sku or nil,
                    price = vt.price ~= nil and tostring(vt.price) or nil,
                    inventory_item_id = vt.inventory_item_id ~= nil and tostring(vt.inventory_item_id) or nil,
                    inventory_quantity = tonumber(vt.inventory_quantity),
                }
            end
        end
    end
    return {
        id = p.id ~= nil and tostring(p.id) or "",
        title = type(p.title) == "string" and p.title or "",
        handle = type(p.handle) == "string" and p.handle or nil,
        body_html = type(p.body_html) == "string" and p.body_html or nil,
        vendor = type(p.vendor) == "string" and p.vendor or nil,
        product_type = type(p.product_type) == "string" and p.product_type or nil,
        status = type(p.status) == "string" and p.status or nil,
        tags = type(p.tags) == "string" and p.tags or "",
        variants = variants,
        created_at = type(p.created_at) == "string" and p.created_at or nil,
        updated_at = type(p.updated_at) == "string" and p.updated_at or nil,
    }
end

local function normalize_order(raw: any): { [string]: any }
    local o = type(raw) == "table" and (raw :: { [string]: any }) or {}
    local cust = type(o.customer) == "table" and (o.customer :: { [string]: any }) or nil
    return {
        id = o.id ~= nil and tostring(o.id) or "",
        name = type(o.name) == "string" and o.name or nil,
        order_number = tonumber(o.order_number),
        email = type(o.email) == "string" and o.email or (cust and type(cust.email) == "string" and cust.email or nil),
        currency = type(o.currency) == "string" and o.currency or nil,
        total_price = o.total_price ~= nil and tostring(o.total_price) or nil,
        subtotal_price = o.subtotal_price ~= nil and tostring(o.subtotal_price) or nil,
        total_discounts = o.total_discounts ~= nil and tostring(o.total_discounts) or nil,
        total_tax = o.total_tax ~= nil and tostring(o.total_tax) or nil,
        financial_status = type(o.financial_status) == "string" and o.financial_status or nil,
        fulfillment_status = type(o.fulfillment_status) == "string" and o.fulfillment_status or nil,
        note = type(o.note) == "string" and o.note or nil,
        tags = type(o.tags) == "string" and o.tags or "",
        customer_id = cust and cust.id ~= nil and tostring(cust.id) or nil,
        line_items = type(o.line_items) == "table" and o.line_items or {},
        fulfillments = type(o.fulfillments) == "table" and o.fulfillments or {},
        refunds = type(o.refunds) == "table" and o.refunds or {},
        cancelled_at = type(o.cancelled_at) == "string" and o.cancelled_at or nil,
        cancel_reason = type(o.cancel_reason) == "string" and o.cancel_reason or nil,
        created_at = type(o.created_at) == "string" and o.created_at or nil,
        updated_at = type(o.updated_at) == "string" and o.updated_at or nil,
    }
end

local function normalize_customer(raw: any): { [string]: any }
    local c = type(raw) == "table" and (raw :: { [string]: any }) or {}
    return {
        id = c.id ~= nil and tostring(c.id) or "",
        email = type(c.email) == "string" and c.email or nil,
        first_name = type(c.first_name) == "string" and c.first_name or nil,
        last_name = type(c.last_name) == "string" and c.last_name or nil,
        phone = type(c.phone) == "string" and c.phone or nil,
        state = type(c.state) == "string" and c.state or nil,
        orders_count = tonumber(c.orders_count),
        total_spent = c.total_spent ~= nil and tostring(c.total_spent) or nil,
        currency = type(c.currency) == "string" and c.currency or nil,
        tags = type(c.tags) == "string" and c.tags or "",
        created_at = type(c.created_at) == "string" and c.created_at or nil,
        updated_at = type(c.updated_at) == "string" and c.updated_at or nil,
    }
end

local function normalize_inventory_level(raw: any): { [string]: any }
    local lv = type(raw) == "table" and (raw :: { [string]: any }) or {}
    local loc_id = lv.location_id ~= nil and tostring(lv.location_id) or ""
    local item_id = lv.inventory_item_id ~= nil and tostring(lv.inventory_item_id) or ""
    return {
        id = (loc_id ~= "" and item_id ~= "") and (loc_id .. ":" .. item_id) or "",
        inventory_item_id = item_id,
        location_id = loc_id,
        available = tonumber(lv.available),
        updated_at = type(lv.updated_at) == "string" and lv.updated_at or nil,
    }
end

local function require_confirm(args: { [string]: any }, op_name: string): error?
    if args.confirm ~= true then
        return invalid("Explicit confirmation (confirm: true) is required for Shopify " .. op_name)
    end
    return nil
end

local function require_confirm_and_idempotency(args: { [string]: any }, op_name: string): (string?, error?)
    local c_err = require_confirm(args, op_name)
    if c_err then return nil, c_err end
    return url_guard.validate_idempotency_key(args.idempotency_key)
end

-- Branchless constant-time string comparison for Base64 HMAC-SHA256 digests.
local function constant_time_equals(a: string, b: string): boolean
    local len_a = #a
    local len_b = #b
    local len_diff = len_a - len_b
    local acc = len_diff * len_diff
    local max_len = len_a > len_b and len_a or len_b
    for i = 1, max_len do
        local ca = i <= len_a and (string.byte(a, i) or 0) or 0
        local cb = i <= len_b and (string.byte(b, i) or 0) or 0
        local d = ca - cb
        acc = acc + (d * d)
    end
    return acc == 0 and len_a > 0
end

local function check_refund_ceiling_minor(conn: any, amount_minor: number, currency: string?): error?
    if amount_minor <= 0 or amount_minor ~= amount_minor or amount_minor == math.huge then
        return invalid("Refund amount must be greater than 0")
    end
    local ceiling_raw = conn.max_refund_amount_raw ~= nil and conn.max_refund_amount_raw or conn.max_refund_amount
    local ceiling_minor = sales.parse_exact_minor(ceiling_raw, currency, false)
    if not ceiling_minor then
        -- Conservative floor when connection ceiling has finer precision than the order's currency
        local ceiling_num = tonumber(conn.max_refund_amount) or DEFAULT_MAX_REFUND_AMOUNT
        local decimals = sales.currency_decimals(currency)
        local scale = decimals == 0 and 1 or (decimals == 3 and 1000 or 100)
        ceiling_minor = math.floor(ceiling_num * scale)
    end
    if amount_minor > (ceiling_minor :: number) then
        return invalid(string.format(
            "Refund amount (%s) exceeds connection max_refund_amount guardrail (%s)",
            sales.format_minor(amount_minor, currency),
            sales.format_minor(ceiling_minor :: number, currency)
        ))
    end
    return nil
end

local function check_order_currency(requested_currency: string?, order_currency: any): error?
    local ord_cur = type(order_currency) == "string" and trim(order_currency):upper() or ""
    if requested_currency and requested_currency ~= "" then
        if ord_cur == "" then
            return invalid("Order currency is missing; cannot verify requested currency (" .. requested_currency .. ") against max_refund_amount guardrail")
        end
        if requested_currency:upper() ~= ord_cur then
            return invalid(string.format(
                "Requested currency (%s) does not match order currency (%s); refusing cross-currency refund/cancel under max_refund_amount guardrail",
                requested_currency:upper(), ord_cur
            ))
        end
    end
    return nil
end

local function extract_object(res: any, key: string, req_field: string?, unrepeatable: boolean?): ({ [string]: any }?, { [string]: any }?)
    if type(res.data) ~= "table" then
        return nil, invalid_response(res.status_code, "Shopify returned a non-object payload for " .. key, unrepeatable)
    end
    local obj = (res.data :: { [string]: any })[key]
    if type(obj) ~= "table" or is_json_array(obj) then
        return nil, invalid_response(res.status_code, "Shopify response missing '" .. key .. "' object", unrepeatable)
    end
    local ot = obj :: { [string]: any }
    if req_field and (ot[req_field] == nil or tostring(ot[req_field]) == "") then
        return nil, invalid_response(res.status_code, "Shopify '" .. key .. "' object missing required '" .. req_field .. "'", unrepeatable)
    end
    return ot, nil
end

local function extract_array(res: any, key: string): ({ any }?, { [string]: any }?)
    if type(res.data) ~= "table" then
        return nil, invalid_response(res.status_code, "Shopify returned a non-object payload for " .. key)
    end
    local rows = (res.data :: { [string]: any })[key]
    if not is_json_array(rows) then
        return nil, invalid_response(res.status_code, "Shopify response missing '" .. key .. "' array")
    end
    return rows :: { any }, nil
end

function M.test_connection(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local res, r_err = M._api.get(conn, "/shop.json", nil, deadline)
    if not res then return nil, r_err end
    if not res.success then
        return { success = false, error = tostring(res.error or "Shopify shop verification failed") }, nil
    end
    local raw_shop, shape_err = extract_object(res, "shop", "id")
    if shape_err then
        return { success = false, error = tostring(shape_err.error) }, nil
    end
    return {
        success = true,
        details = {
            shop = normalize_shop(raw_shop),
            shop_domain = conn.shop_domain,
            api_version = conn.api_version,
            access_mode = conn.access_mode,
            max_refund_amount = conn.max_refund_amount,
        },
    }, nil
end

local function matches_query(row: { [string]: any }, q_lower: string): boolean
    if q_lower == "" then return true end
    local id_s = tostring(row.id or ""):lower()
    local name_s = tostring(row.name or ""):lower()
    local handle_s = tostring(row.handle or ""):lower()
    return id_s:find(q_lower, 1, true) ~= nil
        or name_s:find(q_lower, 1, true) ~= nil
        or (handle_s ~= "" and handle_s:find(q_lower, 1, true) ~= nil)
end

function M.discover_resources(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    if args ~= nil and type(args) ~= "table" then
        return { success = false, error = "discover_resources arguments must be an object" }, nil
    end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local kind: string? = nil
    if a.type ~= nil then
        if type(a.type) ~= "string" then
            return { success = false, error = "type must be a string" }, nil
        end
        local t = trim(a.type):lower()
        if t ~= "" then
            if t == "location" or t == "shopify_location" then
                kind = "location"
            elseif t == "collection" or t == "shopify_collection" then
                kind = "collection"
            else
                return { success = true, resources = {} }, nil
            end
        end
    end

    local q_lower = ""
    if a.q ~= nil then
        if type(a.q) ~= "string" then
            return { success = false, error = "q must be a string" }, nil
        end
        q_lower = trim(a.q):lower()
    end

    local limit: number? = nil
    if a.limit ~= nil then
        local lim, l_err = parse_int_range(a.limit, "limit", 1, 1000)
        if not lim then
            return { success = false, error = tostring(l_err) }, nil
        end
        limit = lim
    end

    local want_locations = (kind == nil or kind == "location")
    local want_collections = (kind == nil or kind == "collection")

    local resources: { any } = {}
    local succeeded = 0
    local forbidden_count = 0
    local last_error: string? = nil

    if want_locations then
        local loc_res, l_err = M._api.get(conn, "/locations.json", nil, deadline)
        if not loc_res then return nil, l_err end
        if loc_res.success then
            local locs, shape_err = extract_array(loc_res, "locations")
            if shape_err then
                return {
                    success = false,
                    error = tostring(shape_err.error or "Invalid Shopify locations response"),
                }, nil
            end
            succeeded = succeeded + 1
            for _, loc in ipairs(locs :: { any }) do
                if type(loc) == "table" then
                    local lt = loc :: { [string]: any }
                    local row: { [string]: any } = {
                        type = "shopify_location",
                        id = lt.id ~= nil and tostring(lt.id) or "",
                        name = type(lt.name) == "string" and lt.name or "",
                        selectable = true,
                        active = lt.active == true,
                        country_code = type(lt.country_code) == "string" and lt.country_code or nil,
                    }
                    if matches_query(row, q_lower) then
                        resources[#resources + 1] = row
                    end
                end
            end
        elseif loc_res.status_code == 403 then
            forbidden_count = forbidden_count + 1
            last_error = tostring(loc_res.error or "Missing read_locations scope (HTTP 403)")
        else
            return { success = false, error = tostring(loc_res.error or "Failed to discover Shopify locations") }, nil
        end
    end

    if want_collections then
        for _, col_spec in ipairs({
            { path = "/custom_collections.json", key = "custom_collections", kind = "custom" },
            { path = "/smart_collections.json", key = "smart_collections", kind = "smart" },
        }) do
            local page_info: string? = nil
            repeat
                local col_res, c_err = M._api.get(conn, col_spec.path, { limit = "250", page_info = page_info }, deadline)
                if not col_res then return nil, c_err end
                if col_res.success then
                    local rows, shape_err = extract_array(col_res, col_spec.key)
                    if shape_err then
                        return {
                            success = false,
                            error = tostring(shape_err.error or ("Invalid Shopify " .. col_spec.key .. " response")),
                        }, nil
                    end
                    if page_info == nil then succeeded = succeeded + 1 end
                    for _, col in ipairs(rows :: { any }) do
                        if type(col) == "table" then
                            local ct = col :: { [string]: any }
                            local row: { [string]: any } = {
                                type = "shopify_collection",
                                collection_kind = col_spec.kind,
                                id = ct.id ~= nil and tostring(ct.id) or "",
                                name = type(ct.title) == "string" and ct.title or "",
                                handle = type(ct.handle) == "string" and ct.handle or nil,
                                selectable = true,
                            }
                            if matches_query(row, q_lower) then
                                resources[#resources + 1] = row
                            end
                        end
                    end
                    page_info = col_res.next_page_info
                elseif col_res.status_code == 403 then
                    forbidden_count = forbidden_count + 1
                    last_error = tostring(col_res.error or "Missing read_products scope for collections (HTTP 403)")
                    page_info = nil
                else
                    return {
                        success = false,
                        error = tostring(col_res.error or ("Failed to discover Shopify " .. col_spec.key)),
                    }, nil
                end
            until page_info == nil
        end
    end

    if succeeded == 0 then
        if forbidden_count > 0 then
            return {
                success = false,
                error = "Shopify access token lacks read permissions for locations and collections (HTTP 403)",
            }, nil
        end
        return {
            success = false,
            error = last_error or "Failed to discover Shopify resources",
        }, nil
    end

    if limit and #resources > limit then
        local trimmed: { any } = {}
        for i = 1, limit do
            trimmed[i] = resources[i]
        end
        resources = trimmed
    end

    return { success = true, resources = resources }, nil
end

function M.get_shop(connection_id: any, _args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local res, r_err = M._api.get(conn, "/shop.json", nil, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw_shop, shape_err = extract_object(res, "shop", "id")
    if shape_err then return shape_err, nil end
    return { success = true, shop = normalize_shop(raw_shop) }, nil
end

function M.list_products(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    if args ~= nil and type(args) ~= "table" then return nil, invalid("list_products arguments must be an object") end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local limit = 50
    if a.limit ~= nil then
        local parsed_lim, l_err = parse_int_range(a.limit, "limit", 1, 250)
        if not parsed_lim then return nil, l_err end
        limit = parsed_lim :: number
    end
    local params: { [string]: string? } = { limit = tostring(limit) }

    if a.page_info ~= nil and a.page_info ~= "" then
        local pi, pi_err = url_guard.validate_page_info(a.page_info)
        if not pi then return nil, pi_err end
        params.page_info = pi
    else
        local status, st_err = parse_optional_string(a.status, "status", 32)
        if st_err then return nil, st_err end
        if status then
            if not VALID_PRODUCT_STATUSES[status] then
                return nil, invalid("status must be active, archived, or draft")
            end
            params.status = status
        end
        local vendor, v_err = parse_optional_string(a.vendor, "vendor", 255)
        if v_err then return nil, v_err end
        if vendor then params.vendor = vendor end

        local ptype, pt_err = parse_optional_string(a.product_type, "product_type", 255)
        if pt_err then return nil, pt_err end
        if ptype then params.product_type = ptype end

        if a.collection_id ~= nil and a.collection_id ~= "" then
            local cid, c_err = url_guard.validate_numeric_id(a.collection_id, "collection_id")
            if not cid then return nil, c_err end
            params.collection_id = cid
        end

        local umin, u_err = parse_optional_string(a.updated_at_min, "updated_at_min", 64)
        if u_err then return nil, u_err end
        if umin then params.updated_at_min = umin end
    end

    local res, r_err = M._api.get(conn, "/products.json", params, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local rows, shape_err = extract_array(res, "products")
    if shape_err then return shape_err, nil end
    local products: { any } = {}
    for _, row in ipairs(rows :: { any }) do
        if type(row) == "table" then products[#products + 1] = normalize_product(row) end
    end
    return {
        success = true,
        products = products,
        next_page_info = res.next_page_info,
    }, nil
end

function M.get_product(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    if type(args) ~= "table" then return nil, invalid("get_product arguments must be an object") end
    local a = args :: { [string]: any }
    local product_id, id_err = url_guard.validate_numeric_id(a.product_id, "product_id")
    if not product_id then return nil, id_err end
    local res, r_err = M._api.get(conn, "/products/" .. (product_id :: string) .. ".json", nil, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw, shape_err = extract_object(res, "product", "id")
    if shape_err then return shape_err, nil end
    return { success = true, product = normalize_product(raw) }, nil
end

function M.list_inventory_levels(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    if args ~= nil and type(args) ~= "table" then return nil, invalid("list_inventory_levels arguments must be an object") end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local limit = 50
    if a.limit ~= nil then
        local parsed_lim, l_err = parse_int_range(a.limit, "limit", 1, 250)
        if not parsed_lim then return nil, l_err end
        limit = parsed_lim :: number
    end
    local params: { [string]: string? } = { limit = tostring(limit) }

    -- A listing over every location spans several location chunks; its token is
    -- "<last location id of the chunk>~<Shopify page_info within the chunk>".
    local chunk_end: string? = nil
    local page_info = a.page_info
    local after = "0"
    if type(page_info) == "string" then
        local last_id, inner = page_info:match("^(%d+)~(.*)$")
        if last_id then
            after, page_info = last_id, inner
            if inner ~= "" then chunk_end = last_id end
        end
    end

    local has_filter = false
    if page_info ~= nil and page_info ~= "" then
        local pi, pi_err = url_guard.validate_page_info(page_info)
        if not pi then return nil, pi_err end
        params.page_info = pi
    else
        if a.location_ids ~= nil and a.location_ids ~= "" then
            local csv, l_err = url_guard.validate_id_list(a.location_ids, "location_ids", LOCATIONS_PER_REQUEST)
            if not csv then return nil, l_err end
            params.location_ids = csv
            has_filter = true
        end
        if a.inventory_item_ids ~= nil and a.inventory_item_ids ~= "" then
            local csv, i_err = url_guard.validate_id_list(a.inventory_item_ids, "inventory_item_ids", 50)
            if not csv then return nil, i_err end
            params.inventory_item_ids = csv
            has_filter = true
        end
        local umin, u_err = parse_optional_string(a.updated_at_min, "updated_at_min", 64)
        if u_err then return nil, u_err end
        if umin then params.updated_at_min = umin end
    end

    -- Shopify requires location_ids or inventory_item_ids; cover every location if both are omitted.
    local more_locations = chunk_end ~= nil
    if not has_filter and params.page_info == nil then
        local loc_res, loc_err = M._api.get(conn, "/locations.json", nil, deadline)
        if not loc_res then return nil, loc_err end
        if not loc_res.success then return loc_res, nil end
        local locs, shape_err = extract_array(loc_res, "locations")
        if shape_err then return shape_err, nil end
        local ids: { string } = {}
        for _, loc in ipairs(locs :: { any }) do
            if type(loc) == "table" and (loc :: { [string]: any }).id ~= nil then
                local lid = url_guard.validate_numeric_id((loc :: { [string]: any }).id, "location_id")
                if lid and id_after(lid, after) then ids[#ids + 1] = lid end
            end
        end
        if #ids == 0 then
            return { success = true, inventory_levels = {}, next_page_info = nil }, nil
        end
        table.sort(ids, function(x: string, y: string): boolean return id_after(y, x) end)
        more_locations = #ids > LOCATIONS_PER_REQUEST
        local count = math.min(#ids, LOCATIONS_PER_REQUEST)
        params.location_ids = table.concat(ids, ",", 1, count)
        if more_locations then chunk_end = ids[count] end
    end

    local res, r_err = M._api.get(conn, "/inventory_levels.json", params, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local rows, shape_err = extract_array(res, "inventory_levels")
    if shape_err then return shape_err, nil end
    local levels: { any } = {}
    for _, row in ipairs(rows :: { any }) do
        if type(row) == "table" then levels[#levels + 1] = normalize_inventory_level(row) end
    end
    local next_page_info = res.next_page_info
    if more_locations then
        next_page_info = (chunk_end :: string) .. "~" .. (next_page_info or "")
    end
    return {
        success = true,
        inventory_levels = levels,
        next_page_info = next_page_info,
    }, nil
end

function M.list_orders(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    if args ~= nil and type(args) ~= "table" then return nil, invalid("list_orders arguments must be an object") end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local limit = 50
    if a.limit ~= nil then
        local parsed_lim, l_err = parse_int_range(a.limit, "limit", 1, 250)
        if not parsed_lim then return nil, l_err end
        limit = parsed_lim :: number
    end
    local params: { [string]: string? } = { limit = tostring(limit) }

    if a.page_info ~= nil and a.page_info ~= "" then
        local pi, pi_err = url_guard.validate_page_info(a.page_info)
        if not pi then return nil, pi_err end
        params.page_info = pi
    else
        local status, st_err = parse_optional_string(a.status, "status", 32)
        if st_err then return nil, st_err end
        local resolved_status = status or "any"
        if not VALID_ORDER_STATUSES[resolved_status] then
            return nil, invalid("status must be any, open, closed, or cancelled")
        end
        params.status = resolved_status

        local fstat, fs_err = parse_optional_string(a.financial_status, "financial_status", 64)
        if fs_err then return nil, fs_err end
        if fstat then params.financial_status = fstat end

        local fulstat, ful_err = parse_optional_string(a.fulfillment_status, "fulfillment_status", 64)
        if ful_err then return nil, ful_err end
        if fulstat then params.fulfillment_status = fulstat end

        local cmin, cmin_err = parse_optional_string(a.created_at_min, "created_at_min", 64)
        if cmin_err then return nil, cmin_err end
        if cmin then params.created_at_min = cmin end

        local cmax, cmax_err = parse_optional_string(a.created_at_max, "created_at_max", 64)
        if cmax_err then return nil, cmax_err end
        if cmax then params.created_at_max = cmax end

        local umin, u_err = parse_optional_string(a.updated_at_min, "updated_at_min", 64)
        if u_err then return nil, u_err end
        if umin then params.updated_at_min = umin end
    end

    local res, r_err = M._api.get(conn, "/orders.json", params, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local rows, shape_err = extract_array(res, "orders")
    if shape_err then return shape_err, nil end
    local orders: { any } = {}
    for _, row in ipairs(rows :: { any }) do
        if type(row) == "table" then orders[#orders + 1] = normalize_order(row) end
    end
    return {
        success = true,
        orders = orders,
        next_page_info = res.next_page_info,
    }, nil
end

function M.get_order(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    if type(args) ~= "table" then return nil, invalid("get_order arguments must be an object") end
    local a = args :: { [string]: any }
    local order_id, id_err = url_guard.validate_numeric_id(a.order_id, "order_id")
    if not order_id then return nil, id_err end
    local res, r_err = M._api.get(conn, "/orders/" .. (order_id :: string) .. ".json", nil, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw, shape_err = extract_object(res, "order", "id")
    if shape_err then return shape_err, nil end
    return { success = true, order = normalize_order(raw) }, nil
end

function M.list_customers(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    if args ~= nil and type(args) ~= "table" then return nil, invalid("list_customers arguments must be an object") end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local limit = 50
    if a.limit ~= nil then
        local parsed_lim, l_err = parse_int_range(a.limit, "limit", 1, 250)
        if not parsed_lim then return nil, l_err end
        limit = parsed_lim :: number
    end
    local params: { [string]: string? } = { limit = tostring(limit) }
    local path = "/customers.json"

    if a.page_info ~= nil and a.page_info ~= "" then
        local pi, pi_err = url_guard.validate_page_info(a.page_info)
        if not pi then return nil, pi_err end
        params.page_info = pi
    else
        local query, q_err = parse_optional_string(a.query, "query", 512)
        if q_err then return nil, q_err end
        local umin, u_err = parse_optional_string(a.updated_at_min, "updated_at_min", 64)
        if u_err then return nil, u_err end
        if query then
            path = "/customers/search.json"
            params.query = query
        elseif umin then
            params.updated_at_min = umin
        end
    end

    local res, r_err = M._api.get(conn, path, params, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local rows, shape_err = extract_array(res, "customers")
    if shape_err then return shape_err, nil end
    local customers: { any } = {}
    for _, row in ipairs(rows :: { any }) do
        if type(row) == "table" then customers[#customers + 1] = normalize_customer(row) end
    end
    return {
        success = true,
        customers = customers,
        next_page_info = res.next_page_info,
    }, nil
end

function M.get_customer(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    if type(args) ~= "table" then return nil, invalid("get_customer arguments must be an object") end
    local a = args :: { [string]: any }
    local customer_id, id_err = url_guard.validate_numeric_id(a.customer_id, "customer_id")
    if not customer_id then return nil, id_err end
    local res, r_err = M._api.get(conn, "/customers/" .. (customer_id :: string) .. ".json", nil, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw, shape_err = extract_object(res, "customer", "id")
    if shape_err then return shape_err, nil end
    return { success = true, customer = normalize_customer(raw) }, nil
end

function M.get_sales_summary(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    if args ~= nil and type(args) ~= "table" then return nil, invalid("get_sales_summary arguments must be an object") end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local max_pages = MAX_SUMMARY_PAGES
    if a.max_pages ~= nil then
        local mp, mp_err = parse_int_range(a.max_pages, "max_pages", 1, 10)
        if not mp then return nil, mp_err end
        max_pages = mp :: number
    end

    local status, st_err = parse_optional_string(a.status, "status", 32)
    if st_err then return nil, st_err end
    local resolved_status = status or "any"
    if not VALID_ORDER_STATUSES[resolved_status] then
        return nil, invalid("status must be any, open, closed, or cancelled")
    end
    local cmin, cmin_err = parse_optional_string(a.created_at_min, "created_at_min", 64)
    if cmin_err then return nil, cmin_err end
    local cmax, cmax_err = parse_optional_string(a.created_at_max, "created_at_max", 64)
    if cmax_err then return nil, cmax_err end

    local all_orders: { any } = {}
    local next_page: string? = nil
    local truncated = false

    for page = 1, max_pages do
        local params: { [string]: string? } = { limit = "250" }
        if next_page then
            params.page_info = next_page
        else
            params.status = resolved_status
            if cmin then params.created_at_min = cmin end
            if cmax then params.created_at_max = cmax end
        end

        local res, r_err = M._api.get(conn, "/orders.json", params, deadline)
        if not res then return nil, r_err end
        if not res.success then return res, nil end
        local rows, shape_err = extract_array(res, "orders")
        if shape_err then return shape_err, nil end
        for _, row in ipairs(rows :: { any }) do
            all_orders[#all_orders + 1] = row
        end
        next_page = res.next_page_info
        if not next_page then
            break
        end
        if page == max_pages then
            truncated = true
        end
    end

    local summary = sales.summarize(all_orders)
    return {
        success = true,
        shop_domain = conn.shop_domain,
        total_orders = summary.total_orders,
        currencies = summary.currencies,
        truncated = truncated,
    }, nil
end

function M.update_product(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    if type(args) ~= "table" then return nil, invalid("update_product arguments must be an object") end
    local a = args :: { [string]: any }
    local product_id, id_err = url_guard.validate_numeric_id(a.product_id, "product_id")
    if not product_id then return nil, id_err end

    local payload: { [string]: any } = { id = M._api.int64(product_id :: string) }
    local changed = false
    for _, field in ipairs({ "title", "body_html", "vendor", "product_type", "tags" }) do
        local val = a[field]
        if val ~= nil then
            if type(val) ~= "string" then
                return nil, invalid(field .. " must be a string")
            end
            payload[field] = val
            changed = true
        end
    end
    if a.status ~= nil then
        if type(a.status) ~= "string" or not VALID_PRODUCT_STATUSES[a.status] then
            return nil, invalid("status must be active, archived, or draft")
        end
        payload.status = a.status
        changed = true
    end
    if a.variants ~= nil then
        if not is_json_array(a.variants) then
            return nil, invalid("variants must be an array")
        end
        local boxed_variants, bv_err = box_nested_ids(a.variants :: { any }, { "id", "inventory_item_id", "product_id", "image_id" }, "variants")
        if not boxed_variants then return nil, bv_err end
        payload.variants = boxed_variants
        changed = true
    end
    if not changed then
        return nil, invalid("At least one updatable product field is required")
    end

    local res, r_err = M._api.put(conn, "/products/" .. (product_id :: string) .. ".json", { product = payload }, { deadline = deadline })
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw, shape_err = extract_object(res, "product", "id")
    if shape_err then return shape_err, nil end
    return { success = true, product = normalize_product(raw) }, nil
end

function M.create_product(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    if type(args) ~= "table" then return nil, invalid("create_product arguments must be an object") end
    local a = args :: { [string]: any }
    if type(a.title) ~= "string" or trim(a.title) == "" then
        return nil, invalid("Product title is required")
    end
    local payload: { [string]: any } = { title = trim(a.title) }
    for _, field in ipairs({ "body_html", "vendor", "product_type", "tags" }) do
        local val = a[field]
        if val ~= nil then
            if type(val) ~= "string" then
                return nil, invalid(field .. " must be a string")
            end
            payload[field] = val
        end
    end
    if a.status ~= nil then
        if type(a.status) ~= "string" or not VALID_PRODUCT_STATUSES[a.status] then
            return nil, invalid("status must be active, archived, or draft")
        end
        payload.status = a.status
    end
    if a.variants ~= nil then
        if not is_json_array(a.variants) then
            return nil, invalid("variants must be an array")
        end
        local boxed_variants, bv_err = box_nested_ids(a.variants :: { any }, { "id", "inventory_item_id", "product_id", "image_id" }, "variants")
        if not boxed_variants then return nil, bv_err end
        payload.variants = boxed_variants
    end

    local res, r_err = M._api.post(conn, "/products.json", { product = payload }, { deadline = deadline, unrepeatable = true })
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw, shape_err = extract_object(res, "product", "id", true)
    if shape_err then return shape_err, nil end
    return { success = true, product = normalize_product(raw) }, nil
end

function M.adjust_inventory(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    if type(args) ~= "table" then return nil, invalid("adjust_inventory arguments must be an object") end
    local a = args :: { [string]: any }

    local conf_err = require_confirm(a, "adjust_inventory")
    if conf_err then return nil, conf_err end

    local location_id, loc_err = url_guard.validate_numeric_id(a.location_id, "location_id")
    if not location_id then return nil, loc_err end
    local item_id, item_err = url_guard.validate_numeric_id(a.inventory_item_id, "inventory_item_id")
    if not item_id then return nil, item_err end

    local delta, d_err = parse_int_range(a.available_adjustment, "available_adjustment", -100000, 100000)
    if not delta then return nil, d_err end

    local body = {
        location_id = M._api.int64(location_id :: string),
        inventory_item_id = M._api.int64(item_id :: string),
        available_adjustment = delta :: number,
    }
    local res, r_err = M._api.post(conn, "/inventory_levels/adjust.json", body, { deadline = deadline, unrepeatable = true })
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw, shape_err = extract_object(res, "inventory_level", "inventory_item_id", true)
    if shape_err then return shape_err, nil end
    if (raw :: { [string]: any }).location_id == nil then
        return invalid_response(res.status_code, "Shopify 'inventory_level' object missing required 'location_id'", true), nil
    end
    return { success = true, inventory_level = normalize_inventory_level(raw) }, nil
end

function M.create_fulfillment(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    if type(args) ~= "table" then return nil, invalid("create_fulfillment arguments must be an object") end
    local a = args :: { [string]: any }

    local notify, n_err = parse_optional_bool(a.notify_customer, "notify_customer")
    if n_err then return nil, n_err end
    local message, m_err = parse_optional_string(a.message, "message", 2048)
    if m_err then return nil, m_err end
    local tracking_number, tn_err = parse_optional_string(a.tracking_number, "tracking_number", 256)
    if tn_err then return nil, tn_err end
    local tracking_company, tc_err = parse_optional_string(a.tracking_company, "tracking_company", 256)
    if tc_err then return nil, tc_err end
    local tracking_url, tu_err = url_guard.validate_tracking_url(a.tracking_url)
    if tu_err then return nil, tu_err end

    local boxed_line_items: any = nil
    if a.fulfillment_order_line_items ~= nil then
        if not is_json_array(a.fulfillment_order_line_items) or #(a.fulfillment_order_line_items :: { any }) == 0 then
            return nil, invalid("fulfillment_order_line_items must be a non-empty array when provided")
        end
        local bli, bli_err = box_nested_ids(a.fulfillment_order_line_items :: { any }, { "id" }, "fulfillment_order_line_items")
        if not bli then return nil, bli_err end
        boxed_line_items = bli
    end

    local fulfillment_order_id: string? = nil
    if a.fulfillment_order_id ~= nil and a.fulfillment_order_id ~= "" then
        local fo_id, fo_err = url_guard.validate_numeric_id(a.fulfillment_order_id, "fulfillment_order_id")
        if not fo_id then return nil, fo_err end
        fulfillment_order_id = fo_id
    elseif a.order_id ~= nil and a.order_id ~= "" then
        local order_id, o_err = url_guard.validate_numeric_id(a.order_id, "order_id")
        if not order_id then return nil, o_err end
        local fo_res, fo_err = M._api.get(conn, "/orders/" .. (order_id :: string) .. "/fulfillment_orders.json", nil, deadline)
        if not fo_res then return nil, fo_err end
        if not fo_res.success then return fo_res, nil end
        local list, shape_err = extract_array(fo_res, "fulfillment_orders")
        if shape_err then return shape_err, nil end
        for _, item in ipairs(list :: { any }) do
            if type(item) == "table" then
                local it = item :: { [string]: any }
                local st = tostring(it.status or "")
                if it.id ~= nil and (st == "open" or st == "in_progress" or st == "scheduled" or st == "") then
                    local valid_fo, vfo_err = url_guard.validate_numeric_id(it.id, "fulfillment_order_id")
                    if not valid_fo then return invalid_response(fo_res.status_code, tostring(vfo_err)), nil end
                    fulfillment_order_id = valid_fo
                    break
                end
            end
        end
        if not fulfillment_order_id then
            return nil, invalid("No open fulfillment order found for order_id " .. (order_id :: string))
        end
    else
        return nil, invalid("fulfillment_order_id or order_id is required")
    end

    local line_group: { [string]: any } = {
        fulfillment_order_id = M._api.int64(fulfillment_order_id :: string),
    }
    if boxed_line_items ~= nil then
        line_group.fulfillment_order_line_items = boxed_line_items
    end

    local fulfillment: { [string]: any } = {
        line_items_by_fulfillment_order = { line_group },
        notify_customer = notify == true,
    }
    if message then fulfillment.message = message end
    if tracking_number or tracking_company or tracking_url then
        local ti: { [string]: any } = {}
        if tracking_number then ti.number = tracking_number end
        if tracking_company then ti.company = tracking_company end
        if tracking_url then ti.url = tracking_url end
        fulfillment.tracking_info = ti
    end

    local res, r_err = M._api.post(conn, "/fulfillments.json", { fulfillment = fulfillment }, { deadline = deadline, unrepeatable = true })
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw, shape_err = extract_object(res, "fulfillment", "id", true)
    if shape_err then return shape_err, nil end
    return { success = true, fulfillment = raw }, nil
end

local function merge_tags(existing: string, incoming: any, replace: boolean): (string?, error?)
    local seen: { [string]: boolean } = {}
    local ordered: { string } = {}
    local function add_one(raw: string)
        local t = trim(raw)
        if t ~= "" and not seen[t:lower()] then
            seen[t:lower()] = true
            ordered[#ordered + 1] = t
        end
    end
    if not replace and type(existing) == "string" then
        for part in existing:gmatch("[^,]+") do add_one(part) end
    end
    if is_json_array(incoming) then
        for _, item in ipairs(incoming :: { any }) do
            if type(item) ~= "string" then
                return nil, invalid("tags array entries must be strings")
            end
            add_one(item :: string)
        end
    elseif type(incoming) == "string" then
        for part in (incoming :: string):gmatch("[^,]+") do add_one(part) end
    else
        return nil, invalid("tags must be a comma-separated string or array of strings")
    end
    return table.concat(ordered, ", "), nil
end

function M.add_order_note_tags(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    if type(args) ~= "table" then return nil, invalid("add_order_note_tags arguments must be an object") end
    local a = args :: { [string]: any }
    local order_id, id_err = url_guard.validate_numeric_id(a.order_id, "order_id")
    if not order_id then return nil, id_err end

    local append_note, an_err = parse_optional_bool(a.append_note, "append_note")
    if an_err then return nil, an_err end
    local replace_tags, rt_err = parse_optional_bool(a.replace_tags, "replace_tags")
    if rt_err then return nil, rt_err end

    local has_note = a.note ~= nil
    if has_note and type(a.note) ~= "string" then
        return nil, invalid("note must be a string")
    end
    local has_tags = a.tags ~= nil
    if not has_note and not has_tags then
        return nil, invalid("At least one of note or tags is required")
    end
    if has_tags then
        local _, preview_err = merge_tags("", a.tags, true)
        if preview_err then return nil, preview_err end
    end

    local existing_tags = ""
    local existing_note = ""
    if (has_tags and replace_tags ~= true) or (has_note and append_note == true) then
        local cur_res, cur_err = M._api.get(conn, "/orders/" .. (order_id :: string) .. ".json", nil, deadline)
        if not cur_res then return nil, cur_err end
        if not cur_res.success then return cur_res, nil end
        local cur, shape_err = extract_object(cur_res, "order", "id")
        if shape_err then return shape_err, nil end
        existing_tags = type((cur :: { [string]: any }).tags) == "string" and ((cur :: { [string]: any }).tags :: string) or ""
        existing_note = type((cur :: { [string]: any }).note) == "string" and ((cur :: { [string]: any }).note :: string) or ""
    end

    local payload: { [string]: any } = { id = M._api.int64(order_id :: string) }
    if has_note then
        local new_note = a.note :: string
        if append_note == true and existing_note ~= "" then
            payload.note = existing_note .. "\n" .. new_note
        else
            payload.note = new_note
        end
    end
    if has_tags then
        local merged, m_err = merge_tags(existing_tags, a.tags, replace_tags == true)
        if m_err then return nil, m_err end
        payload.tags = merged
    end

    local res, r_err = M._api.put(conn, "/orders/" .. (order_id :: string) .. ".json", { order = payload }, { deadline = deadline })
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw, shape_err = extract_object(res, "order", "id")
    if shape_err then return shape_err, nil end
    return { success = true, order = normalize_order(raw) }, nil
end

function M.cancel_order(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    if type(args) ~= "table" then return nil, invalid("cancel_order arguments must be an object") end
    local a = args :: { [string]: any }

    local idem_key, k_err = require_confirm_and_idempotency(a, "cancel_order")
    if not idem_key then return nil, k_err end

    local order_id, id_err = url_guard.validate_numeric_id(a.order_id, "order_id")
    if not order_id then return nil, id_err end

    local body: { [string]: any } = {}
    local reason, rs_err = parse_optional_string(a.reason, "reason", 32)
    if rs_err then return nil, rs_err end
    if reason then
        if not VALID_CANCEL_REASONS[reason] then
            return nil, invalid("reason must be one of: customer, fraud, inventory, declined, other")
        end
        body.reason = reason
    end
    local email_flag, e_err = parse_optional_bool(a.email, "email")
    if e_err then return nil, e_err end
    if email_flag ~= nil then body.email = email_flag end

    local restock_flag, r_flag_err = parse_optional_bool(a.restock, "restock")
    if r_flag_err then return nil, r_flag_err end
    if restock_flag ~= nil then body.restock = restock_flag end

    local has_amount = a.amount ~= nil
    if has_amount then
        if type(a.amount) == "boolean" then return nil, invalid("amount must be a positive number") end
        local amt = tonumber(a.amount)
        if not amt or amt ~= amt or amt == math.huge or amt <= 0 then
            return nil, invalid("amount must be a positive number")
        end
    end
    local currency, cur_err = parse_optional_string(a.currency, "currency", 8)
    if cur_err then return nil, cur_err end
    local req_currency_code: string? = nil
    if currency then
        local code = (currency :: string):upper()
        if not code:match("^[A-Z][A-Z][A-Z]$") then
            return nil, invalid("currency must be a 3-letter ISO currency code")
        end
        req_currency_code = code
        body.currency = code
    end

    -- Pre-flight order read:
    -- 1) Application-level idempotency check (Shopify REST ignores Idempotency-Key headers):
    --    if the order is already cancelled, return immediately without issuing a duplicate POST.
    -- 2) Validate requested refund currency against order.currency and resolve exact currency
    --    minor-unit precision BEFORE formatting body.amount and enforcing max_refund_amount.
    local cur_res, cur_err_http = M._api.get(conn, "/orders/" .. (order_id :: string) .. ".json", nil, deadline)
    if not cur_res then return nil, cur_err_http end
    if not cur_res.success then return cur_res, nil end
    local cur_order, cur_shape_err = extract_object(cur_res, "order", "id")
    if cur_shape_err then return cur_shape_err, nil end
    local co = cur_order :: { [string]: any }
    if type(co.cancelled_at) == "string" and trim(co.cancelled_at) ~= "" then
        return {
            success = true,
            order = normalize_order(co),
            already_cancelled = true,
            deduplicated = true,
            idempotency_key = idem_key,
        }, nil
    end

    if has_amount or req_currency_code ~= nil then
        local cur_match_err = check_order_currency(req_currency_code, co.currency)
        if cur_match_err then return nil, cur_match_err end
    end

    if has_amount then
        local ord_cur = type(co.currency) == "string" and trim(co.currency):upper() or ""
        local effective_currency = req_currency_code or (ord_cur:match("^[A-Z][A-Z][A-Z]$") and ord_cur or nil)
        if not effective_currency then
            return invalid_response(cur_res.status_code, "Shopify order is missing a valid 3-letter ISO currency; cannot safely format or cap cancel amount"), nil
        end
        local amt_minor, amt_err = sales.parse_exact_minor(a.amount, effective_currency, false)
        if not amt_minor then
            return nil, invalid("amount " .. tostring(amt_err))
        end
        local ceil_err = check_refund_ceiling_minor(conn, amt_minor :: number, effective_currency)
        if ceil_err then return nil, ceil_err end
        body.amount = sales.format_minor(amt_minor :: number, effective_currency)
    end

    local res, r_err = M._api.post(
        conn,
        "/orders/" .. (order_id :: string) .. "/cancel.json",
        body,
        { deadline = deadline }
    )
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw, shape_err = extract_object(res, "order", "id")
    if shape_err then return shape_err, nil end
    return {
        success = true,
        order = normalize_order(raw),
        deduplicated = false,
        idempotency_key = idem_key,
    }, nil
end

function M.create_refund(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    if type(args) ~= "table" then return nil, invalid("create_refund arguments must be an object") end
    local a = args :: { [string]: any }

    local idem_key, k_err = require_confirm_and_idempotency(a, "create_refund")
    if not idem_key then return nil, k_err end

    local order_id, id_err = url_guard.validate_numeric_id(a.order_id, "order_id")
    if not order_id then return nil, id_err end

    local notify, n_err = parse_optional_bool(a.notify, "notify")
    if n_err then return nil, n_err end
    local note, note_err = parse_optional_string(a.note, "note", 2048)
    if note_err then return nil, note_err end
    local currency, cur_err = parse_optional_string(a.currency, "currency", 8)
    if cur_err then return nil, cur_err end

    local idem_marker = "[idempotency:" .. (idem_key :: string) .. "]"
    local tagged_note = idem_marker
    if note then
        if (note :: string):find(idem_marker, 1, true) then
            tagged_note = note :: string
        else
            tagged_note = (note :: string) .. " " .. idem_marker
        end
    end

    local refund_payload: { [string]: any } = {
        notify = notify == true,
        note = tagged_note,
    }
    local req_currency_code: string? = nil
    if currency then
        local code = (currency :: string):upper()
        if not code:match("^[A-Z][A-Z][A-Z]$") then
            return nil, invalid("currency must be a 3-letter ISO currency code")
        end
        req_currency_code = code
        refund_payload.currency = code
    end
    if a.shipping ~= nil then
        if type(a.shipping) ~= "table" or is_json_array(a.shipping) then
            return nil, invalid("shipping must be an object")
        end
        refund_payload.shipping = a.shipping
    end
    if a.refund_line_items ~= nil then
        if not is_json_array(a.refund_line_items) then
            return nil, invalid("refund_line_items must be an array")
        end
        if #(a.refund_line_items :: { any }) > 0 then
            local boxed_rli, rli_err = box_nested_ids(
                a.refund_line_items :: { any },
                { "line_item_id", "location_id" },
                "refund_line_items"
            )
            if not boxed_rli then return nil, rli_err end
            refund_payload.refund_line_items = boxed_rli
        end
    end

    local tx_currencies: { string } = {}
    local refund_mode = ""
    local boxed_txs_list: { any }? = nil
    local single_tx_template: { [string]: any }? = nil

    if a.transactions ~= nil then
        if not is_json_array(a.transactions) or #(a.transactions :: { any }) == 0 then
            return nil, invalid("transactions must be a non-empty array")
        end
        local boxed_txs, btx_err = box_nested_ids(a.transactions :: { any }, { "parent_id" }, "transactions")
        if not boxed_txs then return nil, btx_err end
        for _, tx in ipairs(boxed_txs :: { any }) do
            local t = tx :: { [string]: any }
            if t.kind ~= nil then
                if type(t.kind) ~= "string" or trim(t.kind) ~= "refund" then
                    return nil, invalid("Each refund transaction kind must be 'refund'")
                end
                t.kind = "refund"
            else
                t.kind = "refund"
            end
            if type(t.amount) == "boolean" then
                return nil, invalid("Each refund transaction must have a positive amount")
            end
            local amt = tonumber(t.amount)
            if not amt or amt ~= amt or amt == math.huge or amt <= 0 then
                return nil, invalid("Each refund transaction must have a positive amount")
            end
            if t.currency ~= nil then
                if type(t.currency) ~= "string" then
                    return nil, invalid("Transaction currency must be a 3-letter ISO code")
                end
                local tc = trim(t.currency):upper()
                if not tc:match("^[A-Z][A-Z][A-Z]$") then
                    return nil, invalid("Transaction currency must be a 3-letter ISO code")
                end
                tx_currencies[#tx_currencies + 1] = tc
            end
        end
        refund_mode = "transactions"
        boxed_txs_list = boxed_txs :: { any }
    elseif a.amount ~= nil then
        if type(a.amount) == "boolean" then return nil, invalid("Refund amount must be a positive number") end
        local amt = tonumber(a.amount)
        if not amt or amt ~= amt or amt == math.huge or amt <= 0 then
            return nil, invalid("Refund amount must be a positive number")
        end
        local tx: { [string]: any } = {
            kind = "refund",
        }
        if a.parent_id ~= nil and a.parent_id ~= "" then
            local pid, p_err = url_guard.validate_numeric_id(a.parent_id, "parent_id")
            if not pid then return nil, p_err end
            tx.parent_id = M._api.int64(pid :: string)
        end
        local gw, gw_err = parse_optional_string(a.gateway, "gateway", 128)
        if gw_err then return nil, gw_err end
        if gw then tx.gateway = gw end
        refund_mode = "amount"
        single_tx_template = tx
    elseif refund_payload.refund_line_items ~= nil or refund_payload.shipping ~= nil then
        refund_mode = "calculate"
    else
        return nil, invalid("create_refund requires amount, transactions, or refund_line_items")
    end

    -- Pre-flight dedup check (Shopify Admin REST ignores HTTP Idempotency-Key headers):
    -- paginate GET /orders/{id}/refunds.json (limit=250, up to MAX_REFUND_DEDUP_PAGES)
    -- scanning for an existing refund carrying [idempotency:<key>].
    -- Fails closed with CONFLICT if uninspected refund pages remain after the scan cap.
    local refund_page_info: string? = nil
    for page = 1, MAX_REFUND_DEDUP_PAGES do
        local r_params: { [string]: string? } = { limit = "250" }
        if refund_page_info then
            r_params.page_info = refund_page_info
        end
        local existing_res, ex_err = M._api.get(conn, "/orders/" .. (order_id :: string) .. "/refunds.json", r_params, deadline)
        if not existing_res then return nil, ex_err end
        if not existing_res.success then return existing_res, nil end
        local existing_refunds, ex_shape_err = extract_array(existing_res, "refunds")
        if ex_shape_err then return ex_shape_err, nil end
        for _, ref in ipairs(existing_refunds :: { any }) do
            if type(ref) == "table" then
                local rt = ref :: { [string]: any }
                if type(rt.note) == "string" and (rt.note :: string):find(idem_marker, 1, true) then
                    return {
                        success = true,
                        refund = rt,
                        deduplicated = true,
                        idempotency_key = idem_key,
                    }, nil
                end
            end
        end
        local next_pi = type(existing_res.next_page_info) == "string" and existing_res.next_page_info or nil
        if not next_pi or next_pi == "" or next_pi == refund_page_info then
            break
        end
        if page == MAX_REFUND_DEDUP_PAGES then
            return nil, errors.new({
                kind = errors.CONFLICT,
                message = "Order refund history exceeded pre-flight deduplication scan limit (" .. tostring(MAX_REFUND_DEDUP_PAGES) .. " pages); refusing refund POST",
            })
        end
        refund_page_info = next_pi
    end

    -- Fetch order to validate currency parity and resolve currency minor-unit precision
    -- BEFORE formatting amounts and enforcing max_refund_amount guardrail.
    local ord_res, ord_err = M._api.get(conn, "/orders/" .. (order_id :: string) .. ".json", nil, deadline)
    if not ord_res then return nil, ord_err end
    if not ord_res.success then return ord_res, nil end
    local ord_obj, ord_shape_err = extract_object(ord_res, "order", "id")
    if ord_shape_err then return ord_shape_err, nil end
    local order_currency = (ord_obj :: { [string]: any }).currency

    local cur_match_err = check_order_currency(req_currency_code, order_currency)
    if cur_match_err then return nil, cur_match_err end
    for _, tc in ipairs(tx_currencies) do
        local tx_cur_err = check_order_currency(tc, order_currency)
        if tx_cur_err then return nil, tx_cur_err end
    end

    local ord_cur = type(order_currency) == "string" and trim(order_currency):upper() or ""
    local effective_currency = req_currency_code or (ord_cur:match("^[A-Z][A-Z][A-Z]$") and ord_cur or nil)
    if not effective_currency then
        return invalid_response(ord_res.status_code, "Shopify order is missing a valid 3-letter ISO currency; cannot safely format or cap refund amount"), nil
    end
    local total_minor = 0

    if refund_mode == "transactions" then
        for _, tx in ipairs(boxed_txs_list :: { any }) do
            local t = tx :: { [string]: any }
            local tx_minor, tx_err = sales.parse_exact_minor(t.amount, effective_currency, false)
            if not tx_minor then
                return nil, invalid("Refund transaction amount " .. tostring(tx_err))
            end
            t.amount = sales.format_minor(tx_minor :: number, effective_currency)
            total_minor = total_minor + (tx_minor :: number)
        end
        refund_payload.transactions = boxed_txs_list
    elseif refund_mode == "amount" then
        local amt_minor, amt_err = sales.parse_exact_minor(a.amount, effective_currency, false)
        if not amt_minor then
            return nil, invalid("Refund amount " .. tostring(amt_err))
        end
        total_minor = amt_minor :: number
        local tx = single_tx_template :: { [string]: any }
        tx.amount = sales.format_minor(amt_minor :: number, effective_currency)
        refund_payload.transactions = { tx }
    elseif refund_mode == "calculate" then
        -- Pre-calculate refund total via Shopify /refunds/calculate.json so max_refund_amount is enforced server-side.
        local calc_res, calc_err = M._api.post(
            conn,
            "/orders/" .. (order_id :: string) .. "/refunds/calculate.json",
            { refund = refund_payload },
            { deadline = deadline }
        )
        if not calc_res then return nil, calc_err end
        if not calc_res.success then return calc_res, nil end
        local calc_refund, shape_err = extract_object(calc_res, "refund", nil)
        if shape_err then return shape_err, nil end
        local raw_calc_cur = (calc_refund :: { [string]: any }).currency
        if raw_calc_cur ~= nil then
            if type(raw_calc_cur) ~= "string" then
                return invalid_response(calc_res.status_code, "Shopify refund calculation has non-string currency"), nil
            end
            local calc_ref_cur = trim(raw_calc_cur)
            if calc_ref_cur ~= "" then
                local crc_err = check_order_currency(calc_ref_cur, order_currency)
                if crc_err then return nil, crc_err end
            end
        end
        local calc_txs = (calc_refund :: { [string]: any }).transactions
        if not is_json_array(calc_txs) then
            return invalid_response(calc_res.status_code, "Shopify refund calculation missing 'transactions' array"), nil
        end
        local suggested: { any } = {}
        for _, tx in ipairs(calc_txs :: { any }) do
            if type(tx) ~= "table" or is_json_array(tx) then
                return invalid_response(calc_res.status_code, "Shopify refund calculation contains non-object transaction"), nil
            end
            local t = tx :: { [string]: any }
            if t.currency ~= nil then
                if type(t.currency) ~= "string" then
                    return invalid_response(calc_res.status_code, "Shopify refund calculation transaction has non-string currency"), nil
                end
                local tcur = trim(t.currency)
                if tcur ~= "" then
                    local tc_err = check_order_currency(tcur, order_currency)
                    if tc_err then return nil, tc_err end
                end
            end
            local tx_minor, tx_err = sales.parse_exact_minor(t.amount, effective_currency, true)
            if not tx_minor then
                return invalid_response(calc_res.status_code, "Shopify refund calculation transaction amount " .. tostring(tx_err)), nil
            end
            if (tx_minor :: number) > 0 then
                total_minor = total_minor + (tx_minor :: number)
                local entry: { [string]: any } = {
                    amount = sales.format_minor(tx_minor :: number, effective_currency),
                    kind = "refund",
                    gateway = t.gateway,
                }
                if t.parent_id ~= nil then
                    local pid, p_err = url_guard.validate_numeric_id(t.parent_id, "parent_id")
                    if not pid then
                        return invalid_response(calc_res.status_code, "Shopify refund calculation transaction has invalid parent_id: " .. tostring(p_err)), nil
                    end
                    entry.parent_id = M._api.int64(pid)
                end
                suggested[#suggested + 1] = entry
            end
        end
        if #suggested > 0 then
            refund_payload.transactions = suggested
        end
    end

    local ceil_err = check_refund_ceiling_minor(conn, total_minor, effective_currency)
    if ceil_err then return nil, ceil_err end

    local res, r_err = M._api.post(
        conn,
        "/orders/" .. (order_id :: string) .. "/refunds.json",
        { refund = refund_payload },
        { deadline = deadline }
    )
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw, shape_err = extract_object(res, "refund", "id")
    if shape_err then return shape_err, nil end
    return {
        success = true,
        refund = raw,
        refund_amount = sales.format_minor(total_minor, effective_currency),
        deduplicated = false,
        idempotency_key = idem_key,
    }, nil
end

function M.verify_webhook_hmac(connection_id: any, args: any): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    if type(args) ~= "table" then return nil, invalid("verify_webhook_hmac arguments must be an object") end
    local a = args :: { [string]: any }

    if type(conn.webhook_secret) ~= "string" or conn.webhook_secret == "" then
        return nil, invalid("Shopify connection does not have webhook_secret configured")
    end

    local payload = type(a.payload) == "string" and a.payload or (type(a.raw_body) == "string" and a.raw_body or nil)
    if payload == nil then
        return nil, invalid("payload (raw webhook body string) is required")
    end
    local raw_hdr = a.hmac_header ~= nil and a.hmac_header or a.signature
    if raw_hdr ~= nil and type(raw_hdr) ~= "string" then
        return nil, invalid("hmac_header must be a string")
    end
    local provided = trim(raw_hdr)
    if provided == "" then
        return { success = true, valid = false }, nil
    end

    local raw_digest, h_err = hash.hmac_sha256(payload :: string, conn.webhook_secret, true)
    if h_err or not raw_digest then
        return nil, errors.new({ kind = errors.INTERNAL, message = "Failed to compute Shopify webhook HMAC" })
    end
    local expected = base64.encode(raw_digest :: string)
    if type(expected) ~= "string" or expected == "" then
        return nil, errors.new({ kind = errors.INTERNAL, message = "Failed to Base64-encode Shopify webhook HMAC" })
    end

    return {
        success = true,
        valid = constant_time_equals(expected :: string, provided),
    }, nil
end

return M
