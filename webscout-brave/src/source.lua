local redaction = require("credential_redaction")
local webscout_client = require("client")
local config = require("config")
local endpoints = require("endpoints")
local error_envelope = require("error_envelope")
local http_client = require("http_client")
local json = require("json")
local operation_policy = require("operation_policy")

local M = {}

type JsonMap = { [string]: unknown }
type JsonList = { unknown }
type HttpResponse = { status_code: number, body: unknown }
type Client = { get: (string, unknown) -> (HttpResponse?, error?) }

local SETTINGS_NS = "kickside.webscout.providers.brave"
local ENDPOINTS_ENTRY = "kickside.webscout.providers.brave:endpoints"
local SOURCE_ID = "kickside.webscout.providers.brave:source"
local WEB_PATH = "/res/v1/web/search"
local NEWS_PATH = "/res/v1/news/search"

function M.api_base(): string
    local base = endpoints.get(ENDPOINTS_ENTRY, "api")
    return (base:gsub("/+$", ""))
end
local NEWS_OPERATION = "company_news"
local WEB_OPERATIONS: { [string]: boolean } = {
    company_discovery = true,
    prospect_context = true,
    person_context = true,
    product_proof = true,
    relationship_context = true,
}
local OPERATION_CAPABILITIES: { [string]: string } = {
    company_discovery = "market.company.discovery",
    prospect_context = "prospect.current_context",
    person_context = "person.current_context",
    product_proof = "product.relevant_proof",
    relationship_context = "relationship.external_context",
    company_news = "company.news.discovery",
}
local function map(value: unknown): JsonMap
    return type(value) == "table" and value :: JsonMap or {}
end

local function list(value: unknown): JsonList
    return type(value) == "table" and value :: JsonList or {}
end

local trim = require("text_trim").trim

local function bounded_text(value: unknown, maximum: number): string
    local text = trim(value)
    if #text <= maximum then return text end
    local marker = "... [content truncated]"
    local body_limit = math.max(0, maximum - #marker)
    return text:sub(1, body_limit) .. marker
end

local function is_private_ipv4_octets(a: number, b: number, c: number, d: number): boolean
    if a < 0 or a > 255 or b < 0 or b > 255 or c < 0 or c > 255 or d < 0 or d > 255 then return true end
    if a == 0 or a == 10 or a == 127 then return true end
    if a == 100 and b >= 64 and b <= 127 then return true end
    if a == 168 and b == 63 and c == 129 and d == 16 then return true end
    if a == 169 and b == 254 then return true end
    if a == 172 and b >= 16 and b <= 31 then return true end
    if a == 192 and b == 0 and c == 0 then return true end
    if a == 192 and b == 168 then return true end
    if a == 198 and (b == 18 or b == 19) then return true end
    if a >= 224 then return true end
    return false
end

local function parse_ipv6_hextets(raw: string): { number }?
    local s = raw:lower():gsub("%%.*$", "")
    if s == "" then return nil end
    local double_pos = s:find("::", 1, true)
    if double_pos and s:find("::", double_pos + 2, true) then return nil end

    local function parse_side(part: string): ({ number }?, boolean)
        if part == "" then return {}, false end
        local nums: { number } = {}
        local segments: { string } = {}
        for seg in (part .. ":"):gmatch("([^:]*):") do
            segments[#segments + 1] = seg
        end
        for idx, seg in ipairs(segments) do
            if seg == "" then return nil, false end
            if idx == #segments and seg:find(".", 1, true) then
                local f1, f2, f3, f4 = seg:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
                if not f1 then return nil, false end
                local a, b, c, d = tonumber(f1), tonumber(f2), tonumber(f3), tonumber(f4)
                if not a or not b or not c or not d or a > 255 or b > 255 or c > 255 or d > 255 then return nil, false end
                nums[#nums + 1] = a * 256 + b
                nums[#nums + 1] = c * 256 + d
            else
                if #seg > 4 or not seg:match("^%x+$") then return nil, false end
                local v = tonumber(seg, 16)
                if not v then return nil, false end
                nums[#nums + 1] = v
            end
        end
        return nums, true
    end

    if double_pos then
        local left, lok = parse_side(s:sub(1, double_pos - 1))
        local right, rok = parse_side(s:sub(double_pos + 2))
        if not left or not right or (not lok and s:sub(1, double_pos - 1) ~= "") or (not rok and s:sub(double_pos + 2) ~= "") then
            return nil
        end
        local missing = 8 - #left - #right
        if missing < 1 then return nil end
        local out: { number } = {}
        for _, v in ipairs(left) do out[#out + 1] = v end
        for _ = 1, missing do out[#out + 1] = 0 end
        for _, v in ipairs(right) do out[#out + 1] = v end
        return out
    end
    local all = parse_side(s)
    if not all or #all ~= 8 then return nil end
    return all
end

local function private_host(host_value: string): boolean
    local host = host_value:lower():gsub("%.+$", "")
    if host == "" then return true end
    if host == "localhost" or host:sub(-10) == ".localhost" or host:sub(-6) == ".local" or host:sub(-9) == ".internal" then
        return true
    end
    -- Apply IPv6 checks strictly to IPv6 literals (containing ':') so public
    -- domains like fda.gov, fcc.gov, fdic.gov, and fc.com are never dropped.
    if host:find(":", 1, true) then
        local h = parse_ipv6_hextets(host)
        if not h then return true end
        local all_zero = true
        for i = 1, 7 do
            if h[i] ~= 0 then all_zero = false break end
        end
        if all_zero and (h[8] == 0 or h[8] == 1) then return true end
        local first = h[1]
        if first >= 0xfc00 and first <= 0xfdff then return true end
        if first >= 0xfe80 and first <= 0xfebf then return true end
        if first >= 0xff00 then return true end
        -- NAT64 (64:ff9b::/96, 64:ff9b:1::/48) and 6to4 (2002::/16) can embed private IPv4
        if (first == 0x0064 and h[2] == 0xff9b) or first == 0x2002 then return true end
        if h[1] == 0 and h[2] == 0 and h[3] == 0 and h[4] == 0 and h[5] == 0 and (h[6] == 0xffff or h[6] == 0) then
            local a = math.floor(h[7] / 256)
            local b = h[7] % 256
            local c = math.floor(h[8] / 256)
            local d = h[8] % 256
            return is_private_ipv4_octets(a, b, c, d)
        end
        return false
    end

    local segments: { string } = {}
    local all_numeric = true
    for seg in host:gmatch("[^%.]+") do
        segments[#segments + 1] = seg
        if not (seg:match("^%d+$") or seg:match("^0[xX]%x+$")) then
            all_numeric = false
        end
    end
    if all_numeric then
        if #segments ~= 4 then return true end
        local octets: { number } = {}
        for _, seg in ipairs(segments) do
            if seg:match("^0[xX]") or (#seg > 1 and seg:sub(1, 1) == "0") then return true end
            local n = tonumber(seg)
            if not n then return true end
            octets[#octets + 1] = n
        end
        return is_private_ipv4_octets(octets[1], octets[2], octets[3], octets[4])
    end
    return false
end

-- Search results are discovery pointers, but they still become canonical
-- evidence keys. Reject credentials and obvious local destinations before a
-- later Research step can promote one to page_read.
local function safe_result_url(value: unknown): string?
    local url = trim(value)
    if url == "" or #url > 8192 or url:find("[%c%s]") or url:find("\\", 1, true) then return nil end
    if not url:match("^https?://") then return nil end
    local authority = url:match("^https?://([^/%?#]+)")
    if not authority or authority == "" or authority:find("@", 1, true) then return nil end
    local host = authority:match("^%[(.-)%]") or authority:match("^([^:]+)") or authority
    if private_host(host) then return nil end
    return (url:gsub("#.*$", ""))
end

local HTTP_ERRORS = {
    [401] = {kind = errors.PERMISSION_DENIED, code = "login_required"},
    [403] = {kind = errors.PERMISSION_DENIED, code = "access_denied"},
    [429] = {kind = errors.RATE_LIMITED, code = "rate_limited"},
}

local function failure(code: string, message: string, kind: string?, status: number?): error
    return errors.new({kind = kind or (code == "invalid_input" and errors.INVALID) or errors.UNAVAILABLE,
        message = message, details = {code = code, status_code = status}})
end

local function reject_unknown(value: unknown, allowed: { [string]: boolean }, label: string): string?
    if type(value) ~= "table" then return label .. " must be an object" end
    for key in pairs(value :: JsonMap) do
        if not allowed[key] then return label .. " contains an unsupported field: " .. tostring(key) end
    end
    return nil
end

local function subject(value: unknown, required: boolean): (JsonMap?, string?)
    if value == nil and not required then return {}, nil end
    if type(value) ~= "table" then return nil, "subject is required" end
    local row = value :: JsonMap
    local unknown_err = reject_unknown(row, { kind = true, ref = true, names = true, identifiers = true }, "subject")
    if unknown_err then return nil, unknown_err end
    local kind, ref = trim(row.kind), trim(row.ref)
    if kind == "" or ref == "" then return nil, "subject.kind and subject.ref are required" end
    return { kind = kind, ref = ref }, nil
end

local function subject_refs(value: unknown): JsonList
    local row = map(value)
    local refs: JsonList = table.create(0, 0)
    if trim(row.kind) ~= "" and trim(row.ref) ~= "" then
        refs[1] = { kind = trim(row.kind), ref = trim(row.ref) }
    end
    return refs
end

type NormalizedRequest = {
    operation: string,
    capability: string,
    case_id: string,
    idempotency_key: string,
    subject: JsonMap,
    query: string, user_agent: string, freshness: string, safe_search: string,
    requested_limits: JsonMap,
    control_bounds: JsonMap, operation_policy: JsonMap,
}

local function normalize_request(value: unknown): (NormalizedRequest?, error?)
    local envelope = map(value)
    local outer = map(envelope.input)
    local config = map(envelope.config)
    local config_unknown = reject_unknown(config, { control_bounds = true, operation_policy = true }, "config")
    if config_unknown then return nil, failure("invalid_input", config_unknown) end
    if type(config.control_bounds) ~= "table" then return nil, failure("invalid_input", "config.control_bounds is required") end
    if type(config.operation_policy) ~= "table" then return nil, failure("invalid_input", "config.operation_policy is required") end
    local unknown_err = reject_unknown(outer, { case_id = true, idempotency_key = true, operation = true, capability = true, subject = true, input = true, limits = true }, "source input")
    if unknown_err then return nil, failure("invalid_input", unknown_err) end
    local case_id, idempotency_key = trim(outer.case_id), trim(outer.idempotency_key)
    if case_id == "" then return nil, failure("invalid_input", "case_id is required") end
    if idempotency_key == "" then return nil, failure("invalid_input", "idempotency_key is required") end
    local operation, capability = trim(outer.operation), trim(outer.capability)
    local expected = OPERATION_CAPABILITIES[operation]
    if not expected then return nil, failure("invalid_input", "unsupported Brave Research operation: " .. operation) end
    if capability ~= expected then return nil, failure("invalid_input", "capability does not match operation") end
    local subject_value, subject_err = subject(outer.subject, true)
    if not subject_value then return nil, failure("invalid_input", subject_err or "subject is invalid") end
    local operation_input = map(outer.input)
    local input_err = reject_unknown(operation_input, { query = true, user_agent = true, freshness = true, safe_search = true }, "input")
    if input_err then return nil, failure("invalid_input", input_err) end
    local raw_ua = operation_input.user_agent
    if type(raw_ua) == "string" and (raw_ua :: string):find("[%c]") then
        return nil, failure("invalid_input", "input.user_agent must not contain control characters")
    end
    local query, user_agent = trim(operation_input.query), trim(raw_ua)
    local freshness, safe_search = trim(operation_input.freshness):lower(), trim(operation_input.safe_search):lower()
    if outer.limits ~= nil and type(outer.limits) ~= "table" then
        return nil, failure("invalid_input", "limits must be an object")
    end
    local requested_limits = map(outer.limits)
    local limits_unknown = reject_unknown(requested_limits, { max_results = true, timeout_seconds = true }, "limits")
    if limits_unknown then return nil, failure("invalid_input", limits_unknown) end
    if query == "" then return nil, failure("invalid_input", "input.query is required") end
    if #query > 2000 then return nil, failure("invalid_input", "input.query is too long") end
    if user_agent == "" then return nil, failure("invalid_input", "input.user_agent is required") end
    if freshness == "" then return nil, failure("invalid_input", "input.freshness is required") end
    if safe_search == "" then return nil, failure("invalid_input", "input.safe_search is required") end
    return { operation = operation, capability = capability, case_id = case_id, idempotency_key = idempotency_key,
        subject = subject_value :: JsonMap, query = query, user_agent = user_agent, freshness = freshness,
        safe_search = safe_search, requested_limits = requested_limits,
        control_bounds = config.control_bounds :: JsonMap,
        operation_policy = config.operation_policy :: JsonMap }, nil
end

local function display_domain(row: JsonMap, uri: string): string
    local profile = map(row.profile)
    local provider_name = trim(profile.long_name)
    if provider_name ~= "" then return provider_name end
    return uri:match("^https?://([^/%?#]+)") or ""
end

local function result_artifact(row: JsonMap, query: string, operation: string, subject_value: unknown, index: number): JsonMap?
    local uri = safe_result_url(row.url)
    local title = bounded_text(row.title, 512)
    if not uri or title == "" then return nil end
    local artifact: JsonMap = {
        source_artifact_key = "brave:" .. uri,
        canonical_uri = uri,
        title = title,
        media_type = "application/vnd.kickside.brave-search-result+json",
        content = {
            query = query,
            snippet = bounded_text(row.description, 4000),
            display_domain = bounded_text(display_domain(row, uri), 512),
            provider = "brave",
            result_kind = operation == NEWS_OPERATION and "news" or "web",
        },
        subject_refs = subject_refs(subject_value),
        ordinal = index,
    }
    local published_at = bounded_text(row.page_age, 256)
    if published_at ~= "" then artifact.published_at = published_at end
    return artifact
end

local function decode_response(response: HttpResponse): (JsonMap?, string?)
    if type(response.body) == "table" then return response.body :: JsonMap, nil end
    local decoded, decode_err = json.decode(tostring(response.body or ""))
    if decode_err or type(decoded) ~= "table" then return nil, "Brave Search returned invalid JSON" end
    return decoded :: JsonMap, nil
end

function M.run(value: unknown, injected_client: Client?, injected_key: string?): (JsonMap?, error?)
    local request, request_err = normalize_request(value)
    if not request then return nil, request_err end
    local control, control_err = operation_policy.validate_bounds(request.control_bounds)
    if not control then return nil, failure("invalid_input", control_err or "control_bounds is invalid") end
    local policy, policy_err = operation_policy.validate(request.operation_policy, {
        operation_id = request.operation,
        control_bounds = control,
        limits = true,
        storage = true,
        controls = true,
        search = true,
    })
    if not policy then return nil, failure("invalid_input", policy_err or "operation_policy is invalid") end
    local selected_limits = map((policy :: JsonMap).limits)
    local selected_controls = map((policy :: JsonMap).controls)
    if type(selected_limits.max_results) ~= "number" or type(selected_limits.timeout_seconds) ~= "number" then
        return nil, failure("invalid_input", "operation_policy.limits must select max_results and timeout_seconds")
    end
    if type(selected_controls.response_body_bytes) ~= "number" then
        return nil, failure("invalid_input", "operation_policy.controls.response_body_bytes is required")
    end
    local requested = request.requested_limits
    for key, value_limit in pairs(requested) do
        local actual = key == "max_results" and selected_limits.max_results or selected_limits.timeout_seconds
        if actual ~= value_limit then
            return nil, failure("invalid_input", "input.limits must match operation_policy")
        end
    end
    local selected_search = map((policy :: JsonMap).search)
    if selected_search.freshness ~= request.freshness or selected_search.safe_search ~= request.safe_search then
        return nil, failure("invalid_input", "input freshness and safe_search must match operation_policy")
    end
    local api_key = trim(injected_key or config.get("api_key", SETTINGS_NS))
    if api_key == "" then return nil, failure("connection_not_configured", "Brave Search API key not configured") end
    local endpoint = (M.api_base():gsub("/+$", "")) .. (request.operation == NEWS_OPERATION and NEWS_PATH or WEB_PATH)
    local url = endpoint .. "?q=" .. http_client.encode_uri(request.query)
        .. "&count=" .. tostring(selected_limits.max_results)
        .. "&freshness=" .. http_client.encode_uri(request.freshness)
        .. "&safesearch=" .. http_client.encode_uri(request.safe_search)
    local client = injected_client or {
        get = function(request_url: string, options: unknown): (HttpResponse?, error?)
            local response, request_err = webscout_client.get(request_url, options)
            if request_err then
                if type(request_err) == "string" then
                    return nil, failure("provider_error", request_err :: string)
                end
                return nil, request_err
            end
            return response :: HttpResponse, nil
        end,
    }
    local redact = redaction.new(api_key)
    local response, request_err = client.get(url, {
        timeout = selected_limits.timeout_seconds,
        max_response_body = selected_controls.response_body_bytes,
        headers = { ["Accept"] = "application/json", ["X-Subscription-Token"] = api_key, ["User-Agent"] = request.user_agent },
    })
    if request_err then
        local code = errors.is(request_err, errors.RATE_LIMITED) and "rate_limited"
            or errors.is(request_err, errors.PERMISSION_DENIED) and "access_denied"
            or "provider_error"
        return nil, error_envelope.wrap(redact.failure(request_err), "Brave Search request failed", {code = code})
    end
    if not response then return nil, failure("provider_error", "Brave Search request failed: no response") end
    if response.status_code ~= 200 then
        local status = tonumber(response.status_code) or 0
        local message = "Brave Search returned status " .. tostring(response.status_code)
        local http_error = HTTP_ERRORS[response.status_code] or {kind = errors.UNAVAILABLE, code = "provider_error"}
        if status >= 500 then
            return nil, failure(http_error.code, message, http_error.kind, response.status_code)
        end
        local detail = redact.body(response.body)
        return nil, failure(http_error.code, detail ~= "" and (message .. ": " .. detail) or message,
            http_error.kind, response.status_code)
    end
    local body, decode_err = decode_response(response)
    if not body then return nil, failure("provider_error", redact.text(decode_err or "Brave Search returned invalid JSON")) end
    local rows = request.operation == NEWS_OPERATION and list(body.results) or list(map(body.web).results)
    local artifacts: JsonList = table.create(0, 0)
    for index, row in ipairs(rows) do
        if #artifacts >= selected_limits.max_results then break end
        local artifact = result_artifact(map(row), request.query, request.operation, request.subject, index)
        if artifact then artifacts[#artifacts + 1] = artifact end
    end
    if #artifacts == 0 then return nil, failure("no_attributable_results", "Brave Search returned no attributable results") end
    return {
        source_id = SOURCE_ID,
        operation = request.operation,
        artifacts = artifacts,
        receipt = {
            case_id = request.case_id,
            idempotency_key = request.idempotency_key,
            policy_receipt = operation_policy.receipt(policy :: JsonMap),
            control_receipt = operation_policy.control_receipt(control :: JsonMap),
            operation_input = { query = request.query, user_agent = request.user_agent, freshness = request.freshness, safe_search = request.safe_search },
        },
        retrieval = { transport = "brave", status = "succeeded", outcome_code = "static_content", escalatable = false },
    }, nil
end

M._test = {
    result_artifact = result_artifact,
    display_domain = display_domain,
    private_host = private_host,
    safe_result_url = safe_result_url,
}

return M
