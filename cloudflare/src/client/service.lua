-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped Cloudflare service enforcing caller actor, component
-- READ/WRITE ACLs, strict NOT_FOUND hiding, server-side read_only refusal,
-- default account_id resolution, and zone_allowlist / bucket_allowlist guardrails.

local security = require("security")
local component = require("component")
local url_guard = require("url_guard")
local api = require("api")

local M = {}
M._component = component
M._api = api

local DEFAULT_TIMEOUT_SECONDS = 30

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function clamp_number(v: any, default_val: number, min_val: number, max_val: number): number
    local n = tonumber(v)
    if not n or n ~= n then return default_val end
    if n < min_val then return min_val end
    if n > max_val then return max_val end
    return n
end

local function load_connection(connection_id: any, write: boolean): (any?, error?)
    if not security.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Cloudflare requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or connection_id == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Cloudflare connection_id is required" })
    end
    local cmp = M._component
    local required = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, err = cmp.get_runtime_context(connection_id, required)
    if err then
        if errors.is(err, errors.NOT_FOUND) or errors.is(err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "Cloudflare connection not found or inaccessible" })
        end
        return nil, err
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Cloudflare connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }
    local api_token = type(cfg.api_token) == "string" and trim(cfg.api_token) or ""
    if api_token == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Cloudflare connection is missing an API token" })
    end
    local access_mode = cfg.access_mode == "read_write" and "read_write" or "read_only"
    if write and access_mode ~= "read_write" then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Connection is configured in read-only mode" })
    end

    local default_account_id: string? = nil
    if type(cfg.account_id) == "string" and trim(cfg.account_id) ~= "" then
        local aid, a_err = url_guard.validate_account_id(cfg.account_id, "default account_id")
        if not aid then return nil, a_err end
        default_account_id = aid
    end

    local zone_allowlist, z_err = url_guard.parse_zone_allowlist(cfg.zone_allowlist)
    if not zone_allowlist then return nil, z_err end

    local bucket_allowlist, b_err = url_guard.parse_bucket_allowlist(cfg.bucket_allowlist)
    if not bucket_allowlist then return nil, b_err end

    return {
        connection_id = connection_id,
        api_token = api_token,
        access_mode = access_mode,
        account_id = default_account_id,
        zone_allowlist = zone_allowlist,
        bucket_allowlist = bucket_allowlist,
        timeout_seconds = clamp_number(cfg.timeout_seconds, DEFAULT_TIMEOUT_SECONDS, 5, 120),
    }, nil
end

local function resolve_account_id(conn: any, raw: any): (string?, error?)
    local supplied = type(raw) == "string" and trim(raw) or ""
    if supplied ~= "" then
        return url_guard.validate_account_id(supplied, "account_id")
    end
    if type(conn.account_id) == "string" and conn.account_id ~= "" then
        return conn.account_id, nil
    end
    return nil, errors.new({
        kind = errors.INVALID,
        message = "account_id is required (pass account_id or configure a default Account ID on the connection)",
    })
end

local function enforce_bucket_allowlist(conn: any, bucket_name: string): error?
    local bl = conn.bucket_allowlist
    if type(bl) == "table" and bl.count > 0 then
        if not bl.set[bucket_name:lower()] then
            return errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "R2 bucket '" .. bucket_name .. "' is not permitted by connection bucket_allowlist",
            })
        end
    end
    return nil
end

local function zone_matches_allowlist(conn: any, zone_id: string?, zone_name: string?): boolean
    local zl = conn.zone_allowlist
    if type(zl) ~= "table" or zl.count == 0 then return true end
    if type(zone_id) == "string" and zl.ids[zone_id:lower()] then return true end
    if type(zone_name) == "string" and zl.names[zone_name:lower()] then return true end
    return false
end

local function enforce_zone_allowlist(conn: any, zone_id: string, deadline: string?): error?
    local zl = conn.zone_allowlist
    if type(zl) ~= "table" or zl.count == 0 then return nil end
    if zl.ids[zone_id:lower()] then return nil end
    if not zl.has_names then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Zone '" .. zone_id .. "' is not permitted by connection zone_allowlist",
        })
    end
    local zres, zerr = M._api.get_zone(conn, zone_id, deadline)
    if not zres then return zerr end
    if not zres.success or type(zres.result) ~= "table" then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Zone '" .. zone_id .. "' could not be verified against connection zone_allowlist",
        })
    end
    local zname = type((zres.result :: { [string]: any }).name) == "string" and ((zres.result :: { [string]: any }).name :: string) or nil
    if not zone_matches_allowlist(conn, zone_id, zname) then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Zone '" .. zone_id .. "' is not permitted by connection zone_allowlist",
        })
    end
    return nil
end

local function parse_positive_int(raw: any, label: string, max_val: number?): (number?, error?)
    local n = tonumber(raw)
    if type(raw) == "boolean" or not n or n ~= n or n == math.huge or n == -math.huge or n ~= math.floor(n) or n < 1 then
        return nil, errors.new({ kind = errors.INVALID, message = label .. " must be a positive integer" })
    end
    if max_val and n > max_val then
        return nil, errors.new({ kind = errors.INVALID, message = label .. " must be between 1 and " .. tostring(max_val) })
    end
    return math.floor(n), nil
end

local function pagination_params(a: { [string]: any }, max_per_page: number): ({ [string]: string? }?, error?)
    local params: { [string]: string? } = {}
    if a.page ~= nil then
        local p, p_err = parse_positive_int(a.page, "page", nil)
        if not p then return nil, p_err end
        params.page = tostring(p)
    end
    if a.per_page ~= nil then
        local pp, pp_err = parse_positive_int(a.per_page, "per_page", max_per_page)
        if not pp then return nil, pp_err end
        params.per_page = tostring(pp)
    end
    return params, nil
end

local function normalize_account(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = tostring(rt.id or ""),
        name = tostring(rt.name or rt.id or ""),
        type = type(rt.type) == "string" and rt.type or nil,
        created_on = type(rt.created_on) == "string" and rt.created_on or nil,
    }
end

local function normalize_bucket(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        name = tostring(rt.name or ""),
        creation_date = type(rt.creation_date) == "string" and rt.creation_date or nil,
        location = type(rt.location) == "string" and rt.location or nil,
        storage_class = type(rt.storage_class) == "string" and rt.storage_class or nil,
        jurisdiction = type(rt.jurisdiction) == "string" and rt.jurisdiction or nil,
    }
end

local function normalize_zone(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    local acct = type(rt.account) == "table" and (rt.account :: { [string]: any }) or nil
    local plan = type(rt.plan) == "table" and (rt.plan :: { [string]: any }) or nil
    return {
        id = tostring(rt.id or ""),
        name = tostring(rt.name or rt.id or ""),
        status = type(rt.status) == "string" and rt.status or nil,
        paused = rt.paused == true,
        type = type(rt.type) == "string" and rt.type or nil,
        account_id = acct and type(acct.id) == "string" and acct.id or nil,
        account_name = acct and type(acct.name) == "string" and acct.name or nil,
        name_servers = type(rt.name_servers) == "table" and rt.name_servers or nil,
        plan = plan and type(plan.name) == "string" and plan.name or nil,
        created_on = type(rt.created_on) == "string" and rt.created_on or nil,
        modified_on = type(rt.modified_on) == "string" and rt.modified_on or nil,
    }
end

local function normalize_dns_record(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = tostring(rt.id or ""),
        zone_id = type(rt.zone_id) == "string" and rt.zone_id or nil,
        zone_name = type(rt.zone_name) == "string" and rt.zone_name or nil,
        type = type(rt.type) == "string" and rt.type or nil,
        name = type(rt.name) == "string" and rt.name or nil,
        content = type(rt.content) == "string" and rt.content or nil,
        ttl = tonumber(rt.ttl),
        proxied = type(rt.proxied) == "boolean" and rt.proxied or nil,
        proxiable = type(rt.proxiable) == "boolean" and rt.proxiable or nil,
        priority = tonumber(rt.priority),
        comment = type(rt.comment) == "string" and rt.comment or nil,
        tags = type(rt.tags) == "table" and rt.tags or nil,
        data = type(rt.data) == "table" and rt.data or nil,
        created_on = type(rt.created_on) == "string" and rt.created_on or nil,
        modified_on = type(rt.modified_on) == "string" and rt.modified_on or nil,
    }
end

local function normalize_worker(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = tostring(rt.id or ""),
        etag = type(rt.etag) == "string" and rt.etag or nil,
        compatibility_date = type(rt.compatibility_date) == "string" and rt.compatibility_date or nil,
        usage_model = type(rt.usage_model) == "string" and rt.usage_model or nil,
        created_on = type(rt.created_on) == "string" and rt.created_on or nil,
        modified_on = type(rt.modified_on) == "string" and rt.modified_on or nil,
    }
end

local function normalize_kv_namespace(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = tostring(rt.id or ""),
        title = tostring(rt.title or rt.id or ""),
        supports_url_encoding = type(rt.supports_url_encoding) == "boolean" and rt.supports_url_encoding or nil,
    }
end

local function normalize_tunnel(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    local conns = type(rt.connections) == "table" and (rt.connections :: { any }) or {}
    return {
        id = tostring(rt.id or ""),
        name = tostring(rt.name or rt.id or ""),
        status = type(rt.status) == "string" and rt.status or nil,
        tun_type = type(rt.tun_type) == "string" and rt.tun_type or nil,
        account_tag = type(rt.account_tag) == "string" and rt.account_tag or nil,
        connection_count = #conns,
        created_at = type(rt.created_at) == "string" and rt.created_at or nil,
        deleted_at = type(rt.deleted_at) == "string" and rt.deleted_at or nil,
    }
end

local function verify_token_internal(conn: any, account_id_override: string?, deadline: string?): (any?, error?)
    local res, r_err = M._api.verify_user_token(conn, deadline)
    if not res then return nil, r_err end
    local aid = account_id_override or conn.account_id
    if not res.success and (res.status_code == 401 or res.status_code == 403) and type(aid) == "string" and aid ~= "" then
        local acct_res, a_err = M._api.verify_account_token(conn, aid, deadline)
        if not acct_res then return nil, a_err end
        if acct_res.success then
            res = acct_res
        end
    end
    if not res.success then return res, nil end
    local rt = type(res.result) == "table" and (res.result :: { [string]: any }) or {}
    return {
        success = true,
        token = {
            id = type(rt.id) == "string" and rt.id or nil,
            status = type(rt.status) == "string" and rt.status or nil,
            not_before = type(rt.not_before) == "string" and rt.not_before or nil,
            expires_on = type(rt.expires_on) == "string" and rt.expires_on or nil,
        },
        messages = res.messages,
    }, nil
end

function M.verify_token(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local aid: string? = nil
    if type(a.account_id) == "string" and trim(a.account_id) ~= "" then
        local valid_aid, a_err = url_guard.validate_account_id(a.account_id)
        if not valid_aid then return nil, a_err end
        aid = valid_aid
    end
    return verify_token_internal(conn, aid, deadline)
end

function M.test_connection(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end

    local tok_res, t_err = verify_token_internal(conn, nil, deadline)
    if not tok_res then return nil, t_err end
    if not tok_res.success then
        return { success = false, error = tostring(tok_res.error or "Cloudflare API token verification failed") }, nil
    end

    local token_status = type(tok_res.token) == "table" and (tok_res.token :: { [string]: any }).status or nil
    if type(token_status) ~= "string" or token_status ~= "active" then
        return {
            success = false,
            error = "Cloudflare API token is not active (status: " .. tostring(token_status or "missing") .. ")",
        }, nil
    end

    local accounts_accessible = false
    local account_count: number? = nil
    local checked_account_id: string? = conn.account_id
    local checked_account_name: string? = nil
    local warnings: { { reason: string, message: string } } = {}

    if type(conn.account_id) == "string" and conn.account_id ~= "" then
        local ares, a_err = M._api.get_account(conn, conn.account_id, deadline)
        if not ares then return nil, a_err end
        if ares.success then
            accounts_accessible = true
            account_count = 1
            local acct = normalize_account(ares.result)
            checked_account_id = acct.id ~= "" and acct.id or conn.account_id
            checked_account_name = acct.name
        elseif ares.status_code == 403 then
            warnings[#warnings + 1] = {
                reason = "missing_account_read_scope",
                message = "Token lacks Account:Read scope; account discovery skipped",
            }
        elseif ares.status_code == 404 then
            return { success = false, error = "Configured Cloudflare account_id was not found (HTTP 404)" }, nil
        else
            return { success = false, error = tostring(ares.error or "Cloudflare account verification failed") }, nil
        end
    else
        local lres, l_err = M._api.list_accounts(conn, { per_page = "20" }, deadline)
        if not lres then return nil, l_err end
        if lres.success then
            accounts_accessible = true
            local rows = type(lres.result) == "table" and (lres.result :: { any }) or {}
            account_count = #rows
            if #rows == 1 and type(rows[1]) == "table" then
                local acct = normalize_account(rows[1])
                checked_account_id = acct.id
                checked_account_name = acct.name
            end
        elseif lres.status_code == 403 then
            warnings[#warnings + 1] = {
                reason = "missing_account_read_scope",
                message = "Token lacks Account:Read scope; account discovery skipped",
            }
        else
            return { success = false, error = tostring(lres.error or "Cloudflare account verification failed") }, nil
        end
    end

    local out: { [string]: any } = {
        success = true,
        details = {
            access_mode = conn.access_mode,
            token = tok_res.token,
            accounts_accessible = accounts_accessible,
            account_count = account_count,
            account_id = checked_account_id,
            account_name = checked_account_name,
            zone_allowlist_count = conn.zone_allowlist.count,
            bucket_allowlist_count = conn.bucket_allowlist.count,
        },
    }
    if #warnings > 0 then
        out.warnings = warnings
    end
    return out, nil
end

local function list_accounts_with_conn(conn: any, a: { [string]: any }, deadline: string?): (any?, error?)
    local params, p_err = pagination_params(a, 50)
    if not params then return nil, p_err end
    local qp = params :: { [string]: string? }
    if type(a.name) == "string" and trim(a.name) ~= "" then
        qp.name = trim(a.name)
    end
    local res, r_err = M._api.list_accounts(conn, qp, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local out: { any } = {}
    if type(res.result) == "table" then
        for _, row in ipairs(res.result :: { any }) do
            if type(row) == "table" then out[#out + 1] = normalize_account(row) end
        end
    end
    return { success = true, accounts = out, result_info = res.result_info }, nil
end

function M.list_accounts(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    return list_accounts_with_conn(conn, a, deadline)
end

function M.get_account(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local aid, a_err = resolve_account_id(conn, a.account_id)
    if not aid then return nil, a_err end
    local res, r_err = M._api.get_account(conn, aid :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    return { success = true, account = normalize_account(res.result) }, nil
end

local function list_r2_buckets_with_conn(conn: any, a: { [string]: any }, deadline: string?): (any?, error?)
    local aid, a_err = resolve_account_id(conn, a.account_id)
    if not aid then return nil, a_err end
    local jurisdiction, j_err = url_guard.validate_r2_jurisdiction(a.jurisdiction)
    if j_err then return nil, j_err end

    local params: { [string]: string? } = {}
    if type(a.name_contains) == "string" and trim(a.name_contains) ~= "" then
        params.name_contains = trim(a.name_contains)
    end
    if type(a.cursor) == "string" and trim(a.cursor) ~= "" then
        params.cursor = trim(a.cursor)
    end
    if type(a.start_after) == "string" and trim(a.start_after) ~= "" then
        params.start_after = trim(a.start_after)
    end
    if a.per_page ~= nil then
        local pp, pp_err = parse_positive_int(a.per_page, "per_page", 1000)
        if not pp then return nil, pp_err end
        params.per_page = tostring(pp)
    end
    if a.direction == "asc" or a.direction == "desc" then
        params.direction = a.direction
    end
    if a.order == "name" then
        params.order = "name"
    end

    local res, r_err = M._api.list_r2_buckets(conn, aid :: string, params, jurisdiction, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    local rows: { any } = {}
    if type(res.result) == "table" then
        local rt = res.result :: { [string]: any }
        if type(rt.buckets) == "table" then
            rows = rt.buckets :: { any }
        elseif #res.result > 0 then
            rows = res.result :: { any }
        end
    end

    local out: { any } = {}
    local bl = conn.bucket_allowlist
    for _, row in ipairs(rows) do
        if type(row) == "table" then
            local b = normalize_bucket(row)
            if bl.count == 0 or bl.set[(b.name :: string):lower()] then
                out[#out + 1] = b
            end
        end
    end
    return { success = true, account_id = aid, buckets = out, result_info = res.result_info }, nil
end

function M.list_r2_buckets(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    return list_r2_buckets_with_conn(conn, a, deadline)
end

function M.get_r2_bucket(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local aid, a_err = resolve_account_id(conn, a.account_id)
    if not aid then return nil, a_err end
    local bname, b_err = url_guard.validate_bucket_name(a.bucket_name or a.name)
    if not bname then return nil, b_err end
    local bl_err = enforce_bucket_allowlist(conn, bname :: string)
    if bl_err then return nil, bl_err end
    local jurisdiction, j_err = url_guard.validate_r2_jurisdiction(a.jurisdiction)
    if j_err then return nil, j_err end

    local res, r_err = M._api.get_r2_bucket(conn, aid :: string, bname :: string, jurisdiction, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    return { success = true, account_id = aid, bucket = normalize_bucket(res.result) }, nil
end

function M.create_r2_bucket(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local aid, a_err = resolve_account_id(conn, a.account_id)
    if not aid then return nil, a_err end
    local bname, b_err = url_guard.validate_bucket_name(a.bucket_name or a.name)
    if not bname then return nil, b_err end
    local bl_err = enforce_bucket_allowlist(conn, bname :: string)
    if bl_err then return nil, bl_err end

    local loc, l_err = url_guard.validate_r2_location_hint(a.location_hint or a.locationHint)
    if l_err then return nil, l_err end
    local sc, s_err = url_guard.validate_r2_storage_class(a.storage_class or a.storageClass)
    if s_err then return nil, s_err end
    local jurisdiction, j_err = url_guard.validate_r2_jurisdiction(a.jurisdiction)
    if j_err then return nil, j_err end

    local payload: { [string]: any } = { name = bname }
    if loc then payload.locationHint = loc end
    if sc then payload.storageClass = sc end

    local res, r_err = M._api.create_r2_bucket(conn, aid :: string, payload, jurisdiction, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    return { success = true, account_id = aid, bucket = normalize_bucket(res.result) }, nil
end

function M.delete_r2_bucket(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, errors.new({ kind = errors.INVALID, message = "delete_r2_bucket is destructive and requires confirm=true" })
    end
    local aid, a_err = resolve_account_id(conn, a.account_id)
    if not aid then return nil, a_err end
    local bname, b_err = url_guard.validate_bucket_name(a.bucket_name or a.name)
    if not bname then return nil, b_err end
    local bl_err = enforce_bucket_allowlist(conn, bname :: string)
    if bl_err then return nil, bl_err end
    local jurisdiction, j_err = url_guard.validate_r2_jurisdiction(a.jurisdiction)
    if j_err then return nil, j_err end

    local res, r_err = M._api.delete_r2_bucket(conn, aid :: string, bname :: string, jurisdiction, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    return { success = true, account_id = aid, bucket_name = bname, deleted = true }, nil
end

function M.get_r2_bucket_cors(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local aid, a_err = resolve_account_id(conn, a.account_id)
    if not aid then return nil, a_err end
    local bname, b_err = url_guard.validate_bucket_name(a.bucket_name or a.name)
    if not bname then return nil, b_err end
    local bl_err = enforce_bucket_allowlist(conn, bname :: string)
    if bl_err then return nil, bl_err end
    local jurisdiction, j_err = url_guard.validate_r2_jurisdiction(a.jurisdiction)
    if j_err then return nil, j_err end

    local res, r_err = M._api.get_r2_bucket_cors(conn, aid :: string, bname :: string, jurisdiction, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local rules: { any } = {}
    if type(res.result) == "table" then
        local rt = res.result :: { [string]: any }
        if type(rt.rules) == "table" then
            rules = rt.rules :: { any }
        elseif #res.result > 0 then
            rules = res.result :: { any }
        end
    end
    return { success = true, account_id = aid, bucket_name = bname, rules = rules }, nil
end

local function is_dense_array(raw: any): boolean
    if type(raw) ~= "table" then return false end
    local tbl = raw :: { [any]: any }
    local n = #tbl
    if n == 0 then return false end
    local count = 0
    for k, _ in pairs(tbl) do
        count = count + 1
        if type(k) ~= "number" or k < 1 or k > n or k ~= math.floor(k) then
            return false
        end
    end
    return count == n
end

local function is_non_empty_string_array(raw: any): boolean
    if not is_dense_array(raw) then return false end
    for _, v in ipairs(raw :: { any }) do
        if type(v) ~= "string" or trim(v) == "" then
            return false
        end
    end
    return true
end

function M.put_r2_bucket_cors(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local aid, a_err = resolve_account_id(conn, a.account_id)
    if not aid then return nil, a_err end
    local bname, b_err = url_guard.validate_bucket_name(a.bucket_name or a.name)
    if not bname then return nil, b_err end
    local bl_err = enforce_bucket_allowlist(conn, bname :: string)
    if bl_err then return nil, bl_err end
    local jurisdiction, j_err = url_guard.validate_r2_jurisdiction(a.jurisdiction)
    if j_err then return nil, j_err end

    if not is_dense_array(a.rules) then
        return nil, errors.new({
            kind = errors.INVALID,
            message = "rules must be a non-empty array of R2 CORS rule objects; use delete_r2_bucket_cors to clear CORS rules",
        })
    end
    for i, rule in ipairs(a.rules :: { any }) do
        if type(rule) ~= "table" then
            return nil, errors.new({ kind = errors.INVALID, message = "CORS rule #" .. tostring(i) .. " must be an object" })
        end
        local rt = rule :: { [string]: any }
        local allowed = type(rt.allowed) == "table" and (rt.allowed :: { [string]: any }) or nil
        if not allowed or not is_non_empty_string_array(allowed.origins) or not is_non_empty_string_array(allowed.methods) then
            return nil, errors.new({
                kind = errors.INVALID,
                message = "CORS rule #" .. tostring(i) .. " must include non-empty string arrays allowed.origins and allowed.methods",
            })
        end
    end

    local res, r_err = M._api.put_r2_bucket_cors(conn, aid :: string, bname :: string, { rules = a.rules }, jurisdiction, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    return { success = true, account_id = aid, bucket_name = bname, updated = true, rules = a.rules }, nil
end

function M.delete_r2_bucket_cors(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, errors.new({ kind = errors.INVALID, message = "delete_r2_bucket_cors is destructive and requires confirm=true" })
    end
    local aid, a_err = resolve_account_id(conn, a.account_id)
    if not aid then return nil, a_err end
    local bname, b_err = url_guard.validate_bucket_name(a.bucket_name or a.name)
    if not bname then return nil, b_err end
    local bl_err = enforce_bucket_allowlist(conn, bname :: string)
    if bl_err then return nil, bl_err end
    local jurisdiction, j_err = url_guard.validate_r2_jurisdiction(a.jurisdiction)
    if j_err then return nil, j_err end

    local res, r_err = M._api.delete_r2_bucket_cors(conn, aid :: string, bname :: string, jurisdiction, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    return { success = true, account_id = aid, bucket_name = bname, deleted = true }, nil
end

function M.get_r2_bucket_lifecycle(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local aid, a_err = resolve_account_id(conn, a.account_id)
    if not aid then return nil, a_err end
    local bname, b_err = url_guard.validate_bucket_name(a.bucket_name or a.name)
    if not bname then return nil, b_err end
    local bl_err = enforce_bucket_allowlist(conn, bname :: string)
    if bl_err then return nil, bl_err end
    local jurisdiction, j_err = url_guard.validate_r2_jurisdiction(a.jurisdiction)
    if j_err then return nil, j_err end

    local res, r_err = M._api.get_r2_bucket_lifecycle(conn, aid :: string, bname :: string, jurisdiction, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local rules: { any } = {}
    if type(res.result) == "table" then
        local rt = res.result :: { [string]: any }
        if type(rt.rules) == "table" then
            rules = rt.rules :: { any }
        elseif #res.result > 0 then
            rules = res.result :: { any }
        end
    end
    return { success = true, account_id = aid, bucket_name = bname, rules = rules }, nil
end

function M.put_r2_bucket_lifecycle(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local aid, a_err = resolve_account_id(conn, a.account_id)
    if not aid then return nil, a_err end
    local bname, b_err = url_guard.validate_bucket_name(a.bucket_name or a.name)
    if not bname then return nil, b_err end
    local bl_err = enforce_bucket_allowlist(conn, bname :: string)
    if bl_err then return nil, bl_err end
    local jurisdiction, j_err = url_guard.validate_r2_jurisdiction(a.jurisdiction)
    if j_err then return nil, j_err end

    if not is_dense_array(a.rules) then
        return nil, errors.new({
            kind = errors.INVALID,
            message = "rules must be a non-empty array of R2 lifecycle rule objects; use delete_r2_bucket_lifecycle to clear lifecycle rules",
        })
    end
    for i, rule in ipairs(a.rules :: { any }) do
        if type(rule) ~= "table" then
            return nil, errors.new({ kind = errors.INVALID, message = "Lifecycle rule #" .. tostring(i) .. " must be an object" })
        end
        local rt = rule :: { [string]: any }
        if type(rt.id) ~= "string" or trim(rt.id) == "" then
            return nil, errors.new({ kind = errors.INVALID, message = "Lifecycle rule #" .. tostring(i) .. " must include a non-empty string id" })
        end
        if rt.enabled ~= nil and type(rt.enabled) ~= "boolean" then
            return nil, errors.new({ kind = errors.INVALID, message = "Lifecycle rule #" .. tostring(i) .. " enabled must be a boolean" })
        end
    end

    local res, r_err = M._api.put_r2_bucket_lifecycle(conn, aid :: string, bname :: string, { rules = a.rules }, jurisdiction, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    return { success = true, account_id = aid, bucket_name = bname, updated = true, rules = a.rules }, nil
end

function M.delete_r2_bucket_lifecycle(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, errors.new({ kind = errors.INVALID, message = "delete_r2_bucket_lifecycle is destructive and requires confirm=true" })
    end
    local aid, a_err = resolve_account_id(conn, a.account_id)
    if not aid then return nil, a_err end
    local bname, b_err = url_guard.validate_bucket_name(a.bucket_name or a.name)
    if not bname then return nil, b_err end
    local bl_err = enforce_bucket_allowlist(conn, bname :: string)
    if bl_err then return nil, bl_err end
    local jurisdiction, j_err = url_guard.validate_r2_jurisdiction(a.jurisdiction)
    if j_err then return nil, j_err end

    local res, r_err = M._api.put_r2_bucket_lifecycle(conn, aid :: string, bname :: string, { rules = {} }, jurisdiction, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    return { success = true, account_id = aid, bucket_name = bname, deleted = true }, nil
end

function M.get_r2_bucket_domains(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local aid, a_err = resolve_account_id(conn, a.account_id)
    if not aid then return nil, a_err end
    local bname, b_err = url_guard.validate_bucket_name(a.bucket_name or a.name)
    if not bname then return nil, b_err end
    local bl_err = enforce_bucket_allowlist(conn, bname :: string)
    if bl_err then return nil, bl_err end
    local jurisdiction, j_err = url_guard.validate_r2_jurisdiction(a.jurisdiction)
    if j_err then return nil, j_err end

    local cres, c_err = M._api.get_r2_bucket_custom_domains(conn, aid :: string, bname :: string, jurisdiction, deadline)
    if not cres then return nil, c_err end
    if not cres.success then return cres, nil end

    local custom_domains: { any } = {}
    if type(cres.result) == "table" then
        local crt = cres.result :: { [string]: any }
        if type(crt.domains) == "table" then
            custom_domains = crt.domains :: { any }
        elseif #cres.result > 0 then
            custom_domains = cres.result :: { any }
        end
    end

    local managed_domain: any = nil
    local mres, m_err = M._api.get_r2_bucket_managed_domain(conn, aid :: string, bname :: string, jurisdiction, deadline)
    if not mres then return nil, m_err end
    if not mres.success then
        if mres.status_code ~= 404 then
            return mres, nil
        end
    elseif type(mres.result) == "table" then
        local mrt = mres.result :: { [string]: any }
        managed_domain = {
            bucket_id = type(mrt.bucketId) == "string" and mrt.bucketId or nil,
            domain = type(mrt.domain) == "string" and mrt.domain or nil,
            enabled = mrt.enabled == true,
        }
    end

    return {
        success = true,
        account_id = aid,
        bucket_name = bname,
        custom_domains = custom_domains,
        managed_domain = managed_domain,
    }, nil
end

local function list_zones_with_conn(conn: any, a: { [string]: any }, deadline: string?): (any?, error?)
    local params, p_err = pagination_params(a, 50)
    if not params then return nil, p_err end
    local qp = params :: { [string]: string? }
    if type(a.name) == "string" and trim(a.name) ~= "" then
        qp.name = trim(a.name)
    end
    if type(a.status) == "string" and trim(a.status) ~= "" then
        qp.status = trim(a.status)
    end
    if type(a.account_id) == "string" and trim(a.account_id) ~= "" then
        local aid, a_err = url_guard.validate_account_id(a.account_id)
        if not aid then return nil, a_err end
        qp["account.id"] = aid
    end

    local res, r_err = M._api.list_zones(conn, qp, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    local out: { any } = {}
    if type(res.result) == "table" then
        for _, row in ipairs(res.result :: { any }) do
            if type(row) == "table" then
                local z = normalize_zone(row)
                if zone_matches_allowlist(conn, z.id, z.name) then
                    out[#out + 1] = z
                end
            end
        end
    end
    return { success = true, zones = out, result_info = res.result_info }, nil
end

function M.list_zones(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    return list_zones_with_conn(conn, a, deadline)
end

function M.get_zone(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local zid, z_err = url_guard.validate_zone_id(a.zone_id)
    if not zid then return nil, z_err end

    local zl = conn.zone_allowlist
    if zl.count > 0 and not zl.ids[zid :: string] and not zl.has_names then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Zone '" .. (zid :: string) .. "' is not permitted by connection zone_allowlist",
        })
    end

    local res, r_err = M._api.get_zone(conn, zid :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local z = normalize_zone(res.result)
    if not zone_matches_allowlist(conn, z.id, z.name) then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Zone '" .. (zid :: string) .. "' is not permitted by connection zone_allowlist",
        })
    end
    return { success = true, zone = z }, nil
end

function M.list_dns_records(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local zid, z_err = url_guard.validate_zone_id(a.zone_id)
    if not zid then return nil, z_err end
    local al_err = enforce_zone_allowlist(conn, zid :: string, deadline)
    if al_err then return nil, al_err end

    local params, p_err = pagination_params(a, 5000)
    if not params then return nil, p_err end
    local qp = params :: { [string]: string? }
    if type(a.type) == "string" and trim(a.type) ~= "" then
        local rtype, t_err = url_guard.validate_dns_record_type(a.type)
        if not rtype then return nil, t_err end
        qp.type = rtype
    end
    if type(a.name) == "string" and trim(a.name) ~= "" then
        qp.name = trim(a.name)
    end
    if type(a.content) == "string" and trim(a.content) ~= "" then
        qp.content = trim(a.content)
    end
    if type(a.proxied) == "boolean" then
        qp.proxied = a.proxied and "true" or "false"
    end

    local res, r_err = M._api.list_dns_records(conn, zid :: string, qp, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    local out: { any } = {}
    if type(res.result) == "table" then
        for _, row in ipairs(res.result :: { any }) do
            if type(row) == "table" then out[#out + 1] = normalize_dns_record(row) end
        end
    end
    return { success = true, zone_id = zid, records = out, result_info = res.result_info }, nil
end

function M.get_dns_record(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local zid, z_err = url_guard.validate_zone_id(a.zone_id)
    if not zid then return nil, z_err end
    local rid, r_err = url_guard.validate_record_id(a.record_id)
    if not rid then return nil, r_err end
    local al_err = enforce_zone_allowlist(conn, zid :: string, deadline)
    if al_err then return nil, al_err end

    local res, api_err = M._api.get_dns_record(conn, zid :: string, rid :: string, deadline)
    if not res then return nil, api_err end
    if not res.success then return res, nil end
    return { success = true, zone_id = zid, record = normalize_dns_record(res.result) }, nil
end

local function validate_ttl(raw: any): (number?, error?)
    if raw == nil then return nil, nil end
    local n = tonumber(raw)
    if type(raw) == "boolean" or not n or n ~= n or n == math.huge or n == -math.huge or n ~= math.floor(n) then
        return nil, errors.new({ kind = errors.INVALID, message = "DNS ttl must be an integer (1 for automatic, or 60-86400 seconds)" })
    end
    local v = math.floor(n)
    if v ~= 1 and (v < 60 or v > 86400) then
        return nil, errors.new({ kind = errors.INVALID, message = "DNS ttl must be 1 (automatic) or between 60 and 86400 seconds" })
    end
    return v, nil
end

local function validate_priority(raw: any): (number?, error?)
    if raw == nil then return nil, nil end
    local n = tonumber(raw)
    if type(raw) == "boolean" or not n or n ~= n or n == math.huge or n == -math.huge or n ~= math.floor(n) then
        return nil, errors.new({ kind = errors.INVALID, message = "DNS priority must be an integer between 0 and 65535" })
    end
    local v = math.floor(n)
    if v < 0 or v > 65535 then
        return nil, errors.new({ kind = errors.INVALID, message = "DNS priority must be between 0 and 65535" })
    end
    return v, nil
end

local function validate_dns_tags(raw: any): ({ string }?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "DNS tags must be an array of strings" })
    end
    local tbl = raw :: { [any]: any }
    local n = #tbl
    local count = 0
    for k, v in pairs(tbl) do
        count = count + 1
        if type(k) ~= "number" or k < 1 or k > n or k ~= math.floor(k) or type(v) ~= "string" then
            return nil, errors.new({ kind = errors.INVALID, message = "DNS tags must be an array of strings" })
        end
    end
    if count ~= n then
        return nil, errors.new({ kind = errors.INVALID, message = "DNS tags must be an array of strings" })
    end
    local out: { string } = {}
    for i = 1, n do
        out[i] = tbl[i] :: string
    end
    return out, nil
end

function M.create_dns_record(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local zid, z_err = url_guard.validate_zone_id(a.zone_id)
    if not zid then return nil, z_err end
    local al_err = enforce_zone_allowlist(conn, zid :: string, deadline)
    if al_err then return nil, al_err end

    local rtype, t_err = url_guard.validate_dns_record_type(a.type)
    if not rtype then return nil, t_err end
    local rname, n_err = url_guard.validate_dns_name(a.name)
    if not rname then return nil, n_err end

    if a.content ~= nil and (type(a.content) ~= "string" or trim(a.content) == "") then
        return nil, errors.new({ kind = errors.INVALID, message = "DNS record content must be a non-empty string" })
    end
    if a.data ~= nil and type(a.data) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "DNS record data must be an object" })
    end
    if a.proxied ~= nil and type(a.proxied) ~= "boolean" then
        return nil, errors.new({ kind = errors.INVALID, message = "DNS proxied must be a boolean" })
    end
    if a.comment ~= nil and type(a.comment) ~= "string" then
        return nil, errors.new({ kind = errors.INVALID, message = "DNS comment must be a string" })
    end

    local has_content = type(a.content) == "string" and trim(a.content) ~= ""
    local has_data = type(a.data) == "table"
    if not has_content and not has_data then
        return nil, errors.new({ kind = errors.INVALID, message = "DNS record content (or structured data) is required" })
    end

    local ttl, ttl_err = validate_ttl(a.ttl)
    if ttl_err then return nil, ttl_err end
    local priority, prio_err = validate_priority(a.priority)
    if prio_err then return nil, prio_err end
    local tags, tags_err = validate_dns_tags(a.tags)
    if tags_err then return nil, tags_err end

    local payload: { [string]: any } = {
        type = rtype,
        name = rname,
    }
    if has_content then payload.content = trim(a.content) end
    if has_data then payload.data = a.data end
    if ttl ~= nil then payload.ttl = ttl end
    if a.proxied ~= nil then payload.proxied = a.proxied end
    if priority ~= nil then payload.priority = priority end
    if a.comment ~= nil then payload.comment = a.comment end
    if tags ~= nil then payload.tags = tags end

    local res, api_err = M._api.create_dns_record(conn, zid :: string, payload, deadline)
    if not res then return nil, api_err end
    if not res.success then return res, nil end
    return { success = true, zone_id = zid, record = normalize_dns_record(res.result) }, nil
end

function M.update_dns_record(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local zid, z_err = url_guard.validate_zone_id(a.zone_id)
    if not zid then return nil, z_err end
    local rid, r_err = url_guard.validate_record_id(a.record_id)
    if not rid then return nil, r_err end
    local al_err = enforce_zone_allowlist(conn, zid :: string, deadline)
    if al_err then return nil, al_err end

    local payload: { [string]: any } = {}
    local count = 0
    if a.type ~= nil then
        local rtype, t_err = url_guard.validate_dns_record_type(a.type)
        if not rtype then return nil, t_err end
        payload.type = rtype
        count = count + 1
    end
    if a.name ~= nil then
        local rname, n_err = url_guard.validate_dns_name(a.name)
        if not rname then return nil, n_err end
        payload.name = rname
        count = count + 1
    end
    if a.content ~= nil then
        if type(a.content) ~= "string" or trim(a.content) == "" then
            return nil, errors.new({ kind = errors.INVALID, message = "DNS record content must be a non-empty string" })
        end
        payload.content = trim(a.content)
        count = count + 1
    end
    if a.data ~= nil then
        if type(a.data) ~= "table" then
            return nil, errors.new({ kind = errors.INVALID, message = "DNS record data must be an object" })
        end
        payload.data = a.data
        count = count + 1
    end
    if a.ttl ~= nil then
        local ttl, ttl_err = validate_ttl(a.ttl)
        if ttl_err then return nil, ttl_err end
        payload.ttl = ttl
        count = count + 1
    end
    if a.proxied ~= nil then
        if type(a.proxied) ~= "boolean" then
            return nil, errors.new({ kind = errors.INVALID, message = "DNS proxied must be a boolean" })
        end
        payload.proxied = a.proxied
        count = count + 1
    end
    if a.priority ~= nil then
        local priority, prio_err = validate_priority(a.priority)
        if prio_err then return nil, prio_err end
        payload.priority = priority
        count = count + 1
    end
    if a.comment ~= nil then
        if type(a.comment) ~= "string" then
            return nil, errors.new({ kind = errors.INVALID, message = "DNS comment must be a string" })
        end
        payload.comment = a.comment
        count = count + 1
    end
    if a.tags ~= nil then
        local tags, tags_err = validate_dns_tags(a.tags)
        if tags_err then return nil, tags_err end
        payload.tags = tags
        count = count + 1
    end

    if count == 0 then
        return nil, errors.new({ kind = errors.INVALID, message = "At least one DNS record field must be provided for update" })
    end

    local res, api_err = M._api.update_dns_record(conn, zid :: string, rid :: string, payload, a.replace == true, deadline)
    if not res then return nil, api_err end
    if not res.success then return res, nil end
    return { success = true, zone_id = zid, record = normalize_dns_record(res.result) }, nil
end

function M.delete_dns_record(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, errors.new({ kind = errors.INVALID, message = "delete_dns_record is destructive and requires confirm=true" })
    end
    local zid, z_err = url_guard.validate_zone_id(a.zone_id)
    if not zid then return nil, z_err end
    local rid, r_err = url_guard.validate_record_id(a.record_id)
    if not rid then return nil, r_err end
    local al_err = enforce_zone_allowlist(conn, zid :: string, deadline)
    if al_err then return nil, al_err end

    local res, api_err = M._api.delete_dns_record(conn, zid :: string, rid :: string, deadline)
    if not res then return nil, api_err end
    if not res.success then return res, nil end
    return { success = true, zone_id = zid, record_id = rid, deleted = true }, nil
end

local function validate_purge_list(raw: any, label: string): ({ string }?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = label .. " must be an array of strings" })
    end
    if next(raw :: { [any]: any }) == nil then return nil, nil end
    if not is_dense_array(raw) then
        return nil, errors.new({ kind = errors.INVALID, message = label .. " must be a dense array of strings" })
    end
    local items = raw :: { any }
    if #items > 500 then
        return nil, errors.new({ kind = errors.INVALID, message = label .. " cannot exceed 500 entries per purge request" })
    end
    local out: { string } = {}
    for _, v in ipairs(items) do
        if type(v) ~= "string" then
            return nil, errors.new({ kind = errors.INVALID, message = label .. " entries must be strings" })
        end
        local s = trim(v)
        if s == "" or s:find("[%c]") then
            return nil, errors.new({ kind = errors.INVALID, message = label .. " contains an empty or invalid entry" })
        end
        out[#out + 1] = s
    end
    return out, nil
end

function M.purge_cache(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, errors.new({ kind = errors.INVALID, message = "purge_cache is destructive and requires confirm=true" })
    end
    local zid, z_err = url_guard.validate_zone_id(a.zone_id)
    if not zid then return nil, z_err end
    local al_err = enforce_zone_allowlist(conn, zid :: string, deadline)
    if al_err then return nil, al_err end

    local payload: { [string]: any } = {}
    local has_target = false

    if a.purge_everything == true then
        if a.files ~= nil or a.tags ~= nil or a.hosts ~= nil or a.prefixes ~= nil then
            return nil, errors.new({
                kind = errors.INVALID,
                message = "purge_everything=true is mutually exclusive with files, tags, hosts, and prefixes",
            })
        end
        payload.purge_everything = true
        has_target = true
    else
        local files, f_err = validate_purge_list(a.files, "files")
        if f_err then return nil, f_err end
        if files then payload.files = files; has_target = true end

        local tags, t_err = validate_purge_list(a.tags, "tags")
        if t_err then return nil, t_err end
        if tags then payload.tags = tags; has_target = true end

        local hosts, h_err = validate_purge_list(a.hosts, "hosts")
        if h_err then return nil, h_err end
        if hosts then payload.hosts = hosts; has_target = true end

        local prefixes, p_err = validate_purge_list(a.prefixes, "prefixes")
        if p_err then return nil, p_err end
        if prefixes then payload.prefixes = prefixes; has_target = true end
    end

    if not has_target then
        return nil, errors.new({
            kind = errors.INVALID,
            message = "purge_cache requires purge_everything=true or at least one non-empty target list (files, tags, hosts, or prefixes)",
        })
    end

    local res, api_err = M._api.purge_cache(conn, zid :: string, payload, deadline)
    if not res then return nil, api_err end
    if not res.success then return res, nil end
    return {
        success = true,
        zone_id = zid,
        purged = true,
        purge_everything = payload.purge_everything == true,
    }, nil
end

function M.list_workers(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local aid, a_err = resolve_account_id(conn, a.account_id)
    if not aid then return nil, a_err end

    local res, r_err = M._api.list_workers(conn, aid :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local out: { any } = {}
    if type(res.result) == "table" then
        for _, row in ipairs(res.result :: { any }) do
            if type(row) == "table" then out[#out + 1] = normalize_worker(row) end
        end
    end
    return { success = true, account_id = aid, workers = out }, nil
end

function M.list_kv_namespaces(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local aid, a_err = resolve_account_id(conn, a.account_id)
    if not aid then return nil, a_err end

    local params, p_err = pagination_params(a, 1000)
    if not params then return nil, p_err end
    local qp = params :: { [string]: string? }
    if a.order == "id" or a.order == "title" then qp.order = a.order end
    if a.direction == "asc" or a.direction == "desc" then qp.direction = a.direction end

    local res, r_err = M._api.list_kv_namespaces(conn, aid :: string, qp, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local out: { any } = {}
    if type(res.result) == "table" then
        for _, row in ipairs(res.result :: { any }) do
            if type(row) == "table" then out[#out + 1] = normalize_kv_namespace(row) end
        end
    end
    return { success = true, account_id = aid, namespaces = out, result_info = res.result_info }, nil
end

function M.list_tunnels(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local aid, a_err = resolve_account_id(conn, a.account_id)
    if not aid then return nil, a_err end

    local params, p_err = pagination_params(a, 100)
    if not params then return nil, p_err end
    local qp = params :: { [string]: string? }
    if type(a.name) == "string" and trim(a.name) ~= "" then qp.name = trim(a.name) end
    if type(a.status) == "string" and trim(a.status) ~= "" then qp.status = trim(a.status) end
    if type(a.is_deleted) == "boolean" then qp.is_deleted = a.is_deleted and "true" or "false" end

    local res, r_err = M._api.list_tunnels(conn, aid :: string, qp, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local out: { any } = {}
    if type(res.result) == "table" then
        for _, row in ipairs(res.result :: { any }) do
            if type(row) == "table" then out[#out + 1] = normalize_tunnel(row) end
        end
    end
    return { success = true, account_id = aid, tunnels = out, result_info = res.result_info }, nil
end

local MAX_DISCOVER_R2_ACCOUNTS = 10

local function normalize_discover_type(raw: any): (string?, boolean)
    if raw == nil or raw == "" then return nil, true end
    if type(raw) ~= "string" then return nil, false end
    local v = trim(raw):lower()
    if v == "" then return nil, true end
    if v == "account" or v == "cloudflare_account" then return "account", true end
    if v == "zone" or v == "cloudflare_zone" then return "zone", true end
    if v == "r2_bucket" or v == "cloudflare_r2_bucket" then return "r2_bucket", true end
    return v, false
end

local function matches_query(row: { [string]: any }, q_lower: string): boolean
    if q_lower == "" then return true end
    local name_l = tostring(row.name or ""):lower()
    local id_l = tostring(row.id or ""):lower()
    return name_l:find(q_lower, 1, true) ~= nil or id_l:find(q_lower, 1, true) ~= nil
end

-- Zones carry total_pages, accounts only total_count, R2 buckets a cursor.
local function list_every_page(
    list_page: (any, { [string]: any }, string?) -> (any?, error?),
    conn: any,
    args: { [string]: any },
    field: string,
    deadline: string?
): (any?, error?)
    local rows: { any } = {}
    while true do
        local res, err = list_page(conn, args, deadline)
        if not res then return nil, err end
        if not res.success then return res, nil end
        for _, row in ipairs(res[field]) do
            rows[#rows + 1] = row
        end

        local info = type(res.result_info) == "table" and (res.result_info :: { [string]: any }) or {}
        local page = tonumber(info.page)
        local total_pages = tonumber(info.total_pages)
        local total_count = tonumber(info.total_count)
        local per_page = tonumber(info.per_page)
        if not total_pages and total_count and per_page and per_page > 0 then
            total_pages = math.ceil(total_count / per_page)
        end

        if type(info.cursor) == "string" and info.cursor ~= "" then
            args.cursor = info.cursor
        elseif page and total_pages and page < total_pages then
            args.page = page + 1
        else
            return { success = true, [field] = rows }, nil
        end
    end
end

function M.discover_resources(connection_id: any, args_or_deadline: any?, maybe_deadline: string?): (any?, error?)
    local a: { [string]: any } = {}
    local deadline: string? = maybe_deadline
    if type(args_or_deadline) == "string" then
        deadline = args_or_deadline
    elseif type(args_or_deadline) == "table" then
        a = args_or_deadline :: { [string]: any }
    end

    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end

    local kind, kind_ok = normalize_discover_type(a.type)
    if not kind_ok then
        return { success = true, resources = {} }, nil
    end

    local parent_id: string? = nil
    if type(a.parent_id) == "string" and trim(a.parent_id) ~= "" then
        local pid, p_err = url_guard.validate_account_id(a.parent_id, "parent_id")
        if not pid then
            return { success = false, error = tostring(p_err) }, nil
        end
        parent_id = pid
    end

    local limit: number? = nil
    if a.limit ~= nil then
        local lim, l_err = parse_positive_int(a.limit, "limit", 1000)
        if not lim then
            return { success = false, error = tostring(l_err) }, nil
        end
        limit = lim
    end

    local q_lower = type(a.q) == "string" and trim(a.q):lower() or ""

    local want_accounts = (kind == nil or kind == "account") and parent_id == nil
    local want_zones = (kind == nil or kind == "zone")
    local want_r2 = (kind == nil or kind == "r2_bucket")

    local resources: { any } = {}
    local succeeded = 0
    local forbidden_count = 0
    local r2_account_ids: { string } = {}
    local seen_r2_accts: { [string]: boolean } = {}

    local function add_r2_account(aid: string?)
        if type(aid) == "string" and aid ~= "" and not seen_r2_accts[aid] and #r2_account_ids < MAX_DISCOVER_R2_ACCOUNTS then
            seen_r2_accts[aid] = true
            r2_account_ids[#r2_account_ids + 1] = aid
        end
    end

    if parent_id then
        add_r2_account(parent_id)
    elseif type(conn.account_id) == "string" and conn.account_id ~= "" then
        add_r2_account(conn.account_id)
    end

    local need_accounts_probe = want_accounts or (want_r2 and #r2_account_ids == 0)
    if need_accounts_probe then
        local accts_res, a_err = list_every_page(list_accounts_with_conn, conn, { per_page = 50 }, "accounts", deadline)
        if not accts_res then return nil, a_err end
        if accts_res.success then
            succeeded = succeeded + 1
            for _, acct in ipairs(accts_res.accounts or {}) do
                if want_accounts then
                    local row = {
                        type = "cloudflare_account",
                        id = acct.id,
                        name = acct.name,
                        selectable = true,
                    }
                    if matches_query(row, q_lower) then
                        resources[#resources + 1] = row
                    end
                end
                if want_r2 and not parent_id and (type(conn.account_id) ~= "string" or conn.account_id == "") then
                    add_r2_account(acct.id)
                end
            end
        elseif accts_res.status_code == 403 then
            forbidden_count = forbidden_count + 1
        else
            return { success = false, error = tostring(accts_res.error or "Failed to discover Cloudflare accounts") }, nil
        end
    end

    if want_zones then
        local zone_args: { [string]: any } = { per_page = 50 }
        if parent_id then zone_args.account_id = parent_id end
        local zones_res, z_err = list_every_page(list_zones_with_conn, conn, zone_args, "zones", deadline)
        if not zones_res then return nil, z_err end
        if zones_res.success then
            succeeded = succeeded + 1
            for _, z in ipairs(zones_res.zones or {}) do
                local row: { [string]: any } = {
                    type = "cloudflare_zone",
                    id = z.id,
                    name = z.name,
                    selectable = true,
                    status = z.status,
                }
                if type(z.account_id) == "string" and z.account_id ~= "" then
                    row.parent_id = z.account_id
                end
                if matches_query(row, q_lower) then
                    resources[#resources + 1] = row
                end
            end
        elseif zones_res.status_code == 403 then
            forbidden_count = forbidden_count + 1
        else
            return { success = false, error = tostring(zones_res.error or "Failed to discover Cloudflare zones") }, nil
        end
    end

    if want_r2 and #r2_account_ids > 0 then
        for _, aid in ipairs(r2_account_ids) do
            local r2_res, r2_err = list_every_page(list_r2_buckets_with_conn, conn, { account_id = aid, per_page = 1000 }, "buckets", deadline)
            if not r2_res then return nil, r2_err end
            if r2_res.success then
                succeeded = succeeded + 1
                for _, b in ipairs(r2_res.buckets or {}) do
                    local row = {
                        type = "cloudflare_r2_bucket",
                        id = b.name,
                        name = b.name,
                        parent_id = aid,
                        selectable = true,
                        account_id = aid,
                        location = b.location,
                    }
                    if matches_query(row, q_lower) then
                        resources[#resources + 1] = row
                    end
                end
            elseif r2_res.status_code == 403 then
                forbidden_count = forbidden_count + 1
            else
                return { success = false, error = tostring(r2_res.error or "Failed to discover Cloudflare R2 buckets") }, nil
            end
        end
    end

    if succeeded == 0 and forbidden_count > 0 then
        return {
            success = false,
            error = "Cloudflare API token lacks read permissions for accounts, zones, and R2 buckets (HTTP 403)",
        }, nil
    end

    if limit and #resources > limit then
        local trimmed: { any } = {}
        for i = 1, limit do
            trimmed[i] = resources[i]
        end
        resources = trimmed
    end

    return { success = true, resources = resources }, nil
end

return M
