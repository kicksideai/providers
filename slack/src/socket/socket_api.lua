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

local function is_private_or_loopback_host(host: string): boolean
    local h = host:lower()
    if h:sub(1, 1) == "[" then
        local ipv6 = h:match("^%[([^%]]+)%]")
        if not ipv6 then return true end
        if ipv6 == "::1" or ipv6 == "::" then return true end
        if ipv6:match("^fc") or ipv6:match("^fd") or ipv6:match("^fe[89ab]") or ipv6:match("^::ffff:") then return true end
        return false
    end
    h = h:gsub(":%d+$", "")
    if h == "localhost" or h:match("%.localhost$") or h:match("%.local$") or h:match("%.internal$") then
        return true
    end
    local a_s, b_s, c_s, d_s = h:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
    if a_s and b_s and c_s and d_s then
        local a, b = tonumber(a_s) or 0, tonumber(b_s) or 0
        if a == 0 or a == 10 or a == 127 then return true end
        if a == 169 and b == 254 then return true end
        if a == 172 and b >= 16 and b <= 31 then return true end
        if a == 192 and b == 168 then return true end
        if a == 100 and b >= 64 and b <= 127 then return true end
    end
    return false
end

function M.validate_wss_url(url: unknown): (string?, string?)
    if type(url) ~= "string" or url == "" then return nil, "socket url is required" end
    if url:find("[%c%s]") then return nil, "socket url contains invalid characters" end
    local host = url:match("^wss://([^/?#]+)")
    if not host then return nil, "socket url must use wss://" end
    if host:find("@", 1, true) then return nil, "socket url userinfo is not allowed" end
    if is_private_or_loopback_host(host) then return nil, "socket url refuses private or loopback hosts" end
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
