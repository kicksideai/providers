local text = require("text")
local client = require("client")
local tool_result = require("tool_result")

local function trim(value: any): string
    if type(value) ~= "string" then return "" end
    return (value:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function extract_links(html_content: string, base_url: string?, absolute_only: boolean): { string }
    local links: { string } = {}
    local seen: { [string]: boolean } = {}

    local patterns = {
        '(?i)<a[^>]+href="([^"]+)"',
        "(?i)<a[^>]+href='([^']+)'",
        '(?i)<(?:img|script|link)[^>]+(?:src|href)="([^"]+)"',
        "(?i)<(?:img|script|link)[^>]+(?:src|href)='([^']+)'",
    }

    local function process_matches(matches: any)
        if type(matches) ~= "table" then return end
        for _, match in ipairs(matches :: { any }) do
            if type(match) == "table" and #match >= 2 then
                local url = trim(match[2])
                if url == "" or url:sub(1, 1) == "#" then
                    goto continue
                end

                local scheme = url:match("^([A-Za-z][A-Za-z0-9%+%.%-]*):")
                if scheme then
                    local lscheme = (scheme :: string):lower()
                    if lscheme ~= "http" and lscheme ~= "https" then
                        goto continue
                    end
                    local rest = url:sub(#(scheme :: string) + 2)
                    if rest:sub(1, 2) ~= "//" then
                        goto continue
                    end
                    url = lscheme .. ":" .. rest
                elseif url:sub(1, 2) == "//" then
                    url = "https:" .. url
                elseif absolute_only then
                    if not base_url then
                        goto continue
                    end
                    if url:sub(1, 1) == "/" then
                        url = (base_url :: string) .. url
                    else
                        url = (base_url :: string) .. "/" .. url
                    end
                end

                if absolute_only and not url:match("^https?://") then
                    goto continue
                end

                if not seen[url] then
                    seen[url] = true
                    table.insert(links, url)
                end

                ::continue::
            end
        end
    end

    for _, pattern in ipairs(patterns) do
        local compiled, _ = text.regexp.compile(pattern)
        if compiled then
            process_matches(compiled:find_all_string_submatch(html_content))
        end
    end

    return links
end

local function get_base_url(url: string): string?
    local domain_regex, _ = text.regexp.compile("(?i)^(https?://[^/]+)")
    if domain_regex then
        local matches = domain_regex:find_string_submatch(url)
        if matches and #matches >= 2 then
            local raw = tostring(matches[2])
            return (raw:gsub("^[Hh][Tt][Tt][Pp]([Ss]?)://", function(s: string): string
                return "http" .. s:lower() .. "://"
            end))
        end
    end
    return nil
end

-- Links per page when the caller names no limit; the page ends with next_cursor
-- when more links follow.
local DEFAULT_LIMIT = 200

-- See read.lua: transport values the model no longer supplies, still honoured
-- from a caller that owns them.
local function caller_user_agent(args: any): {[string]: string}?
    if type(args.user_agent) == "string" and args.user_agent ~= "" then
        return { ["User-Agent"] = args.user_agent }
    end
    return nil
end

local function caller_number(value: any): number?
    if type(value) == "number" then return value :: number end
    return nil
end

local function handle(args: any, deps: any?)
    args = args or {}
    local transport_client = (deps or {}).client or client

    if not args.url or args.url == "" then
        return tool_result.fail(errors.INVALID, "URL parameter is required")
    end
    if type(args.url) ~= "string" then
        return tool_result.fail(errors.INVALID, "URL parameter must be a string")
    end

    local absolute_only = args.absolute_only
    if type(absolute_only) ~= "boolean" then absolute_only = true end
    local limit = args.limit
    if limit == nil then limit = DEFAULT_LIMIT end
    if type(limit) ~= "number" or not (limit >= 1 and limit < math.huge) or limit ~= math.floor(limit) then
        return tool_result.fail(errors.INVALID, "limit must be a positive integer")
    end
    local offset = 0
    if args.cursor ~= nil then
        local parsed = type(args.cursor) == "string" and tonumber(args.cursor) or nil
        if not parsed or parsed ~= parsed or parsed < 0 or parsed == math.huge or parsed ~= math.floor(parsed) then
            return tool_result.fail(errors.INVALID, "cursor must be a next_cursor value from a previous FetchAllLinks result")
        end
        offset = parsed :: number
    end

    local response, err = transport_client.get(args.url, {
        timeout = caller_number(args.timeout),
        max_response_body = caller_number(args.max_response_body),
        headers = caller_user_agent(args),
    })
    if err then
        if type(err) == "userdata" then return nil, errors.wrap(err, "Failed to fetch page") end
        return tool_result.fail(errors.UNAVAILABLE, "Failed to fetch page: " .. tostring(err))
    end
    if type(response) ~= "table" then
        return tool_result.fail(errors.INTERNAL, "Failed to fetch page: invalid response")
    end

    if response.status_code ~= 200 then
        return client.response_error(response, "Page returned status " .. tostring(response.status_code))
    end

    if type(response.body or "") ~= "string" then
        return tool_result.fail(errors.INVALID, "Page response body is not text")
    end
    local base_url = get_base_url(args.url)
    local links = extract_links(response.body or "", base_url, absolute_only)
    local page = {}
    for index = offset + 1, math.min(offset + limit, #links) do page[#page + 1] = links[index] end

    return {
        url = args.url,
        base_url = base_url,
        total_links = #links,
        absolute_only = absolute_only,
        links = page,
        next_cursor = offset + limit < #links and tostring(offset + limit) or nil,
    }
end

return { handle = handle }
