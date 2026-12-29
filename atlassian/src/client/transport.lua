local redaction = require("credential_redaction")
local capacity_http = require("capacity_http")
-- Atlassian API transport: the driven adapter the service layer depends on. It
-- owns the two outbound ports — the auth source and HTTP — behind a small
-- functional surface, and is the ONLY place that knows whether a connection is
-- OAuth or stored-credential. A service resolves a connection with
-- transport.connect, then issues calls with transport.get/post/put/delete; it
-- never touches http_client, the component/oauth contracts, or auth headers.

local http_client = require("http_client")
local json = require("json")
local base64 = require("base64")
local component = require("component")
local site = require("site")
local atlassian_types = require("types")

local transport = {}
transport._http = http_client :: any
transport.DEFAULT_TIMEOUT = "30s"
transport.MAX_RESPONSE_BYTES = 10 * 1024 * 1024

-- ─── error shaping ───────────────────────────────────────────────────────
-- Pull a clean message, the HTTP status and the decoded structured JSON error
-- body from an Atlassian error response. Raw 5xx and non-JSON upstream bodies
-- are suppressed to avoid leaking proxy/HTML internals.
local function extract_error(response: any): (string, integer, any)
    local status_code: integer = (response and response.status_code or 0) :: integer
    if status_code >= 500 then
        return "Atlassian server error (HTTP " .. tostring(status_code) .. ")", status_code, nil
    end
    local error_text = "Atlassian request failed (HTTP " .. tostring(status_code) .. ")"
    local data: any = nil
    if response and type(response.body) == "string" and response.body ~= "" then
        local body: string = response.body :: string
        local parsed: any = json.decode(body)
        if type(parsed) == "table" then
            data = parsed
            local p: any = parsed
            if type(p.errorMessages) == "table" and #p.errorMessages > 0 then
                error_text = tostring(p.errorMessages[1])
            elseif p.message then
                error_text = tostring(p.message)
            elseif p.error then
                error_text = tostring(p.error)
            elseif type(p.errors) == "table" and next(p.errors) then
                local parts: { string } = {}
                for k, v in pairs(p.errors) do parts[#parts + 1] = tostring(k) .. ": " .. tostring(v) end
                error_text = table.concat(parts, "; ")
            end
        end
    end
    return error_text, status_code, data
end
transport.extract_error = extract_error

-- A token the connection cannot produce asks for a reconnect when the
-- connection's state is needs_reauth, the state the Connections screen shows.
local function token_failure(oauth_conn: any, message: string): error
    local info, info_err = oauth_conn:get_info({})
    if info_err then
        return errors.new({ kind = errors.UNAVAILABLE, message = message .. "; connection state unavailable: " .. tostring(info_err) })
    end
    if type(info) == "table" and info.connection_state == atlassian_types.NEEDS_REAUTH_STATE then
        return errors.new({ kind = errors.PERMISSION_DENIED, message = "The Atlassian connection needs a reconnect; reconnect the account" })
    end
    return errors.new({ kind = errors.UNAVAILABLE, message = message })
end

-- ─── auth ──────────────────────────────────────────────────────────────
-- Resolve the Authorization header for a connection. Credential connections
-- carry a static header; OAuth connections fetch a fresh token per request so
-- the background refresh is always picked up.
local function authorization(conn: atlassian_types.Conn): (string?, error?)
    if conn.mode == "credential" then
        return conn.header, nil
    end
    local raw, err = (conn.oauth_conn :: any):get_access_token()
    if err then return nil, err end
    if type(raw) ~= "table" then
        return nil, errors.new({ kind = errors.INTERNAL, message = "Atlassian connection token retrieval returned no token data" })
    end
    local result = raw :: atlassian_types.AccessToken
    if result.success == false then
        return nil, token_failure(conn.oauth_conn, tostring(result.error or "token retrieval failed"))
    end
    if result.is_expired then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Atlassian connection token is expired; reconnect the account" })
    end
    local access_token = result.access_token
    if type(access_token) ~= "string" or access_token == "" then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Atlassian connection is missing an access token; reconnect the account" })
    end
    local token_type = result.token_type
    if type(token_type) ~= "string" or token_type == "" then
        token_type = atlassian_types.DEFAULT_TOKEN_TYPE
    end
    return token_type .. " " .. access_token, nil
end

-- Execute one authenticated request and retain its credential redactor.
local function send(conn: atlassian_types.Conn, method: string, url: string, body: any?): (any, error?, any)
    local auth, err = authorization(conn)
    if err then return nil, err end

    local redact = redaction.authorization(auth)
    local headers: { [string]: string } = {
        ["Authorization"] = auth :: string,
        ["Accept"] = "application/json",
    }
    local options: { headers: { [string]: string }, body: string?, timeout: string, max_response_body: number } = {
        headers = headers,
        timeout = transport.DEFAULT_TIMEOUT,
        max_response_body = transport.MAX_RESPONSE_BYTES,
    }
    if body ~= nil then
        local encoded, encode_err = json.encode(body)
        if encode_err then return nil, errors.wrap(encode_err, "Atlassian request body is not serializable") end
        options.body = encoded
        headers["Content-Type"] = "application/json"
    end
    local response, request_err = transport._http.request(method, url, options)
    if request_err then return nil, redact.wrap(request_err, "Atlassian " .. method .. " request failed") end
    return response, nil, redact
end

local function safe_retry_after(response: any, default_ms: integer): integer
    local ok, delay = pcall(capacity_http.retry_after, response, default_ms)
    if ok and type(delay) == "number" and delay >= 0 and delay < math.huge then
        return math.floor(delay) :: integer
    end
    return default_ms
end

-- ─── public request surface ──────────────────────────────────────────────
-- An Atlassian answer is a Result (a failed answer carries the message, HTTP
-- status and error body); a request that cannot be authorized or sent is a typed
-- error.
transport.request_json = capacity_http.wrap(function(conn: atlassian_types.Conn, method: string, url: string, body: any?): (atlassian_types.Result?, error?)
    local response, err, redact = send(conn, method, url, body)
    if err then return nil, err end
    if not response or type(response.status_code) ~= "number" then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Atlassian request returned no valid response" })
    end

    local status_code = response.status_code :: integer
    if status_code >= 200 and status_code < 300 then
        local data: any = nil
        if type(response.body) == "string" and response.body ~= "" then
            local decoded, decode_err = json.decode(response.body :: string)
            if decode_err then
                return {
                    success = false,
                    error = "Atlassian returned an invalid JSON response (HTTP " .. tostring(status_code) .. ")",
                    status_code = status_code,
                }
            end
            data = decoded
        end
        return { success = true, data = data, status_code = status_code }
    end
    if status_code >= 300 and status_code < 400 then
        return {
            success = false,
            error = "Atlassian API redirects are not permitted (HTTP " .. tostring(status_code) .. ")",
            status_code = status_code,
        }
    end

    local message, code, error_body = extract_error(response)
    return { success = false, error = redact.text(message), status_code = code, data = redact.value(error_body),
        retry_after_ms = code == 429 and safe_retry_after(response, 60000) or nil }
end)

function transport.get(conn: atlassian_types.Conn, url: string): (atlassian_types.Result?, error?)
    return transport.request_json(conn, "GET", url, nil)
end

function transport.post(conn: atlassian_types.Conn, url: string, body: any?): (atlassian_types.Result?, error?)
    return transport.request_json(conn, "POST", url, body)
end

function transport.put(conn: atlassian_types.Conn, url: string, body: any?): (atlassian_types.Result?, error?)
    return transport.request_json(conn, "PUT", url, body)
end

function transport.delete(conn: atlassian_types.Conn, url: string): (atlassian_types.Result?, error?)
    return transport.request_json(conn, "DELETE", url, nil)
end

-- ─── connection resolution ─────────────────────────────────────────────
-- Pure: derive (auth header, deployment) from a connection's private_context.
-- Cloud → Basic email:api_token; Server/Data Center → Bearer PAT.
local function credential_header(pc: { [string]: any }): (string?, string?, error?)
    local site_url, url_err = site.normalize_url(pc.site_url :: string?)
    if url_err then return nil, nil, url_err end
    if site_url == "" then return nil, nil, errors.new({ kind = errors.INVALID, message = "connection is missing site_url" }) end
    local deployment = (type(pc.deployment) == "string" and pc.deployment ~= "" and pc.deployment)
        or site.detect_deployment(site_url)

    if deployment == "server" then
        local pat = pc.personal_access_token
        if not pat or pat == "" then return nil, nil, errors.new({ kind = errors.INVALID, message = "Server connection is missing personal_access_token" }) end
        return "Bearer " .. tostring(pat), deployment, nil
    end
    local email = pc.email
    local api_token = pc.api_token
    if not email or email == "" or not api_token or api_token == "" then
        return nil, nil, errors.new({ kind = errors.INVALID, message = "Cloud connection requires email and api_token" })
    end
    return "Basic " .. (base64.encode(tostring(email) .. ":" .. tostring(api_token)) :: string), deployment, nil
end
transport.credential_header = credential_header

-- Build a credential connection handle from a connection's private_context.
local function credential_conn(pc: { [string]: any }): (atlassian_types.Conn?, error?)
    local header, deployment, err = credential_header(pc)
    if err then return nil, err end
    local site_url, url_err = site.normalize_url(pc.site_url :: string?)
    if url_err then return nil, url_err end
    return {
        mode = "credential",
        deployment = deployment :: string,
        header = header,
        jira_base = site.jira_base(deployment :: string, site_url, nil),
        confluence_base = site.confluence_base(deployment :: string, site_url, nil),
    }, nil
end

local oauth_site_cache: { [string]: string } = {}
function transport._clear_site_cache()
    oauth_site_cache = {}
end

local function select_accessible_site(list: { any }, preferred_cloud_id: string?, preferred_site_url: string?): any?
    if preferred_cloud_id and preferred_cloud_id ~= "" then
        for _, entry in ipairs(list) do
            if type(entry) == "table" and tostring((entry :: any).id or "") == preferred_cloud_id then
                return entry
            end
        end
        return nil
    end
    if preferred_site_url and preferred_site_url ~= "" then
        local target_url = site.normalize_url(preferred_site_url)
        if target_url ~= "" then
            for _, entry in ipairs(list) do
                if type(entry) == "table" and site.normalize_url((entry :: any).url) == target_url then
                    return entry
                end
            end
        end
    end
    return list[1]
end

-- Resolve the Atlassian cloudId for an OAuth connection from the accessible
-- resources (or a validated configured/cached cloud_id), then build the
-- gateway-rooted handle.
local function oauth_conn(oconn: any, component_id: string, pc: { [string]: any }?): (atlassian_types.Conn?, error?)
    local preferred_cloud_id = type(pc) == "table" and type((pc :: any).cloud_id) == "string" and (pc :: any).cloud_id or nil
    local preferred_site_url = type(pc) == "table" and type((pc :: any).oauth_site_url) == "string" and (pc :: any).oauth_site_url or nil
    local cached_id = (preferred_cloud_id == nil and preferred_site_url == nil) and oauth_site_cache[component_id] or nil
    local cloud_id: string? = cached_id
    if not cloud_id then
        local probe: atlassian_types.Conn = { component_id = component_id, mode = "oauth", deployment = "cloud", jira_base = "", confluence_base = "", oauth_conn = oconn }
        local res, res_err = transport.get(probe, atlassian_types.accessible_resources())
        if not res then return nil, res_err end
        if not res.success then
            return nil, errors.new({ kind = errors.UNAVAILABLE, message = "accessible-resources: " .. tostring(res.error),
                details = { status_code = res.status_code, data = res.data } })
        end
        local list: any = res.data
        if type(list) ~= "table" or #list == 0 then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "no accessible Atlassian sites for this connection" })
        end
        local chosen = select_accessible_site(list :: { any }, preferred_cloud_id, preferred_site_url)
        if type(chosen) ~= "table" then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "configured Atlassian site was not found in accessible-resources" })
        end
        local valid_id, id_err = site.validate_cloud_id((chosen :: any).id)
        if id_err or not valid_id then
            return nil, id_err or errors.new({ kind = errors.INVALID, message = "invalid Atlassian cloud_id from accessible-resources" })
        end
        cloud_id = valid_id
        if component_id ~= "" then
            oauth_site_cache[component_id] = cloud_id :: string
        end
    else
        local valid_id, id_err = site.validate_cloud_id(cloud_id)
        if id_err or not valid_id then return nil, id_err end
        cloud_id = valid_id
    end
    return {
        component_id = component_id,
        mode = "oauth",
        deployment = "cloud",
        oauth_conn = oconn,
        cloud_id = cloud_id,
        jira_base = site.jira_base("cloud", nil, cloud_id),
        confluence_base = site.confluence_base("cloud", nil, cloud_id),
    }, nil
end

-- Resolve a connection by component_id. The caller (a tool, from its bound trait
-- context, or a connection binding, from ctx) always supplies WHICH connection —
-- there is no auto-discovery, so multiple Atlassian connections never resolve
-- ambiguously. Reads the connection's private_context: credential connections
-- carry site_url/deployment; OAuth connections are opened through the oauth
-- contract (token fetched per request) and access is enforced by component.open.
-- A write needs the actor's WRITE on the connection, a read needs READ.
function transport.connect(component_id: string?, write: boolean?): (atlassian_types.Conn?, error?)
    if not component_id or component_id == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "no Atlassian connection selected — configure the trait's connection" })
    end
    local access_mask = write and component.ACCESS.WRITE or component.ACCESS.READ
    local allowed, access_err = component.get_runtime_context(component_id :: string, access_mask)
    if access_err then return nil, access_err end
    if not allowed then return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "connection access denied" }) end
    local pc = allowed
    if pc.site_url or pc.deployment then
        local conn, err = credential_conn(pc)
        if not conn then return nil, err end
        (conn :: atlassian_types.Conn).component_id = component_id
        return (conn :: atlassian_types.Conn), err
    end
    local oconn, oerr = component.open(component_id :: string, access_mask, atlassian_types.OAUTH_CONTRACT)
    if oerr then return nil, errors.wrap(oerr, "open oauth connection") end
    if not oconn then return nil, errors.new({ kind = errors.UNAVAILABLE, message = "open oauth connection returned no connection" }) end
    return oauth_conn(oconn, component_id, pc)
end


return transport
