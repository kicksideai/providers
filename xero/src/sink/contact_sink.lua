-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- kickside.data:writable sink for Xero Contacts (xero_contact).
-- Enforces writable_sink.origin(req), strict dest_ref validation (entity == "Contact",
-- tenant_id == conn.tenant_id, valid UUID id — failing closed as invalid_request
-- scope = "item"), maps errors.UNAVAILABLE from connection/settings validation to
-- provider_unavailable scope = "provider", and passes capacity RATE_LIMITED through.

local ctx = require("ctx")
local hash = require("hash")
local writable = require("writable")
local service = require("service")
local api = require("api")
local url_guard = require("url_guard")
local timestamp = require("timestamp")

local M = {}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function fail(code: string, message: string, retriable: boolean, scope: string, retry_after_ms: number?): { [string]: any }
    local err_obj: { [string]: any } = {
        code = code,
        message = tostring(message),
        retriable = retriable,
        scope = scope,
    }
    if code == "auth_expired" then
        err_obj.auth_expired = true
    end
    if retry_after_ms ~= nil then
        err_obj.retry_after_ms = math.floor(retry_after_ms)
    end
    local out: { [string]: any } = {
        success = false,
        error = err_obj,
    }
    if retry_after_ms ~= nil then
        out.retry_after_ms = math.floor(retry_after_ms)
    end
    return out
end

local function failure_from_result(result: any, action: string): { [string]: any }
    local r = type(result) == "table" and (result :: { [string]: any }) or {}
    local status = tonumber(r.status_code) or 0
    local msg = action .. ": " .. tostring(r.error or "request failed")
    if r.error_kind == "rate_limited" or status == 429 then
        return fail("rate_limited", msg, true, "capacity", tonumber(r.retry_after_ms) or 1000)
    end
    if status == 401 then
        return fail("auth_expired", msg, false, "connection")
    end
    if status == 403 then
        return fail("permission_denied", msg, false, "connection")
    end
    if status == 404 then
        return fail("not_found", msg, false, "item")
    end
    if status == 409 then
        return fail("conflict", msg, false, "item")
    end
    if status == 400 or status == 422 then
        return fail("invalid_request", msg, false, "item")
    end
    if r.error_code == "invalid_response" or r.error_kind == "invalid_response" or status >= 500 or status == 0 then
        return fail("provider_unavailable", msg, true, "provider")
    end
    return fail("provider_error", msg, false, "provider")
end

-- Extract dest_ref or dest_refs[map_slot or "default"].dest_ref per writable contract.
local function extract_raw_dest_ref(req: { [string]: any }): (boolean, any)
    if req.dest_ref ~= nil then
        return true, req.dest_ref
    end
    if type(req.dest_refs) == "table" then
        local slot = trim(req.map_slot)
        if slot == "" then slot = "default" end
        local entry = (req.dest_refs :: { [string]: any })[slot]
        if type(entry) == "table" and (entry :: { [string]: any }).dest_ref ~= nil then
            return true, (entry :: { [string]: any }).dest_ref
        end
    end
    return false, nil
end

-- Strict dest_ref validation: must be a table with entity == "Contact",
-- tenant_id == conn.tenant_id, and valid UUID id. Any mismatch fails closed as
-- invalid_request scope = "item".
local function validate_dest_ref(raw_ref: any, expected_tenant_id: string): (string?, { [string]: any }?)
    if type(raw_ref) ~= "table" then
        return nil, fail("invalid_request", "dest_ref must be an object with entity, tenant_id, and id", false, "item")
    end
    local ref = raw_ref :: { [string]: any }
    if ref.entity ~= "Contact" then
        return nil, fail("invalid_request", "dest_ref.entity must be 'Contact'", false, "item")
    end
    local ref_tenant, rt_err = url_guard.validate_uuid(ref.tenant_id, "dest_ref.tenant_id")
    if rt_err or not ref_tenant then
        return nil, fail("invalid_request", "dest_ref.tenant_id must be a valid UUID", false, "item")
    end
    if ref_tenant ~= expected_tenant_id then
        return nil, fail(
            "invalid_request",
            "dest_ref.tenant_id does not match the connection's Xero tenant_id",
            false,
            "item"
        )
    end
    local ref_id, id_err = url_guard.validate_uuid(ref.id, "dest_ref.id")
    if id_err or not ref_id then
        return nil, fail("invalid_request", "dest_ref.id must be a valid Contact UUID", false, "item")
    end
    return ref_id, nil
end

local function build_sink_contact_payload(input: { [string]: any }, is_create: boolean, identity_key: string): ({ [string]: any }?, { [string]: any }?)
    local payload: { [string]: any } = {}
    if is_create then
        local name, n_err = url_guard.req_string(input.name, "input.name", 255)
        if n_err then return nil, fail("invalid_request", tostring(n_err), false, "item") end
        payload.Name = name
    elseif input.name ~= nil then
        local name, n_err = url_guard.opt_string(input.name, "input.name", 255)
        if n_err then return nil, fail("invalid_request", tostring(n_err), false, "item") end
        payload.Name = name
    end

    local fields = {
        { "first_name", "FirstName", 255 },
        { "last_name", "LastName", 255 },
        { "email_address", "EmailAddress", 255 },
        { "account_number", "AccountNumber", 50 },
        { "contact_number", "ContactNumber", 50 },
        { "tax_number", "TaxNumber", 50 },
    }
    for _, spec in ipairs(fields) do
        local k = spec[1] :: string
        local xk = spec[2] :: string
        local max_len = spec[3] :: number
        local val, v_err = url_guard.opt_string(input[k], "input." .. k, max_len)
        if v_err then return nil, fail("invalid_request", tostring(v_err), false, "item") end
        if val then payload[xk] = val end
    end

    if input.phone ~= nil then
        local phone, p_err = url_guard.opt_string(input.phone, "input.phone", 50)
        if p_err then return nil, fail("invalid_request", tostring(p_err), false, "item") end
        if phone then
            payload.Phones = { { PhoneType = "DEFAULT", PhoneNumber = phone } }
        end
    end

    if is_create and payload.ContactNumber == nil and identity_key ~= "" then
        if #identity_key <= 50 and not identity_key:find("[%c]") then
            payload.ContactNumber = identity_key
        else
            -- Real KickSide automation identity_keys are length-prefixed 4-tuples (~115+ chars);
            -- derive a deterministic 35-char ContactNumber within Xero's 50-char limit.
            local digest, h_err = hash.sha256(identity_key)
            if h_err or type(digest) ~= "string" or #(digest :: string) < 32 then
                return nil, fail("provider_error", "Failed to derive ContactNumber from identity_key", true, "provider")
            end
            payload.ContactNumber = "ks-" .. (digest :: string):sub(1, 32)
        end
    end

    if next(payload) == nil then
        return nil, fail("invalid_request", "write input must include at least one contact field", false, "item")
    end
    return payload, nil
end

local function is_json_array(t: any): boolean
    if type(t) ~= "table" then return false end
    local count = 0
    local max_idx = 0
    for k, _ in pairs(t :: { [any]: any }) do
        if type(k) ~= "number" or k < 1 or k ~= math.floor(k) then return false end
        count = count + 1
        if k > max_idx then max_idx = k end
    end
    return max_idx == count
end

local function escape_where_string(s: string): string
    return (s:gsub("\\", "\\\\"):gsub('"', '\\"'))
end

-- Xero POST /Contacts matches on ContactID or exact Name (NOT ContactNumber).
-- When creating with a ContactNumber (e.g. from identity_key), look up any
-- existing contact (including ARCHIVED contacts, since ContactNumber remains
-- unique across archived records in Xero) so a renamed contact updates in place
-- and archived collisions fail deterministically as conflict instead of 400.
local function find_contact_by_number(http_api: any, conn: any, contact_number: string, deadline: string?): (string?, any?, error?)
    local where_clause = 'ContactNumber=="' .. escape_where_string(contact_number) .. '"'
    local res, req_err = http_api.get(conn, "/api.xro/2.0/Contacts", {
        where = where_clause,
        includeArchived = "true",
    }, nil, deadline)
    if req_err then
        if errors.is(req_err, errors.RATE_LIMITED) then
            return nil, nil, req_err
        end
        if errors.is(req_err, errors.PERMISSION_DENIED) then
            return nil, fail("permission_denied", tostring(req_err), false, "connection"), nil
        end
        if errors.is(req_err, errors.INVALID) then
            return nil, fail("invalid_request", tostring(req_err), false, "item"), nil
        end
        return nil, fail("provider_unavailable", tostring(req_err), true, "provider"), nil
    end
    if type(res) ~= "table" or res.success ~= true then
        return nil, failure_from_result(res, "lookup Xero contact by ContactNumber"), nil
    end
    local contacts = type(res.data) == "table" and (res.data :: { [string]: any }).Contacts or nil
    if not is_json_array(contacts) then
        return nil, fail("provider_unavailable", "Xero ContactNumber lookup missing Contacts array", true, "provider"), nil
    end
    local first = (contacts :: { any })[1]
    if type(first) == "table" then
        local row = first :: { [string]: any }
        if tostring(row.ContactStatus or ""):upper() == "ARCHIVED" then
            return nil, fail(
                "conflict",
                "Existing Xero contact matching ContactNumber is ARCHIVED and cannot be updated automatically",
                false,
                "item"
            ), nil
        end
        local cid, cid_err = url_guard.validate_uuid(row.ContactID, "ContactID")
        if cid_err or not cid then
            return nil, fail("provider_error", "Xero ContactNumber lookup returned invalid ContactID", true, "provider"), nil
        end
        return cid, nil, nil
    end
    return nil, nil, nil
end

function M.write(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.service or service
    local http_api = d.api or api

    -- Enforce writing origin per kickside.data:writable contract.
    local _, origin_err = writable.origin(r)
    if origin_err then return origin_err, nil end

    local idempotency_key = trim(r.idempotency_key)
    if idempotency_key == "" then
        return fail("invalid_request", "idempotency_key is required", false, "item"), nil
    end
    local identity_key = trim(r.identity_key)

    local sink_op = trim(r.sink_op)
    if sink_op ~= "upsert" then
        return fail("invalid_request", "unsupported sink_op: expected 'upsert'", false, "item"), nil
    end

    if type(r.input) ~= "table" then
        return fail("invalid_request", "write input must be a contact record object", false, "item"), nil
    end
    local input = r.input :: { [string]: any }
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local component_id = trim(d.component_id)
    if component_id == "" then component_id = trim(ctx.get("component_id")) end
    if component_id == "" then component_id = trim(r.component_id) end
    if component_id == "" then component_id = trim(config.connection_id) end
    if component_id == "" then
        return fail("invalid_config", "Xero connection_id is required", false, "flow"), nil
    end

    local deadline_raw = ctx.get("deadline")
    if type(deadline_raw) ~= "string" or deadline_raw == "" then
        deadline_raw = r.deadline
    end
    local deadline: string? = (type(deadline_raw) == "string" and deadline_raw ~= "") and deadline_raw or nil

    -- Resolve connection (write = true enforces ACCESS.WRITE, read_write mode, workspace settings, and tenant resolution).
    local conn, fail_res, conn_err = svc.load_and_resolve(component_id, true, deadline)
    if conn_err then
        if errors.is(conn_err, errors.RATE_LIMITED) then
            return nil, conn_err
        end
        -- Map UNAVAILABLE from validate_connection / settings read to provider_unavailable scope = "provider".
        if errors.is(conn_err, errors.UNAVAILABLE) then
            return fail("provider_unavailable", tostring(conn_err), true, "provider"), nil
        end
        if errors.is(conn_err, errors.PERMISSION_DENIED) then
            return fail("permission_denied", tostring(conn_err), false, "connection"), nil
        end
        if errors.is(conn_err, errors.NOT_FOUND) then
            return fail("not_found", tostring(conn_err), false, "connection"), nil
        end
        if errors.is(conn_err, errors.INVALID) then
            return fail("invalid_config", tostring(conn_err), false, "flow"), nil
        end
        return fail("provider_unavailable", tostring(conn_err), true, "provider"), nil
    end
    if fail_res then
        return failure_from_result(fail_res, "resolve Xero tenant"), nil
    end
    local tenant_id = tostring(conn.tenant_id or "")

    local has_ref, raw_ref = extract_raw_dest_ref(r)
    local target_contact_id: string? = nil
    if has_ref then
        local valid_id, ref_fail = validate_dest_ref(raw_ref, tenant_id)
        if ref_fail then return ref_fail, nil end
        target_contact_id = valid_id
    end

    local is_create = (target_contact_id == nil)
    local payload, p_fail = build_sink_contact_payload(input, is_create, identity_key)
    if p_fail or not payload then return p_fail, nil end

    -- Look up existing contact by ContactNumber before creating so retries with
    -- a renamed contact update the existing record instead of creating a duplicate.
    if is_create and type(payload.ContactNumber) == "string" and payload.ContactNumber ~= "" then
        local found_id, lookup_fail, lookup_err = find_contact_by_number(http_api, conn, payload.ContactNumber, deadline)
        if lookup_err then return nil, lookup_err end
        if lookup_fail then return lookup_fail, nil end
        if found_id then
            target_contact_id = found_id
            is_create = false
        end
    end

    local path: string
    if target_contact_id then
        payload.ContactID = target_contact_id
        path = "/api.xro/2.0/Contacts/" .. target_contact_id
    else
        path = "/api.xro/2.0/Contacts"
    end

    local res, req_err = http_api.post(conn, path, { Contacts = { payload } }, nil, deadline)
    if req_err then
        if errors.is(req_err, errors.RATE_LIMITED) then
            return nil, req_err
        end
        if errors.is(req_err, errors.PERMISSION_DENIED) then
            return fail("permission_denied", tostring(req_err), false, "connection"), nil
        end
        if errors.is(req_err, errors.INVALID) then
            return fail("invalid_request", tostring(req_err), false, "item"), nil
        end
        return fail("provider_unavailable", tostring(req_err), true, "provider"), nil
    end
    if type(res) ~= "table" or res.success ~= true then
        return failure_from_result(res, is_create and "create Xero contact" or "update Xero contact"), nil
    end

    local contacts = type(res.data) == "table" and (res.data :: { [string]: any }).Contacts or nil
    if not is_json_array(contacts) or #(contacts :: { any }) == 0 then
        return fail("provider_unavailable", "Xero contact write response missing Contacts record", true, "provider"), nil
    end
    local created = (contacts :: { any })[1] :: { [string]: any }
    local out_id, id_err = url_guard.validate_uuid(created.ContactID or target_contact_id, "ContactID")
    if id_err or not out_id then
        return fail("provider_error", "Xero contact write response missing valid ContactID", true, "provider"), nil
    end

    local parsed_ts = timestamp.parse(created.UpdatedDateUTC)
    local out: { [string]: any } = {
        success = true,
        result = is_create and "created" or "updated",
        dest_ref = {
            entity = "Contact",
            tenant_id = tenant_id,
            id = out_id,
        },
    }
    if parsed_ts then
        out.dest_version = parsed_ts.rfc3339nano
    end
    return out, nil
end

return M
