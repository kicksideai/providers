-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Native Wippy volatile registry overlay projection for kickside/s3 connections
-- with ZERO plaintext secrets in the registry and ZERO durable registry writes.
--
-- Projects each explicitly opted-in connection (project_storage_entry = true)
-- into node-local volatile overlay "kickside.s3:projection":
--   1. kickside.s3.projected:<slug>.ak.<fp16> (kind: env.variable -> KICKSIDE_S3_<SLUG_HASH>_<FP16>_AK in kickside.s3.projection:secret_store, meta.private = true)
--   2. kickside.s3.projected:<slug>.sk.<fp16> (kind: env.variable -> KICKSIDE_S3_<SLUG_HASH>_<FP16>_SK in kickside.s3.projection:secret_store, meta.private = true)
--      -> Secret values are written ONLY to volatile RAM via env.set(var_name, value).
--      -> Keying by <fp16> (64-bit credential fingerprint) makes rotation completely stateless:
--         new credentials are written to a fresh pair while the live pair remains untouched,
--         config.aws + cloudstorage.s3 switch atomically to the new pair, and ONLY after that
--         succeeds are old RAM variables wiped and old env.variable entries removed.
--   3. kickside.s3.projected:<slug>.aws  (kind: config.aws, data = { region, access_key_id = "${env:...}", secret_access_key = "${env:...}" }, meta.private = true, meta.secret_fingerprint = sha256)
--   4. kickside.s3.projected:<slug>      (kind: cloudstorage.s3, data = { config = "<aws_id>", bucket, endpoint })

local channel = require("channel")
local env = require("env")
local funcs = require("funcs")
local hash = require("hash")
local logger = require("logger")
local registry = require("registry")
local time = require("time")
local url_guard = require("url_guard")
local uuid = require("uuid")

local M = {}
M._env = env
M._registry = registry
M._funcs = funcs

M.HUB_NAME = "kickside.s3.projection.reconciler"
M.DISPATCH_FUNC = "kickside.s3.projection:dispatch_request"
M.REPLY_TIMEOUT = "15s"
M.OVERLAY_OWNER = "kickside.s3:projection"
M.PROJECTED_NS = "kickside.s3.projected"
M.PROJECTED_BY = "kickside.s3"
M.SECRET_STORE_ID = "kickside.s3.projection:secret_store"
M.ENV_KIND = "env.variable"
M.AWS_KIND = "config.aws"
M.S3_KIND = "cloudstorage.s3"

local log = logger:named("kickside.s3.projection.storage")

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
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

local function deep_equal(a: any, b: any): boolean
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for k, v in pairs(a :: { [any]: any }) do
        if not deep_equal(v, (b :: { [any]: any })[k]) then return false end
    end
    for k in pairs(b :: { [any]: any }) do
        if (a :: { [any]: any })[k] == nil then return false end
    end
    return true
end

function M.validate_slug(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("projected_entry_name must be a string")
    end
    local s = trim(raw)
    if #s < 2 or #s > 63 then
        return nil, invalid("projected_entry_name must be between 2 and 63 characters")
    end
    if not s:match("^[a-z0-9][a-z0-9_%-]+$") then
        return nil, invalid("projected_entry_name must match ^[a-z0-9][a-z0-9_-]{1,62}$")
    end
    return s, nil
end

function M.default_slug(component_id: string): string
    local clean = component_id:lower():gsub("[^a-z0-9_%-]+", "-"):gsub("^[^a-z0-9]+", ""):gsub("%-+$", "")
    if clean == "" then clean = "s3" end
    if #clean < 2 then clean = "s3-" .. clean end
    if #clean > 63 then clean = clean:sub(1, 63) end
    return clean
end

function M.credential_fingerprint(access_key_id: string, secret_access_key: string): (string?, error?)
    local fp, fp_err = hash.sha256(access_key_id .. "\0" .. secret_access_key)
    if fp_err or type(fp) ~= "string" or #fp < 16 then
        return nil, errors.new({ kind = errors.INTERNAL, message = "Failed to compute credential fingerprint" })
    end
    return fp, nil
end

-- Collision-free SHA-256 + 64-bit credential-fingerprint derived env entry IDs and RAM
-- variable names so:
--   1) slugs like "foo-bar" and "foo_bar" ALWAYS map to distinct variable names, AND
--   2) key rotation writes to a new versioned <fp16> pair without mutating the live pair.
function M.credential_env_targets(slug: string, secret_fingerprint: string): ({
    fp16: string,
    ak_env_id: string,
    sk_env_id: string,
    ak_var: string,
    sk_var: string,
}?, error?)
    local digest, err = hash.sha256(slug)
    if err or type(digest) ~= "string" or #digest < 20 then
        return nil, errors.new({ kind = errors.INTERNAL, message = "Failed to hash projected slug: " .. tostring(err) })
    end
    local fp16 = secret_fingerprint:sub(1, 16):lower()
    if not fp16:match("^[0-9a-f]+$") or #fp16 ~= 16 then
        return nil, invalid("invalid credential fingerprint")
    end
    local slug_tag = digest:sub(1, 20):upper()
    local fp_tag = fp16:upper()
    return {
        fp16 = fp16,
        ak_env_id = M.PROJECTED_NS .. ":" .. slug .. ".ak." .. fp16,
        sk_env_id = M.PROJECTED_NS .. ":" .. slug .. ".sk." .. fp16,
        ak_var = "KICKSIDE_S3_" .. slug_tag .. "_" .. fp_tag .. "_AK",
        sk_var = "KICKSIDE_S3_" .. slug_tag .. "_" .. fp_tag .. "_SK",
    }, nil
end

function M.entry_ids_for_slug(slug: string): {
    slug: string,
    storage_id: string,
    aws_id: string,
}
    return {
        slug = slug,
        storage_id = M.PROJECTED_NS .. ":" .. slug,
        aws_id = M.PROJECTED_NS .. ":" .. slug .. ".aws",
    }
end

function M.resolve_target(component_id: string, cfg: { [string]: any }?): ({
    enabled: boolean,
    slug: string,
    storage_id: string,
    aws_id: string,
}?, error?)
    if type(component_id) ~= "string" or trim(component_id) == "" then
        return nil, invalid("component_id is required for storage projection")
    end
    local c = type(cfg) == "table" and (cfg :: { [string]: any }) or {}
    local enabled = parse_bool(c.project_storage_entry, false)
    local raw_name = trim(c.projected_entry_name)
    local slug: string
    if raw_name ~= "" then
        local valid, err = M.validate_slug(raw_name)
        if not valid then return nil, err end
        slug = valid :: string
    else
        slug = M.default_slug(component_id)
    end
    local ids = M.entry_ids_for_slug(slug)
    return {
        enabled = enabled,
        slug = ids.slug,
        storage_id = ids.storage_id,
        aws_id = ids.aws_id,
    }, nil
end

local function entry_owner(entry: any): (string?, string?)
    if type(entry) ~= "table" then return nil, nil end
    local m = type((entry :: any).meta) == "table" and ((entry :: any).meta :: { [string]: any }) or nil
    if not m then return nil, nil end
    return type(m.projected_by) == "string" and m.projected_by or nil,
        type(m.connection_id) == "string" and m.connection_id or nil
end

local function entry_env_var(entry: any): string?
    if type(entry) ~= "table" then return nil end
    local d = type((entry :: any).data) == "table" and ((entry :: any).data :: { [string]: any }) or nil
    if d and type(d.variable) == "string" and d.variable ~= "" then
        return d.variable
    end
    return nil
end

local function check_ownership(entry: any, id: string, component_id: string): error?
    if not entry then return nil end
    local by, owner = entry_owner(entry)
    if by ~= M.PROJECTED_BY or owner ~= component_id then
        return invalid("Projected S3 entry '" .. id .. "' is already owned by another connection or declaration")
    end
    return nil
end

local function get_overlay(): (any?, error?)
    local overlay, err = M._registry.overlay(M.OVERLAY_OWNER)
    if err or not overlay then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Registry overlay unavailable: " .. tostring(err) })
    end
    return overlay, nil
end

local function overlay_get_optional(overlay: any, id: string): (any?, error?)
    local entry, err = overlay:get(id)
    if err then
        if errors.is(err, errors.NOT_FOUND) then return nil, nil end
        return nil, err
    end
    return entry, nil
end

local function find_owned_entries(overlay: any, component_id: string): ({
    storage: { any },
    aws: { any },
    envs: { any },
}?, error?)
    local storages, s_err = overlay:find({
        [".kind"] = M.S3_KIND,
        ["meta.projected_by"] = M.PROJECTED_BY,
        ["meta.connection_id"] = component_id,
    })
    if s_err then return nil, s_err end

    local awses, a_err = overlay:find({
        [".kind"] = M.AWS_KIND,
        ["meta.projected_by"] = M.PROJECTED_BY,
        ["meta.connection_id"] = component_id,
    })
    if a_err then return nil, a_err end

    local envs, e_err = overlay:find({
        [".kind"] = M.ENV_KIND,
        ["meta.projected_by"] = M.PROJECTED_BY,
        ["meta.connection_id"] = component_id,
    })
    if e_err then return nil, e_err end

    return {
        storage = type(storages) == "table" and (storages :: { any }) or {},
        aws = type(awses) == "table" and (awses :: { any }) or {},
        envs = type(envs) == "table" and (envs :: { any }) or {},
    }, nil
end

-- Wipes volatile RAM secrets by variable name and logs any failure cleanly
-- (never silently swallowing env.set errors).
local function wipe_env_vars(env_targets: { { id: string, var_name: string? } })
    for _, item in ipairs(env_targets) do
        local key = item.var_name or item.id
        local _, set_err = M._env.set(key, "")
        if set_err then
            log:warn("failed to wipe projected S3 credential from volatile RAM", {
                entry_id = item.id,
                variable = key,
                error = tostring(set_err),
            })
        end
    end
end

local MAX_OVERLAY_CONFLICT_RETRIES = 16

local function is_overlay_conflict(err: any): boolean
    if err == nil then return false end
    if errors.is(err, errors.CONFLICT) then return true end
    local s = tostring(err):lower()
    return s:find("overlay changed during apply", 1, true) ~= nil
end

local function with_overlay_retry(fn: (any) -> (any?, error?)): (any?, error?)
    local last_err: error? = nil
    for attempt = 1, MAX_OVERLAY_CONFLICT_RETRIES do
        local overlay, err = get_overlay()
        if not overlay then return nil, err end
        local res, fn_err = fn(overlay)
        if not fn_err then return res, nil end
        last_err = fn_err
        if not is_overlay_conflict(fn_err) then
            return nil, fn_err
        end
        if attempt < MAX_OVERLAY_CONFLICT_RETRIES then
            time.sleep(tostring(math.min(50, attempt * 10)) .. "ms")
        end
    end
    return nil, last_err
end

-- Two-phase cleanup:
--   Phase A: Delete cloudstorage.s3 and config.aws entries first via changes:apply().
--            If Phase A fails, volatile RAM credentials remain 100% untouched!
--   Phase B: Wipe volatile RAM values via env.set(var_name, "") while env.variable
--            entries are still registered in env.Registry, then delete the env.variable
--            entries from the overlay.
local function delete_projected_set(
    storage_ids: { string },
    aws_ids: { string },
    env_targets: { { id: string, var_name: string? } }
): ({ string }?, error?)
    table.sort(storage_ids)
    table.sort(aws_ids)
    table.sort(env_targets, function(a, b) return a.id < b.id end)

    local deleted_ids: { string } = {}

    if #storage_ids + #aws_ids > 0 then
        local _, phase_a_err = with_overlay_retry(function(ov: any): (any?, error?)
            local changes = ov:changes()
            local ops = 0
            for _, id in ipairs(storage_ids) do
                local existing, e_err = overlay_get_optional(ov, id)
                if e_err then return nil, e_err end
                if existing then
                    changes:delete(id)
                    ops = ops + 1
                end
            end
            for _, id in ipairs(aws_ids) do
                local existing, e_err = overlay_get_optional(ov, id)
                if e_err then return nil, e_err end
                if existing then
                    changes:delete(id)
                    ops = ops + 1
                end
            end
            if ops > 0 then
                local _, apply_err = changes:apply()
                if apply_err then return nil, apply_err end
            end
            return true, nil
        end)
        if phase_a_err then return nil, phase_a_err end
        for _, id in ipairs(storage_ids) do deleted_ids[#deleted_ids + 1] = id end
        for _, id in ipairs(aws_ids) do deleted_ids[#deleted_ids + 1] = id end
    end

    if #env_targets > 0 then
        wipe_env_vars(env_targets)
        local _, phase_b_err = with_overlay_retry(function(ov: any): (any?, error?)
            local changes = ov:changes()
            local ops = 0
            for _, item in ipairs(env_targets) do
                local existing, e_err = overlay_get_optional(ov, item.id)
                if e_err then return nil, e_err end
                if existing then
                    changes:delete(item.id)
                    ops = ops + 1
                end
            end
            if ops > 0 then
                local _, apply_err = changes:apply()
                if apply_err then return nil, apply_err end
            end
            return true, nil
        end)
        if phase_b_err then return nil, phase_b_err end
        for _, item in ipairs(env_targets) do deleted_ids[#deleted_ids + 1] = item.id end
    end

    table.sort(deleted_ids)
    return deleted_ids, nil
end

local function is_credential_promoted(
    cur_aws: any,
    cur_s3: any,
    cred_env: { ak_var: string, sk_var: string },
    secret_fingerprint: string
): boolean
    if type(cur_aws) == "table" then
        local aws_meta = type((cur_aws :: any).meta) == "table" and ((cur_aws :: any).meta :: { [string]: any }) or nil
        if aws_meta and aws_meta.secret_fingerprint == secret_fingerprint then
            return true
        end
        local aws_data = type((cur_aws :: any).data) == "table" and ((cur_aws :: any).data :: { [string]: any }) or nil
        if aws_data then
            local ak_ref = "${env:" .. cred_env.ak_var .. "}"
            local sk_ref = "${env:" .. cred_env.sk_var .. "}"
            if aws_data.access_key_id == ak_ref or aws_data.secret_access_key == sk_ref then
                return true
            end
        end
    end
    if type(cur_s3) == "table" then
        local s3_meta = type((cur_s3 :: any).meta) == "table" and ((cur_s3 :: any).meta :: { [string]: any }) or nil
        if s3_meta and s3_meta.secret_fingerprint == secret_fingerprint then
            return true
        end
    end
    return false
end

local function cleanup_staged_env_pair(
    target: { aws_id: string, storage_id: string },
    cred_env: { ak_env_id: string, sk_env_id: string, ak_var: string, sk_var: string },
    secret_fingerprint: string
)
    local env_targets = {
        { id = cred_env.ak_env_id, var_name = cred_env.ak_var },
        { id = cred_env.sk_env_id, var_name = cred_env.sk_var },
    }
    -- Re-read target.aws_id and target.storage_id inside the overlay retry loop before
    -- wiping or deleting: if a concurrent worker already promoted this <fp16> pair live,
    -- skip cleanup completely so live credentials are never touched.
    local _, cleanup_err = with_overlay_retry(function(ov: any): (any?, error?)
        local cur_aws, ca_err = overlay_get_optional(ov, target.aws_id)
        if ca_err then return nil, ca_err end
        local cur_s3, cs_err = overlay_get_optional(ov, target.storage_id)
        if cs_err then return nil, cs_err end
        if is_credential_promoted(cur_aws, cur_s3, cred_env, secret_fingerprint) then
            return false, nil
        end

        local to_delete: { { id: string, var_name: string? } } = {}
        local changes = ov:changes()
        for _, item in ipairs(env_targets) do
            local existing, e_err = overlay_get_optional(ov, item.id)
            if e_err then return nil, e_err end
            if existing then
                changes:delete(item.id)
                to_delete[#to_delete + 1] = item
            end
        end
        if #to_delete == 0 then return false, nil end

        wipe_env_vars(to_delete)
        local _, apply_err = changes:apply()
        if apply_err then return nil, apply_err end
        return true, nil
    end)
    if cleanup_err then
        log:warn("failed to clean up staged projected S3 env pair after error", {
            error = tostring(cleanup_err),
        })
    end
end

-- Checks whether the caller is ALREADY executing inside the node-local reconciler
-- actor process (preventing self-send deadlock).
function M.is_inside_reconciler_actor(): boolean
    if type(process) ~= "table" or type(process.pid) ~= "function"
        or type(process.registry) ~= "table" or type(process.registry.lookup) ~= "function" then
        return false
    end
    local self_pid = tostring(process.pid())
    if self_pid == "" then return false end
    local ok, hub_pid, err = pcall(process.registry.lookup, M.HUB_NAME, process.registry.LOCAL)
    return ok and not err and hub_pid ~= nil and tostring(hub_pid) == self_pid
end

-- Routes a projection mutation (sync, remove, reconcile) through the single-writer
-- node-local reconciler actor, monitoring the actor PID and honoring caller cancellation
-- and bounded timeout so paired (env.set, overlay:changes():apply()) operations are
-- strictly serialized on the node.
function M.call_actor(req: { [string]: any }): (any?, error?)
    local request_id = uuid.v4()
    local reply_topic = "kickside.s3.projection.reply:" .. request_id
    local reply_ch = process.listen(reply_topic)
    local events_ch = process.events()

    local payload: { [string]: any } = {
        op = req.op,
        request_id = request_id,
        reply_pid = tostring(process.pid()),
        reply_topic = reply_topic,
    }
    if type(req.component_id) == "string" and req.component_id ~= "" then
        payload.component_id = req.component_id
    end

    local disp, disp_err = M._funcs.call(M.DISPATCH_FUNC, payload)
    if disp_err or type(disp) ~= "table" or not disp.sent then
        process.unlisten(reply_ch)
        if disp_err then return nil, disp_err end
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "S3 projection reconciler actor unavailable",
        })
    end

    local hub_pid = tostring(disp.hub_pid or "")
    local monitored = false
    if hub_pid ~= "" and type(process.monitor) == "function" then
        local mon_ok, mon_res, mon_err = pcall(process.monitor, hub_pid)
        monitored = mon_ok and (mon_res == true) and (mon_err == nil)
    end

    local function cleanup()
        if monitored and type(process.unmonitor) == "function" then
            pcall(process.unmonitor, hub_pid)
        end
        process.unlisten(reply_ch)
    end

    local tick, timer_err = time.after(M.REPLY_TIMEOUT)
    if timer_err or not tick then
        cleanup()
        return nil, timer_err or errors.new({ kind = errors.INTERNAL, message = "S3 projection reply timer unavailable" })
    end

    while true do
        local selected = channel.select({
            reply_ch:case_receive(),
            events_ch:case_receive(),
            tick:case_receive(),
        })
        if selected.channel == reply_ch then
            local reply = selected.value
            if type(reply) == "table" and reply.request_id == request_id then
                cleanup()
                if reply.success == true then
                    return reply.data, nil
                end
                local err_kind = (type(reply.error_kind) == "string" and reply.error_kind ~= "")
                    and reply.error_kind or errors.INTERNAL
                return nil, errors.new({
                    kind = err_kind,
                    retryable = reply.retryable == true,
                    message = tostring(reply.error or "S3 projection actor request failed"),
                })
            end
        elseif selected.channel == events_ch then
            local ev = selected.value
            if type(ev) == "table" then
                if ev.kind == process.event.CANCEL then
                    cleanup()
                    return nil, errors.new({ kind = errors.CANCELED, message = "S3 projection request canceled" })
                elseif ev.kind == process.event.EXIT and hub_pid ~= "" and tostring(ev.from) == hub_pid then
                    cleanup()
                    return nil, errors.new({
                        kind = errors.UNAVAILABLE,
                        retryable = true,
                        message = "S3 projection reconciler actor exited before replying",
                    })
                end
            end
        elseif selected.channel == tick then
            cleanup()
            return nil, errors.new({
                kind = errors.TIMEOUT,
                retryable = true,
                message = "Timed out waiting for S3 projection reconciler actor",
            })
        end
    end
end

-- Internal actor-only remove implementation (serialized by reconciler actor).
function M._remove_connection_locked(component_id: string, cfg: { [string]: any }?): (any?, error?)
    if type(component_id) ~= "string" or trim(component_id) == "" then
        return nil, invalid("component_id is required")
    end

    local collected, col_err = with_overlay_retry(function(overlay: any): (any?, error?)
        local owned, f_err = find_owned_entries(overlay, component_id)
        if not owned then return nil, f_err end

        local storage_ids: { string } = {}
        local aws_ids: { string } = {}
        local env_targets: { { id: string, var_name: string? } } = {}
        local seen: { [string]: boolean } = {}

        for _, e in ipairs(owned.storage) do
            if type(e) == "table" and type(e.id) == "string" and not seen[e.id] then
                seen[e.id] = true
                storage_ids[#storage_ids + 1] = e.id
            end
        end
        for _, e in ipairs(owned.aws) do
            if type(e) == "table" and type(e.id) == "string" and not seen[e.id] then
                seen[e.id] = true
                aws_ids[#aws_ids + 1] = e.id
            end
        end
        for _, e in ipairs(owned.envs) do
            if type(e) == "table" and type(e.id) == "string" and not seen[e.id] then
                seen[e.id] = true
                env_targets[#env_targets + 1] = { id = e.id, var_name = entry_env_var(e) }
            end
        end

        if type(cfg) == "table" then
            local target = M.resolve_target(component_id, cfg)
            if target then
                local check_ids = {
                    { id = target.storage_id, kind = "storage" },
                    { id = target.aws_id, kind = "aws" },
                }
                for _, item in ipairs(check_ids) do
                    if not seen[item.id] then
                        local existing, e_err = overlay_get_optional(overlay, item.id)
                        if e_err then return nil, e_err end
                        if existing and check_ownership(existing, item.id, component_id) == nil then
                            seen[item.id] = true
                            if item.kind == "storage" then
                                storage_ids[#storage_ids + 1] = item.id
                            else
                                aws_ids[#aws_ids + 1] = item.id
                            end
                        end
                    end
                end
            end
        end

        return {
            storage_ids = storage_ids,
            aws_ids = aws_ids,
            env_targets = env_targets,
        }, nil
    end)
    if col_err or not collected then return nil, col_err end

    local deleted_ids, del_err = delete_projected_set(
        collected.storage_ids,
        collected.aws_ids,
        collected.env_targets
    )
    if del_err then return nil, del_err end

    return {
        removed = true,
        deleted_ids = deleted_ids or {},
    }, nil
end

-- Removes all projected cloudstorage.s3, config.aws, and versioned env.variable entries
-- owned by component_id. Serialized through the DB-authoritative single-writer node-local
-- reconciler actor with ZERO cfg/secrets sent over IPC (executing directly only inside
-- the actor or when local unit-test hooks are injected).
function M.remove_connection(component_id: string, cfg: { [string]: any }?): (any?, error?)
    if type(component_id) ~= "string" or trim(component_id) == "" then
        return nil, invalid("component_id is required")
    end
    if M._registry ~= registry or M._env ~= env or M.is_inside_reconciler_actor() then
        return M._remove_connection_locked(component_id, cfg)
    end
    return M.call_actor({
        op = "remove",
        component_id = component_id,
    })
end

-- Lists all connection_ids currently owning any projected overlay entry.
-- Used by reconciler.reconcile_once() BEFORE querying the DB so concurrent
-- projections created after the DB read started are never mistaken for orphans.
function M.list_projected_connection_ids(): ({ [string]: boolean }?, error?)
    local overlay, err = get_overlay()
    if not overlay then return nil, err end

    local owners: { [string]: boolean } = {}
    local kinds = { M.S3_KIND, M.AWS_KIND, M.ENV_KIND }
    for _, kind in ipairs(kinds) do
        local list, f_err = overlay:find({
            [".kind"] = kind,
            ["meta.projected_by"] = M.PROJECTED_BY,
        })
        if f_err then return nil, f_err end
        for _, e in ipairs(type(list) == "table" and (list :: { any }) or {}) do
            if type(e) == "table" then
                local _, owner = entry_owner(e)
                if owner and owner ~= "" then
                    owners[owner] = true
                end
            end
        end
    end
    return owners, nil
end

-- Removes all projected overlay entries (projected_by == "kickside.s3") whose
-- meta.connection_id is not in active_connection_ids, wiping RAM strictly after
-- cloudstorage.s3 / config.aws removal succeeds.
-- When eligible_connection_ids is provided (by reconciler.reconcile_once), only
-- entries whose owner already existed prior to the DB scan are eligible for pruning,
-- preventing races against concurrent sync_connection calls.
function M._prune_orphans_locked(
    active_connection_ids: { [string]: boolean },
    eligible_connection_ids: { [string]: boolean }?
): ({ deleted_ids: { string } }?, error?)
    local function is_orphan_owner(owner: string?): boolean
        if not owner or owner == "" then return true end
        if active_connection_ids[owner] then return false end
        if eligible_connection_ids ~= nil and not eligible_connection_ids[owner] then
            return false
        end
        return true
    end

    local collected, col_err = with_overlay_retry(function(overlay: any): (any?, error?)
        local storages, s_err = overlay:find({
            [".kind"] = M.S3_KIND,
            ["meta.projected_by"] = M.PROJECTED_BY,
        })
        if s_err then return nil, s_err end

        local awses, a_err = overlay:find({
            [".kind"] = M.AWS_KIND,
            ["meta.projected_by"] = M.PROJECTED_BY,
        })
        if a_err then return nil, a_err end

        local envs, e_err = overlay:find({
            [".kind"] = M.ENV_KIND,
            ["meta.projected_by"] = M.PROJECTED_BY,
        })
        if e_err then return nil, e_err end

        local orphan_storage: { string } = {}
        local orphan_aws: { string } = {}
        local orphan_envs: { { id: string, var_name: string? } } = {}

        for _, e in ipairs(type(storages) == "table" and (storages :: { any }) or {}) do
            if type(e) == "table" and type(e.id) == "string" then
                local _, owner = entry_owner(e)
                if is_orphan_owner(owner) then
                    orphan_storage[#orphan_storage + 1] = e.id
                end
            end
        end
        for _, e in ipairs(type(awses) == "table" and (awses :: { any }) or {}) do
            if type(e) == "table" and type(e.id) == "string" then
                local _, owner = entry_owner(e)
                if is_orphan_owner(owner) then
                    orphan_aws[#orphan_aws + 1] = e.id
                end
            end
        end
        for _, e in ipairs(type(envs) == "table" and (envs :: { any }) or {}) do
            if type(e) == "table" and type(e.id) == "string" then
                local _, owner = entry_owner(e)
                if is_orphan_owner(owner) then
                    orphan_envs[#orphan_envs + 1] = { id = e.id, var_name = entry_env_var(e) }
                end
            end
        end

        return {
            storage_ids = orphan_storage,
            aws_ids = orphan_aws,
            env_targets = orphan_envs,
        }, nil
    end)
    if col_err or not collected then return nil, col_err end

    local deleted_ids, del_err = delete_projected_set(
        collected.storage_ids,
        collected.aws_ids,
        collected.env_targets
    )
    if del_err then return nil, del_err end

    return { deleted_ids = deleted_ids or {} }, nil
end

-- Internal actor-only sync implementation (serialized by reconciler actor).
function M._sync_connection_locked(component_id: string, cfg: { [string]: any }): (any?, error?)
    local target, t_err = M.resolve_target(component_id, cfg)
    if not target then return nil, t_err end

    if not target.enabled then
        local rem, rem_err = M._remove_connection_locked(component_id, cfg)
        if not rem then return nil, rem_err end
        return {
            projected = false,
            slug = target.slug,
            deleted_ids = rem.deleted_ids,
        }, nil
    end

    if type(cfg.session_token) == "string" and trim(cfg.session_token) ~= "" then
        return nil, invalid(
            "Native Wippy config.aws projection does not support temporary STS session_token; "
            .. "use permanent scoped R2/IAM keys for projected storage or disable project_storage_entry"
        )
    end

    local endpoint, ep_err = url_guard.parse_endpoint_url(cfg.endpoint_url)
    if not endpoint then return nil, ep_err end

    local path_style = parse_bool(cfg.path_style, true)
    if not path_style and endpoint.full ~= "" then
        return nil, invalid(
            "Native Wippy cloudstorage.s3 always forces path-style addressing when endpoint is set; "
            .. "enable path_style = true to project this connection or disable project_storage_entry"
        )
    end

    local region_raw = trim(cfg.region)
    if region_raw == "" then region_raw = "auto" end
    local region, r_err = url_guard.validate_region(region_raw)
    if not region then return nil, r_err end

    local bucket, b_err = url_guard.validate_bucket(cfg.default_bucket)
    if not bucket then return nil, b_err end

    local access_key_id = trim(cfg.access_key_id)
    local secret_access_key = type(cfg.secret_access_key) == "string" and cfg.secret_access_key or ""
    if access_key_id == "" or secret_access_key == "" then
        return nil, invalid("S3 connection is missing access_key_id or secret_access_key")
    end

    local fp, fp_err = M.credential_fingerprint(access_key_id, secret_access_key)
    if fp_err or not fp then return nil, fp_err end

    local cred_env, ce_err = M.credential_env_targets(target.slug, fp :: string)
    if not cred_env then return nil, ce_err end

    local preset = "cloudflare_r2"
    if cfg.provider_preset == "aws_s3" or cfg.provider_preset == "minio_custom" or cfg.provider_preset == "cloudflare_r2" then
        preset = cfg.provider_preset
    end
    local title = trim(cfg.title)
    if title == "" then
        title = "S3: " .. (bucket :: string) .. " (" .. target.slug .. ")"
    end

    local want_ak_env = {
        id = cred_env.ak_env_id,
        kind = M.ENV_KIND,
        meta = {
            private = true,
            projected_by = M.PROJECTED_BY,
            connection_id = component_id,
        },
        data = {
            variable = cred_env.ak_var,
            storage = M.SECRET_STORE_ID,
        },
    }

    local want_sk_env = {
        id = cred_env.sk_env_id,
        kind = M.ENV_KIND,
        meta = {
            private = true,
            projected_by = M.PROJECTED_BY,
            connection_id = component_id,
        },
        data = {
            variable = cred_env.sk_var,
            storage = M.SECRET_STORE_ID,
        },
    }

    -- config.aws stores ONLY canonical ${env:NAME} placeholders (zero plaintext secrets
    -- in the registry and zero deprecated *_env fields). Keying by <fp16> + meta.secret_fingerprint
    -- switches config.aws atomically on key rotation without mutating the old RAM variables.
    local want_aws = {
        id = target.aws_id,
        kind = M.AWS_KIND,
        meta = {
            private = true,
            projected_by = M.PROJECTED_BY,
            connection_id = component_id,
            secret_fingerprint = fp,
        },
        data = {
            region = region :: string,
            access_key_id = "${env:" .. cred_env.ak_var .. "}",
            secret_access_key = "${env:" .. cred_env.sk_var .. "}",
        },
    }

    -- Include secret_fingerprint in cloudstorage.s3.meta as well so Wippy's overlay
    -- runner detects an entry diff and invokes s3.Manager.Update() on key rotation!
    local want_s3 = {
        id = target.storage_id,
        kind = M.S3_KIND,
        meta = {
            title = title,
            projected_by = M.PROJECTED_BY,
            connection_id = component_id,
            provider_preset = preset,
            bucket = bucket :: string,
            secret_fingerprint = fp,
        },
        data = {
            config = target.aws_id,
            bucket = bucket :: string,
            endpoint = endpoint.full,
        },
    }

    -- Step 1: Pre-flight collision checks + stage the versioned env.variable pair (.ak.<fp16> / .sk.<fp16>).
    -- Any existing live <old_fp16> pair is NEVER touched during staging.
    local step1_res, step1_err = with_overlay_retry(function(ov1: any): (any?, error?)
        local cur_ak, cak_err = overlay_get_optional(ov1, cred_env.ak_env_id)
        if cak_err then return nil, cak_err end
        local own_ak_err = check_ownership(cur_ak, cred_env.ak_env_id, component_id)
        if own_ak_err then return nil, own_ak_err end

        local cur_sk, csk_err = overlay_get_optional(ov1, cred_env.sk_env_id)
        if csk_err then return nil, csk_err end
        local own_sk_err = check_ownership(cur_sk, cred_env.sk_env_id, component_id)
        if own_sk_err then return nil, own_sk_err end

        local cur_aws, ca_err = overlay_get_optional(ov1, target.aws_id)
        if ca_err then return nil, ca_err end
        local own_aws_err = check_ownership(cur_aws, target.aws_id, component_id)
        if own_aws_err then return nil, own_aws_err end

        local cur_s3, cs_err = overlay_get_optional(ov1, target.storage_id)
        if cs_err then return nil, cs_err end
        local own_s3_err = check_ownership(cur_s3, target.storage_id, component_id)
        if own_s3_err then return nil, own_s3_err end

        local ak_create = cur_ak == nil
        local ak_update = cur_ak ~= nil and (
            cur_ak.kind ~= want_ak_env.kind
            or not deep_equal(cur_ak.meta, want_ak_env.meta)
            or not deep_equal(cur_ak.data, want_ak_env.data)
        )
        local sk_create = cur_sk == nil
        local sk_update = cur_sk ~= nil and (
            cur_sk.kind ~= want_sk_env.kind
            or not deep_equal(cur_sk.meta, want_sk_env.meta)
            or not deep_equal(cur_sk.data, want_sk_env.data)
        )
        if ak_create or ak_update or sk_create or sk_update then
            local c_env = ov1:changes()
            if ak_create then c_env:create(want_ak_env) elseif ak_update then c_env:update(want_ak_env) end
            if sk_create then c_env:create(want_sk_env) elseif sk_update then c_env:update(want_sk_env) end
            local _, env_apply_err = c_env:apply()
            if env_apply_err then return nil, env_apply_err end
            return { changed = true, created_new = (ak_create or sk_create) }, nil
        end
        return { changed = false, created_new = false }, nil
    end)
    if step1_err or not step1_res then return nil, step1_err end

    local created_new_envs = step1_res.created_new == true

    local function wrap_env_set_error(prefix: string, set_err: any): error
        local ok_kind, kind = pcall(function() return (set_err :: any):kind() end)
        local err_kind = (ok_kind and type(kind) == "string" and kind ~= "") and kind or errors.INTERNAL
        return errors.new({ kind = err_kind, message = prefix .. ": " .. tostring(set_err) })
    end

    -- Step 2: Populate volatile RAM for the versioned <fp16> pair.
    -- If either write fails, wipe & delete ONLY when created_new_envs == true (a newly
    -- staged pair) AND no concurrent worker promoted it live. When created_new_envs == false,
    -- the pair may ALREADY be live and referenced by config.aws/cloudstorage.s3, so NEVER
    -- wipe ak_var on a transient sk error!
    local _, set_ak_err = M._env.set(cred_env.ak_var, access_key_id)
    if set_ak_err then
        if created_new_envs then cleanup_staged_env_pair(target, cred_env, fp :: string) end
        return nil, wrap_env_set_error("Failed to set projected access key env", set_ak_err)
    end
    local _, set_sk_err = M._env.set(cred_env.sk_var, secret_access_key)
    if set_sk_err then
        if created_new_envs then cleanup_staged_env_pair(target, cred_env, fp :: string) end
        return nil, wrap_env_set_error("Failed to set projected secret key env", set_sk_err)
    end

    -- Step 3: Upsert config.aws pointing at the new <fp16> pair so config.aws.Update
    -- finishes before cloudstorage.s3.Update re-acquires the updated aws.Config.
    -- On failure, clean up ONLY if newly staged AND not concurrently promoted live!
    local step3_changed, step3_err = with_overlay_retry(function(ov2: any): (any?, error?)
        local cur_aws2, ca2_err = overlay_get_optional(ov2, target.aws_id)
        if ca2_err then return nil, ca2_err end
        local own_aws2_err = check_ownership(cur_aws2, target.aws_id, component_id)
        if own_aws2_err then return nil, own_aws2_err end

        local aws_create = cur_aws2 == nil
        local aws_update = cur_aws2 ~= nil and (
            cur_aws2.kind ~= want_aws.kind
            or not deep_equal(cur_aws2.meta, want_aws.meta)
            or not deep_equal(cur_aws2.data, want_aws.data)
        )
        if aws_create or aws_update then
            local c_aws = ov2:changes()
            if aws_create then
                c_aws:create(want_aws)
            else
                c_aws:update(want_aws)
            end
            local _, aws_apply_err = c_aws:apply()
            if aws_apply_err then return nil, aws_apply_err end
            return true, nil
        end
        return false, nil
    end)
    if step3_err then
        if created_new_envs then cleanup_staged_env_pair(target, cred_env, fp :: string) end
        return nil, step3_err
    end

    -- Step 4: Upsert cloudstorage.s3 and remove any stale cloudstorage.s3 / config.aws
    -- entries FIRST; ONLY after that apply succeeds, wipe stale RAM variables (including
    -- the superseded <old_fp16> pair on key rotation!) and delete stale env.variable entries.
    local step4_res, step4_err = with_overlay_retry(function(ov3: any): (any?, error?)
        local cur_s32, cs2_err = overlay_get_optional(ov3, target.storage_id)
        if cs2_err then return nil, cs2_err end
        local own_s32_err = check_ownership(cur_s32, target.storage_id, component_id)
        if own_s32_err then return nil, own_s32_err end

        local owned, f_err = find_owned_entries(ov3, component_id)
        if not owned then return nil, f_err end

        local s3_create = cur_s32 == nil
        local s3_update = cur_s32 ~= nil and (
            cur_s32.kind ~= want_s3.kind
            or not deep_equal(cur_s32.meta, want_s3.meta)
            or not deep_equal(cur_s32.data, want_s3.data)
            or (step3_changed == true)
        )

        local stale_storage: { string } = {}
        local stale_aws: { string } = {}
        local stale_envs: { { id: string, var_name: string? } } = {}
        for _, e in ipairs(owned.storage) do
            if type(e) == "table" and type(e.id) == "string" and e.id ~= target.storage_id then
                stale_storage[#stale_storage + 1] = e.id
            end
        end
        for _, e in ipairs(owned.aws) do
            if type(e) == "table" and type(e.id) == "string" and e.id ~= target.aws_id then
                stale_aws[#stale_aws + 1] = e.id
            end
        end
        for _, e in ipairs(owned.envs) do
            if type(e) == "table" and type(e.id) == "string" and e.id ~= cred_env.ak_env_id and e.id ~= cred_env.sk_env_id then
                stale_envs[#stale_envs + 1] = { id = e.id, var_name = entry_env_var(e) }
            end
        end
        table.sort(stale_storage)
        table.sort(stale_aws)
        table.sort(stale_envs, function(a, b) return a.id < b.id end)

        local applied = false
        if s3_create or s3_update or #stale_storage > 0 or #stale_aws > 0 then
            local changes = ov3:changes()
            if s3_create then
                changes:create(want_s3)
            elseif s3_update then
                changes:update(want_s3)
            end
            for _, id in ipairs(stale_storage) do
                changes:delete(id)
            end
            for _, id in ipairs(stale_aws) do
                changes:delete(id)
            end
            local _, apply_err = changes:apply()
            if apply_err then return nil, apply_err end
            applied = true
        end
        return { applied = applied, stale_envs = stale_envs }, nil
    end)
    if step4_err or not step4_res then return nil, step4_err end

    local stale_env_changed = false
    if #step4_res.stale_envs > 0 then
        local _, stale_err = delete_projected_set({}, {}, step4_res.stale_envs)
        if stale_err then return nil, stale_err end
        stale_env_changed = true
    end

    local changed = (step1_res.changed == true) or (step3_changed == true) or (step4_res.applied == true) or stale_env_changed

    return {
        projected = true,
        slug = target.slug,
        entry_id = target.storage_id,
        aws_entry_id = target.aws_id,
        bucket = bucket :: string,
        endpoint = endpoint.full,
        region = region :: string,
        changed = changed,
    }, nil
end

-- Idempotently projects component_id into versioned RAM-backed env.variable entries
-- (.ak.<fp16> / .sk.<fp16>), config.aws (${env:KICKSIDE_S3_<SLUG_HASH>_<FP16>_AK/SK}),
-- and cloudstorage.s3. Serialized through the DB-authoritative single-writer node-local
-- reconciler actor with ZERO cfg/secrets sent over IPC (executing directly only inside
-- the actor or when local unit-test hooks are injected).
function M.sync_connection(component_id: string, cfg: { [string]: any }?): (any?, error?)
    if type(component_id) ~= "string" or trim(component_id) == "" then
        return nil, invalid("component_id is required for storage projection")
    end
    if M._registry ~= registry or M._env ~= env or M.is_inside_reconciler_actor() then
        return M._sync_connection_locked(component_id, type(cfg) == "table" and (cfg :: { [string]: any }) or {})
    end
    return M.call_actor({
        op = "sync",
        component_id = component_id,
    })
end

-- Returns the projected cloudstorage.s3 entry metadata for component_id without
-- ever reading or returning secrets.
function M.get_projected_entry(component_id: string, cfg: { [string]: any }?): (any?, error?)
    local target, t_err = M.resolve_target(component_id, cfg)
    if not target then return nil, t_err end
    if not target.enabled then
        return {
            projected = false,
            exists = false,
            slug = target.slug,
        }, nil
    end

    local overlay, err = get_overlay()
    if not overlay then return nil, err end
    local s3_entry, s_err = overlay_get_optional(overlay, target.storage_id)
    if s_err then return nil, s_err end

    local owned_s3 = s3_entry ~= nil and check_ownership(s3_entry, target.storage_id, component_id) == nil
    return {
        projected = true,
        exists = owned_s3,
        slug = target.slug,
        entry_id = target.storage_id,
        aws_entry_id = target.aws_id,
        bucket = owned_s3 and type(s3_entry.data) == "table" and s3_entry.data.bucket or nil,
        endpoint = owned_s3 and type(s3_entry.data) == "table" and s3_entry.data.endpoint or nil,
    }, nil
end

return M
