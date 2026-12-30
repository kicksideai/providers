-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped WhatsApp Business Cloud API service enforcing caller actor,
-- component READ/WRITE ACLs, strict NOT_FOUND hiding, server-side read_only refusal,
-- E.164 & allowed_recipient_prefixes enforcement, explicit confirm=true on writes,
-- media URL/token non-disclosure on get_media_metadata, paginated resource discovery,
-- and fail-closed response shape checks.

local security = require("security")
local component = require("component")
local url_guard = require("url_guard")
local api = require("api")
local webhook = require("webhook")

local M = {}
M._component = component
M._api = api
M._webhook = webhook

local DEFAULT_TIMEOUT_SECONDS = 30
local MAX_TEXT_BODY_LEN = 4096
local MAX_CAPTION_LEN = 1024
local MAX_FILENAME_LEN = 240
local MAX_DISCOVERY_SCAN_PAGES_PER_CALL = 5

local VALID_MEDIA_TYPES: { [string]: boolean } = {
    image = true,
    document = true,
    audio = true,
    video = true,
}

local VALID_TEMPLATE_STATUSES: { [string]: boolean } = {
    APPROVED = true,
    IN_APPEAL = true,
    PENDING = true,
    REJECTED = true,
    PENDING_DELETION = true,
    DELETED = true,
    DISABLED = true,
    PAUSED = true,
    LIMIT_EXCEEDED = true,
}

local VALID_TEMPLATE_CATEGORIES: { [string]: boolean } = {
    AUTHENTICATION = true,
    MARKETING = true,
    UTILITY = true,
}

local VALID_COMPONENT_TYPES: { [string]: boolean } = {
    header = true,
    body = true,
    button = true,
}

local VALID_PARAM_TYPES: { [string]: boolean } = {
    text = true,
    currency = true,
    date_time = true,
    image = true,
    document = true,
    video = true,
    payload = true,
    coupon_code = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

local function clamp_number(v: any, default_val: number, min_val: number, max_val: number): number
    local n = tonumber(v)
    if not n or n ~= n then return default_val end
    if n < min_val then return min_val end
    if n > max_val then return max_val end
    return math.floor(n)
end

local function is_json_array(v: any): boolean
    if type(v) ~= "table" then return false end
    local t = v :: { [any]: any }
    local count = 0
    for k, _ in pairs(t) do
        if type(k) ~= "number" or k < 1 or math.floor(k) ~= k then
            return false
        end
        count = count + 1
    end
    return count == #t
end

local function is_json_object_or_empty(v: any): boolean
    if type(v) ~= "table" then return false end
    for k, _ in pairs(v :: { [any]: any }) do
        if type(k) ~= "string" then return false end
    end
    return true
end

local function invalid_shape(status: any, expected: string): { [string]: any }
    return {
        success = false,
        status_code = tonumber(status) or 200,
        error_kind = "invalid_response",
        error = "WhatsApp Cloud API returned unexpected response shape (expected " .. expected .. ")",
        retryable = true,
    }
end

-- An unreadable success answer to a write leaves the write possibly applied.
local function unconfirmed_write(status: any, expected: string): { [string]: any }
    local res = invalid_shape(status, expected)
    res.retryable = false
    return res
end

local function load_connection(connection_id: any, write: boolean, deadline: string?): (any?, error?)
    if not security.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "WhatsApp requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or connection_id == "" then
        return nil, invalid("WhatsApp connection_id is required")
    end
    local cmp = M._component
    local required = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, err = cmp.get_runtime_context(connection_id, required)
    if err then
        if errors.is(err, errors.NOT_FOUND) or errors.is(err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "WhatsApp connection not found or inaccessible" })
        end
        return nil, err
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "WhatsApp connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }

    local phone_number_id, pid_err = url_guard.validate_numeric_id(cfg.phone_number_id, "phone_number_id")
    if not phone_number_id then return nil, pid_err end

    local waba_id, wid_err = url_guard.validate_numeric_id(cfg.waba_id, "waba_id")
    if not waba_id then return nil, wid_err end

    local access_token = type(cfg.access_token) == "string" and trim(cfg.access_token) or ""
    if access_token == "" then
        return nil, invalid("WhatsApp connection is missing an access_token")
    end

    local api_version, ver_err = url_guard.validate_api_version(cfg.api_version)
    if not api_version then return nil, ver_err end

    local access_mode = cfg.access_mode == "read_write" and "read_write" or "read_only"
    if write and access_mode ~= "read_write" then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "WhatsApp connection is configured in read-only mode" })
    end

    local prefixes, pref_err = url_guard.parse_recipient_prefixes(cfg.allowed_recipient_prefixes)
    if pref_err then return nil, pref_err end

    return {
        component_id = connection_id,
        connection_id = connection_id,
        phone_number_id = phone_number_id,
        waba_id = waba_id,
        access_token = access_token,
        app_secret = type(cfg.app_secret) == "string" and trim(cfg.app_secret) or "",
        webhook_verify_token = type(cfg.webhook_verify_token) == "string" and trim(cfg.webhook_verify_token) or "",
        api_version = api_version,
        access_mode = access_mode,
        allowed_recipient_prefixes = prefixes,
        has_recipient_allowlist = #prefixes > 0,
        timeout_seconds = clamp_number(cfg.timeout_seconds, DEFAULT_TIMEOUT_SECONDS, 5, 120),
        deadline = deadline,
    }, nil
end

-- Validates connection credentials, access_mode, and resolved origin before
-- item-level work (used by writable sink to classify broken connection/endpoint
-- config as invalid_config scope=connection instead of poisoning items).
-- Returns non-secret connection identity metadata (phone_number_id, waba_id,
-- api_version, access_mode) so callers can enforce cross-resource parity.
function M.validate_connection(connection_id: any, write: boolean): ({ [string]: any }?, error?)
    local conn, err = load_connection(connection_id, write, nil)
    if not conn then return nil, err end
    local origin, o_err = url_guard.resolve_origin()
    if not origin then return nil, o_err end
    return {
        phone_number_id = conn.phone_number_id,
        waba_id = conn.waba_id,
        api_version = conn.api_version,
        access_mode = conn.access_mode,
    }, nil
end

local function require_recipient_allowed(conn: any, raw_to: any): (string?, error?)
    local to, e_err = url_guard.validate_e164(raw_to, "to")
    if not to then return nil, e_err end
    if conn.has_recipient_allowlist and not url_guard.recipient_is_allowed(to :: string, conn.allowed_recipient_prefixes) then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Recipient phone number is not permitted by connection allowed_recipient_prefixes",
        })
    end
    return to, nil
end

local function extract_after_cursor(data: { [string]: any }): string?
    local paging = type(data.paging) == "table" and (data.paging :: { [string]: any }) or nil
    if not paging then return nil end
    -- Meta only signals another page when paging.next is present alongside paging.cursors.after.
    if type(paging.next) ~= "string" or trim(paging.next) == "" then
        return nil
    end
    local cursors = type(paging.cursors) == "table" and (paging.cursors :: { [string]: any }) or nil
    if cursors and type(cursors.after) == "string" and trim(cursors.after) ~= "" then
        return trim(cursors.after)
    end
    return nil
end

local function normalize_phone_number(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local id = type(r.id) == "string" and trim(r.id) or ""
    if id == "" then return nil end
    return {
        id = id,
        display_phone_number = type(r.display_phone_number) == "string" and r.display_phone_number or nil,
        verified_name = type(r.verified_name) == "string" and r.verified_name or nil,
        quality_rating = type(r.quality_rating) == "string" and r.quality_rating or nil,
        code_verification_status = type(r.code_verification_status) == "string" and r.code_verification_status or nil,
        status = type(r.status) == "string" and r.status or nil,
        platform_type = type(r.platform_type) == "string" and r.platform_type or nil,
    }
end

local function normalize_template(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local id = type(r.id) == "string" and trim(r.id) or (type(r.id) == "number" and tostring(math.floor(r.id)) or "")
    local name = type(r.name) == "string" and trim(r.name) or ""
    if id == "" or name == "" then return nil end
    return {
        id = id,
        name = name,
        status = type(r.status) == "string" and r.status or "UNKNOWN",
        category = type(r.category) == "string" and r.category or "UNKNOWN",
        language = type(r.language) == "string" and r.language or "",
        rejected_reason = type(r.rejected_reason) == "string" and r.rejected_reason or nil,
        components = is_json_array(r.components) and r.components or {},
    }
end

local function validate_document_filename(raw: any, label: string): (string?, error?)
    if type(raw) ~= "string" or trim(raw) == "" or #raw > MAX_FILENAME_LEN or (raw :: string):find("[%c/\\]") then
        return nil, invalid(label .. " must be a safe string of 1–240 characters")
    end
    return trim(raw), nil
end

-- Validates optional Meta template components array (header/body/button parameters),
-- enforcing strict type checks, media URL validation via url_guard, and filename sanitization.
local function validate_template_components(raw: any): ({ any }?, error?)
    if raw == nil then return nil, nil end
    if not is_json_array(raw) then
        return nil, invalid("components must be an array of WhatsApp template component objects")
    end
    local arr = raw :: { any }
    if #arr > 20 then
        return nil, invalid("components must contain at most 20 entries")
    end
    local out: { any } = {}
    for idx, item in ipairs(arr) do
        if not is_json_object_or_empty(item) then
            return nil, invalid("components[" .. tostring(idx) .. "] must be an object")
        end
        local c = item :: { [string]: any }
        if type(c.type) ~= "string" then
            return nil, invalid("components[" .. tostring(idx) .. "].type must be a string")
        end
        local ctype = string.lower(trim(c.type))
        if not VALID_COMPONENT_TYPES[ctype] then
            return nil, invalid("components[" .. tostring(idx) .. "].type must be 'header', 'body', or 'button'")
        end
        if not is_json_array(c.parameters) then
            return nil, invalid("components[" .. tostring(idx) .. "].parameters must be an array")
        end
        local params_in = c.parameters :: { any }
        if #params_in > 20 then
            return nil, invalid("components[" .. tostring(idx) .. "].parameters must contain at most 20 entries")
        end
        local clean_params: { any } = {}
        for pidx, pitem in ipairs(params_in) do
            if not is_json_object_or_empty(pitem) then
                return nil, invalid("components[" .. tostring(idx) .. "].parameters[" .. tostring(pidx) .. "] must be an object")
            end
            local p = pitem :: { [string]: any }
            if type(p.type) ~= "string" then
                return nil, invalid("components[" .. tostring(idx) .. "].parameters[" .. tostring(pidx) .. "].type must be a string")
            end
            local ptype = string.lower(trim(p.type))
            if not VALID_PARAM_TYPES[ptype] then
                return nil, invalid("unsupported template parameter type: " .. tostring(p.type))
            end
            local cp: { [string]: any } = { type = ptype }
            if ptype == "text" then
                if type(p.text) ~= "string" or p.text == "" or #p.text > 1024 then
                    return nil, invalid("text template parameter must be a non-empty string (<= 1024 chars)")
                end
                cp.text = p.text
                if p.parameter_name ~= nil then
                    if type(p.parameter_name) ~= "string" or trim(p.parameter_name) == "" then
                        return nil, invalid("text template parameter_name must be a non-empty string")
                    end
                    cp.parameter_name = trim(p.parameter_name)
                end
            elseif ptype == "payload" then
                if type(p.payload) ~= "string" or p.payload == "" or #p.payload > 256 then
                    return nil, invalid("payload template parameter must be a non-empty string (<= 256 chars)")
                end
                cp.payload = p.payload
            elseif ptype == "coupon_code" then
                if type(p.coupon_code) ~= "string" or p.coupon_code == "" or #p.coupon_code > 20 then
                    return nil, invalid("coupon_code template parameter must be a non-empty string (<= 20 chars)")
                end
                cp.coupon_code = p.coupon_code
            elseif ptype == "currency" then
                if not is_json_object_or_empty(p.currency) then
                    return nil, invalid("currency template parameter requires a currency object")
                end
                cp.currency = p.currency
            elseif ptype == "date_time" then
                if not is_json_object_or_empty(p.date_time) then
                    return nil, invalid("date_time template parameter requires a date_time object")
                end
                cp.date_time = p.date_time
            else
                -- image | document | video
                local media_obj = type(p[ptype]) == "table" and (p[ptype] :: { [string]: any }) or nil
                if not media_obj then
                    return nil, invalid(ptype .. " template parameter requires a '" .. ptype .. "' object")
                end
                if media_obj.id ~= nil and type(media_obj.id) ~= "string" then
                    return nil, invalid(ptype .. ".id must be a string of digits")
                end
                if media_obj.link ~= nil and type(media_obj.link) ~= "string" then
                    return nil, invalid(ptype .. ".link must be an HTTPS URL string")
                end
                local has_id = media_obj.id ~= nil and trim(media_obj.id) ~= ""
                local has_link = media_obj.link ~= nil and trim(media_obj.link) ~= ""
                if (has_id and has_link) or (not has_id and not has_link) then
                    return nil, invalid(ptype .. " template parameter must provide exactly one of id or link")
                end
                local clean_media: { [string]: any } = {}
                if has_id then
                    local mid, m_err = url_guard.validate_numeric_id(media_obj.id, ptype .. ".id")
                    if not mid then return nil, m_err end
                    clean_media.id = mid
                else
                    local safe_link, l_err = url_guard.validate_public_media_url(media_obj.link, ptype .. ".link")
                    if not safe_link then return nil, l_err end
                    clean_media.link = safe_link
                end
                if ptype == "document" and media_obj.filename ~= nil then
                    local fname, fn_err = validate_document_filename(media_obj.filename, "document.filename")
                    if not fname then return nil, fn_err end
                    clean_media.filename = fname
                end
                cp[ptype] = clean_media
            end
            clean_params[#clean_params + 1] = cp
        end

        local comp: { [string]: any } = {
            type = ctype,
            parameters = clean_params,
        }
        if ctype == "button" then
            if type(c.sub_type) ~= "string" then
                return nil, invalid("button component sub_type must be a string")
            end
            local st = string.lower(trim(c.sub_type))
            if st ~= "quick_reply" and st ~= "url" and st ~= "copy_code" and st ~= "catalog" then
                return nil, invalid("button component sub_type must be quick_reply, url, copy_code, or catalog")
            end
            comp.sub_type = st
            local idx_str: string
            if type(c.index) == "number" and math.floor(c.index) == c.index and c.index >= 0 then
                idx_str = tostring(math.floor(c.index))
            elseif type(c.index) == "string" then
                idx_str = trim(c.index)
            else
                return nil, invalid("button component requires a numeric index")
            end
            if not idx_str:match("^[0-9]+$") then
                return nil, invalid("button component requires a numeric index")
            end
            comp.index = idx_str
        end
        out[#out + 1] = comp
    end
    return out, nil
end

-- ─── Connection lifecycle probes ─────────────────────────────────────────

-- Probes GET /{api_version}/{phone_number_id}?fields=id,display_phone_number,verified_name,quality_rating
-- and verifies the returned id strictly matches conn.phone_number_id.
function M.test_connection(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false, deadline)
    if not conn then return nil, err end
    local origin, o_err = url_guard.resolve_origin()
    if not origin then return nil, o_err end

    local res, r_err = M._api.get_phone_number(conn, "id,display_phone_number,verified_name,quality_rating", deadline)
    if not res then return nil, r_err end
    if not res.success then
        return {
            success = false,
            error = tostring(res.error or "WhatsApp test_connection failed"),
        }, nil
    end
    if not is_json_object_or_empty(res.data) then
        return {
            success = false,
            error = "WhatsApp Cloud API returned unexpected response shape for phone number lookup",
        }, nil
    end
    local d = res.data :: { [string]: any }
    local returned_id = type(d.id) == "string" and trim(d.id) or (type(d.id) == "number" and tostring(math.floor(d.id)) or "")
    if returned_id ~= conn.phone_number_id then
        return {
            success = false,
            error = "WhatsApp Cloud API returned mismatched phone_number_id",
        }, nil
    end
    return {
        success = true,
        details = {
            phone_number_id = conn.phone_number_id,
            waba_id = conn.waba_id,
            display_phone_number = type(d.display_phone_number) == "string" and d.display_phone_number or nil,
            verified_name = type(d.verified_name) == "string" and d.verified_name or nil,
            quality_rating = type(d.quality_rating) == "string" and d.quality_rating or nil,
            api_version = conn.api_version,
            api_origin = origin,
            access_mode = conn.access_mode,
        },
    }, nil
end

local function normalize_discovery_type(raw: string): string?
    local t = string.lower(raw)
    if t == "whatsapp_template" or t == "template" or t == "templates" or t == "message_template" then
        return "whatsapp_template"
    elseif t == "whatsapp_phone_number" or t == "phone_number" or t == "phone_numbers" then
        return "whatsapp_phone_number"
    end
    return nil
end

local function parse_discovery_cursor(raw: string): (string?, string?)
    local phase, after_tok = raw:match("^([tp]):(.*)$")
    if not phase then return nil, nil end
    if after_tok ~= "" then
        local valid_after, c_err = url_guard.validate_cursor(after_tok, "cursor")
        if c_err then return nil, nil end
        return phase, valid_after
    end
    return phase, nil
end

local function resource_matches_query(row: { [string]: any }, q_lower: string): boolean
    if q_lower == "" then return true end
    if string.lower(tostring(row.id or "")):find(q_lower, 1, true) ~= nil then return true end
    if string.lower(tostring(row.name or "")):find(q_lower, 1, true) ~= nil then return true end
    if type(row.description) == "string" and string.lower(row.description):find(q_lower, 1, true) ~= nil then
        return true
    end
    return false
end

-- Conforms strictly to kickside.connection:connection.discover_resources
-- (additionalProperties: false -> ONLY { success, resources?, next_cursor?, error? }).
-- Streams Meta Graph paging.cursors.after directly across approved Message Templates
-- (phase "t:<after>") and WABA Phone Numbers (phase "p:<after>") with zero arbitrary
-- cap and selectable = true on every item.
function M.discover_resources(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false, deadline)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    if a.type ~= nil and type(a.type) ~= "string" then
        return { success = false, error = "type must be a string" }, nil
    end
    if a.q ~= nil and type(a.q) ~= "string" then
        return { success = false, error = "q must be a string" }, nil
    end
    if a.cursor ~= nil and type(a.cursor) ~= "string" then
        return { success = false, error = "cursor must be a string" }, nil
    end

    local filter_type_raw = trim(a.type)
    local want_templates = true
    local want_phones = true
    if filter_type_raw ~= "" then
        local canonical = normalize_discovery_type(filter_type_raw)
        if not canonical then
            return { success = true, resources = {} }, nil
        end
        want_templates = canonical == "whatsapp_template"
        want_phones = canonical == "whatsapp_phone_number"
    end

    local q_lower = string.lower(trim(a.q))
    local limit = clamp_number(a.limit, 100, 1, 100)
    local phase = want_templates and "t" or "p"
    local after_tok: string? = nil

    local cursor_str = trim(a.cursor)
    if cursor_str ~= "" then
        local p, tok = parse_discovery_cursor(cursor_str)
        if not p then
            return { success = false, error = "Invalid WhatsApp discovery cursor" }, nil
        end
        if (p == "t" and not want_templates) or (p == "p" and not want_phones) then
            return { success = false, error = "WhatsApp discovery cursor does not match requested type" }, nil
        end
        phase = p :: string
        after_tok = tok
    end

    local template_caps: { string } = conn.access_mode == "read_write"
        and { "read", "write", "source" }
        or { "read", "source" }
    local phone_caps: { string } = conn.access_mode == "read_write"
        and { "read", "write", "sink" }
        or { "read" }

    local page: { any } = {}
    local next_cursor: string? = nil

    local function fetch_template_page(cur_after: string?): ({ [string]: any }?, string?, error?)
        local res, r_err = M._api.list_templates(conn, {
            status = "APPROVED",
            limit = limit,
            after = cur_after,
        }, deadline)
        if not res then return nil, nil, r_err end
        if not res.success then
            return { success = false, error = tostring(res.error or "Failed to discover WhatsApp message templates") }, nil, nil
        end
        if not is_json_object_or_empty(res.data) or not is_json_array((res.data :: { [string]: any }).data) then
            return { success = false, error = "WhatsApp Cloud API returned unexpected response shape while discovering templates" }, nil, nil
        end
        local d = res.data :: { [string]: any }
        for _, raw_t in ipairs(d.data :: { any }) do
            local t = normalize_template(raw_t)
            if t and (t.status == "APPROVED" or t.status == "UNKNOWN") then
                local row: { [string]: any } = {
                    type = "whatsapp_template",
                    id = tostring(t.id),
                    key = tostring(t.name) .. ":" .. tostring(t.language),
                    name = tostring(t.name),
                    description = tostring(t.category) .. " (" .. tostring(t.language) .. ")",
                    selectable = true,
                    capabilities = template_caps,
                    metadata = {
                        waba_id = conn.waba_id,
                        status = t.status,
                        category = t.category,
                        language = t.language,
                    },
                }
                if resource_matches_query(row, q_lower) then
                    page[#page + 1] = row
                end
            end
        end
        local na = extract_after_cursor(d)
        if na and cur_after and na == cur_after then
            return { success = false, error = "WhatsApp Cloud API returned non-advancing template discovery cursor" }, nil, nil
        end
        return nil, na, nil
    end

    local function fetch_phone_page(cur_after: string?): ({ [string]: any }?, string?, error?)
        local res, r_err = M._api.list_phone_numbers(conn, {
            limit = limit,
            after = cur_after,
        }, deadline)
        if not res then return nil, nil, r_err end
        if not res.success then
            return { success = false, error = tostring(res.error or "Failed to discover WhatsApp phone numbers") }, nil, nil
        end
        if not is_json_object_or_empty(res.data) or not is_json_array((res.data :: { [string]: any }).data) then
            return { success = false, error = "WhatsApp Cloud API returned unexpected response shape while discovering phone numbers" }, nil, nil
        end
        local d = res.data :: { [string]: any }
        for _, raw_p in ipairs(d.data :: { any }) do
            local p = normalize_phone_number(raw_p)
            if p then
                local label = type(p.verified_name) == "string" and p.verified_name ~= ""
                    and (p.verified_name .. (type(p.display_phone_number) == "string" and (" (" .. p.display_phone_number .. ")") or ""))
                    or tostring(p.display_phone_number or p.id)
                local row: { [string]: any } = {
                    type = "whatsapp_phone_number",
                    id = tostring(p.id),
                    key = tostring(p.id),
                    name = label,
                    description = type(p.display_phone_number) == "string" and p.display_phone_number or nil,
                    selectable = true,
                    capabilities = phone_caps,
                    metadata = {
                        waba_id = conn.waba_id,
                        display_phone_number = p.display_phone_number,
                        verified_name = p.verified_name,
                        quality_rating = p.quality_rating,
                    },
                }
                if resource_matches_query(row, q_lower) then
                    page[#page + 1] = row
                end
            end
        end
        local na = extract_after_cursor(d)
        if na and cur_after and na == cur_after then
            return { success = false, error = "WhatsApp Cloud API returned non-advancing phone number discovery cursor" }, nil, nil
        end
        return nil, na, nil
    end

    if phase == "t" then
        local cur = after_tok
        local max_scans = q_lower ~= "" and MAX_DISCOVERY_SCAN_PAGES_PER_CALL or 1
        local next_after: string? = nil
        for _ = 1, max_scans do
            local fail_obj, na, call_err = fetch_template_page(cur)
            if call_err then return nil, call_err end
            if fail_obj then return fail_obj, nil end
            next_after = na
            if #page > 0 or not next_after then
                break
            end
            cur = next_after
        end
        if next_after then
            next_cursor = "t:" .. (next_after :: string)
        elseif want_phones then
            if #page == 0 then
                -- Transition immediately into phone numbers when the final template page yielded 0 items
                phase = "p"
                after_tok = nil
            else
                next_cursor = "p:"
            end
        end
    end

    if phase == "p" then
        local cur = after_tok
        local max_scans = q_lower ~= "" and MAX_DISCOVERY_SCAN_PAGES_PER_CALL or 1
        local next_after: string? = nil
        for _ = 1, max_scans do
            local fail_obj, na, call_err = fetch_phone_page(cur)
            if call_err then return nil, call_err end
            if fail_obj then return fail_obj, nil end
            next_after = na
            if #page > 0 or not next_after then
                break
            end
            cur = next_after
        end
        if next_after then
            next_cursor = "p:" .. (next_after :: string)
        end
    end

    local out: { [string]: any } = {
        success = true,
        resources = page,
    }
    if next_cursor then
        out.next_cursor = next_cursor
    end
    return out, nil
end

-- ─── Read operations (ACCESS.READ) ──────────────────────────────────────

function M.get_phone_profile(connection_id: any, _args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false, deadline)
    if not conn then return nil, err end

    local phone_res, p_err = M._api.get_phone_number(
        conn,
        "id,display_phone_number,verified_name,quality_rating,code_verification_status,platform_type,status",
        deadline
    )
    if not phone_res then return nil, p_err end
    if not phone_res.success then return phone_res, nil end
    if not is_json_object_or_empty(phone_res.data) then
        return invalid_shape(phone_res.status_code, "phone number object"), nil
    end

    local profile_res, pr_err = M._api.get_business_profile(conn, deadline)
    if not profile_res then return nil, pr_err end
    local business_profile: any = nil
    if profile_res.success and is_json_object_or_empty(profile_res.data) then
        local pd = (profile_res.data :: { [string]: any }).data
        if is_json_array(pd) and type((pd :: { any })[1]) == "table" then
            local raw_prof = (pd :: { any })[1] :: { [string]: any }
            business_profile = {
                about = type(raw_prof.about) == "string" and raw_prof.about or nil,
                address = type(raw_prof.address) == "string" and raw_prof.address or nil,
                description = type(raw_prof.description) == "string" and raw_prof.description or nil,
                email = type(raw_prof.email) == "string" and raw_prof.email or nil,
                vertical = type(raw_prof.vertical) == "string" and raw_prof.vertical or nil,
                websites = is_json_array(raw_prof.websites) and raw_prof.websites or nil,
                profile_picture_url = type(raw_prof.profile_picture_url) == "string" and raw_prof.profile_picture_url or nil,
            }
        end
    elseif not profile_res.success and profile_res.status_code ~= 403 and profile_res.status_code ~= 404 then
        return profile_res, nil
    end

    local pn = normalize_phone_number(phone_res.data)
    if not pn then
        return invalid_shape(phone_res.status_code, "phone number with id"), nil
    end
    return {
        success = true,
        waba_id = conn.waba_id,
        phone_number = pn,
        business_profile = business_profile,
    }, nil
end

function M.list_phone_numbers(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false, deadline)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local limit = clamp_number(a.limit, 50, 1, 100)
    local after, c_err = url_guard.validate_cursor(a.after, "after")
    if c_err then return nil, c_err end

    local res, r_err = M._api.list_phone_numbers(conn, { limit = limit, after = after }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object_or_empty(res.data) or not is_json_array((res.data :: { [string]: any }).data) then
        return invalid_shape(res.status_code, "phone_numbers response with data array"), nil
    end
    local d = res.data :: { [string]: any }
    local phones: { any } = {}
    for _, raw_p in ipairs(d.data :: { any }) do
        local p = normalize_phone_number(raw_p)
        if p then phones[#phones + 1] = p end
    end
    local next_after = extract_after_cursor(d)
    return {
        success = true,
        waba_id = conn.waba_id,
        phone_numbers = phones,
        count = #phones,
        next_after = next_after,
        has_more = next_after ~= nil,
    }, nil
end

function M.list_templates(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false, deadline)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local status: string? = nil
    if a.status ~= nil and trim(a.status) ~= "" then
        local st = string.upper(trim(a.status))
        if not VALID_TEMPLATE_STATUSES[st] then
            return nil, invalid("status must be a valid WhatsApp template status (e.g. APPROVED, PENDING, REJECTED)")
        end
        status = st
    elseif a.status ~= nil and type(a.status) ~= "string" then
        return nil, invalid("status must be a string")
    end

    local category: string? = nil
    if a.category ~= nil and trim(a.category) ~= "" then
        local cat = string.upper(trim(a.category))
        if not VALID_TEMPLATE_CATEGORIES[cat] then
            return nil, invalid("category must be AUTHENTICATION, MARKETING, or UTILITY")
        end
        category = cat
    elseif a.category ~= nil and type(a.category) ~= "string" then
        return nil, invalid("category must be a string")
    end

    local language: string? = nil
    if a.language ~= nil and trim(a.language) ~= "" then
        local lang, l_err = url_guard.validate_language_code(a.language, "language")
        if not lang then return nil, l_err end
        language = lang
    elseif a.language ~= nil and type(a.language) ~= "string" then
        return nil, invalid("language must be a string")
    end

    local name: string? = nil
    if a.name ~= nil and trim(a.name) ~= "" then
        local n, n_err = url_guard.validate_template_name(a.name, "name")
        if not n then return nil, n_err end
        name = n
    elseif a.name ~= nil and type(a.name) ~= "string" then
        return nil, invalid("name must be a string")
    end

    local limit = clamp_number(a.limit, 50, 1, 100)
    local after, c_err = url_guard.validate_cursor(a.after, "after")
    if c_err then return nil, c_err end

    local res, r_err = M._api.list_templates(conn, {
        status = status,
        category = category,
        language = language,
        name = name,
        limit = limit,
        after = after,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object_or_empty(res.data) or not is_json_array((res.data :: { [string]: any }).data) then
        return invalid_shape(res.status_code, "message_templates response with data array"), nil
    end

    local d = res.data :: { [string]: any }
    local templates: { any } = {}
    for _, raw_t in ipairs(d.data :: { any }) do
        local t = normalize_template(raw_t)
        if t then templates[#templates + 1] = t end
    end
    local next_after = extract_after_cursor(d)
    return {
        success = true,
        waba_id = conn.waba_id,
        templates = templates,
        count = #templates,
        next_after = next_after,
        has_more = next_after ~= nil,
    }, nil
end

function M.get_template(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false, deadline)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    if a.template_id ~= nil and type(a.template_id) ~= "string" then
        return nil, invalid("template_id must be a string of digits")
    end
    if a.name ~= nil and type(a.name) ~= "string" then
        return nil, invalid("name must be a string")
    end
    if a.language ~= nil and type(a.language) ~= "string" then
        return nil, invalid("language must be a string")
    end

    local has_id = a.template_id ~= nil and trim(a.template_id) ~= ""
    local has_name = a.name ~= nil and trim(a.name) ~= ""
    if not has_id and not has_name then
        return nil, invalid("get_template requires either template_id or name")
    end

    if has_id then
        local tid, t_err = url_guard.validate_numeric_id(a.template_id, "template_id")
        if not tid then return nil, t_err end
        local res, r_err = M._api.get_template(conn, tid :: string, deadline)
        if not res then return nil, r_err end
        if not res.success then return res, nil end
        local tmpl = normalize_template(res.data)
        if not tmpl then
            return invalid_shape(res.status_code, "template object"), nil
        end
        return {
            success = true,
            waba_id = conn.waba_id,
            template = tmpl,
        }, nil
    end

    local name, n_err = url_guard.validate_template_name(a.name, "name")
    if not name then return nil, n_err end
    local language: string? = nil
    if a.language ~= nil and trim(a.language) ~= "" then
        local lang, l_err = url_guard.validate_language_code(a.language, "language")
        if not lang then return nil, l_err end
        language = lang
    elseif a.language ~= nil and type(a.language) ~= "string" then
        return nil, invalid("language must be a string")
    end

    local res, r_err = M._api.list_templates(conn, {
        name = name,
        language = language,
        limit = 25,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object_or_empty(res.data) or not is_json_array((res.data :: { [string]: any }).data) then
        return invalid_shape(res.status_code, "message_templates response with data array"), nil
    end

    local matches: { { [string]: any } } = {}
    for _, raw_t in ipairs((res.data :: { [string]: any }).data :: { any }) do
        local t = normalize_template(raw_t)
        if t and t.name == name and (language == nil or t.language == language) then
            matches[#matches + 1] = t
        end
    end
    if #matches == 0 then
        return {
            success = false,
            status_code = 404,
            error = "WhatsApp message template '" .. (name :: string) .. "' not found",
        }, nil
    end
    return {
        success = true,
        waba_id = conn.waba_id,
        template = matches[1],
        matches_count = #matches,
    }, nil
end

-- Returns strictly sanitized media metadata (id, messaging_product, mime_type,
-- sha256, file_size) WITHOUT exposing temporary download URLs or tokens.
function M.get_media_metadata(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false, deadline)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local mid, m_err = url_guard.validate_numeric_id(a.media_id, "media_id")
    if not mid then return nil, m_err end

    local res, r_err = M._api.get_media_metadata(conn, mid :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object_or_empty(res.data) then
        return invalid_shape(res.status_code, "media metadata object"), nil
    end
    local d = res.data :: { [string]: any }
    local id_out = type(d.id) == "string" and trim(d.id) or mid
    return {
        success = true,
        media = {
            id = id_out,
            messaging_product = type(d.messaging_product) == "string" and d.messaging_product or "whatsapp",
            mime_type = type(d.mime_type) == "string" and d.mime_type or nil,
            sha256 = type(d.sha256) == "string" and d.sha256 or nil,
            file_size = tonumber(d.file_size),
        },
    }, nil
end

-- ─── Write operations (ACCESS.WRITE + access_mode == "read_write") ──────

local function extract_sent_wamid(data: any): string?
    if not is_json_object_or_empty(data) then return nil end
    local msgs = (data :: { [string]: any }).messages
    if not is_json_array(msgs) then return nil end
    local first = (msgs :: { any })[1]
    if type(first) == "table" and type((first :: { [string]: any }).id) == "string" then
        local id = trim((first :: { [string]: any }).id)
        if id ~= "" then return id end
    end
    return nil
end

function M.send_text(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true, deadline)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to send a WhatsApp text message")
    end

    local to, to_err = require_recipient_allowed(conn, a.to)
    if not to then return nil, to_err end

    if type(a.body) ~= "string" then
        return nil, invalid("body must be a non-empty string")
    end
    local body = a.body :: string
    if trim(body) == "" then
        return nil, invalid("body must not be empty")
    end
    if #body > MAX_TEXT_BODY_LEN then
        return nil, invalid("body exceeds maximum length of 4096 characters")
    end

    local payload: { [string]: any } = {
        messaging_product = "whatsapp",
        recipient_type = "individual",
        to = to,
        type = "text",
        text = {
            preview_url = a.preview_url == true,
            body = body,
        },
    }
    if a.reply_to_wamid ~= nil and trim(a.reply_to_wamid) ~= "" then
        local rmid, rm_err = url_guard.validate_wamid(a.reply_to_wamid, "reply_to_wamid")
        if not rmid then return nil, rm_err end
        payload.context = { message_id = rmid }
    elseif a.reply_to_wamid ~= nil and type(a.reply_to_wamid) ~= "string" then
        return nil, invalid("reply_to_wamid must be a string")
    end

    local res, r_err = M._api.send_message(conn, payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local wamid = extract_sent_wamid(res.data)
    if not wamid then
        return unconfirmed_write(res.status_code, "messages response containing message id"), nil
    end
    return {
        success = true,
        phone_number_id = conn.phone_number_id,
        to = to,
        message_type = "text",
        wamid = wamid,
    }, nil
end

function M.send_template(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true, deadline)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to send a WhatsApp template message")
    end

    local to, to_err = require_recipient_allowed(conn, a.to)
    if not to then return nil, to_err end

    local tname, tn_err = url_guard.validate_template_name(a.template_name, "template_name")
    if not tname then return nil, tn_err end

    local lang, l_err = url_guard.validate_language_code(a.language_code, "language_code")
    if not lang then return nil, l_err end

    local components, c_err = validate_template_components(a.components)
    if c_err then return nil, c_err end

    local tmpl: { [string]: any } = {
        name = tname,
        language = { code = lang },
    }
    if components and #components > 0 then
        tmpl.components = components
    end

    local payload: { [string]: any } = {
        messaging_product = "whatsapp",
        recipient_type = "individual",
        to = to,
        type = "template",
        template = tmpl,
    }

    local res, r_err = M._api.send_message(conn, payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local wamid = extract_sent_wamid(res.data)
    if not wamid then
        return unconfirmed_write(res.status_code, "messages response containing message id"), nil
    end
    return {
        success = true,
        phone_number_id = conn.phone_number_id,
        to = to,
        message_type = "template",
        template_name = tname,
        language_code = lang,
        wamid = wamid,
    }, nil
end

function M.send_media(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true, deadline)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to send a WhatsApp media message")
    end

    local to, to_err = require_recipient_allowed(conn, a.to)
    if not to then return nil, to_err end

    if type(a.media_type) ~= "string" then
        return nil, invalid("media_type must be one of: image, document, audio, video")
    end
    local mtype = string.lower(trim(a.media_type))
    if not VALID_MEDIA_TYPES[mtype] then
        return nil, invalid("media_type must be one of: image, document, audio, video")
    end

    if a.media_id ~= nil and type(a.media_id) ~= "string" then
        return nil, invalid("media_id must be a string of digits")
    end
    if a.link ~= nil and type(a.link) ~= "string" then
        return nil, invalid("link must be an HTTPS URL string")
    end
    local has_id = a.media_id ~= nil and trim(a.media_id) ~= ""
    local has_link = a.link ~= nil and trim(a.link) ~= ""
    if (has_id and has_link) or (not has_id and not has_link) then
        return nil, invalid("send_media requires exactly one of media_id or link")
    end

    local media_obj: { [string]: any } = {}
    if has_id then
        local mid, m_err = url_guard.validate_numeric_id(a.media_id, "media_id")
        if not mid then return nil, m_err end
        media_obj.id = mid
    else
        local safe_link, l_err = url_guard.validate_public_media_url(a.link, "link")
        if not safe_link then return nil, l_err end
        media_obj.link = safe_link
    end

    if a.caption ~= nil then
        if mtype == "audio" then
            return nil, invalid("caption is not supported for audio media messages")
        end
        if type(a.caption) ~= "string" or #a.caption > MAX_CAPTION_LEN then
            return nil, invalid("caption must be a string of at most 1024 characters")
        end
        if a.caption ~= "" then
            media_obj.caption = a.caption
        end
    end

    if a.filename ~= nil then
        if mtype ~= "document" then
            return nil, invalid("filename is only supported for document media messages")
        end
        local fname, fn_err = validate_document_filename(a.filename, "filename")
        if not fname then return nil, fn_err end
        media_obj.filename = fname
    end

    local payload: { [string]: any } = {
        messaging_product = "whatsapp",
        recipient_type = "individual",
        to = to,
        type = mtype,
        [mtype] = media_obj,
    }
    if a.reply_to_wamid ~= nil and trim(a.reply_to_wamid) ~= "" then
        local rmid, rm_err = url_guard.validate_wamid(a.reply_to_wamid, "reply_to_wamid")
        if not rmid then return nil, rm_err end
        payload.context = { message_id = rmid }
    elseif a.reply_to_wamid ~= nil and type(a.reply_to_wamid) ~= "string" then
        return nil, invalid("reply_to_wamid must be a string")
    end

    local res, r_err = M._api.send_message(conn, payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local wamid = extract_sent_wamid(res.data)
    if not wamid then
        return unconfirmed_write(res.status_code, "messages response containing message id"), nil
    end
    return {
        success = true,
        phone_number_id = conn.phone_number_id,
        to = to,
        message_type = mtype,
        wamid = wamid,
    }, nil
end

function M.mark_read(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true, deadline)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to mark a WhatsApp message as read")
    end

    local wamid, w_err = url_guard.validate_wamid(a.wamid, "wamid")
    if not wamid then return nil, w_err end

    local res, r_err = M._api.send_message(conn, {
        messaging_product = "whatsapp",
        status = "read",
        message_id = wamid,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object_or_empty(res.data) or (res.data :: { [string]: any }).success ~= true then
        return unconfirmed_write(res.status_code, "read receipt response with success=true"), nil
    end
    return {
        success = true,
        phone_number_id = conn.phone_number_id,
        wamid = wamid,
        status = "read",
    }, nil
end

-- ─── Secret-free webhook contract methods (ACCESS.READ) ─────────────────

-- Returns the first non-nil argument without falling through on boolean false.
local function first_non_nil(a: any, b: any, c: any): any
    if a ~= nil then return a end
    if b ~= nil then return b end
    return c
end

-- Verifies Meta's X-Hub-Signature-256 HMAC-SHA256 header against raw_body using
-- the connection's stored app_secret without ever returning app_secret to callers.
function M.verify_webhook_signature(connection_id: any, args: any): (any?, error?)
    local conn, err = load_connection(connection_id, false, nil)
    if not conn then return nil, err end
    if conn.app_secret == "" then
        return nil, invalid("WhatsApp connection does not have an app_secret configured")
    end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local raw_body = first_non_nil(a.raw_body, a.payload, nil)
    if type(raw_body) ~= "string" then
        return nil, invalid("raw_body string is required")
    end
    local header_sig = first_non_nil(a.signature, a.header_sig, a.x_hub_signature_256)
    if header_sig ~= nil and type(header_sig) ~= "string" then
        return nil, invalid("signature must be a string")
    end
    local ok, reason = M._webhook.verify_signature(raw_body, header_sig, conn.app_secret)
    return {
        success = true,
        valid = ok,
        algorithm = "hmac-sha256",
        reason = not ok and reason or nil,
    }, nil
end

-- Verifies Meta's GET webhook subscribe handshake using the connection's stored
-- webhook_verify_token in constant time without ever returning the token to callers.
function M.verify_webhook_challenge(connection_id: any, args: any): (any?, error?)
    local conn, err = load_connection(connection_id, false, nil)
    if not conn then return nil, err end
    if conn.webhook_verify_token == "" then
        return nil, invalid("WhatsApp connection does not have a webhook_verify_token configured")
    end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local mode = first_non_nil(a.mode, a.hub_mode, a["hub.mode"])
    local token = first_non_nil(a.token, a.hub_verify_token, a["hub.verify_token"])
    local challenge = first_non_nil(a.challenge, a.hub_challenge, a["hub.challenge"])
    local ch, reason = M._webhook.verify_challenge(mode, token, challenge, conn.webhook_verify_token)
    if ch then
        return {
            success = true,
            valid = true,
            challenge = ch,
        }, nil
    end
    return {
        success = true,
        valid = false,
        reason = reason,
    }, nil
end

return M
