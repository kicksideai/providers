-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared pull implementation conforming strictly to kickside.data:pullable for
-- all 4 Shopify automation sources: orders, products, inventory_levels, and
-- sales_summary. Products and inventory levels also declare reconcile.pull_keys;
-- Shopify hides orders older than 60 days, so neither orders nor the sales
-- summary built from them has a complete listing.

local ctx = require("ctx")
local service = require("service")

local M = {}

local DEFAULT_LIMIT = 100
local MAX_LIMIT = 250
local EMPTY_PAGE_RETRY_MS = 250

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function is_rfc3339_timestamp(v: any): boolean
    if type(v) ~= "string" then return false end
    return v:match("^%d%d%d%d%-%d%d%-%d%d[Tt]%d%d:%d%d:%d%d") ~= nil
end

local function data_error(
    code: string,
    message: string,
    retriable: boolean,
    scope: string,
    auth_expired: boolean?,
    retry_after_ms: number?
): { [string]: any }
    local err_obj: { [string]: any } = {
        code = code,
        message = tostring(message),
        retriable = retriable,
        scope = scope,
    }
    if auth_expired == true then
        err_obj.auth_expired = true
    end
    if type(retry_after_ms) == "number" and retry_after_ms >= 0 then
        err_obj.retry_after_ms = math.floor(retry_after_ms)
    end
    return { success = false, error = err_obj }
end

local function classify_error(err: error): { [string]: any }
    local msg = tostring(err)
    if errors.is(err, errors.INVALID) then
        return data_error("invalid_config", msg, false, "flow", nil, nil)
    elseif errors.is(err, errors.NOT_FOUND) then
        return data_error("not_found", msg, false, "connection", nil, nil)
    elseif errors.is(err, errors.PERMISSION_DENIED) then
        return data_error("permission_denied", msg, false, "flow", nil, nil)
    elseif errors.is(err, errors.UNAVAILABLE) then
        return data_error("provider_unavailable", msg, true, "provider", nil, nil)
    end
    return data_error("unknown", msg, false, "provider", nil, nil)
end

local function classify_api_failure(res: any, fallback: string): { [string]: any }
    local rt = type(res) == "table" and (res :: { [string]: any }) or {}
    local status = tonumber(rt.status_code) or 0
    local msg = type(rt.error) == "string" and rt.error ~= "" and rt.error or fallback
    local retry_ms = tonumber(rt.retry_after_ms)
    if rt.error_code == "invalid_response" then
        return data_error("provider_unavailable", msg, true, "provider", nil, retry_ms)
    elseif status == 401 then
        return data_error("auth_expired", msg, false, "connection", true, nil)
    elseif status == 403 then
        return data_error("permission_denied", msg, false, "flow", nil, nil)
    elseif status == 404 then
        return data_error("not_found", msg, false, "flow", nil, nil)
    elseif status == 429 then
        return data_error("rate_limited", msg, true, "provider", nil, retry_ms or 1000)
    elseif status >= 500 or status == 0 then
        return data_error("provider_unavailable", msg, true, "provider", nil, retry_ms)
    end
    return data_error("provider_error", msg, false, "provider", nil, nil)
end

-- Capacity-scoped RATE_LIMITED stays a typed error so the engine waits on it.
local function service_failure(err: error): (any?, error?)
    if errors.is(err, errors.RATE_LIMITED) then return nil, err end
    return classify_error(err), nil
end

-- Ambient component_id precedence:
--   deps.component_id -> ctx.get("component_id") -> req.component_id -> config.connection_id
-- Rejects with permission_denied if an ambient component_id is set and disagrees
-- with req.component_id or config.connection_id.
local function parse_request(req: any, deps: any?): ({ [string]: any }, { [string]: any }, number, string?, string?, { [string]: any }?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}
    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}

    local limit = tonumber(r.limit) or DEFAULT_LIMIT
    if type(r.limit) == "boolean" or limit ~= limit or limit < 1 then
        limit = DEFAULT_LIMIT
    end
    limit = math.min(MAX_LIMIT, math.floor(limit))

    local deps_cid = trim(d.component_id)
    local ctx_cid = trim(ctx.get("component_id"))
    local ambient_cid = deps_cid ~= "" and deps_cid or ctx_cid
    local req_cid = trim(r.component_id)
    local cfg_cid = trim(config.connection_id)

    if ambient_cid ~= "" then
        if (deps_cid ~= "" and ctx_cid ~= "" and deps_cid ~= ctx_cid)
            or (req_cid ~= "" and req_cid ~= ambient_cid)
            or (cfg_cid ~= "" and cfg_cid ~= ambient_cid) then
            return config, cursor, limit, nil, nil, data_error(
                "permission_denied",
                "connection_id does not match the bound component_id",
                false,
                "flow",
                nil,
                nil
            )
        end
    end

    local cid = ambient_cid
    if cid == "" then cid = req_cid end
    if cid == "" then cid = cfg_cid end

    local deadline = trim(ctx.get("deadline"))
    if deadline == "" then deadline = trim(r.deadline) end

    return config, cursor, limit, cid ~= "" and cid or nil, deadline ~= "" and deadline or nil, nil
end

local function tag_payload(kind: string, row: any): { [string]: any }
    local out: { [string]: any } = {}
    if type(row) == "table" then
        for k, v in pairs(row :: { [string]: any }) do
            out[k] = v
        end
    end
    out.provider = "shopify"
    out.resource = kind
    return out
end

local function build_item(kind: string, id: string, payload: { [string]: any }, monotonic_ts: any?, fallback_fingerprint: string): { [string]: any }
    local item_key = "shopify:" .. kind .. ":" .. id
    local has_monotonic = is_rfc3339_timestamp(monotonic_ts)
    local version = has_monotonic and (monotonic_ts :: string) or fallback_fingerprint
    local item: { [string]: any } = {
        item_key = item_key,
        dedup_key = item_key .. ":" .. version,
        op = "upsert",
        payload = payload,
    }
    if has_monotonic then
        item.source_version = monotonic_ts :: string
        item.occurred_at = monotonic_ts :: string
    end
    return item
end

local function to_keys_page(page: { [string]: any }): { [string]: any }
    if page.success ~= true then
        return page
    end
    local keys: { any } = {}
    for _, item in ipairs(type(page.items) == "table" and (page.items :: { any }) or {}) do
        if type(item) == "table" then
            local it = item :: { [string]: any }
            keys[#keys + 1] = {
                item_key = tostring(it.item_key or ""),
                dedup_key = tostring(it.dedup_key or ""),
            }
        end
    end
    local out: { [string]: any } = {
        success = true,
        keys = keys,
        next_cursor = page.next_cursor,
        has_more = page.has_more == true,
    }
    if out.has_more == true and #keys == 0 then
        out.retry_after_ms = tonumber(page.retry_after_ms) or EMPTY_PAGE_RETRY_MS
    elseif page.retry_after_ms ~= nil then
        out.retry_after_ms = page.retry_after_ms
    end
    return out
end

function M.pull(kind: string, req: any, deps: any?): (any?, error?)
    local config, cursor, limit, cid, deadline, parse_err = parse_request(req, deps)
    if parse_err then return parse_err, nil end
    if not cid then
        return data_error("invalid_config", "config.connection_id (or component_id context) is required", false, "flow", nil, nil), nil
    end

    if kind == "sales_summary" then
        local res, err = service.get_sales_summary(cid, {
            status = config.status,
            created_at_min = config.created_at_min,
            created_at_max = config.created_at_max,
            max_pages = config.max_pages,
        }, deadline)
        if not res then return service_failure(err :: error) end
        if not res.success then return classify_api_failure(res, "Failed to pull Shopify sales summary"), nil end

        local is_truncated = res.truncated == true
        local items: { any } = {}
        for _, bucket in ipairs(type(res.currencies) == "table" and (res.currencies :: { any }) or {}) do
            if type(bucket) == "table" then
                local bt = bucket :: { [string]: any }
                local code = tostring(bt.currency or "")
                if code ~= "" then
                    local payload = tag_payload("sales_summary", bt)
                    payload.id = code
                    payload.truncated = is_truncated
                    local fingerprint = table.concat({
                        tostring(bt.order_count or 0),
                        tostring(bt.paid_order_count or 0),
                        tostring(bt.cancelled_order_count or 0),
                        tostring(bt.gross_sales or 0),
                        tostring(bt.discounts_total or 0),
                        tostring(bt.tax_total or 0),
                        tostring(bt.refunded_total or 0),
                        tostring(bt.net_sales or 0),
                        tostring(bt.average_order_value or 0),
                        tostring(bt.units_sold or 0),
                        tostring(is_truncated),
                    }, "|")
                    -- Aggregate snapshot has no monotonic updated_at; omit source_version intentionally.
                    items[#items + 1] = build_item("sales_summary", code, payload, nil, fingerprint)
                end
            end
        end
        return {
            success = true,
            items = items,
            next_cursor = { complete = true },
            has_more = false,
        }, nil
    end

    local page_info: string? = nil
    if type(cursor.page_info) == "string" and trim(cursor.page_info) ~= "" then
        page_info = trim(cursor.page_info)
    end

    local opts: { [string]: any } = {
        limit = limit,
        page_info = page_info,
        updated_at_min = config.updated_at_min,
    }

    local res: any = nil
    local err: error? = nil
    local rows_key = kind

    if kind == "orders" then
        opts.status = config.status or "any"
        opts.financial_status = config.financial_status
        opts.fulfillment_status = config.fulfillment_status
        res, err = service.list_orders(cid, opts, deadline)
    elseif kind == "products" then
        opts.status = config.status
        opts.vendor = config.vendor
        opts.product_type = config.product_type
        res, err = service.list_products(cid, opts, deadline)
    elseif kind == "inventory_levels" then
        opts.location_ids = config.location_ids
        opts.inventory_item_ids = config.inventory_item_ids
        res, err = service.list_inventory_levels(cid, opts, deadline)
    else
        return data_error("invalid_config", "Unknown Shopify source: " .. tostring(kind), false, "flow", nil, nil), nil
    end

    if not res then return service_failure(err :: error) end
    if not res.success then return classify_api_failure(res, "Failed to pull Shopify " .. kind), nil end

    local raw_rows = type(res[rows_key]) == "table" and (res[rows_key] :: { any }) or {}
    local items: { any } = {}
    for _, row in ipairs(raw_rows) do
        if type(row) == "table" then
            local rt = row :: { [string]: any }
            local id = tostring(rt.id or "")
            if id ~= "" then
                local payload = tag_payload(kind, rt)
                local fallback: string
                if kind == "orders" then
                    fallback = table.concat({
                        tostring(rt.financial_status or ""),
                        tostring(rt.fulfillment_status or ""),
                        tostring(rt.total_price or ""),
                        tostring(rt.cancelled_at or ""),
                        tostring(rt.tags or ""),
                    }, "|")
                elseif kind == "products" then
                    fallback = table.concat({
                        tostring(rt.title or ""),
                        tostring(rt.status or ""),
                        tostring(rt.vendor or ""),
                        tostring(rt.tags or ""),
                    }, "|")
                else
                    fallback = tostring(rt.available or "")
                end
                items[#items + 1] = build_item(kind, id, payload, rt.updated_at, fallback)
            end
        end
    end

    local next_pi: string? = nil
    if type(res.next_page_info) == "string" and res.next_page_info ~= "" and res.next_page_info ~= page_info then
        next_pi = res.next_page_info
    end
    local has_more = next_pi ~= nil
    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = has_more and { page_info = next_pi } or { complete = true },
        has_more = has_more,
    }
    if has_more and #items == 0 then
        out.retry_after_ms = EMPTY_PAGE_RETRY_MS
    end
    return out, nil
end

local KEYED_KINDS: { [string]: boolean } = { products = true, inventory_levels = true }

-- Reconcile deletes everything this listing omits, so it applies no filter.
function M.pull_keys(kind: string, req: any, deps: any?): (any?, error?)
    if not KEYED_KINDS[kind] then
        return data_error("invalid_config", "Unknown Shopify reconcile source: " .. tostring(kind), false, "flow", nil, nil), nil
    end
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}
    local request: { [string]: any } = {}
    for k, v in pairs(r) do request[k] = v end
    request.config = { connection_id = config.connection_id }
    local page, err = M.pull(kind, request, deps)
    if err then return nil, err end
    return to_keys_page(page :: { [string]: any }), nil
end

return M
