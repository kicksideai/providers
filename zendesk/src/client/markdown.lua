-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Converts Zendesk Help Center HTML articles to clean Markdown for KB10
-- ingestion and agent reading. Strips <script>, <style>, and literal \1 bytes,
-- enforces exact tag-name boundaries (Lua 5.1 compatible, no %f frontier) so
-- <blockquote>/<button>/<img>/<iframe>/<input> never match <b>/<i>, restricts
-- hyperlink schemes to safe allowlisted prefixes, and encodes valid Unicode
-- numeric entities as UTF-8.

local M = {}

local NAMED_ENTITIES: { [string]: string } = {
    amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " ",
    rsquo = "’", lsquo = "‘", rdquo = "”", ldquo = "“", mdash = "—", ndash = "–",
    hellip = "…", bull = "•", middot = "·", copy = "©", reg = "®", trade = "™",
}

local function trim(s: string): string
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function utf8_encode(code: integer): string
    if code < 0 or code > 0x10FFFF or (code >= 0xD800 and code <= 0xDFFF) then
        return ""
    end
    if code == 9 or code == 10 or code == 13 then
        return " "
    end
    if code < 32 then
        return ""
    end
    if code < 0x80 then
        return string.char(code)
    end
    if code < 0x800 then
        return string.char(
            0xC0 + math.floor(code / 0x40),
            0x80 + (code % 0x40)
        )
    end
    if code < 0x10000 then
        return string.char(
            0xE0 + math.floor(code / 0x1000),
            0x80 + (math.floor(code / 0x40) % 0x40),
            0x80 + (code % 0x40)
        )
    end
    return string.char(
        0xF0 + math.floor(code / 0x40000),
        0x80 + (math.floor(code / 0x1000) % 0x40),
        0x80 + (math.floor(code / 0x40) % 0x40),
        0x80 + (code % 0x40)
    )
end

local function decode_entities(s: string): string
    return (s:gsub("&(#?[xX]?)(%w+);", function(prefix: string, name: string): string?
        if prefix == "#" then
            local code = tonumber(name)
            if code and code == math.floor(code) then
                return utf8_encode(math.floor(code))
            end
            return ""
        end
        if prefix == "#x" or prefix == "#X" then
            local code = tonumber(name, 16)
            if code and code == math.floor(code) then
                return utf8_encode(math.floor(code))
            end
            return ""
        end
        if prefix == "" then
            return NAMED_ENTITIES[name:lower()]
        end
        return nil
    end))
end

local function extract_attr(attrs: string, wanted: string): string?
    for name, _quote, value in attrs:gmatch('([%w:%-_]+)%s*=%s*(["\'])(.-)%2') do
        if name:lower() == wanted then
            return decode_entities(value)
        end
    end
    return nil
end

local function is_safe_href(raw: string?): string?
    if type(raw) ~= "string" then return nil end
    local clean = trim((raw :: string):gsub("%c", ""))
    if clean == "" then return nil end
    -- Reject whitespace, parentheses, brackets, angle brackets, quotes, and
    -- backslashes so untrusted URLs cannot escape CommonMark [label](url) syntax.
    if clean:find("[%s%(%)%[%]<>\"'`\\]") then
        return nil
    end
    local lower = clean:lower()
    if lower:match("^https://") or lower:match("^http://") or lower:match("^mailto:") then
        return clean
    end
    if clean:sub(1, 1) == "#" then
        return clean
    end
    if clean:sub(1, 1) == "/" and clean:sub(1, 2) ~= "//" then
        return clean
    end
    return nil
end

-- Exact tag-name boundary matching for paired HTML tags: matches <tag> or
-- <tag attrs...> ... </tag> without ever matching longer tag names sharing the
-- same prefix (e.g. <b> never matches <blockquote>/<button>; <i> never matches
-- <img>/<iframe>/<input>).
local function replace_paired(s: string, tag_pat: string, repl: (string, string) -> string): string
    local out = s:gsub("<" .. tag_pat .. "(%s[^>]-)>(.-)</" .. tag_pat .. "%s*>", function(attrs: string, inner: string): string
        return repl(attrs, inner)
    end)
    out = out:gsub("<" .. tag_pat .. ">(.-)</" .. tag_pat .. "%s*>", function(inner: string): string
        return repl("", inner)
    end)
    return out
end

local function replace_open(s: string, tag_pat: string, repl: string): string
    local out = s:gsub("<" .. tag_pat .. "%s[^>]-/?>", repl)
    out = out:gsub("<" .. tag_pat .. "/?>", repl)
    return out
end

function M.from_html(raw: any): string
    if type(raw) ~= "string" or raw == "" then return "" end
    -- Strip literal \1 control bytes before using \1<idx>\1 stash placeholders.
    local s = (raw :: string):gsub("\1", "")

    -- Remove script, style, and HTML comment blocks before structural conversion.
    s = replace_paired(s, "[Ss][Cc][Rr][Ii][Pp][Tt]", function() return "" end)
    s = replace_paired(s, "[Ss][Tt][Yy][Ll][Ee]", function() return "" end)
    s = s:gsub("<!--.-%-%->", "")

    -- Stash single-pass decoded blocks so the final decode_entities pass never
    -- double-decodes entities inside <pre>, <code>, <a>, <h1>..<h6>, or <blockquote>.
    local verbatim: { string } = {}
    local function expand_placeholders(text: string): string
        return (text:gsub("\1(%d+)\1", function(idx: string): string
            return verbatim[tonumber(idx) :: integer] or ""
        end))
    end
    local function stash(text: string): string
        verbatim[#verbatim + 1] = expand_placeholders(text)
        return "\1" .. tostring(#verbatim) .. "\1"
    end
    local function escape_md_label(label: string): string
        return (label:gsub("\\", "\\\\"):gsub("%[", "\\["):gsub("%]", "\\]"))
    end

    s = replace_paired(s, "[Pp][Rr][Ee]", function(_attrs: string, inner: string): string
        local clean = inner:gsub("<[^>]+>", "")
        clean = trim(decode_entities(clean))
        return "\n\n" .. stash("```\n" .. clean .. "\n```") .. "\n\n"
    end)

    -- Convert inline code (stashed for single-pass entity decoding).
    s = replace_paired(s, "[Cc][Oo][Dd][Ee]", function(_attrs: string, inner: string): string
        local clean = trim(decode_entities(inner:gsub("<[^>]+>", "")))
        return stash("`" .. clean .. "`")
    end)

    -- Convert hyperlinks with strict safe-scheme allowlist (https, http, mailto, /, #).
    -- Escape brackets in labels and stash formatted links verbatim so neither
    -- label brackets nor double-decoded entities can break [label](url) syntax.
    s = replace_paired(s, "[Aa]", function(attrs: string, inner: string): string
        local label = expand_placeholders(trim(decode_entities(inner:gsub("<[^>]+>", ""))))
        local safe = is_safe_href(extract_attr(attrs, "href"))
        if safe then
            local display = label ~= "" and escape_md_label(label) or safe
            return stash("[" .. display .. "](" .. safe .. ")")
        end
        return label ~= "" and stash(label) or ""
    end)

    -- Headings h1..h6 (stashed for single-pass entity decoding).
    for level = 1, 6 do
        local hashes = string.rep("#", level)
        s = replace_paired(s, "[Hh]" .. tostring(level), function(_attrs: string, inner: string): string
            local heading = trim(decode_entities(inner:gsub("<[^>]+>", "")))
            if heading == "" then return "" end
            return "\n\n" .. stash(hashes .. " " .. heading) .. "\n\n"
        end)
    end

    -- Blockquotes (processed before inline tags and stashed for single-pass entity decoding).
    s = replace_paired(s, "[Bb][Ll][Oo][Cc][Kk][Qq][Uu][Oo][Tt][Ee]", function(_attrs: string, inner: string): string
        local spaced = replace_open(inner, "[Bb][Rr]", "\n")
        spaced = spaced:gsub("</[Pp]%s*>", "\n")
        spaced = replace_open(spaced, "[Pp]", "\n")
        local body = trim(decode_entities(spaced:gsub("<[^>]+>", ""))):gsub("\n+", "\n> ")
        return "\n\n" .. stash("> " .. body) .. "\n\n"
    end)

    -- Bold / Italic with exact tag-name boundaries.
    s = replace_paired(s, "[Ss][Tt][Rr][Oo][Nn][Gg]", function(_attrs: string, inner: string): string return "**" .. inner .. "**" end)
    s = replace_paired(s, "[Bb]", function(_attrs: string, inner: string): string return "**" .. inner .. "**" end)
    s = replace_paired(s, "[Ee][Mm]", function(_attrs: string, inner: string): string return "_" .. inner .. "_" end)
    s = replace_paired(s, "[Ii]", function(_attrs: string, inner: string): string return "_" .. inner .. "_" end)

    -- Lists and block breaks.
    s = replace_open(s, "[Ll][Ii]", "\n- ")
    s = s:gsub("</[Ll][Ii]%s*>", "")
    s = replace_open(s, "[UuOo][Ll]", "\n\n")
    s = s:gsub("</[UuOo][Ll]%s*>", "\n\n")
    s = replace_open(s, "[Hh][Rr]", "\n\n---\n\n")
    s = replace_open(s, "[Bb][Rr]", "\n")
    s = s:gsub("</[Pp]%s*>", "\n\n")
    s = replace_open(s, "[Pp]", "\n\n")
    s = s:gsub("</[Dd][Ii][Vv]%s*>", "\n\n")
    s = replace_open(s, "[Dd][Ii][Vv]", "\n")
    s = s:gsub("</[Tt][Rr]%s*>", "\n")
    s = replace_open(s, "[Tt][DdHh]", " | ")

    -- Strip any remaining HTML tags and decode entities.
    s = s:gsub("<[^>]+>", "")
    s = decode_entities(s)

    -- Normalize whitespace.
    s = s:gsub("\r\n", "\n"):gsub("\r", "\n")
    s = s:gsub("[ \t]+\n", "\n")
    s = s:gsub("\n[ \t]+", "\n")
    s = s:gsub("\n\n\n+", "\n\n")
    s = trim(s)

    -- Restore stashed code blocks.
    s = s:gsub("\1(%d+)\1", function(idx: string): string
        return verbatim[tonumber(idx) :: integer] or ""
    end)

    return s
end

return M
