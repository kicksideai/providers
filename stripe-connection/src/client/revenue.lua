-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pure per-currency Stripe revenue & MRR/ARR aggregation.
-- Strictly partitions every total by lowercase ISO currency code so currencies
-- such as USD, EUR, JPY, and KWD are never summed together.
-- Handles unit_amount_decimal, tiered pricing, metered indicators, subscription
-- discounts/coupons, and exact amount_captured semantics.

local M = {}

local function ensure_bucket(buckets: { [string]: any }, raw_currency: unknown): any?
    if type(raw_currency) ~= "string" then return nil end
    local currency = raw_currency:lower():match("^%s*([a-z][a-z][a-z])%s*$")
    if not currency then return nil end
    local bucket = buckets[currency]
    if not bucket then
        bucket = {
            currency = currency,
            active_subscriptions = 0,
            trialing_subscriptions = 0,
            mrr_minor = 0,
            arr_minor = 0,
            gross_charges_minor = 0,
            refunded_minor = 0,
            net_charges_minor = 0,
            charge_count = 0,
            unpriced_items = 0,
        }
        buckets[currency] = bucket
    end
    return bucket
end

local function finite_number(value: unknown): number?
    local n = tonumber(value)
    if not n or n ~= n or n == math.huge or n == -math.huge then return nil end
    return n
end

-- monthly_equivalent converts a recurring line total (minor units) to monthly MRR.
local function to_monthly(total: number, interval: string?, interval_count: number?): number
    local count = (interval_count and interval_count > 0) and interval_count or 1
    if interval == "month" then return total / count end
    if interval == "year" then return total / (12 * count) end
    if interval == "week" then return (total * 52) / (12 * count) end
    if interval == "day" then return (total * 30) / count end
    return 0
end

local function tier_unit(tier: any): number
    return finite_number(tier.unit_amount) or finite_number(tier.unit_amount_decimal) or 0
end

local function tier_flat(tier: any): number
    return finite_number(tier.flat_amount) or finite_number(tier.flat_amount_decimal) or 0
end

-- tiered_line_total computes the recurring line total for Stripe graduated or volume tiers.
local function tiered_line_total(price: any, quantity: number): number?
    local tiers = price.tiers
    if type(tiers) ~= "table" or #tiers == 0 then return nil end
    local mode = tostring(price.tiers_mode or "graduated")
    if mode == "volume" then
        for _, tier in ipairs(tiers) do
            if type(tier) == "table" then
                local up_to = finite_number(tier.up_to)
                if up_to == nil or quantity <= up_to then
                    return tier_flat(tier) + (tier_unit(tier) * quantity)
                end
            end
        end
        return nil
    end
    -- Graduated tiers: each tier applies to units between previous up_to and current up_to.
    local total = 0
    local prev_up_to = 0
    for _, tier in ipairs(tiers) do
        if type(tier) == "table" then
            if quantity <= prev_up_to then break end
            local up_to = finite_number(tier.up_to)
            local units = up_to and math.min(quantity, up_to) - prev_up_to or (quantity - prev_up_to)
            if units > 0 then
                total = total + tier_flat(tier) + (tier_unit(tier) * units)
            end
            if up_to == nil then break end
            prev_up_to = up_to
        end
    end
    return total
end

local function collect_coupons(sub: any): { any }
    local coupons: { any } = {}
    if type(sub.discounts) == "table" then
        for _, disc in ipairs(sub.discounts) do
            if type(disc) == "table" and type(disc.coupon) == "table" then
                coupons[#coupons + 1] = disc.coupon
            end
        end
    end
    if #coupons == 0 and type(sub.discount) == "table" and type(sub.discount.coupon) == "table" then
        coupons[#coupons + 1] = sub.discount.coupon
    end
    return coupons
end

-- apply_discounts applies subscription coupons (percent_off and currency-matching amount_off)
-- to a subscription's monthly recurring total in a given currency.
local function apply_discounts(
    sub_mrr: number,
    currency: string,
    coupons: { any },
    interval: string?,
    interval_count: number?
): number
    local adjusted = sub_mrr
    for _, coupon in ipairs(coupons) do
        local pct = finite_number(coupon.percent_off)
        if pct and pct > 0 then
            if pct >= 100 then
                adjusted = 0
            else
                adjusted = adjusted * (1 - pct / 100)
            end
        end
        local amt = finite_number(coupon.amount_off)
        local coupon_currency = type(coupon.currency) == "string" and coupon.currency:lower() or nil
        if amt and amt > 0 and (coupon_currency == nil or coupon_currency == currency) then
            local monthly_off = to_monthly(amt, interval or "month", interval_count or 1)
            adjusted = adjusted - monthly_off
        end
    end
    if adjusted < 0 then adjusted = 0 end
    return adjusted
end

function M.summarize(subscriptions: { any }?, charges: { any }?): { currencies: { any } }
    local buckets: { [string]: any } = {}

    for _, sub in ipairs(subscriptions or {}) do
        if type(sub) == "table" then
            local status = tostring(sub.status or "")
            local currency = sub.currency
            local items = type(sub.items) == "table" and type(sub.items.data) == "table" and sub.items.data or {}
            if not currency and #items > 0 and type(items[1]) == "table" and type(items[1].price) == "table" then
                currency = items[1].price.currency
            end
            local bucket = ensure_bucket(buckets, currency)
            if bucket then
                if status == "active" then
                    bucket.active_subscriptions = bucket.active_subscriptions + 1
                    local sub_mrr_by_currency: { [string]: { mrr: number, interval: string?, interval_count: number? } } = {}
                    for _, item in ipairs(items) do
                        if type(item) == "table" and type(item.price) == "table" then
                            local price = item.price
                            local item_bucket = ensure_bucket(buckets, price.currency or currency)
                            local recurring = type(price.recurring) == "table" and price.recurring or nil
                            if item_bucket and recurring then
                                local usage_type = type(recurring.usage_type) == "string" and recurring.usage_type or "licensed"
                                local interval = type(recurring.interval) == "string" and recurring.interval or nil
                                local interval_count = finite_number(recurring.interval_count)
                                local quantity = finite_number(item.quantity) or 1
                                local line_total: number? = nil
                                if usage_type == "metered" then
                                    item_bucket.unpriced_items = item_bucket.unpriced_items + 1
                                else
                                    local unit_amount = finite_number(price.unit_amount) or finite_number(price.unit_amount_decimal)
                                    if unit_amount ~= nil then
                                        if unit_amount > 0 and quantity > 0 then
                                            line_total = unit_amount * quantity
                                        end
                                    elseif price.billing_scheme == "tiered" or type(price.tiers) == "table" then
                                        line_total = tiered_line_total(price, quantity)
                                        if line_total == nil then
                                            item_bucket.unpriced_items = item_bucket.unpriced_items + 1
                                        end
                                    else
                                        item_bucket.unpriced_items = item_bucket.unpriced_items + 1
                                    end
                                end
                                if line_total and line_total > 0 then
                                    local mrr = to_monthly(line_total, interval, interval_count)
                                    local c = item_bucket.currency
                                    local acc = sub_mrr_by_currency[c]
                                    if not acc then
                                        acc = { mrr = 0, interval = interval, interval_count = interval_count }
                                        sub_mrr_by_currency[c] = acc
                                    end
                                    acc.mrr = acc.mrr + mrr
                                end
                            end
                        end
                    end
                    local coupons = collect_coupons(sub)
                    for c, acc in pairs(sub_mrr_by_currency) do
                        local item_bucket = buckets[c]
                        if item_bucket then
                            local discounted = #coupons > 0
                                and apply_discounts(acc.mrr, c, coupons, acc.interval, acc.interval_count)
                                or acc.mrr
                            item_bucket.mrr_minor = item_bucket.mrr_minor + discounted
                        end
                    end
                elseif status == "trialing" then
                    bucket.trialing_subscriptions = bucket.trialing_subscriptions + 1
                end
            end
        end
    end

    for _, ch in ipairs(charges or {}) do
        if type(ch) == "table" and ch.paid == true and tostring(ch.status or "") == "succeeded" and ch.captured ~= false then
            local bucket = ensure_bucket(buckets, ch.currency)
            if bucket then
                local captured: number
                if ch.amount_captured ~= nil then
                    captured = finite_number(ch.amount_captured) or 0
                else
                    captured = finite_number(ch.amount) or 0
                end
                local refunded = finite_number(ch.amount_refunded) or 0
                if captured < 0 then captured = 0 end
                if refunded < 0 then refunded = 0 end
                if refunded > captured then refunded = captured end
                bucket.gross_charges_minor = bucket.gross_charges_minor + math.floor(captured)
                bucket.refunded_minor = bucket.refunded_minor + math.floor(refunded)
                bucket.charge_count = bucket.charge_count + 1
            end
        end
    end

    local currencies: { any } = {}
    for _, bucket in pairs(buckets) do
        bucket.mrr_minor = math.floor(bucket.mrr_minor + 0.5)
        bucket.arr_minor = bucket.mrr_minor * 12
        bucket.net_charges_minor = bucket.gross_charges_minor - bucket.refunded_minor
        currencies[#currencies + 1] = bucket
    end
    table.sort(currencies, function(a, b) return a.currency < b.currency end)
    return { currencies = currencies }
end

return M
