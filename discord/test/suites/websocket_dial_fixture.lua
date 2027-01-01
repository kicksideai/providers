-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local M = {}
M.url = nil :: string?
M.dial_timeout = nil :: any

function M.connect(url: string, opts: any): (any?, string?)
    M.url = url
    M.dial_timeout = opts.dial_timeout
    return nil, "dial refused"
end

return M
