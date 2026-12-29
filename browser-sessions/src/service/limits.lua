-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- How long things stay, and how many there can be. The values come from the settings of the app. An app without settings has the defaults of the definitions.
local contract = require("contract")
local registry = require("registry")
local problems = require("problems")
local types = require("types")

local M = {}

local NAMESPACE = "kickside.browser_sessions"
local PROVIDER = "kickside.settings:settings"
M.DAY = 24 * 3600

type Limits = types.Limits
local KEYS = { "keep_sign_ins", "sign_in_days", "history_days", "history_pages", "history_steps", "history_megabytes", "browsers_per_person" }

-- wrong says why a value is no value of a definition, or returns nil.
local function wrong(definition: any, value: any): string?
    local number = math.tointeger(tonumber(value))
    local schema = definition.schema or {}
    if number == nil or number < schema.minimum or number > schema.maximum then
        return "Give a whole number from " .. tostring(schema.minimum) .. " to " .. tostring(schema.maximum) .. "."
    end
    return nil
end

-- check says whether an administrator may set this value. The settings of the app call it before a change.
function M.check(input: any): { valid: boolean, error: string? }
    local entry = registry.get(NAMESPACE .. ":setting." .. tostring(input.key))
    if entry == nil then return { valid = false, error = "There is no such setting." } end
    local why = wrong(entry.data, input.value)
    return { valid = why == nil, error = why }
end

-- read returns the values of all settings, or an error when the settings of the app do not answer: a guess could delete too early.
function M.read(): (Limits?, error?)
    local values: { [string]: any } = {}
    local definitions: { [string]: any } = {}
    for _, key in ipairs(KEYS) do
        local definition = registry.get(NAMESPACE .. ":setting." .. key)
        if definition ~= nil and definition.data ~= nil then values[key], definitions[key] = definition.data.default, definition.data end
    end
    local def, err = contract.get(PROVIDER)
    if err ~= nil and err:kind() ~= errors.NOT_FOUND then return nil, problems.settings(err) end
    if err == nil and def ~= nil then
        local settings, open_err = def:open()
        if open_err ~= nil or settings == nil then return nil, problems.settings(open_err or errors.new("the settings did not open")) end
        local answer, call_err = (settings :: any):get_namespace({ namespace = NAMESPACE })
        if call_err ~= nil or type(answer) ~= "table" or answer.success ~= true or type(answer.values) ~= "table" then
            return nil, problems.settings(call_err or errors.new("the settings did not answer"))
        end
        for _, key in ipairs(KEYS) do
            if answer.values[key] ~= nil then values[key] = answer.values[key] end
        end
    end
    local out: { [string]: any } = { keep_sign_ins = values.keep_sign_ins }
    for _, key in ipairs(KEYS) do
        if key ~= "keep_sign_ins" then
            local why = definitions[key] == nil and "It is not there." or wrong(definitions[key], values[key])
            if why ~= nil then return nil, problems.settings(errors.new("the setting " .. key .. " is not valid. " .. why)) end
            out[key] = math.tointeger(tonumber(values[key]))
        end
    end
    return out :: any, nil
end

-- since returns the time after which a run started that stays.
function M.since(limits: Limits, now: integer): integer return now - limits.history_days * M.DAY end

return M
