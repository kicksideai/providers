-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local M = {}
function M.get_private_runtime_context() return {app_token = "\n xapp-valid-token \t"} end
function M.request(_method, url, opts)
    M.authorization = opts.headers.Authorization
    if M.open_transport then return nil, "dial " .. url .. "?key=xapp-valid-token: timeout" end
    if M.open_body then return {status_code = 401, body = M.open_body} end
    if M.url then
        return {status_code = 200, body = '{"ok":true,"url":"' .. M.url .. '"}'}
    end
    return {status_code = 401, body = '{"ok":false,"error":"invalid_auth"}'}
end
return M
