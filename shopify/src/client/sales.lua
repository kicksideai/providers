-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pure per-currency Shopify sales aggregation.
-- Strictly partitions every metric by uppercase ISO currency code so distinct
-- currencies (USD, EUR, CAD, GBP, JPY) are never summed together.

local M = {}

local ZERO_DECIMAL: { [string]: boolean } = {
    BIF = true, CLP = true, DJF = true, GNF = true, JPY = true, KMF = true,
    KRW = true, MGA = true, PYG = true, RWF = true, UGX = true, VND = true,
    VUV = true, XAF = true, XOF = true, XPF = true,
}

local THREE_DECIMAL: { [string]: boolean } = {
    BHD = true, IQD = true, JOD = true, KWD = true, LYD = true, OMR = true, TND = true,
}

local function currency_scale(code: string): number
    if ZERO_DECIMAL[code] then return 1 end
    if THREE_DECIMAL[code] then return 1000 end
    return 100
end

local function normalize_currency(raw_currency: any): string?
    if type(raw_currency) ~= "string" then return nil end
    return raw_currency:upper():match("^%s*([A-Z][A-Z][A-Z])%s*$")
end

-- Returns ISO 4217 minor-unit decimal places for a currency code (0, 2, or 3; defaults to 2).
function M.currency_decimals(raw_currency: any): number
    local code = normalize_currency(raw_currency)
    if code and ZERO_DECIMAL[code] then return 0 end
    if code and THREE_DECIMAL[code] then return 3 end
    return 2
end

-- Parses an exact non-negative monetary amount into integer minor units for the given currency.
-- Rejects amounts whose fractional precision exceeds the currency's minor-unit decimal places
-- (e.g. 10.005 for USD, 1000.5 for JPY, 12.3456 for KWD) so approved refunds are never silently rounded.
function M.parse_exact_minor(raw: any, raw_currency: any, allow_zero: boolean?): (number?, string?)
    local decimals = M.currency_decimals(raw_currency)
    local scale = decimals == 0 and 1 or (decimals == 3 and 1000 or 100)
    local code = normalize_currency(raw_currency) or "default"

    local s: string? = nil
    if type(raw) == "string" then
        s = (raw:gsub("^%s+", ""):gsub("%s+$", ""))
    elseif type(raw) == "number" then
        if raw ~= raw or raw == math.huge or raw == -math.huge or raw < 0 then
            return nil, "must be a non-negative number"
        end
        if raw > 9000000000000 then
            return nil, "exceeds safe precision limit"
        end
        local str = tostring(raw)
        if str:find("[eE]") and math.floor(raw) == raw then
            str = string.format("%.0f", raw)
        end
        s = str
    else
        return nil, "must be a number or decimal string"
    end

    if not s or s == "" then
        return nil, "must be a non-negative decimal amount"
    end

    local whole: string? = nil
    local frac: string = ""
    if s:match("^%d+$") then
        whole = s
    else
        local w, f = s:match("^(%d*)%.(%d+)$")
        if not f then
            return nil, "must be a valid non-negative decimal amount"
        end
        whole = (w == "" and "0") or w
        frac = f
    end

    local frac_sig = (frac:gsub("0+$", ""))
    if #frac_sig > decimals then
        return nil, string.format("exceeds %d decimal place(s) for currency %s (refusing silent rounding)", decimals, code)
    end

    local whole_num = tonumber(whole)
    if not whole_num or whole_num > 9000000000000 then
        return nil, "exceeds safe precision limit"
    end

    local frac_num = 0
    if decimals > 0 then
        local padded = frac_sig .. string.rep("0", decimals - #frac_sig)
        frac_num = tonumber(padded) or 0
    end

    local minor = (whole_num * scale) + frac_num
    if not allow_zero and minor <= 0 then
        return nil, "must be greater than 0"
    end
    return minor, nil
end

-- Formats integer minor units into an exact Shopify decimal string for the currency
-- (e.g. "1000" for JPY, "12.345" for KWD, "10.00" for USD).
function M.format_minor(minor: number, raw_currency: any): string
    local decimals = M.currency_decimals(raw_currency)
    local m = math.floor(minor + 0.5)
    if decimals == 0 then
        return string.format("%.0f", m)
    end
    local scale = decimals == 3 and 1000 or 100
    local whole = math.floor(m / scale)
    local frac = m - (whole * scale)
    if decimals == 3 then
        return string.format("%.0f.%03d", whole, frac)
    end
    return string.format("%.0f.%02d", whole, frac)
end

local function to_minor(value: any, scale: number): number
    local n = tonumber(value)
    if not n or n ~= n or n == math.huge or n == -math.huge then return 0 end
    if n >= 0 then
        return math.floor(n * scale + 0.5)
    end
    return math.ceil(n * scale - 0.5)
end

local function from_minor(minor: number, scale: number): number
    return math.floor(minor + 0.5) / scale
end

local function ensure_bucket(buckets: { [string]: any }, raw_currency: any): any?
    local code = normalize_currency(raw_currency)
    if not code then return nil end
    local bucket = buckets[code]
    if not bucket then
        bucket = {
            currency = code,
            scale = currency_scale(code),
            order_count = 0,
            paid_order_count = 0,
            cancelled_order_count = 0,
            gross_minor = 0,
            discounts_minor = 0,
            tax_minor = 0,
            refunded_minor = 0,
            units_sold = 0,
        }
        buckets[code] = bucket
    end
    return bucket
end

local function matches_bucket_currency(raw_ccy: any, bucket_ccy: string): boolean
    if raw_ccy == nil then return true end
    if type(raw_ccy) == "string" and raw_ccy:match("^%s*$") then return true end
    return normalize_currency(raw_ccy) == bucket_ccy
end

local function sum_refunds_minor(order: { [string]: any }, bucket_ccy: string, scale: number): number
    local total = 0
    if type(order.refunds) ~= "table" then return 0 end
    for _, ref in ipairs(order.refunds :: { any }) do
        if type(ref) == "table" then
            local r = ref :: { [string]: any }
            if type(r.transactions) == "table" and #(r.transactions :: { any }) > 0 then
                for _, tx in ipairs(r.transactions :: { any }) do
                    if type(tx) == "table" then
                        local t = tx :: { [string]: any }
                        local kind = tostring(t.kind or "refund")
                        local status = tostring(t.status or "success")
                        local effective_ccy = (t.currency ~= nil and not (type(t.currency) == "string" and t.currency:match("^%s*$")))
                            and t.currency or r.currency
                        if kind == "refund"
                            and (status == "success" or status == "")
                            and matches_bucket_currency(effective_ccy, bucket_ccy) then
                            total = total + math.max(0, to_minor(t.amount, scale))
                        end
                    end
                end
            elseif type(r.refund_line_items) == "table" and matches_bucket_currency(r.currency, bucket_ccy) then
                for _, rli in ipairs(r.refund_line_items :: { any }) do
                    if type(rli) == "table" then
                        local item = rli :: { [string]: any }
                        if matches_bucket_currency(item.currency, bucket_ccy) then
                            total = total + math.max(0, to_minor(item.subtotal, scale) + to_minor(item.total_tax, scale))
                        end
                    end
                end
            end
        end
    end
    return total
end

function M.summarize(orders: { any }?): { currencies: { any }, total_orders: number }
    local buckets: { [string]: any } = {}
    local total_orders = 0

    for _, raw in ipairs(orders or {}) do
        if type(raw) == "table" then
            local order = raw :: { [string]: any }
            local currency = order.currency or order.presentment_currency
            local bucket = ensure_bucket(buckets, currency)
            if bucket then
                total_orders = total_orders + 1
                bucket.order_count = bucket.order_count + 1

                local is_cancelled = order.cancelled_at ~= nil and order.cancelled_at ~= ""
                if is_cancelled then
                    bucket.cancelled_order_count = bucket.cancelled_order_count + 1
                end

                local fin = tostring(order.financial_status or ""):lower()
                if not is_cancelled and (fin == "paid" or fin == "partially_refunded" or fin == "refunded" or fin == "partially_paid") then
                    bucket.paid_order_count = bucket.paid_order_count + 1
                end

                if not is_cancelled then
                    local scale = bucket.scale :: number
                    local gross = math.max(0, to_minor(order.total_price, scale))
                    local discounts = math.max(0, to_minor(order.total_discounts, scale))
                    local tax = math.max(0, to_minor(order.total_tax, scale))
                    local refunded = sum_refunds_minor(order, bucket.currency :: string, scale)
                    if refunded > gross then refunded = gross end

                    bucket.gross_minor = bucket.gross_minor + gross
                    bucket.discounts_minor = bucket.discounts_minor + discounts
                    bucket.tax_minor = bucket.tax_minor + tax
                    bucket.refunded_minor = bucket.refunded_minor + refunded

                    if type(order.line_items) == "table" then
                        for _, li in ipairs(order.line_items :: { any }) do
                            if type(li) == "table" then
                                local qty = math.floor(tonumber((li :: { [string]: any }).quantity) or 0)
                                if qty > 0 then
                                    bucket.units_sold = bucket.units_sold + qty
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    local currencies: { any } = {}
    for _, b in pairs(buckets) do
        local scale = b.scale :: number
        local net_minor = b.gross_minor - b.refunded_minor
        local active_orders = b.order_count - b.cancelled_order_count
        local aov_minor = active_orders > 0 and math.floor((net_minor / active_orders) + 0.5) or 0
        currencies[#currencies + 1] = {
            currency = b.currency,
            order_count = b.order_count,
            paid_order_count = b.paid_order_count,
            cancelled_order_count = b.cancelled_order_count,
            gross_sales = from_minor(b.gross_minor, scale),
            discounts_total = from_minor(b.discounts_minor, scale),
            tax_total = from_minor(b.tax_minor, scale),
            refunded_total = from_minor(b.refunded_minor, scale),
            net_sales = from_minor(net_minor, scale),
            average_order_value = from_minor(aov_minor, scale),
            units_sold = b.units_sold,
        }
    end
    table.sort(currencies, function(a: any, b: any): boolean
        return tostring(a.currency) < tostring(b.currency)
    end)

    return {
        currencies = currencies,
        total_orders = total_orders,
    }
end

return M
