local redaction = require("credential_redaction")
local capacity_http = require("capacity_http")
local http_client = require("http_client")
local json = require("json")
local types = require("types")

local M = {}
M._http = http_client :: any

local TIMEOUT = "30s"
local MAX_RESPONSE_BODY = 10 * 1024 * 1024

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
        return errors.new({ kind = errors.PERMISSION_DENIED, message = "Fireflies API redirects are not permitted" })
    end
    if type(response) == "table" and type(response.url) == "string" and response.url ~= "" then
        local expected = origin_of(expected_url)
        local actual = origin_of(response.url)
        if not expected or not actual or actual ~= expected then
            return errors.new({ kind = errors.PERMISSION_DENIED, message = "Fireflies API redirected to an untrusted origin" })
        end
    end
    return nil
end

local function headers(api_key: string): { [string]: string }
    return {
        ["Authorization"] = "Bearer " .. api_key,
        ["Accept"] = "application/json",
        ["Content-Type"] = "application/json",
    }
end
M.headers = headers

-- The GraphQL request body. `variables` is omitted entirely when empty: an empty
-- Lua table encodes as a JSON array ([]), which Fireflies rejects ("`variables`
-- must be an object"); a non-empty table has string keys and encodes as an object.
function M.build_body(query: string, variables: any?): string
    local payload: { [string]: any } = { query = query }
    if type(variables) == "table" and next(variables :: { [string]: any }) ~= nil then
        payload.variables = variables
    end
    return json.encode(payload) :: string
end

function M.extract_http_error(response: any): (string, integer)
    local status_code = (response and response.status_code or 0) :: integer
    if status_code == 401 then
        return "unauthorized (check the Fireflies API key)", status_code
    end
    if status_code == 403 then
        return "forbidden", status_code
    end
    if status_code == 404 then
        return "not found", status_code
    end
    if status_code == 429 then
        return "rate limited", status_code
    end
    if status_code >= 500 and status_code < 600 then
        return "Fireflies service error (HTTP " .. tostring(status_code) .. ")", status_code
    end
    if status_code > 0 then
        return "Fireflies request failed (HTTP " .. tostring(status_code) .. ")", status_code
    end
    return "request failed", status_code
end

-- A GraphQL `errors[0].message`, if the response carried one. Fireflies returns
-- HTTP 200 with an `errors` array for query-level failures (e.g. a bad key), so
-- this is checked independently of the status code.
function M.graphql_error(decoded: any): string?
    if type(decoded) ~= "table" then
        return nil
    end
    local errs: any = (decoded :: any).errors
    if type(errs) == "table" and errs[1] then
        local first: any = errs[1]
        return tostring((type(first) == "table" and first.message) or first)
    end
    return nil
end

-- graphql(conn, query, variables) -> Result. POSTs to the Fireflies GraphQL
-- endpoint; on success data is the GraphQL `data` object.
M.graphql = capacity_http.wrap(function(conn: types.Conn, query: string, variables: any?): (types.Result?, error?)
    local redact = redaction.new(conn.api_key)
    local url = types.api_url()
    local response, err = M._http.request("POST", url, {
        headers = headers(conn.api_key),
        body = M.build_body(query, variables),
        timeout = TIMEOUT,
        max_response_body = MAX_RESPONSE_BODY,
    })
    if err then
        if type(err) ~= "string" then return nil, redact.wrap(err, "Fireflies request failed") end
        return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = redact.text(err),
            details = { code = "provider_unreachable" } })
    end

    local redirect_err = check_redirect_origin(url, response)
    if redirect_err then return nil, redirect_err end

    local status_code = (response and response.status_code or 0) :: integer
    local decoded: any = nil
    local decode_err: any = nil
    if response and type(response.body) == "string" and response.body ~= "" then
        decoded, decode_err = json.decode(response.body :: string)
    end

    if status_code >= 500 and status_code < 600 then
        local message, code = M.extract_http_error(response)
        return { success = false, error = message, status_code = code } :: types.Result
    end

    local gql = M.graphql_error(decoded)
    if gql then
        return {
            success = false,
            error = redact.text(gql),
            status_code = status_code,
            data = redact.value(decoded),
        } :: types.Result
    end

    if status_code >= 200 and status_code < 300 then
        if decode_err ~= nil or type(decoded) ~= "table" then
            return {
                success = false,
                error = "Fireflies returned malformed JSON (HTTP " .. tostring(status_code) .. ")",
                status_code = status_code,
            } :: types.Result
        end
        local data: any = (decoded :: any).data
        return { success = true, data = data, status_code = status_code } :: types.Result
    end

    local message, code = M.extract_http_error(response)
    local safe_data = type(decoded) == "table" and redact.value(decoded) or nil
    return { success = false, error = redact.text(message), status_code = code, data = safe_data,
        retry_after_ms = code == 429 and capacity_http.retry_after(response, 60000) or nil } :: types.Result
end)

-- ── Typed queries ──────────────────────────────────────────────────────
function M.get_user(conn: types.Conn): (types.Result?, error?)
    return M.graphql(conn, "{ user { name email user_id num_transcripts } }", nil)
end

function M.test_connection(conn: types.Conn): (types.Result?, error?)
    return M.get_user(conn)
end

local LIST_QUERY =
    "query L($limit: Int, $skip: Int) { transcripts(limit: $limit, skip: $skip) { id title date dateString duration host_email organizer_email participants is_live speakers { name } meeting_attendees { displayName email } } }"
function M.list_transcripts(conn: types.Conn, variables: any?): (types.Result?, error?)
    return M.graphql(conn, LIST_QUERY, variables or {})
end

local GET_QUERY =
    "query T($id: String!) { transcript(id: $id) { id title date dateString duration host_email organizer_email transcript_url meeting_attendees { displayName email } summary { overview keywords action_items outline topics_discussed } } }"
function M.get_transcript(conn: types.Conn, id: string): (types.Result?, error?)
    return M.graphql(conn, GET_QUERY, { id = id })
end

local TEXT_QUERY =
    "query S($id: String!) { transcript(id: $id) { id title sentences { index speaker_name text start_time } } }"
function M.get_transcript_sentences(conn: types.Conn, id: string): (types.Result?, error?)
    return M.graphql(conn, TEXT_QUERY, { id = id })
end

-- ── The one write ──────────────────────────────────────────────────────
-- Fireflies exposes exactly one mutation that changes what a transcript SAYS
-- about itself: its title. There is no mutation for speaker names and none for
-- transcript text, so a rename is the whole of the write-back surface and
-- anything else a caller might want to push has to stay a local override.
--
-- The API refuses the rename for a non-admin key and for a transcript whose
-- owner is outside the key's team; both come back as a GraphQL error on an HTTP
-- 200, which graphql() already turns into an unsuccessful result.
local UPDATE_TITLE_MUTATION =
    "mutation UpdateMeetingTitle($input: UpdateMeetingTitleInput!) { updateMeetingTitle(input: $input) { title } }"
M.UPDATE_TITLE_MUTATION = UPDATE_TITLE_MUTATION

function M.update_meeting_title(conn: types.Conn, id: string, title: string): (types.Result?, error?)
    return M.graphql(conn, UPDATE_TITLE_MUTATION, { input = { id = id, title = title } })
end


return M
