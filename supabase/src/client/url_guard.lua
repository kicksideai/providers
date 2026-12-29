-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict HTTPS:443 origin & path pinning for Supabase
-- (https://<project_ref>.supabase.co/(rest/v1/|storage/v1/|auth/v1/|functions/v1/)),
-- canonical RFC 4291 8-hextet IPv6 + non-canonical numeric IPv4 + trailing-dot
-- metadata checks on endpoint_api override with strict err:kind() lookup handling,
-- PostgREST identifier/filter/order/select validation, Storage bucket/path validation,
-- Edge Function slug validation, and secret/JWT/5xx redaction.

local endpoints = require("endpoints")

local M = {}

M.DEFAULT_ORIGIN_TEMPLATE = "https://{project_ref}.supabase.co"
M._endpoints = endpoints

local ENDPOINTS_ENTRY = "kickside.supabase:endpoints"

local METADATA_EXACT_HOSTS: { [string]: boolean } = {
    ["169.254.169.254"] = true,
    ["100.100.100.200"] = true,
    ["metadata.google.internal"] = true,
    ["metadata.azure.internal"] = true,
    ["metadata.goog"] = true,
    ["instance-data"] = true,
    ["fd00:ec2::254"] = true,
}

local ALLOWED_PATH_PREFIXES: { string } = {
    "/rest/v1/",
    "/storage/v1/",
    "/auth/v1/",
    "/functions/v1/",
}

local POSTGREST_SCALAR_OPS: { [string]: boolean } = {
    eq = true,
    neq = true,
    gt = true,
    gte = true,
    lt = true,
    lte = true,
    like = true,
    ilike = true,
    match = true,
    imatch = true,
    cs = true,
    cd = true,
    ov = true,
    sl = true,
    sr = true,
    nxr = true,
    nxl = true,
    adj = true,
}

local POSTGREST_FTS_OPS: { [string]: boolean } = {
    fts = true,
    plfts = true,
    phfts = true,
    wfts = true,
}

local POSTGREST_IS_VALUES: { [string]: boolean } = {
    ["null"] = true,
    ["true"] = true,
    ["false"] = true,
    unknown = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

local function has_traversal(path: string): boolean
    local lowered = path:lower()
    if lowered:find("%2e", 1, true)
        or lowered:find("%2f", 1, true)
        or lowered:find("%5c", 1, true)
        or lowered:find("%00", 1, true) then
        return true
    end
    if path:find("\\", 1, true) or path:find("//", 1, true) then
        return true
    end
    for seg in path:gmatch("[^/]+") do
        if seg == "." or seg == ".." then
            return true
        end
    end
    return false
end

local function extract_host_from_authority(authority: string): string
    local lowered = string.lower(authority)
    if lowered:sub(1, 1) == "[" then
        local bracketed = lowered:match("^(%[[^%]]+%])")
        return bracketed or lowered
    end
    local h = lowered:match("^([^:]+)")
    return h or lowered
end

-- Rejects non-canonical numeric IPv4 encodings (integer 2130706433 / 2852039166,
-- hex 0x7f000001 / 0xa9fea9fe, shorthand 127.1, octal leading-zero octets 0177.0.0.1).
local function is_non_canonical_numeric_ipv4(bare: string): boolean
    if bare:match("^%d+$") or bare:match("^0x[0-9a-f]+$") then
        return true
    end
    if bare:find("%.") and bare:match("^[0-9a-fx%.]+$") then
        local parts: { string } = {}
        local all_numeric_tokens = true
        for seg in bare:gmatch("[^%.]+") do
            parts[#parts + 1] = seg
            if not (seg:match("^%d+$") or seg:match("^0x[0-9a-f]+$")) then
                all_numeric_tokens = false
                break
            end
        end
        if all_numeric_tokens then
            if #parts ~= 4 then return true end
            for _, seg in ipairs(parts) do
                if seg:sub(1, 2) == "0x" then return true end
                if #seg > 1 and seg:sub(1, 1) == "0" then return true end
                local n = tonumber(seg)
                if not n or n > 255 then return true end
            end
        end
    end
    return false
end

local function parse_canonical_ipv4(s: string): (number?, number?, number?, number?)
    local a_s, b_s, c_s, d_s = s:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
    if not a_s then return nil, nil, nil, nil end
    for _, seg in ipairs({ a_s, b_s, c_s, d_s }) do
        if #seg > 1 and seg:sub(1, 1) == "0" then return nil, nil, nil, nil end
    end
    local a, b, c, d = tonumber(a_s), tonumber(b_s), tonumber(c_s), tonumber(d_s)
    if not a or not b or not c or not d then return nil, nil, nil, nil end
    if a > 255 or b > 255 or c > 255 or d > 255 then return nil, nil, nil, nil end
    return a, b, c, d
end

local function parse_ipv6_side(side: string, allow_ipv4_tail: boolean): { number }?
    if side == "" then return {} end
    if side:sub(1, 1) == ":" or side:sub(-1) == ":" or side:find("::", 1, true) then
        return nil
    end
    local tokens: { string } = {}
    for tok in side:gmatch("[^:]+") do
        tokens[#tokens + 1] = tok
    end
    local out: { number } = {}
    for i, tok in ipairs(tokens) do
        if tok:find(".", 1, true) then
            if not allow_ipv4_tail or i ~= #tokens then return nil end
            local a, b, c, d = parse_canonical_ipv4(tok)
            if not a then return nil end
            out[#out + 1] = (a :: number) * 256 + (b :: number)
            out[#out + 1] = (c :: number) * 256 + (d :: number)
        else
            if #tok < 1 or #tok > 4 or not tok:match("^[0-9a-f]+$") then return nil end
            local v = tonumber(tok, 16)
            if not v or v < 0 or v > 65535 then return nil end
            out[#out + 1] = v
        end
    end
    return out
end

-- Canonical RFC 4291 IPv6 parser: expands "::" and optional dotted-quad IPv4 tail
-- into 8 x 16-bit hextets (0..65535), returning nil for any malformed syntax.
local function parse_ipv6_hextets(bare: string): { number }?
    if not bare:find(":", 1, true) then return nil end
    if not bare:match("^[0-9a-f:%.]+$") then return nil end
    local dc_pos = bare:find("::", 1, true)
    if dc_pos then
        if bare:find("::", dc_pos + 1, true) then return nil end
        local left_str = bare:sub(1, dc_pos - 1)
        local right_str = bare:sub(dc_pos + 2)
        local left = parse_ipv6_side(left_str, false)
        local right = parse_ipv6_side(right_str, true)
        if not left or not right then return nil end
        local zeros = 8 - #left - #right
        if zeros < 1 then return nil end
        local out: { number } = {}
        for _, v in ipairs(left) do out[#out + 1] = v end
        for _ = 1, zeros do out[#out + 1] = 0 end
        for _, v in ipairs(right) do out[#out + 1] = v end
        return out
    end
    local all = parse_ipv6_side(bare, true)
    if not all or #all ~= 8 then return nil end
    return all
end

local function ipv4_from_hextets(h: { number }): string?
    local is_v4_compat = h[1] == 0 and h[2] == 0 and h[3] == 0 and h[4] == 0 and h[5] == 0 and h[6] == 0
    local is_v4_mapped = h[1] == 0 and h[2] == 0 and h[3] == 0 and h[4] == 0 and h[5] == 0 and h[6] == 0xffff
    local is_nat64_wk = h[1] == 0x0064 and h[2] == 0xff9b and h[3] == 0 and h[4] == 0 and h[5] == 0 and h[6] == 0
    local is_nat64_local = h[1] == 0x0064 and h[2] == 0xff9b and h[3] == 0x0001
    if is_v4_compat or is_v4_mapped or is_nat64_wk or is_nat64_local then
        if is_v4_compat and h[7] == 0 and (h[8] == 0 or h[8] == 1) then
            return nil
        end
        return string.format(
            "%d.%d.%d.%d",
            math.floor(h[7] / 256),
            h[7] % 256,
            math.floor(h[8] / 256),
            h[8] % 256
        )
    end
    return nil
end

function M.is_metadata_host(host: string): boolean
    local h = string.lower(trim(host))
    if h == "" then return false end
    local bare = h:gsub("^%[", ""):gsub("%]$", ""):gsub("%.+$", "")
    if bare == "" then return false end
    if METADATA_EXACT_HOSTS[bare] then return true end
    if is_non_canonical_numeric_ipv4(bare) then return true end
    if bare:find(":", 1, true) then
        local hextets = parse_ipv6_hextets(bare)
        if not hextets then return true end
        local embedded = ipv4_from_hextets(hextets)
        if embedded and M.is_metadata_host(embedded) then return true end
        if hextets[1] >= 0xfe80 and hextets[1] <= 0xfebf then return true end
        if hextets[1] == 0xfd00 and hextets[2] == 0x0ec2 then return true end
        return false
    end
    if bare:sub(1, 8) == "169.254." then return true end
    if bare == "100.100.100.200" then return true end
    return false
end

-- Strict Supabase project_ref validator: ^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$ (3..63 chars).
function M.validate_project_ref(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("Supabase project_ref must be a string")
    end
    local v = trim(raw)
    if #v < 3 or #v > 63 then
        return nil, invalid("Supabase project_ref must be between 3 and 63 characters")
    end
    if not v:match("^[a-z0-9][a-z0-9%-]*[a-z0-9]$") then
        return nil, invalid("Supabase project_ref must match ^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$")
    end
    return v, nil
end

-- Strict PostgreSQL / PostgREST SQL identifier: ^[A-Za-z_][A-Za-z0-9_]*$ (1..63 chars).
function M.validate_identifier(raw: any, label: string): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 63 then
        return nil, invalid(label .. " must be between 1 and 63 characters")
    end
    if not v:match("^[A-Za-z_][A-Za-z0-9_]*$") then
        return nil, invalid(label .. " must match ^[A-Za-z_][A-Za-z0-9_]*$")
    end
    return v, nil
end

-- Validates an allowed_tables entry: either unqualified <table> or <schema>.<table>.
function M.validate_table_allowlist_entry(raw: any, label: string): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a string")
    end
    local v = trim(raw)
    if v == "" then
        return nil, invalid(label .. " must not be empty")
    end
    local dot = v:find(".", 1, true)
    if not dot then
        return M.validate_identifier(v, label)
    end
    if v:find(".", dot + 1, true) then
        return nil, invalid(label .. " must be <table> or <schema>.<table>")
    end
    local sch_part = v:sub(1, dot - 1)
    local tbl_part = v:sub(dot + 1)
    local sch, s_err = M.validate_identifier(sch_part, label .. " schema")
    if not sch then return nil, s_err end
    local tbl, t_err = M.validate_identifier(tbl_part, label .. " table")
    if not tbl then return nil, t_err end
    return (sch :: string) .. "." .. (tbl :: string), nil
end

-- Strict Supabase Storage bucket identifier: ^[A-Za-z0-9][A-Za-z0-9_.-]{0,62}$ without "..".
function M.validate_bucket(raw: any, label: string?): (string?, error?)
    local lbl = label or "bucket"
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be a string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 63 then
        return nil, invalid(lbl .. " must be between 1 and 63 characters")
    end
    if v:find("..", 1, true) or not v:match("^[A-Za-z0-9][A-Za-z0-9_%-%.]*$") then
        return nil, invalid(lbl .. " contains disallowed characters")
    end
    return v, nil
end

-- Traversal-free Storage object path or prefix validator.
function M.validate_object_path(raw: any, label: string?, allow_empty: boolean?): (string?, error?)
    local lbl = label or "path"
    if raw == nil and allow_empty then
        return "", nil
    end
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be a string")
    end
    local v = trim(raw)
    if v == "" then
        if allow_empty then return "", nil end
        return nil, invalid(lbl .. " is required")
    end
    if #v > 1024 then
        return nil, invalid(lbl .. " exceeds maximum length of 1024 characters")
    end
    if v:find("[%c?#\\]") then
        return nil, invalid(lbl .. " contains disallowed control or URI characters")
    end
    if v:sub(1, 1) == "/" or v:sub(-1) == "/" then
        return nil, invalid(lbl .. " must not start or end with '/'")
    end
    if has_traversal(v) then
        return nil, invalid(lbl .. " must not contain path traversal segments")
    end
    for seg in (v .. "/"):gmatch("([^/]*)/") do
        if seg == "" or seg == "." or seg == ".." then
            return nil, invalid(lbl .. " contains empty or traversal path segment")
        end
    end
    return v, nil
end

-- Strict Supabase Edge Function slug validator: ^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$.
function M.validate_function_name(raw: any, label: string?): (string?, error?)
    local lbl = label or "function_name"
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be a string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 64 then
        return nil, invalid(lbl .. " must be between 1 and 64 characters")
    end
    if not v:match("^[A-Za-z0-9][A-Za-z0-9_%-]*$") then
        return nil, invalid(lbl .. " must match ^[A-Za-z0-9][A-Za-z0-9_-]*$")
    end
    return v, nil
end

-- Validates a PostgREST select projection (e.g. "*", "id,name,profile:profiles(id,email)").
function M.validate_select_expr(raw: any): (string?, error?)
    if raw == nil then return "*", nil end
    if type(raw) ~= "string" then
        return nil, invalid("select must be a string")
    end
    local v = trim(raw)
    if v == "" then return "*", nil end
    if #v > 1024 then
        return nil, invalid("select exceeds maximum length of 1024 characters")
    end
    if v:find("[%c?#&;\\\"'`]") or v:find("--", 1, true) or v:find("/*", 1, true) or v:find("*/", 1, true) then
        return nil, invalid("select contains disallowed characters")
    end
    if not v:match("^[A-Za-z0-9_%*%.,:%(%)%-%>!: ]+$") then
        return nil, invalid("select contains disallowed characters")
    end
    local depth = 0
    for i = 1, #v do
        local ch = v:sub(i, i)
        if ch == "(" then
            depth = depth + 1
        elseif ch == ")" then
            depth = depth - 1
            if depth < 0 then
                return nil, invalid("select has unbalanced parentheses")
            end
        end
    end
    if depth ~= 0 then
        return nil, invalid("select has unbalanced parentheses")
    end
    return v, nil
end

-- Extracts every PostgREST embedded resource relation identifier preceding '('
-- in a select expression (handling alias:relation!hint!inner(...), ...spread(...),
-- and arbitrarily nested joins). Fails closed on empty/malformed embedded specs.
function M.extract_select_relations(raw: any): ({ string }?, error?)
    local expr, err = M.validate_select_expr(raw)
    if not expr then return nil, err end
    local s = expr :: string
    local relations: { string } = {}
    local seen: { [string]: boolean } = {}

    local idx = 1
    while idx <= #s do
        local open_pos = s:find("(", idx, true)
        if not open_pos then break end

        -- Scan backwards from '(' to the nearest ',' or '(' delimiter.
        local start_pos = open_pos - 1
        while start_pos >= 1 do
            local ch = s:sub(start_pos, start_pos)
            if ch == "," or ch == "(" then
                break
            end
            start_pos = start_pos - 1
        end
        local spec = trim(s:sub(start_pos + 1, open_pos - 1))
        if spec == "" then
            return nil, invalid("select contains empty or malformed embedded resource before '('")
        end
        if spec:find("::", 1, true) then
            return nil, invalid("select embedded resource must not contain type cast '::'")
        end

        -- Optional PostgREST spread embed syntax: ...relation(...)
        if spec:sub(1, 3) == "..." then
            spec = trim(spec:sub(4))
            if spec == "" then
                return nil, invalid("select spread embed is missing relation name")
            end
        end

        -- Optional alias: alias:relation!hint(...)
        local target = spec
        local colon = spec:find(":", 1, true)
        if colon then
            local alias = trim(spec:sub(1, colon - 1))
            local _, a_err = M.validate_identifier(alias, "select alias")
            if a_err then return nil, a_err end
            target = trim(spec:sub(colon + 1))
            if target == "" or target:find(":", 1, true) then
                return nil, invalid("select embedded resource has invalid alias syntax")
            end
        end

        -- Split optional !hint / !inner / !left modifiers
        local parts: { string } = {}
        for tok in (target .. "!"):gmatch("([^!]*)!") do
            parts[#parts + 1] = trim(tok)
        end
        if #parts < 1 or parts[1] == "" then
            return nil, invalid("select embedded resource is missing relation name")
        end
        local rel, rel_err = M.validate_identifier(parts[1], "embedded select relation")
        if not rel then return nil, rel_err end
        for i = 2, #parts do
            local _, h_err = M.validate_identifier(parts[i], "select relation hint")
            if h_err then return nil, h_err end
        end

        local rel_str = rel :: string
        if not seen[rel_str] then
            seen[rel_str] = true
            relations[#relations + 1] = rel_str
        end
        idx = open_pos + 1
    end

    return relations, nil
end

-- Validates a PostgREST order clause: comma-separated <ident>(.asc|.desc)?(.nullsfirst|.nullslast)?.
function M.validate_order_expr(raw: any): (string?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid("order must be a string")
    end
    local v = trim(raw)
    if v == "" then return nil, nil end
    if #v > 512 or v:find("[%c?#&;\\]") then
        return nil, invalid("order contains disallowed characters")
    end
    local normalized: { string } = {}
    for clause in (v .. ","):gmatch("([^,]*),") do
        local item = trim(clause)
        if item == "" then
            return nil, invalid("order contains an empty clause")
        end
        local parts: { string } = {}
        for tok in (item .. "."):gmatch("([^%.]*)%.") do
            parts[#parts + 1] = tok
        end
        if #parts < 1 or #parts > 3 then
            return nil, invalid("invalid PostgREST order clause: " .. item)
        end
        local col, c_err = M.validate_identifier(parts[1], "order column")
        if not col then return nil, c_err end
        local idx = 2
        local out_parts: { string } = { col :: string }
        if idx <= #parts then
            local p = string.lower(parts[idx])
            if p == "asc" or p == "desc" then
                out_parts[#out_parts + 1] = p
                idx = idx + 1
            end
        end
        if idx <= #parts then
            local p = string.lower(parts[idx])
            if p == "nullsfirst" or p == "nullslast" then
                out_parts[#out_parts + 1] = p
                idx = idx + 1
            end
        end
        if idx <= #parts then
            return nil, invalid("invalid PostgREST order modifier in: " .. item)
        end
        normalized[#normalized + 1] = table.concat(out_parts, ".")
    end
    return table.concat(normalized, ","), nil
end

-- Validates a single PostgREST filter value ("eq.123", "not.is.null", "in.(a,b)", "fts(english).term").
function M.validate_postgrest_filter_value(raw: any, col: string): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("filter for '" .. col .. "' must be a PostgREST filter string (e.g. 'eq.value')")
    end
    if #raw < 3 or #raw > 2048 then
        return nil, invalid("filter for '" .. col .. "' is empty or too long")
    end
    if raw:find("[%c]") then
        return nil, invalid("filter for '" .. col .. "' must not contain control characters")
    end
    local rest = raw
    if rest:sub(1, 4) == "not." then
        rest = rest:sub(5)
    end
    local dot = rest:find(".", 1, true)
    if not dot or dot <= 1 then
        return nil, invalid("filter for '" .. col .. "' must start with a valid PostgREST operator (e.g. eq., gte., ilike., in., is.)")
    end
    local op = rest:sub(1, dot - 1)
    local operand = rest:sub(dot + 1)

    if op == "is" then
        if not POSTGREST_IS_VALUES[string.lower(operand)] then
            return nil, invalid("filter for '" .. col .. "' with 'is.' operator must be null, true, false, or unknown")
        end
        return raw, nil
    end

    if op == "in" then
        if #operand < 2 or operand:sub(1, 1) ~= "(" or operand:sub(-1) ~= ")" then
            return nil, invalid("filter for '" .. col .. "' with 'in.' operator must wrap values in parentheses, e.g. in.(a,b)")
        end
        return raw, nil
    end

    if POSTGREST_SCALAR_OPS[op] then
        if operand == "" then
            return nil, invalid("filter for '" .. col .. "' must provide a value after '" .. op .. ".'")
        end
        return raw, nil
    end

    local fts_base, fts_cfg = op:match("^([a-z]+)%(([A-Za-z0-9_%-]+)%)$")
    if fts_base and POSTGREST_FTS_OPS[fts_base] and fts_cfg then
        if operand == "" then
            return nil, invalid("filter for '" .. col .. "' must provide a search query after '" .. op .. ".'")
        end
        return raw, nil
    end
    if POSTGREST_FTS_OPS[op] then
        if operand == "" then
            return nil, invalid("filter for '" .. col .. "' must provide a search query after '" .. op .. ".'")
        end
        return raw, nil
    end

    return nil, invalid("filter for '" .. col .. "' uses unsupported PostgREST operator: " .. op)
end

-- Fail-closed CSV allowlist parser: nil -> unrestricted; non-string -> errors.INVALID.
function M.parse_allowlist(
    raw: any,
    validator: (any, string) -> (string?, error?),
    label: string
): ({ [string]: boolean }, { string }, error?)
    if raw == nil then return {}, {}, nil end
    if type(raw) ~= "string" then
        return {}, {}, invalid(label .. " must be a comma-separated string")
    end
    local text = trim(raw)
    if text == "" then return {}, {}, nil end
    local set: { [string]: boolean } = {}
    local list: { string } = {}
    for part in (text .. ","):gmatch("([^,]*),") do
        local cleaned = trim(part)
        if cleaned ~= "" then
            local valid, err = validator(cleaned, label .. " entry")
            if not valid then return {}, {}, err end
            local id_str = valid :: string
            if not set[id_str] then
                set[id_str] = true
                list[#list + 1] = id_str
            end
        end
    end
    if #list == 0 then
        return {}, {}, invalid(label .. " contains no valid entries")
    end
    table.sort(list)
    return set, list, nil
end

-- Strict err:kind() check so PERMISSION_DENIED on endpoints.get NEVER falls back
-- to the public Supabase origin.
local function is_missing_endpoint_error(err: any): boolean
    if type(err) == "userdata" then
        local ok_k, kind = pcall(function() return (err :: any):kind() end)
        if ok_k and kind ~= nil then
            return kind == errors.NOT_FOUND
        end
        if errors.is(err, errors.NOT_FOUND) then
            return true
        end
    end
    local msg = tostring(err):lower()
    if msg:find("endpoint descriptor is missing", 1, true)
        or msg:find("endpoint is missing", 1, true)
        or msg:find("not found", 1, true) then
        return true
    end
    return false
end

local function configured_endpoint_raw(): (string?, error?)
    local ep = M._endpoints
    if type(ep) ~= "table" or type(ep.get) ~= "function" then
        return nil, nil
    end
    local ok, raw, call_err = pcall(ep.get, ENDPOINTS_ENTRY, "api")
    if not ok then
        if is_missing_endpoint_error(raw) then return nil, nil end
        if type(raw) == "userdata" then return nil, raw :: error end
        return nil, errors.new({ kind = errors.INTERNAL, message = "Supabase endpoint override lookup failed: " .. tostring(raw) })
    end
    if call_err ~= nil then
        if is_missing_endpoint_error(call_err) then return nil, nil end
        if type(call_err) == "userdata" then return nil, call_err :: error end
        return nil, errors.new({ kind = errors.INTERNAL, message = "Supabase endpoint override lookup failed: " .. tostring(call_err) })
    end
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid("Supabase endpoint_api override must be a string")
    end
    local cleaned = trim(raw):gsub("/+$", "")
    if cleaned == "" then
        return nil, invalid("Supabase endpoint_api override must not be empty")
    end
    return cleaned, nil
end

local function validate_override_origin(override: string): (string?, error?)
    if override:find("[%c%s@#\\?]") then
        return nil, invalid("Supabase endpoint_api override contains disallowed characters")
    end
    local scheme, rest = override:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or (scheme:lower() ~= "http" and scheme:lower() ~= "https") or not rest then
        return nil, invalid("Supabase endpoint_api override must use http:// or https://")
    end
    local authority, tail = (rest :: string):match("^([^/]+)(.*)$")
    if not authority or (tail ~= nil and tail ~= "") then
        return nil, invalid("Supabase endpoint_api override must be a clean origin without path")
    end
    local host = extract_host_from_authority(authority :: string)
    if host == "" or host:sub(-1) == "." then
        return nil, invalid("Supabase endpoint_api override has an invalid or trailing-dot host")
    end
    if (authority :: string):sub(1, 1) == "[" then
        local bracketed, port_tail = (authority :: string):match("^(%[[^%]]+%])(.*)$")
        if not bracketed then
            return nil, invalid("Supabase endpoint_api override has malformed IPv6 bracket syntax")
        end
        if port_tail ~= "" then
            local p = tonumber(port_tail:match("^:(%d+)$"))
            if not p or p < 1 or p > 65535 then
                return nil, invalid("Supabase endpoint_api override has invalid port")
            end
        end
    elseif (authority :: string):find(":", 1, true) then
        local _, p_str = (authority :: string):match("^([^:]+):(%d+)$")
        local p = p_str and tonumber(p_str) or nil
        if not p or p < 1 or p > 65535 then
            return nil, invalid("Supabase endpoint_api override has invalid port")
        end
    end
    if M.is_metadata_host(host) then
        return nil, invalid("Supabase endpoint_api override targets a blocked or non-canonical host")
    end
    return override, nil
end

function M.configured_override_origin(project_ref: string?): (string?, error?)
    local raw, err = configured_endpoint_raw()
    if err then return nil, err end
    if not raw or raw == M.DEFAULT_ORIGIN_TEMPLATE then
        return nil, nil
    end
    local expanded = raw :: string
    if expanded:find("{project_ref}", 1, true) then
        local pref, p_err = M.validate_project_ref(project_ref)
        if not pref then return nil, p_err end
        expanded = (expanded:gsub("{project_ref}", pref :: string))
    end
    return validate_override_origin(expanded)
end

-- Production strictly pins to <valid_project_ref>.supabase.co.
function M.is_allowed_host(host: string): boolean
    local h = string.lower(trim(host))
    if h == "" or #h > 253 then return false end
    if h:sub(-1) == "." then return false end
    if M.is_metadata_host(h) then return false end
    local pref = h:match("^([a-z0-9][a-z0-9%-]*[a-z0-9])%.supabase%.co$")
    if not pref or #pref < 3 or #pref > 63 then return false end
    return true
end

function M.is_allowed_path(path: string): boolean
    if type(path) ~= "string" or path == "" then return false end
    if has_traversal(path) then return false end
    for _, prefix in ipairs(ALLOWED_PATH_PREFIXES) do
        if path:sub(1, #prefix) == prefix then
            return true
        end
    end
    return false
end

function M.resolve_origin(project_ref: any): (string?, error?)
    local pref, p_err = M.validate_project_ref(project_ref)
    if not pref then return nil, p_err end
    local override, ov_err = M.configured_override_origin(pref)
    if ov_err then return nil, ov_err end
    if override then return override, nil end
    return "https://" .. (pref :: string) .. ".supabase.co", nil
end

-- Validates an outbound Supabase URL against HTTPS:443 <project_ref>.supabase.co
-- (or validated endpoint_api override) and strictly requires one of the 4 allowed
-- Supabase API path prefixes (/rest/v1/, /storage/v1/, /auth/v1/, /functions/v1/).
function M.validate_url(raw: any, project_ref: string?): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("Supabase URL must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 4096 then
        return nil, invalid("Supabase URL is empty or too long")
    end
    if value:find("[%c%s#\\]") then
        return nil, invalid("Supabase URL contains disallowed characters")
    end
    if value:find("@", 1, true) then
        return nil, invalid("Supabase URL must not embed credentials")
    end

    local auth_any = value:match("^[A-Za-z][A-Za-z0-9%+%.%-]*://([^/]+)")
    if auth_any and M.is_metadata_host(extract_host_from_authority(auth_any)) then
        return nil, invalid("Supabase URL targets a blocked cloud metadata host")
    end

    local override, ov_err = M.configured_override_origin(project_ref)
    if ov_err then return nil, ov_err end
    if override then
        local ov_str = override :: string
        local prefix = ov_str .. "/"
        if value:sub(1, #prefix) == prefix then
            local rest = value:sub(#ov_str + 1)
            local path_part = rest:match("^([^%?]*)") or ""
            if not M.is_allowed_path(path_part) then
                return nil, invalid("Supabase URL path must start with /rest/v1/, /storage/v1/, /auth/v1/, or /functions/v1/ without traversal")
            end
            return value, nil
        end
    end

    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then
        return nil, invalid("Supabase URL must use https://")
    end
    local authority, tail = (rest :: string):match("^([^/]+)(.*)$")
    if not authority or not tail then
        return nil, invalid("Supabase URL is missing authority")
    end
    if authority:find("@", 1, true) then
        return nil, invalid("Supabase URL must not embed credentials")
    end
    local raw_host, port = authority:match("^([^:]+):(%d+)$")
    if authority:find(":", 1, true) and not port then
        return nil, invalid("Supabase URL has an invalid host or port")
    end
    if port and tonumber(port) ~= 443 then
        return nil, invalid("Supabase URL must use HTTPS port 443")
    end
    local host = string.lower(raw_host or authority)
    if not M.is_allowed_host(host) then
        return nil, invalid("Supabase URL host is not a valid <project_ref>.supabase.co origin: " .. host)
    end
    if type(project_ref) == "string" and trim(project_ref) ~= "" then
        local expected_host = string.lower(trim(project_ref)) .. ".supabase.co"
        if host ~= expected_host then
            return nil, invalid("Supabase URL host does not match connection project_ref")
        end
    end
    local path_part, query_part = (tail :: string):match("^([^%?]*)(.*)$")
    local path: string = path_part or ""
    if not M.is_allowed_path(path) then
        return nil, invalid("Supabase URL path must start with /rest/v1/, /storage/v1/, /auth/v1/, or /functions/v1/ without traversal")
    end
    return "https://" .. host .. path .. (query_part or ""), nil
end

function M.build_api_url(origin: string, path: string, query: string?, project_ref: string?): (string?, error?)
    if type(origin) ~= "string" or origin == "" then
        return nil, invalid("Supabase API origin is required")
    end
    if type(path) ~= "string" or path:sub(1, 1) ~= "/" or path:sub(1, 2) == "//" then
        return nil, invalid("Supabase API path must start with /")
    end
    if path:find("[%c%s@#\\?]") or not M.is_allowed_path(path) then
        return nil, invalid("Supabase API path contains disallowed characters, invalid prefix, or traversal")
    end
    local full = origin:gsub("/+$", "") .. path
    if type(query) == "string" and query ~= "" then
        full = full .. "?" .. query
    end
    return M.validate_url(full, project_ref)
end

function M.encode_component(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

function M.encode_path_segments(path: string): string
    local parts: { string } = {}
    for seg in path:gmatch("[^/]+") do
        parts[#parts + 1] = M.encode_component(seg)
    end
    return table.concat(parts, "/")
end

-- Redacts caller secrets, apikey headers/params, Authorization Bearer tokens,
-- Supabase key prefixes, and JWT-shaped tokens before returning errors.
function M.redact(text: any, secrets: { string }?): string
    local out = tostring(text or "")
    if type(secrets) == "table" then
        for _, s in ipairs(secrets) do
            if type(s) == "string" and #s >= 4 then
                local esc = s:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
                out = out:gsub(esc, "[REDACTED]")
            end
        end
    end
    out = out:gsub("[Bb][Ee][Aa][Rr][Ee][Rr]%s+[^%s\"';,%)%]}]+", "Bearer [REDACTED]")
    out = out:gsub('(["\']?[Aa][Pp][Ii]_?[Kk][Ee][Yy]["\']?%s*[:=]%s*")[^"]*"', '%1[REDACTED]"')
    out = out:gsub("(['\"]?[Aa][Pp][Ii]_?[Kk][Ee][Yy]['\"]?%s*[:=]%s*')[^']*'", "%1[REDACTED]'")
    out = out:gsub("([Aa][Pp][Ii]_?[Kk][Ee][Yy]%s*[:=]%s*)[^%s\"';,&%)%]}]+", "%1[REDACTED]")
    out = out:gsub("sb_secret_[A-Za-z0-9_%-%+/=]+", "[REDACTED]")
    out = out:gsub("sb_publishable_[A-Za-z0-9_%-%+/=]+", "[REDACTED]")
    out = out:gsub("sbp_[A-Za-z0-9_%-%+/=]+", "[REDACTED]")
    out = out:gsub("eyJ[A-Za-z0-9_%-]+%.[A-Za-z0-9_%-]+%.[A-Za-z0-9_%-]+", "[REDACTED_JWT]")
    return out
end

-- Redacts raw upstream 5xx bodies completely so internal stack traces or HTML
-- error pages are never echoed to callers or logs.
function M.redact_5xx_error(status: number): (string, string)
    return "Supabase API error (HTTP " .. tostring(status) .. "): upstream server error", "[REDACTED 5xx response body]"
end

return M
