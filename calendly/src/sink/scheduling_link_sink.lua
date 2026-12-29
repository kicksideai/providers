-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- At-most-once Calendly single-use scheduling link writable sink
-- (kickside.data:writable). Enforces writable_sink.origin(req), required
-- idempotency_key, sink_op="upsert", ambient component_id precedence & mismatch
-- checks, ACCESS.WRITE, read_write access_mode, allowed_invitee_domains
-- guardrails, dest_ref { booking_url, owner, owner_type } parity noop, and
-- contract-valid provider_unavailable (retriable=true) on missing booking_url
-- after 2xx POST so at_most_once routes to UNCERTAIN with zero duplicate retry.

local ctx = require("ctx")
local time = require("time")
local service = require("service")
local url_guard = require("url_guard")
local writable = require("writable")

local M = {}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function failure(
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
    local out: { [string]: any } = {
        success = false,
        error = err_obj,
    }
    if type(retry_after_ms) == "number" and retry_after_ms >= 0 then
        local ms = math.floor(retry_after_ms)
        err_obj.retry_after_ms = ms
        out.retry_after_ms = ms
    end
    return out
end

local function from_api_failure(res: any, action: string): { [string]: any }
    local rt = type(res) == "table" and (res :: { [string]: any }) or {}
    local status = tonumber(rt.status_code) or 0
    local msg = action .. ": " .. tostring(rt.error or "Calendly request failed")
    local retry_ms = tonumber(rt.retry_after_ms)
    local pcode = type(rt.provider_code) == "string" and rt.provider_code or nil
    if rt.error_kind == "needs_reauth" or status == 401 then
        return failure("auth_expired", msg, false, "connection", nil, pcode)
    end
    if rt.error_kind == "invalid_response" then
        return failure("provider_unavailable", msg, true, "provider", retry_ms, pcode)
    end
    if rt.error_kind == "rate_limited" or status == 429 then
        return failure("rate_limited", msg, true, "provider", retry_ms or 1000, pcode)
    end
    if status == 403 then return failure("permission_denied", msg, false, "flow", nil, pcode) end
    if status == 404 then return failure("not_found", msg, false, "item", nil, pcode) end
    if status == 409 then return failure("conflict", msg, false, "item", nil, pcode) end
    if status == 400 or status == 422 then return failure("invalid_request", msg, false, "item", nil, pcode) end
    if status >= 500 or status == 0 then return failure("provider_unavailable", msg, true, "provider", retry_ms, pcode) end
    return failure("provider_error", msg, false, "item", nil, pcode)
end

local function resolve_dest_ref(req: { [string]: any }): { [string]: any }?
    if type(req.dest_ref) == "table" then
        return req.dest_ref :: { [string]: any }
    end
    if type(req.dest_refs) == "table" then
        local slot = trim(req.map_slot)
        if slot == "" then slot = "default" end
        local receipt = (req.dest_refs :: { [string]: any })[slot]
        if type(receipt) == "table" and type((receipt :: { [string]: any }).dest_ref) == "table" then
            return (receipt :: { [string]: any }).dest_ref :: { [string]: any }
        end
    end
    return nil
end

local function resolve_deadline(req: { [string]: any }): string?
    local d = trim(ctx.get("deadline"))
    if d == "" then d = trim(req.deadline) end
    return d ~= "" and d or nil
end

function M.write(value: unknown, deps: any?): (any?, error?)
    local req: { [string]: any } = type(value) == "table" and (value :: { [string]: any }) or {}
    local d: { [string]: any } = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.service or service

    local _origin, orig_fail = writable.origin(req)
    if orig_fail then
        return orig_fail, nil
    end

    if trim(req.idempotency_key) == "" then
        return failure("invalid_request", "idempotency_key is required", false, "item"), nil
    end

    if req.identity_key ~= nil then
        if type(req.identity_key) ~= "string" or trim(req.identity_key) == "" then
            return failure("invalid_request", "identity_key must be a non-empty string when provided", false, "item"), nil
        end
    end

    if type(req.input) ~= "table" then
        return failure("invalid_request", "write input must be a scheduling link record object", false, "item"), nil
    end

    local op = trim(req.sink_op)
    if op == "" then
        return failure("invalid_request", "sink_op is required (upsert)", false, "item"), nil
    end
    if op ~= "upsert" then
        return failure("invalid_request", "unsupported sink operation: " .. op, false, "item"), nil
    end

    local config: { [string]: any } = type(req.config) == "table" and (req.config :: { [string]: any }) or {}
    local input: { [string]: any } = req.input :: { [string]: any }

    local deps_cid = trim(d.component_id)
    local ctx_cid = trim(ctx.get("component_id"))
    local ambient_cid = deps_cid ~= "" and deps_cid or ctx_cid
    local req_cid = trim(req.component_id)
    local cfg_cid = trim(config.connection_id)

    if ambient_cid ~= "" then
        if (deps_cid ~= "" and ctx_cid ~= "" and deps_cid ~= ctx_cid)
            or (req_cid ~= "" and req_cid ~= ambient_cid)
            or (cfg_cid ~= "" and cfg_cid ~= ambient_cid) then
            return failure("permission_denied", "connection_id does not match the bound component_id", false, "flow"), nil
        end
    end

    local connection_id = ambient_cid
    if connection_id == "" then connection_id = req_cid end
    if connection_id == "" then connection_id = cfg_cid end
    if connection_id == "" then connection_id = trim(ctx.get("connection_id")) end
    if connection_id == "" then
        return failure("invalid_config", "config.connection_id is required for Calendly scheduling link sink", false, "flow"), nil
    end

    -- Validate connection credentials & read_write mode BEFORE item validation
    -- so broken connection config fails with invalid_config (scope="connection")
    -- instead of poisoning items.
    local conn, conn_err = svc.validate_connection(connection_id, true)
    if not conn then
        if conn_err and errors.is(conn_err, errors.INVALID) then
            return failure("invalid_config", tostring(conn_err), false, "connection"), nil
        end
        if conn_err and errors.is(conn_err, errors.NOT_FOUND) then
            return failure("not_found", tostring(conn_err), false, "connection"), nil
        end
        if conn_err and errors.is(conn_err, errors.PERMISSION_DENIED) then
            local det = conn_err:details()
            if type(det) == "table" and (det :: { [string]: any }).code == "needs_reauth" then
                return failure("auth_expired", tostring(conn_err), false, "connection"), nil
            end
        end
        if conn_err and (
            errors.is(conn_err, errors.UNAVAILABLE)
            or errors.is(conn_err, errors.TIMEOUT)
        ) then
            return failure("provider_unavailable", tostring(conn_err), true, "provider"), nil
        end
        return nil, conn_err
    end

    local src_rec: { [string]: any } = type(input.record) == "table" and (input.record :: { [string]: any }) or input
    local raw_owner = src_rec.event_type or src_rec.event_type_uri or src_rec.owner
    local owner_uri, _, owner_err = url_guard.validate_calendly_id_or_uri(raw_owner, "event_type", "event_type")
    if not owner_uri then
        return failure("invalid_request", tostring(owner_err or "event_type URI is required"), false, "item"), nil
    end

    if src_rec.max_event_count ~= nil and src_rec.max_event_count ~= 1 then
        return failure("invalid_request", "max_event_count must be 1 for single-use Calendly scheduling links", false, "item"), nil
    end

    local invitee_email: string? = nil
    if src_rec.invitee_email ~= nil then
        local valid_email, e_err = url_guard.validate_email(src_rec.invitee_email, "invitee_email")
        if not valid_email then
            return failure("invalid_request", tostring(e_err), false, "item"), nil
        end
        invitee_email = valid_email
    end

    local allowed_domains: { string } = type(conn) == "table" and type((conn :: { [string]: any }).allowed_invitee_domains) == "table"
        and ((conn :: { [string]: any }).allowed_invitee_domains :: { string }) or {}
    if #allowed_domains > 0 then
        if not invitee_email then
            return failure("permission_denied", "invitee_email is required when allowed_invitee_domains is configured", false, "item"), nil
        end
        if not url_guard.is_invitee_domain_allowed(invitee_email :: string, allowed_domains) then
            return failure("permission_denied", "Invitee email domain is not in Calendly allowed_invitee_domains", false, "item"), nil
        end
    end

    -- dest_ref parity noop: if an existing dest_ref already holds a valid
    -- single-use booking_url for the exact same owner + owner_type="EventType",
    -- return noop without minting a duplicate Calendly scheduling link!
    local dest_ref = resolve_dest_ref(req)
    if dest_ref ~= nil then
        local ref_owner_type = trim(dest_ref.owner_type)
        local ref_owner, _, ref_o_err = url_guard.validate_calendly_uri(dest_ref.owner, "event_type")
        local ref_burl, ref_b_err = url_guard.validate_booking_url(dest_ref.booking_url)
        if ref_owner_type ~= "EventType" or not ref_owner or ref_o_err or not ref_burl or ref_b_err then
            return failure("invalid_request", "dest_ref must carry valid { booking_url, owner, owner_type='EventType' }", false, "item"), nil
        end
        if ref_owner == owner_uri then
            local noop_out: { [string]: any } = {
                success = true,
                result = "noop",
                dest_ref = {
                    booking_url = ref_burl :: string,
                    owner = ref_owner :: string,
                    owner_type = "EventType",
                },
            }
            if type(req.dest_version) == "string" and trim(req.dest_version) ~= "" then
                noop_out.dest_version = trim(req.dest_version)
            end
            return noop_out, nil
        end
    end

    local write_res, write_err = svc.create_scheduling_link(connection_id, {
        event_type = owner_uri :: string,
        invitee_email = invitee_email,
        max_event_count = 1,
        confirm = true,
    }, resolve_deadline(req))

    if write_err then
        if errors.is(write_err, errors.PERMISSION_DENIED) then
            local det = write_err:details()
            if type(det) == "table" and (det :: { [string]: any }).code == "needs_reauth" then
                return failure("auth_expired", tostring(write_err), false, "connection"), nil
            end
            return nil, write_err
        end
        if errors.is(write_err, errors.RATE_LIMITED) then return nil, write_err end
        if errors.is(write_err, errors.NOT_FOUND) then return failure("not_found", tostring(write_err), false, "connection"), nil end
        if errors.is(write_err, errors.INVALID) then return failure("invalid_request", tostring(write_err), false, "item"), nil end
        return failure("provider_unavailable", tostring(write_err), true, "provider"), nil
    end

    if type(write_res) ~= "table" or (write_res :: { [string]: any }).success ~= true then
        return from_api_failure(write_res, "create Calendly scheduling link"), nil
    end

    local wrt = write_res :: { [string]: any }
    local link = type(wrt.scheduling_link) == "table" and (wrt.scheduling_link :: { [string]: any }) or nil
    local booking_url = link and trim(link.booking_url) or ""
    if booking_url == "" then
        -- Contract-valid provider_unavailable (retriable=true) on missing booking_url
        -- after 2xx POST so at_most_once routes to UNCERTAIN with zero duplicate retry.
        return failure(
            "provider_unavailable",
            "Calendly scheduling link POST succeeded (2xx) but omitted booking_url; delivery outcome is uncertain",
            true,
            "provider"
        ), nil
    end

    local valid_burl, burl_err = url_guard.validate_booking_url(booking_url)
    if not valid_burl then
        return failure("provider_unavailable", "Calendly returned invalid booking_url: " .. tostring(burl_err), true, "provider"), nil
    end

    local raw_link_owner = link and trim(link.owner) or ""
    local final_owner = owner_uri :: string
    if raw_link_owner ~= "" then
        local valid_owner, _, ro_err = url_guard.validate_calendly_uri(raw_link_owner, "event_type")
        if not valid_owner or ro_err or valid_owner ~= owner_uri then
            return failure(
                "provider_unavailable",
                "Calendly scheduling link POST succeeded (2xx) but returned unexpected owner URI; delivery outcome is uncertain",
                true,
                "provider"
            ), nil
        end
        final_owner = valid_owner :: string
    end
    local raw_link_owner_type = link and trim(link.owner_type) or ""
    if raw_link_owner_type ~= "" and raw_link_owner_type ~= "EventType" then
        return failure(
            "provider_unavailable",
            "Calendly scheduling link POST succeeded (2xx) but returned unexpected owner_type; delivery outcome is uncertain",
            true,
            "provider"
        ), nil
    end
    return {
        success = true,
        result = "created",
        dest_ref = {
            booking_url = valid_burl :: string,
            owner = final_owner,
            owner_type = "EventType",
        },
        dest_version = time.now():utc():format(url_guard.FIXED_RFC3339NANO_UTC),
    }, nil
end

return M
