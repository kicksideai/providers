-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Markdown / Tiptap URI and raw-HTML allowlist sanitizer shared by the server
-- document write path and live settle boundary. Enforces strict protocol
-- allowlists (after HTML-entity & control-char decoding) and strips all raw
-- HTML tags outside fenced/inline code except bare <br>/<hr> and safe
-- <http(s)/mailto> autolinks, preventing nested-tag, event-handler, and
-- dangerous-element XSS payloads from entering stored or exported documents.

local trim = require("text_trim").trim

local M = {}

local ALLOWED_LINK_SCHEMES: { [string]: boolean } = {
    http = true,
    https = true,
    mailto = true,
}

local DROP_BODY_TAGS: { [string]: boolean } = {
    script = true,
    style = true,
    iframe = true,
    object = true,
    embed = true,
    svg = true,
    math = true,
    template = true,
    textarea = true,
    title = true,
    noscript = true,
}

local NAMED_ENTITIES: { [string]: string } = {
    colon = ":",
    tab = "\t",
    newline = "\n",
    sol = "/",
    bsol = "\\",
    amp = "&",
    lt = "<",
    gt = ">",
    quot = '"',
    apos = "'",
}

local function decode_html_entities(raw: string): string
    local decoded = raw:gsub("&#[xX](%x+);?", function(hex)
        local n = tonumber(hex, 16)
        if n and n >= 0 and n <= 127 then return string.char(n) end
        return ""
    end)
    decoded = decoded:gsub("&#(%d+);?", function(dec)
        local n = tonumber(dec, 10)
        if n and n >= 0 and n <= 127 then return string.char(n) end
        return ""
    end)
    decoded = decoded:gsub("&([%a]+);", function(name)
        local rep = NAMED_ENTITIES[name:lower()]
        return rep or ("&" .. name .. ";")
    end)
    return decoded
end

local function extract_scheme(raw: string): string?
    local decoded = decode_html_entities(raw)
    local cleaned = decoded:gsub("[%c%s]+", "")
    local scheme = cleaned:match("^([%a][%w%+%-%.]*):")
    return scheme and scheme:lower() or nil
end

local function normalize_url_target(raw: string): string
    local s = trim(raw)
    if s:sub(1, 1) == "<" and s:sub(-1) == ">" then
        s = trim(s:sub(2, -2))
    end
    return s
end

local function is_protocol_relative_or_backslash(raw: string): boolean
    local decoded = decode_html_entities(raw):gsub("[%c%s]+", "")
    if decoded:sub(1, 2) == "//" or decoded:sub(1, 2) == "/\\" or decoded:sub(1, 1) == "\\" then
        return true
    end
    return false
end

-- Check whether a link href is safe (relative path/anchor OR http/https/mailto).
function M.is_safe_link_url(url: any): boolean
    if type(url) ~= "string" then return false end
    local s = normalize_url_target(url)
    if s == "" then return false end
    if is_protocol_relative_or_backslash(s) then return false end
    local scheme = extract_scheme(s)
    if not scheme then return true end
    return ALLOWED_LINK_SCHEMES[scheme] == true
end

-- Check whether an image src is safe: same-origin KickSide uploads/kb10 path,
-- relative asset path, or explicit https:// URL. Rejects javascript:, vbscript:,
-- data:image/svg+xml, data:text/html, and protocol-relative URLs.
function M.is_safe_image_url(url: any): boolean
    if type(url) ~= "string" then return false end
    local s = normalize_url_target(url)
    if s == "" then return false end
    if is_protocol_relative_or_backslash(s) then return false end
    local scheme = extract_scheme(s)
    if not scheme then return true end
    return scheme == "https"
end

local function is_safe_autolink(inner: string): boolean
    if inner == "" or inner:find("[%s\"'<>]") then return false end
    local scheme = extract_scheme(inner)
    if not scheme or not ALLOWED_LINK_SCHEMES[scheme] then return false end
    return M.is_safe_link_url(inner)
end

local function is_safe_void_tag(inner: string): boolean
    local lowered = trim(inner):lower()
    return lowered == "br" or lowered == "br/" or lowered == "br /"
        or lowered == "hr" or lowered == "hr/" or lowered == "hr /"
end

-- Find closing '>' of an HTML tag starting at index `start` (pointing at '<'),
-- respecting quoted attribute values so '>' inside quotes cannot end the tag early.
local function find_tag_end(text: string, start: integer): integer?
    local len = #text
    local quote = ""
    local i = start + 1
    while i <= len do
        local ch = text:sub(i, i)
        if quote ~= "" then
            if ch == quote then quote = "" end
        else
            if ch == '"' or ch == "'" then
                quote = ch
            elseif ch == ">" then
                return i
            elseif ch == "<" then
                -- Nested '<' before closing '>' signals malformed/nested tag reconstruction.
                return nil
            end
        end
        i = i + 1
    end
    return nil
end

-- Allowlist raw-HTML tokenizer over a non-code segment. Strips comments,
-- drop-body blocks (<script>, <svg>, <iframe>, <style>, etc.), and all
-- non-allowlisted HTML tags while keeping prose math ('a < b'), bare <br>/<hr>,
-- and safe <http(s)/mailto> autolinks intact.
local function strip_raw_html_once(segment: string): string
    local out: { string } = {}
    local len = #segment
    local i = 1
    while i <= len do
        local lt = segment:find("<", i, true)
        if not lt then
            out[#out + 1] = segment:sub(i)
            break
        end
        if lt > i then
            out[#out + 1] = segment:sub(i, lt - 1)
        end

        local next_ch = segment:sub(lt + 1, lt + 1)
        -- Preserve prose comparisons like "a < 5" or "x <= y".
        if next_ch == "" or not next_ch:match("^[%a/!?]$") then
            out[#out + 1] = "<"
            i = lt + 1
        elseif segment:sub(lt, lt + 3) == "<!--" then
            local close = segment:find("-->", lt + 4, true)
            i = close and (close + 3) or (len + 1)
        elseif next_ch == "!" or next_ch == "?" then
            local close = segment:find(">", lt + 2, true)
            i = close and (close + 1) or (len + 1)
        else
            local gt = find_tag_end(segment, lt)
            if not gt then
                -- Unclosed or nested '<tag' cannot safely pass as raw HTML.
                out[#out + 1] = "&lt;"
                i = lt + 1
            else
                local inner = segment:sub(lt + 1, gt - 1)
                if is_safe_autolink(inner) or is_safe_void_tag(inner) then
                    out[#out + 1] = segment:sub(lt, gt)
                    i = gt + 1
                else
                    local is_closing = inner:sub(1, 1) == "/"
                    local tag_name = (is_closing and inner:sub(2) or inner):match("^%s*([%a][%w%-:]*)")
                    local lowered = tag_name and tag_name:lower() or ""
                    local self_closing = inner:match("/%s*$") ~= nil
                    if not is_closing and not self_closing and DROP_BODY_TAGS[lowered] then
                        -- Skip body until matching closing tag (case-insensitive) or end of segment.
                        local search_pos = gt + 1
                        local matched_end: integer? = nil
                        while search_pos <= len do
                            local close_lt = segment:find("</", search_pos, true)
                            if not close_lt then break end
                            local close_gt = segment:find(">", close_lt + 2, true)
                            if not close_gt then break end
                            local close_name = trim(segment:sub(close_lt + 2, close_gt - 1)):lower()
                            if close_name == lowered then
                                matched_end = close_gt + 1
                                break
                            end
                            search_pos = close_lt + 2
                        end
                        i = matched_end or (len + 1)
                    else
                        -- Strip non-allowlisted open/close tag, preserving safe inner prose.
                        i = gt + 1
                    end
                end
            end
        end
    end
    return table.concat(out)
end

local function sanitize_html_segment(segment: string): string
    local cur = segment
    for _ = 1, 6 do
        local next_s = strip_raw_html_once(cur)
        if next_s == cur then break end
        cur = next_s
    end
    return cur
end

local function sanitize_markdown_links(segment: string): string
    -- Neutralize unsafe image targets ![alt](url)
    local clean = segment:gsub("(!%[[^%]]*%]%()([^%)]+)(%))", function(prefix, target, suffix)
        local url = trim(target:match("^([^%s]+)") or target)
        if M.is_safe_image_url(url) then return prefix .. target .. suffix end
        return prefix .. suffix
    end)
    -- Neutralize unsafe link targets [label](url)
    clean = clean:gsub("(%[[^%]]*%]%()([^%)]+)(%))", function(prefix, target, suffix)
        local url = trim(target:match("^([^%s]+)") or target)
        if M.is_safe_link_url(url) then return prefix .. target .. suffix end
        return prefix .. "#" .. suffix
    end)
    return clean
end

-- Sanitize a single non-fenced text block while keeping inline `code` spans verbatim.
local function sanitize_inline_block(block: string): string
    local out: { string } = {}
    local len = #block
    local i = 1
    while i <= len do
        local tick = block:find("`", i, true)
        if not tick then
            local tail = sanitize_markdown_links(block:sub(i))
            out[#out + 1] = sanitize_html_segment(tail)
            break
        end
        if tick > i then
            local plain = sanitize_markdown_links(block:sub(i, tick - 1))
            out[#out + 1] = sanitize_html_segment(plain)
        end
        -- Count opening backtick fence length for CommonMark inline code spans.
        local run_end = tick
        while run_end <= len and block:sub(run_end, run_end) == "`" do
            run_end = run_end + 1
        end
        local ticks = block:sub(tick, run_end - 1)
        local close = block:find(ticks, run_end, true)
        if close then
            out[#out + 1] = block:sub(tick, close + #ticks - 1)
            i = close + #ticks
        else
            out[#out + 1] = ticks
            i = run_end
        end
    end
    return table.concat(out)
end

-- Neutralize unsafe Markdown link/image URIs and strip all non-allowlisted raw
-- HTML tags outside code fences and inline code spans.
function M.sanitize_markdown(md: string): string
    if type(md) ~= "string" or md == "" then return "" end
    local normalized = md:gsub("\r\n", "\n"):gsub("\r", "\n")
    local out: { string } = {}
    local plain_lines: { string } = {}
    local fenced = false
    local fence_char = ""

    local function flush_plain()
        if #plain_lines == 0 then return end
        local joined = table.concat(plain_lines, "\n")
        plain_lines = {}
        out[#out + 1] = sanitize_inline_block(joined)
    end

    for line in (normalized .. "\n"):gmatch("(.-)\n") do
        local fence = line:match("^%s*(```+)") or line:match("^%s*(~~~+)")
        if fence then
            local ch = fence:sub(1, 1)
            if not fenced then
                flush_plain()
                fenced = true
                fence_char = ch
                out[#out + 1] = line
            elseif ch == fence_char then
                fenced = false
                fence_char = ""
                out[#out + 1] = line
            else
                out[#out + 1] = line
            end
        elseif fenced then
            out[#out + 1] = line
        else
            plain_lines[#plain_lines + 1] = line
        end
    end
    flush_plain()
    return table.concat(out, "\n")
end

return M
