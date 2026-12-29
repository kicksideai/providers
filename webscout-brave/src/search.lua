local redaction = require("credential_redaction")
local http_client = require("http_client")
local json = require("json")
local client = require("client")
local config = require("config")
local endpoints = require("endpoints")

-- Brave web search behind the WebScout search provider protocol. The dispatcher
-- hands over the tool's arguments as they are; normalizing Brave's answer into
-- the shared result shape is this function's job, which is why the dispatcher
-- never branches on who answered.

local SETTINGS_NS = "kickside.webscout.providers.brave"
local ENDPOINTS_ENTRY = "kickside.webscout.providers.brave:endpoints"
local SEARCH_PATH = "/res/v1/web/search"
-- Brave's highest page offset and per-page result ceiling.
local MAX_PAGE = 9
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

local function safe_result_url(value: unknown): string?
    local url = trim_str(value)
    if url == "" or #url > 8192 or url:find("[%c%s]") or url:find("\\", 1, true) then return nil end
    if not url:match("^https?://") then return nil end
    local authority = url:match("^https?://([^/%?#]+)")
    if not authority or authority == "" or authority:find("@", 1, true) then return nil end
    local host = authority:match("^%[(.-)%]") or authority:match("^([^:]+)") or authority
    if private_host(host) then return nil end
    return url
end

function M.api_base(): string
    local base = endpoints.get(ENDPOINTS_ENTRY, "api")
    return (base:gsub("/+$", ""))
end

-- display_domain falls back to the host in the URL, because Brave only carries
-- a profile name for results it recognizes.
local function display_domain(item: any): string?
    local profile: any = item.profile
    if type(profile) == "table" and type(profile.long_name) == "string" then
        return profile.long_name :: string
    end
    return (item.link :: string):match("^https?://([^/%?#]+)")
end

function M.search(args: SearchArgs, deps: Deps?): (JsonMap?, error?)
    local d: any = deps or {}
    local cfg = d.config or config
    local transport = d.client or client

    local api_key = trim_str(cfg.get("api_key", SETTINGS_NS))
    if api_key == "" then
        return nil, errors.new({kind = errors.UNAVAILABLE, message = "Brave Search API key not configured", details = {code = "connection_not_configured"}})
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
    if not is_finite_number(offset) or offset < 0 or offset ~= math.floor(offset) then
        return nil, errors.new({kind = errors.INVALID, message = "offset must be a non-negative integer"})
    end

    -- Brave pages in whole pages: its offset counts pages of `count` results. The
    -- page size is the largest count up to min(num, MAX_RESULTS) that the result
    -- offset is a whole number of pages of, so the page starts exactly at the
    -- requested result.
    local count = math.min(args.num, MAX_RESULTS)
    while count > 1 and offset % count ~= 0 do count = count - 1 end
    local page = math.floor(offset / count)
    if page > MAX_PAGE then
        return { query = args.query, total_results = 0, results = {}, count = 0, has_more = false }
    end
    local url = (M.api_base():gsub("/+$", "")) .. SEARCH_PATH ..
        "?q=" .. http_client.encode_uri(args.query) ..
        "&count=" .. tostring(count) ..
        "&offset=" .. tostring(page)

    -- Brave's own two headers always travel; the User-Agent only when a caller
    -- owns it, otherwise the client supplies the deployment's.
    local headers: {[string]: string} = {
        ["Accept"] = "application/json",
        ["X-Subscription-Token"] = api_key,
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

    -- Named with the transport's own option type, and the two transport values
    -- are SET only when the caller owns them, clamped to safe ceilings.
    local options: http_client.RequestOptions = { headers = headers }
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
    local response, err = transport.get(url, options)
    if err then
        return nil, redact.wrap(err, "Search request failed")
    end
    if type(response) ~= "table" then
        return nil, errors.new({kind = errors.UNAVAILABLE, message = "Search request failed: invalid response"})
    end
    if response.status_code ~= 200 then
        local status = tonumber(response.status_code) or 0
        local message = "Search API error: " .. tostring(response.status_code)
        if status >= 500 then
            return nil, errors.new({kind = errors.UNAVAILABLE, details = {status_code = response.status_code}, message = message})
        end
        local detail = redact.body(response.body)
        return nil, errors.new({kind = errors.UNAVAILABLE, details = {status_code = response.status_code},
            message = detail ~= "" and (message .. ": " .. detail) or message})
    end
    if type(response.body or "") ~= "string" then
        return nil, errors.new({kind = errors.UNAVAILABLE, message = "Search response body is not text"})
    end

    local data, decode_err = json.decode(response.body or "")
    if not data then
        return nil, redact.wrap(decode_err or "invalid JSON", "Failed to parse search results")
    end

    local results = {}
    local web: any = data.web
    for _, item in ipairs(type(web) == "table" and web.results or {}) do
        local link = safe_result_url(type(item) == "table" and item.url or nil)
        if link then
            table.insert(results, {
                title = item.title,
                link = link,
                snippet = item.description,
                displayLink = display_domain({ profile = item.profile, link = link }),
            })
        end
    end

    -- Brave reports no corpus-wide estimate the way Google does, so the count
    -- returned is all this provider can honestly say.
    local query_info: any = type(data.query) == "table" and data.query or {}
    return {
        query = args.query,
        total_results = #results,
        results = results,
        count = #results,
        has_more = query_info.more_results_available == true and page < MAX_PAGE,
    }
end

return M
