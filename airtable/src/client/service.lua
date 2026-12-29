local driver = require("driver")
local config = require("config")
local types = require("types")

local function is_mac_secret_key(key: any): boolean
    if type(key) ~= "string" then return false end
    local lowered = (key :: string):lower()
    return lowered == "macsecretbase64" or lowered == "mac_secret_base64"
end

-- Recursively strip webhook MAC signing secrets at any depth or casing.
local function strip_mac_secrets(value: any, seen: { [any]: boolean }): ()
    if type(value) ~= "table" or seen[value] then return end
    seen[value] = true
    local to_remove: { any } = {}
    for k, v in pairs(value :: { [any]: any }) do
        if is_mac_secret_key(k) then
            to_remove[#to_remove + 1] = k
        elseif type(v) == "table" then
            strip_mac_secrets(v, seen)
        end
    end
    for _, k in ipairs(to_remove) do
        (value :: { [any]: any })[k] = nil
    end
end

local function new(dependencies: types.Object?): types.Driver
    local client = driver.new(config.get(), dependencies)
    return {run = function(action: string, params: types.Object?, selected: string?, write: boolean, deadline: string?): (types.Result?, error?)
        local result, err = client.run(action, params, selected, write, deadline)
        -- A webhook's MAC key is a receiver credential, not agent-visible data.
        -- Webhook receivers own signature verification and private key storage.
        if result and type(result.data) == "table" then
            strip_mac_secrets(result.data, {})
        end
        return result, err
    end}
end
return {new = new, config = config.definition}
