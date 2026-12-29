-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Consolidated WooCommerce REST API v3 kickside.data:pullable sources
-- (wc_products, wc_orders, wc_customers) with 2-pass verified reconcile.pull_keys.
local api = require("api")
local ctx = require("ctx")
local hash = require("hash")
local output = require("output")
local time = require("time")
local transport = require("transport")
local types = require("types")
local wc = require("wc")
local writable = require("writable")

local M = {}

type Map = { [string]: unknown }

local DEFAULT_PER_PAGE = 20
local MAX_PER_PAGE = 50
local MAX_SEEN_AT_WM = 200
local OVERLAP_SECONDS = 60
local FORMAT = "2006-01-02T15:04:05Z"
local ZERO = "0001-01-01T00:00:00Z"
local EMPTY_RETRY_MS = 250

local SOURCE_PRODUCT_STATUSES: { [string]: boolean } = {
    any = true, draft = true, pending = true, private = true, publish = true,
}
local SOURCE_ORDER_STATUSES: { [string]: boolean } = {
    any = true, pending = true, processing = true, ["on-hold"] = true,
    completed = true, cancelled = true, refunded = true, failed = true,
}

local function limit_for(requested: unknown): integer
    local n = math.tointeger(tonumber(requested)) or DEFAULT_PER_PAGE
    if n < 1 then return 1 end
    if n > MAX_PER_PAGE then return MAX_PER_PAGE end
    return n
end

local function shifted(value: string, seconds: integer): string
    local parsed = time.parse(time.RFC3339, value)
    if not parsed then return ZERO end
    return parsed:add(seconds * time.SECOND):utc():format(FORMAT)
end

local function load_seen(raw: unknown): { [string]: string }
    local out: { [string]: string } = {}
    if type(raw) ~= "table" then return out end
    for k, v in pairs(raw :: Map) do
        if type(k) == "string" and k ~= "" and type(v) == "string" and v ~= "" then
            out[k] = v :: string
        end
    end
    return out
end

local function bound_seen(map: { [string]: string }): { [string]: string }
    local keys: { string } = {}
    for k in pairs(map) do
        keys[#keys + 1] = k
    end
    if #keys <= MAX_SEEN_AT_WM then return map end
    table.sort(keys)
    local out: { [string]: string } = {}
    for i = 1, MAX_SEEN_AT_WM do
        local k = keys[i]
        out[k] = map[k]
    end
    return out
end

-- Newly observed versions at the same watermark second always supersede prior
-- versions (never compare SHA-256 hashes lexicographically).
local function merge_seen(prev: { [string]: string }, newly_observed: { [string]: string }): { [string]: string }
    local merged: { [string]: string } = {}
    for k, v in pairs(prev) do merged[k] = v end
    for k, v in pairs(newly_observed) do
        merged[k] = v
    end
    return bound_seen(merged)
end

local function open_source(req: types.PullRequest): (types.Conn?, types.SourceConfig?, string?, Map?)
    local config: types.SourceConfig = type(req.config) == "table" and (req.config :: types.SourceConfig) or {}
    local component_id = ctx.get("component_id") or req.component_id
    if component_id ~= nil and config.connection_id ~= nil and component_id ~= config.connection_id then
        return nil, nil, nil, writable.fail("WooCommerce source connection does not match its binding context")
    end
    local conn, err = transport.connect((component_id or config.connection_id) :: string?, false)
    if not conn then return nil, nil, nil, api.failure(nil, err) end
    local dl = req.deadline or ctx.get("deadline")
    local deadline = type(dl) == "string" and dl ~= "" and (dl :: string) or nil
    return conn, config, deadline, nil
end

local function item_key(site_url: string, kind: string, id: integer): string
    return site_url .. "#" .. kind .. ":" .. tostring(id)
end

local function timestamp_of(row: Map): string?
    return wc.validate_timestamp(row.date_modified_gmt) or wc.validate_timestamp(row.date_created_gmt)
end

local function version_of(projected: Map, ts: string?): string
    local stamp = ts or "1970-01-01T00:00:00Z"
    return stamp .. ":" .. tostring(projected.version or "")
end

local function is_json_array(t: unknown): boolean
    if type(t) ~= "table" then return false end
    local count = 0
    local max_idx = 0
    for k in pairs(t :: { [unknown]: unknown }) do
        if type(k) ~= "number" or k < 1 or k ~= math.floor(k) then return false end
        count = count + 1
        if (k :: number) > max_idx then max_idx = k :: number end
    end
    return max_idx == count
end

local function finalize_incremental_cursor(
    scope: string,
    prev_wm: string?,
    prev_seen: { [string]: string },
    sweep_wm: string?,
    sweep_seen: { [string]: string },
    backfill_since: string?
): Map
    local final_wm = sweep_wm or prev_wm or backfill_since
    local final_seen: { [string]: string } = {}
    if final_wm then
        if prev_wm == final_wm then
            final_seen = merge_seen(prev_seen, sweep_seen)
        elseif sweep_wm == final_wm then
            final_seen = bound_seen(sweep_seen)
        end
    end
    return { scope = scope, watermark = final_wm, seen = final_seen }
end

local function pull_incremental(req: types.PullRequest, kind: string, endpoint: string, project: (types.Conn, unknown) -> Map?, allowed_statuses: { [string]: boolean }): Map
    local conn, config, deadline, failed = open_source(req)
    if not conn or not config then return failed :: Map end

    local config_status = "any"
    if config.status ~= nil and config.status ~= "" then
        if config.status == "trash" then
            return writable.fail(
                "WooCommerce source status filter cannot be 'trash'; use 'any' to receive trashed records as delete operations",
                "invalid_config",
                false,
                "flow"
            )
        end
        if not allowed_statuses[config.status :: string] then
            return writable.fail("Invalid WooCommerce source status filter", "invalid_config", false, "flow")
        end
        config_status = config.status :: string
    end

    local backfill_since: string? = nil
    if config.backfill_since ~= nil and config.backfill_since ~= "" then
        backfill_since = wc.validate_timestamp(config.backfill_since)
        if not backfill_since then
            return writable.fail("WooCommerce backfill_since must be an ISO-8601 UTC timestamp", "invalid_config", false, "flow")
        end
    end

    -- WooCommerce `status=any` excludes trashed records (matching WP_Query).
    -- When config_status == "any", run the active pass followed by an explicit
    -- `status=trash` pass so trashed items emit `op = "delete"`.
    local scan_trash = (config_status == "any")
    local scope = conn.component_id .. "\0" .. conn.site_url .. "#" .. kind .. "#" .. config_status
    local size = limit_for(req.limit)
    local cursor: types.Cursor = type(req.cursor) == "table" and (req.cursor :: types.Cursor) or {}
    if cursor.scope and cursor.scope ~= scope then
        return writable.fail("WooCommerce source scope changed; create a new Sync", "invalid_config", false, "flow")
    end

    local in_sweep = cursor.page ~= nil
    local page: integer = in_sweep and math.max(1, math.tointeger(tonumber(cursor.page)) or 1) or 1
    local phase: string = (in_sweep and type(cursor.status) == "string" and (cursor.status == config_status or (scan_trash and cursor.status == "trash")))
        and (cursor.status :: string)
        or config_status
    local prev_wm: string? = in_sweep and cursor.prev_wm or cursor.watermark
    local prev_seen = load_seen(in_sweep and cursor.prev_seen or cursor.seen)
    local sweep_wm: string? = in_sweep and cursor.sweep_wm or (prev_wm or backfill_since)
    local sweep_seen = load_seen(in_sweep and cursor.sweep_seen or nil)
    local active_since: string? = in_sweep and cursor.active_since or (prev_wm or backfill_since)

    if in_sweep and cursor.size ~= size then
        page = 1
        phase = config_status
        sweep_wm = prev_wm or backfill_since
        sweep_seen = {}
    end

    local query: types.Query = {
        page = page,
        per_page = size,
        orderby = "modified",
        order = "asc",
        status = phase,
    }
    -- WooCommerce maps modified_after to WP_Date_Query's exclusive `after` (>).
    -- Shift backward by OVERLAP_SECONDS so same-second modifications at prev_wm
    -- (or backfill_since) are always returned and deduplicated locally via seen.
    if active_since then
        query.modified_after = shifted(active_since, -OVERLAP_SECONDS)
        query.dates_are_gmt = true
    end

    local function transition_to_trash(): Map
        return {
            success = true,
            items = {},
            has_more = true,
            retry_after_ms = 0,
            next_cursor = {
                scope = scope,
                page = 1,
                size = size,
                status = "trash",
                active_since = active_since,
                prev_wm = prev_wm,
                prev_seen = bound_seen(prev_seen),
                sweep_wm = sweep_wm,
                sweep_seen = bound_seen(sweep_seen),
            },
        }
    end

    local response, err = api.request_wc_json(conn, "GET", endpoint, query, nil, deadline)
    if not response then return api.failure(nil, err) end
    if not response.success then
        local trash_inaccessible = phase == "trash" and (
            response.status_code == 403
            or response.status_code == 401
            or (response.status_code == 400 and response.upstream_code == "rest_invalid_param")
        )
        if trash_inaccessible then
            if response.status_code == 401 then
                local auth_check, auth_err = api.request_wc_json(conn, "GET", endpoint, { per_page = 1, status = "any" }, nil, deadline)
                if not auth_check or not auth_check.success then
                    return api.failure(auth_check, auth_err)
                end
            end
            return {
                success = true,
                items = {},
                has_more = false,
                next_cursor = finalize_incremental_cursor(scope, prev_wm, prev_seen, sweep_wm, sweep_seen, backfill_since),
            }
        end
        if page > 1 and response.upstream_code == "rest_post_invalid_page_number" then
            if phase ~= "trash" and scan_trash then
                return transition_to_trash()
            end
            return {
                success = true,
                items = {},
                has_more = false,
                next_cursor = finalize_incremental_cursor(scope, prev_wm, prev_seen, sweep_wm, sweep_seen, backfill_since),
            }
        end
        return api.failure(response, nil)
    end
    if not is_json_array(response.data) then
        return writable.fail("WooCommerce returned a non-array source page", "provider_unavailable", true, "provider")
    end

    local rows = response.data :: { unknown }
    local items: { Map } = {}
    local emitted: { [string]: boolean } = {}

    for _, raw in ipairs(rows) do
        local projected = project(conn, raw)
        if projected then
            local id = projected.id :: integer
            local id_str = tostring(id)
            local ts = timestamp_of(projected)
            local ver = version_of(projected, ts)
            local before_backfill = (prev_wm == nil and backfill_since ~= nil and ts ~= nil and ts < backfill_since)

            if ts and not before_backfill then
                if not sweep_wm or ts > sweep_wm then
                    sweep_wm = ts
                    sweep_seen = { [id_str] = ver }
                elseif ts == sweep_wm then
                    sweep_seen[id_str] = ver
                end
            end

            local already_seen = false
            if prev_wm ~= nil and ts ~= nil then
                if ts < prev_wm then
                    already_seen = true
                elseif ts == prev_wm and prev_seen[id_str] == ver then
                    already_seen = true
                end
            end

            if not before_backfill and not already_seen and not emitted[id_str] then
                emitted[id_str] = true
                local key = item_key(conn.site_url, kind, id)
                local op = (phase == "trash" or projected.status == "trash") and "delete" or "upsert"
                local payload: Map = {
                    external_source = "woocommerce",
                    external_id = key,
                    external_version = ver,
                    source_version = ver,
                    site_url = conn.site_url,
                    record = projected,
                }
                items[#items + 1] = {
                    item_key = key,
                    source_version = ver,
                    dedup_key = key .. ":" .. op .. ":" .. ver,
                    op = op,
                    occurred_at = ts,
                    payload = payload,
                }
            end
        end
    end

    local total_pages = api.header_integer(response.headers, "X-WP-TotalPages")
    local page_has_more: boolean
    if total_pages ~= nil then
        page_has_more = page < total_pages
    else
        page_has_more = #rows >= size
    end

    local next_cursor: Map
    local has_more: boolean
    if page_has_more then
        has_more = true
        next_cursor = {
            scope = scope,
            page = page + 1,
            size = size,
            status = phase,
            active_since = active_since,
            prev_wm = prev_wm,
            prev_seen = bound_seen(prev_seen),
            sweep_wm = sweep_wm,
            sweep_seen = bound_seen(sweep_seen),
        }
    elseif phase ~= "trash" and scan_trash then
        has_more = true
        next_cursor = {
            scope = scope,
            page = 1,
            size = size,
            status = "trash",
            active_since = active_since,
            prev_wm = prev_wm,
            prev_seen = bound_seen(prev_seen),
            sweep_wm = sweep_wm,
            sweep_seen = bound_seen(sweep_seen),
        }
    else
        has_more = false
        next_cursor = finalize_incremental_cursor(scope, prev_wm, prev_seen, sweep_wm, sweep_seen, backfill_since)
    end

    local out: Map = {
        success = true,
        items = items,
        has_more = has_more,
        next_cursor = next_cursor,
    }
    if has_more and #items == 0 then
        out.retry_after_ms = EMPTY_RETRY_MS
    end
    return out
end

-- Customers endpoint does not natively support modified_after; paginate
-- deterministically by id ascending with bounded cursor and full-version hashing.
local function pull_customers_impl(req: types.PullRequest): Map
    local conn, config, deadline, failed = open_source(req)
    if not conn or not config then return failed :: Map end

    local role = "customer"
    if config.role ~= nil and config.role ~= "" then
        if not wc.CUSTOMER_ROLES[config.role :: string] then
            return writable.fail("Invalid WooCommerce customer role filter", "invalid_config", false, "flow")
        end
        role = config.role :: string
    end

    local backfill_since: string? = nil
    if config.backfill_since ~= nil and config.backfill_since ~= "" then
        backfill_since = wc.validate_timestamp(config.backfill_since)
        if not backfill_since then
            return writable.fail("WooCommerce backfill_since must be an ISO-8601 UTC timestamp", "invalid_config", false, "flow")
        end
    end

    local scope = conn.component_id .. "\0" .. conn.site_url .. "#wc_customer#" .. role
    local size = limit_for(req.limit)
    local cursor: types.Cursor = type(req.cursor) == "table" and (req.cursor :: types.Cursor) or {}
    if cursor.scope and cursor.scope ~= scope then
        return writable.fail("WooCommerce source scope changed; create a new Sync", "invalid_config", false, "flow")
    end

    local page: integer = cursor.page and math.max(1, math.tointeger(tonumber(cursor.page)) or 1) or 1
    if cursor.size and cursor.size ~= size then page = 1 end

    local query: types.Query = {
        page = page,
        per_page = size,
        orderby = "id",
        order = "asc",
        role = role,
    }
    local response, err = api.request_wc_json(conn, "GET", "/customers", query, nil, deadline)
    if not response then return api.failure(nil, err) end
    if not response.success then
        if page > 1 and response.upstream_code == "rest_post_invalid_page_number" then
            return { success = true, items = {}, has_more = false, next_cursor = { scope = scope } }
        end
        return api.failure(response, nil)
    end
    if not is_json_array(response.data) then
        return writable.fail("WooCommerce returned a non-array customer page", "provider_unavailable", true, "provider")
    end

    local rows = response.data :: { unknown }
    local items: { Map } = {}
    local last_id: integer = cursor.last_id or 0

    for _, raw in ipairs(rows) do
        local projected = wc.project_customer(conn, raw)
        if projected then
            local id = projected.id :: integer
            last_id = math.max(last_id, id)
            local ts = timestamp_of(projected)
            local created = wc.validate_timestamp(projected.date_created_gmt)
            local before_backfill = (backfill_since ~= nil and created ~= nil and created < backfill_since)
            if not before_backfill then
                local key = item_key(conn.site_url, "wc_customer", id)
                local ver = version_of(projected, ts)
                items[#items + 1] = {
                    item_key = key,
                    source_version = ver,
                    dedup_key = key .. ":upsert:" .. ver,
                    op = "upsert",
                    occurred_at = ts,
                    payload = {
                        external_source = "woocommerce",
                        external_id = key,
                        external_version = ver,
                        source_version = ver,
                        site_url = conn.site_url,
                        record = projected,
                    },
                }
            end
        end
    end

    local total_pages = api.header_integer(response.headers, "X-WP-TotalPages")
    local has_more: boolean
    if total_pages ~= nil then
        has_more = page < total_pages
    else
        has_more = #rows >= size
    end

    local next_cursor: Map = has_more
        and { scope = scope, page = page + 1, size = size, last_id = last_id }
        or { scope = scope }
    local out: Map = {
        success = true,
        items = items,
        has_more = has_more,
        next_cursor = next_cursor,
    }
    if has_more and #items == 0 then
        out.retry_after_ms = EMPTY_RETRY_MS
    end
    return out
end

-- Two-pass SHA-256 verified reconciliation matching wordpress/src/source/source.lua:
-- enforces X-WP-Total stability, strictly ascending IDs across pages, restarts on
-- page/count/order drift or rest_post_invalid_page_number, and confirms two
-- identical full-key passes before completing so mid-sweep mutations never cause
-- false deletions.
local function empty_reconcile(scope: string, size: integer): types.Cursor
    return { scope = scope, size = size, page = 1, last_id = 0, digest = "", pass = 1 }
end

local function restart_reconcile(scope: string, size: integer): Map
    return { success = true, keys = {}, next_cursor = empty_reconcile(scope, size), has_more = true, retry_after_ms = 1000 }
end

local function validate_reconcile_page(response: types.Result, page: integer, size: integer, previous_total: unknown, last_id: integer): (integer?, integer?, integer?)
    local total = api.header_integer(response.headers, "X-WP-Total")
    local pages = api.header_integer(response.headers, "X-WP-TotalPages")
    if not total or not pages or not is_json_array(response.data) then return nil end
    local expected_pages = math.ceil((total :: integer) / size)
    if pages ~= expected_pages and not (total == 0 and pages == 1) then return nil end
    if previous_total ~= nil and total ~= previous_total then return nil end
    if page > math.max(1, pages :: integer) then return nil end
    local rows = response.data :: { unknown }
    if #rows ~= math.min(size, math.max(0, (total :: integer) - (page - 1) * size)) then return nil end
    local current_last = last_id
    for _, raw in ipairs(rows) do
        local id = type(raw) == "table" and output.id((raw :: Map).id) or nil
        if not id or (id :: integer) <= current_last then return nil end
        current_last = id :: integer
    end
    return pages, total, current_last
end

local function reconcile_keys(req: types.PullRequest, kind: string, endpoint: string, extra_query: (types.SourceConfig) -> (types.Query?, string?, Map?)): Map
    local conn, config, deadline, failed = open_source(req)
    if not conn or not config then return failed :: Map end

    local extra, filter_key, q_fail = extra_query(config)
    if q_fail then return q_fail end

    local scope = conn.component_id .. "\0" .. conn.site_url .. "#" .. kind .. "#" .. (filter_key or "") .. "#keys"
    local size = limit_for(req.limit)
    local cursor: types.Cursor = type(req.cursor) == "table" and (req.cursor :: types.Cursor) or {}
    if cursor.scope and cursor.scope ~= scope then
        return writable.fail("WooCommerce reconcile scope changed; create a new Sync", "invalid_config", false, "flow")
    end
    if cursor.size ~= size then
        return restart_reconcile(scope, size)
    end

    local page: integer = cursor.page or 1
    local query: types.Query = { page = page, per_page = size, orderby = "id", order = "asc" }
    for k, v in pairs(extra or {}) do query[k] = v end

    local response, err = api.request_wc_json(conn, "GET", endpoint, query, nil, deadline)
    if not response then return api.failure(nil, err) end
    if not response.success then
        if page > 1 and response.upstream_code == "rest_post_invalid_page_number" then
            return restart_reconcile(scope, size)
        end
        return api.failure(response, nil)
    end

    local pages, total, last_id = validate_reconcile_page(response, page, size, cursor.total, cursor.last_id or 0)
    if not pages or not total or not last_id then
        return restart_reconcile(scope, size)
    end

    local keys: { string } = {}
    for _, raw in ipairs(response.data :: { unknown }) do
        local row = raw :: Map
        local id = output.id(row.id)
        if id and row.status ~= "trash" then
            keys[#keys + 1] = item_key(conn.site_url, kind, id)
        end
    end

    local digest, digest_err = hash.sha256((cursor.digest or "") .. "\0" .. table.concat(keys, "\0"))
    if not digest or digest_err then
        return writable.fail("Could not verify WooCommerce reconciliation page", "provider_error", true, "provider")
    end

    local next_cursor: types.Cursor
    local more = page < (pages :: integer)
    if more then
        next_cursor = {
            scope = scope,
            size = size,
            page = page + 1,
            total = total,
            last_id = last_id,
            digest = digest,
            pass = cursor.pass or 1,
            expected = cursor.expected,
        }
    elseif (cursor.pass or 1) == 1 then
        next_cursor = empty_reconcile(scope, size)
        next_cursor.pass = 2
        next_cursor.expected = digest
        more = true
    elseif cursor.expected ~= digest then
        return restart_reconcile(scope, size)
    else
        next_cursor = { scope = scope }
    end

    return {
        success = true,
        keys = keys,
        next_cursor = next_cursor,
        has_more = more,
        retry_after_ms = more and #keys == 0 and 0 or nil,
    }
end

function M.pull_wc_products(req: types.PullRequest): Map
    return pull_incremental(req, "wc_product", "/products", wc.project_product, SOURCE_PRODUCT_STATUSES)
end

function M.wc_products_keys(req: types.PullRequest): Map
    return reconcile_keys(req, "wc_product", "/products", function(cfg: types.SourceConfig): (types.Query?, string?, Map?)
        local status = "any"
        if cfg.status ~= nil and cfg.status ~= "" then
            if cfg.status == "trash" then
                return nil, nil, writable.fail(
                    "WooCommerce source status filter cannot be 'trash'; use 'any' to reconcile live products",
                    "invalid_config",
                    false,
                    "flow"
                )
            end
            if not SOURCE_PRODUCT_STATUSES[cfg.status :: string] then
                return nil, nil, writable.fail("Invalid WooCommerce product status filter", "invalid_config", false, "flow")
            end
            status = cfg.status :: string
        end
        return { status = status }, status, nil
    end)
end

function M.pull_wc_orders(req: types.PullRequest): Map
    return pull_incremental(req, "wc_order", "/orders", wc.project_order, SOURCE_ORDER_STATUSES)
end

function M.wc_orders_keys(req: types.PullRequest): Map
    return reconcile_keys(req, "wc_order", "/orders", function(cfg: types.SourceConfig): (types.Query?, string?, Map?)
        local status = "any"
        if cfg.status ~= nil and cfg.status ~= "" then
            if cfg.status == "trash" then
                return nil, nil, writable.fail(
                    "WooCommerce source status filter cannot be 'trash'; use 'any' to reconcile live orders",
                    "invalid_config",
                    false,
                    "flow"
                )
            end
            if not SOURCE_ORDER_STATUSES[cfg.status :: string] then
                return nil, nil, writable.fail("Invalid WooCommerce order status filter", "invalid_config", false, "flow")
            end
            status = cfg.status :: string
        end
        return { status = status }, status, nil
    end)
end

function M.pull_wc_customers(req: types.PullRequest): Map
    return pull_customers_impl(req)
end

function M.wc_customers_keys(req: types.PullRequest): Map
    return reconcile_keys(req, "wc_customer", "/customers", function(cfg: types.SourceConfig): (types.Query?, string?, Map?)
        local role = "customer"
        if cfg.role ~= nil and cfg.role ~= "" then
            if not wc.CUSTOMER_ROLES[cfg.role :: string] then
                return nil, nil, writable.fail("Invalid WooCommerce customer role filter", "invalid_config", false, "flow")
            end
            role = cfg.role :: string
        end
        return { role = role }, role, nil
    end)
end

return M
