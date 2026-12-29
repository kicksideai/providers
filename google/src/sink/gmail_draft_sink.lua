-- Writable Gmail surface for automation. This only creates/updates/deletes
-- drafts; it intentionally has no send operation.
local transport = require("transport")
local gmail = require("gmail")
local hash = require("hash")
local writable = require("writable")
local M = {}
local trim = require("text_trim").trim

local function fail(message: any, retriable: boolean?, code: string?, scope: string?): any
    return writable.fail(tostring(message), code or "provider_unavailable", retriable == true, scope or "provider")
end

local function non_negative_int(v: any): integer?
    local n = tonumber(v)
    if type(n) ~= "number" or n ~= n or n == math.huge or n == -math.huge then return nil end
    return math.max(0, math.floor(n))
end

local function is_capacity_error(err: any): boolean
    if type(err) ~= "userdata" or not errors.is(err, errors.RATE_LIMITED) then return false end
    local details = err.details and err:details() or nil
    return type(details) == "table" and details.scope == "capacity"
end

local function from_error(err: any, fallback: string, for_connect: boolean?): (any?, error?)
    if err == nil then
        if for_connect then
            local out = fail(fallback, false, "auth_expired", "connection")
            out.error.auth_expired = true
            return out, nil
        end
        return fail(fallback, true, "provider_unavailable", "provider"), nil
    end
    if is_capacity_error(err) then
        return nil, err
    end
    if errors.is(err, errors.PERMISSION_DENIED) then
        local out = fail(err, false, "auth_expired", "connection")
        out.error.auth_expired = true
        return out, nil
    elseif errors.is(err, errors.INVALID) then
        if for_connect then
            return fail(err, false, "invalid_config", "flow"), nil
        end
        return fail(err, false, "invalid_request", "item"), nil
    elseif errors.is(err, errors.NOT_FOUND) then
        if for_connect then
            return fail(err, false, "invalid_config", "flow"), nil
        end
        return fail(err, false, "not_found", "flow"), nil
    elseif errors.is(err, errors.RATE_LIMITED) then
        local out = fail(err, true, "rate_limited", "provider")
        local details = type(err) == "userdata" and err.details and err:details() or nil
        if type(details) == "table" then
            local delay = non_negative_int(details.retry_after_ms)
            if delay ~= nil then
                out.retry_after_ms = delay
                out.error.retry_after_ms = delay
            end
        end
        return out, nil
    elseif errors.is(err, errors.UNAVAILABLE) or errors.is(err, errors.TIMEOUT) then
        return fail(err, true, "provider_unavailable", "provider"), nil
    end
    if for_connect then
        local out = fail(err, false, "auth_expired", "connection")
        out.error.auth_expired = true
        return out, nil
    end
    return fail(err, true, "provider_unavailable", "provider"), nil
end

local function from_result(result: any, fallback: string): (any?, error?)
    if type(result) ~= "table" then
        return fail(fallback, true, "provider_unavailable", "provider"), nil
    end
    local status = tonumber(result.status_code) or 0
    local message = tostring(result.error or fallback)
    local code, retriable, scope = "provider_unavailable", true, "provider"
    if result.error_kind == "rate_limited" or status == 429 then
        local details = type(result.details) == "table" and result.details or nil
        if details ~= nil and details.scope == "capacity" then
            local copied: { [string]: any } = {}
            for k, v in pairs(details) do copied[k] = v end
            local delay = non_negative_int(result.retry_after_ms or copied.retry_after_ms)
            if delay ~= nil then copied.retry_after_ms = delay end
            return nil, errors.new({
                kind = errors.RATE_LIMITED,
                retryable = true,
                message = message,
                details = copied,
            })
        end
        local out = writable.fail(message, "rate_limited", true, "provider")
        local delay = non_negative_int(result.retry_after_ms)
        if delay ~= nil then
            out.retry_after_ms = delay
            out.error.retry_after_ms = delay
        end
        return out, nil
    elseif result.error_kind == "invalid_response" then
        code, retriable, scope = "provider_unavailable", true, "provider"
    elseif status == 401 then
        code, retriable, scope = "auth_expired", false, "connection"
    elseif status == 403 then
        code, retriable, scope = "permission_denied", false, "flow"
    elseif status == 404 then
        code, retriable, scope = "not_found", false, "flow"
    elseif status >= 400 and status < 500 then
        code, retriable, scope = "invalid_request", false, "item"
    elseif status >= 500 then
        code, retriable, scope = "provider_unavailable", true, "provider"
    end
    local out = fail(message, retriable, code, scope)
    if code == "auth_expired" then out.error.auth_expired = true end
    return out, nil
end

local function draft_ref(data, input)
    local message = type(data.message) == "table" and data.message or {}
    return {
        draft_id = trim(data.id or input.draft_id),
        thread_id = trim(message.threadId or input.thread_id),
    }
end
local function requested_draft_id(r, input)
    local ref = type(r.dest_ref) == "table" and r.dest_ref or nil
    if ref == nil and type(r.dest_refs) == "table" then
        local slot = trim(r.map_slot)
        if slot == "" then slot = "default" end
        local receipt = r.dest_refs[slot]
        if type(receipt) == "table" and type(receipt.dest_ref) == "table" then ref = receipt.dest_ref end
    end
    return trim(ref and ref.draft_id or input.draft_id)
end
local function content_digest(input)
    local encoded = {}
    for _, value in ipairs({
        input.to, input.cc, input.bcc, input.subject, input.body, input.html,
    }) do
        local text = type(value) == "string" and value or ""
        encoded[#encoded + 1] = tostring(#text) .. ":" .. text
    end
    local digest, err = hash.sha256(table.concat(encoded))
    if err then return nil, tostring(err) end
    return tostring(digest), nil
end
local function idempotency_message_id(connection_id, key)
    local digest, err = hash.sha256(connection_id .. "\0" .. key)
    if err then return nil, tostring(err) end
    return "<wippy-" .. tostring(digest) .. "@draft.local>", nil
end
local function recovered_draft(gm, conn, message_id, expected_digest)
    local recovered, call_err = gm.find_draft_by_message_id(conn, message_id)
    if call_err then
        local failure, typed_err = from_error(call_err, "Gmail draft recovery failed", false)
        return nil, failure, typed_err
    end
    if type(recovered) ~= "table" or recovered.success ~= true then
        local failure, typed_err = from_result(recovered, "Gmail draft recovery failed")
        return nil, failure, typed_err
    end
    if type(recovered.data) ~= "table" then return false, nil, nil end
    local message = type(recovered.data.message) == "table" and recovered.data.message or {}
    local payload = type(message.payload) == "table" and message.payload or {}
    local actual = gm.get_header(payload.headers or {}, "X-Wippy-Idempotency-Digest")
    if trim(actual) ~= expected_digest then
        return nil, fail("idempotency key was already used with a different Gmail draft payload", false, "conflict", "item"), nil
    end
    return draft_ref(recovered.data, {}), nil, nil
end
function M.write(req, deps)
    local r, d = type(req) == "table" and req or {}, type(deps) == "table" and deps or {}
    local _, origin_err = writable.origin(r)
    if origin_err then return origin_err end
    if trim(r.identity_key) == "" or trim(r.idempotency_key) == "" then
        return fail("identity_key and idempotency_key are required", false, "invalid_request", "item")
    end
    if type(r.input) ~= "table" then return fail("write input must be a record", false, "invalid_request", "item") end
    local tp, gm = d.transport or transport, d.gmail or gmail
    local config, input = type(r.config) == "table" and r.config or {}, type(r.input) == "table" and r.input or {}
    local connection_id = trim(config.connection_id)
    if connection_id == "" then
        return fail("config.connection_id is required", false, "invalid_config", "flow")
    end
    local op = trim(r.sink_op)
    if op == "" then
        op = "create"
    end
    if op ~= "create" and op ~= "update" and op ~= "delete" then
        return fail("gmail draft sink supports create, update, or delete only", false, "invalid_request", "item")
    end
    local conn, cerr = tp.connect(connection_id, true)
    if cerr and errors.is(cerr, errors.PERMISSION_DENIED) then return nil, cerr end
    if cerr or not conn then
        return from_error(cerr, "Google connection unavailable", true)
    end
    local result, call_err
    if op == "delete" then
        local draft_id = requested_draft_id(r, input)
        if draft_id == "" then
            return fail("dest_ref.draft_id or input.draft_id is required", false, "invalid_request", "item")
        end
        result, call_err = gm.delete_draft(conn, draft_id)
    else
        if trim(input.to) == "" then
            return fail("input.to is required", false, "invalid_request", "item")
        end
        local message = {
            to = input.to,
            cc = input.cc,
            bcc = input.bcc,
            subject = input.subject,
            body = input.body,
            html = input.html,
        }
        if op == "update" then
            local draft_id = requested_draft_id(r, input)
            if draft_id == "" then
                return fail("dest_ref.draft_id or input.draft_id is required", false, "invalid_request", "item")
            end
            result, call_err = gm.update_draft(conn, draft_id, message)
        else
            local key = trim(r.idempotency_key)
            if key == "" then return fail("idempotency_key is required for Gmail draft creation", false, "invalid_request", "item") end
            local digest, digest_err = content_digest(input)
            if not digest then return fail(digest_err or "could not hash Gmail draft", false, "invalid_request", "item") end
            local message_id, message_id_err = idempotency_message_id(connection_id, key)
            if not message_id then return fail(message_id_err or "could not derive Gmail draft identity", false, "invalid_request", "item") end
            local recovered, recovery_failure, recovery_err = recovered_draft(gm, conn, message_id, digest)
            if recovery_err then
                return nil, recovery_err
            end
            if recovery_failure then
                return recovery_failure
            end
            if recovered then
                return { success = true, result = "created", dest_ref = recovered }
            end
            message.message_id = message_id
            message.idempotency_digest = digest
            result, call_err = gm.create_draft(conn, message)
        end
    end
    if call_err then
        return from_error(call_err, "Gmail draft write failed", false)
    end
    if type(result) ~= "table" or result.success ~= true then
        return from_result(result, "Gmail draft write failed")
    end
    local data = type(result.data) == "table" and result.data or {}
    local ref = nil
    if op ~= "delete" then
        ref = draft_ref(data, { draft_id = requested_draft_id(r, input), thread_id = input.thread_id })
    end
    return {
        success = true,
        result = op == "delete" and "deleted" or op == "update" and "updated" or "created",
        dest_ref = ref,
    }
end
return M
