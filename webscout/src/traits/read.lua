local html = require("html")
local client = require("client")
local tool_result = require("tool_result")

local function clean_content(html_content: string, html_mod: any): (string?, any?)
    local policy, err = html_mod.sanitize.strict_policy()
    if err or not policy then
        return nil, err or "HTML sanitizer unavailable"
    end

    local clean_text = policy:sanitize(html_content)
    if type(clean_text) ~= "string" then
        return nil, "HTML sanitizer returned invalid output"
    end
    return clean_text:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", ""), nil
end

local function find_header(headers: any, target_lower: string): string
    if type(headers) ~= "table" then return "" end
    for k, v in pairs(headers :: { [any]: any }) do
        if type(k) == "string" and (k :: string):lower() == target_lower and type(v) == "string" then
            return v :: string
        end
    end
    return ""
end

-- Transport values the model no longer supplies: absent, the client applies the
-- deployment's own. A caller that owns them -- the Research Source, under its
-- operation policy -- still passes them and is still honoured.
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

-- The caller's own ceiling on the text it gets back. A long page can be larger than
-- a small model can hold, so the caller says how much it has room for. The cut never
-- lands inside a UTF-8 character, and the text says it was cut: a page that stops
-- without a word reads as a page that had nothing more to say.
local function within(content: string, max_chars: any): string
    local limit = caller_number(max_chars)
    if not limit or limit < 1 or #content <= limit then return content end
    local cut = math.floor(limit)
    while cut > 0 do
        local next_byte = content:byte(cut + 1)
        if not next_byte or next_byte < 128 or next_byte > 191 then break end
        cut = cut - 1
    end
    return content:sub(1, cut) .. "\n[Cut at max_chars: " .. tostring(#content - cut) .. " more bytes on this page]"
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

    local headers = response.headers or {}
    local content_type = find_header(headers, "content-type")
    local content_type_lower = content_type:lower()
    local content = response.body or ""
    if type(content) ~= "string" then
        return tool_result.fail(errors.INVALID, "Page response body is not text")
    end

    if content_type_lower:find("text/html", 1, true) then
        local html_mod = (deps or {}).html or html
        local cleaned, clean_err = clean_content(content, html_mod)
        if clean_err or not cleaned then
            return tool_result.fail(errors.INTERNAL, "Failed to sanitize HTML content")
        end
        content = cleaned
    elseif not (content_type_lower:find("application/json", 1, true) or content_type_lower:find("text/", 1, true)) then
        return tool_result.fail(errors.INVALID, "Unsupported content type: " .. content_type)
    end

    -- A page that yields no text is not a successful read. Handing back an empty
    -- string tells the caller the fetch went fine and leaves it with nothing,
    -- which reads as "there was nothing to contradict me". The typed Research
    -- Source already refuses this (research/source.lua, no_content); the tool
    -- was the odd one out.
    if content:match("^%s*$") then
        return tool_result.fail(errors.NOT_FOUND, "Page returned no readable text")
    end

    return within(content, args.max_chars)
end

return { handle = handle }
