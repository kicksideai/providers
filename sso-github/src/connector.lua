-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- GitHub connector. GitHub is OAuth2 (not OIDC): no id_token, so identity comes
-- from the REST API. The primary verified email is read from /user/emails (the
-- /user endpoint omits the email when it is private), and verification is taken
-- from GitHub's own `verified` flag. GitHub does not support PKCE, so CSRF
-- protection rests on the state cookie.

local http_client = require("http_client")
local json = require("json")
local util = require("sso_util")

local M = {}

local active_http_client: any = http_client

local HTTP_TIMEOUT = "30s"
local MAX_RESPONSE_BODY = 2 * 1024 * 1024
local DEFAULT_SCOPES = { "read:user", "user:email" }

type Endpoints = { authorize: string, token: string, userinfo: string, emails: string }
type Authorization = { client_id: string, scopes: { string }?, endpoints: Endpoints }
type Connector = { name: string, client_id: string, client_secret: string, endpoints: Endpoints }
type AuthorizationParams = { redirect_uri: string, state: string }
type CompletionParams = { code: string, redirect_uri: string }
type Identity = {
    provider: string,
    subject: string,
    email: string?,
    email_verified: boolean,
    name: string?,
    avatar: string?,
}

local function extract_origin(url: unknown): string?
    if type(url) ~= "string" or url == "" then return nil end
    local s = url :: string
    if s:find("[%c%s]") or s:find("\\", 1, true) then return nil end
    local scheme, authority = s:match("^([Hh][Tt][Tt][Pp][Ss]?)://([^/%?#]+)")
    if not scheme or not authority or authority == "" then return nil end
    if authority:find("@", 1, true) then return nil end
    local lower_scheme = scheme:lower()
    local host: string?, port: string?
    if authority:sub(1, 1) == "[" then
        host, port = authority:match("^(%[[^%]]+%]):?(%d*)$")
    else
        host, port = authority:match("^([^:]+):?(%d*)$")
    end
    if not host or host == "" then return nil end
    local lower_host = host:lower()
    if port == "" or (lower_scheme == "https" and port == "443") or (lower_scheme == "http" and port == "80") then
        return lower_scheme .. "://" .. lower_host
    end
    return lower_scheme .. "://" .. lower_host .. ":" .. (port :: string)
end

local function validate_https_url(url: unknown): (string?, string?)
    if type(url) ~= "string" or url == "" then return nil, "endpoint URL is required" end
    local s = url :: string
    if #s > 2048 then return nil, "endpoint URL is too long" end
    if s:find("[%c%s]") or s:find("\\", 1, true) then return nil, "endpoint URL contains invalid whitespace, control, or backslash characters" end
    if not s:match("^https://") then return nil, "endpoint URL must use https" end
    local origin = extract_origin(s)
    if not origin then return nil, "endpoint URL has an invalid host" end
    return s, nil
end

local function same_origin(expected_url: string, final_url: unknown): boolean
    local expected_origin = extract_origin(expected_url)
    local actual_origin = extract_origin(final_url)
    return expected_origin ~= nil and actual_origin ~= nil and expected_origin == actual_origin
end

local function safe_avatar_url(value: unknown): string?
    local valid = validate_https_url(value)
    return valid
end

local function is_valid_subject_id(id: unknown): boolean
    if type(id) == "number" then
        local n = id :: number
        return n == n and n ~= math.huge and n ~= -math.huge
    end
    return type(id) == "string" and (id :: string) ~= ""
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

local function primary_verified_email(endpoints: Endpoints, headers: { [string]: string }, client: any): (string?, boolean)
    local emails_url = validate_https_url(endpoints.emails)
    if not emails_url then return nil, false end
    local resp, err = client.get(emails_url, {
        headers = headers,
        timeout = HTTP_TIMEOUT,
        max_response_body = MAX_RESPONSE_BODY,
    })
    if err or type(resp) ~= "table" or resp.status_code ~= 200 then return nil, false end
    if not same_origin(emails_url, resp.url) then return nil, false end
    local emails, derr = json.decode(type(resp.body) == "string" and resp.body or "")
    if derr or type(emails) ~= "table" then return nil, false end

    for _, e in ipairs(emails :: { any }) do
        if type(e) == "table" and e.primary == true and e.verified == true and type(e.email) == "string" and e.email ~= "" then
            return e.email :: string, true
        end
    end
    for _, e in ipairs(emails :: { any }) do
        if type(e) == "table" and e.verified == true and type(e.email) == "string" and e.email ~= "" then
            return e.email :: string, true
        end
    end
    return nil, false
end

local function complete(d: Connector, p: CompletionParams): (Identity?, string?)
    local client = active_http_client
    local token_url, token_url_err = validate_https_url(d.endpoints and d.endpoints.token)
    if not token_url then return nil, "invalid token endpoint: " .. tostring(token_url_err) end
    local userinfo_url, userinfo_url_err = validate_https_url(d.endpoints and d.endpoints.userinfo)
    if not userinfo_url then return nil, "invalid userinfo endpoint: " .. tostring(userinfo_url_err) end

    local resp, err = client.post(token_url, {
        timeout = HTTP_TIMEOUT,
        max_response_body = MAX_RESPONSE_BODY,
        headers = {
            ["Content-Type"] = "application/x-www-form-urlencoded",
            ["Accept"] = "application/json",
        },
        body = util.form_encode({
            client_id = d.client_id,
            client_secret = d.client_secret,
            code = p.code,
            redirect_uri = p.redirect_uri,
        }),
    })
    if err or type(resp) ~= "table" then return nil, "token exchange request failed" end
    if resp.status_code ~= 200 then
        return nil, "token exchange http " .. tostring(resp.status_code)
    end
    if not same_origin(token_url, resp.url) then
        return nil, "token exchange redirect origin mismatch"
    end

    local tok, terr = json.decode(type(resp.body) == "string" and resp.body or "")
    if terr then return nil, "token response is not valid JSON" end
    if type(tok) ~= "table" or type(tok.access_token) ~= "string" or tok.access_token == "" or (tok.access_token :: string):find("[%c%s]") then
        return nil, "no access token in response"
    end

    local headers = {
        ["Accept"] = "application/vnd.github+json",
        ["Authorization"] = "Bearer " .. (tok.access_token :: string),
        ["User-Agent"] = "kickside-sso",
    }

    local ures, uerr = client.get(userinfo_url, {
        headers = headers,
        timeout = HTTP_TIMEOUT,
        max_response_body = MAX_RESPONSE_BODY,
    })
    if uerr or type(ures) ~= "table" or ures.status_code ~= 200 then
        return nil, "userinfo request failed"
    end
    if not same_origin(userinfo_url, ures.url) then
        return nil, "userinfo redirect origin mismatch"
    end
    local u, uderr = json.decode(type(ures.body) == "string" and ures.body or "")
    if uderr or type(u) ~= "table" or not is_valid_subject_id(u.id) then
        return nil, "invalid userinfo response"
    end

    local email, verified = primary_verified_email(d.endpoints, headers, client)
    if not email and type(u.email) == "string" and u.email ~= "" then
        email = u.email :: string
    end

    local display_name: string? = nil
    if type(u.name) == "string" and u.name ~= "" then
        display_name = u.name :: string
    elseif type(u.login) == "string" and u.login ~= "" then
        display_name = u.login :: string
    end

    return {
        provider = d.name,
        subject = tostring(u.id),
        email = email,
        email_verified = verified,
        name = display_name,
        avatar = safe_avatar_url(u.avatar_url),
    }
end

function M.complete(d: Connector, p: CompletionParams): { identity: Identity?, error: string? }
    local identity, err = complete(d, p)
    return { identity = identity, error = err }
end

function M._set_http_client_for_test(mock: any)
    active_http_client = mock or http_client
end

M._test = {
    extract_origin = extract_origin,
    validate_https_url = validate_https_url,
    same_origin = same_origin,
    scopes = scopes,
}

return M
