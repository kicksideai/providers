-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Controllable component access stub for wiki_tools_test.lua.
local M = {
    ACCESS = { READ = 1, WRITE = 2, DELETE = 4, ADMIN = 8 },
    denied = {} :: { [string]: boolean },
}

function M.allow_all()
    M.denied = {}
end

function M.deny(id: string)
    M.denied[id] = true
end

function M.validate_access(id: string, _level: integer): (boolean, error?)
    if M.denied[id] then
        return false, errors.new({ kind = errors.PERMISSION_DENIED, message = "access denied" })
    end
    return true, nil
end

return M
