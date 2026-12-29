-- Hybrid search primitives over tables a caller module owns. The caller passes
-- an open connection and a table spec; this library builds and runs the
-- dialect-specific vector (SQLite vec0, PostgreSQL pgvector) and full-text
-- (SQLite fts5, PostgreSQL tsvector) statements and fuses their rankings.
-- It owns no schema and no connection.

local sql = require("sql")
local json = require("json")

type Filter = {
    column: string,
    values: { any },
    table: string?,
}

type Spec = {
    vectors: string,
    vector_key: string,
    vector_column: string?,
    rows: string,
    row_key: string,
    partition: string,
    columns: { string },
    filter_columns: { string }?,
    content_column: string?,
    fts: string,
    fts_key: string,
    tsvector: string,
    json_columns: { string }?,
    lexical_scope: boolean?,
}

type SearchOptions = {
    group_by: string?,
    partition: any,
    limit: integer?,
    filters: { Filter }?,
    query_text: string?,
}

local index = {}

index.VECTOR_DIMENSIONS = 512

-- vec0 resolves the k nearest neighbors in the partition first and applies the
-- remaining WHERE filters to that set, so a filtered SQLite search over-fetches
-- k and trims to the limit. The cap bounds the worst-case KNN scan.
local VECTOR_OVERFETCH_FACTOR = 8
local VECTOR_OVERFETCH_MAX = 500
local MAX_LIMIT = 10000
local MAX_EXPANDED_LIMIT = 40000

-- Lexical ranks weigh three times a dense rank when the query carries a
-- digit-bearing term, which anchors identifiers.
local ANCHORED_LEXICAL_WEIGHT = 3

local function invalid(message: string): error
    return (errors.new({ kind = errors.INVALID, message = message }) :: error)
end

local function is_safe_identifier(value: any): boolean
    return type(value) == "string" and (value :: string):match("^[A-Za-z_][A-Za-z0-9_]*$") ~= nil
end

local function validate_identifier(value: any, label: string): error?
    if not is_safe_identifier(value) then
        return invalid(label .. " must be a valid SQL identifier")
    end
    return nil
end

local function validate_limit(value: any, max_limit: integer): (integer?, error?)
    if value == nil then return 10, nil end
    if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge
        or value < 1 or value > max_limit or math.floor(value) ~= value then
        return nil, invalid("search limit must be an integer between 1 and " .. tostring(max_limit))
    end
    return math.floor(value) :: integer, nil
end

local function encode_vector_literal(vec: any): (string?, error?)
    if type(vec) ~= "table" then
        return nil, invalid("vector must be a non-empty array of finite numbers")
    end
    local n = #(vec :: { any })
    if n == 0 then
        return nil, invalid("vector must be a non-empty array of finite numbers")
    end
    local count = 0
    for _ in pairs(vec :: { [any]: any }) do count = count + 1 end
    if count ~= n then
        return nil, invalid("vector must be a dense array of finite numbers")
    end
    local parts: { string } = {}
    for i = 1, n do
        local v = (vec :: { any })[i]
        if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then
            return nil, invalid("vector elements must be finite numbers")
        end
        parts[i] = tostring(v)
    end
    return "[" .. table.concat(parts, ",") .. "]", nil
end

-- Encode a vector as the "[a,b,c]" literal both vec0 and pgvector accept.
function index.vector_literal(vec: { number }): string
    local literal, err = encode_vector_literal(vec)
    if err or not literal then error(err) end
    return literal
end

-- "$start,...,$start+n-1": numbered placeholders bind positionally on both
-- PostgreSQL and SQLite.
function index.placeholders(n: number, start: number?): string
    local s = start or 1
    local parts: { string } = {}
    for i = 0, n - 1 do parts[i + 1] = "$" .. tostring(s + i) end
    return table.concat(parts, ",")
end

function index.is_sqlite(db: any): (boolean?, any?)
    local db_type, err = db:type()
    if err then return nil, errors.wrap(err, "failed to get database type") end
    return db_type == sql.type.SQLITE, nil
end

-- Multi-row INSERT in batches that stay under SQLite's 999-parameter floor.
function index.insert_rows_tx(tx: any, table_name: string, columns: { string }, rows: { any }): any?
    local table_err = validate_identifier(table_name, "table_name")
    if table_err then return table_err end
    if type(columns) ~= "table" or #columns == 0 then
        return invalid("insert_rows_tx requires at least one column")
    end
    for _, col in ipairs(columns) do
        local col_err = validate_identifier(col, "column")
        if col_err then return col_err end
    end
    if type(rows) ~= "table" then
        return invalid("insert_rows_tx rows must be a list")
    end
    if #rows == 0 then return nil end
    local batch_size = math.max(1, math.min(100, math.floor(999 / #columns)))
    for first = 1, #rows, batch_size do
        local values: { string } = {}
        local args: { any } = {}
        for i = first, math.min(first + batch_size - 1, #rows) do
            local offset = (i - first) * #columns
            values[#values + 1] = "(" .. index.placeholders(#columns, offset + 1) .. ")"
            for j = 1, #columns do args[offset + j] = rows[i][j] end
        end
        local _, err = tx:execute("INSERT INTO " .. table_name .. " (" .. table.concat(columns, ", ") ..
            ") VALUES " .. table.concat(values, ", "), args)
        if err then return err end
    end
    return nil
end

local function decode_json_columns(spec: Spec, rows: { any })
    local cols = spec.json_columns
    if not cols then return end
    for _, row in ipairs(rows) do
        for _, col in ipairs(cols) do
            local value = row[col]
            if type(value) == "string" then
                local parsed, parse_err = json.decode(value)
                row[col] = (parse_err or type(parsed) ~= "table") and {} or parsed
            elseif value == nil then
                row[col] = {}
            end
        end
    end
end

local function row_select(spec: Spec, alias_rows: string, alias_vectors: string?): string
    local fields: { string } = {}
    if alias_vectors then
        fields[1] = alias_vectors .. "." .. spec.vector_key .. " AS id"
    else
        fields[1] = alias_rows .. "." .. spec.row_key .. " AS id"
    end
    for _, col in ipairs(spec.columns) do
        fields[#fields + 1] = alias_rows .. "." .. col
    end
    return table.concat(fields, ", ")
end

local function allowed_filter_columns(spec: Spec): { [string]: boolean }
    local allowed: { [string]: boolean } = {}
    if is_safe_identifier(spec.row_key) then allowed[spec.row_key] = true end
    if is_safe_identifier(spec.vector_key) then allowed[spec.vector_key] = true end
    if is_safe_identifier(spec.partition) then allowed[spec.partition] = true end
    for _, col in ipairs(spec.columns or {}) do
        if is_safe_identifier(col) then allowed[col] = true end
    end
    for _, col in ipairs(spec.filter_columns or {}) do
        if is_safe_identifier(col) then allowed[col] = true end
    end
    return allowed
end

-- Appends " AND <alias>.<column> IN (...)" clauses; returns the next free index.
-- An empty filter allowlist (`values = {}`) emits a fail-closed false predicate.
local function append_filters(spec: Spec, query: string, params: { any }, idx: integer, filters: { Filter }?, aliases: { [string]: string }): (string?, integer, error?)
    if filters == nil then return query, idx, nil end
    if type(filters) ~= "table" then
        return nil, idx, invalid("search filters must be a list")
    end
    local allowed = allowed_filter_columns(spec)
    for _, filter in ipairs(filters) do
        if type(filter) ~= "table" then
            return nil, idx, invalid("each search filter must be a table")
        end
        local table_key = filter.table == nil and "rows" or filter.table
        local alias = type(table_key) == "string" and aliases[table_key] or nil
        if not alias then
            return nil, idx, invalid("unknown search filter table")
        end
        local col = filter.column
        if not is_safe_identifier(col) or not allowed[col] then
            return nil, idx, invalid("search filter column must be a declared column")
        end
        local values = filter.values
        if type(values) ~= "table" then
            return nil, idx, invalid("search filter values must be a list")
        end
        if #values == 0 then
            query = query .. " AND 1 = 0"
        elseif #values == 1 then
            idx = idx + 1
            query = query .. " AND " .. alias .. "." .. col .. " = $" .. idx
            params[#params + 1] = values[1]
        else
            query = query .. " AND " .. alias .. "." .. col .. " IN (" .. index.placeholders(#values, idx + 1) .. ")"
            for _, v in ipairs(values) do params[#params + 1] = v end
            idx = idx + #values
        end
    end
    return query, idx, nil
end

local function has_filters(filters: { Filter }?): boolean
    return type(filters) == "table" and #(filters :: { Filter }) > 0
end

local function validate_row_spec(spec: Spec): error?
    if type(spec) ~= "table" then return invalid("search spec must be a table") end
    local err = validate_identifier(spec.rows, "spec.rows")
        or validate_identifier(spec.row_key, "spec.row_key")
        or validate_identifier(spec.partition, "spec.partition")
    if err then return err end
    if type(spec.columns) ~= "table" then return invalid("spec.columns must be a list") end
    for _, col in ipairs(spec.columns) do
        local col_err = validate_identifier(col, "spec.columns")
        if col_err then return col_err end
    end
    return nil
end

-- An HNSW index scan returns its ef_search nearest rows before the partition
-- and row filters apply, so a filtered pgvector search could come back short
-- or empty while eligible rows exist. Iterative scan keeps walking the graph,
-- in exact distance order, until the filters admit `limit` rows (pgvector 0.8 or
-- later); it is set for this read only. Earlier versions retain their existing
-- scan behavior; assigning this setting there fails because hnsw is reserved.
local function filtered_hnsw_query(db: any, query: string, params: { any }): (any, any?)
    local tx, begin_err = db:begin()
    if begin_err then return nil, begin_err end
    -- One statement on both versions: no extra per-search round trip for
    -- capability discovery, no persistent cache to invalidate after upgrades.
    local _, set_err = tx:query([[SELECT pg_catalog.set_config('hnsw.iterative_scan', 'strict_order', true)
        FROM pg_catalog.pg_extension WHERE extname = 'vector'
            AND (pg_catalog.split_part(extversion, '.', 1)::integer,
                 pg_catalog.split_part(extversion, '.', 2)::integer) >= (0, 8)]])
    if set_err then
        tx:rollback()
        return nil, set_err
    end
    local rows, err = tx:query(query, params)
    if err then
        tx:rollback()
        return nil, err
    end
    local _, commit_err = tx:commit()
    if commit_err then
        tx:rollback()
        return nil, commit_err
    end
    return rows, nil
end

-- Every public retrieval path validates a grouping column before SQL assembly.
local function group_error(spec: Spec, opts: SearchOptions): error?
    if opts.group_by == nil then return nil end
    for _, column in ipairs(spec.columns) do if column == opts.group_by then return nil end end
    return errors.new({kind = errors.INVALID, message = "search group must be a row column"})
end

local function dense_search_impl(db: any, spec: Spec, query_vector: { number }, opts: SearchOptions, max_limit: integer): (any, any?)
    local spec_err = validate_row_spec(spec)
        or validate_identifier(spec.vectors, "spec.vectors")
        or validate_identifier(spec.vector_key, "spec.vector_key")
        or validate_identifier(spec.vector_column or "embedding", "spec.vector_column")
    if spec_err then return nil, spec_err end
    local invalid_group = group_error(spec, opts)
    if invalid_group then return nil, invalid_group end
    local limit, limit_err = validate_limit(opts.limit, max_limit)
    if limit_err or not limit then return nil, limit_err end
    local vec_lit, vec_err = encode_vector_literal(query_vector)
    if vec_err or not vec_lit then return nil, vec_err end
    local sqlite, type_err = index.is_sqlite(db)
    if type_err then return nil, type_err end
    local vector_column = spec.vector_column or "embedding"
    local aliases = { vectors = "e", rows = "n" }
    local owner_join = "n." .. spec.row_key .. " = e." .. spec.vector_key ..
        " AND n." .. spec.partition .. " = e." .. spec.partition
    local params: { any }
    local idx: integer
    local query: string?
    local filter_err: error?
    if opts.group_by then
        local group = opts.group_by :: string
        local distance = sqlite and ("vec_distance_L2(e." .. vector_column .. ", $1)") or
            ("e." .. vector_column .. " <=> ($1::vector)")
        query = "SELECT n." .. group .. " AS id, MIN(" .. distance .. ") AS vector_distance FROM " .. spec.rows ..
            " n JOIN " .. spec.vectors .. " e ON " .. owner_join ..
            " WHERE n." .. spec.partition .. " = $2 AND n." .. group .. " IS NOT NULL"
        params = { vec_lit, opts.partition }
        query, idx, filter_err = append_filters(spec, query :: string, params, 2, opts.filters, aliases)
        if filter_err or not query then return nil, filter_err end
        query = query .. " GROUP BY n." .. group .. " ORDER BY vector_distance, n." .. group .. " LIMIT $" .. (idx + 1)
    elseif sqlite then
        local knn_k = limit
        if has_filters(opts.filters) then
            knn_k = math.min(limit * VECTOR_OVERFETCH_FACTOR, VECTOR_OVERFETCH_MAX)
        end
        query = "SELECT " .. row_select(spec, "n", "e") .. ", e.distance AS vector_distance" ..
            " FROM " .. spec.vectors .. " e JOIN " .. spec.rows .. " n ON " .. owner_join ..
            " WHERE e." .. vector_column .. " MATCH $1 AND e." .. spec.partition .. " = $2 AND e.k = $3"
        params = { vec_lit, opts.partition, knn_k }
        idx = 3
        query, idx, filter_err = append_filters(spec, query :: string, params, idx, opts.filters, aliases)
        if filter_err or not query then return nil, filter_err end
        idx = idx + 1
        query = query .. " ORDER BY e.distance LIMIT $" .. idx
    else
        query = "SELECT " .. row_select(spec, "n", nil) ..
            ", e." .. vector_column .. " <=> ($1::vector) AS vector_distance" ..
            " FROM " .. spec.rows .. " n JOIN " .. spec.vectors .. " e ON " .. owner_join ..
            " WHERE n." .. spec.partition .. " = $2"
        params = { vec_lit, opts.partition }
        idx = 2
        query, idx, filter_err = append_filters(spec, query :: string, params, idx, opts.filters, aliases)
        if filter_err or not query then return nil, filter_err end
        idx = idx + 1
        query = query .. " ORDER BY vector_distance ASC LIMIT $" .. idx
    end
    params[#params + 1] = limit
    local rows, err
    if sqlite then
        rows, err = db:query(query, params)
    else
        rows, err = filtered_hnsw_query(db, query :: string, params)
    end
    if err then return nil, err end
    rows = rows or {}
    for _, row in ipairs(rows) do
        local distance = tonumber(row.vector_distance) or 0
        row.similarity = sqlite and math.exp(-distance) or (1 - distance / 2)
        row.vector_distance = nil
    end
    decode_json_columns(spec, rows)
    return rows, nil
end

-- Nearest rows by vector distance. Each row carries `similarity` in [0, 1]:
-- exp(-distance) for vec0 L2, 1 - cosine_distance/2 for pgvector.
function index.dense_search(db: any, spec: Spec, query_vector: { number }, opts: SearchOptions): (any, any?)
    return dense_search_impl(db, spec, query_vector, opts, MAX_LIMIT)
end

-- Query text never enters either engine's full-text grammar unquoted. Tokens are
-- OR-joined; digit-bearing tokens are additionally AND-required as anchors.
local function lexical_query(text: string, sqlite: boolean, scoped: boolean?): (string?, boolean)
    local terms, anchors, seen = {}, {}, {}
    for token in text:lower():gmatch("[%w\128-\255]+") do
        if not seen[token] then
            seen[token] = true
            local quoted = sqlite and ('"' .. token .. '"') or ("'" .. token:gsub("'", "''") .. "'")
            if scoped and not sqlite then quoted = quoted .. ":A" end
            terms[#terms + 1] = quoted
            if token:find("%d") then anchors[#anchors + 1] = quoted end
            if #terms >= 64 then break end
        end
    end
    if #terms == 0 then return nil, false end
    local or_op, and_op = sqlite and " OR " or " | ", sqlite and " AND " or " & "
    local query = "(" .. table.concat(terms, or_op) .. ")"
    if #anchors > 0 then query = "(" .. table.concat(anchors, and_op) .. ")" .. and_op .. query end
    return query, #anchors > 0
end

function index.lexical_query(text: string, sqlite: boolean): (string?, boolean)
    local match, anchored = lexical_query(text, sqlite)
    return match, anchored
end

-- A single word in both tokenizers, with no lossy normalization of a partition ID.
function index.lexical_scope_token(partition: string): string
    return "p" .. (partition:gsub(".", function(byte: string): string
        return string.format("%02x", byte:byte())
    end))
end

local function lexical_search_impl(db: any, spec: Spec, query_text: string, opts: SearchOptions, max_limit: integer): (any, any?, boolean)
    local spec_err = validate_row_spec(spec)
    if spec_err then return nil, spec_err, false end
    local invalid_group = group_error(spec, opts)
    if invalid_group then return nil, invalid_group, false end
    local limit, limit_err = validate_limit(opts.limit, max_limit)
    if limit_err or not limit then return nil, limit_err, false end
    local sqlite, type_err = index.is_sqlite(db)
    if type_err then return nil, type_err, false end
    if sqlite then
        local fts_err = validate_identifier(spec.fts, "spec.fts")
            or validate_identifier(spec.fts_key, "spec.fts_key")
        if fts_err then return nil, fts_err, false end
    else
        local ts_err = validate_identifier(spec.tsvector, "spec.tsvector")
        if ts_err then return nil, ts_err, false end
    end
    local match, anchored = lexical_query(query_text, sqlite :: boolean, spec.lexical_scope)
    if not match then return {}, nil, false end
    local params: { any } = { match, opts.partition }
    local idx = 2
    local predicate = not sqlite and ("n." .. spec.tsvector .. " @@ to_tsquery('simple', $1)") or ""
    local distance = sqlite and ("bm25(" .. spec.fts .. ")") or
        ("-ts_rank(n." .. spec.tsvector .. ", to_tsquery('simple', $1), 32)")
    if spec.lexical_scope then
        if type(opts.partition) ~= "string" or #opts.partition < 1 or #opts.partition > 128 then
            return nil, errors.new({ kind = errors.INVALID, message = "lexical scope needs a partition ID of 1 to 128 bytes" }), anchored
        end
        local token = index.lexical_scope_token(opts.partition)
        if sqlite then
            local content_col = spec.content_column or "content"
            local content_err = validate_identifier(content_col, "spec.content_column")
            if content_err then return nil, content_err, anchored end
            params[1] = content_col .. ' : (' .. match .. ') AND scope_token : "' .. token .. '"'
            -- Each highlighted range inserts two one-byte markers. Count only
            -- matches on this row, without the shared BM25 phrase statistics.
            distance = "(length(CAST(n." .. content_col .. " AS BLOB)) - length(CAST(highlight(" .. spec.fts ..
                ", 0, char(1), char(2)) AS BLOB)))"
        else
            -- GIN indexes lexemes without weights. The suffix distinguishes
            -- scope markers from alphanumeric content even inside the index.
            params[3], idx = token .. "@scope.invalid:D", 3
            predicate = "n." .. spec.tsvector .. " @@ (to_tsquery('simple', $1) && to_tsquery('simple', $3))"
            -- Content is stored at A, but retain the original unweighted score.
            distance = "-ts_rank(ARRAY[0.1,0.2,0.4,0.1]::real[], n." .. spec.tsvector .. ", to_tsquery('simple', $1), 32)"
        end
    end
    local selection = row_select(spec, "n", nil)
    if opts.group_by then
        selection = "n." .. opts.group_by .. " AS id, " .. distance .. " AS lexical_distance"
    end
    local query: string? = "SELECT " .. selection
    if sqlite then
        query = (query :: string) .. " FROM " .. spec.fts .. " JOIN " .. spec.rows .. " n ON n." .. spec.row_key .. " = " .. spec.fts .. "." .. spec.fts_key ..
            " WHERE " .. spec.fts .. " MATCH $1 AND n." .. spec.partition .. " = $2"
    else
        query = (query :: string) .. " FROM " .. spec.rows .. " n WHERE " .. predicate .. " AND n." .. spec.partition .. " = $2"
    end
    local filter_err: error?
    query, idx, filter_err = append_filters(spec, query :: string, params, idx, opts.filters, { rows = "n", vectors = "n" })
    if filter_err or not query then return nil, filter_err, anchored end
    if opts.group_by then
        query = query .. " AND n." .. opts.group_by .. " IS NOT NULL"
        query = "WITH matches AS MATERIALIZED (" .. query .. ") SELECT id, MIN(lexical_distance) AS lexical_distance FROM matches " ..
            "GROUP BY id ORDER BY lexical_distance, id"
    elseif sqlite or spec.lexical_scope then
        query = query .. " ORDER BY " .. distance .. ", n." .. spec.row_key
    else
        query = query .. " ORDER BY ts_rank(n." .. spec.tsvector .. ", to_tsquery('simple', $1), 32) DESC, n." .. spec.row_key
    end
    query = query .. " LIMIT $" .. (idx + 1)
    params[#params + 1] = limit
    local rows, err = db:query(query, params)
    if err then return nil, err, anchored end
    rows = rows or {}
    decode_json_columns(spec, rows)
    return rows, nil, anchored
end

-- Rows matching the query text, best first. Returns rows, error, and whether
-- the query was anchored.
function index.lexical_search(db: any, spec: Spec, query_text: string, opts: SearchOptions): (any, any?, boolean)
    local rows, err, anchored = lexical_search_impl(db, spec, query_text, opts, MAX_LIMIT)
    return rows, err, anchored
end

-- Reciprocal-rank fusion of a dense and a lexical ranking by row id. Each
-- returned row keeps `vector_similarity`, `vector_rank`, `lexical_rank`,
-- `hybrid_score`, and a normalized `similarity`.
function index.fuse(dense: { any }, lexical: { any }, limit: integer, anchored: boolean): { any }
    local by_id, rows = {}, {}
    local lexical_weight = anchored and ANCHORED_LEXICAL_WEIGHT or 1
    for rank, row in ipairs(dense) do
        row.vector_similarity = row.similarity
        row.vector_rank = rank
        row.hybrid_score = 1 / (10 + rank)
        by_id[row.id] = row
        rows[#rows + 1] = row
    end
    for rank, row in ipairs(lexical) do
        local found = by_id[row.id]
        if not found then
            found = row
            found.hybrid_score = 0
            by_id[row.id] = found
            rows[#rows + 1] = found
        end
        found.lexical_rank = rank
        found.hybrid_score = found.hybrid_score + lexical_weight / (10 + rank)
    end
    table.sort(rows, function(a, b)
        if a.hybrid_score ~= b.hybrid_score then return a.hybrid_score > b.hybrid_score end
        local ta, tb = type(a.id), type(b.id)
        if ta ~= tb then return ta < tb end
        if ta == "string" or ta == "number" then return a.id < b.id end
        return tostring(a.id) < tostring(b.id)
    end)
    local results = {}
    for i = 1, math.min(limit, #rows) do
        local row = rows[i]
        row.similarity = row.hybrid_score * 11 / (1 + lexical_weight)
        results[#results + 1] = row
    end
    return results
end

-- One retrieval entry point. Without query text it is a dense search. With
-- query text, lexical and dense candidates (max(50, 4 * limit) each) are fused;
-- when nothing matches lexically the dense ranking is returned unchanged.
function index.search(db: any, spec: Spec, query_vector: { number }, opts: SearchOptions): (any, any?)
    local limit, limit_err = validate_limit(opts.limit, MAX_LIMIT)
    if limit_err or not limit then return nil, limit_err end
    if not opts.query_text or opts.query_text == "" then
        return dense_search_impl(db, spec, query_vector, opts, MAX_LIMIT)
    end
    local expanded: SearchOptions = {
        partition = opts.partition, limit = math.min(MAX_EXPANDED_LIMIT, math.max(50, limit * 4)),
        filters = opts.filters, group_by = opts.group_by,
    }
    local lexical, lex_err, anchored = lexical_search_impl(db, spec, opts.query_text :: string, expanded, MAX_EXPANDED_LIMIT)
    if lex_err then return nil, errors.wrap(lex_err, "lexical search failed") end
    if #lexical == 0 then return dense_search_impl(db, spec, query_vector, opts, MAX_LIMIT) end
    local dense, vector_err = dense_search_impl(db, spec, query_vector, expanded, MAX_EXPANDED_LIMIT)
    if vector_err then return nil, vector_err end
    return index.fuse(dense, lexical, limit, anchored), nil
end

return index
