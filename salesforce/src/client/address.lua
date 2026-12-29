-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The hosts a Salesforce org answers under: My Domain for production, sandbox,
-- developer and government orgs, and the Defense cloud's own suffix.
local M = {}

local SUFFIXES = { ".my.salesforce.com", ".my.salesforce.mil" }
local REFUSED = "Enter your My Domain address, such as acme.my.salesforce.com."

local function accepted(host: string): boolean
    if #host > 253 or not host:match("^[a-z0-9%-%.]+$") or host:find("..", 1, true) then return false end
    for _, suffix in ipairs(SUFFIXES) do
        if #host > #suffix and host:sub(-#suffix) == suffix and host:sub(1, 1) ~= "." and host:sub(1, 1) ~= "-" then
            return true
        end
    end
    return false
end

function M.host(value: any): (string?, string?)
    if type(value) ~= "string" then return nil, REFUSED end
    local normalized = value:lower()
    if not accepted(normalized) then return nil, REFUSED end
    return normalized, nil
end

-- The origin requests go to, from the instance_url of the token answer.
function M.origin(url: any): (string?, string?)
    local host = type(url) == "string" and url:match("^[Hh][Tt][Tt][Pp][Ss]://([^/]+)/?$")
    if not host then return nil, "The connection names an address that is not a Salesforce org." end
    local normalized = (host :: string):lower()
    if not accepted(normalized) then return nil, "The connection names an address that is not a Salesforce org." end
    return "https://" .. normalized, nil
end

return M
