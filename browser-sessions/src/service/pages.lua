-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The pages that a person opened on the screen to sign in. No automation waits for them, so they make no card, and they close at their end.
-- The list is in memory, like the pages themselves.
local store = require("store")
local types = require("types")

local M = {}

local STORE = "kickside.browser_sessions.service:pages"
local OVER_SECONDS = 60
-- A page lives for 12 hours at most without more time from its person. Each use counts from the start again.
local PAGE_SECONDS = 43200

-- The most tries of a change that meets other changes of the same page.
local TRIES = 20

type Own = { handoff_id: string?, at: integer }
type Pages = { [string]: Own }

local function with_store(work: (any) -> any): any
    local kept, err = store.get(STORE)
    if err ~= nil or kept == nil then return nil end
    local result = work(kept)
    kept:release()
    return result
end

-- Each page has its own entry, so two pages that open at once do not lose one another. The length keeps two actors apart.
local function own_key(actor: string, page_id: string): string return "own:" .. tostring(#actor) .. ":" .. actor .. ":" .. page_id end

-- each gives the entries whose key starts with a prefix, by the rest of the key.
local function each(prefix: string, take: (string, any) -> ())
    with_store(function(kept: any): any
        local after: string? = nil
        repeat
            local page = kept:list({ prefix = prefix, after = after, limit = 100 })
            for _, one in ipairs(page ~= nil and page.items or {}) do take(one.key:sub(#prefix + 1), one.value) end
            after = page ~= nil and page.has_more and page.cursor or nil
        until after == nil
        return nil
    end)
end

function M.all(actor: string): Pages
    local out: Pages = {}
    each(own_key(actor, ""), function(id: string, own: any) out[id] = own end)
    return out
end

-- of_browser returns the open pages that a person has in a browser.
function M.of_browser(actor: string, browser_id: string): { string }
    local out: { string } = {}
    each("page:", function(id: string, page: any)
        if page.actor == actor and page.browser_id == browser_id then out[#out + 1] = id end
    end)
    return out
end

function M.set(actor: string, page_id: string, own: Own?)
    with_store(function(kept: any): any
        if own == nil then return (kept:delete(own_key(actor, page_id))) end
        return (kept:set(own_key(actor, page_id), own, PAGE_SECONDS))
    end)
end

-- set_over keeps the outcome of a handoff for a short time.
function M.set_over(actor: string, handoff_id: string, outcome: string)
    with_store(function(kept: any): any return (kept:set("over:" .. handoff_id .. ":" .. actor, outcome, OVER_SECONDS)) end)
end

-- over returns the outcome of a handoff that ended a short time ago.
function M.over(actor: string, handoff_id: string): string?
    return with_store(function(kept: any): any return (kept:get("over:" .. handoff_id .. ":" .. actor)) end)
end

-- change edits what the module knows of an open page: its actor, its browser, the days of its history and its open request to a person. Another
-- change of the same page at the same time is kept, too. Without make, a page that is not known stays unknown.
function M.change(actor: string, page_id: string, make: boolean, edit: (types.Page) -> ()): types.Page?
    return with_store(function(kept: any): any
        local key = "page:" .. page_id
        for _ = 1, TRIES do
            local entry = kept:entry(key)
            if entry == nil and not make then return nil end
            local page: types.Page = entry ~= nil and entry.value or { actor = actor }
            if page.actor ~= actor then return nil end
            edit(page)
            local done, err = kept:put(key, page, { ttl = PAGE_SECONDS, if_version = entry ~= nil and entry.version or nil, only_if_absent = entry == nil or nil })
            if done ~= nil then return page end
            local kind = err ~= nil and err:kind() or nil
            if kind ~= errors.CONFLICT and kind ~= errors.ALREADY_EXISTS and kind ~= errors.NOT_FOUND then return nil end
        end
        return nil
    end)
end

-- known tells whether the module knows an open page. It gives nil when the list does not answer.
function M.known(page_id: string): boolean?
    return with_store(function(kept: any): any
        local here, err = kept:has("page:" .. page_id)
        if err ~= nil then return nil end
        return here == true
    end)
end

function M.forget(page_id: string)
    with_store(function(kept: any): any return (kept:delete("page:" .. page_id)) end)
end

-- recall gives the page, and keeps it for the full time again.
function M.recall(actor: string, page_id: string): types.Page?
    return M.change(actor, page_id, false, function(_page: types.Page) end)
end

function M.has(actor: string, page_id: string): boolean
    return with_store(function(kept: any): any return (kept:get(own_key(actor, page_id))) end) ~= nil
end

return M
