-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local hash = require("hash")

type Request = {
    method: string,
    host: string,
    path: string,
    query: {[string]: string}?,
    body: string?,
    headers: {[string]: string}?,
    access_key_id: string,
    secret_access_key: string,
    region: string,
    service: string,
    amz_date: string,
}
type Signed = {headers: {[string]: string}, signature: string, signed_headers: string}

local M = {}

M.ALGORITHM = "AWS4-HMAC-SHA256"

-- RFC 3986: everything outside the unreserved set is percent-encoded with uppercase hex.
function M.encode(value: string): string
    return (value:gsub("[^A-Za-z0-9%-_.~]", function(char: string): string
        return string.format("%%%02X", char:byte())
    end))
end

function M.canonical_query(query: {[string]: string}?): string
    local pairs_list: {{string}} = {}
    for name, value in pairs(query or {}) do
        pairs_list[#pairs_list + 1] = {M.encode(name), M.encode(value)}
    end
    table.sort(pairs_list, function(a: {string}, b: {string}): boolean
        if a[1] ~= b[1] then return a[1] < b[1] end
        return a[2] < b[2]
    end)
    local parts: {string} = {}
    for _, item in ipairs(pairs_list) do parts[#parts + 1] = item[1] .. "=" .. item[2] end
    return table.concat(parts, "&")
end

-- HMAC chain over date, region, service and "aws4_request", as raw bytes.
function M.signing_key(secret: string, date: string, region: string, service: string): (string?, error?)
    local key, err = hash.hmac_sha256(date, "AWS4" .. secret, true)
    if err then return nil, err end
    for _, part in ipairs({region, service, "aws4_request"}) do
        key, err = hash.hmac_sha256(part, key, true)
        if err then return nil, err end
    end
    return key, nil
end

local function trim(value: string): string
    local collapsed = (value:match("^%s*(.-)%s*$") or ""):gsub("%s+", " ")
    return collapsed
end

-- Signs one request and returns the headers to send with it. host must be the
-- URL authority the HTTP client sends, including a non-default port, and path
-- must already be URI-encoded.
function M.sign(request: Request): (Signed?, string?)
    if not request.amz_date:match("^%d%d%d%d%d%d%d%dT%d%d%d%d%d%dZ$") then
        return nil, "amz_date must be YYYYMMDDTHHMMSSZ"
    end
    for _, field in ipairs({"method", "host", "path", "access_key_id", "secret_access_key", "region", "service"}) do
        local value = (request :: any)[field]
        if type(value) ~= "string" or value == "" then return nil, field .. " is required" end
    end
    local date = request.amz_date:sub(1, 8)

    local signed: {[string]: string} = {host = request.host, ["x-amz-date"] = request.amz_date}
    for name, value in pairs(request.headers or {}) do signed[name:lower()] = value end
    local names: {string} = {}
    for name in pairs(signed) do names[#names + 1] = name end
    table.sort(names)
    local lines: {string} = {}
    for _, name in ipairs(names) do lines[#lines + 1] = name .. ":" .. trim(signed[name]) .. "\n" end
    local signed_headers = table.concat(names, ";")

    local payload_hash, payload_err = hash.sha256(request.body or "")
    if payload_err then return nil, tostring(payload_err) end
    local canonical_request = table.concat({
        request.method:upper(), request.path, M.canonical_query(request.query),
        table.concat(lines), signed_headers, payload_hash,
    }, "\n")

    local scope = date .. "/" .. request.region .. "/" .. request.service .. "/aws4_request"
    local request_hash, request_err = hash.sha256(canonical_request)
    if request_err then return nil, tostring(request_err) end
    local string_to_sign = table.concat({M.ALGORITHM, request.amz_date, scope, request_hash}, "\n")

    local key, key_err = M.signing_key(request.secret_access_key, date, request.region, request.service)
    if key_err or not key then return nil, tostring(key_err or "Cannot derive the signing key") end
    local signature, signature_err = hash.hmac_sha256(string_to_sign, key)
    if signature_err then return nil, tostring(signature_err) end

    return {
        headers = {
            ["X-Amz-Date"] = request.amz_date,
            Authorization = M.ALGORITHM .. " Credential=" .. request.access_key_id .. "/" .. scope
                .. ", SignedHeaders=" .. signed_headers .. ", Signature=" .. signature,
        },
        signature = signature,
        signed_headers = signed_headers,
    }, nil
end

return M
