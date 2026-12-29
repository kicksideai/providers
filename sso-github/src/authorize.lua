-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- GitHub OAuth2 authorization URL builder. Separated from connector.lua so
-- sso_connector_authorize declares no network/JSON modules.

local util = require("sso_util")

local M = {}

local DEFAULT_SCOPES = { "read:user", "user:email" }

type Endpoints = { authorize: string, token: string, userinfo: string, emails: string }
type Authorization = { client_id: string, scopes: { string }?, endpoints: Endpoints }
type AuthorizationParams = { redirect_uri: string, state: string }

local function validate_https_url(url: unknown): (string?, string?)
    if type(url) ~= "string" or url == "" then return nil, "endpoint URL is required" end
    local s = url :: string
    if #s > 2048 then return nil, "endpoint URL is too long" end
    if s:find("[%c%s]") or s:find("\\", 1, true) then return nil, "endpoint URL contains invalid whitespace, control, or backslash characters" end
    if not s:match("^https://") then return nil, "endpoint URL must use https" end
    local authority = s:match("^https://([^/%?#]+)")
    if not authority or authority == "" or authority:find("@", 1, true) then
        return nil, "endpoint URL has an invalid host"
    end
    return s, nil
end

local function scopes(d: Authorization): { string }
    local out: { string } = {}
    local seen: { [string]: boolean } = {}
    for _, s in ipairs(DEFAULT_SCOPES) do
        seen[s] = true
        out[#out + 1] = s
    end
    if type(d.scopes) == "table" then
        for _, s in ipairs(d.scopes :: { string }) do
            if type(s) == "string" and s ~= "" and not seen[s] then
                seen[s] = true
                out[#out + 1] = s
            end
        end
    end
    return out
end

function M.build_authorize_url(d: Authorization, p: AuthorizationParams): string
    local authorize_url, url_err = validate_https_url(d.endpoints and d.endpoints.authorize)
    if not authorize_url then
        error("invalid github authorize endpoint: " .. tostring(url_err))
    end
    local q = {
        { "client_id", d.client_id },
        { "redirect_uri", p.redirect_uri },
        { "scope", table.concat(scopes(d), " ") },
        { "state", p.state },
    }
    return authorize_url .. "?" .. util.query_string(q)
end

return M
