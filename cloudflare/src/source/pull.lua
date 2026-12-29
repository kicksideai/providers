-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pullable Automation Source handlers conforming to kickside.data:pullable and
-- reconcile.pull_keys for Cloudflare R2 buckets and DNS records.

local ctx = require("ctx")
local service = require("service")

local M = {}

local DEFAULT_LIMIT = 100
local MAX_LIMIT_R2 = 1000
-- Intentional bounded sync page size for pullable rounds (Cloudflare /dns_records supports up to per_page=5000).
local MAX_LIMIT_DNS = 100
local EMPTY_PAGE_RETRY_MS = 1000

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function canonicalize(v: any): string
    local tv = type(v)
    if tv == "nil" then return "null" end
    if tv == "boolean" or tv == "number" then return tv .. ":" .. tostring(v) end
    if tv == "string" then return "s:" .. string.format("%q", v) end
    if tv ~= "table" then return tv .. ":" .. tostring(v) end

    local t = v :: { [any]: any }
    local n = #t
    local count = 0
    local is_array = true
    for k, _ in pairs(t) do
        count = count + 1
        if type(k) ~= "number" or k < 1 or k > n or k ~= math.floor(k) then
            is_array = false
        end
    end
    if is_array and count == n then
        local parts: { string } = {}
        for i = 1, n do
            parts[i] = canonicalize(t[i])
        end
        return "[" .. table.concat(parts, ",") .. "]"
    end
    local keys: { string } = {}
    for k, _ in pairs(t) do
        keys[#keys + 1] = tostring(k)
    end
    table.sort(keys)
    local parts: { string } = {}
    for _, k in ipairs(keys) do
        parts[#parts + 1] = string.format("%q", k) .. "=" .. canonicalize(t[k])
    end
    return "{" .. table.concat(parts, ",") .. "}"
end

local function canonicalize_tags(tags: any): string
    if type(tags) ~= "table" then return "" end
    local copy: { string } = {}
    for _, tag in ipairs(tags :: { any }) do
        copy[#copy + 1] = tostring(tag)
    end
    table.sort(copy)
    return canonicalize(copy)
end

local function data_error(code: string, message: string, retriable: boolean, scope: string, auth_expired: boolean?): { [string]: any }
    local err_obj: { [string]: any } = {
        code = code,
        message = tostring(message),
        retriable = retriable,
        scope = scope,
    }
    if auth_expired == true then
        err_obj.auth_expired = true
    end
    return { success = false, error = err_obj }
end

local function classify_error(err: error): { [string]: any }
    local msg = tostring(err)
    if errors.is(err, errors.INVALID) then
        return data_error("invalid_config", msg, false, "flow", nil)
    elseif errors.is(err, errors.NOT_FOUND) then
        return data_error("not_found", msg, false, "connection", nil)
    elseif errors.is(err, errors.PERMISSION_DENIED) then
        return data_error("permission_denied", msg, false, "flow", nil)
    elseif errors.is(err, errors.UNAVAILABLE) then
        return data_error("provider_unavailable", msg, true, "provider", nil)
    end
    return data_error("unknown", msg, false, "provider", nil)
end

local function classify_api_failure(res: any, fallback: string): { [string]: any }
    local rt = type(res) == "table" and (res :: { [string]: any }) or {}
    local status = tonumber(rt.status_code) or 0
    local msg = type(rt.error) == "string" and rt.error ~= "" and rt.error or fallback
    if status == 401 then
        return data_error("auth_expired", msg, false, "connection", true)
    elseif status == 403 then
        return data_error("permission_denied", msg, false, "flow", nil)
    elseif status == 404 then
        return data_error("not_found", msg, false, "flow", nil)
    elseif status == 429 then
        return data_error("rate_limited", msg, true, "provider", nil)
    elseif status >= 500 or status == 0 then
        return data_error("provider_unavailable", msg, true, "provider", nil)
    end
    return data_error("provider_error", msg, false, "provider", nil)
end

local function parse_request(req: any, max_limit: number): ({ [string]: any }, { [string]: any }, number, string?, string?, { [string]: any }?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}
    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}

    local limit = tonumber(r.limit) or DEFAULT_LIMIT
    if limit ~= limit or limit < 1 then limit = DEFAULT_LIMIT end
    limit = math.min(max_limit, math.floor(limit))

    local bound_cid = trim(ctx.get("component_id"))
    local req_cid = trim(r.component_id)
    local cfg_cid = trim(config.connection_id)
    if bound_cid ~= "" then
        if (req_cid ~= "" and req_cid ~= bound_cid) or (cfg_cid ~= "" and cfg_cid ~= bound_cid) then
            return config, cursor, limit, nil, nil, data_error(
                "permission_denied",
                "connection_id does not match the bound component_id",
                false,
                "flow",
                nil
            )
        end
    end
    local cid = bound_cid
    if cid == "" then cid = req_cid end
    if cid == "" then cid = cfg_cid end

    local deadline = trim(ctx.get("deadline"))
    if deadline == "" then deadline = trim(r.deadline) end

    return config, cursor, limit, cid ~= "" and cid or nil, deadline ~= "" and deadline or nil, nil
end

local function to_keys_page(page: { [string]: any }): { [string]: any }
    if page.success ~= true then
        return page
    end
    local keys: { any } = {}
    for _, item in ipairs(type(page.items) == "table" and (page.items :: { any }) or {}) do
        if type(item) == "table" then
            local it = item :: { [string]: any }
            keys[#keys + 1] = {
                item_key = tostring(it.item_key or ""),
                dedup_key = tostring(it.dedup_key or ""),
            }
        end
    end
    local out: { [string]: any } = {
        success = true,
        keys = keys,
        next_cursor = page.next_cursor,
        has_more = page.has_more == true,
    }
    if out.has_more == true and #keys == 0 then
        out.retry_after_ms = tonumber(page.retry_after_ms) or EMPTY_PAGE_RETRY_MS
    elseif page.retry_after_ms ~= nil then
        out.retry_after_ms = page.retry_after_ms
    end
    return out
end

function M.r2_buckets(req: any): ({ [string]: any }, error?)
    local config, cursor, limit, cid, deadline, parse_err = parse_request(req, MAX_LIMIT_R2)
    if parse_err then return parse_err, nil end
    if not cid then
        return data_error("invalid_config", "config.connection_id (or component_id context) is required", false, "flow", nil), nil
    end

    local cf_cursor = type(cursor.cursor) == "string" and trim(cursor.cursor) ~= "" and trim(cursor.cursor) or nil
    local res, err = service.list_r2_buckets(cid, {
        account_id = config.account_id,
        name_contains = config.name_contains,
        cursor = cf_cursor,
        per_page = limit,
        jurisdiction = config.jurisdiction,
    }, deadline)
    if not res then
        return classify_error(err :: error), nil
    end
    if not res.success then
        return classify_api_failure(res, "Failed to pull Cloudflare R2 buckets"), nil
    end

    local aid = tostring(res.account_id or "")
    local items: { any } = {}
    for _, b in ipairs(type(res.buckets) == "table" and (res.buckets :: { any }) or {}) do
        if type(b) == "table" then
            local bt = b :: { [string]: any }
            local bname = tostring(bt.name or "")
            if bname ~= "" then
                local item_key = "cloudflare:r2_bucket:" .. aid .. ":" .. bname
                local fingerprint = table.concat({
                    type(bt.creation_date) == "string" and bt.creation_date ~= "" and bt.creation_date or "v1",
                    tostring(bt.location or ""),
                    tostring(bt.storage_class or ""),
                    tostring(bt.jurisdiction or ""),
                }, "|")
                local item: { [string]: any } = {
                    item_key = item_key,
                    dedup_key = item_key .. ":" .. fingerprint,
                    op = "upsert",
                    payload = {
                        provider = "cloudflare",
                        resource = "r2_buckets",
                        id = bname,
                        account_id = aid,
                        name = bname,
                        creation_date = bt.creation_date,
                        location = bt.location,
                        storage_class = bt.storage_class,
                        jurisdiction = bt.jurisdiction,
                    },
                }
                if type(bt.creation_date) == "string" and bt.creation_date ~= "" then
                    item.occurred_at = bt.creation_date
                end
                items[#items + 1] = item
            end
        end
    end

    local next_cf_cursor: string? = nil
    if type(res.result_info) == "table" then
        local ri = res.result_info :: { [string]: any }
        local c = ri.cursor
        if ri.is_truncated ~= false and type(c) == "string" and c ~= "" and c ~= cf_cursor then
            next_cf_cursor = c
        end
    end
    local has_more = next_cf_cursor ~= nil
    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = has_more and { cursor = next_cf_cursor } or { complete = true },
        has_more = has_more,
    }
    if has_more and #items == 0 then
        out.retry_after_ms = EMPTY_PAGE_RETRY_MS
    end
    return out, nil
end

function M.r2_buckets_keys(req: any): ({ [string]: any }, error?)
    local page = M.r2_buckets(req)
    return to_keys_page(page), nil
end

function M.dns_records(req: any): ({ [string]: any }, error?)
    local config, cursor, limit, cid, deadline, parse_err = parse_request(req, MAX_LIMIT_DNS)
    if parse_err then return parse_err, nil end
    if not cid then
        return data_error("invalid_config", "config.connection_id (or component_id context) is required", false, "flow", nil), nil
    end
    if type(config.zone_id) ~= "string" or trim(config.zone_id) == "" then
        return data_error("invalid_config", "config.zone_id is required", false, "flow", nil), nil
    end

    local page_num = tonumber(cursor.page) or 1
    if page_num ~= page_num or page_num < 1 then page_num = 1 end
    page_num = math.floor(page_num)

    local res, err = service.list_dns_records(cid, {
        zone_id = config.zone_id,
        type = config.type,
        name = config.name,
        content = config.content,
        proxied = config.proxied,
        page = page_num,
        per_page = limit,
    }, deadline)
    if not res then
        return classify_error(err :: error), nil
    end
    if not res.success then
        return classify_api_failure(res, "Failed to pull Cloudflare DNS records"), nil
    end

    local zid = tostring(res.zone_id or trim(config.zone_id))
    local items: { any } = {}
    for _, r in ipairs(type(res.records) == "table" and (res.records :: { any }) or {}) do
        if type(r) == "table" then
            local rt = r :: { [string]: any }
            local rid = tostring(rt.id or "")
            if rid ~= "" then
                local item_key = "cloudflare:dns_record:" .. zid .. ":" .. rid
                local has_monotonic = type(rt.modified_on) == "string" and rt.modified_on ~= ""
                local fingerprint: string
                if has_monotonic then
                    fingerprint = rt.modified_on :: string
                else
                    fingerprint = table.concat({
                        tostring(rt.created_on or ""),
                        tostring(rt.type or ""),
                        tostring(rt.name or ""),
                        tostring(rt.content or ""),
                        tostring(rt.ttl or ""),
                        tostring(rt.proxied),
                        tostring(rt.priority or ""),
                        tostring(rt.comment or ""),
                        canonicalize(rt.data),
                        canonicalize_tags(rt.tags),
                    }, "|")
                end
                local item: { [string]: any } = {
                    item_key = item_key,
                    dedup_key = item_key .. ":" .. fingerprint,
                    op = "upsert",
                    payload = {
                        provider = "cloudflare",
                        resource = "dns_records",
                        id = rid,
                        zone_id = zid,
                        zone_name = rt.zone_name,
                        type = rt.type,
                        name = rt.name,
                        content = rt.content,
                        ttl = rt.ttl,
                        proxied = rt.proxied,
                        priority = rt.priority,
                        comment = rt.comment,
                        data = rt.data,
                        tags = rt.tags,
                        modified_on = rt.modified_on,
                    },
                }
                if has_monotonic then
                    item.source_version = rt.modified_on
                    item.occurred_at = rt.modified_on
                end
                items[#items + 1] = item
            end
        end
    end

    local has_more = false
    local next_page = page_num
    if type(res.result_info) == "table" then
        local ri = res.result_info :: { [string]: any }
        local cur = math.floor(tonumber(ri.page) or page_num)
        local total_pages = math.floor(tonumber(ri.total_pages) or cur)
        if cur < total_pages then
            has_more = true
            next_page = cur + 1
        end
    end
    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = has_more and { page = next_page } or { complete = true, last_page = page_num },
        has_more = has_more,
    }
    if has_more and #items == 0 then
        out.retry_after_ms = EMPTY_PAGE_RETRY_MS
    end
    return out, nil
end

function M.dns_records_keys(req: any): ({ [string]: any }, error?)
    local page = M.dns_records(req)
    return to_keys_page(page), nil
end

return M
