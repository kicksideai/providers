local redaction = require("credential_redaction")
local http_client = require("http_client")
local json = require("json")
local client = require("client")
local config = require("config")
local endpoints = require("endpoints")

-- Tavily web search behind the WebScout search provider protocol. The dispatcher
-- hands over the tool's arguments as they are; normalizing Tavily's answer into
-- the shared result shape is this function's job.

local SETTINGS_NS = "kickside.webscout.providers.tavily"
local ENDPOINTS_ENTRY = "kickside.webscout.providers.tavily:endpoints"
local SEARCH_PATH = "/search"
local MAX_RESULTS = 20
local MAX_QUERY_BYTES = 2000
local MAX_TIMEOUT_SECONDS = 60
local MAX_RESPONSE_BODY_BYTES = 10 * 1024 * 1024

type JsonMap = { [string]: unknown }

type SearchArgs = {
    query: string,
    num: number,
    offset: number,
    max_response_body: number?,
    timeout: number?,
    user_agent: string?,
}

type Deps = { config: any, client: any }

local M = {}

local function trim_str(value: unknown): string
    if type(value) ~= "string" then return "" end
    return ((value :: string):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function is_finite_number(v: unknown): boolean
    if type(v) ~= "number" then return false end
    local n = v :: number
    return n == n and n ~= math.huge and n ~= -math.huge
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

function M.api_base(): string
    local base = endpoints.get(ENDPOINTS_ENTRY, "api")
    return (base:gsub("/+$", ""))
end

-- error_detail reads Tavily's error body: {"detail":{"error":…}}, or for 422 a
-- list of validation failures [{msg, …}].
local function error_detail(body: unknown): string?
    if type(body) ~= "string" or body == "" then return nil end
    local data: any = json.decode(body :: string)
    if type(data) ~= "table" or type(data.detail) ~= "table" then return nil end
    local text = data.detail.error
    if type(text) ~= "string" and type(data.detail[1]) == "table" then
        text = data.detail[1].msg
    end
    if type(text) ~= "string" or text == "" then return nil end
    return text :: string
end

local function api_error(status: number, body: unknown): string
    -- Suppress raw upstream details on 5xx responses to avoid leaking internal errors.
    if status >= 500 then
        return "Search API error: " .. tostring(status)
    end
    local detail = error_detail(body)
    -- 432 is the plan's credit limit — on the free tier, the month's credits are gone.
    local message = status == 432
        and "Tavily monthly credit limit reached (432)"
        or "Search API error: " .. status
    if detail then return message .. ": " .. detail end
    return message
end

local function normalize(item: any): JsonMap?
    if type(item) ~= "table" then return nil end
    local link = trim_str(item.url)
    if link == "" or #link > 8192 or link:find("[%c%s]") or link:find("\\", 1, true) then return nil end
    -- A row without an http(s) URL and a public host is no link a person can follow.
    local authority = link:match("^https?://([^/%?#]+)")
    if not authority or authority == "" or authority:find("@", 1, true) then return nil end
    local host = authority:match("^%[(.-)%]") or authority:match("^([^:]+)") or authority
    if private_host(host) then return nil end
    local title = type(item.title) == "string" and item.title ~= "" and item.title or authority
    local snippet = type(item.content) == "string" and item.content or ""
    return {
        title = title,
        link = link,
        snippet = snippet,
        displayLink = authority,
    }
end

function M.search(args: SearchArgs, deps: Deps?): (JsonMap?, error?)
    local d: any = deps or {}
    local cfg = d.config or config
    local transport = d.client or client

    local api_key = trim_str(cfg.get("api_key", SETTINGS_NS))
    if api_key == "" then
        return nil, errors.new({kind = errors.UNAVAILABLE, message = "Tavily API key not configured", details = {code = "connection_not_configured"}})
    end
    if type(args) ~= "table" then
        return nil, errors.new({kind = errors.INVALID, message = "Search arguments are required"})
    end
    if type(args.query) ~= "string" or args.query == "" then
        return nil, errors.new({kind = errors.INVALID, message = "Query parameter is required and cannot be empty"})
    end
    if #args.query > MAX_QUERY_BYTES then
        return nil, errors.new({kind = errors.INVALID, message = "Query parameter is too long"})
    end
    if not is_finite_number(args.num) or args.num < 1 or args.num ~= math.floor(args.num) then
        return nil, errors.new({kind = errors.INVALID, message = "num must be a positive integer"})
    end
    local offset = args.offset == nil and 0 or args.offset
    if not is_finite_number(offset) or offset ~= math.floor(offset) or offset < 0 then
        return nil, errors.new({kind = errors.INVALID, message = "offset must be a non-negative integer"})
    end
    -- Tavily answers one ranked page per query and offers no continuation.
    if offset ~= 0 then
        return nil, errors.new({kind = errors.INVALID,
            message = "Tavily returns a single page of results and cannot continue from offset " .. tostring(offset)})
    end

    local headers: {[string]: string} = {
        ["Accept"] = "application/json",
        ["Content-Type"] = "application/json",
        ["Authorization"] = "Bearer " .. api_key,
    }
    if args.user_agent ~= nil then
        if type(args.user_agent) ~= "string" then
            return nil, errors.new({kind = errors.INVALID, message = "user_agent must be a string"})
        end
        local ua = args.user_agent :: string
        if ua:find("[%c]") then
            return nil, errors.new({kind = errors.INVALID, message = "user_agent must not contain control characters"})
        end
        if ua ~= "" then
            headers["User-Agent"] = ua
        end
    end

    -- basic is stated outright: it costs one credit, advanced two, and the
    -- default is Tavily's to change. Everything else stays at Tavily's defaults.
    local body = json.encode({
        query = args.query,
        max_results = math.min(args.num, MAX_RESULTS),
        search_depth = "basic",
    })

    local options: http_client.RequestOptions = { headers = headers, body = body }
    if args.max_response_body ~= nil then
        if not is_finite_number(args.max_response_body) or (args.max_response_body :: number) < 1 then
            return nil, errors.new({kind = errors.INVALID, message = "max_response_body must be a positive number"})
        end
        options.max_response_body = math.min(math.floor(args.max_response_body :: number), MAX_RESPONSE_BODY_BYTES)
    end
    if args.timeout ~= nil then
        if not is_finite_number(args.timeout) or (args.timeout :: number) <= 0 then
            return nil, errors.new({kind = errors.INVALID, message = "timeout must be a positive number"})
        end
        options.timeout = math.min(args.timeout :: number, MAX_TIMEOUT_SECONDS)
    end
    local redact = redaction.new(api_key)
    local response, err = transport.post((M.api_base():gsub("/+$", "")) .. SEARCH_PATH, options)
    if err then
        return nil, redact.wrap(err, "Search request failed")
    end
    if type(response) ~= "table" then
        return nil, errors.new({kind = errors.UNAVAILABLE, message = "Search request failed: invalid response"})
    end
    if response.status_code ~= 200 then
        return nil, errors.new({kind = errors.UNAVAILABLE, details = {status_code = response.status_code},
            message = redact.text(api_error(response.status_code, response.body))})
    end
    if type(response.body or "") ~= "string" then
        return nil, errors.new({kind = errors.UNAVAILABLE, message = "Search response body is not text"})
    end

    local data, decode_err = json.decode(response.body or "")
    if not data then
        return nil, redact.wrap(decode_err or "invalid JSON", "Failed to parse search results")
    end

    local results = {}
    local items: any = data.results
    for _, item in ipairs(type(items) == "table" and items or {}) do
        local result = normalize(item)
        if result then table.insert(results, result) end
    end

    -- Tavily reports no corpus-wide estimate, so the count returned is all this
    -- provider can honestly say.
    return {
        query = args.query,
        total_results = #results,
        results = results,
        count = #results,
        has_more = false,
    }
end

return M
