-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data:pullable implementation for whatsapp_templates.
-- Uses Meta Graph API cursor pagination (paging.cursors.after), deterministic
-- canonical content digest source_version, ambient component_id precedence &
-- mismatch checks, capacity-scoped errors.RATE_LIMITED pass-through as typed
-- RPC errors, and reconcile.pull_keys enumeration.

local ctx = require("ctx")
local crypto = require("crypto")
local json = require("json")
local service = require("service")
local url_guard = require("url_guard")

local M = {}
M._service = service
M._ctx = ctx

local DEFAULT_LIMIT = 50
local MAX_LIMIT = 100
local EMPTY_PAGE_RETRY_MS = 250
local VERSION_HMAC_NS = "kickside.whatsapp.template.version.v1"

-- Deterministic template status rank used alongside the canonical content
-- HMAC-SHA256 digest to form source_version ("<rank>:<16-hex-digest>").
-- Note: Meta's Graph API MessageTemplate node does not expose a reliable
-- last_updated_time field across templates/versions; source_version is a
-- deterministic version identifier for "'v:' || source_version" change
-- detection and is NOT strictly monotonic across reversible status
-- transitions (e.g. REJECTED -> IN_APPEAL -> APPROVED or PAUSED -> APPROVED).
local TEMPLATE_STATUS_RANK: { [string]: number } = {
    UNKNOWN = 0,
    PENDING = 1,
    IN_APPEAL = 2,
    APPROVED = 3,
    REJECTED = 3,
    PAUSED = 4,
    LIMIT_EXCEEDED = 4,
    DISABLED = 5,
    PENDING_DELETION = 6,
    DELETED = 7,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function is_lua_array(t: { [any]: any }): boolean
    local n = #t
    local count = 0
    for k, _ in pairs(t) do
        count = count + 1
        if type(k) ~= "number" or k < 1 or k > n or k ~= math.floor(k) then
            return false
        end
    end
    return count == n
end

-- Deterministic canonical JSON serialization with sorted keys so source_version
-- is stable across replays regardless of Lua table iteration order.
local function canonicalize(v: any, depth: number): string
    if depth > 16 then return "\"[MAX_DEPTH]\"" end
    local tv = type(v)
    if tv == "nil" then return "null" end
    if tv == "boolean" or tv == "number" or tv == "string" then
        local enc, err = json.encode(v)
        return (not err and type(enc) == "string") and (enc :: string) or "\"\""
    end
    if tv == "table" then
        local t = v :: { [any]: any }
        if next(t) == nil then return "{}" end
        if is_lua_array(t) then
            local parts: { string } = {}
            for i = 1, #t do
                parts[i] = canonicalize(t[i], depth + 1)
            end
            return "[" .. table.concat(parts, ",") .. "]"
        end
        local keys: { string } = {}
        for k, _ in pairs(t) do
            if type(k) == "string" then keys[#keys + 1] = k end
        end
        table.sort(keys)
        local parts: { string } = {}
        for _, k in ipairs(keys) do
            local ek = json.encode(k) or "\"\""
            parts[#parts + 1] = tostring(ek) .. ":" .. canonicalize(t[k], depth + 1)
        end
        return "{" .. table.concat(parts, ",") .. "}"
    end
    return "null"
end

local function template_source_version(tmpl: { [string]: any }): string
    local canonical = canonicalize({
        name = tmpl.name,
        status = tmpl.status,
        category = tmpl.category,
        language = tmpl.language,
        rejected_reason = tmpl.rejected_reason,
        components = tmpl.components,
    }, 0)
    local digest = crypto.hmac.sha256(VERSION_HMAC_NS, canonical)
    local short_hex = type(digest) == "string" and digest:sub(1, 16) or "0000000000000000"
    local status_key = string.upper(trim(tmpl.status))
    local rank = TEMPLATE_STATUS_RANK[status_key] or 0
    return string.format("%d:%s", rank, short_hex)
end

local function data_failure(code: string, message: string, retriable: boolean, scope: string, retry_after_ms: number?): { [string]: any }
    local err_obj: { [string]: any } = {
        code = code,
        message = tostring(message),
        retriable = retriable,
        scope = scope,
    }
    if code == "auth_expired" then err_obj.auth_expired = true end
    if retry_after_ms ~= nil then
        err_obj.retry_after_ms = math.max(0, math.floor(retry_after_ms))
    end
    return { success = false, error = err_obj }
end

local function failure_from_api(res: any, action: string): { [string]: any }
    local r = type(res) == "table" and (res :: { [string]: any }) or {}
    local status = tonumber(r.status_code) or 0
    local msg = action .. ": " .. tostring(r.error or "request failed")
    if r.error_kind == "invalid_response" then
        return data_failure("provider_error", msg, true, "provider")
    end
    if r.error_kind == "rate_limited" or status == 429 then
        return data_failure("rate_limited", msg, true, "provider", tonumber(r.retry_after_ms))
    end
    if r.auth_expired == true or status == 401 then
        return data_failure("auth_expired", msg, false, "connection")
    end
    if status == 400 or status == 422 then return data_failure("invalid_request", msg, false, "flow") end
    if status == 403 then return data_failure("permission_denied", msg, false, "flow") end
    if status == 404 then return data_failure("not_found", msg, false, "flow") end
    if status >= 500 or status == 0 then return data_failure("provider_unavailable", msg, true, "provider") end
    return data_failure("provider_error", msg, true, "provider")
end

local function is_capacity_rate_limit(err: error): boolean
    if not errors.is(err, errors.RATE_LIMITED) then return false end
    local det = err:details()
    return type(det) == "table" and (det :: { [string]: any }).scope == "capacity"
end

-- Passes PERMISSION_DENIED and capacity-scoped RATE_LIMITED through as typed
-- RPC errors so automation rounds preserve retry_at_ms / capacity_floor intact.
local function map_service_error(err: error): (any?, error?)
    if errors.is(err, errors.PERMISSION_DENIED) then return nil, err end
    if is_capacity_rate_limit(err) then return nil, err end
    if errors.is(err, errors.RATE_LIMITED) then
        local det = err:details()
        local retry_ms = type(det) == "table" and tonumber((det :: { [string]: any }).retry_after_ms) or nil
        return data_failure("rate_limited", tostring(err), true, "provider", retry_ms), nil
    end
    if errors.is(err, errors.NOT_FOUND) then return data_failure("not_found", tostring(err), false, "connection"), nil end
    if errors.is(err, errors.INVALID) then
        return data_failure("invalid_config", tostring(err), false, "flow"), nil
    end
    return data_failure("provider_unavailable", tostring(err), true, "provider"), nil
end

local function resolve_connection_id(req: { [string]: any }, config: { [string]: any }, deps: { [string]: any }): (string?, { [string]: any }?)
    local deps_cid = trim(deps.component_id)
    local ctx_cid = trim(M._ctx.get("component_id"))
    local ambient_cid = deps_cid ~= "" and deps_cid or ctx_cid
    local req_cid = trim(req.component_id)
    local cfg_cid = trim(config.connection_id)

    if ambient_cid ~= "" then
        if (deps_cid ~= "" and ctx_cid ~= "" and deps_cid ~= ctx_cid)
            or (req_cid ~= "" and req_cid ~= ambient_cid)
            or (cfg_cid ~= "" and cfg_cid ~= ambient_cid) then
            return nil, data_failure("permission_denied", "config.connection_id does not match the bound component_id", false, "flow")
        end
    end

    local cid = ambient_cid
    if cid == "" then cid = req_cid end
    if cid == "" then cid = cfg_cid end
    if cid == "" then
        return nil, data_failure("invalid_config", "config.connection_id is required", false, "flow")
    end
    return cid, nil
end

local function resolve_deadline(req: { [string]: any }): string?
    local from_ctx = trim(M._ctx.get("deadline"))
    if from_ctx ~= "" then return from_ctx end
    local from_req = trim(req.deadline)
    if from_req ~= "" then return from_req end
    return nil
end

local function clamp_limit(raw: any): number
    local n = tonumber(raw) or DEFAULT_LIMIT
    if n < 1 then return 1 end
    if n > MAX_LIMIT then return MAX_LIMIT end
    return math.floor(n)
end

local function template_to_item(tmpl: any, waba_id: string): { [string]: any }?
    if type(tmpl) ~= "table" then return nil end
    local t = tmpl :: { [string]: any }
    local id_str = type(t.id) == "string" and trim(t.id) or ""
    local name_str = type(t.name) == "string" and trim(t.name) or ""
    if id_str == "" or name_str == "" then return nil end

    local version = template_source_version(t)
    local key = "whatsapp:template:" .. waba_id .. ":" .. id_str
    return {
        item_key = key,
        dedup_key = key .. ":" .. version,
        op = "upsert",
        source_version = version,
        payload = {
            provider = "whatsapp",
            waba_id = waba_id,
            id = id_str,
            name = name_str,
            status = type(t.status) == "string" and t.status or "UNKNOWN",
            category = type(t.category) == "string" and t.category or "UNKNOWN",
            language = type(t.language) == "string" and t.language or "",
            rejected_reason = type(t.rejected_reason) == "string" and t.rejected_reason or nil,
            components = type(t.components) == "table" and t.components or {},
        },
    }
end

local function sort_keys(keys: { { item_key: string, dedup_key: string } })
    table.sort(keys, function(a, b)
        if a.item_key ~= b.item_key then return a.item_key < b.item_key end
        return a.dedup_key < b.dedup_key
    end)
end

local function validate_cursor_after(cursor: { [string]: any }): (string?, { [string]: any }?)
    if cursor.after == nil then return nil, nil end
    local after, c_err = url_guard.validate_cursor(cursor.after, "cursor.after")
    if c_err then
        return nil, data_failure("invalid_config", tostring(c_err), false, "flow")
    end
    return after, nil
end

function M.pull_templates(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local conn_id, cid_fail = resolve_connection_id(r, config, d)
    if not conn_id then return cid_fail, nil end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local cur_after, cur_fail = validate_cursor_after(cursor)
    if cur_fail then return cur_fail, nil end

    local svc = d.service or M._service
    local res, err = svc.list_templates(conn_id, {
        status = config.status,
        category = config.category,
        language = config.language,
        limit = clamp_limit(r.limit),
        after = cur_after,
    }, resolve_deadline(r))
    if err then
        return map_service_error(err)
    end
    if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
        return failure_from_api(res, "pull WhatsApp message templates"), nil
    end

    local rt = res :: { [string]: any }
    local waba_id = type(rt.waba_id) == "string" and rt.waba_id or ""
    local raw_list = type(rt.templates) == "table" and (rt.templates :: { any }) or {}
    local items: { any } = {}
    for _, tmpl in ipairs(raw_list) do
        local item = template_to_item(tmpl, waba_id)
        if item then items[#items + 1] = item end
    end

    local next_after = type(rt.next_after) == "string" and trim(rt.next_after) or ""
    local has_more = rt.has_more == true and next_after ~= ""
    if has_more and cur_after ~= nil and next_after == cur_after then
        return data_failure("provider_error", "WhatsApp Graph API returned non-advancing paging.cursors.after cursor", false, "flow"), nil
    end

    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = has_more and { after = next_after } or {},
        has_more = has_more,
        coverage = { mode = "delta" },
    }
    if has_more and #items == 0 then
        out.retry_after_ms = EMPTY_PAGE_RETRY_MS
    end
    return out, nil
end

-- The reconcile listing covers every template: source filters are left out
-- because the destination deletes any delivered template the listing omits.
function M.pull_templates_keys(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local conn_id, cid_fail = resolve_connection_id(r, config, d)
    if not conn_id then return cid_fail, nil end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local cur_after, cur_fail = validate_cursor_after(cursor)
    if cur_fail then return cur_fail, nil end

    local svc = d.service or M._service
    local res, err = svc.list_templates(conn_id, {
        limit = clamp_limit(r.limit),
        after = cur_after,
    }, resolve_deadline(r))
    if err then
        return map_service_error(err)
    end
    if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
        return failure_from_api(res, "list WhatsApp message template keys"), nil
    end

    local rt = res :: { [string]: any }
    local waba_id = type(rt.waba_id) == "string" and rt.waba_id or ""
    local raw_list = type(rt.templates) == "table" and (rt.templates :: { any }) or {}
    local keys: { { item_key: string, dedup_key: string } } = {}
    for _, tmpl in ipairs(raw_list) do
        local item = template_to_item(tmpl, waba_id)
        if item then
            keys[#keys + 1] = {
                item_key = tostring(item.item_key),
                dedup_key = tostring(item.dedup_key),
            }
        end
    end
    sort_keys(keys)

    local next_after = type(rt.next_after) == "string" and trim(rt.next_after) or ""
    local has_more = rt.has_more == true and next_after ~= ""
    if has_more and cur_after ~= nil and next_after == cur_after then
        return data_failure("provider_error", "WhatsApp Graph API returned non-advancing paging.cursors.after cursor", false, "flow"), nil
    end

    local out: { [string]: any } = {
        success = true,
        keys = keys,
        next_cursor = has_more and { after = next_after } or {},
        has_more = has_more,
        coverage = { mode = "delta" },
    }
    if has_more and #keys == 0 then
        out.retry_after_ms = EMPTY_PAGE_RETRY_MS
    end
    return out, nil
end

return M
