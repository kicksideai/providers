-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The names of browsers for people: the brand of a website, or readable words.
local M = {}

-- The second part of a country address that is no brand, as in shop.co.uk.
local GENERAL: { [string]: boolean } = { co = true, com = true, org = true, net = true, gov = true, ac = true, edu = true }
-- The first parts of an address that say nothing.
local PLAIN: { [string]: boolean } = { www = true, m = true, web = true, my = true, account = true, accounts = true, login = true, signin = true, auth = true }

-- letters counts the letters of a text as a form does, and not its bytes.
function M.letters(text: string): integer return #(text:gsub("[\128-\191]", "")) end

local function words(text: string): string
    local spaced = text:gsub("(%l)(%u)", "%1 %2"):gsub("[-_%s]+", " "):match("^%s*(.-)%s*$") or ""
    return (spaced:gsub("^%l", string.upper))
end

-- host_of gives the host of an address without a port, and www.shop.com is shop.com.
function M.host_of(address: string): string
    local host = (address:match("^%a[%w+.-]*://([^/?#]+)") or address:match("^([^/?#]+)") or ""):gsub("^.*@", ""):gsub(":%d+$", ""):lower()
    return (host:gsub("^www%.", ""))
end

-- of_site gives the brand of an address: Amazon for www.amazon.com, and Google Mail for mail.google.com.
function M.of_site(address: string): string
    local host = M.host_of(address)
    if host:match("^[%d.]+$") or host:sub(1, 1) == "[" or host:find(".", 1, true) == nil then return host end
    local parts: { string } = {}
    for part in host:gmatch("[^.]+") do parts[#parts + 1] = part end
    local at = #parts - 1
    if at > 1 and #parts[#parts] == 2 and GENERAL[parts[at]] then at = at - 1 end
    local name = words(parts[at])
    local before = at > 1 and parts[at - 1] or nil
    if before ~= nil and not PLAIN[before] then name = name .. " " .. words(before) end
    return name
end

-- of_name makes the name that an agent gave to a sign-in readable.
function M.of_name(name: string): string
    if name:match("^[%w-]+%.[%w.-]*%a%a$") then return M.of_site(name) end
    return words(name)
end

return M
