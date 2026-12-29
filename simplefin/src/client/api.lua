local redaction = require("credential_redaction")
local capacity_http = require("capacity_http")
-- Low-level SimpleFIN Bridge HTTP client. Every bridge answer is a types.Result;
-- an HTTP failure carries a kickside.data error code so sources can classify
-- without re-parsing. A request that cannot be sent is a typed error.

local http_client = require("http_client")
local json = require("json")
local types = require("types")
local protocol = require("protocol")

local M = {}

local TIMEOUT = 30
local MAX_RESPONSE_BODY = 10 * 1024 * 1024

local function failure(message: string, code: string, status_code: integer): types.Result
    return { success = false, error = message, code = code, status_code = status_code } :: types.Result
end

local function origin_of(url: any): string?
    if type(url) ~= "string" or url == "" then return nil end
    local scheme, authority = url:match("^([%a][%w%+%-%.]*)://([^/%?#]+)")
    if not scheme or not authority then return nil end
    scheme = scheme:lower()
    local hostport = (authority:match("@(.+)$") or authority):lower()
    local host, port = hostport:match("^(%[[^%]]+%]):?(%d*)$")
    if not host then
        host, port = hostport:match("^([^:]+):?(%d*)$")
    end
    if not host or host == "" then return nil end
    if (scheme == "https" and port == "443") or (scheme == "http" and port == "80") then
        port = ""
    end
    if port ~= nil and port ~= "" then
        return scheme .. "://" .. host .. ":" .. port
    end
    return scheme .. "://" .. host
end

local function check_redirect_origin(expected_url: string, response: any): error?
    local status = (response and response.status_code or 0) :: integer
    if status >= 300 and status < 400 then
        return errors.new({ kind = errors.PERMISSION_DENIED, message = "SimpleFIN API redirects are not permitted" })
    end
    if type(response) == "table" and type(response.url) == "string" and response.url ~= "" then
        local expected = origin_of(expected_url)
        local actual = origin_of(response.url)
        if not expected or not actual or actual ~= expected then
            return errors.new({ kind = errors.PERMISSION_DENIED, message = "SimpleFIN API redirected to an untrusted origin" })
        end
    end
    return nil
end

-- Exchange a claim URL for an access URL. The bridge accepts exactly one POST per
-- token; a second attempt answers 403.
local claim_request = capacity_http.wrap(function(target: { component_id: string?, claim_url: string }): (types.Result?, error?)
    local claim_url = target.claim_url
    local token = claim_url:match("/claim/([^/?#]+)")
    local redact = redaction.url(claim_url, claim_url, token)
    local response, err = http_client.request("POST", claim_url, {
        headers = { ["Content-Length"] = "0", ["Accept"] = "text/plain" },
        body = "",
        timeout = TIMEOUT,
        max_response_body = MAX_RESPONSE_BODY,
    })
    if err then return nil, redact.wrap(err, "SimpleFIN claim request failed") end
    local redirect_err = check_redirect_origin(claim_url, response)
    if redirect_err then return nil, redirect_err end
    local status = (response and response.status_code or 0) :: integer
    local body = protocol.trim(response and response.body)
    if status == 403 then
        return failure("this setup token is invalid or was already claimed; create a new one at bridge.simplefin.org", "invalid_config", status)
    end
    if status < 200 or status >= 300 then
        local message, code = protocol.http_error(status, body)
        local result = failure(message, code, status)
        if status == 429 then result.retry_after_ms = capacity_http.retry_after(response, 60000) end
        return result
    end
    if not protocol.is_access_url(body) then
        return failure("SimpleFIN claim did not return an access URL", "provider_error", status)
    end
    return { success = true, data = body, status_code = status } :: types.Result
end)

function M.claim(claim_url: string, component_id: string?): (types.Result?, error?)
    return claim_request({ component_id = component_id, claim_url = claim_url })
end

local get = capacity_http.wrap(function(conn: types.Conn, path: string): (types.Result?, error?)
    local redact = redaction.authorization(conn.authorization, conn.access_url)
    local request_url = conn.base_url .. path
    local response, err = http_client.request("GET", request_url, {
        headers = { ["Authorization"] = conn.authorization, ["Accept"] = "application/json" },
        timeout = TIMEOUT,
        max_response_body = MAX_RESPONSE_BODY,
    })
    if err then return nil, redact.wrap(err, "SimpleFIN request failed") end
    local redirect_err = check_redirect_origin(request_url, response)
    if redirect_err then return nil, redirect_err end
    local status = (response and response.status_code or 0) :: integer
    local body = (response and response.body or "") :: string
    if status < 200 or status >= 300 then
        local message, code = protocol.http_error(status, body)
        local result = failure(message, code, status)
        if status == 429 then result.retry_after_ms = capacity_http.retry_after(response, 60000) end
        return result
    end
    local decoded, decode_err = json.decode(body)
    if decode_err then
        return failure("SimpleFIN answer is not JSON: " .. redact.text(decode_err), "provider_error", status)
    end
    return { success = true, data = decoded, status_code = status } :: types.Result
end)


-- GET /accounts with the protocol query. data is the normalized AccountSet.
function M.accounts(conn: types.Conn, opts: any?): (types.Result?, error?)
    local result, err = get(conn, "/accounts" .. protocol.accounts_query(opts))
    if not result then return nil, err end
    if not result.success then return result end
    local set, norm_err = protocol.normalize_accounts(result.data)
    if norm_err or not set then
        return failure(tostring(norm_err), "provider_error", result.status_code or 0)
    end
    return { success = true, data = set, status_code = result.status_code } :: types.Result
end

-- Balances and holdings without transaction history. `balances-only=1` makes the
-- bridge drop holdings along with transactions, so a snapshot asks for
-- transactions from `now` instead: an empty transaction list, full positions.
function M.snapshot(conn: types.Conn, now: number?, account_id: string?): (types.Result?, error?)
    return M.accounts(conn, { start_date = now or os.time(), account_id = account_id })
end

-- GET /info: the protocol versions the bridge speaks.
function M.info(conn: types.Conn): (types.Result?, error?)
    return get(conn, "/info")
end

return M
