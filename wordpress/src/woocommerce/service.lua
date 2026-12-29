-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Consolidated WooCommerce REST API v3 domain service.
-- Reuses kickside.wordpress.client (connection, transport, api, output).
local api = require("api")
local canonical = require("canonical")
local output = require("output")
local result = require("result")
local trim = require("text_trim").trim
local transport = require("transport")
local types = require("types")

local M = {}

type Map = { [string]: unknown }

M.PRODUCT_STATUSES = { any = true, draft = true, pending = true, private = true, publish = true, trash = true }
M.WRITE_PRODUCT_STATUSES = { draft = true, pending = true, private = true, publish = true }
M.PRODUCT_TYPES = { simple = true, grouped = true, external = true, variable = true }
M.STOCK_STATUSES = { instock = true, outofstock = true, onbackorder = true }
M.CATALOG_VISIBILITY = { visible = true, catalog = true, search = true, hidden = true }
M.PRODUCT_ORDERBY = {
    date = true, id = true, include = true, title = true, slug = true,
    price = true, popularity = true, rating = true, modified = true,
}

M.ORDER_STATUSES = {
    any = true, pending = true, processing = true, ["on-hold"] = true,
    completed = true, cancelled = true, refunded = true, failed = true, trash = true,
}
M.WRITE_ORDER_STATUSES = {
    pending = true, processing = true, ["on-hold"] = true,
    completed = true, cancelled = true, refunded = true, failed = true,
}
M.ORDER_ORDERBY = { date = true, id = true, include = true, title = true, slug = true, modified = true }
M.ORDER_NOTE_TYPES = { any = true, customer = true, internal = true }

M.CUSTOMER_ROLES = {
    all = true, administrator = true, editor = true, author = true,
    contributor = true, subscriber = true, customer = true, shop_manager = true,
}
M.CUSTOMER_ORDERBY = { id = true, include = true, name = true, registered_date = true }

M.COUPON_ORDERBY = { date = true, id = true, include = true, title = true, slug = true, modified = true }
M.DISCOUNT_TYPES = { percent = true, fixed_cart = true, fixed_product = true }
M.REPORT_PERIODS = { week = true, month = true, last_month = true, year = true }
M.SORT_ORDERS = { asc = true, desc = true }

local DAYS_IN_MONTH = { 31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }

function M.validate_date_ymd(raw: unknown): string?
    if type(raw) ~= "string" then return nil end
    local s = trim(raw :: string)
    local y_s, m_s, d_s = s:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    if not y_s then return nil end
    local y = tonumber(y_s)
    local m = tonumber(m_s)
    local d = tonumber(d_s)
    if not y or not m or not d or m < 1 or m > 12 or d < 1 then return nil end
    local max_day = DAYS_IN_MONTH[m]
    if m == 2 then
        local leap = (y % 4 == 0 and y % 100 ~= 0) or (y % 400 == 0)
        max_day = leap and 29 or 28
    end
    if d > max_day then return nil end
    return s
end

function M.validate_timestamp(raw: unknown): string?
    if type(raw) ~= "string" then return nil end
    local s = trim(raw :: string)
    local date_part, hh_s, mm_s, ss_s = s:match("^(%d%d%d%d%-%d%d%-%d%d)T(%d%d):(%d%d):(%d%d)Z?$")
    if not date_part or not M.validate_date_ymd(date_part) then return nil end
    local hh, mm, ss = tonumber(hh_s), tonumber(mm_s), tonumber(ss_s)
    if not hh or not mm or not ss or hh > 23 or mm > 59 or ss > 59 then return nil end
    if s:sub(-1) == "Z" then return s end
    return s .. "Z"
end

function M.validate_decimal(raw: unknown, allow_empty: boolean?): string?
    if type(raw) == "number" then
        if raw ~= raw or raw < 0 or raw == math.huge then return nil end
        return string.format("%.2f", raw)
    end
    if type(raw) ~= "string" then return nil end
    local s = trim(raw :: string)
    if s == "" then return allow_empty and "" or nil end
    if #s > 32 or not s:match("^%d+%.?%d*$") or s:match("%.$") then return nil end
    local n = tonumber(s)
    if not n or n < 0 or n == math.huge then return nil end
    return s
end

local function validate_enum(raw: unknown, allowed: { [string]: boolean }, default: string?, label: string): (string?, error?)
    if raw == nil or raw == "" then return default, nil end
    if type(raw) ~= "string" or not allowed[raw :: string] then
        return nil, errors.new({ kind = errors.INVALID, message = "Invalid WooCommerce " .. label })
    end
    return raw :: string, nil
end

local function opt_str(conn: types.Conn, raw: unknown, max_len: integer, label: string): (string?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce " .. label .. " must be a string" })
    end
    local s = raw :: string
    if #s > max_len or s:find("[%z\1-\8\11\12\14-\31]") then
        return nil, errors.new({ kind = errors.INVALID, message = "Invalid WooCommerce " .. label })
    end
    if output.contains_secret(conn, s) then
        return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce " .. label .. " contains credential material" })
    end
    return s, nil
end

local function opt_int_array(raw: unknown, max_items: integer, label: string): ({ integer }?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce " .. label .. " must be an array of positive integers" })
    end
    local out: { integer } = {}
    local list = raw :: { unknown }
    if #list > max_items then
        return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce " .. label .. " exceeds maximum item limit" })
    end
    for i, item in ipairs(list) do
        local id = output.id(item)
        if not id then
            return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce " .. label .. "[" .. tostring(i) .. "] must be a positive integer" })
        end
        out[#out + 1] = id
    end
    return out, nil
end

local function page_query(args: Map): (types.Query?, error?)
    local page = 1
    if args.page ~= nil then
        local p = output.id(args.page)
        if not p then return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce page must be a positive integer" }) end
        page = p
    end
    local limit = 20
    if args.limit ~= nil then
        local l = output.id(args.limit)
        if not l or l > 100 then
            return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce limit must be an integer between 1 and 100" })
        end
        limit = l
    end
    local q: types.Query = { page = page, per_page = limit }
    if args.search ~= nil and args.search ~= "" then
        if type(args.search) ~= "string" then
            return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce search must be a string" })
        end
        local s = output.bound(trim(args.search :: string), 256)
        if s ~= "" then q.search = s end
    end
    return q, nil
end

local function visible_opt(conn: types.Conn, val: unknown, limit: integer): string?
    if type(val) ~= "string" then return nil end
    if output.contains_secret(conn, val :: string) then return nil end
    return output.bound(val :: string, limit)
end

local function project_categories(conn: types.Conn, raw: unknown): { Map }
    local out: { Map } = {}
    if type(raw) ~= "table" then return out end
    for i, item in ipairs(raw :: { unknown }) do
        if i > 50 then break end
        if type(item) == "table" then
            local row = item :: Map
            local id = output.id(row.id)
            if id then
                out[#out + 1] = {
                    id = id,
                    name = output.visible(conn, row.name, 256),
                    slug = output.visible(conn, row.slug, 200),
                }
            end
        end
    end
    return out
end

local function project_address(conn: types.Conn, raw: unknown): Map?
    if type(raw) ~= "table" then return nil end
    local r = raw :: Map
    return {
        first_name = output.visible(conn, r.first_name, 128),
        last_name = output.visible(conn, r.last_name, 128),
        company = output.visible(conn, r.company, 256),
        address_1 = output.visible(conn, r.address_1, 256),
        address_2 = output.visible(conn, r.address_2, 256),
        city = output.visible(conn, r.city, 128),
        state = output.visible(conn, r.state, 128),
        postcode = output.visible(conn, r.postcode, 64),
        country = output.visible(conn, r.country, 16),
        email = visible_opt(conn, r.email, 256),
        phone = visible_opt(conn, r.phone, 64),
    }
end

local function attach_version(out: Map): Map?
    local digest, err = canonical.hash(out)
    if err or type(digest) ~= "string" or digest == "" then return nil end
    out.version = digest
    return out
end

function M.project_product(conn: types.Conn, raw: unknown): Map?
    if type(raw) ~= "table" then return nil end
    local row = raw :: Map
    local id = output.id(row.id)
    if not id then return nil end
    local out: Map = {
        id = id,
        name = output.visible(conn, row.name, 512),
        slug = output.visible(conn, row.slug, 256),
        permalink = api.link(conn, output.visible(conn, row.permalink, 2048)),
        type = output.visible(conn, row.type, 64),
        status = output.visible(conn, row.status, 64),
        catalog_visibility = output.visible(conn, row.catalog_visibility, 64),
        sku = output.visible(conn, row.sku, 128),
        price = output.visible(conn, row.price, 64),
        regular_price = output.visible(conn, row.regular_price, 64),
        sale_price = output.visible(conn, row.sale_price, 64),
        on_sale = row.on_sale == true,
        purchasable = row.purchasable == true,
        manage_stock = row.manage_stock == true,
        stock_quantity = type(row.stock_quantity) == "number" and math.tointeger(row.stock_quantity) or nil,
        stock_status = output.visible(conn, row.stock_status, 64),
        description = output.visible(conn, row.description, 65536),
        short_description = output.visible(conn, row.short_description, 4096),
        categories = project_categories(conn, row.categories),
        date_created_gmt = visible_opt(conn, row.date_created_gmt, 64),
        date_modified_gmt = visible_opt(conn, row.date_modified_gmt, 64),
    }
    return attach_version(out)
end

function M.project_variation(conn: types.Conn, raw: unknown): Map?
    if type(raw) ~= "table" then return nil end
    local row = raw :: Map
    local id = output.id(row.id)
    if not id then return nil end
    local attrs: { Map } = {}
    if type(row.attributes) == "table" then
        for i, attr in ipairs(row.attributes :: { unknown }) do
            if i > 50 then break end
            if type(attr) == "table" then
                local a = attr :: Map
                attrs[#attrs + 1] = {
                    id = output.id(a.id),
                    name = output.visible(conn, a.name, 128),
                    option = output.visible(conn, a.option, 256),
                }
            end
        end
    end
    local out: Map = {
        id = id,
        sku = output.visible(conn, row.sku, 128),
        status = output.visible(conn, row.status, 64),
        price = output.visible(conn, row.price, 64),
        regular_price = output.visible(conn, row.regular_price, 64),
        sale_price = output.visible(conn, row.sale_price, 64),
        on_sale = row.on_sale == true,
        manage_stock = row.manage_stock == true,
        stock_quantity = type(row.stock_quantity) == "number" and math.tointeger(row.stock_quantity) or nil,
        stock_status = output.visible(conn, row.stock_status, 64),
        attributes = attrs,
        permalink = api.link(conn, output.visible(conn, row.permalink, 2048)),
        date_created_gmt = visible_opt(conn, row.date_created_gmt, 64),
        date_modified_gmt = visible_opt(conn, row.date_modified_gmt, 64),
    }
    return attach_version(out)
end

function M.project_order(conn: types.Conn, raw: unknown): Map?
    if type(raw) ~= "table" then return nil end
    local row = raw :: Map
    local id = output.id(row.id)
    if not id then return nil end
    local line_items: { Map } = {}
    if type(row.line_items) == "table" then
        for i, item in ipairs(row.line_items :: { unknown }) do
            if i > 100 then break end
            if type(item) == "table" then
                local li = item :: Map
                line_items[#line_items + 1] = {
                    id = output.id(li.id),
                    name = output.visible(conn, li.name, 256),
                    product_id = output.id(li.product_id),
                    variation_id = type(li.variation_id) == "number" and math.tointeger(li.variation_id) or 0,
                    quantity = type(li.quantity) == "number" and math.tointeger(li.quantity) or 0,
                    sku = output.visible(conn, li.sku, 128),
                    subtotal = output.visible(conn, li.subtotal, 64),
                    total = output.visible(conn, li.total, 64),
                }
            end
        end
    end
    local out: Map = {
        id = id,
        number = output.visible(conn, row.number, 64),
        status = output.visible(conn, row.status, 64),
        currency = output.visible(conn, row.currency, 16),
        total = output.visible(conn, row.total, 64),
        subtotal = visible_opt(conn, row.subtotal, 64),
        discount_total = output.visible(conn, row.discount_total, 64),
        shipping_total = output.visible(conn, row.shipping_total, 64),
        total_tax = output.visible(conn, row.total_tax, 64),
        customer_id = type(row.customer_id) == "number" and math.tointeger(row.customer_id) or 0,
        payment_method = output.visible(conn, row.payment_method, 128),
        payment_method_title = output.visible(conn, row.payment_method_title, 256),
        billing = project_address(conn, row.billing),
        shipping = project_address(conn, row.shipping),
        line_items = line_items,
        date_created_gmt = visible_opt(conn, row.date_created_gmt, 64),
        date_modified_gmt = visible_opt(conn, row.date_modified_gmt, 64),
        date_paid_gmt = visible_opt(conn, row.date_paid_gmt, 64),
        date_completed_gmt = visible_opt(conn, row.date_completed_gmt, 64),
    }
    return attach_version(out)
end

function M.project_order_note(conn: types.Conn, raw: unknown): Map?
    if type(raw) ~= "table" then return nil end
    local row = raw :: Map
    local id = output.id(row.id)
    if not id then return nil end
    return {
        id = id,
        author = output.visible(conn, row.author, 256),
        date_created_gmt = visible_opt(conn, row.date_created_gmt, 64),
        note = output.visible(conn, row.note, 8192),
        customer_note = row.customer_note == true,
        added_by_user = row.added_by_user == true,
    }
end

function M.project_customer(conn: types.Conn, raw: unknown): Map?
    if type(raw) ~= "table" then return nil end
    local row = raw :: Map
    local id = output.id(row.id)
    if not id then return nil end
    local out: Map = {
        id = id,
        email = output.visible(conn, row.email, 256),
        first_name = output.visible(conn, row.first_name, 128),
        last_name = output.visible(conn, row.last_name, 128),
        username = output.visible(conn, row.username, 128),
        role = output.visible(conn, row.role, 64),
        is_paying_customer = row.is_paying_customer == true,
        billing = project_address(conn, row.billing),
        shipping = project_address(conn, row.shipping),
        date_created_gmt = visible_opt(conn, row.date_created_gmt, 64),
        date_modified_gmt = visible_opt(conn, row.date_modified_gmt, 64),
    }
    return attach_version(out)
end

function M.project_coupon(conn: types.Conn, raw: unknown): Map?
    if type(raw) ~= "table" then return nil end
    local row = raw :: Map
    local id = output.id(row.id)
    if not id then return nil end
    local out: Map = {
        id = id,
        code = output.visible(conn, row.code, 128),
        amount = output.visible(conn, row.amount, 64),
        discount_type = output.visible(conn, row.discount_type, 64),
        description = output.visible(conn, row.description, 2048),
        date_expires_gmt = visible_opt(conn, row.date_expires_gmt, 64),
        usage_count = type(row.usage_count) == "number" and math.tointeger(row.usage_count) or 0,
        usage_limit = type(row.usage_limit) == "number" and math.tointeger(row.usage_limit) or nil,
        usage_limit_per_user = type(row.usage_limit_per_user) == "number" and math.tointeger(row.usage_limit_per_user) or nil,
        individual_use = row.individual_use == true,
        free_shipping = row.free_shipping == true,
        minimum_amount = output.visible(conn, row.minimum_amount, 64),
        maximum_amount = output.visible(conn, row.maximum_amount, 64),
        date_created_gmt = visible_opt(conn, row.date_created_gmt, 64),
        date_modified_gmt = visible_opt(conn, row.date_modified_gmt, 64),
    }
    return attach_version(out)
end

local function project_sales_report(conn: types.Conn, raw: unknown): Map?
    if type(raw) ~= "table" then return nil end
    local row = raw :: Map
    local totals: Map = {}
    if type(row.totals) == "table" then
        local count = 0
        for period_key, bucket in pairs(row.totals :: Map) do
            count = count + 1
            if count > 400 then break end
            if type(period_key) == "string" and type(bucket) == "table" then
                local b = bucket :: Map
                local safe_key = output.visible(conn, period_key, 32)
                if safe_key ~= "" then
                    totals[safe_key] = {
                        sales = output.visible(conn, b.sales, 64),
                        orders = type(b.orders) == "number" and math.tointeger(b.orders) or 0,
                        items = type(b.items) == "number" and math.tointeger(b.items) or 0,
                        tax = output.visible(conn, b.tax, 64),
                        shipping = output.visible(conn, b.shipping, 64),
                        discount = output.visible(conn, b.discount, 64),
                        customers = type(b.customers) == "number" and math.tointeger(b.customers) or 0,
                    }
                end
            end
        end
    end
    return {
        total_sales = output.visible(conn, row.total_sales, 64),
        net_sales = output.visible(conn, row.net_sales, 64),
        average_sales = output.visible(conn, row.average_sales, 64),
        total_orders = type(row.total_orders) == "number" and math.tointeger(row.total_orders) or 0,
        total_items = type(row.total_items) == "number" and math.tointeger(row.total_items) or 0,
        total_tax = output.visible(conn, row.total_tax, 64),
        total_shipping = output.visible(conn, row.total_shipping, 64),
        total_refunds = type(row.total_refunds) == "number" and math.tointeger(row.total_refunds) or 0,
        total_discount = output.visible(conn, row.total_discount, 64),
        totals_grouped_by = output.visible(conn, row.totals_grouped_by, 32),
        total_customers = type(row.total_customers) == "number" and math.tointeger(row.total_customers) or 0,
        totals = totals,
    }
end

local function open_read(args: unknown): (types.Conn?, Map?, error?)
    local a: Map = type(args) == "table" and (args :: Map) or {}
    local conn, err = transport.bound(type(a.connection_id) == "string" and (a.connection_id :: string) or nil, false)
    if not conn then return nil, nil, err end
    return conn, a, nil
end

local function open_write(args: unknown): (types.Conn?, Map?, error?)
    local a: Map = type(args) == "table" and (args :: Map) or {}
    if a.confirm ~= true then
        return nil, nil, errors.new({ kind = errors.INVALID, message = "WooCommerce write mutations require confirm = true" })
    end
    local conn, err = transport.bound(type(a.connection_id) == "string" and (a.connection_id :: string) or nil, true)
    if not conn then return nil, nil, err end
    if conn.wc_access_mode ~= "read_write" then
        return nil, nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "WooCommerce connection is configured for read_only access; set wc_access_mode to read_write to permit WooCommerce writes",
        })
    end
    return conn, a, nil
end

local function deadline_of(a: Map): string?
    return type(a.deadline) == "string" and (a.deadline :: string) or nil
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

local function wc_list(conn: types.Conn, path: string, query: types.Query, project: (types.Conn, unknown) -> Map?, deadline: string?)
    local response, err = api.request_wc_json(conn, "GET", path, query, nil, deadline)
    if not response then return nil, err end
    if not response.success then return nil, api.response_error(response) end
    if not is_json_array(response.data) then
        return result.domain_error("Invalid WooCommerce list response")
    end
    local rows: { Map } = {}
    for _, raw in ipairs(response.data :: { unknown }) do
        local item = project(conn, raw)
        if item then rows[#rows + 1] = item end
    end
    local page_num = type(query.page) == "number" and math.floor(query.page :: number) or nil
    local out: Map = {
        success = true,
        data = rows,
        total = api.header_integer(response.headers, "X-WP-Total"),
        total_pages = api.header_integer(response.headers, "X-WP-TotalPages"),
        next_page = page_num and api.next_page(response.headers, page_num) or nil,
    }
    return result.ok(out)
end

local function wc_get(conn: types.Conn, path: string, query: types.Query?, project: (types.Conn, unknown) -> Map?, deadline: string?)
    local response, err = api.request_wc_json(conn, "GET", path, query, nil, deadline)
    if not response then return nil, err end
    if not response.success then return nil, api.response_error(response) end
    local item = project(conn, response.data)
    if not item then return result.domain_error("Invalid WooCommerce record response") end
    return result.ok({ success = true, data = item })
end

-- Direct mutation response handler: post-2xx malformed or unconfirmable bodies
-- MUST fail NON-RETRYABLE so direct callers do not duplicate store mutations.
local function wc_direct_mutation(conn: types.Conn, method: string, path: string, body: unknown, project: (types.Conn, unknown) -> Map?, deadline: string?)
    local response, err = api.request_wc_json(conn, method, path, nil, body, deadline)
    if not response then return nil, err end
    if not response.success then
        if response.error_kind == types.ERROR_INVALID_RESPONSE then
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                retryable = false,
                message = "WooCommerce answered the mutation with a non-JSON 2xx response; inspect store state before retrying",
                details = { status_code = response.status_code, error_kind = response.error_kind },
            })
        end
        return nil, api.response_error(response)
    end
    local projected = project(conn, response.data)
    if not projected then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = false,
            message = "WooCommerce answered the mutation but the returned record could not be confirmed; inspect store state before retrying",
            details = { status_code = response.status_code },
        })
    end
    return result.ok({ success = true, data = projected })
end

function M.compile_product_body(conn: types.Conn, a: Map, is_create: boolean): (Map?, error?)
    local body: Map = {}
    if is_create then
        local name, n_err = opt_str(conn, a.name, 512, "product name")
        if n_err then return nil, n_err end
        if not name or trim(name) == "" then
            return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce product name is required" })
        end
        body.name = trim(name)
        local ptype, t_err = validate_enum(a.type, M.PRODUCT_TYPES, "simple", "product type")
        if t_err then return nil, t_err end
        body.type = ptype
        local status, s_err = validate_enum(a.status, M.WRITE_PRODUCT_STATUSES, "draft", "product status")
        if s_err then return nil, s_err end
        body.status = status
    else
        if a.name ~= nil then
            local name, n_err = opt_str(conn, a.name, 512, "product name")
            if n_err then return nil, n_err end
            if not name or trim(name) == "" then
                return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce product name cannot be empty" })
            end
            body.name = trim(name)
        end
        if a.status ~= nil then
            local status, s_err = validate_enum(a.status, M.WRITE_PRODUCT_STATUSES, nil, "product status")
            if s_err then return nil, s_err end
            body.status = status
        end
    end

    if a.sku ~= nil then
        local sku, err = opt_str(conn, a.sku, 100, "SKU")
        if err then return nil, err end
        body.sku = sku
    end
    if a.regular_price ~= nil then
        local price = M.validate_decimal(a.regular_price, false)
        if not price then return nil, errors.new({ kind = errors.INVALID, message = "Invalid WooCommerce regular_price" }) end
        body.regular_price = price
    end
    if a.sale_price ~= nil then
        local sale = M.validate_decimal(a.sale_price, true)
        if sale == nil then return nil, errors.new({ kind = errors.INVALID, message = "Invalid WooCommerce sale_price" }) end
        body.sale_price = sale
    end
    if a.description ~= nil then
        local desc, err = opt_str(conn, a.description, 65536, "description")
        if err then return nil, err end
        body.description = desc
    end
    if a.short_description ~= nil then
        local sdesc, err = opt_str(conn, a.short_description, 4096, "short_description")
        if err then return nil, err end
        body.short_description = sdesc
    end
    if a.manage_stock ~= nil then
        if type(a.manage_stock) ~= "boolean" then
            return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce manage_stock must be a boolean" })
        end
        body.manage_stock = a.manage_stock
    end
    if a.stock_quantity ~= nil then
        local qty = type(a.stock_quantity) == "number" and math.tointeger(a.stock_quantity) or nil
        if qty == nil or (qty :: integer) < 0 then
            return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce stock_quantity must be a non-negative integer" })
        end
        body.stock_quantity = qty
    end
    if a.stock_status ~= nil then
        local ss, err = validate_enum(a.stock_status, M.STOCK_STATUSES, nil, "stock_status")
        if err then return nil, err end
        body.stock_status = ss
    end
    if a.catalog_visibility ~= nil then
        local cv, err = validate_enum(a.catalog_visibility, M.CATALOG_VISIBILITY, nil, "catalog_visibility")
        if err then return nil, err end
        body.catalog_visibility = cv
    end
    if a.categories ~= nil then
        local ids, err = opt_int_array(a.categories, 50, "categories")
        if err then return nil, err end
        local cats: { Map } = {}
        for _, cid in ipairs(ids :: { integer }) do
            cats[#cats + 1] = { id = cid }
        end
        body.categories = cats
    end

    if not is_create and next(body) == nil then
        return nil, errors.new({ kind = errors.INVALID, message = "Provide at least one WooCommerce product field to update" })
    end
    return body, nil
end

-- === READ OPERATIONS ===

function M.list_products(args: unknown)
    local conn, a, err = open_read(args)
    if not conn or not a then return nil, err end
    local q, q_err = page_query(a)
    if not q then return nil, q_err end

    local status, s_err = validate_enum(a.status, M.PRODUCT_STATUSES, nil, "product status")
    if s_err then return nil, s_err end
    if status then q.status = status end

    local ptype, t_err = validate_enum(a.type, M.PRODUCT_TYPES, nil, "product type")
    if t_err then return nil, t_err end
    if ptype then q.type = ptype end

    local stock, st_err = validate_enum(a.stock_status, M.STOCK_STATUSES, nil, "stock_status")
    if st_err then return nil, st_err end
    if stock then q.stock_status = stock end

    local orderby, ob_err = validate_enum(a.orderby, M.PRODUCT_ORDERBY, nil, "orderby")
    if ob_err then return nil, ob_err end
    if orderby then q.orderby = orderby end

    local order, o_err = validate_enum(a.order, M.SORT_ORDERS, nil, "order")
    if o_err then return nil, o_err end
    if order then q.order = order end

    if a.sku ~= nil and a.sku ~= "" then
        local sku, sku_err = opt_str(conn, a.sku, 100, "SKU")
        if sku_err then return nil, sku_err end
        q.sku = sku
    end
    if a.category ~= nil then
        local cid = output.id(a.category)
        if not cid then return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce category must be a positive integer" }) end
        q.category = tostring(cid)
    end
    if a.modified_after ~= nil and a.modified_after ~= "" then
        local ts = M.validate_timestamp(a.modified_after)
        if not ts then return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce modified_after must be an ISO-8601 UTC timestamp" }) end
        q.modified_after = ts
        q.dates_are_gmt = true
    end
    return wc_list(conn, "/products", q, M.project_product, deadline_of(a))
end

function M.get_product(args: unknown)
    local conn, a, err = open_read(args)
    if not conn or not a then return nil, err end
    local id = output.id(a.id)
    if not id then return nil, errors.new({ kind = errors.INVALID, message = "A positive integer WooCommerce product id is required" }) end
    return wc_get(conn, "/products/" .. tostring(id), nil, M.project_product, deadline_of(a))
end

function M.list_product_variations(args: unknown)
    local conn, a, err = open_read(args)
    if not conn or not a then return nil, err end
    local product_id = output.id(a.product_id)
    if not product_id then return nil, errors.new({ kind = errors.INVALID, message = "A positive integer WooCommerce product_id is required" }) end
    local q, q_err = page_query(a)
    if not q then return nil, q_err end

    local status, s_err = validate_enum(a.status, M.PRODUCT_STATUSES, nil, "variation status")
    if s_err then return nil, s_err end
    if status then q.status = status end

    local stock, st_err = validate_enum(a.stock_status, M.STOCK_STATUSES, nil, "stock_status")
    if st_err then return nil, st_err end
    if stock then q.stock_status = stock end

    if a.sku ~= nil and a.sku ~= "" then
        local sku, sku_err = opt_str(conn, a.sku, 100, "SKU")
        if sku_err then return nil, sku_err end
        q.sku = sku
    end
    return wc_list(conn, "/products/" .. tostring(product_id) .. "/variations", q, M.project_variation, deadline_of(a))
end

function M.list_orders(args: unknown)
    local conn, a, err = open_read(args)
    if not conn or not a then return nil, err end
    local q, q_err = page_query(a)
    if not q then return nil, q_err end

    local status, s_err = validate_enum(a.status, M.ORDER_STATUSES, nil, "order status")
    if s_err then return nil, s_err end
    if status then q.status = status end

    local orderby, ob_err = validate_enum(a.orderby, M.ORDER_ORDERBY, nil, "orderby")
    if ob_err then return nil, ob_err end
    if orderby then q.orderby = orderby end

    local order, o_err = validate_enum(a.order, M.SORT_ORDERS, nil, "order")
    if o_err then return nil, o_err end
    if order then q.order = order end

    if a.customer ~= nil then
        local cid = output.id(a.customer)
        if not cid then return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce customer must be a positive integer" }) end
        q.customer = cid
    end
    if a.product ~= nil then
        local pid = output.id(a.product)
        if not pid then return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce product must be a positive integer" }) end
        q.product = pid
    end
    if a.modified_after ~= nil and a.modified_after ~= "" then
        local ts = M.validate_timestamp(a.modified_after)
        if not ts then return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce modified_after must be an ISO-8601 UTC timestamp" }) end
        q.modified_after = ts
        q.dates_are_gmt = true
    end
    if a.after ~= nil and a.after ~= "" then
        local ts = M.validate_timestamp(a.after)
        if not ts then return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce after must be an ISO-8601 UTC timestamp" }) end
        q.after = ts
        q.dates_are_gmt = true
    end
    if a.before ~= nil and a.before ~= "" then
        local ts = M.validate_timestamp(a.before)
        if not ts then return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce before must be an ISO-8601 UTC timestamp" }) end
        q.before = ts
        q.dates_are_gmt = true
    end
    return wc_list(conn, "/orders", q, M.project_order, deadline_of(a))
end

function M.get_order(args: unknown)
    local conn, a, err = open_read(args)
    if not conn or not a then return nil, err end
    local id = output.id(a.id)
    if not id then return nil, errors.new({ kind = errors.INVALID, message = "A positive integer WooCommerce order id is required" }) end
    return wc_get(conn, "/orders/" .. tostring(id), nil, M.project_order, deadline_of(a))
end

function M.list_order_notes(args: unknown)
    local conn, a, err = open_read(args)
    if not conn or not a then return nil, err end
    local order_id = output.id(a.order_id)
    if not order_id then return nil, errors.new({ kind = errors.INVALID, message = "A positive integer WooCommerce order_id is required" }) end
    local q: types.Query = {}
    local note_type, nt_err = validate_enum(a.type, M.ORDER_NOTE_TYPES, nil, "order note type")
    if nt_err then return nil, nt_err end
    if note_type then q.type = note_type end
    return wc_list(conn, "/orders/" .. tostring(order_id) .. "/notes", q, M.project_order_note, deadline_of(a))
end

function M.list_customers(args: unknown)
    local conn, a, err = open_read(args)
    if not conn or not a then return nil, err end
    local q, q_err = page_query(a)
    if not q then return nil, q_err end

    local role, r_err = validate_enum(a.role, M.CUSTOMER_ROLES, nil, "customer role")
    if r_err then return nil, r_err end
    if role then q.role = role end

    local orderby, ob_err = validate_enum(a.orderby, M.CUSTOMER_ORDERBY, nil, "orderby")
    if ob_err then return nil, ob_err end
    if orderby then q.orderby = orderby end

    local order, o_err = validate_enum(a.order, M.SORT_ORDERS, nil, "order")
    if o_err then return nil, o_err end
    if order then q.order = order end

    if a.email ~= nil and a.email ~= "" then
        local email, e_err = opt_str(conn, a.email, 256, "email")
        if e_err then return nil, e_err end
        q.email = trim(email :: string)
    end
    return wc_list(conn, "/customers", q, M.project_customer, deadline_of(a))
end

function M.list_coupons(args: unknown)
    local conn, a, err = open_read(args)
    if not conn or not a then return nil, err end
    local q, q_err = page_query(a)
    if not q then return nil, q_err end

    local orderby, ob_err = validate_enum(a.orderby, M.COUPON_ORDERBY, nil, "orderby")
    if ob_err then return nil, ob_err end
    if orderby then q.orderby = orderby end

    local order, o_err = validate_enum(a.order, M.SORT_ORDERS, nil, "order")
    if o_err then return nil, o_err end
    if order then q.order = order end

    if a.code ~= nil and a.code ~= "" then
        local code, c_err = opt_str(conn, a.code, 100, "coupon code")
        if c_err then return nil, c_err end
        q.code = trim(code :: string)
    end
    return wc_list(conn, "/coupons", q, M.project_coupon, deadline_of(a))
end

function M.get_sales_report(args: unknown)
    local conn, a, err = open_read(args)
    if not conn or not a then return nil, err end
    local q: types.Query = {}
    local period, p_err = validate_enum(a.period, M.REPORT_PERIODS, nil, "report period")
    if p_err then return nil, p_err end
    if period then q.period = period end

    local dmin: string? = nil
    local dmax: string? = nil
    if a.date_min ~= nil and a.date_min ~= "" then
        dmin = M.validate_date_ymd(a.date_min)
        if not dmin then return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce date_min must be YYYY-MM-DD" }) end
        q.date_min = dmin
    end
    if a.date_max ~= nil and a.date_max ~= "" then
        dmax = M.validate_date_ymd(a.date_max)
        if not dmax then return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce date_max must be YYYY-MM-DD" }) end
        q.date_max = dmax
    end
    if dmin and dmax and dmin > dmax then
        return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce date_min must be on or before date_max" })
    end

    local response, req_err = api.request_wc_json(conn, "GET", "/reports/sales", q, nil, deadline_of(a))
    if not response then return nil, req_err end
    if not response.success then return nil, api.response_error(response) end
    local raw = response.data
    if type(raw) ~= "table" then
        return result.domain_error("Invalid WooCommerce sales report response")
    end
    local tbl = raw :: { [unknown]: unknown }
    if next(tbl) == nil then
        return result.domain_error("WooCommerce sales report returned no data")
    end
    local reports: { Map } = {}
    if tbl[1] ~= nil then
        for i, item in ipairs(tbl :: { unknown }) do
            if i > 20 then break end
            local projected = project_sales_report(conn, item)
            if projected then reports[#reports + 1] = projected end
        end
    elseif type(tbl.total_sales) == "string" or type(tbl.net_sales) == "string" or type(tbl.totals) == "table" then
        local single = project_sales_report(conn, tbl)
        if single then reports[#reports + 1] = single end
    else
        return result.domain_error("Invalid WooCommerce sales report response")
    end
    if #reports == 0 then
        return result.domain_error("WooCommerce sales report returned no data")
    end
    return result.ok({ success = true, data = #reports == 1 and reports[1] or reports })
end

-- === APPROVAL-GATED WRITE OPERATIONS ===

function M.create_product(args: unknown)
    local conn, a, err = open_write(args)
    if not conn or not a then return nil, err end
    local body, b_err = M.compile_product_body(conn, a, true)
    if not body then return nil, b_err end
    return wc_direct_mutation(conn, "POST", "/products", body, M.project_product, deadline_of(a))
end

function M.update_product(args: unknown)
    local conn, a, err = open_write(args)
    if not conn or not a then return nil, err end
    local id = output.id(a.id)
    if not id then return nil, errors.new({ kind = errors.INVALID, message = "A positive integer WooCommerce product id is required" }) end
    local body, b_err = M.compile_product_body(conn, a, false)
    if not body then return nil, b_err end
    return wc_direct_mutation(conn, "PUT", "/products/" .. tostring(id), body, function(c: types.Conn, raw: unknown): Map?
        local projected = M.project_product(c, raw)
        if not projected or projected.id ~= id then return nil end
        return projected
    end, deadline_of(a))
end

function M.update_order_status(args: unknown)
    local conn, a, err = open_write(args)
    if not conn or not a then return nil, err end
    local id = output.id(a.id)
    if not id then return nil, errors.new({ kind = errors.INVALID, message = "A positive integer WooCommerce order id is required" }) end
    local status, s_err = validate_enum(a.status, M.WRITE_ORDER_STATUSES, nil, "order status")
    if s_err or not status then
        return nil, s_err or errors.new({ kind = errors.INVALID, message = "WooCommerce order status is required" })
    end
    return wc_direct_mutation(conn, "PUT", "/orders/" .. tostring(id), { status = status }, function(c: types.Conn, raw: unknown): Map?
        local projected = M.project_order(c, raw)
        if not projected or projected.id ~= id then return nil end
        return projected
    end, deadline_of(a))
end

function M.create_order_note(args: unknown)
    local conn, a, err = open_write(args)
    if not conn or not a then return nil, err end
    local order_id = output.id(a.order_id)
    if not order_id then return nil, errors.new({ kind = errors.INVALID, message = "A positive integer WooCommerce order_id is required" }) end
    local note, n_err = opt_str(conn, a.note, 4096, "order note")
    if n_err then return nil, n_err end
    if not note or trim(note) == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce order note text is required" })
    end
    local body: Map = {
        note = trim(note),
        customer_note = a.customer_note == true,
        added_by_user = a.added_by_user ~= false,
    }
    return wc_direct_mutation(conn, "POST", "/orders/" .. tostring(order_id) .. "/notes", body, M.project_order_note, deadline_of(a))
end

function M.create_coupon(args: unknown)
    local conn, a, err = open_write(args)
    if not conn or not a then return nil, err end
    local code, c_err = opt_str(conn, a.code, 100, "coupon code")
    if c_err then return nil, c_err end
    if not code or trim(code) == "" or (code :: string):find("[%s]") then
        return nil, errors.new({ kind = errors.INVALID, message = "A non-empty WooCommerce coupon code without whitespace is required" })
    end
    local discount_type, dt_err = validate_enum(a.discount_type, M.DISCOUNT_TYPES, "fixed_cart", "discount_type")
    if dt_err then return nil, dt_err end

    local amount = M.validate_decimal(a.amount, false)
    if not amount then
        return nil, errors.new({ kind = errors.INVALID, message = "A non-negative decimal WooCommerce coupon amount is required" })
    end
    local num_amount = tonumber(amount) or -1
    if discount_type == "percent" and (num_amount <= 0 or num_amount > 100) then
        return nil, errors.new({ kind = errors.INVALID, message = "Percent WooCommerce coupon amount must be between 0 and 100" })
    end

    local body: Map = {
        code = trim(code):lower(),
        discount_type = discount_type,
        amount = amount,
    }
    if a.description ~= nil then
        local desc, d_err = opt_str(conn, a.description, 2048, "coupon description")
        if d_err then return nil, d_err end
        body.description = desc
    end
    if a.date_expires_gmt ~= nil and a.date_expires_gmt ~= "" then
        local ts = M.validate_timestamp(a.date_expires_gmt)
        if not ts then return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce date_expires_gmt must be an ISO-8601 UTC timestamp" }) end
        body.date_expires_gmt = ts
    end
    if a.usage_limit ~= nil then
        local ul = output.id(a.usage_limit)
        if not ul then return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce usage_limit must be a positive integer" }) end
        body.usage_limit = ul
    end
    if a.usage_limit_per_user ~= nil then
        local ulu = output.id(a.usage_limit_per_user)
        if not ulu then return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce usage_limit_per_user must be a positive integer" }) end
        body.usage_limit_per_user = ulu
    end
    if a.minimum_amount ~= nil and a.minimum_amount ~= "" then
        local min_a = M.validate_decimal(a.minimum_amount, false)
        if not min_a then return nil, errors.new({ kind = errors.INVALID, message = "Invalid WooCommerce minimum_amount" }) end
        body.minimum_amount = min_a
    end
    if a.maximum_amount ~= nil and a.maximum_amount ~= "" then
        local max_a = M.validate_decimal(a.maximum_amount, false)
        if not max_a then return nil, errors.new({ kind = errors.INVALID, message = "Invalid WooCommerce maximum_amount" }) end
        body.maximum_amount = max_a
    end
    if a.individual_use ~= nil then
        if type(a.individual_use) ~= "boolean" then
            return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce individual_use must be a boolean" })
        end
        body.individual_use = a.individual_use
    end
    if a.free_shipping ~= nil then
        if type(a.free_shipping) ~= "boolean" then
            return nil, errors.new({ kind = errors.INVALID, message = "WooCommerce free_shipping must be a boolean" })
        end
        body.free_shipping = a.free_shipping
    end
    if a.product_ids ~= nil then
        local pids, p_err = opt_int_array(a.product_ids, 200, "product_ids")
        if p_err then return nil, p_err end
        body.product_ids = pids
    end
    if a.excluded_product_ids ~= nil then
        local epids, ep_err = opt_int_array(a.excluded_product_ids, 200, "excluded_product_ids")
        if ep_err then return nil, ep_err end
        body.excluded_product_ids = epids
    end

    return wc_direct_mutation(conn, "POST", "/coupons", body, M.project_coupon, deadline_of(a))
end

return M
