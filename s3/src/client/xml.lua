-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Minimal, dependency-free pure-Lua XML response parser for S3 REST API
-- payloads (ListAllMyBucketsResult, ListBucketResult v2, CopyObjectResult, Error).

local M = {}

local function utf8_char(code: integer): string
    if code <= 0x7F then
        return string.char(code)
    elseif code <= 0x7FF then
        return string.char(
            0xC0 + math.floor(code / 0x40),
            0x80 + (code % 0x40)
        )
    elseif code <= 0xFFFF then
        return string.char(
            0xE0 + math.floor(code / 0x1000),
            0x80 + (math.floor(code / 0x40) % 0x40),
            0x80 + (code % 0x40)
        )
    elseif code <= 0x10FFFF then
        return string.char(
            0xF0 + math.floor(code / 0x40000),
            0x80 + (math.floor(code / 0x1000) % 0x40),
            0x80 + (math.floor(code / 0x40) % 0x40),
            0x80 + (code % 0x40)
        )
    end
    return ""
end

function M.unescape(text: string?): string
    if type(text) ~= "string" or text == "" then return "" end
    local s = text :: string
    s = s:gsub("&#x([0-9a-fA-F]+);", function(hex: string): string
        local n = tonumber(hex, 16)
        return n and utf8_char(math.floor(n)) or ""
    end)
    s = s:gsub("&#(%d+);", function(dec: string): string
        local n = tonumber(dec, 10)
        return n and utf8_char(math.floor(n)) or ""
    end)
    s = s:gsub("&lt;", "<")
    s = s:gsub("&gt;", ">")
    s = s:gsub("&quot;", "\"")
    s = s:gsub("&apos;", "'")
    s = s:gsub("&amp;", "&")
    return s
end

function M.strip_etag(etag: string?): string?
    if type(etag) ~= "string" then return nil end
    local clean = M.unescape(etag):gsub("^\"", ""):gsub("\"$", "")
    return clean ~= "" and clean or nil
end

-- Token-scans for the first element whose exact name equals `tag` (bounded by
-- '>', whitespace, or '/'). Properly distinguishes `<Prefix>` from `<PrefixMode>`
-- and returns the first occurrence whether open/close (`<Tag>val</Tag>`) or
-- self-closing (`<Tag/>`), even when another `<Tag/>` appears later.
function M.first_tag(xml_str: string, tag: string): string?
    local pos = 1
    local tag_len = #tag
    while true do
        local start_idx = xml_str:find("<" .. tag, pos, true)
        if not start_idx then return nil end
        local after_name = start_idx + 1 + tag_len
        local delim = xml_str:sub(after_name, after_name)
        if delim == ">" or delim == "/" or delim:match("%s") then
            local gt_idx = xml_str:find(">", after_name, true)
            if not gt_idx then return nil end
            -- Check if this opening token is self-closing (`.../>`).
            local inner_attrs = xml_str:sub(after_name, gt_idx - 1)
            if inner_attrs:match("/%s*$") then
                return ""
            end
            local close_token = "</" .. tag .. ">"
            local close_idx = xml_str:find(close_token, gt_idx + 1, true)
            if not close_idx then return nil end
            return M.unescape(xml_str:sub(gt_idx + 1, close_idx - 1))
        end
        pos = start_idx + 1
    end
end

function M.parse_error(xml_str: string): { code: string?, message: string?, request_id: string? }?
    if type(xml_str) ~= "string" or not xml_str:find("<Error", 1, true) then
        return nil
    end
    return {
        code = M.first_tag(xml_str, "Code"),
        message = M.first_tag(xml_str, "Message"),
        request_id = M.first_tag(xml_str, "RequestId"),
    }
end

function M.parse_list_buckets(xml_str: string): { { name: string, creation_date: string? } }
    local buckets: { { name: string, creation_date: string? } } = {}
    if type(xml_str) ~= "string" then return buckets end
    for block in xml_str:gmatch("<Bucket>(.-)</Bucket>") do
        local name = M.first_tag(block, "Name")
        if name and name ~= "" then
            buckets[#buckets + 1] = {
                name = name,
                creation_date = M.first_tag(block, "CreationDate"),
            }
        end
    end
    return buckets
end

function M.parse_list_objects_v2(xml_str: string): {
    name: string?,
    prefix: string?,
    key_count: integer,
    max_keys: integer?,
    is_truncated: boolean,
    next_continuation_token: string?,
    objects: { { key: string, size: integer, etag: string?, last_modified: string?, storage_class: string? } },
    common_prefixes: { string },
}
    local objects: { { key: string, size: integer, etag: string?, last_modified: string?, storage_class: string? } } = {}
    local common_prefixes: { string } = {}
    if type(xml_str) ~= "string" then
        return {
            key_count = 0,
            is_truncated = false,
            objects = objects,
            common_prefixes = common_prefixes,
        }
    end

    for block in xml_str:gmatch("<Contents>(.-)</Contents>") do
        local key = M.first_tag(block, "Key")
        if key and key ~= "" then
            objects[#objects + 1] = {
                key = key,
                size = math.floor(tonumber(M.first_tag(block, "Size")) or 0),
                etag = M.strip_etag(M.first_tag(block, "ETag")),
                last_modified = M.first_tag(block, "LastModified"),
                storage_class = M.first_tag(block, "StorageClass"),
            }
        end
    end

    for block in xml_str:gmatch("<CommonPrefixes>(.-)</CommonPrefixes>") do
        local p = M.first_tag(block, "Prefix")
        if p and p ~= "" then
            common_prefixes[#common_prefixes + 1] = p
        end
    end

    -- Strip child <Contents> and <CommonPrefixes> blocks before reading top-level
    -- metadata tags so a self-closing <Prefix/> never matches a child <CommonPrefixes><Prefix>.
    local top = xml_str
        :gsub("<Contents>.-</Contents>", "")
        :gsub("<CommonPrefixes>.-</CommonPrefixes>", "")

    local is_trunc = (M.first_tag(top, "IsTruncated") or ""):lower() == "true"
    local next_tok = M.first_tag(top, "NextContinuationToken")
    if next_tok == "" then next_tok = nil end

    return {
        name = M.first_tag(top, "Name"),
        prefix = M.first_tag(top, "Prefix"),
        key_count = math.floor(tonumber(M.first_tag(top, "KeyCount")) or #objects),
        max_keys = tonumber(M.first_tag(top, "MaxKeys")) and math.floor(tonumber(M.first_tag(top, "MaxKeys")) :: number) or nil,
        is_truncated = is_trunc,
        next_continuation_token = next_tok,
        objects = objects,
        common_prefixes = common_prefixes,
    }
end

function M.parse_copy_result(xml_str: string): { etag: string?, last_modified: string? }
    if type(xml_str) ~= "string" then return {} end
    return {
        etag = M.strip_etag(M.first_tag(xml_str, "ETag")),
        last_modified = M.first_tag(xml_str, "LastModified"),
    }
end

return M
