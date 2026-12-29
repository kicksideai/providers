-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local fixture = require("fixture")

local function request(method: string, url: string, _options: any): (any?, any?)
    local credential = method == "POST" and url or fixture.secret
    if fixture.redirect_url then
        return {status_code = 200, url = fixture.redirect_url, body = "{}"}, nil
    end
    if fixture.transport_error then
        return nil, errors.new({kind = errors.TIMEOUT, retryable = true, message = "dial " .. credential .. ": timeout"})
    end
    return {status_code = 500, body = "Bridge temporarily unavailable for " .. credential .. "; retry via https://relay:upstream-body-sentinel@relay.example/feed"}, nil
end

return {request = request}
