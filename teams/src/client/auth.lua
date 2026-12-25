-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Entra ID client-credentials OAuth token fetcher with bounded in-memory TTL cache.

local http_client = require("http_client")
local json = require("json")
local time = require("time")
local url_guard = require("url_guard")

local M = {}
M._http = http_client

local BOT_SCOPE = "https://api.botframework.com/.default"
local EXPIRY_SKEW_SEC = 60

local token_cache: { [string]: { token: string, expires_at: number } } = {}

local function redact(text: string, secret: string): string
    if type(secret) ~= "string" or #secret < 4 then return text end
    local esc = secret:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
    return (text:gsub(esc, "[REDACTED]"))
end

function M.clear_cache()
    token_cache = {}
end

local function now_sec(): number
    return time.now():unix()
end

function M.get_token(cfg: { tenant_id: string?, app_id: string, app_secret: string, scope?: string }): (string?, error?)
    if type(cfg.app_id) ~= "string" or cfg.app_id == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Teams app_id is required" })
    end
    if type(cfg.app_secret) ~= "string" or cfg.app_secret == "" or cfg.app_secret:find("%c") then
        return nil, errors.new({ kind = errors.INVALID, message = "Teams app_secret is required" })
    end
    local tenant = (type(cfg.tenant_id) == "string" and cfg.tenant_id ~= "") and cfg.tenant_id or "botframework.com"
    local scope = (type(cfg.scope) == "string" and cfg.scope ~= "") and cfg.scope or BOT_SCOPE
    local cache_key = tostring(tenant) .. "|" .. cfg.app_id .. "|" .. scope

    local cached = token_cache[cache_key]
    if cached and cached.expires_at > now_sec() + EXPIRY_SKEW_SEC then
        return cached.token, nil
    end

    local token_endpoint, u_err = url_guard.token_url(tenant)
    if not token_endpoint then return nil, u_err end

    local form = "grant_type=client_credentials"
        .. "&client_id=" .. url_guard.encode_component(cfg.app_id)
        .. "&client_secret=" .. url_guard.encode_component(cfg.app_secret)
        .. "&scope=" .. url_guard.encode_component(scope)

    local opts: { headers: { [string]: string }, timeout: string, max_response_body: number, body: string } = {
        headers = {
            ["Content-Type"] = "application/x-www-form-urlencoded",
            ["Accept"] = "application/json",
            ["User-Agent"] = "kickside-teams-provider",
        },
        body = form,
        timeout = "15s",
        max_response_body = 65536,
    }
    local reply, req_err = M._http.request("POST", token_endpoint :: string, opts)
    if req_err then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Teams OAuth request failed: " .. redact(tostring(req_err), cfg.app_secret) })
    end
    if not reply then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Teams OAuth returned no response" })
    end
    local status = tonumber(reply.status_code) or 0
    local body = type(reply.body) == "string" and (reply.body :: string) or ""
    if status < 200 or status >= 300 then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Teams OAuth token rejected (HTTP " .. tostring(status) .. ")" })
    end
    local decoded, dec_err = json.decode(body)
    if dec_err or type(decoded) ~= "table" then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Teams OAuth returned invalid JSON" })
    end
    local data = decoded :: { [string]: any }
    local access_token = data.access_token
    if type(access_token) ~= "string" or access_token == "" then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Teams OAuth response missing access_token" })
    end
    local ttl = tonumber(data.expires_in) or 3600
    if ttl < 120 then ttl = 120 end
    token_cache[cache_key] = {
        token = access_token,
        expires_at = now_sec() + ttl,
    }
    return access_token, nil
end

return M
