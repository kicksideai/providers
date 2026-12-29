-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Who may do what with a browser of another person, over HTTP and with the tools of an agent. Each row has a new browser.
local test = require("test")
local uuid = require("uuid")
local helper = require("helper")

local READ, WRITE, DELETE, ADMIN = 1, 2, 4, 8
local STATE = '{"cookies":[{"name":"sid","value":"MADE-UP-SECRET"}],"origins":[]}'

type Row = { name: string, mask: integer?, owner: boolean?, may: string }

-- What each letter allows: see, use, sign-in kept or deleted, change, erase a run, delete the browser.
local ROWS: { Row } = {
    { name = "the owner", owner = true, may = "see use sign_out change erase delete" },
    { name = "with Read", mask = READ, may = "see" },
    { name = "with Read and Write", mask = READ + WRITE, may = "see use" },
    { name = "with Read and Delete", mask = READ + DELETE, may = "see delete" },
    { name = "with all rights", mask = READ + WRITE + DELETE + ADMIN, may = "see use sign_out change erase delete" },
    { name = "without a share", may = "" },
    { name = "after the share is taken back", mask = 0, may = "" },
}

local function made(ann: string): (any, string)
    local one = assert(helper.browsers(ann, "create", { title = "Shop", start_url = "https://shop.example" }))
    assert(helper.save(ann, one.name, STATE))
    local page = "p-" .. one.browser_id
    assert(helper.history(ann, "record", { page_id = page, kind = "open", ok = true, session = one.name, url = "https://shop.example/", title = "Orders", picture = "PIC", mime = "image/jpeg", icon = "data:image/png;base64,AA==" }))
    return one, page
end

local function status(who: string?, method: string, path: string, body: any?): integer return (helper.http(who, method, path, body)) end

local run = test.run_cases(function()
    test.describe("a browser of another person", function()
        for _, row in ipairs(ROWS) do
            test.it(row.name, function()
                local ann = "ann-" .. uuid.v4()
                local who = row.owner and ann or "bob-" .. uuid.v4()
                local one, page = made(ann)
                local id = one.browser_id
                if row.mask == 0 then helper.share(ann, id, who, READ + WRITE + DELETE + ADMIN) end
                if row.mask ~= nil then helper.share(ann, id, who, row.mask) end
                local function may(what: string): boolean return (" " .. row.may .. " "):find(" " .. what .. " ", 1, true) ~= nil end
                local function check(what: string, label: string, allowed: boolean)
                    if allowed ~= may(what) then error(row.name .. ": " .. label .. " is " .. (allowed and "allowed" or "refused")) end
                end
                local session = row.owner and one.name or id
                local list = select(2, helper.http(who, "GET", "/browsers")).browsers
                check("see", "the list", #list == 1)
                if list[1] ~= nil then
                    test.eq(list[1].preview.title, "Orders")
                    test.eq(list[1].can_use, may("use"))
                    test.eq(list[1].can_manage, may("change"))
                    test.eq(list[1].can_delete, may("delete"))
                end
                check("see", "its details", status(who, "GET", "/browsers/" .. id) == 200)
                check("see", "its runs", status(who, "GET", "/browser-runs?browser_id=" .. id) == 200)
                check("see", "the steps", #select(2, helper.http(who, "GET", "/browser-runs/" .. page)).steps == 1)
                check("see", "a picture", status(who, "GET", "/browser-runs/" .. page .. "/pictures/1") == 200)
                check("see", "its details for an agent", (helper.tool(who, "read", { action = "get_browser", browser_id = id })) ~= nil)
                local loaded = helper.store(who, "load", { name = session })
                check("use", "the sign-in", loaded ~= nil and loaded.found == true)
                local open = helper.store(who, "check", { name = session })
                check("use", "an open page", open ~= nil and open.found == true)
                check("use", "a new sign-in", (helper.save(who, session, STATE, assert(helper.store(ann, "load", { name = one.name })).version)) ~= nil)
                check("change", "a change", status(who, "PATCH", "/browsers/" .. id, { title = "Mine" }) == 200)
                check("change", "a change by an agent", (helper.tool(who, "manage", { action = "update_browser", browser_id = id, title = "Mine" })) ~= nil)
                helper.http(who, "DELETE", "/browser-runs/" .. page)
                check("erase", "the delete of a run", #helper.query("SELECT 1 FROM kickside_browser_runs WHERE page_id = $1", { page }) == 0)
                helper.http(who, "DELETE", "/browsers/" .. id .. "/sign-in")
                check("sign_out", "the delete of the sign-in", assert(helper.store(ann, "load", { name = one.name })).found == false)
                check("delete", "the delete of the browser", status(who, "DELETE", "/browsers/" .. id) == 200)
            end)
        end

        test.it("a key for one browser shows no run of another one, and no visit without a browser", function()
            local ann = "ann-" .. uuid.v4()
            local one, page = made(ann)
            local two, other = made(ann)
            local alone = "alone-" .. ann
            assert(helper.history(ann, "record", { page_id = alone, kind = "open", ok = true, url = "https://news.example/", title = "News" }))
            test.eq(#assert(helper.history(ann, "runs", {})).runs, 3)
            local runs = assert(helper.limited(ann, one.browser_id, "history:runs", {})).runs
            test.eq(#runs, 1)
            test.eq(runs[1].page_id, page)
            test.eq(#assert(helper.limited(ann, one.browser_id, "history:steps", { page_id = page })).steps, 1)
            for _, id in ipairs({ other, alone }) do
                test.eq(#assert(helper.limited(ann, one.browser_id, "history:steps", { page_id = id })).steps, 0)
                test.not_nil((select(2, helper.limited(ann, one.browser_id, "history:picture", { page_id = id, step = 1 }))))
                test.is_false(assert(helper.limited(ann, one.browser_id, "history:delete", { page_id = id })).deleted)
            end
            test.eq(#assert(helper.limited(ann, one.browser_id, "browsers:list", {})).browsers, 1)
            test.eq(#assert(helper.limited(ann, one.browser_id, "store:list", {})).sessions, 1)
            for _, name in ipairs({ two.name, two.browser_id }) do
                test.not_nil((select(2, helper.limited(ann, one.browser_id, "history:runs", { session = name }))))
                test.not_nil((select(2, helper.limited(ann, one.browser_id, "store:load", { name = name }))))
                test.not_nil((select(2, helper.limited(ann, one.browser_id, "store:delete", { name = name }))))
            end
        end)

        test.it("nobody who is not signed in reaches any address", function()
            local one, page = made("ann-" .. uuid.v4())
            local at = "/browsers/" .. one.browser_id
            for _, call in ipairs({ { "GET", "/browsers" }, { "POST", "/browsers" }, { "GET", at }, { "PATCH", at }, { "DELETE", at }, { "DELETE", at .. "/sign-in" },
                { "GET", "/browser-runs" }, { "GET", "/browser-runs/" .. page }, { "GET", "/browser-runs/" .. page .. "/pictures/1" }, { "DELETE", "/browser-runs/" .. page },
                { "GET", "/browser-requests" }, { "POST", "/browser-requests" }, { "GET", "/browser-requests/h/view" }, { "GET", "/browser-requests/h/controls" }, { "POST", "/browser-requests/h/input" }, { "POST", "/browser-requests/h/attach" },
                { "POST", "/browser-requests/h/extend" }, { "POST", "/browser-requests/h/finish" }, { "POST", "/browser-requests/h/tidy" } }) do
                local got = status(nil, call[1], call[2], call[1] ~= "GET" and call[1] ~= "DELETE" and {} or nil)
                if got ~= 401 then error(call[1] .. " " .. call[2] .. ": " .. tostring(got)) end
            end
        end)
    end)
end)

return { run = function(o) return run(o) end }
