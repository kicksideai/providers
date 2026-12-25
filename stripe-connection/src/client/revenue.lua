-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pure per-currency Stripe revenue & MRR/ARR aggregation.
-- Strictly partitions every total by lowercase ISO currency code so currencies
-- such as USD, EUR, JPY, and KWD are never summed together.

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
        }
        buckets[currency] = bucket
    end
    return bucket
end

-- monthly_equivalent converts a recurring line amount (minor units) to monthly MRR.
local function monthly_equivalent(unit_amount: number, quantity: number, interval: string?, interval_count: number?): number
    local count = (interval_count and interval_count > 0) and interval_count or 1
    local total = unit_amount * quantity
    if interval == "month" then return total / count end
    if interval == "year" then return total / (12 * count) end
    if interval == "week" then return (total * 52) / (12 * count) end
    if interval == "day" then return (total * 30) / count end
    return 0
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
                    for _, item in ipairs(items) do
                        if type(item) == "table" and type(item.price) == "table" then
                            local price = item.price
                            local item_bucket = ensure_bucket(buckets, price.currency or currency)
                            local recurring = type(price.recurring) == "table" and price.recurring or nil
                            local unit_amount = tonumber(price.unit_amount) or 0
                            local quantity = tonumber(item.quantity) or 1
                            if item_bucket and recurring and unit_amount > 0 and quantity > 0 then
                                local mrr = monthly_equivalent(
                                    unit_amount,
                                    quantity,
                                    type(recurring.interval) == "string" and recurring.interval or nil,
                                    tonumber(recurring.interval_count)
                                )
                                item_bucket.mrr_minor = item_bucket.mrr_minor + mrr
                            end
                        end
                    end
                elseif status == "trialing" then
                    bucket.trialing_subscriptions = bucket.trialing_subscriptions + 1
                end
            end
        end
    end

    for _, ch in ipairs(charges or {}) do
        if type(ch) == "table" and ch.paid == true and tostring(ch.status or "") == "succeeded" then
            local bucket = ensure_bucket(buckets, ch.currency)
            if bucket then
                local captured = tonumber(ch.amount_captured)
                if not captured or captured <= 0 then
                    captured = tonumber(ch.amount) or 0
                end
                local refunded = tonumber(ch.amount_refunded) or 0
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
