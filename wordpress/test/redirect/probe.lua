-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local M = {}

function M.request(url)
    local response, err = require("http_client").request("GET", url, {
        headers = {Authorization = "Basic Zml4dHVyZTpkdW1teQ=="},
        timeout = "3s",
    })
    if err then
        return errors.is(err, errors.PERMISSION_DENIED) and "denied" or tostring(err)
    end
    return tostring(response.status_code)
end

function M.run()
    local funcs = require("funcs")
    local security = require("security")
    local actor = assert(security.new_actor("wordpress-redirect-fixture", {}))
    local scope = assert(security.new_scope({assert(security.policy("app:allow_request"))}))
    local caller = funcs.new():with_actor(actor):with_scope(scope)
    for _, name in ipairs({"private", "loopback", "downgrade", "unrelated", "same"}) do
        local result, err = caller:call("app:request", "https://8.8.4.4:18443/" .. name)
        print("RESULT " .. name .. " " .. tostring(result or err))
    end
    return 0
end

return M
