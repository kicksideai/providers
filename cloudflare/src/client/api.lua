-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Cloudflare REST API v4 client (https://api.cloudflare.com/client/v4).
-- Enforces strict HTTPS:443 origin allowlist, redirect denial, bounded
-- responses, configurable timeouts, Cloudflare v4 envelope/errors[] parsing,
-- percent-encoded path segments, and zero API token leakage.

local http_client = require("http_client")
local json = require("json")
local time = require("time")
local url_guard = require("url_guard")

local M = {}
M._http = http_client

M.MAX_RESPONSE_BYTES = 2 * 1024 * 1024
M.DEFAULT_TIMEOUT_SECONDS = 30
M.MIN_TIMEOUT_SECONDS = 5
M.MAX_TIMEOUT_SECONDS = 120

local function clamp_timeout_seconds(v: any): number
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

local function sanitize_cf_entries(list: any, secrets: { string }): { any }
    local out: { any } = {}
    if type(list) ~= "table" then return out end
    for _, item in ipairs(list :: { any }) do
        if type(item) == "table" then
            local t = item :: { [string]: any }
            local entry: { [string]: any } = {
                code = tonumber(t.code),
                message = url_guard.redact(tostring(t.message or ""), secrets),
            }
            if type(t.error_chain) == "table" and #(t.error_chain :: { any }) > 0 then
                entry.error_chain = sanitize_cf_entries(t.error_chain, secrets)
            end
            out[#out + 1] = entry
        elseif type(item) == "string" then
            out[#out + 1] = { message = url_guard.redact(item, secrets) }
        end
    end
    return out
end

local function query_string(params: { [string]: string? }?): string
    if type(params) ~= "table" then return "" end
    local parts: { string } = {}
    for k, v in pairs(params :: { [string]: string? }) do
        if type(v) == "string" and v ~= "" then
            parts[#parts + 1] = url_guard.encode_component(k) .. "=" .. url_guard.encode_component(v)
        end
    end
    table.sort(parts)
    return table.concat(parts, "&")
end

local function send_request(
    conn: any,
    method: string,
    path: string,
    params: { [string]: string? }?,
    body: any?,
    deadline: string?,
    extra_headers: { [string]: string }?
): (any?, error?)
    local qs = query_string(params)
    local safe_url, u_err = url_guard.build_url(path, qs ~= "" and qs or nil)
    if not safe_url then return nil, u_err end

    local api_token = type(conn) == "table" and type(conn.api_token) == "string" and conn.api_token or ""
    if api_token == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Cloudflare connection is missing an API token" })
    end

    local timeout = resolve_timeout(conn, deadline)
    if not timeout then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Cloudflare request deadline elapsed", retryable = true })
    end

    local secrets: { string } = { api_token }
    local headers: { [string]: string } = {
        ["Authorization"] = "Bearer " .. api_token,
        ["Accept"] = "application/json",
        ["User-Agent"] = "kickside-cloudflare-provider",
    }
    if type(extra_headers) == "table" then
        for k, v in pairs(extra_headers :: { [string]: string }) do
            local kl = k:lower()
            if kl ~= "authorization" and kl ~= "host" and kl ~= "x-auth-key" and kl ~= "x-auth-email" then
                headers[k] = v
            end
        end
    end

    local opts: { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string } = {
        headers = headers,
        timeout = timeout,
        max_response_body = M.MAX_RESPONSE_BYTES,
    }
    if body ~= nil then
        local enc, enc_err = json.encode(body)
        if enc_err then
            return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode Cloudflare request JSON" })
        end
        opts.body = enc
        headers["Content-Type"] = "application/json"
    end

    local reply, req_err = M._http.request(method, safe_url :: string, opts)
    if req_err then
        if errors.is(req_err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Cloudflare request blocked by outbound security policy" })
        end
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            message = "Cloudflare transport failed: " .. url_guard.redact(tostring(req_err), secrets),
        })
    end
    if not reply then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Cloudflare returned no response" })
    end

    local status = math.floor(tonumber(reply.status_code) or 0)
    if status >= 300 and status < 400 then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Cloudflare API redirects are not permitted" })
    end
    if type(reply.url) == "string" and reply.url ~= "" then
        local expected_origin = url_guard.origin_of(safe_url)
        local final_origin = url_guard.origin_of(reply.url)
        if not expected_origin or not final_origin or final_origin ~= expected_origin then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Cloudflare API redirected to a different origin" })
        end
        local _, final_err = url_guard.validate_url(reply.url)
        if final_err then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Cloudflare API redirected to a disallowed endpoint" })
        end
    end

    local raw = type(reply.body) == "string" and (reply.body :: string) or ""
    local safe_raw = url_guard.redact(raw, secrets)

    local parsed: any = nil
    local decode_failed = false
    if raw ~= "" then
        local decoded, d_err = json.decode(raw)
        if d_err then
            decode_failed = true
        else
            parsed = decoded
        end
    end

    if status >= 200 and status < 300 and decode_failed then
        return {
            success = false,
            status_code = status,
            error = "Cloudflare returned malformed JSON response",
            errors = { { code = 0, message = "Cloudflare returned malformed JSON response" } },
            details = safe_raw:sub(1, 400),
        }, nil
    end

    local pt: { [string]: any }? = type(parsed) == "table" and (parsed :: { [string]: any }) or nil
    local cf_errors = pt and sanitize_cf_entries(pt.errors, secrets) or {}
    local cf_messages = pt and sanitize_cf_entries(pt.messages, secrets) or {}
    local envelope_failed = pt ~= nil and pt.success == false

    if status >= 200 and status < 300 and not envelope_failed then
        if pt == nil or pt.success ~= true then
            return {
                success = false,
                status_code = status,
                error = "Cloudflare returned an invalid or non-envelope JSON response",
                errors = { { code = 0, message = "Cloudflare returned an invalid or non-envelope JSON response" } },
                details = safe_raw:sub(1, 400),
            }, nil
        end
        return {
            success = true,
            status_code = status,
            result = pt.result,
            result_info = type(pt.result_info) == "table" and pt.result_info or nil,
            messages = #cf_messages > 0 and cf_messages or nil,
        }, nil
    end

    local err_msg = "Cloudflare API error (HTTP " .. tostring(status) .. ")"
    if #cf_errors > 0 then
        local parts: { string } = {}
        for i = 1, math.min(#cf_errors, 3) do
            local e = cf_errors[i] :: { [string]: any }
            local msg = type(e.message) == "string" and e.message ~= "" and e.message or "Unknown Cloudflare error"
            if e.code ~= nil then
                parts[#parts + 1] = "[" .. tostring(e.code) .. "] " .. msg
            else
                parts[#parts + 1] = msg
            end
        end
        err_msg = err_msg .. ": " .. table.concat(parts, "; ")
    elseif pt and (type(pt.error) == "string" or type(pt.message) == "string") then
        local detail = type(pt.error) == "string" and pt.error or pt.message
        err_msg = err_msg .. ": " .. url_guard.redact(detail, secrets)
    elseif safe_raw ~= "" then
        err_msg = err_msg .. ": " .. safe_raw:sub(1, 240)
    end

    return {
        success = false,
        status_code = status,
        error = err_msg,
        errors = cf_errors,
        details = safe_raw:sub(1, 400),
    }, nil
end

local function r2_headers(jurisdiction: string?): { [string]: string }?
    if type(jurisdiction) == "string" and jurisdiction ~= "" and jurisdiction ~= "default" then
        return { ["cf-r2-jurisdiction"] = jurisdiction }
    end
    return nil
end

function M.verify_user_token(conn: any, deadline: string?): (any?, error?)
    return send_request(conn, "GET", "/user/tokens/verify", nil, nil, deadline, nil)
end

function M.verify_account_token(conn: any, account_id: string, deadline: string?): (any?, error?)
    local aid, err = url_guard.validate_account_id(account_id)
    if not aid then return nil, err end
    return send_request(conn, "GET", "/accounts/" .. url_guard.encode_component(aid :: string) .. "/tokens/verify", nil, nil, deadline, nil)
end

function M.list_accounts(conn: any, params: { [string]: string? }?, deadline: string?): (any?, error?)
    return send_request(conn, "GET", "/accounts", params, nil, deadline, nil)
end

function M.get_account(conn: any, account_id: string, deadline: string?): (any?, error?)
    local aid, err = url_guard.validate_account_id(account_id)
    if not aid then return nil, err end
    return send_request(conn, "GET", "/accounts/" .. url_guard.encode_component(aid :: string), nil, nil, deadline, nil)
end

function M.list_r2_buckets(conn: any, account_id: string, params: { [string]: string? }?, jurisdiction: string?, deadline: string?): (any?, error?)
    local aid, err = url_guard.validate_account_id(account_id)
    if not aid then return nil, err end
    return send_request(conn, "GET", "/accounts/" .. url_guard.encode_component(aid :: string) .. "/r2/buckets", params, nil, deadline, r2_headers(jurisdiction))
end

function M.get_r2_bucket(conn: any, account_id: string, bucket_name: string, jurisdiction: string?, deadline: string?): (any?, error?)
    local aid, a_err = url_guard.validate_account_id(account_id)
    if not aid then return nil, a_err end
    local bname, b_err = url_guard.validate_bucket_name(bucket_name)
    if not bname then return nil, b_err end
    local path = "/accounts/" .. url_guard.encode_component(aid :: string) .. "/r2/buckets/" .. url_guard.encode_component(bname :: string)
    return send_request(conn, "GET", path, nil, nil, deadline, r2_headers(jurisdiction))
end

function M.create_r2_bucket(conn: any, account_id: string, payload: { [string]: any }, jurisdiction: string?, deadline: string?): (any?, error?)
    local aid, a_err = url_guard.validate_account_id(account_id)
    if not aid then return nil, a_err end
    local path = "/accounts/" .. url_guard.encode_component(aid :: string) .. "/r2/buckets"
    return send_request(conn, "POST", path, nil, payload, deadline, r2_headers(jurisdiction))
end

function M.delete_r2_bucket(conn: any, account_id: string, bucket_name: string, jurisdiction: string?, deadline: string?): (any?, error?)
    local aid, a_err = url_guard.validate_account_id(account_id)
    if not aid then return nil, a_err end
    local bname, b_err = url_guard.validate_bucket_name(bucket_name)
    if not bname then return nil, b_err end
    local path = "/accounts/" .. url_guard.encode_component(aid :: string) .. "/r2/buckets/" .. url_guard.encode_component(bname :: string)
    return send_request(conn, "DELETE", path, nil, nil, deadline, r2_headers(jurisdiction))
end

function M.get_r2_bucket_cors(conn: any, account_id: string, bucket_name: string, jurisdiction: string?, deadline: string?): (any?, error?)
    local aid, a_err = url_guard.validate_account_id(account_id)
    if not aid then return nil, a_err end
    local bname, b_err = url_guard.validate_bucket_name(bucket_name)
    if not bname then return nil, b_err end
    local path = "/accounts/" .. url_guard.encode_component(aid :: string) .. "/r2/buckets/" .. url_guard.encode_component(bname :: string) .. "/cors"
    return send_request(conn, "GET", path, nil, nil, deadline, r2_headers(jurisdiction))
end

function M.put_r2_bucket_cors(conn: any, account_id: string, bucket_name: string, payload: { [string]: any }, jurisdiction: string?, deadline: string?): (any?, error?)
    local aid, a_err = url_guard.validate_account_id(account_id)
    if not aid then return nil, a_err end
    local bname, b_err = url_guard.validate_bucket_name(bucket_name)
    if not bname then return nil, b_err end
    local path = "/accounts/" .. url_guard.encode_component(aid :: string) .. "/r2/buckets/" .. url_guard.encode_component(bname :: string) .. "/cors"
    return send_request(conn, "PUT", path, nil, payload, deadline, r2_headers(jurisdiction))
end

function M.delete_r2_bucket_cors(conn: any, account_id: string, bucket_name: string, jurisdiction: string?, deadline: string?): (any?, error?)
    local aid, a_err = url_guard.validate_account_id(account_id)
    if not aid then return nil, a_err end
    local bname, b_err = url_guard.validate_bucket_name(bucket_name)
    if not bname then return nil, b_err end
    local path = "/accounts/" .. url_guard.encode_component(aid :: string) .. "/r2/buckets/" .. url_guard.encode_component(bname :: string) .. "/cors"
    return send_request(conn, "DELETE", path, nil, nil, deadline, r2_headers(jurisdiction))
end

function M.get_r2_bucket_lifecycle(conn: any, account_id: string, bucket_name: string, jurisdiction: string?, deadline: string?): (any?, error?)
    local aid, a_err = url_guard.validate_account_id(account_id)
    if not aid then return nil, a_err end
    local bname, b_err = url_guard.validate_bucket_name(bucket_name)
    if not bname then return nil, b_err end
    local path = "/accounts/" .. url_guard.encode_component(aid :: string) .. "/r2/buckets/" .. url_guard.encode_component(bname :: string) .. "/lifecycle"
    return send_request(conn, "GET", path, nil, nil, deadline, r2_headers(jurisdiction))
end

function M.put_r2_bucket_lifecycle(conn: any, account_id: string, bucket_name: string, payload: { [string]: any }, jurisdiction: string?, deadline: string?): (any?, error?)
    local aid, a_err = url_guard.validate_account_id(account_id)
    if not aid then return nil, a_err end
    local bname, b_err = url_guard.validate_bucket_name(bucket_name)
    if not bname then return nil, b_err end
    local path = "/accounts/" .. url_guard.encode_component(aid :: string) .. "/r2/buckets/" .. url_guard.encode_component(bname :: string) .. "/lifecycle"
    return send_request(conn, "PUT", path, nil, payload, deadline, r2_headers(jurisdiction))
end

function M.delete_r2_bucket_lifecycle(conn: any, account_id: string, bucket_name: string, jurisdiction: string?, deadline: string?): (any?, error?)
    local aid, a_err = url_guard.validate_account_id(account_id)
    if not aid then return nil, a_err end
    local bname, b_err = url_guard.validate_bucket_name(bucket_name)
    if not bname then return nil, b_err end
    local path = "/accounts/" .. url_guard.encode_component(aid :: string) .. "/r2/buckets/" .. url_guard.encode_component(bname :: string) .. "/lifecycle"
    return send_request(conn, "DELETE", path, nil, nil, deadline, r2_headers(jurisdiction))
end

function M.get_r2_bucket_custom_domains(conn: any, account_id: string, bucket_name: string, jurisdiction: string?, deadline: string?): (any?, error?)
    local aid, a_err = url_guard.validate_account_id(account_id)
    if not aid then return nil, a_err end
    local bname, b_err = url_guard.validate_bucket_name(bucket_name)
    if not bname then return nil, b_err end
    local path = "/accounts/" .. url_guard.encode_component(aid :: string) .. "/r2/buckets/" .. url_guard.encode_component(bname :: string) .. "/domains/custom"
    return send_request(conn, "GET", path, nil, nil, deadline, r2_headers(jurisdiction))
end

function M.get_r2_bucket_managed_domain(conn: any, account_id: string, bucket_name: string, jurisdiction: string?, deadline: string?): (any?, error?)
    local aid, a_err = url_guard.validate_account_id(account_id)
    if not aid then return nil, a_err end
    local bname, b_err = url_guard.validate_bucket_name(bucket_name)
    if not bname then return nil, b_err end
    local path = "/accounts/" .. url_guard.encode_component(aid :: string) .. "/r2/buckets/" .. url_guard.encode_component(bname :: string) .. "/domains/managed"
    return send_request(conn, "GET", path, nil, nil, deadline, r2_headers(jurisdiction))
end

function M.list_zones(conn: any, params: { [string]: string? }?, deadline: string?): (any?, error?)
    return send_request(conn, "GET", "/zones", params, nil, deadline, nil)
end

function M.get_zone(conn: any, zone_id: string, deadline: string?): (any?, error?)
    local zid, err = url_guard.validate_zone_id(zone_id)
    if not zid then return nil, err end
    return send_request(conn, "GET", "/zones/" .. url_guard.encode_component(zid :: string), nil, nil, deadline, nil)
end

function M.list_dns_records(conn: any, zone_id: string, params: { [string]: string? }?, deadline: string?): (any?, error?)
    local zid, err = url_guard.validate_zone_id(zone_id)
    if not zid then return nil, err end
    return send_request(conn, "GET", "/zones/" .. url_guard.encode_component(zid :: string) .. "/dns_records", params, nil, deadline, nil)
end

function M.get_dns_record(conn: any, zone_id: string, record_id: string, deadline: string?): (any?, error?)
    local zid, z_err = url_guard.validate_zone_id(zone_id)
    if not zid then return nil, z_err end
    local rid, r_err = url_guard.validate_record_id(record_id)
    if not rid then return nil, r_err end
    local path = "/zones/" .. url_guard.encode_component(zid :: string) .. "/dns_records/" .. url_guard.encode_component(rid :: string)
    return send_request(conn, "GET", path, nil, nil, deadline, nil)
end

function M.create_dns_record(conn: any, zone_id: string, payload: { [string]: any }, deadline: string?): (any?, error?)
    local zid, z_err = url_guard.validate_zone_id(zone_id)
    if not zid then return nil, z_err end
    local path = "/zones/" .. url_guard.encode_component(zid :: string) .. "/dns_records"
    return send_request(conn, "POST", path, nil, payload, deadline, nil)
end

function M.update_dns_record(conn: any, zone_id: string, record_id: string, payload: { [string]: any }, replace: boolean?, deadline: string?): (any?, error?)
    local zid, z_err = url_guard.validate_zone_id(zone_id)
    if not zid then return nil, z_err end
    local rid, r_err = url_guard.validate_record_id(record_id)
    if not rid then return nil, r_err end
    local path = "/zones/" .. url_guard.encode_component(zid :: string) .. "/dns_records/" .. url_guard.encode_component(rid :: string)
    local method = replace == true and "PUT" or "PATCH"
    return send_request(conn, method, path, nil, payload, deadline, nil)
end

function M.delete_dns_record(conn: any, zone_id: string, record_id: string, deadline: string?): (any?, error?)
    local zid, z_err = url_guard.validate_zone_id(zone_id)
    if not zid then return nil, z_err end
    local rid, r_err = url_guard.validate_record_id(record_id)
    if not rid then return nil, r_err end
    local path = "/zones/" .. url_guard.encode_component(zid :: string) .. "/dns_records/" .. url_guard.encode_component(rid :: string)
    return send_request(conn, "DELETE", path, nil, nil, deadline, nil)
end

function M.purge_cache(conn: any, zone_id: string, payload: { [string]: any }, deadline: string?): (any?, error?)
    local zid, z_err = url_guard.validate_zone_id(zone_id)
    if not zid then return nil, z_err end
    local path = "/zones/" .. url_guard.encode_component(zid :: string) .. "/purge_cache"
    return send_request(conn, "POST", path, nil, payload, deadline, nil)
end

function M.list_workers(conn: any, account_id: string, deadline: string?): (any?, error?)
    local aid, err = url_guard.validate_account_id(account_id)
    if not aid then return nil, err end
    return send_request(conn, "GET", "/accounts/" .. url_guard.encode_component(aid :: string) .. "/workers/scripts", nil, nil, deadline, nil)
end

function M.list_kv_namespaces(conn: any, account_id: string, params: { [string]: string? }?, deadline: string?): (any?, error?)
    local aid, err = url_guard.validate_account_id(account_id)
    if not aid then return nil, err end
    return send_request(conn, "GET", "/accounts/" .. url_guard.encode_component(aid :: string) .. "/storage/kv/namespaces", params, nil, deadline, nil)
end

function M.list_tunnels(conn: any, account_id: string, params: { [string]: string? }?, deadline: string?): (any?, error?)
    local aid, err = url_guard.validate_account_id(account_id)
    if not aid then return nil, err end
    return send_request(conn, "GET", "/accounts/" .. url_guard.encode_component(aid :: string) .. "/cfd_tunnel", params, nil, deadline, nil)
end

return M
