-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local types = require("mail_types")
local config = require("config")

local M = {}

function M.is_access_key_id(value: unknown): boolean
    return type(value) == "string" and #value >= 16 and #value <= 128 and value:match("^[A-Z0-9]+$") ~= nil
end

function M.is_secret(value: unknown): boolean
    return type(value) == "string" and value ~= "" and config.validate_api_key({value = value}).valid
end

-- SES: letters, digits, underscores and dashes, at most 64 characters.
function M.is_configuration_set(value: unknown): boolean
    return type(value) == "string" and #value <= 64 and value:match("^[%w_%-]*$") ~= nil
end

function M.access_key_id(input: types.SettingInput): types.SettingValidation
    if input.value == "" or M.is_access_key_id(input.value) then return {valid = true} end
    return {valid = false, error = "Enter an AWS access key ID, such as AKIA followed by letters and digits."}
end

function M.secret_access_key(input: types.SettingInput): types.SettingValidation
    if input.value == "" or M.is_secret(input.value) then return {valid = true} end
    return {valid = false, error = "Enter the AWS secret access key without spaces or line breaks."}
end

function M.configuration_set(input: types.SettingInput): types.SettingValidation
    if M.is_configuration_set(input.value) then return {valid = true} end
    return {valid = false, error = "Use letters, digits, underscores and dashes, at most 64 characters."}
end

return M
