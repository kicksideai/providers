-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data:pullable and reconcile.pull_keys implementation for all 3
-- Figma sources:
--   1. figma_project_files   (fixed-width UTC RFC3339NANO last_modified source_version + seen_at_wm + pull_keys)
--   2. figma_file_comments   (deterministic created_at/resolved_at watermark + seen_at_wm + allowed_file_keys + pull_keys)
--   3. figma_team_components (paginated GET /v1/teams/{team_id}/components via page_size + after cursor + pull_keys)

local ctx = require("ctx")
local time = require("time")
local service = require("service")
local url_guard = require("url_guard")

local M = {}
M._service = service
M._ctx = ctx

local DEFAULT_LIMIT = 100
local MAX_LIMIT = 1000
local MAX_SEEN_MAP = 5000
local EMPTY_PAGE_RETRY_MS = 250
local FIXED_RFC3339NANO_UTC = "2006-01-02T15:04:05.000000000Z"

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

function M.normalize_rfc3339nano_utc(raw: any): string?
    if type(raw) ~= "string" then return nil end
    local s = trim(raw)
    if s == "" then return nil end
    local parsed, err = time.parse(time.RFC3339NANO, s)
    if err or not parsed then
        parsed, err = time.parse(time.RFC3339, s)
    end
    if not err and parsed then
        return parsed:utc():format(FIXED_RFC3339NANO_UTC)
    end
    return nil
end

local function data_failure(
    code: string,
    message: string,
    retriable: boolean,
    scope: string,
    retry_after_ms: number?,
    provider_code: string?
): { [string]: any }
    local err_obj: { [string]: any } = {
        code = code,
        message = tostring(message),
        retriable = retriable,
        scope = scope,
    }
    if code == "auth_expired" then err_obj.auth_expired = true end
    if type(provider_code) == "string" and provider_code ~= "" then
        err_obj.provider_code = provider_code
    end
    if type(retry_after_ms) == "number" and retry_after_ms >= 0 then
        err_obj.retry_after_ms = math.floor(retry_after_ms)
    end
    return { success = false, error = err_obj }
end

local function failure_from_api(res: any, action: string): { [string]: any }
    local r = type(res) == "table" and (res :: { [string]: any }) or {}
    local status = tonumber(r.status_code) or 0
    local msg = action .. ": " .. tostring(r.error or "Figma request failed")
    local retry_ms = tonumber(r.retry_after_ms)
    local pcode = type(r.provider_code) == "string" and r.provider_code or nil
    if r.error_kind == "needs_reauth" or status == 401 then
        return data_failure("auth_expired", msg, false, "connection", nil, pcode)
    end
    if r.error_kind == "invalid_response" then
        return data_failure("provider_unavailable", msg, true, "provider", retry_ms, pcode)
    end
    if r.error_kind == "rate_limited" or status == 429 then
        return data_failure("rate_limited", msg, true, "provider", retry_ms or 1000, pcode)
    end
    if status == 400 or status == 422 then return data_failure("invalid_request", msg, false, "flow", nil, pcode) end
    if status == 403 then return data_failure("permission_denied", msg, false, "flow", nil, pcode) end
    if status == 404 then return data_failure("not_found", msg, false, "flow", nil, pcode) end
    if status >= 500 or status == 0 then return data_failure("provider_unavailable", msg, true, "provider", retry_ms, pcode) end
    return data_failure("provider_error", msg, true, "provider", retry_ms, pcode)
end

-- Passes capacity-scoped errors.RATE_LIMITED and PERMISSION_DENIED through cleanly.
local function map_service_error(err: error): (any?, error?)
    if errors.is(err, errors.PERMISSION_DENIED) then
        local det = err:details()
        if type(det) == "table" then
            local code = (det :: { [string]: any }).code
            if code == "needs_reauth" then
                return data_failure("auth_expired", tostring(err), false, "connection"), nil
            end
            if code == "file_key_not_allowed" then
                return data_failure("permission_denied", tostring(err), false, "flow"), nil
            end
        end
        return nil, err
    end
    if errors.is(err, errors.RATE_LIMITED) then return nil, err end
    if errors.is(err, errors.NOT_FOUND) then return data_failure("not_found", tostring(err), false, "connection"), nil end
    if errors.is(err, errors.INVALID) then return data_failure("invalid_config", tostring(err), false, "flow"), nil end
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
    if type(raw) == "boolean" or n ~= n or n < 1 then return DEFAULT_LIMIT end
    if n > MAX_LIMIT then return MAX_LIMIT end
    return math.floor(n)
end

local function parse_seen_map(raw: any, label: string): ({ [string]: string }?, string?)
    local out: { [string]: string } = {}
    if raw == nil then return out, nil end
    if type(raw) ~= "table" then
        return nil, label .. " must be an object"
    end
    local count = 0
    for k, v in pairs(raw :: { [any]: any }) do
        count = count + 1
        if count > MAX_SEEN_MAP then
            return nil, label .. " exceeds maximum size of " .. tostring(MAX_SEEN_MAP)
        end
        if type(k) ~= "string" or k == "" then
            return nil, label .. " keys must be non-empty strings"
        end
        if type(v) ~= "string" then
            return nil, label .. " values must be strings"
        end
        out[k] = v
    end
    return out, nil
end

local function put_seen_bounded(map: { [string]: string }, k: string, v: string)
    if map[k] ~= nil then
        if v > map[k] then map[k] = v end
        return
    end
    local count = 0
    for _ in pairs(map) do count = count + 1 end
    if count < MAX_SEEN_MAP then
        map[k] = v
    end
end

-- ─── 1. figma_project_files ─────────────────────────────────────────────

local function collect_project_files(
    svc: any,
    conn_id: string,
    config: { [string]: any },
    deadline: string?
): ({ { [string]: any } }?, any?, error?)
    local project_id_raw = trim(config.project_id)
    local team_id_raw = trim(config.team_id)

    local rows: { { [string]: any } } = {}
    local seen_keys: { [string]: boolean } = {}

    if project_id_raw ~= "" then
        local pid, p_err = url_guard.validate_project_id(project_id_raw, "config.project_id")
        if not pid then
            return nil, data_failure("invalid_config", tostring(p_err), false, "flow"), nil
        end
        local res, err = svc.list_project_files(conn_id, { project_id = pid }, deadline)
        if err then
            local f, ferr = map_service_error(err)
            return nil, f, ferr
        end
        if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
            return nil, failure_from_api(res, "list Figma project files"), nil
        end
        local rt = res :: { [string]: any }
        for _, f in ipairs((rt.files or {}) :: { any }) do
            if type(f) == "table" and type((f :: { [string]: any }).key) == "string" then
                local ft = f :: { [string]: any }
                local fk = ft.key :: string
                if not seen_keys[fk] then
                    seen_keys[fk] = true
                    rows[#rows + 1] = {
                        file_key = fk,
                        name = ft.name,
                        project_id = pid,
                        project_name = rt.project_name,
                        team_id = nil,
                        last_modified = ft.last_modified,
                        thumbnail_url = ft.thumbnail_url,
                    }
                end
            end
        end
        return rows, nil, nil
    end

    -- Team mode: list projects in team_id (or connection default_team_id) then list files per project
    local team_arg: { [string]: any } = {}
    if team_id_raw ~= "" then
        local tid, t_err = url_guard.validate_team_id(team_id_raw, "config.team_id")
        if not tid then
            return nil, data_failure("invalid_config", tostring(t_err), false, "flow"), nil
        end
        team_arg.team_id = tid
    end
    local p_res, p_err = svc.list_team_projects(conn_id, team_arg, deadline)
    if p_err then
        local f, ferr = map_service_error(p_err)
        return nil, f, ferr
    end
    if type(p_res) ~= "table" or (p_res :: { [string]: any }).success ~= true then
        return nil, failure_from_api(p_res, "list Figma team projects"), nil
    end
    local prt = p_res :: { [string]: any }
    local resolved_team_id = tostring(prt.team_id or "")
    local projects = (prt.projects or {}) :: { any }
    table.sort(projects, function(a: any, b: any): boolean
        return tostring((a :: { [string]: any }).id or "") < tostring((b :: { [string]: any }).id or "")
    end)

    for _, proj in ipairs(projects) do
        local pt = type(proj) == "table" and (proj :: { [string]: any }) or nil
        local pid = pt and (url_guard.id_to_string(pt.id) or "") or ""
        if pid ~= "" then
            local f_res, f_err = svc.list_project_files(conn_id, { project_id = pid }, deadline)
            if f_err then
                local f, ferr = map_service_error(f_err)
                return nil, f, ferr
            end
            if type(f_res) ~= "table" or (f_res :: { [string]: any }).success ~= true then
                return nil, failure_from_api(f_res, "list Figma project files for project " .. pid), nil
            end
            local frt = f_res :: { [string]: any }
            for _, f in ipairs((frt.files or {}) :: { any }) do
                if type(f) == "table" and type((f :: { [string]: any }).key) == "string" then
                    local ft = f :: { [string]: any }
                    local fk = ft.key :: string
                    if not seen_keys[fk] then
                        seen_keys[fk] = true
                        rows[#rows + 1] = {
                            file_key = fk,
                            name = ft.name,
                            project_id = pid,
                            project_name = pt and pt.name or frt.project_name,
                            team_id = resolved_team_id ~= "" and resolved_team_id or nil,
                            last_modified = ft.last_modified,
                            thumbnail_url = ft.thumbnail_url,
                        }
                    end
                end
            end
        end
    end

    return rows, nil, nil
end

local function file_item_identity(file_key: string, norm_ts: string?): (string, string, string)
    local item_key = "figma:file:" .. file_key
    local version = (norm_ts and norm_ts ~= "") and norm_ts or file_key
    local dedup_key = item_key .. ":" .. version
    return item_key, dedup_key, version
end

local function pull_project_files(req: { [string]: any }, deps: { [string]: any }): (any?, error?)
    local config = type(req.config) == "table" and (req.config :: { [string]: any }) or {}
    local conn_id, cid_fail = resolve_connection_id(req, config, deps)
    if not conn_id then return cid_fail, nil end

    local cursor = type(req.cursor) == "table" and (req.cursor :: { [string]: any }) or {}
    local watermark_ts = ""
    if cursor.watermark_ts ~= nil then
        if type(cursor.watermark_ts) ~= "string" then
            return data_failure("invalid_config", "cursor.watermark_ts must be a string", false, "flow"), nil
        end
        if trim(cursor.watermark_ts) ~= "" then
            local norm = M.normalize_rfc3339nano_utc(cursor.watermark_ts)
            if not norm then
                return data_failure("invalid_config", "cursor.watermark_ts must be a valid RFC3339 timestamp", false, "flow"), nil
            end
            watermark_ts = norm :: string
        end
    end
    local seen_at_wm, seen_err = parse_seen_map(cursor.seen_at_wm, "cursor.seen_at_wm")
    if not seen_at_wm then
        return data_failure("invalid_config", seen_err :: string, false, "flow"), nil
    end
    local seen_undated, undated_err = parse_seen_map(cursor.seen_undated, "cursor.seen_undated")
    if not seen_undated then
        return data_failure("invalid_config", undated_err :: string, false, "flow"), nil
    end

    local svc = deps.service or M._service
    local rows, fail_res, rpc_err = collect_project_files(svc, conn_id :: string, config, resolve_deadline(req))
    if not rows then return fail_res, rpc_err end

    type FileEntry = { row: { [string]: any }, file_key: string, norm_ts: string }
    local entries: { FileEntry } = {}
    for _, row in ipairs(rows :: { { [string]: any } }) do
        local norm_ts = M.normalize_rfc3339nano_utc(row.last_modified) or ""
        entries[#entries + 1] = {
            row = row,
            file_key = row.file_key :: string,
            norm_ts = norm_ts,
        }
    end
    table.sort(entries, function(a: FileEntry, b: FileEntry): boolean
        if a.norm_ts ~= b.norm_ts then return a.norm_ts < b.norm_ts end
        return a.file_key < b.file_key
    end)

    local wm_seen = seen_at_wm :: { [string]: string }
    local undated_seen = seen_undated :: { [string]: string }
    local limit = clamp_limit(req.limit)
    local eligible: { FileEntry } = {}
    for _, e in ipairs(entries) do
        local emit = true
        if e.norm_ts == "" then
            if undated_seen[e.file_key] ~= nil or (watermark_ts == "" and wm_seen[e.file_key] ~= nil) then
                emit = false
            end
        elseif watermark_ts ~= "" then
            if e.norm_ts < watermark_ts then
                emit = false
            elseif e.norm_ts == watermark_ts and wm_seen[e.file_key] ~= nil then
                emit = false
            end
        end
        if emit then
            eligible[#eligible + 1] = e
        end
    end

    local take = math.min(#eligible, limit)
    local has_more = #eligible > take
    local items: { any } = {}
    local new_wm = watermark_ts
    local new_seen: { [string]: string } = {}
    for k, v in pairs(wm_seen) do new_seen[k] = v end
    local new_undated: { [string]: string } = {}
    for k, v in pairs(undated_seen) do new_undated[k] = v end

    for i = 1, take do
        local e = eligible[i]
        local item_key, dedup_key, version = file_item_identity(e.file_key, e.norm_ts ~= "" and e.norm_ts or nil)
        local payload: { [string]: any } = {
            provider = "figma",
            resource = "figma_project_files",
            file_key = e.file_key,
            name = e.row.name,
            project_id = e.row.project_id,
            project_name = e.row.project_name,
            team_id = e.row.team_id,
            last_modified = e.row.last_modified,
            thumbnail_url = e.row.thumbnail_url,
            url = "https://www.figma.com/file/" .. e.file_key,
        }
        local item: { [string]: any } = {
            item_key = item_key,
            dedup_key = dedup_key,
            op = "upsert",
            source_version = version,
            payload = payload,
        }
        if e.norm_ts ~= "" then
            item.occurred_at = e.norm_ts
        end
        items[#items + 1] = item

        if e.norm_ts ~= "" then
            if new_wm == "" or e.norm_ts > new_wm then
                new_wm = e.norm_ts
                new_seen = {}
                new_seen[e.file_key] = "1"
            elseif e.norm_ts == new_wm then
                put_seen_bounded(new_seen, e.file_key, "1")
            end
        else
            put_seen_bounded(new_undated, e.file_key, "1")
        end
    end

    local next_cursor: { [string]: any } = {}
    if new_wm ~= "" then next_cursor.watermark_ts = new_wm end
    if next(new_seen) ~= nil then next_cursor.seen_at_wm = new_seen end
    if next(new_undated) ~= nil then next_cursor.seen_undated = new_undated end

    return {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
        coverage = { mode = "delta" },
    }, nil
end

local function pull_project_files_keys(req: { [string]: any }, deps: { [string]: any }): (any?, error?)
    local config = type(req.config) == "table" and (req.config :: { [string]: any }) or {}
    local conn_id, cid_fail = resolve_connection_id(req, config, deps)
    if not conn_id then return cid_fail, nil end

    local svc = deps.service or M._service
    local rows, fail_res, rpc_err = collect_project_files(svc, conn_id :: string, config, resolve_deadline(req))
    if not rows then return fail_res, rpc_err end

    local keys: { { item_key: string, dedup_key: string } } = {}
    for _, row in ipairs(rows :: { { [string]: any } }) do
        local norm_ts = M.normalize_rfc3339nano_utc(row.last_modified)
        local item_key, dedup_key = file_item_identity(row.file_key :: string, norm_ts)
        keys[#keys + 1] = { item_key = item_key, dedup_key = dedup_key }
    end
    table.sort(keys, function(a, b)
        if a.item_key ~= b.item_key then return a.item_key < b.item_key end
        return a.dedup_key < b.dedup_key
    end)

    return {
        success = true,
        keys = keys,
        next_cursor = {},
        has_more = false,
    }, nil
end

-- ─── 2. figma_file_comments ─────────────────────────────────────────────

local function comment_effective_ts_and_flag(c: { [string]: any }): (string, string)
    local created = M.normalize_rfc3339nano_utc(c.created_at) or ""
    local resolved = M.normalize_rfc3339nano_utc(c.resolved_at) or ""
    local is_resolved = resolved ~= "" and "1" or "0"
    local eff = created
    if resolved ~= "" and (eff == "" or resolved > eff) then
        eff = resolved
    end
    return eff, is_resolved
end

local function comment_item_identity(file_key: string, comment_id: string, eff_ts: string, resolved_flag: string): (string, string, string)
    local item_key = "figma:comment:" .. file_key .. ":" .. comment_id
    local version = eff_ts ~= "" and (eff_ts .. "|" .. resolved_flag) or (comment_id .. "|" .. resolved_flag)
    local dedup_key = item_key .. ":" .. version
    return item_key, dedup_key, version
end

local function pull_file_comments(req: { [string]: any }, deps: { [string]: any }): (any?, error?)
    local config = type(req.config) == "table" and (req.config :: { [string]: any }) or {}
    local conn_id, cid_fail = resolve_connection_id(req, config, deps)
    if not conn_id then return cid_fail, nil end

    local file_key, fk_err = url_guard.validate_file_key(config.file_key, "config.file_key")
    if not file_key then
        return data_failure("invalid_config", tostring(fk_err), false, "flow"), nil
    end

    local cursor = type(req.cursor) == "table" and (req.cursor :: { [string]: any }) or {}
    local watermark_ts = ""
    if cursor.watermark_ts ~= nil then
        if type(cursor.watermark_ts) ~= "string" then
            return data_failure("invalid_config", "cursor.watermark_ts must be a string", false, "flow"), nil
        end
        if trim(cursor.watermark_ts) ~= "" then
            local norm = M.normalize_rfc3339nano_utc(cursor.watermark_ts)
            if not norm then
                return data_failure("invalid_config", "cursor.watermark_ts must be a valid RFC3339 timestamp", false, "flow"), nil
            end
            watermark_ts = norm :: string
        end
    end
    local seen_at_wm, seen_err = parse_seen_map(cursor.seen_at_wm, "cursor.seen_at_wm")
    if not seen_at_wm then
        return data_failure("invalid_config", seen_err :: string, false, "flow"), nil
    end
    local seen_undated, undated_err = parse_seen_map(cursor.seen_undated, "cursor.seen_undated")
    if not seen_undated then
        return data_failure("invalid_config", undated_err :: string, false, "flow"), nil
    end

    local svc = deps.service or M._service
    local res, err = svc.list_file_comments(conn_id, {
        file_key = file_key,
        as_md = config.as_md == true,
    }, resolve_deadline(req))
    if err then return map_service_error(err) end
    if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
        return failure_from_api(res, "pull Figma file comments"), nil
    end

    local raw_comments = ((res :: { [string]: any }).comments or {}) :: { any }
    type CommentEntry = { raw: { [string]: any }, id: string, eff_ts: string, resolved_flag: string }
    local parsed: { CommentEntry } = {}
    for _, raw in ipairs(raw_comments) do
        if type(raw) == "table" then
            local c = raw :: { [string]: any }
            local cid = type(c.id) == "string" and trim(c.id) or ""
            if cid ~= "" then
                local eff_ts, rflag = comment_effective_ts_and_flag(c)
                parsed[#parsed + 1] = {
                    raw = c,
                    id = cid,
                    eff_ts = eff_ts,
                    resolved_flag = rflag,
                }
            end
        end
    end

    table.sort(parsed, function(a: CommentEntry, b: CommentEntry): boolean
        if a.eff_ts ~= b.eff_ts then return a.eff_ts < b.eff_ts end
        if a.id ~= b.id then return a.id < b.id end
        return a.resolved_flag < b.resolved_flag
    end)

    local wm_seen = seen_at_wm :: { [string]: string }
    local undated_seen = seen_undated :: { [string]: string }
    local limit = clamp_limit(req.limit)
    local eligible: { CommentEntry } = {}
    for _, e in ipairs(parsed) do
        local emit = true
        if e.eff_ts == "" then
            local prev = undated_seen[e.id]
            if prev == nil and watermark_ts == "" then
                prev = wm_seen[e.id]
            end
            if prev ~= nil and e.resolved_flag <= prev then
                emit = false
            end
        elseif watermark_ts ~= "" then
            if e.eff_ts < watermark_ts then
                emit = false
            elseif e.eff_ts == watermark_ts then
                local prev = wm_seen[e.id]
                if prev ~= nil and e.resolved_flag <= prev then
                    emit = false
                end
            end
        end
        if emit then
            eligible[#eligible + 1] = e
        end
    end

    local take = math.min(#eligible, limit)
    local has_more = #eligible > take
    local items: { any } = {}
    local new_wm = watermark_ts
    local new_seen: { [string]: string } = {}
    for k, v in pairs(wm_seen) do new_seen[k] = v end
    local new_undated: { [string]: string } = {}
    for k, v in pairs(undated_seen) do new_undated[k] = v end

    for i = 1, take do
        local e = eligible[i]
        local item_key, dedup_key, version = comment_item_identity(file_key :: string, e.id, e.eff_ts, e.resolved_flag)
        local payload: { [string]: any } = {
            provider = "figma",
            resource = "figma_file_comments",
            file_key = file_key :: string,
            id = e.id,
            parent_id = e.raw.parent_id,
            message = tostring(e.raw.message or ""),
            created_at = e.raw.created_at,
            resolved_at = e.raw.resolved_at,
            order_id = e.raw.order_id,
            user = e.raw.user,
            client_meta = e.raw.client_meta,
        }
        local item: { [string]: any } = {
            item_key = item_key,
            dedup_key = dedup_key,
            op = "upsert",
            source_version = version,
            payload = payload,
        }
        if e.eff_ts ~= "" then
            item.occurred_at = e.eff_ts
        end
        items[#items + 1] = item

        if e.eff_ts ~= "" then
            if new_wm == "" or e.eff_ts > new_wm then
                new_wm = e.eff_ts
                new_seen = {}
                new_seen[e.id] = e.resolved_flag
            elseif e.eff_ts == new_wm then
                put_seen_bounded(new_seen, e.id, e.resolved_flag)
            end
        else
            put_seen_bounded(new_undated, e.id, e.resolved_flag)
        end
    end

    local next_cursor: { [string]: any } = {}
    if new_wm ~= "" then next_cursor.watermark_ts = new_wm end
    if next(new_seen) ~= nil then next_cursor.seen_at_wm = new_seen end
    if next(new_undated) ~= nil then next_cursor.seen_undated = new_undated end

    return {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
        coverage = { mode = "delta" },
    }, nil
end

local function pull_file_comments_keys(req: { [string]: any }, deps: { [string]: any }): (any?, error?)
    local config = type(req.config) == "table" and (req.config :: { [string]: any }) or {}
    local conn_id, cid_fail = resolve_connection_id(req, config, deps)
    if not conn_id then return cid_fail, nil end

    local file_key, fk_err = url_guard.validate_file_key(config.file_key, "config.file_key")
    if not file_key then
        return data_failure("invalid_config", tostring(fk_err), false, "flow"), nil
    end

    local svc = deps.service or M._service
    local res, err = svc.list_file_comments(conn_id, { file_key = file_key }, resolve_deadline(req))
    if err then return map_service_error(err) end
    if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
        return failure_from_api(res, "list Figma file comment keys"), nil
    end

    local keys: { { item_key: string, dedup_key: string } } = {}
    for _, raw in ipairs(((res :: { [string]: any }).comments or {}) :: { any }) do
        if type(raw) == "table" then
            local c = raw :: { [string]: any }
            local cid = type(c.id) == "string" and trim(c.id) or ""
            if cid ~= "" then
                local eff_ts, rflag = comment_effective_ts_and_flag(c)
                local item_key, dedup_key = comment_item_identity(file_key :: string, cid, eff_ts, rflag)
                keys[#keys + 1] = { item_key = item_key, dedup_key = dedup_key }
            end
        end
    end
    table.sort(keys, function(a, b)
        if a.item_key ~= b.item_key then return a.item_key < b.item_key end
        return a.dedup_key < b.dedup_key
    end)

    return {
        success = true,
        keys = keys,
        next_cursor = {},
        has_more = false,
    }, nil
end

-- ─── 3. figma_team_components ───────────────────────────────────────────

local function component_item_identity(team_id: string, comp: { [string]: any }): (string, string, string, string?)
    local key = tostring(comp.key or "")
    local item_key = "figma:component:" .. team_id .. ":" .. key
    local norm_ts = M.normalize_rfc3339nano_utc(comp.updated_at) or M.normalize_rfc3339nano_utc(comp.created_at)
    local version = norm_ts and (norm_ts .. "|" .. key) or key
    local dedup_key = item_key .. ":" .. version
    return item_key, dedup_key, version, norm_ts
end

local function pull_team_components(req: { [string]: any }, deps: { [string]: any }): (any?, error?)
    local config = type(req.config) == "table" and (req.config :: { [string]: any }) or {}
    local conn_id, cid_fail = resolve_connection_id(req, config, deps)
    if not conn_id then return cid_fail, nil end

    local cursor = type(req.cursor) == "table" and (req.cursor :: { [string]: any }) or {}
    local after_cursor: string? = nil
    if cursor.after ~= nil then
        if type(cursor.after) ~= "string" then
            return data_failure("invalid_config", "cursor.after must be a numeric string", false, "flow"), nil
        end
        local af = trim(cursor.after)
        if af ~= "" then
            if not af:match("^[0-9]+$") then
                return data_failure("invalid_config", "cursor.after must be a numeric string", false, "flow"), nil
            end
            after_cursor = af
        end
    end

    local list_args: { [string]: any } = {
        page_size = clamp_limit(req.limit),
    }
    if config.team_id ~= nil and trim(config.team_id) ~= "" then
        local tid, t_err = url_guard.validate_team_id(config.team_id, "config.team_id")
        if not tid then
            return data_failure("invalid_config", tostring(t_err), false, "flow"), nil
        end
        list_args.team_id = tid
    end
    if after_cursor ~= nil then
        list_args.after = after_cursor
    end

    local svc = deps.service or M._service
    local res, err = svc.list_team_components(conn_id, list_args, resolve_deadline(req))
    if err then return map_service_error(err) end
    if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
        return failure_from_api(res, "pull Figma team components"), nil
    end

    local rt = res :: { [string]: any }
    local team_id = tostring(rt.team_id or "")
    local comps = (rt.components or {}) :: { any }
    local items: { any } = {}
    for _, raw in ipairs(comps) do
        if type(raw) == "table" then
            local comp = raw :: { [string]: any }
            if type(comp.key) == "string" and comp.key ~= "" then
                local item_key, dedup_key, version, norm_ts = component_item_identity(team_id, comp)
                local payload: { [string]: any } = {
                    provider = "figma",
                    resource = "figma_team_components",
                    team_id = team_id,
                    key = comp.key,
                    file_key = comp.file_key,
                    node_id = comp.node_id,
                    name = comp.name,
                    description = tostring(comp.description or ""),
                    created_at = comp.created_at,
                    updated_at = comp.updated_at,
                    thumbnail_url = comp.thumbnail_url,
                    containing_frame = comp.containing_frame,
                }
                local item: { [string]: any } = {
                    item_key = item_key,
                    dedup_key = dedup_key,
                    op = "upsert",
                    source_version = version,
                    payload = payload,
                }
                if norm_ts then
                    item.occurred_at = norm_ts
                end
                items[#items + 1] = item
            end
        end
    end

    local next_after = type(rt.next_after) == "string" and trim(rt.next_after) or ""
    local has_more = next_after ~= "" and next_after ~= after_cursor
    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = has_more and { after = next_after } or {},
        has_more = has_more,
        coverage = { mode = "snapshot" },
    }
    if has_more and #items == 0 then
        out.retry_after_ms = EMPTY_PAGE_RETRY_MS
    end
    return out, nil
end

local function pull_team_components_keys(req: { [string]: any }, deps: { [string]: any }): (any?, error?)
    local config = type(req.config) == "table" and (req.config :: { [string]: any }) or {}
    local conn_id, cid_fail = resolve_connection_id(req, config, deps)
    if not conn_id then return cid_fail, nil end

    local cursor = type(req.cursor) == "table" and (req.cursor :: { [string]: any }) or {}
    local after_cursor: string? = nil
    if cursor.after ~= nil then
        if type(cursor.after) ~= "string" then
            return data_failure("invalid_config", "cursor.after must be a numeric string", false, "flow"), nil
        end
        local af = trim(cursor.after)
        if af ~= "" then
            if not af:match("^[0-9]+$") then
                return data_failure("invalid_config", "cursor.after must be a numeric string", false, "flow"), nil
            end
            after_cursor = af
        end
    end

    local list_args: { [string]: any } = {
        page_size = clamp_limit(req.limit),
    }
    if config.team_id ~= nil and trim(config.team_id) ~= "" then
        local tid, t_err = url_guard.validate_team_id(config.team_id, "config.team_id")
        if not tid then
            return data_failure("invalid_config", tostring(t_err), false, "flow"), nil
        end
        list_args.team_id = tid
    end
    if after_cursor ~= nil then
        list_args.after = after_cursor
    end

    local svc = deps.service or M._service
    local res, err = svc.list_team_components(conn_id, list_args, resolve_deadline(req))
    if err then return map_service_error(err) end
    if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
        return failure_from_api(res, "list Figma team component keys"), nil
    end

    local rt = res :: { [string]: any }
    local team_id = tostring(rt.team_id or "")
    local keys: { { item_key: string, dedup_key: string } } = {}
    for _, raw in ipairs((rt.components or {}) :: { any }) do
        if type(raw) == "table" then
            local comp = raw :: { [string]: any }
            if type(comp.key) == "string" and comp.key ~= "" then
                local item_key, dedup_key = component_item_identity(team_id, comp)
                keys[#keys + 1] = { item_key = item_key, dedup_key = dedup_key }
            end
        end
    end
    table.sort(keys, function(a, b)
        if a.item_key ~= b.item_key then return a.item_key < b.item_key end
        return a.dedup_key < b.dedup_key
    end)

    local next_after = type(rt.next_after) == "string" and trim(rt.next_after) or ""
    local has_more = next_after ~= "" and next_after ~= after_cursor
    local out: { [string]: any } = {
        success = true,
        keys = keys,
        next_cursor = has_more and { after = next_after } or {},
        has_more = has_more,
    }
    if has_more and #keys == 0 then
        out.retry_after_ms = EMPTY_PAGE_RETRY_MS
    end
    return out, nil
end

function M.pull(kind: string, req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    if kind == "figma_project_files" then return pull_project_files(r, d) end
    if kind == "figma_file_comments" then return pull_file_comments(r, d) end
    if kind == "figma_team_components" then return pull_team_components(r, d) end
    return data_failure("invalid_config", "Unknown Figma source: " .. tostring(kind), false, "flow"), nil
end

function M.pull_keys(kind: string, req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    if kind == "figma_project_files" then return pull_project_files_keys(r, d) end
    if kind == "figma_file_comments" then return pull_file_comments_keys(r, d) end
    if kind == "figma_team_components" then return pull_team_components_keys(r, d) end
    return data_failure("invalid_config", "Unknown Figma source: " .. tostring(kind), false, "flow"), nil
end

return M
