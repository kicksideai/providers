-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The token, profile and email endpoints of a GitHub server on a loopback address.
local http = require("http")

local M = {}

local TOKEN = "fixture-token"

local function respond(status, body)
    local res = http.response()
    res:set_status(status)
    res:set_content_type(http.CONTENT.JSON)
    res:write_json(body)
end

local function signed_in()
    return http.request():header("Authorization") == "Bearer " .. TOKEN
end

function M.exchange()
    local body = assert(http.request():body())
    if not body:find("code=fixture%-code") or not body:find("client_secret=fixture%-secret") then
        return respond(401, { error = "invalid_grant" })
    end
    return respond(200, { access_token = TOKEN, token_type = "bearer" })
end

function M.userinfo()
    if not signed_in() then return respond(401, { error = "invalid_token" }) end
    return respond(200, { id = 42, login = "fixture-user", name = "Fixture User" })
end

function M.emails()
    if not signed_in() then return respond(401, { error = "invalid_token" }) end
    return respond(200, { { email = "user@company.test", primary = true, verified = true } })
end

return M
