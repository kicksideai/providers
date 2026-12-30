-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- S3-compatible REST API client using pure-Lua AWS SigV4 signing, strict SSRF
-- validation, bounded responses, post-response final-URL origin verification,
-- and secret + 5xx upstream body redaction.
--
-- Note on HTTP redirects: Wippy's Go http_client evaluates http_client.request
-- and http_client.private_ip policies on every redirect hop inside Go and strips
-- Authorization on cross-host redirects per Go net/http semantics before returning
-- the final response to Lua. After receiving the reply, this client also verifies
-- reply.url (when present) via url_guard to ensure the final URL stayed valid.

local http_client = require("http_client")
local time = require("time")
local url_guard = require("url_guard")
local sigv4 = require("sigv4")
local xml = require("xml")

local M = {}
M._http = http_client
M._now_amz_date = nil :: (() -> string)?

M.DEFAULT_TIMEOUT_SECONDS = 20
M.MIN_TIMEOUT_SECONDS = 3
M.MAX_TIMEOUT_SECONDS = 120
M.MAX_METADATA_BYTES = 2 * 1024 * 1024

local function clamp_timeout_seconds(v: any): integer
    local n = tonumber(v)
    if not n or n ~= n then return M.DEFAULT_TIMEOUT_SECONDS end
    if n < M.MIN_TIMEOUT_SECONDS then return M.MIN_TIMEOUT_SECONDS end
    if n > M.MAX_TIMEOUT_SECONDS then return M.MAX_TIMEOUT_SECONDS end
    return math.floor(n)
end

local function resolve_timeout(conn: any, deadline: string?): string?
    local configured = clamp_timeout_seconds(type(conn) == "table" and conn.timeout_seconds or nil)
    if type(deadline) ~= "string" or deadline == "" then
        return tostring(configured) .. "s"
    end
    local parsed, err = time.parse(time.RFC3339, deadline)
    if err or not parsed then
        return tostring(configured) .. "s"
    end
    local rem = parsed:sub(time.now()):seconds()
    if rem <= 0 then return nil end
    local bounded = math.max(1, math.min(configured, math.floor(rem)))
    return tostring(bounded) .. "s"
end

local function amz_date_now(): string
    if type(M._now_amz_date) == "function" then
        return (M._now_amz_date :: () -> string)()
    end
    return time.now():utc():format("20060102T150405Z")
end

local function collect_secrets(conn: any): { string }
    local out: { string } = {}
    if type(conn) ~= "table" then return out end
    if type(conn.access_key_id) == "string" and conn.access_key_id ~= "" then
        out[#out + 1] = conn.access_key_id
    end
    if type(conn.secret_access_key) == "string" and conn.secret_access_key ~= "" then
        out[#out + 1] = conn.secret_access_key
    end
    if type(conn.session_token) == "string" and conn.session_token ~= "" then
        out[#out + 1] = conn.session_token
    end
    return out
end

local function header_value(headers: any, target: string): string?
    if type(headers) ~= "table" then return nil end
    local want = target:lower()
    for k, v in pairs(headers :: { [string]: any }) do
        if type(k) == "string" and k:lower() == want then
            if type(v) == "table" then
                return type((v :: { any })[1]) == "string" and (v :: { any })[1] or nil
            end
            return type(v) == "string" and v or nil
        end
    end
    return nil
end

local function format_error(status: integer, raw_body: string, secrets: { string }): {
    success: boolean,
    status_code: integer,
    error_code: string?,
    error: string,
}
    if status >= 500 then
        return {
            success = false,
            status_code = status,
            error_code = "UpstreamError",
            error = "S3 upstream server error (HTTP " .. tostring(status) .. "); response body redacted",
        }
    end

    local parsed_err = xml.parse_error(raw_body)
    if parsed_err and (parsed_err.code or parsed_err.message) then
        local code = parsed_err.code and url_guard.redact(parsed_err.code, secrets) or nil
        local msg = parsed_err.message and url_guard.redact(parsed_err.message, secrets) or nil
        local combined = "S3 error (HTTP " .. tostring(status) .. ")"
        if code and code ~= "" then
            combined = combined .. " [" .. code .. "]"
        end
        if msg and msg ~= "" then
            combined = combined .. ": " .. msg:sub(1, 240)
        end
        return {
            success = false,
            status_code = status,
            error_code = code,
            error = combined,
        }
    end

    local safe = url_guard.redact(raw_body, secrets):sub(1, 240)
    local msg = "S3 error (HTTP " .. tostring(status) .. ")"
    if safe ~= "" then
        msg = msg .. ": " .. safe
    end
    return {
        success = false,
        status_code = status,
        error = msg,
    }
end

local function send_signed(params: {
    conn: any,
    method: string,
    bucket: string?,
    key: string?,
    query: { [string]: string }?,
    headers: { [string]: string }?,
    body: string?,
    max_response_bytes: integer?,
    deadline: string?,
}): (any?, error?)
    local conn = params.conn
    local target, t_err = url_guard.build_target(conn.endpoint, params.bucket, params.key, conn.path_style)
    if not target then return nil, t_err end

    local timeout = resolve_timeout(conn, params.deadline)
    if not timeout then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "S3 request deadline elapsed", retryable = true })
    end

    local secrets = collect_secrets(conn)
    local method = params.method:upper()
    local max_bytes = params.max_response_bytes or M.MAX_METADATA_BYTES
    local query = params.query or {}
    local qs = sigv4.canonical_query(query)
    local req_url = target.url .. (qs ~= "" and ("?" .. qs) or "")

    local req_headers: { [string]: string } = {
        ["User-Agent"] = "kickside-s3-provider",
    }
    for k, v in pairs(params.headers or {}) do
        req_headers[k] = v
    end

    local signed, s_err = sigv4.sign({
        method = method,
        host = target.host,
        path = target.canonical_uri,
        query = query,
        body = params.body or "",
        headers = req_headers,
        access_key_id = conn.access_key_id,
        secret_access_key = conn.secret_access_key,
        session_token = conn.session_token,
        region = conn.region,
        service = "s3",
        amz_date = amz_date_now(),
    })
    if not signed then
        return nil, errors.new({ kind = errors.INVALID, message = "Failed to sign S3 request: " .. tostring(s_err) })
    end
    for hk, hv in pairs(signed.headers) do
        req_headers[hk] = hv
    end

    local opts: { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string } = {
        headers = req_headers,
        timeout = timeout,
        max_response_body = max_bytes + 1,
    }
    if params.body ~= nil then
        opts.body = params.body
    end

    local reply, req_err = M._http.request(method, req_url, opts)
    if req_err then
        if errors.is(req_err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "S3 request blocked by outbound security policy" })
        end
        local err_lower = tostring(req_err):lower()
        if err_lower:find("response body too large", 1, true) or err_lower:find("body exceeds", 1, true) then
            return nil, errors.new({
                kind = errors.INVALID,
                message = "Response body exceeds max_object_bytes limit (" .. tostring(max_bytes) .. " bytes)",
            })
        end
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            message = "S3 transport failed: " .. url_guard.redact(tostring(req_err), secrets),
        })
    end
    if not reply then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "S3 endpoint returned no response" })
    end

    -- Defense-in-depth post-response final URL origin validation when the HTTP client
    -- reports the resolved URL. Note: Wippy's Go http_client follows redirects inside Go
    -- before returning reply.url to Lua; Go's net/http strips Authorization and Cookie on
    -- cross-host redirects, NOT X-Amz-Security-Token. Rejecting cross-origin STS responses
    -- here provides defense-in-depth, while STS connections MUST target canonical regional
    -- endpoints that do not issue cross-host redirects.
    if type(reply.url) == "string" and (reply.url :: string) ~= "" then
        local final_parsed, fp_err = url_guard.parse_url(reply.url, true)
        if not final_parsed then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "S3 response resolved to a disallowed URL: " .. tostring(fp_err),
            })
        end
        if final_parsed.origin ~= target.origin then
            local has_sts = type(conn.session_token) == "string" and conn.session_token ~= ""
            if has_sts or (method ~= "GET" and method ~= "HEAD") then
                return nil, errors.new({
                    kind = errors.PERMISSION_DENIED,
                    message = has_sts
                        and ("STS-authenticated S3 request resolved to a different origin: " .. final_parsed.origin)
                        or ("Mutating S3 request resolved to a different origin: " .. final_parsed.origin),
                })
            end
        end
    end

    local status = math.floor(tonumber(reply.status_code) or 0)
    local raw_body = type(reply.body) == "string" and (reply.body :: string) or ""
    if status >= 200 and status < 300 then
        return {
            success = true,
            status_code = status,
            headers = reply.headers or {},
            body = raw_body,
        }, nil
    end

    return format_error(status, raw_body, secrets), nil
end

function M.list_buckets(conn: any, deadline: string?): (any?, error?)
    local res, err = send_signed({
        conn = conn,
        method = "GET",
        bucket = nil,
        key = nil,
        deadline = deadline,
    })
    if not res then return nil, err end
    if not res.success then return res, nil end
    return {
        success = true,
        status_code = res.status_code,
        buckets = xml.parse_list_buckets(res.body),
    }, nil
end

function M.list_objects_v2(conn: any, opts: {
    bucket: string,
    prefix: string?,
    delimiter: string?,
    max_keys: integer?,
    continuation_token: string?,
}, deadline: string?): (any?, error?)
    local q: { [string]: string } = { ["list-type"] = "2" }
    if type(opts.prefix) == "string" and opts.prefix ~= "" then
        q["prefix"] = opts.prefix
    end
    if type(opts.delimiter) == "string" and opts.delimiter ~= "" then
        q["delimiter"] = opts.delimiter
    end
    if type(opts.max_keys) == "number" and opts.max_keys >= 1 then
        q["max-keys"] = tostring(math.floor(opts.max_keys))
    end
    if type(opts.continuation_token) == "string" and opts.continuation_token ~= "" then
        q["continuation-token"] = opts.continuation_token
    end

    local res, err = send_signed({
        conn = conn,
        method = "GET",
        bucket = opts.bucket,
        key = nil,
        query = q,
        deadline = deadline,
    })
    if not res then return nil, err end
    if not res.success then return res, nil end

    local parsed = xml.parse_list_objects_v2(res.body)
    return {
        success = true,
        status_code = res.status_code,
        bucket = opts.bucket,
        prefix = parsed.prefix or opts.prefix or "",
        key_count = parsed.key_count,
        max_keys = parsed.max_keys,
        is_truncated = parsed.is_truncated,
        next_continuation_token = parsed.next_continuation_token,
        objects = parsed.objects,
        common_prefixes = parsed.common_prefixes,
    }, nil
end

function M.head_object(conn: any, bucket: string, key: string, deadline: string?): (any?, error?)
    local res, err = send_signed({
        conn = conn,
        method = "HEAD",
        bucket = bucket,
        key = key,
        deadline = deadline,
    })
    if not res then return nil, err end
    if not res.success then return res, nil end

    local cl = tonumber(header_value(res.headers, "Content-Length"))
    return {
        success = true,
        status_code = res.status_code,
        bucket = bucket,
        key = key,
        size = cl and math.floor(cl) or nil,
        etag = xml.strip_etag(header_value(res.headers, "ETag")),
        content_type = header_value(res.headers, "Content-Type"),
        last_modified = header_value(res.headers, "Last-Modified"),
        cache_control = header_value(res.headers, "Cache-Control"),
    }, nil
end

function M.get_object_text(conn: any, bucket: string, key: string, max_bytes: integer, deadline: string?): (any?, error?)
    local res, err = send_signed({
        conn = conn,
        method = "GET",
        bucket = bucket,
        key = key,
        max_response_bytes = max_bytes,
        deadline = deadline,
    })
    if not res then return nil, err end
    if not res.success then return res, nil end

    local body = type(res.body) == "string" and (res.body :: string) or ""
    if #body > max_bytes then
        return nil, errors.new({
            kind = errors.INVALID,
            message = "Object exceeds max_object_bytes limit (" .. tostring(max_bytes) .. " bytes); use S3PresignGetUrl for large objects",
        })
    end

    return {
        success = true,
        status_code = res.status_code,
        bucket = bucket,
        key = key,
        size = #body,
        etag = xml.strip_etag(header_value(res.headers, "ETag")),
        content_type = header_value(res.headers, "Content-Type"),
        last_modified = header_value(res.headers, "Last-Modified"),
        content = body,
    }, nil
end

function M.put_object_text(conn: any, bucket: string, key: string, content: string, content_type: string?, deadline: string?): (any?, error?)
    local headers: { [string]: string } = {
        ["Content-Type"] = (type(content_type) == "string" and content_type ~= "") and content_type or "text/plain; charset=utf-8",
    }
    local res, err = send_signed({
        conn = conn,
        method = "PUT",
        bucket = bucket,
        key = key,
        headers = headers,
        body = content,
        deadline = deadline,
    })
    if not res then return nil, err end
    if not res.success then return res, nil end

    return {
        success = true,
        status_code = res.status_code,
        bucket = bucket,
        key = key,
        size = #content,
        content_type = headers["Content-Type"],
        etag = xml.strip_etag(header_value(res.headers, "ETag")),
    }, nil
end

function M.copy_object(conn: any, src_bucket: string, src_key: string, dst_bucket: string, dst_key: string, deadline: string?): (any?, error?)
    local copy_source = "/" .. src_bucket .. "/" .. url_guard.encode_uri_path(src_key)
    local res, err = send_signed({
        conn = conn,
        method = "PUT",
        bucket = dst_bucket,
        key = dst_key,
        headers = {
            ["x-amz-copy-source"] = copy_source,
        },
        body = "",
        deadline = deadline,
    })
    if not res then return nil, err end
    if not res.success then return res, nil end

    -- CopyObject answers 200 with an <Error> document when the copy fails midway.
    if xml.parse_error(res.body) then
        return format_error(res.status_code, res.body, collect_secrets(conn)), nil
    end

    local parsed = xml.parse_copy_result(res.body)
    return {
        success = true,
        status_code = res.status_code,
        source_bucket = src_bucket,
        source_key = src_key,
        dest_bucket = dst_bucket,
        dest_key = dst_key,
        etag = parsed.etag or xml.strip_etag(header_value(res.headers, "ETag")),
        last_modified = parsed.last_modified,
    }, nil
end

function M.delete_object(conn: any, bucket: string, key: string, deadline: string?): (any?, error?)
    local res, err = send_signed({
        conn = conn,
        method = "DELETE",
        bucket = bucket,
        key = key,
        deadline = deadline,
    })
    if not res then return nil, err end
    if not res.success then return res, nil end

    return {
        success = true,
        status_code = res.status_code,
        bucket = bucket,
        key = key,
        deleted = true,
    }, nil
end

function M.presign_url(conn: any, method: string, bucket: string, key: string, expires_in: integer): (any?, error?)
    local target, t_err = url_guard.build_target(conn.endpoint, bucket, key, conn.path_style)
    if not target then return nil, t_err end

    local signed, s_err = sigv4.presign_url({
        scheme = target.scheme,
        method = method:upper(),
        host = target.host,
        path = target.canonical_uri,
        access_key_id = conn.access_key_id,
        secret_access_key = conn.secret_access_key,
        session_token = conn.session_token,
        region = conn.region,
        service = "s3",
        amz_date = amz_date_now(),
        expires = expires_in,
    })
    if not signed then
        return nil, errors.new({ kind = errors.INVALID, message = "Failed to generate presigned S3 URL: " .. tostring(s_err) })
    end

    return {
        success = true,
        method = method:upper(),
        bucket = bucket,
        key = key,
        url = signed.url,
        expires_in = signed.expires_in,
        amz_date = signed.amz_date,
        signed_headers = signed.signed_headers,
    }, nil
end

return M
