-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local redaction = require("credential_redaction")
local http_client = require("http_client")
local websocket = require("websocket")
local json = require("json")
local consts = require("consts")

-- Thin Socket Mode I/O: mint a wss url via apps.connections.open, open the
-- websocket, send a JSON command, decode an inbound frame. Every protocol
-- decision lives in socket.protocol; this layer only moves bytes.
local M = {}

-- open_url(app_token) -> (wss_url, err). Calls apps.connections.open with the
-- app-level token in the Authorization header (Slack rejects it as a POST
-- parameter) and returns the fresh, single-use websocket url.
function M.open_url(app_token: string): (string?, string?)
    local redact = redaction.new(app_token)
    local response, err = http_client.request("POST", consts.open_url(), {
        headers = {
            ["Authorization"] = "Bearer " .. app_token,
            ["Content-Type"] = "application/x-www-form-urlencoded",
            ["Accept"] = "application/json",
        },
        body = "",
    })
    if err then return nil, redact.text(err) end
    local raw = response and (response :: any).body or nil
    if type(raw) ~= "string" or (raw :: string) == "" then return nil, "apps.connections.open returned no body" end
    local parsed, derr = json.decode(raw :: string)
    if derr then return nil, redact.text(derr) end
    if type(parsed) ~= "table" or (parsed :: any).ok ~= true then
        local code = type(parsed) == "table" and (parsed :: any).error or nil
        return nil, redact.text(code or "apps.connections.open failed")
    end
    local url = (parsed :: any).url
    if type(url) ~= "string" or (url :: string) == "" then return nil, "apps.connections.open returned no url" end
    local validated, verr = M.validate_wss_url(url)
    if not validated then return nil, redact.text(verr or "apps.connections.open returned invalid url") end
    return validated, nil
end

local function is_numeric_ip_label(label: string): boolean
    if label == "" then return false end
    if label:match("^%d+$") then return true end
    if label:match("^0[xX][0-9a-fA-F]+$") then return true end
    return false
end

local function is_raw_ip_hostname(host: string): boolean
    if host == "" then return true end
    if host:find(":", 1, true) then return true end
    local all_numeric = true
    local label_count = 0
    for label in host:gmatch("[^%.]+") do
        label_count = label_count + 1
        if not is_numeric_ip_label(label) then
            all_numeric = false
            break
        end
    end
    return label_count > 0 and all_numeric
end

local function is_private_or_loopback_host(host: string): boolean
    local h = host:lower()
    if h == "" or h:find("\\", 1, true) then return true end
    -- Reject all bracketed IPv6 and raw IP literals (canonical & non-canonical IPv4/IPv6).
    if h:sub(1, 1) == "[" then return true end
    h = h:gsub(":%d+$", "")
    h = h:gsub("%.+$", "")
    if h == "" then return true end
    if h == "localhost" or h:match("%.localhost$") or h:match("%.local$") or h:match("%.internal$") then
        return true
    end
    if is_raw_ip_hostname(h) then return true end
    return false
end

local DEFAULT_OPEN_URL = "https://slack.com/api/apps.connections.open"

local function configured_override_host(): string?
    local ok, raw = pcall(consts.open_url)
    if not ok or type(raw) ~= "string" then return nil end
    local trimmed = (raw:gsub("^%s+", ""):gsub("%s+$", ""))
    if trimmed == "" or trimmed == DEFAULT_OPEN_URL then return nil end
    local host = trimmed:match("^https?://([^/?#\\]+)")
    if not host or host:find("@", 1, true) then return nil end
    return host:lower():gsub(":%d+$", ""):gsub("%.+$", "")
end

local function is_allowed_slack_wss_host(host: string): boolean
    local h = host:lower():gsub(":%d+$", ""):gsub("%.+$", "")
    if h == "" then return false end
    -- Official Slack Socket Mode host suffixes (e.g. wss-primary.slack.com, wss-backup.slack.com, wss-mobile.slack.com, *.slack-msgs.com).
    if h:match("^[a-z0-9][a-z0-9%-%.]*%.slack%.com$") or h:match("^[a-z0-9][a-z0-9%-%.]*%.slack%-msgs%.com$") then
        return not h:find("..", 1, true)
    end
    -- Permit a host-overridden socket origin ONLY when kickside.slack:endpoints has a non-default override.
    local override_host = configured_override_host()
    if override_host and h == override_host then
        return true
    end
    return false
end

function M.validate_wss_url(url: unknown): (string?, string?)
    if type(url) ~= "string" or url == "" then return nil, "socket url is required" end
    if url:find("[%c%s]") then return nil, "socket url contains invalid characters" end
    if not url:match("^wss://") then return nil, "socket url must use wss://" end
    local raw_auth = url:sub(7):match("^([^/?#]*)") or ""
    if raw_auth == "" then return nil, "socket url host is required" end
    if raw_auth:find("\\", 1, true) then return nil, "socket url authority must not contain backslashes" end
    if raw_auth:find("@", 1, true) then return nil, "socket url userinfo is not allowed" end
    local override_host = configured_override_host()
    local normalized_host = raw_auth:lower():gsub(":%d+$", ""):gsub("%.+$", "")
    if not (override_host and normalized_host == override_host) then
        if is_private_or_loopback_host(raw_auth) then
            return nil, "socket url refuses private, loopback, or raw IP hosts"
        end
        if not is_allowed_slack_wss_host(raw_auth) then
            return nil, "socket url host must be an official Slack Socket Mode domain (*.slack.com or *.slack-msgs.com)"
        end
    end
    return url, nil
end

function M.connect(url: string): (any?, string?)
    local validated, verr = M.validate_wss_url(url)
    if not validated then
        return nil, "socket connect failed: " .. tostring(verr)
    end
    local client, err = websocket.connect(validated, { dial_timeout = 10 })
    if err then
        local ticket = validated:match("[?&]ticket=([^&#]+)")
        return nil, "socket connect failed: " .. redaction.new(validated, ticket).text(err)
    end
    if not client then return nil, "socket connect failed: transport" end
    return client, nil
end

-- send a command (a Lua table) as a JSON text frame.
function M.send(client: any, payload: any): string?
    local encoded, enc_err = json.encode(payload)
    if enc_err then return "encode error: " .. tostring(enc_err) end
    local _, err = client:send(encoded :: string)
    if err then return tostring(err) end
    return nil
end

-- decode a received frame's text into an envelope table.
function M.decode(frame: any): (any?, string?)
    local raw: any = (type(frame) == "table") and (frame :: { data: any }).data or frame
    if type(raw) ~= "string" then return nil, "non-text frame" end
    local parsed, err = json.decode(raw :: string)
    if err then return nil, tostring(err) end
    return parsed, nil
end

function M.close(client: any, reason: any)
    pcall(function() client:close(1000, tostring(reason or "closing")) end)
end

return M
