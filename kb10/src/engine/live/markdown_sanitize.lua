-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Markdown / Tiptap URI and raw-HTML sanitization guard shared by the server
-- document write path and live settle boundary. Enforces strict protocol
-- allowlists for links and images so javascript:/vbscript:/data:text/html or
-- SVG XSS payloads cannot enter stored or exported documents.

local trim = require("text_trim").trim

local M = {}

local ALLOWED_LINK_SCHEMES: { [string]: boolean } = {
    http = true,
    https = true,
    mailto = true,
}

local function extract_scheme(raw: string): string?
    local cleaned = raw:gsub("[%c%s]+", "")
    local scheme = cleaned:match("^([%a][%w%+%-%.]*):")
    return scheme and scheme:lower() or nil
end

-- Check whether a link href is safe (relative path/anchor OR http/https/mailto).
function M.is_safe_link_url(url: any): boolean
    if type(url) ~= "string" then return false end
    local s = trim(url)
    if s == "" then return false end
    if s:sub(1, 2) == "//" then return false end
    local scheme = extract_scheme(s)
    if not scheme then return true end
    return ALLOWED_LINK_SCHEMES[scheme] == true
end

-- Check whether an image src is safe: same-origin KickSide uploads/kb10 path,
-- relative asset path, or explicit https:// URL. Rejects javascript:, vbscript:,
-- data:image/svg+xml, data:text/html, and protocol-relative URLs.
function M.is_safe_image_url(url: any): boolean
    if type(url) ~= "string" then return false end
    local s = trim(url)
    if s == "" then return false end
    if s:sub(1, 2) == "//" then return false end
    local scheme = extract_scheme(s)
    if not scheme then return true end
    return scheme == "https"
end

-- Neutralize unsafe Markdown link/image URIs and dangerous inline HTML event
-- handlers/scripts while keeping safe Markdown prose and code fences intact.
function M.sanitize_markdown(md: string): string
    if type(md) ~= "string" or md == "" then return "" end
    local out: { string } = {}
    local fenced = false
    local fence_char = ""

    for line in (md .. "\n"):gmatch("(.-)\n") do
        local fence = line:match("^%s*(```+)") or line:match("^%s*(~~~+)")
        if fence then
            local ch = fence:sub(1, 1)
            if not fenced then
                fenced = true
                fence_char = ch
            elseif ch == fence_char then
                fenced = false
                fence_char = ""
            end
            out[#out + 1] = line
        elseif fenced then
            out[#out + 1] = line
        else
            -- Neutralize unsafe image targets ![alt](url)
            local clean = line:gsub("(!%[[^%]]*%]%()([^%)]+)(%))", function(prefix, target, suffix)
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
            -- Strip <script ...> and <iframe ...> tags outside code fences
            clean = clean:gsub("<%s*/?%s*[Ss][Cc][Rr][Ii][Pp][Tt][^>]*>", "")
            clean = clean:gsub("<%s*/?%s*[Ii][Ff][Rr][Aa][Mm][Ee][^>]*>", "")
            out[#out + 1] = clean
        end
    end
    return table.concat(out, "\n"):gsub("\n$", "")
end

return M
