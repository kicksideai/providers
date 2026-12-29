-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The encryption of a session. The text is bound to its actor, its name and its version, so a row that someone moved to another
-- actor or put back from an older time does not open.
local env = require("env")
local cipher = require("secret_cipher")

local M = {}

local KEY_VARIABLE = "kickside.browser_sessions.persist:encryption_key"

local function bound_to(actor: string, name: string, version: string): string
    return "kickside.browser_sessions:1:" .. tostring(#actor) .. ":" .. actor .. ":" .. name .. ":" .. version
end

-- load_key returns the key of the installation, or an error without its text.
function M.load_key(): (string?, error?)
    local variable = env.get(KEY_VARIABLE)
    local key: string? = nil
    if type(variable) == "string" and variable ~= "" then key = cipher.load_key(variable) end
    if key == nil then
        return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = false, message = "The encryption key is missing or not valid.",
            details = { code = "not_ready", reason = "encryption_key" } })
    end
    return key, nil
end

function M.seal(text: string, key: string, actor: string, name: string, version: string): (string?, error?)
    return cipher.seal(text, key, bound_to(actor, name, version))
end

-- seal_bytes and open_bytes do the same for a file, whose encrypted form is no text.
function M.seal_bytes(bytes: string, key: string, actor: string, name: string, version: string): (string?, error?)
    return cipher.encrypt(bytes, key, bound_to(actor, name, version))
end

function M.open_bytes(sealed: string, key: string, actor: string, name: string, version: string): (string?, error?)
    return cipher.decrypt(sealed, key, bound_to(actor, name, version))
end

function M.open(sealed: string, key: string, actor: string, name: string, version: string): (string?, error?)
    return cipher.open(sealed, key, bound_to(actor, name, version))
end

return M
