-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Injection-safe QuickBooks Online Query Language (SQL-like) builder.
-- NEVER accepts raw SQL/QBO query strings from callers or LLMs.
-- Enforces strict QBO v3 grammar:
--   - Allowlisted entities (Customer, Invoice, Bill, Payment, Account, Item, Vendor)
--   - Top-level-only SELECT projections (rejects dotted fields like MetaData.LastUpdatedTime in SELECT to prevent QBO Fault 4000)
--   - Per-entity allowlisted filterable/sortable fields with strict type checking
--   - Operator allowlist (=, >=, <=, >, <, LIKE, plus IN strictly for boolean Active IN (true, false))
--   - Real calendar date validation (via url_guard.validate_date)
--   - Second-precision datetime formatting in WHERE clauses (strips sub-second nanoseconds)
--   - Decimal-safe number formatting without scientific notation (e.g. 1e-05 -> 0.00001)
--   - Strict backslash & single-quote escaping and bounded STARTPOSITION/MAXRESULTS.

local url_guard = require("url_guard")

local M = {}

local MAX_FILTERS = 10
local MAX_STRING_LEN = 256
local MAX_START_POSITION = 1000000
local MAX_RESULTS_LIMIT = 1000

local ALLOWED_OPS: { [string]: boolean } = {
    ["="] = true,
    [">="] = true,
    ["<="] = true,
    [">"] = true,
    ["<"] = true,
    ["LIKE"] = true,
    ["IN"] = true,
}

local ENTITY_FIELDS: { [string]: { [string]: string } } = {
    Customer = {
        Id = "id",
        SyncToken = "id",
        ["MetaData.CreateTime"] = "datetime",
        ["MetaData.LastUpdatedTime"] = "datetime",
        Active = "boolean",
        DisplayName = "string",
        GivenName = "string",
        FamilyName = "string",
        CompanyName = "string",
        PrimaryEmailAddr = "string",
        Balance = "number",
    },
    Invoice = {
        Id = "id",
        SyncToken = "id",
        ["MetaData.CreateTime"] = "datetime",
        ["MetaData.LastUpdatedTime"] = "datetime",
        DocNumber = "string",
        TxnDate = "date",
        DueDate = "date",
        TotalAmt = "number",
        Balance = "number",
        CustomerRef = "id",
        EmailStatus = "string",
    },
    Bill = {
        Id = "id",
        SyncToken = "id",
        ["MetaData.CreateTime"] = "datetime",
        ["MetaData.LastUpdatedTime"] = "datetime",
        DocNumber = "string",
        TxnDate = "date",
        DueDate = "date",
        TotalAmt = "number",
        Balance = "number",
        VendorRef = "id",
    },
    Payment = {
        Id = "id",
        SyncToken = "id",
        ["MetaData.CreateTime"] = "datetime",
        ["MetaData.LastUpdatedTime"] = "datetime",
        TxnDate = "date",
        TotalAmt = "number",
        UnappliedAmt = "number",
        CustomerRef = "id",
        PaymentRefNum = "string",
    },
    Account = {
        Id = "id",
        SyncToken = "id",
        ["MetaData.CreateTime"] = "datetime",
        ["MetaData.LastUpdatedTime"] = "datetime",
        Name = "string",
        Active = "boolean",
        Classification = "string",
        AccountType = "string",
        AccountSubType = "string",
        AcctNum = "string",
        CurrentBalance = "number",
    },
    Item = {
        Id = "id",
        SyncToken = "id",
        ["MetaData.CreateTime"] = "datetime",
        ["MetaData.LastUpdatedTime"] = "datetime",
        Name = "string",
        Active = "boolean",
        Type = "string",
        Sku = "string",
        UnitPrice = "number",
        QtyOnHand = "number",
    },
    Vendor = {
        Id = "id",
        SyncToken = "id",
        ["MetaData.CreateTime"] = "datetime",
        ["MetaData.LastUpdatedTime"] = "datetime",
        Active = "boolean",
        DisplayName = "string",
        CompanyName = "string",
        Balance = "number",
    },
}

local ALLOWED_SPEC_KEYS: { [string]: boolean } = {
    entity = true,
    select_fields = true,
    filters = true,
    order_by = true,
    start_position = true,
    max_results = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

-- Formats a finite number as a plain decimal string without scientific notation.
local function format_decimal_number(n: number): string
    if n == 0 then return "0" end
    if math.floor(n) == n and math.abs(n) < 1e15 then
        return string.format("%.0f", n)
    end
    local s = string.format("%.6f", n)
    s = s:gsub("0+$", ""):gsub("%.$", "")
    if s == "-0" or s == "" then return "0" end
    return s
end

-- Normalizes an ISO-8601 datetime string for QBO WHERE clauses to second
-- precision (stripping fractional sub-second digits, e.g. ".000000000").
local function normalize_qbo_where_datetime(raw: string, field: string): (string?, error?)
    local s = trim(raw)
    if s:find("[%c%s'\"\\;]") or #s > 40 then
        return nil, invalid("Filter value for '" .. field .. "' contains disallowed characters")
    end
    local date_part, time_part, tz_part = s:match("^(%d%d%d%d%-%d%d%-%d%d)[Tt](%d%d:%d%d:%d%d)%.?%d*([Zz%+%-][0-9:]*)$")
    if not date_part then
        date_part, time_part = s:match("^(%d%d%d%d%-%d%d%-%d%d)[Tt](%d%d:%d%d:%d%d)%.?%d*$")
        tz_part = ""
    end
    if not date_part or not time_part then
        return nil, invalid("Filter value for '" .. field .. "' must be a valid ISO-8601 timestamp")
    end
    local _, d_err = url_guard.validate_date(date_part, field)
    if d_err then return nil, d_err end
    local hh_s, mm_s, ss_s = (time_part :: string):match("^(%d%d):(%d%d):(%d%d)$")
    local hh, mm, ss = tonumber(hh_s) :: number, tonumber(mm_s) :: number, tonumber(ss_s) :: number
    if hh > 23 or mm > 59 or ss > 59 then
        return nil, invalid("Filter value for '" .. field .. "' has an invalid time component")
    end
    local tz = tz_part or ""
    if tz ~= "" then
        if tz == "z" or tz == "Z" then
            tz = "Z"
        elseif not tz:match("^[%+%-]%d%d:%d%d$") then
            return nil, invalid("Filter value for '" .. field .. "' has an invalid timezone offset")
        else
            local tzh = tonumber(tz:sub(2, 3)) :: number
            local tzm = tonumber(tz:sub(5, 6)) :: number
            if tzh > 23 or tzm > 59 then
                return nil, invalid("Filter value for '" .. field .. "' has an out-of-range timezone offset")
            end
        end
    end
    return (date_part :: string) .. "T" .. (time_part :: string) .. tz, nil
end

function M.is_allowed_entity(entity: any): boolean
    return type(entity) == "string" and ENTITY_FIELDS[entity] ~= nil
end

function M.escape_string_literal(raw: string): (string?, error?)
    if raw:find("[%c]") then
        return nil, invalid("QBO query string literal must not contain control characters")
    end
    if #raw > MAX_STRING_LEN then
        return nil, invalid("QBO query string literal exceeds maximum length of " .. tostring(MAX_STRING_LEN))
    end
    local escaped = raw:gsub("\\", "\\\\"):gsub("'", "\\'")
    return "'" .. escaped .. "'", nil
end

local function format_typed_value(field: string, ftype: string, op: string, raw_val: any): (string?, error?)
    if op == "LIKE" and ftype ~= "string" then
        return nil, invalid("Operator LIKE is only permitted on string fields, not '" .. field .. "' (" .. ftype .. ")")
    end
    if op == "IN" then
        if ftype ~= "boolean" then
            return nil, invalid("Operator IN is only permitted on boolean fields (e.g. Active IN (true, false))")
        end
        if type(raw_val) ~= "table" or #(raw_val :: { any }) < 1 or #(raw_val :: { any }) > 2 then
            return nil, invalid("Boolean IN filter requires a 1-2 element array of booleans")
        end
        local items: { string } = {}
        for _, v in ipairs(raw_val :: { any }) do
            if type(v) ~= "boolean" then
                return nil, invalid("Boolean IN filter elements must be booleans")
            end
            items[#items + 1] = v and "true" or "false"
        end
        return "(" .. table.concat(items, ", ") .. ")", nil
    end
    if ftype == "boolean" and op ~= "=" then
        return nil, invalid("Boolean field '" .. field .. "' only supports '=' or 'IN' operator")
    end

    if ftype == "id" then
        local s = type(raw_val) == "string" and trim(raw_val) or nil
        if not s or #s < 1 or #s > 32 or not s:match("^[0-9]+$") then
            return nil, invalid("Filter value for '" .. field .. "' must be a numeric ID string")
        end
        return "'" .. s .. "'", nil
    elseif ftype == "string" then
        if type(raw_val) ~= "string" then
            return nil, invalid("Filter value for '" .. field .. "' must be a string")
        end
        return M.escape_string_literal(raw_val)
    elseif ftype == "boolean" then
        if type(raw_val) == "boolean" then
            return raw_val and "true" or "false", nil
        elseif type(raw_val) == "string" then
            local low = string.lower(trim(raw_val))
            if low == "true" or low == "false" then
                return low, nil
            end
        end
        return nil, invalid("Filter value for '" .. field .. "' must be a boolean")
    elseif ftype == "number" then
        local n: number? = nil
        if type(raw_val) == "number" then
            n = raw_val
        elseif type(raw_val) == "string" then
            local s = trim(raw_val)
            if s:match("^%-?[0-9]+$") or s:match("^%-?[0-9]+%.[0-9]+$") then
                n = tonumber(s)
            end
        end
        if not n or n ~= n or n == math.huge or n == -math.huge or math.abs(n) > 1e12 then
            return nil, invalid("Filter value for '" .. field .. "' must be a finite number")
        end
        return format_decimal_number(n), nil
    elseif ftype == "date" then
        local valid_d, d_err = url_guard.validate_date(raw_val, field)
        if not valid_d then return nil, d_err end
        return "'" .. (valid_d :: string) .. "'", nil
    elseif ftype == "datetime" then
        if type(raw_val) ~= "string" then
            return nil, invalid("Filter value for '" .. field .. "' must be an ISO-8601 timestamp string")
        end
        local norm_dt, dt_err = normalize_qbo_where_datetime(raw_val, field)
        if not norm_dt then return nil, dt_err end
        return "'" .. (norm_dt :: string) .. "'", nil
    end
    return nil, invalid("Unsupported field type for '" .. field .. "'")
end

-- Builds a strictly validated QBO Query Language statement from structured inputs.
function M.build(spec: any): (string?, error?)
    if type(spec) ~= "table" then
        return nil, invalid("QBO query spec must be a table")
    end
    local st = spec :: { [string]: any }
    for k, _ in pairs(st) do
        if type(k) ~= "string" or not ALLOWED_SPEC_KEYS[k] then
            return nil, invalid("Unsupported QBO query parameter (raw SQL/query strings are forbidden): " .. tostring(k))
        end
    end

    local entity = type(st.entity) == "string" and trim(st.entity) or ""
    local field_map = ENTITY_FIELDS[entity]
    if not field_map then
        return nil, invalid("Unsupported QuickBooks entity: " .. tostring(st.entity))
    end

    local select_clause = "*"
    if st.select_fields ~= nil then
        if type(st.select_fields) ~= "table" or #(st.select_fields :: { any }) == 0 then
            return nil, invalid("select_fields must be a non-empty list of allowlisted top-level fields")
        end
        local cols: { string } = {}
        local seen: { [string]: boolean } = {}
        for _, raw_f in ipairs(st.select_fields :: { any }) do
            if type(raw_f) ~= "string" or not field_map[raw_f] then
                return nil, invalid("Field '" .. tostring(raw_f) .. "' is not allowlisted for entity " .. entity)
            end
            if raw_f:find(".", 1, true) then
                return nil, invalid("Dotted field '" .. raw_f .. "' is not permitted in QBO SELECT projection (use SELECT * instead)")
            end
            if not seen[raw_f] then
                seen[raw_f] = true
                cols[#cols + 1] = raw_f
            end
        end
        select_clause = table.concat(cols, ", ")
    end

    local where_parts: { string } = {}
    if st.filters ~= nil then
        if type(st.filters) ~= "table" then
            return nil, invalid("filters must be an array of { field, op, value } objects")
        end
        local filters = st.filters :: { any }
        if #filters > MAX_FILTERS then
            return nil, invalid("filters cannot exceed " .. tostring(MAX_FILTERS) .. " clauses")
        end
        for idx, raw_clause in ipairs(filters) do
            if type(raw_clause) ~= "table" then
                return nil, invalid("filters[" .. tostring(idx) .. "] must be an object")
            end
            local cl = raw_clause :: { [string]: any }
            local field = type(cl.field) == "string" and trim(cl.field) or ""
            local ftype = field_map[field]
            if not ftype then
                return nil, invalid("Filter field '" .. tostring(cl.field) .. "' is not allowlisted for entity " .. entity)
            end
            local op = type(cl.op) == "string" and string.upper(trim(cl.op)) or ""
            if not ALLOWED_OPS[op] then
                return nil, invalid("Filter operator '" .. tostring(cl.op) .. "' is not allowlisted (use =, >=, <=, >, <, LIKE)")
            end
            local formatted, v_err = format_typed_value(field, ftype, op, cl.value)
            if not formatted then return nil, v_err end
            where_parts[#where_parts + 1] = field .. " " .. op .. " " .. (formatted :: string)
        end
    end

    local order_clause = ""
    if st.order_by ~= nil then
        if type(st.order_by) ~= "table" then
            return nil, invalid("order_by must be an object { field, dir? }")
        end
        local ob = st.order_by :: { [string]: any }
        local ofield = type(ob.field) == "string" and trim(ob.field) or ""
        if not field_map[ofield] then
            return nil, invalid("order_by field '" .. tostring(ob.field) .. "' is not allowlisted for entity " .. entity)
        end
        local dir = "ASC"
        if ob.dir ~= nil then
            if type(ob.dir) ~= "string" then
                return nil, invalid("order_by.dir must be 'ASC' or 'DESC'")
            end
            local up = string.upper(trim(ob.dir))
            if up ~= "ASC" and up ~= "DESC" then
                return nil, invalid("order_by.dir must be 'ASC' or 'DESC'")
            end
            dir = up
        end
        order_clause = " ORDERBY " .. ofield .. " " .. dir
    end

    local start_pos = 1
    if st.start_position ~= nil then
        if type(st.start_position) ~= "number" or st.start_position ~= st.start_position
            or st.start_position ~= math.floor(st.start_position)
            or st.start_position < 1 or st.start_position > MAX_START_POSITION then
            return nil, invalid("start_position must be an integer between 1 and " .. tostring(MAX_START_POSITION))
        end
        start_pos = st.start_position
    end

    local max_res = 100
    if st.max_results ~= nil then
        if type(st.max_results) ~= "number" or st.max_results ~= st.max_results
            or st.max_results ~= math.floor(st.max_results)
            or st.max_results < 1 or st.max_results > MAX_RESULTS_LIMIT then
            return nil, invalid("max_results must be an integer between 1 and " .. tostring(MAX_RESULTS_LIMIT))
        end
        max_res = st.max_results
    end

    local stmt = "SELECT " .. select_clause .. " FROM " .. entity
    if #where_parts > 0 then
        stmt = stmt .. " WHERE " .. table.concat(where_parts, " AND ")
    end
    stmt = stmt .. order_clause
    stmt = stmt .. " STARTPOSITION " .. tostring(start_pos) .. " MAXRESULTS " .. tostring(max_res)
    return stmt, nil
end

return M
