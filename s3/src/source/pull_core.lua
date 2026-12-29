-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared pull implementation for the kickside.s3.source:s3_objects pullable
-- automation source conforming strictly to kickside.data:pullable and
-- kickside.automation reconcile.pull_keys envelopes.
--
-- Because S3 ListObjectsV2 enumerates keys lexicographically (not by modification
-- timestamp), each full listing pass reports coverage = { mode = "complete",
-- pass_key, scope_key, final = not has_more }. Unchanged objects deduplicate via
-- dedup_key = key .. ":" .. etag .. ":" .. last_modified, while modified objects
-- produce a new dedup_key and re-emit cleanly.

local ctx = require("ctx")
local service = require("service")
local time = require("time")
local uuid = require("uuid")

local M = {}
M._service = service

local DEFAULT_LIMIT = 100
local MAX_LIMIT = 1000

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function data_error(code: string, message: string, retriable: boolean, scope: string, provider_code: string?): { [string]: any }
    local err_obj: { [string]: any } = {
        code = code,
        message = message,
        retriable = retriable,
        scope = scope,
    }
    if type(provider_code) == "string" and provider_code ~= "" then
        err_obj.provider_code = provider_code
    end
    return {
        success = false,
        error = err_obj,
    }
end

local function classify_lua_error(err: any): { [string]: any }
    local msg = tostring(err or "S3 pull failed")
    if errors.is(err, errors.INVALID) then
        return data_error("invalid_config", msg, false, "flow")
    end
    if errors.is(err, errors.NOT_FOUND) then
        return data_error("not_found", msg, false, "connection")
    end
    if errors.is(err, errors.PERMISSION_DENIED) then
        return data_error("permission_denied", msg, false, "connection")
    end
    return data_error("provider_unavailable", msg, true, "provider")
end

local function classify_http_result(res: any): { [string]: any }
    local status = tonumber(type(res) == "table" and res.status_code or 0) or 0
    local msg = type(res) == "table" and type(res.error) == "string" and res.error or "Failed to pull S3 objects"
    local pcode = type(res) == "table" and type(res.error_code) == "string" and res.error_code or nil
    if status == 401 then
        return data_error("auth_expired", msg, false, "connection", pcode)
    elseif status == 403 then
        return data_error("permission_denied", msg, false, "connection", pcode)
    elseif status == 404 then
        return data_error("not_found", msg, false, "flow", pcode)
    elseif status == 429 or status == 503 then
        return data_error("rate_limited", msg, true, "provider", pcode)
    elseif status >= 500 then
        return data_error("provider_unavailable", msg, true, "provider", pcode)
    elseif status >= 400 then
        return data_error("invalid_request", msg, false, "flow", pcode)
    end
    return data_error("provider_error", msg, true, "provider", pcode)
end

-- Ambient component_id precedence: deps.component_id -> ctx.get("component_id")
-- -> req.component_id -> config.connection_id.
local function resolve_connection_id(req: { [string]: any }, config: { [string]: any }, deps: { [string]: any }): string
    local from_deps = trim(deps.component_id)
    if from_deps ~= "" then return from_deps end
    local from_ctx = trim(ctx.get("component_id"))
    if from_ctx ~= "" then return from_ctx end
    local from_req = trim(req.component_id)
    if from_req ~= "" then return from_req end
    return trim(config.connection_id)
end

local function deadline_str(req: { [string]: any }): string?
    local from_ctx = ctx.get("deadline")
    if type(from_ctx) == "string" and from_ctx ~= "" then return from_ctx end
    if type(req.deadline) == "string" and req.deadline ~= "" then return req.deadline end
    return nil
end

local function resolve_limit(req: { [string]: any }, config: { [string]: any }): integer
    local raw = req.limit
    if raw == nil then raw = config.max_keys end
    local n = tonumber(raw)
    if not n or n ~= n then return DEFAULT_LIMIT end
    local i = math.floor(n)
    if i < 1 then return 1 end
    if i > MAX_LIMIT then return MAX_LIMIT end
    return i
end

local function normalize_rfc3339_utc(raw: string): string?
    if raw == "" then return nil end
    local parsed, err = time.parse(time.RFC3339NANO, raw)
    if err or not parsed then
        parsed, err = time.parse(time.RFC3339, raw)
    end
    if err or not parsed then return nil end
    return parsed:utc():format("2006-01-02T15:04:05.000000000Z")
end

local function item_from_object(bucket: string, obj: { [string]: any }): { [string]: any }
    local key = tostring(obj.key or "")
    local etag = trim(obj.etag)
    local last_mod = trim(obj.last_modified)
    local norm_ts = normalize_rfc3339_utc(last_mod)
    local item_key = "s3:" .. bucket .. "/" .. key
    local dedup_key = key .. ":" .. etag .. ":" .. last_mod
    local item: { [string]: any } = {
        item_key = item_key,
        dedup_key = dedup_key,
        op = "upsert",
        payload = {
            provider = "s3",
            id = bucket .. "/" .. key,
            bucket = bucket,
            key = key,
            etag = obj.etag,
            size = obj.size or 0,
            last_modified = obj.last_modified,
            storage_class = obj.storage_class,
        },
    }
    -- Emit fixed-width UTC RFC3339NANO as source_version so mixed Z vs .000Z
    -- timestamps are strictly bytewise-monotonic (never put non-monotonic MD5 ETag here).
    if norm_ts then
        item.source_version = norm_ts
        item.occurred_at = last_mod
    elseif last_mod ~= "" then
        item.occurred_at = last_mod
    end
    return item
end

function M.pull_objects(args: any, deps: any?): { [string]: any }
    local req: { [string]: any } = type(args) == "table" and (args :: { [string]: any }) or {}
    local dep_tbl: { [string]: any } = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = dep_tbl.service or M._service
    local config: { [string]: any } = type(req.config) == "table" and (req.config :: { [string]: any }) or {}

    local conn_id = resolve_connection_id(req, config, dep_tbl)
    if conn_id == "" then
        return data_error("invalid_config", "S3 objects source requires config.connection_id or component_id", false, "flow")
    end

    if req.cursor ~= nil and type(req.cursor) ~= "table" then
        return data_error("invalid_request", "cursor must be an object or null", false, "flow")
    end
    local cursor: { [string]: any } = type(req.cursor) == "table" and (req.cursor :: { [string]: any }) or {}
    local cont_token = type(cursor.continuation_token) == "string" and cursor.continuation_token ~= "" and cursor.continuation_token or nil
    local pass_key = type(cursor.pass_key) == "string" and cursor.pass_key ~= "" and cursor.pass_key or nil
    if not pass_key then
        pass_key = "s3-pass-" .. uuid.v7()
    end

    local bucket_opt = trim(config.bucket)
    local prefix_opt = type(config.prefix) == "string" and config.prefix or nil
    local max_keys = resolve_limit(req, config)

    local res, err = svc.list_objects(conn_id, {
        bucket = bucket_opt ~= "" and bucket_opt or nil,
        prefix = prefix_opt,
        max_keys = max_keys,
        continuation_token = cont_token,
    }, deadline_str(req))
    if not res then
        return classify_lua_error(err)
    end
    if res.success == false then
        return classify_http_result(res)
    end

    local bucket = (type(res.bucket) == "string" and res.bucket ~= "") and res.bucket or (bucket_opt ~= "" and bucket_opt or "")
    local effective_prefix = (type(res.prefix) == "string" and res.prefix ~= "") and res.prefix or (prefix_opt or "")
    local scope_key = "s3:" .. bucket .. "/" .. effective_prefix
    local items: { any } = {}
    for _, obj in ipairs(res.objects or {}) do
        if type(obj) == "table" and type((obj :: { [string]: any }).key) == "string" and (obj :: { [string]: any }).key ~= "" then
            items[#items + 1] = item_from_object(bucket, obj :: { [string]: any })
        end
    end

    local is_truncated = res.is_truncated == true
    local next_tok = type(res.next_continuation_token) == "string" and res.next_continuation_token ~= "" and res.next_continuation_token or nil
    if is_truncated and not next_tok then
        return data_error(
            "provider_error",
            "S3 ListObjectsV2 returned IsTruncated=true without NextContinuationToken",
            true,
            "provider"
        )
    end

    local has_more = is_truncated and next_tok ~= nil
    local next_cursor: { [string]: any } = {}
    if has_more then
        next_cursor.continuation_token = next_tok
        next_cursor.pass_key = pass_key
    end

    local page: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
        coverage = {
            mode = "complete",
            pass_key = pass_key,
            scope_key = scope_key,
            final = not has_more,
        },
    }
    if has_more and #items == 0 then
        page.retry_after_ms = 250
    end
    return page
end

function M.pull_objects_keys(args: any, deps: any?): { [string]: any }
    local page = M.pull_objects(args, deps)
    if page.success ~= true then
        return page
    end
    local keys: { any } = {}
    for _, item in ipairs(type(page.items) == "table" and (page.items :: { any }) or {}) do
        if type(item) == "table" then
            local it = item :: { [string]: any }
            keys[#keys + 1] = {
                item_key = it.item_key,
                dedup_key = it.dedup_key,
            }
        end
    end
    local out: { [string]: any } = {
        success = true,
        keys = keys,
        next_cursor = page.next_cursor,
        has_more = page.has_more,
    }
    if page.retry_after_ms ~= nil then
        out.retry_after_ms = page.retry_after_ms
    end
    return out
end

return M
