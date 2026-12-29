-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pure-Lua AWS Signature Version 4 (AWS4-HMAC-SHA256) request signer and
-- query-string presigned URL generator for S3-compatible object storage
-- (Cloudflare R2, AWS S3, MinIO, Backblaze B2, DigitalOcean Spaces, Wasabi).

local hash = require("hash")

type SignRequest = {
    method: string,
    host: string,
    path: string,
    query: { [string]: string }?,
    body: string?,
    payload_hash: string?,
    headers: { [string]: string }?,
    access_key_id: string,
    secret_access_key: string,
    session_token: string?,
    region: string,
    service: string,
    amz_date: string,
    include_content_sha256: boolean?,
}

type SignedRequest = {
    headers: { [string]: string },
    signature: string,
    signed_headers: string,
    payload_hash: string,
    canonical_request: string,
    string_to_sign: string,
}

type PresignRequest = {
    scheme: string?,
    method: string,
    host: string,
    path: string,
    query: { [string]: string }?,
    access_key_id: string,
    secret_access_key: string,
    session_token: string?,
    region: string,
    service: string,
    amz_date: string,
    expires: integer,
}

type PresignedResult = {
    url: string,
    signature: string,
    signed_headers: string,
    amz_date: string,
    expires_in: integer,
    canonical_request: string,
    string_to_sign: string,
}

local M = {}

M.ALGORITHM = "AWS4-HMAC-SHA256"
M.UNSIGNED_PAYLOAD = "UNSIGNED-PAYLOAD"

-- RFC 3986 percent-encoding: unreserved characters stay literal, all others uppercase %XX.
function M.encode(value: string): string
    return (value:gsub("[^A-Za-z0-9%-_.~]", function(char: string): string
        return string.format("%%%02X", char:byte())
    end))
end

-- Encodes an S3 URI path segment-by-segment, preserving literal '/'.
function M.encode_path(path: string): string
    if path == "" or path == "/" then return "/" end
    local normalized = path:sub(1, 1) == "/" and path or ("/" .. path)
    local out: { string } = {}
    local idx = 1
    local len = #normalized
    while true do
        local slash = normalized:find("/", idx, true)
        if not slash then
            out[#out + 1] = M.encode(normalized:sub(idx))
            break
        end
        out[#out + 1] = M.encode(normalized:sub(idx, slash - 1))
        idx = slash + 1
        if idx > len then
            out[#out + 1] = ""
            break
        end
    end
    return table.concat(out, "/")
end

function M.canonical_query(query: { [string]: string }?): string
    local pairs_list: { { string } } = {}
    for name, value in pairs(query or {}) do
        pairs_list[#pairs_list + 1] = { M.encode(name), M.encode(value) }
    end
    table.sort(pairs_list, function(a: { string }, b: { string }): boolean
        if a[1] ~= b[1] then return a[1] < b[1] end
        return a[2] < b[2]
    end)
    local parts: { string } = {}
    for _, item in ipairs(pairs_list) do
        parts[#parts + 1] = item[1] .. "=" .. item[2]
    end
    return table.concat(parts, "&")
end

-- Derives the 4-stage SigV4 signing key as raw bytes.
function M.signing_key(secret: string, date: string, region: string, service: string): (string?, error?)
    local key, err = hash.hmac_sha256(date, "AWS4" .. secret, true)
    if err then return nil, err end
    for _, part in ipairs({ region, service, "aws4_request" }) do
        key, err = hash.hmac_sha256(part, key, true)
        if err then return nil, err end
    end
    return key, nil
end

local function collapse_ws(value: string): string
    return ((value:match("^%s*(.-)%s*$") or ""):gsub("%s+", " "))
end

local function validate_common(req: { [string]: any }): string?
    if type(req.amz_date) ~= "string" or not (req.amz_date :: string):match("^%d%d%d%d%d%d%d%dT%d%d%d%d%d%dZ$") then
        return "amz_date must be YYYYMMDDTHHMMSSZ"
    end
    for _, field in ipairs({ "method", "host", "path", "access_key_id", "secret_access_key", "region", "service" }) do
        local value = req[field]
        if type(value) ~= "string" or value == "" then
            return field .. " is required"
        end
    end
    return nil
end

-- Signs an HTTP request using AWS SigV4 header-based authentication.
-- Automatically includes x-amz-content-sha256 for S3 (unless disabled) and
-- x-amz-security-token when session_token is provided.
function M.sign(request: SignRequest): (SignedRequest?, string?)
    local verr = validate_common(request :: any)
    if verr then return nil, verr end

    local date = request.amz_date:sub(1, 8)
    local payload_hash = request.payload_hash
    if type(payload_hash) ~= "string" or payload_hash == "" then
        local computed, payload_err = hash.sha256(request.body or "")
        if payload_err or not computed then
            return nil, tostring(payload_err or "Failed to hash request body")
        end
        payload_hash = computed
    end

    local signed: { [string]: string } = {
        host = request.host,
        ["x-amz-date"] = request.amz_date,
    }
    local include_sha = request.include_content_sha256
    if include_sha == nil then
        include_sha = (request.service == "s3")
    end
    if include_sha then
        signed["x-amz-content-sha256"] = payload_hash :: string
    end
    if type(request.session_token) == "string" and request.session_token ~= "" then
        signed["x-amz-security-token"] = request.session_token :: string
    end
    for name, value in pairs(request.headers or {}) do
        signed[name:lower()] = value
    end

    local names: { string } = {}
    for name in pairs(signed) do
        names[#names + 1] = name
    end
    table.sort(names)

    local lines: { string } = {}
    for _, name in ipairs(names) do
        lines[#lines + 1] = name .. ":" .. collapse_ws(signed[name]) .. "\n"
    end
    local signed_headers = table.concat(names, ";")

    local canonical_request = table.concat({
        request.method:upper(),
        request.path,
        M.canonical_query(request.query),
        table.concat(lines),
        signed_headers,
        payload_hash :: string,
    }, "\n")

    local scope = date .. "/" .. request.region .. "/" .. request.service .. "/aws4_request"
    local request_hash, request_err = hash.sha256(canonical_request)
    if request_err or not request_hash then
        return nil, tostring(request_err or "Failed to hash canonical request")
    end
    local string_to_sign = table.concat({
        M.ALGORITHM,
        request.amz_date,
        scope,
        request_hash,
    }, "\n")

    local key, key_err = M.signing_key(request.secret_access_key, date, request.region, request.service)
    if key_err or not key then
        return nil, tostring(key_err or "Cannot derive SigV4 signing key")
    end
    local signature, signature_err = hash.hmac_sha256(string_to_sign, key)
    if signature_err or not signature then
        return nil, tostring(signature_err or "Failed to compute SigV4 signature")
    end

    local out_headers: { [string]: string } = {
        ["X-Amz-Date"] = request.amz_date,
        ["Authorization"] = M.ALGORITHM .. " Credential=" .. request.access_key_id .. "/" .. scope
            .. ", SignedHeaders=" .. signed_headers .. ", Signature=" .. signature,
    }
    if include_sha then
        out_headers["X-Amz-Content-Sha256"] = signed["x-amz-content-sha256"]
    end
    if type(request.session_token) == "string" and request.session_token ~= "" then
        out_headers["X-Amz-Security-Token"] = request.session_token :: string
    end

    return {
        headers = out_headers,
        signature = signature,
        signed_headers = signed_headers,
        payload_hash = payload_hash :: string,
        canonical_request = canonical_request,
        string_to_sign = string_to_sign,
    }, nil
end

-- Generates an AWS SigV4 query-string presigned URL (GET or PUT) using
-- UNSIGNED-PAYLOAD and X-Amz-SignedHeaders=host.
function M.presign_url(request: PresignRequest): (PresignedResult?, string?)
    local verr = validate_common(request :: any)
    if verr then return nil, verr end

    local expires = tonumber(request.expires)
    if not expires or expires ~= math.floor(expires) or expires < 1 or expires > 604800 then
        return nil, "expires must be an integer between 1 and 604800 seconds"
    end

    local date = request.amz_date:sub(1, 8)
    local scope = date .. "/" .. request.region .. "/" .. request.service .. "/aws4_request"
    local signed_headers = "host"

    local q: { [string]: string } = {}
    for k, v in pairs(request.query or {}) do
        q[k] = v
    end
    q["X-Amz-Algorithm"] = M.ALGORITHM
    q["X-Amz-Credential"] = request.access_key_id .. "/" .. scope
    q["X-Amz-Date"] = request.amz_date
    q["X-Amz-Expires"] = tostring(expires)
    q["X-Amz-SignedHeaders"] = signed_headers
    if type(request.session_token) == "string" and request.session_token ~= "" then
        q["X-Amz-Security-Token"] = request.session_token :: string
    end

    local canonical_qs = M.canonical_query(q)
    local canonical_headers = "host:" .. collapse_ws(request.host) .. "\n"
    local canonical_request = table.concat({
        request.method:upper(),
        request.path,
        canonical_qs,
        canonical_headers,
        signed_headers,
        M.UNSIGNED_PAYLOAD,
    }, "\n")

    local request_hash, request_err = hash.sha256(canonical_request)
    if request_err or not request_hash then
        return nil, tostring(request_err or "Failed to hash presign canonical request")
    end
    local string_to_sign = table.concat({
        M.ALGORITHM,
        request.amz_date,
        scope,
        request_hash,
    }, "\n")

    local key, key_err = M.signing_key(request.secret_access_key, date, request.region, request.service)
    if key_err or not key then
        return nil, tostring(key_err or "Cannot derive SigV4 signing key")
    end
    local signature, signature_err = hash.hmac_sha256(string_to_sign, key)
    if signature_err or not signature then
        return nil, tostring(signature_err or "Failed to compute presign signature")
    end

    local scheme = (type(request.scheme) == "string" and request.scheme ~= "") and request.scheme or "https"
    local url = scheme .. "://" .. request.host .. request.path .. "?" .. canonical_qs .. "&X-Amz-Signature=" .. signature

    return {
        url = url,
        signature = signature,
        signed_headers = signed_headers,
        amz_date = request.amz_date,
        expires_in = math.floor(expires),
        canonical_request = canonical_request,
        string_to_sign = string_to_sign,
    }, nil
end

return M
