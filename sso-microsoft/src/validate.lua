-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Microsoft enable validation and tenant setting validator.
local gate = require("sso_provider_gate")

local RESERVED_TENANTS: { [string]: boolean } = {
    common = true,
    organizations = true,
    consumers = true,
}

local function is_guid(s: string): boolean
    return s:match("^%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$") ~= nil
end

local function is_valid_domain(s: string): boolean
    if #s < 3 or #s > 253 then return false end
    if s:sub(1, 1) == "." or s:sub(-1) == "." or s:find("..", 1, true) then return false end
    if not s:find(".", 1, true) then return false end
    local lower = s:lower()
    if lower == "localhost" or lower:sub(-10) == ".localhost" then return false end
    local labels: { string } = {}
    for label in s:gmatch("[^%.]+") do
        if #label < 1 or #label > 63 then return false end
        if not label:match("^[A-Za-z0-9]$") and not label:match("^[A-Za-z0-9][A-Za-z0-9%-]*[A-Za-z0-9]$") then
            return false
        end
        labels[#labels + 1] = label
    end
    if #labels < 2 then return false end
    local tld = labels[#labels]
    if not tld:match("^[A-Za-z][A-Za-z]+$") then return false end
    return true
end

local function validate_tenant_value(value: unknown): (boolean, string?)
    if type(value) ~= "string" then
        return false, "tenant must be a string"
    end
    local tenant = value :: string
    if tenant == "" then
        return false, "tenant cannot be empty"
    end
    if tenant:find("[%c%s]") then
        return false, "tenant must not contain whitespace or control characters"
    end
    if tenant:find("[/%?#@\\%%:]") or tenant:find("..", 1, true) then
        return false, "tenant must be common, organizations, consumers, a tenant GUID, or a verified DNS domain"
    end
    if RESERVED_TENANTS[tenant] or is_guid(tenant) or is_valid_domain(tenant) then
        return true, nil
    end
    return false, "tenant must be common, organizations, consumers, a tenant GUID, or a verified DNS domain"
end

local function validate(args: any): any
    return gate.check("microsoft", args)
end

local function validate_tenant(args: any): { valid: boolean, error: string? }
    local ok, err = validate_tenant_value(type(args) == "table" and (args :: any).value or nil)
    if not ok then
        return { valid = false, error = err }
    end
    return { valid = true }
end

return {
    validate = validate,
    validate_tenant = validate_tenant,
}
