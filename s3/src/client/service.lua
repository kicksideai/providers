-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped S3 object storage service enforcing caller actor, component
-- READ/WRITE ACLs, strict NOT_FOUND hiding, server-side read_only refusal,
-- allowed_buckets allowlist (defaulting strictly to [default_bucket]),
-- allowed_prefix isolation, max_object_bytes, max_presign_seconds, and
-- confirm=true single-key deletion.

local security = require("security")
local component = require("component")
local url_guard = require("url_guard")
local api = require("api")
local projection = require("projection")

local M = {}
M._component = component
M._api = api
M._projection = projection
M._security = security

local DEFAULT_REGION = "auto"
local DEFAULT_MAX_OBJECT_BYTES = 10485760 -- 10 MB
local MIN_OBJECT_BYTES = 1024
local MAX_OBJECT_BYTES_CAP = 52428800     -- 50 MB
local DEFAULT_MAX_PRESIGN_SECONDS = 3600
local MIN_PRESIGN_SECONDS = 60
local HARD_MAX_PRESIGN_SECONDS = 86400
local DEFAULT_TIMEOUT_SECONDS = 20

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function clamp_int(v: any, default_val: integer, min_val: integer, max_val: integer): integer
    local n = tonumber(v)
    if not n or n ~= n then return default_val end
    local i = math.floor(n)
    if i < min_val then return min_val end
    if i > max_val then return max_val end
    return i
end

local function parse_bool(v: any, default_val: boolean): boolean
    if type(v) == "boolean" then return v end
    if type(v) == "string" then
        local lower = trim(v):lower()
        if lower == "true" or lower == "1" then return true end
        if lower == "false" or lower == "0" then return false end
    end
    return default_val
end

local function parse_allowed_buckets(raw: any, default_bucket: string): ({ [string]: boolean }?, { string }?, error?)
    local set: { [string]: boolean } = {}
    local list: { string } = {}
    local text = trim(raw)
    if text == "" then
        set[default_bucket] = true
        list[1] = default_bucket
        return set, list, nil
    end

    for token in text:gmatch("[^,]+") do
        local candidate = trim(token)
        if candidate ~= "" then
            local valid, err = url_guard.validate_bucket(candidate)
            if not valid then
                return nil, nil, errors.new({ kind = errors.INVALID, message = "Invalid bucket in allowed_buckets: " .. tostring(err) })
            end
            if not set[valid :: string] then
                set[valid :: string] = true
                list[#list + 1] = valid :: string
            end
        end
    end

    if #list == 0 then
        set[default_bucket] = true
        list[1] = default_bucket
    end
    return set, list, nil
end

local function caller_actor_id(): (string?, error?)
    local actor = M._security.actor()
    if actor == nil then return nil, nil end
    local ok_id, aid = pcall(function() return (actor :: any):id() end)
    if not ok_id or type(aid) ~= "string" then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "S3 caller actor identity check failed" })
    end
    if aid == "" then
        return nil, nil
    end
    return aid, nil
end

local function load_connection(connection_id: any, write: boolean): (any?, error?)
    local aid, aid_err = caller_actor_id()
    if aid_err or not aid then
        return nil, aid_err or errors.new({ kind = errors.PERMISSION_DENIED, message = "S3 requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or connection_id == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "S3 connection_id is required" })
    end

    local cmp = M._component
    local required = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, err = cmp.get_runtime_context(connection_id, required)
    if err or type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "S3 connection not found or inaccessible" })
    end

    local cfg = rctx :: { [string]: any }
    local access_key_id = trim(cfg.access_key_id)
    local secret_access_key = type(cfg.secret_access_key) == "string" and cfg.secret_access_key or ""
    if access_key_id == "" or secret_access_key == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "S3 connection is missing access_key_id or secret_access_key" })
    end

    local access_mode = cfg.access_mode == "read_write" and "read_write" or "read_only"
    if write and access_mode ~= "read_write" then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Connection is configured in read-only mode" })
    end

    local endpoint, ep_err = url_guard.parse_endpoint_url(cfg.endpoint_url)
    if not endpoint then return nil, ep_err end

    local region_raw = trim(cfg.region)
    if region_raw == "" then region_raw = DEFAULT_REGION end
    local region, r_err = url_guard.validate_region(region_raw)
    if not region then return nil, r_err end

    local default_bucket, b_err = url_guard.validate_bucket(cfg.default_bucket)
    if not default_bucket then return nil, b_err end

    local allowed_set, allowed_list, ab_err = parse_allowed_buckets(cfg.allowed_buckets, default_bucket :: string)
    if not allowed_set or not allowed_list then return nil, ab_err end

    local allowed_prefix, p_err = url_guard.validate_prefix(cfg.allowed_prefix)
    if p_err then return nil, p_err end

    local session_token: string? = nil
    if type(cfg.session_token) == "string" and trim(cfg.session_token) ~= "" then
        session_token = trim(cfg.session_token)
    end

    local preset = "cloudflare_r2"
    if cfg.provider_preset == "aws_s3" or cfg.provider_preset == "minio_custom" or cfg.provider_preset == "cloudflare_r2" then
        preset = cfg.provider_preset
    end

    return {
        connection_id = connection_id,
        provider_preset = preset,
        endpoint = endpoint,
        endpoint_url = endpoint.full,
        region = region :: string,
        default_bucket = default_bucket :: string,
        access_key_id = access_key_id,
        secret_access_key = secret_access_key,
        session_token = session_token,
        path_style = parse_bool(cfg.path_style, true),
        access_mode = access_mode,
        allowed_buckets = allowed_set,
        allowed_buckets_list = allowed_list,
        allowed_prefix = allowed_prefix or "",
        project_storage_entry = parse_bool(cfg.project_storage_entry, false),
        projected_entry_name = trim(cfg.projected_entry_name),
        max_object_bytes = clamp_int(cfg.max_object_bytes, DEFAULT_MAX_OBJECT_BYTES, MIN_OBJECT_BYTES, MAX_OBJECT_BYTES_CAP),
        max_presign_seconds = clamp_int(cfg.max_presign_seconds, DEFAULT_MAX_PRESIGN_SECONDS, MIN_PRESIGN_SECONDS, HARD_MAX_PRESIGN_SECONDS),
        timeout_seconds = clamp_int(cfg.timeout_seconds, DEFAULT_TIMEOUT_SECONDS, 3, 120),
    }, nil
end

local function resolve_bucket(conn: any, raw_bucket: any): (string?, error?)
    local candidate = trim(raw_bucket)
    if candidate == "" then
        candidate = conn.default_bucket
    end
    local valid, b_err = url_guard.validate_bucket(candidate)
    if not valid then return nil, b_err end
    if not conn.allowed_buckets[valid :: string] then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Bucket is not permitted by this connection's allowed_buckets guardrail: " .. (valid :: string),
        })
    end
    return valid :: string, nil
end

local function enforce_key_prefix(conn: any, raw_key: any): (string?, error?)
    local key, k_err = url_guard.validate_key(raw_key)
    if not key then return nil, k_err end
    local ap: string = conn.allowed_prefix or ""
    if ap ~= "" and (key :: string):sub(1, #ap) ~= ap then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Object key must start with the connection's allowed_prefix (" .. ap .. ")",
        })
    end
    return key :: string, nil
end

local function resolve_list_prefix(conn: any, raw_prefix: any): (string?, error?)
    local prefix, p_err = url_guard.validate_prefix(raw_prefix)
    if p_err then return nil, p_err end
    local p = prefix or ""
    local ap: string = conn.allowed_prefix or ""
    if ap ~= "" then
        if p == "" then
            return ap, nil
        end
        if p:sub(1, #ap) ~= ap then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Requested prefix must start with the connection's allowed_prefix (" .. ap .. ")",
            })
        end
    end
    return p, nil
end

local function resolve_presign_ttl(conn: any, raw_expires: any): (integer?, error?)
    if raw_expires == nil then
        return math.min(900, conn.max_presign_seconds), nil
    end
    local n = tonumber(raw_expires)
    if not n or n ~= n or math.floor(n) ~= n or n < 1 then
        return nil, errors.new({ kind = errors.INVALID, message = "expires_in must be a positive integer in seconds" })
    end
    local ttl = math.floor(n)
    if ttl > conn.max_presign_seconds then
        return nil, errors.new({
            kind = errors.INVALID,
            message = "Requested expires_in (" .. tostring(ttl) .. "s) exceeds connection max_presign_seconds (" .. tostring(conn.max_presign_seconds) .. "s)",
        })
    end
    return ttl, nil
end

local function projection_cfg_from_conn(conn: any): { [string]: any }
    return {
        provider_preset = conn.provider_preset,
        endpoint_url = conn.endpoint_url,
        region = conn.region,
        default_bucket = conn.default_bucket,
        access_key_id = conn.access_key_id,
        secret_access_key = conn.secret_access_key,
        session_token = conn.session_token,
        path_style = conn.path_style,
        project_storage_entry = conn.project_storage_entry,
        projected_entry_name = conn.projected_entry_name,
    }
end

-- Strictly READ-only: probes ListObjectsV2 (max-keys=1) and reports the
-- expected projected_entry_id (if opted in) WITHOUT mutating the registry.
function M.test_connection(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local bucket, b_err = resolve_bucket(conn, conn.default_bucket)
    if not bucket then return nil, b_err end

    local res, r_err = M._api.list_objects_v2(conn, {
        bucket = bucket :: string,
        prefix = conn.allowed_prefix,
        max_keys = 1,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    local projected_entry_id: string? = nil
    if conn.project_storage_entry and type(M._projection) == "table" then
        local target = M._projection.resolve_target(conn.connection_id, projection_cfg_from_conn(conn))
        if target and target.enabled then
            projected_entry_id = target.storage_id
        end
    end

    return {
        success = true,
        provider_preset = conn.provider_preset,
        endpoint = conn.endpoint.origin,
        region = conn.region,
        default_bucket = conn.default_bucket,
        allowed_buckets = conn.allowed_buckets_list,
        allowed_prefix = conn.allowed_prefix ~= "" and conn.allowed_prefix or nil,
        access_mode = conn.access_mode,
        path_style = conn.path_style,
        max_object_bytes = conn.max_object_bytes,
        max_presign_seconds = conn.max_presign_seconds,
        sample_key_count = res.key_count,
        project_storage_entry = conn.project_storage_entry,
        projected_entry_id = projected_entry_id,
    }, nil
end

-- Strictly READ-only: discovers allowed buckets, top-level prefixes, and reports
-- the configured projected_entry_id without mutating the global registry.
function M.discover_resources(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end

    local resources: { any } = {}
    local projected_entry_id: string? = nil
    if conn.project_storage_entry and type(M._projection) == "table" then
        local target = M._projection.resolve_target(conn.connection_id, projection_cfg_from_conn(conn))
        if target and target.enabled then
            projected_entry_id = target.storage_id
            resources[#resources + 1] = {
                type = "s3_projected_storage",
                id = target.storage_id,
                name = target.slug,
                bucket = conn.default_bucket,
                selectable = true,
            }
        end
    end
    for _, b in ipairs(conn.allowed_buckets_list) do
        resources[#resources + 1] = {
            type = "s3_bucket",
            id = b,
            name = b,
            selectable = true,
            is_default = (b == conn.default_bucket),
        }
    end

    if conn.allowed_buckets[conn.default_bucket] then
        local res, r_err = M._api.list_objects_v2(conn, {
            bucket = conn.default_bucket,
            prefix = conn.allowed_prefix,
            delimiter = "/",
            max_keys = 50,
        }, deadline)
        if not res then return nil, r_err end
        if not res.success then return { success = false, error = res.error }, nil end
        for _, p in ipairs(res.common_prefixes or {}) do
            resources[#resources + 1] = {
                type = "s3_prefix",
                id = conn.default_bucket .. "/" .. p,
                name = p,
                bucket = conn.default_bucket,
                prefix = p,
                selectable = true,
            }
        end
    end

    return {
        success = true,
        projected_entry_id = projected_entry_id,
        resources = resources,
    }, nil
end

function M.sync_projected_storage(connection_id: any, _args: any?): (any?, error?)
    local aid, aid_err = caller_actor_id()
    if aid_err or not aid then
        return nil, aid_err or errors.new({ kind = errors.PERMISSION_DENIED, message = "S3 requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or connection_id == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "S3 connection_id is required" })
    end
    -- Global registry projection requires component ADMIN access (in addition to
    -- explicit kickside.s3.security:projection_admin policy) so ordinary WRITE
    -- users cannot squat global kickside.s3.projected:* slugs.
    local admin_mask = type(M._component.ACCESS) == "table" and M._component.ACCESS.ADMIN or nil
    if type(admin_mask) ~= "number" or admin_mask <= 0 then
        return nil, errors.new({ kind = errors.INTERNAL, message = "kickside.component ACCESS.ADMIN constant unavailable" })
    end
    local rctx, err = M._component.get_runtime_context(connection_id, admin_mask)
    if err or type(rctx) ~= "table" then
        return nil, err or errors.new({ kind = errors.PERMISSION_DENIED, message = "S3 connection not found or requires ADMIN access" })
    end
    -- Route DB-authoritatively through the single-writer actor (no secrets sent over IPC).
    local res, p_err = M._projection.sync_connection(connection_id)
    if not res then return nil, p_err end
    res.success = true
    return res, nil
end

function M.get_projected_entry(connection_id: any, _args: any?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local res, p_err = M._projection.get_projected_entry(conn.connection_id, projection_cfg_from_conn(conn))
    if not res then return nil, p_err end
    res.success = true
    return res, nil
end

local TRUSTED_DELETE_ACTOR = "system:kickside.component.retention"

function M.remove_projection(connection_id: any): (any?, error?)
    if type(connection_id) ~= "string" or connection_id == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "S3 connection_id is required" })
    end
    -- Canonical KickSide trusted teardown paths:
    -- 1. "opened without an actor" (teardown.lua): arrives with security.actor() == nil
    --    or empty-ID Actor{ID: ""} when Wippy's ResolveConfigPairs merges security.policies.
    -- 2. kickside.component:delete_worker: runs as system:kickside.component.retention
    --    after begin_delete has already enforced ACCESS.DELETE and set deleting_at.
    local aid, aid_err = caller_actor_id()
    if aid_err then
        return nil, aid_err
    end
    local is_trusted_teardown = (aid == nil or aid == TRUSTED_DELETE_ACTOR)

    if not is_trusted_teardown then
        -- Regular user callers must hold ACCESS.DELETE (matching kickside.contract:deletable).
        -- Real kickside.component.system:read_runtime_context fails closed with PERMISSION_DENIED
        -- when the component is missing or the caller lacks ACCESS.DELETE (anti-oracle).
        local delete_mask = type(M._component.ACCESS) == "table" and M._component.ACCESS.DELETE or nil
        if type(delete_mask) ~= "number" or delete_mask <= 0 then
            return nil, errors.new({ kind = errors.INTERNAL, message = "kickside.component ACCESS.DELETE constant unavailable" })
        end
        local rctx, err = M._component.get_runtime_context(connection_id, delete_mask)
        if err or type(rctx) ~= "table" then
            return nil, err or errors.new({ kind = errors.PERMISSION_DENIED, message = "S3 connection not found or lacks DELETE access" })
        end
    end
    -- Route DB-authoritatively through the single-writer actor (no cfg/secrets sent over IPC).
    -- Even for trusted teardown callers, reconciler.lua refuses with PERMISSION_DENIED if
    -- the DB row is still live (deleting_at == nil) and actively opted in.
    return M._projection.remove_connection(connection_id)
end

function M.list_buckets(connection_id: any, _args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end

    local res, r_err = M._api.list_buckets(conn, deadline)
    if not res then return nil, r_err end

    if not res.success then
        -- Bucket-scoped tokens (such as Cloudflare R2 bucket-only API tokens)
        -- often lack ListAllMyBuckets permission; fall back to allowed_buckets
        -- only when the upstream error is specifically AccessDenied (HTTP 403).
        if res.status_code == 403 and res.error_code == "AccessDenied" then
            local fallback: { any } = {}
            for _, name in ipairs(conn.allowed_buckets_list) do
                fallback[#fallback + 1] = { name = name, is_default = (name == conn.default_bucket) }
            end
            return {
                success = true,
                buckets = fallback,
                source = "allowlist_fallback",
            }, nil
        end
        return res, nil
    end

    local filtered: { any } = {}
    for _, b in ipairs(res.buckets or {}) do
        if type(b) == "table" and conn.allowed_buckets[b.name] then
            filtered[#filtered + 1] = {
                name = b.name,
                creation_date = b.creation_date,
                is_default = (b.name == conn.default_bucket),
            }
        end
    end

    return { success = true, buckets = filtered, source = "s3_api" }, nil
end

function M.list_objects(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local bucket, b_err = resolve_bucket(conn, a.bucket)
    if not bucket then return nil, b_err end

    local prefix, p_err = resolve_list_prefix(conn, a.prefix)
    if p_err then return nil, p_err end

    local delimiter: string? = nil
    if type(a.delimiter) == "string" and a.delimiter ~= "" then
        if #a.delimiter > 16 or (a.delimiter :: string):find("%c") then
            return nil, errors.new({ kind = errors.INVALID, message = "Invalid delimiter" })
        end
        delimiter = a.delimiter
    end

    local max_keys = clamp_int(a.max_keys, 100, 1, 1000)
    local token = type(a.continuation_token) == "string" and a.continuation_token ~= "" and a.continuation_token or nil

    return M._api.list_objects_v2(conn, {
        bucket = bucket :: string,
        prefix = prefix,
        delimiter = delimiter,
        max_keys = max_keys,
        continuation_token = token,
    }, deadline)
end

function M.head_object(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local bucket, b_err = resolve_bucket(conn, a.bucket)
    if not bucket then return nil, b_err end
    local key, k_err = enforce_key_prefix(conn, a.key)
    if not key then return nil, k_err end

    return M._api.head_object(conn, bucket :: string, key :: string, deadline)
end

function M.get_object_text(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local bucket, b_err = resolve_bucket(conn, a.bucket)
    if not bucket then return nil, b_err end
    local key, k_err = enforce_key_prefix(conn, a.key)
    if not key then return nil, k_err end

    return M._api.get_object_text(conn, bucket :: string, key :: string, conn.max_object_bytes, deadline)
end

function M.presign_get_url(connection_id: any, args: any, _deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local bucket, b_err = resolve_bucket(conn, a.bucket)
    if not bucket then return nil, b_err end
    local key, k_err = enforce_key_prefix(conn, a.key)
    if not key then return nil, k_err end
    local ttl, ttl_err = resolve_presign_ttl(conn, a.expires_in)
    if not ttl then return nil, ttl_err end

    return M._api.presign_url(conn, "GET", bucket :: string, key :: string, ttl :: integer)
end

function M.put_object_text(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local bucket, b_err = resolve_bucket(conn, a.bucket)
    if not bucket then return nil, b_err end
    local key, k_err = enforce_key_prefix(conn, a.key)
    if not key then return nil, k_err end

    if type(a.content) ~= "string" then
        return nil, errors.new({ kind = errors.INVALID, message = "content must be a string" })
    end
    local content: string = a.content
    if #content > conn.max_object_bytes then
        return nil, errors.new({
            kind = errors.INVALID,
            message = "Object content exceeds max_object_bytes limit (" .. tostring(conn.max_object_bytes) .. " bytes); use S3PresignPutUrl for large uploads",
        })
    end

    local ct: string? = nil
    if type(a.content_type) == "string" and a.content_type ~= "" then
        if (a.content_type :: string):find("%c") or #(a.content_type :: string) > 256 then
            return nil, errors.new({ kind = errors.INVALID, message = "Invalid content_type header" })
        end
        ct = a.content_type
    end

    return M._api.put_object_text(conn, bucket :: string, key :: string, content, ct, deadline)
end

function M.presign_put_url(connection_id: any, args: any, _deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local bucket, b_err = resolve_bucket(conn, a.bucket)
    if not bucket then return nil, b_err end
    local key, k_err = enforce_key_prefix(conn, a.key)
    if not key then return nil, k_err end
    local ttl, ttl_err = resolve_presign_ttl(conn, a.expires_in)
    if not ttl then return nil, ttl_err end

    return M._api.presign_url(conn, "PUT", bucket :: string, key :: string, ttl :: integer)
end

function M.copy_object(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local src_bucket, sb_err = resolve_bucket(conn, a.source_bucket or a.bucket)
    if not src_bucket then return nil, sb_err end
    local dst_bucket, db_err = resolve_bucket(conn, a.dest_bucket or a.bucket)
    if not dst_bucket then return nil, db_err end

    local src_key, sk_err = enforce_key_prefix(conn, a.source_key)
    if not src_key then return nil, sk_err end
    local dst_key, dk_err = enforce_key_prefix(conn, a.dest_key)
    if not dst_key then return nil, dk_err end

    return M._api.copy_object(conn, src_bucket :: string, src_key :: string, dst_bucket :: string, dst_key :: string, deadline)
end

function M.delete_object(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    if a.confirm ~= true then
        return nil, errors.new({
            kind = errors.INVALID,
            message = "delete_object requires confirm = true to permanently delete a single object key",
        })
    end

    local bucket, b_err = resolve_bucket(conn, a.bucket)
    if not bucket then return nil, b_err end
    local key, k_err = enforce_key_prefix(conn, a.key)
    if not key then return nil, k_err end

    return M._api.delete_object(conn, bucket :: string, key :: string, deadline)
end

return M
