-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The steps that wait for the yes of the person: what a browser has in its settings, and how it becomes a rule for the browser module.
local uuid = require("uuid")
local contract = require("contract")
local registry = require("registry")
local types = require("types")
local problems = require("problems")
local names = require("names")

type Step = types.Step

local M = {}

M.CHECK = "kickside.browser_sessions:step_check"

local MOST = 20
local MOST_WORDS = 30

-- What each browser asks about until its owner changes it. A page of a checkout also takes no code of an agent.
M.DEFAULTS = {
    { id = "order", title = "Place an order or pay", on = true, pages = { "checkout", "/payment", "/buy/" },
        buttons = { "place order", "place your order", "submit order", "complete order", "complete purchase", "complete payment", "confirm order", "confirm purchase", "confirm and pay", "pay now", "pay with", "buy now" } },
    { id = "buy", title = "Buy at once", on = true, pages = {}, buttons = { "buy now", "buy it now", "order now", "pay now", "place your order", "1-click", "one-click" } },
} :: { Step }

-- What the person sees beside the question, when the page says it.
local SHOW = {
    { label = "Total", text = { "order total", "grand total", "total to pay", "amount due", "total:", "total" } },
    { label = "Payment", text = { "ending in", "paying with", "pay with", "payment method" } },
    { label = "Delivery", text = { "delivering to", "deliver to", "ship to", "shipping to", "shipping address" } },
}

local invalid = problems.invalid

local function trim(value: any): string return type(value) == "string" and value:match("^%s*(.-)%s*$") or "" end

-- words reads a list of texts and leaves out the empty ones.
local function words(value: any, field: string, most: integer): ({ string }?, error?)
    if value == nil then return {}, nil end
    if type(value) ~= "table" or #value > MOST_WORDS then return nil, invalid(field, "Give at most " .. tostring(MOST_WORDS) .. " " .. field .. ".") end
    local out: { string } = {}
    for _, one in ipairs(value) do
        local word = trim(one)
        if names.letters(word) > most then return nil, invalid(field, "One of the " .. field .. " is too long.") end
        if word ~= "" then out[#out + 1] = word end
    end
    return out, nil
end

-- checks lists the checks that the modules of the app bring.
function M.checks(): ({ types.Check }?, error?)
    local def, err = contract.get(M.CHECK)
    if err ~= nil or def == nil then return nil, err end
    local ids, ids_err = def:implementations()
    if ids_err ~= nil then return nil, ids_err end
    local out: { types.Check } = {}
    for _, id in ipairs(ids or {}) do
        local entry = registry.get(id)
        out[#out + 1] = { id = id, title = entry ~= nil and entry.meta ~= nil and entry.meta.title or id }
    end
    table.sort(out, function(a: types.Check, b: types.Check): boolean return a.title < b.title end)
    return out, nil
end

-- missing_check says why a step cannot have a check, or nil. all has the checks of the app.
local function missing_check(all: { types.Check }?, err: error?, id: string, title: string): error?
    if all == nil then return problems.new(errors.UNAVAILABLE, "not_ready", "The checks of the app could not be read.", "checks", err ~= nil and err:retryable() == true) end
    for _, one in ipairs(all) do
        if one.id == id then return nil end
    end
    return invalid("check", "The check of \"" .. title .. "\" is not installed.")
end

-- read takes the steps of a request in the form of the settings.
function M.read(value: any): ({ Step }?, error?)
    if type(value) ~= "table" or #value > MOST then return nil, invalid("steps", "Give at most " .. tostring(MOST) .. " steps.") end
    local out: { Step } = {}
    local seen: { [string]: boolean } = {}
    local checks, checks_err = M.checks()
    for _, one in ipairs(value) do
        if type(one) ~= "table" then return nil, invalid("steps", "A step is an object.") end
        local title = trim(one.title)
        if title == "" or names.letters(title) > 200 then return nil, invalid("title", "Give the step a name of at most 200 characters.") end
        local pages, pages_err = words(one.pages, "pages", 900)
        if pages == nil then return nil, pages_err end
        local buttons, buttons_err = words(one.buttons, "buttons", 200)
        if buttons == nil then return nil, buttons_err end
        if #pages == 0 and #buttons == 0 then return nil, invalid("pages", "Name the pages or the buttons of \"" .. title .. "\".") end
        local check = trim(one.check)
        local check_err = check ~= "" and missing_check(checks, checks_err, check, title) or nil
        if check_err ~= nil then return nil, check_err end
        local id = trim(one.id)
        if not id:match("^[%w-]+$") or #id > 60 or seen[id] then id = uuid.v4() end
        seen[id] = true
        out[#out + 1] = { id = id, title = title, on = one.on ~= false, pages = pages, buttons = buttons, check = check ~= "" and check or nil }
    end
    return out, nil
end

-- of returns the steps of a browser from its settings.
function M.of(kept: any): { Step }
    return type(kept) == "table" and type(kept.list) == "table" and kept.list or M.DEFAULTS
end

-- rules turns the steps into rules of the browser module. A part of an address stands for each address that has it.
function M.rules(steps: { Step }): { any }
    local out: { any } = {}
    for _, step in ipairs(steps) do
        if step.on then
            local pages: { string } = {}
            for _, part in ipairs(step.pages) do pages[#pages + 1] = part:find("*", 1, true) ~= nil and part or "**" .. part .. "**" end
            out[#out + 1] = { id = step.id, title = step.title, pages = pages, buttons = step.buttons, show = SHOW }
        end
    end
    return out
end

return M
