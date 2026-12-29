-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- How the pages of a browser open: the screen, the language, the websites that they may show, and what the owner tells the agent.
local time = require("time")
local types = require("types")
local problems = require("problems")
local names = require("names")

type Opening = types.Opening

local M = {}

local MOST_SITES = 50
local MOST_NOTE = 4000
local SCREENS: { [string]: { width: integer, height: integer } } = {
    large = { width = 1920, height = 1080 }, tablet = { width = 820, height = 1180 }, phone = { width = 390, height = 844 },
}

local invalid = problems.invalid

local function trim(value: any): string return type(value) == "string" and value:match("^%s*(.-)%s*$") or "" end

-- host_of returns the host of an address or of a website that a person typed, with its port when it names one.
local function host_of(text: string): string?
    local host = (text:match("^%a[%w+.-]*://([^/?#]+)") or text:match("^([^/?#]+)") or ""):lower():gsub("^www%.", "")
    local name = host:match("^([%w.-]+)$") or host:match("^([%w.-]+):%d+$")
    if name == nil or #host > 250 or name:match("^[.-]") or name:match("[.-]$") or name:find("..", 1, true) then return nil end
    return host
end

local function read_sites(value: any): ({ string }?, error?)
    if type(value) ~= "table" then return nil, invalid("sites", "Give a list of websites.") end
    local out: { string } = {}
    local seen: { [string]: boolean } = {}
    for _, one in ipairs(value) do
        local text = trim(one)
        if text ~= "" then
            local host = host_of(text)
            if host == nil then return nil, invalid("sites", "\"" .. text:sub(1, 100) .. "\" is not a website, such as shop.example.") end
            if not seen[host] then out[#out + 1] = host end
            seen[host] = true
        end
    end
    if #out > MOST_SITES then return nil, invalid("sites", "Give at most " .. tostring(MOST_SITES) .. " websites.") end
    return out, nil
end

-- Each check returns what is kept of a value, or nil when the value is wrong. An empty text is the usual way.
local CHECKS: { [string]: { read: (string) -> string?, message: string } } = {
    screen = { message = "The screen is large, tablet or phone.", read = function(text: string): string? return SCREENS[text] ~= nil and text or nil end },
    theme = { message = "The theme is light or dark.", read = function(text: string): string? return (text == "light" or text == "dark") and text or nil end },
    locale = { message = "Give a language, such as en-US.", read = function(text: string): string?
        local rest = text:match("^%a%a%a?(.*)$")
        if rest == nil or #text > 35 then return nil end
        -- Each part after the language has 2 to 8 letters or digits.
        for part in rest:gmatch("%-(%w*)") do
            if #part < 2 or #part > 8 then return nil end
        end
        return rest:gsub("%-%w+", "") == "" and text or nil
    end },
    timezone = { message = "Give a time zone, such as Europe/Berlin.", read = function(text: string): string?
        if #text > 64 then return nil end
        local _, err = time.load_location(text)
        return err == nil and text or nil
    end },
    note = { message = "The words for agents have at most " .. tostring(MOST_NOTE) .. " characters.", read = function(text: string): string? return names.letters(text) <= MOST_NOTE and text or nil end },
}

-- read takes the fields of a request that are about its pages, in the form of the settings.
function M.read(input: any): ({ [string]: any }?, error?)
    local out: { [string]: any } = {}
    for field, check in pairs(CHECKS) do
        if input[field] ~= nil then
            if type(input[field]) ~= "string" then return nil, invalid(field, check.message) end
            local text = trim(input[field])
            local kept = text == "" and text or check.read(text)
            if kept == nil then return nil, invalid(field, check.message) end
            out[field] = kept
        end
    end
    if input.sites ~= nil then
        local sites, err = read_sites(input.sites)
        if sites == nil then return nil, err end
        out.sites = { list = sites }
    end
    return out, nil
end

-- of returns these settings of a browser from what is kept.
function M.of(kept: any): Opening
    local sites = type(kept.sites) == "table" and type(kept.sites.list) == "table" and kept.sites.list or {}
    return { screen = trim(kept.screen), theme = trim(kept.theme), locale = trim(kept.locale), timezone = trim(kept.timezone), note = trim(kept.note), sites = sites }
end

-- fits says why a start page cannot open on these websites, or nil.
function M.fits(start_url: string, sites: { string }): error?
    if start_url == "" or #sites == 0 then return nil end
    local host = host_of(start_url) or ""
    local name = host:gsub(":%d+$", "")
    local port = host:match(":(%d+)$") or (start_url:match("^http://") and "80" or "443")
    for _, site in ipairs(sites) do
        local own = site:find(":", 1, true) ~= nil and name .. ":" .. port or name
        if own == site or own:sub(-#site - 1) == "." .. site then return nil end
    end
    return invalid("sites", "The start page is on " .. name .. ". Add it to the websites.")
end

local function given(text: string): string? return text ~= "" and text or nil end

-- page turns the settings into the field page of the session store, or nil when each page opens in the usual way.
function M.page(opening: Opening): any?
    local screen = SCREENS[opening.screen]
    local only: { string }? = nil
    if #opening.sites > 0 then
        local hosts: { string } = {}
        for _, site in ipairs(opening.sites) do
            hosts[#hosts + 1] = site
            hosts[#hosts + 1] = "*." .. site
        end
        only = hosts
    end
    local page = { width = screen ~= nil and screen.width or nil, height = screen ~= nil and screen.height or nil, theme = given(opening.theme),
        locale = given(opening.locale), timezone = given(opening.timezone), only_pages = only, note = given(opening.note) }
    return next(page) ~= nil and page or nil
end

return M
