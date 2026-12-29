local test = require("test")
local index = require("index")
local sql = require("sql")
local uuid = require("uuid")

local function vector(first: number, second: number?): { number }
    local v = {}
    for i = 1, 512 do v[i] = 0 end
    v[1] = first
    v[2] = second or 0
    return v
end

local function exec(db: any, statement: string)
    local _, err = db:execute(statement)
    if err then error(tostring(err)) end
end

local function open(): (any, boolean)
    local db, err = sql.get("app:db")
    if err then error(tostring(err)) end
    local sqlite = index.is_sqlite(db)
    return db, sqlite :: boolean
end

local SPEC = {
    vectors = "si_vectors",
    vector_key = "row_id",
    rows = "si_rows",
    row_key = "id",
    partition = "part",
    columns = { "part", "kind", "status", "content", "meta" },
    fts = "si_fts",
    fts_key = "row_id",
    tsvector = "search_vector",
    json_columns = { "meta" },
}

local function create_schema()
    local db, sqlite = open()
    if sqlite then
        exec(db, "CREATE TABLE IF NOT EXISTS si_rows (id TEXT PRIMARY KEY, part TEXT NOT NULL, kind TEXT NOT NULL, status TEXT NOT NULL, content TEXT, meta TEXT)")
        exec(db, "CREATE VIRTUAL TABLE IF NOT EXISTS si_vectors USING vec0(row_id TEXT PRIMARY KEY, part TEXT PARTITION KEY, kind TEXT, embedding float[512])")
        exec(db, "CREATE VIRTUAL TABLE IF NOT EXISTS si_fts USING fts5(row_id UNINDEXED, content, tokenize='unicode61 remove_diacritics 2')")
    else
        exec(db, "CREATE EXTENSION IF NOT EXISTS vector")
        exec(db, "CREATE TABLE IF NOT EXISTS si_rows (id text PRIMARY KEY, part text NOT NULL, kind text NOT NULL, status text NOT NULL, content text, meta jsonb, " ..
            "search_vector tsvector GENERATED ALWAYS AS (to_tsvector('simple', regexp_replace(COALESCE(content, ''), '[^[:alnum:]]+', ' ', 'g'))) STORED)")
        exec(db, "CREATE TABLE IF NOT EXISTS si_vectors (row_id text PRIMARY KEY, part text NOT NULL, kind text NOT NULL, embedding vector(512) NOT NULL)")
        exec(db, "CREATE INDEX IF NOT EXISTS si_vectors_hnsw ON si_vectors USING hnsw (embedding vector_cosine_ops)")
    end
    db:release()
end

local function insert(part: string, kind: string, status: string, content: string, vec: { number }?): string
    local db, sqlite = open()
    local tx, tx_err = db:begin()
    if tx_err then error(tostring(tx_err)) end
    local id = uuid.v7()
    local err = index.insert_rows_tx(tx, "si_rows", { "id", "part", "kind", "status", "content", "meta" },
        { { id, part, kind, status, content, '{"source":"test"}' } })
    if not err and sqlite then
        err = index.insert_rows_tx(tx, "si_fts", { "row_id", "content" }, { { id, content } })
    end
    if not err and vec then
        err = index.insert_rows_tx(tx, "si_vectors", { "row_id", "part", "kind", "embedding" },
            { { id, part, kind, index.vector_literal(vec) } })
    end
    if err then tx:rollback(); db:release(); error(tostring(err)) end
    tx:commit()
    db:release()
    return id
end

-- Inserts `count` rows in one transaction, each with a distinct vector near
-- (first, second).
local function insert_many(part: string, kind: string, count: integer, first: number, second: number)
    local db, sqlite = open()
    local tx, tx_err = db:begin()
    if tx_err then error(tostring(tx_err)) end
    local rows, vectors, texts = {}, {}, {}
    for i = 1, count do
        local id = uuid.v7()
        local v = vector(first, second)
        v[3 + (i % 500)] = 0.01 * ((i % 7) + 1)
        rows[i] = { id, part, kind, "current", kind .. " row " .. i, '{"source":"test"}' }
        vectors[i] = { id, part, kind, index.vector_literal(v) }
        texts[i] = { id, kind .. " row " .. i }
    end
    local err = index.insert_rows_tx(tx, "si_rows", { "id", "part", "kind", "status", "content", "meta" }, rows)
    if not err then err = index.insert_rows_tx(tx, "si_vectors", { "row_id", "part", "kind", "embedding" }, vectors) end
    if not err and sqlite then err = index.insert_rows_tx(tx, "si_fts", { "row_id", "content" }, texts) end
    if err then tx:rollback(); db:release(); error(tostring(err)) end
    tx:commit()
    if not sqlite then exec(db, "ANALYZE si_rows"); exec(db, "ANALYZE si_vectors") end
    db:release()
end

local function search(opts: any): any
    local db = open()
    local rows, err = index.search(db, SPEC, opts.vector or vector(1), opts)
    db:release()
    test.is_nil(err)
    return rows
end

local function define_tests()
    test.describe("search index", function()
        test.before_all(function() create_schema() end)

        test.it("rejects unknown grouping columns at every public search entry before assembling SQL", function()
            local db = open()
            local opts = {partition = uuid.v7(), group_by = "kind; DROP TABLE si_rows"}
            for _, query in ipairs({
                function() return index.dense_search(db, SPEC, vector(1), opts) end,
                function() return index.lexical_search(db, SPEC, "row", opts) end,
                function() return index.search(db, SPEC, vector(1), opts) end,
            }) do
                local rows, err = query()
                test.is_nil(rows)
                test.is_true(errors.is(err, errors.INVALID), tostring(err))
            end
            db:release()
        end)

        test.it("ranks distinct groups before limiting dense and lexical candidates", function()
            local part = uuid.v7()
            insert_many(part, "first", 60, 1, 0)
            insert(part, "second", "current", "second row", vector(0, 1))
            insert("excluded-" .. part, "hidden", "current", "first row", vector(1))
            local found = search({ partition = part, query_text = "row", vector = vector(1), group_by = "kind", limit = 2 })
            test.eq(#found, 2)
            test.eq(found[1].id, "first")
            test.eq(found[2].id, "second")
            local dense = search({ partition = part, vector = vector(1), group_by = "kind", limit = 2 })
            test.eq(#dense, 2)
            test.eq(dense[1].id, "first")
            test.eq(dense[2].id, "second")
        end)

        test.it("matches indexed lexical partitions before ranking content", function()
            local db, sqlite = open()
            local partition, unrelated = "generation-1", "generation-2"
            local token = index.lexical_scope_token(partition)
            local other_token = index.lexical_scope_token(unrelated)
            test.eq(token, "p67656e65726174696f6e2d31")
            local vector = sqlite and "" or [=[, search_vector tsvector GENERATED ALWAYS AS
                (setweight(to_tsvector('simple', regexp_replace(content, '[^[:alnum:]]+', ' ', 'g')), 'A') ||
                 setweight(to_tsvector('simple', scope_token || '@scope.invalid'), 'D')) STORED]=]
            exec(db, "CREATE TABLE si_scoped_rows (id INTEGER PRIMARY KEY, part TEXT NOT NULL, " ..
                "content TEXT NOT NULL, scope_token TEXT NOT NULL" .. vector .. ")")
            if sqlite then
                exec(db, "CREATE VIRTUAL TABLE si_scoped_fts USING fts5(content, scope_token)")
            else
                exec(db, "CREATE INDEX si_scoped_fts ON si_scoped_rows USING gin(search_vector)")
            end
            local rows = {
                { 1, partition, "roadmap", token },
                { 2, partition, "roadmap roadmap", token },
                { 3, partition, "roadmap", token },
                { 4, unrelated, "roadmap roadmap roadmap", token }, -- Mismatched derived marker.
                { 5, unrelated, "roadmap " .. token .. "@scope.invalid", other_token },
                { 6, partition, "release 17 roadmap", token },
            }
            local tx = assert(db:begin())
            assert(not index.insert_rows_tx(tx, "si_scoped_rows", { "id", "part", "content", "scope_token" }, rows))
            if sqlite then
                assert(tx:execute("INSERT INTO si_scoped_fts (rowid, content, scope_token) SELECT id, content, scope_token FROM si_scoped_rows"))
            end
            assert(tx:commit())
            local spec = { vectors = "", vector_key = "", rows = "si_scoped_rows", row_key = "id", partition = "part", columns = { "content" },
                fts = "si_scoped_fts", fts_key = "rowid", tsvector = "search_vector", lexical_scope = true }
            local hits, err = index.lexical_search(db, spec, "roadmap", { partition = partition, limit = 10 })
            test.is_nil(err, tostring(err))
            test.eq(#hits, 4)
            test.eq(tonumber(hits[1].id), 2)
            local equal_rank = {}
            for _, hit in ipairs(hits) do
                if hit.content == "roadmap" then equal_rank[#equal_rank + 1] = tonumber(hit.id) end
            end
            test.eq(#equal_rank, 2)
            test.eq(equal_rank[1], 1)
            test.eq(equal_rank[2], 3)
            local anchored, anchor_err, has_anchor = index.lexical_search(db, spec, "roadmap 17", { partition = partition })
            test.is_nil(anchor_err, tostring(anchor_err))
            test.is_true(has_anchor)
            test.eq(#anchored, 1)
            test.eq(tonumber(anchored[1].id), 6)
            local marker, marker_err = index.lexical_search(db, spec, token, { partition = partition })
            test.is_nil(marker_err, tostring(marker_err))
            test.eq(#marker, 0)
            db:release()
        end)

        test.it("joins a dense vector only to its owner in the same partition", function()
            local part, other_part = uuid.v7(), uuid.v7()
            local local_node = insert(part, "fact", "current", "local owner")
            local other_node = insert(other_part, "fact", "current", "other owner")
            local db = open()
            local tx = assert(db:begin())
            local embedding = index.vector_literal(vector(1))
            local insert_err = index.insert_rows_tx(tx, "si_vectors", {"row_id", "part", "kind", "embedding"}, {
                {local_node, other_part, "fact", embedding},
                {other_node, part, "fact", embedding},
            })
            test.is_nil(insert_err, tostring(insert_err))
            local _, commit_err = tx:commit()
            test.is_nil(commit_err, tostring(commit_err))
            local rows, err = index.dense_search(db, SPEC, vector(1), {partition = part, limit = 1})
            db:release()
            test.is_nil(err, tostring(err))
            test.eq(#rows, 0)
        end)

        test.it("ranks by vector distance inside one partition", function()
            local part = uuid.v7()
            local near = insert(part, "fact", "current", "alpha", vector(1, 0))
            local far = insert(part, "fact", "current", "beta", vector(0, 1))
            insert(uuid.v7(), "fact", "current", "alpha other partition", vector(1, 0))
            local rows = search({ partition = part, limit = 5 })
            test.eq(#rows, 2)
            test.eq(rows[1].id, near)
            test.eq(rows[2].id, far)
            test.ok(rows[1].similarity > rows[2].similarity)
            test.eq(rows[1].meta.source, "test")
        end)

        test.it("applies row and vector filters before the limit", function()
            local part = uuid.v7()
            for i = 1, 6 do insert(part, "fact", "superseded", "old " .. i, vector(1, 0)) end
            local current = insert(part, "fact", "current", "kept", vector(0.2, 1))
            local other_kind = insert(part, "rule", "current", "rule", vector(1, 0))
            local rows = search({ partition = part, limit = 1, filters = { { column = "status", values = { "current" } } } })
            test.eq(#rows, 1)
            test.eq(rows[1].id, other_kind)
            rows = search({ partition = part, limit = 3, filters = {
                { column = "status", values = { "current" } },
                { column = "kind", values = { "fact" }, table = "vectors" },
            } })
            test.eq(#rows, 1)
            test.eq(rows[1].id, current)
        end)

        test.it("preserves database-native scores for non-unit vectors", function()
            local part = uuid.v7()
            local collinear = insert(part, "fact", "current", "collinear", vector(2, 0))
            local orthogonal = insert(part, "fact", "current", "orthogonal", vector(0, 2))
            local rows = search({ partition = part, limit = 2, vector = vector(4, 0) })
            test.eq(rows[1].id, collinear)
            local db, sqlite = open()
            db:release()
            local collinear_score = sqlite and math.exp(-2) or 1
            local orthogonal_score = sqlite and math.exp(-math.sqrt(20)) or 0.5
            test.is_true(math.abs(rows[1].similarity - collinear_score) < 0.000001)
            test.eq(rows[2].id, orthogonal)
            test.is_true(math.abs(rows[2].similarity - orthogonal_score) < 0.000001)
        end)

        test.it("keeps filtered vector retrieval compatible with the installed pgvector capabilities", function()
            local db, sqlite = open()
            if not sqlite then
                local versions, err = db:query("SELECT extversion FROM pg_extension WHERE extname='vector'")
                test.is_nil(err, tostring(err))
                local major, minor = tostring(versions[1].extversion):match("^(%d+)%.(%d+)")
                db:release()
                if tonumber(major) == 0 and tonumber(minor) < 8 then
                    -- Older indexes retain their approximate scan behavior.
                    -- Prove ordinary filtered retrieval still works after the
                    -- extension has loaded and reserved the hnsw prefix.
                    local legacy_part = uuid.v7()
                    local id = insert(legacy_part, "lesson", "current", "legacy vector", vector(1))
                    local rows = search({partition=legacy_part, limit=1,
                        filters={{column="kind", values={"lesson"}, table="vectors"}}})
                    test.eq(#rows, 1)
                    test.eq(rows[1].id, id)
                    return
                end
            else
                db:release()
            end
            local part = uuid.v7()
            insert_many(uuid.v7(), "fact", 2000, 1, 0)
            insert_many(part, "fact", 1500, 1, 0)
            insert_many(part, "lesson", 600, 0, 1)
            local filters = { { column = "kind", values = { "lesson" }, table = "vectors" } }
            local rows = search({ partition = part, limit = 5, filters = filters })
            test.eq(#rows, 5)
            rows = search({ partition = part, limit = 50, filters = filters })
            test.eq(#rows, 50)
            for _, row in ipairs(rows) do test.eq(row.kind, "lesson") end
        end)

        test.it("keeps search settings local and leaves the connection usable", function()
            local db, sqlite = open()
            if sqlite then
                local rows, err = index.dense_search(db, SPEC, vector(1), {partition=uuid.v7(), limit=1})
                db:release()
                test.is_nil(err, tostring(err))
                test.eq(#rows, 0)
                return
            end
            -- Load the extension before taking the baseline: its GUC defaults
            -- become registered the first time its vector input function runs.
            local _, load_err = db:query("SELECT '[0]'::vector")
            test.is_nil(load_err, tostring(load_err))
            local before, before_err = db:query("SELECT current_setting('hnsw.iterative_scan', true) AS mode")
            test.is_nil(before_err, tostring(before_err))
            local rows, search_err = index.dense_search(db, SPEC, vector(1), {partition=uuid.v7(), limit=1})
            test.is_nil(search_err, tostring(search_err))
            test.eq(#rows, 0)
            local after, after_err = db:query("SELECT current_setting('hnsw.iterative_scan', true) AS mode")
            local tx, begin_err = db:begin()
            test.is_nil(begin_err, tostring(begin_err))
            local _, rollback_err = tx:rollback()
            test.is_nil(rollback_err, tostring(rollback_err))
            db:release()
            test.is_nil(after_err, tostring(after_err))
            test.eq(after[1].mode, before[1].mode)
        end)

        test.it("fuses lexical identifier hits ahead of dense neighbors", function()
            local part = uuid.v7()
            for i = 1, 8 do insert(part, "fact", "current", "order note " .. i, vector(1, 0)) end
            local target = insert(part, "fact", "current", "order MT26Z101282 shipped", vector(-1, 0))
            local rows = search({ partition = part, limit = 3, query_text = "where is MT26Z101282" })
            test.eq(rows[1].id, target)
            test.not_nil(rows[1].lexical_rank)
            test.not_nil(rows[1].hybrid_score)
        end)

        test.it("returns lexical rows without vectors and falls back to dense on no lexical match", function()
            local part = uuid.v7()
            local textual = insert(part, "fact", "current", "Quillfeather manual", nil)
            local rows = search({ partition = part, limit = 3, query_text = "Quillfeather" })
            test.eq(#rows, 1)
            test.eq(rows[1].id, textual)
            local dense = insert(part, "fact", "current", "unrelated", vector(1, 0))
            rows = search({ partition = part, limit = 3, query_text = "zzzznotpresent" })
            test.eq(#rows, 1)
            test.eq(rows[1].id, dense)
        end)

        test.it("quotes query tokens and anchors digit-bearing terms", function()
            local q, anchored = index.lexical_query("it's A-1 now", true)
            test.eq(q, '("1") AND ("it" OR "s" OR "a" OR "1" OR "now")')
            test.is_true(anchored)
            local pg, pg_anchored = index.lexical_query("it's", false)
            test.eq(pg, "('it' | 's')")
            test.is_false(pg_anchored)
            test.is_nil((index.lexical_query("  ,;", true)))
        end)

        test.it("builds placeholders and vector literals", function()
            test.eq(index.placeholders(3, 4), "$4,$5,$6")
            test.eq(index.vector_literal({ 1, 0.5 }), "[1,0.5]")
            test.eq(index.VECTOR_DIMENSIONS, 512)
        end)

        test.it("rejects non-numeric, NaN, Inf, and SQL-injecting vectors", function()
            local db = open()
            local bad_vectors: { any } = {
                {},
                { "0']::vector); DROP TABLE si_rows; --" },
                { 1, 0 / 0 },
                { 1, math.huge },
                { 1, -math.huge },
                { 1, "2" },
            }
            for _, bad in ipairs(bad_vectors) do
                local ok = pcall(function() index.vector_literal(bad :: any) end)
                test.is_false(ok)
                local rows, err = index.dense_search(db, SPEC, bad :: any, { partition = uuid.v7(), limit = 5 })
                test.is_nil(rows)
                test.is_true(errors.is(err, errors.INVALID), tostring(err))
                local srows, serr = index.search(db, SPEC, bad :: any, { partition = uuid.v7(), limit = 5 })
                test.is_nil(srows)
                test.is_true(errors.is(serr, errors.INVALID), tostring(serr))
            end
            db:release()
        end)

        test.it("rejects invalid filter columns and tables and fails closed on empty filter allowlists", function()
            local part = uuid.v7()
            insert(part, "fact", "current", "searchable alpha", vector(1, 0))
            local db = open()

            local sqli_opts = {
                partition = part,
                limit = 5,
                filters = { { column = "status = 'current' OR 1=1 --", values = { "x" } } },
            }
            local bad_table_opts = {
                partition = part,
                limit = 5,
                filters = { { column = "status", values = { "current" }, table = "evil" } },
            }
            for _, opts in ipairs({ sqli_opts, bad_table_opts }) do
                local dr, de = index.dense_search(db, SPEC, vector(1, 0), opts)
                test.is_nil(dr)
                test.is_true(errors.is(de, errors.INVALID), tostring(de))
                local lr, le = index.lexical_search(db, SPEC, "searchable", opts)
                test.is_nil(lr)
                test.is_true(errors.is(le, errors.INVALID), tostring(le))
            end

            -- Fail-closed on empty allowlist across dense, lexical, and hybrid search.
            local empty_values: { any } = {}
            local empty_opts: any = { partition = part, limit = 5, filters = { { column = "status", values = empty_values } } }
            local dr, de = index.dense_search(db, SPEC, vector(1, 0), empty_opts)
            test.is_nil(de, tostring(de))
            test.eq(#dr, 0)
            local lr, le = index.lexical_search(db, SPEC, "searchable", empty_opts)
            test.is_nil(le, tostring(le))
            test.eq(#lr, 0)
            local hr, he = index.search(db, SPEC, vector(1, 0), {
                partition = part, limit = 5, query_text = "searchable",
                filters = { { column = "status", values = empty_values } },
            })
            test.is_nil(he, tostring(he))
            test.eq(#hr, 0)
            db:release()
        end)

        test.it("guards insert_rows_tx columns, invalid search limits, and mixed-type fuse ids", function()
            local db = open()
            local tx = assert(db:begin())
            local empty_col_err = index.insert_rows_tx(tx, "si_rows", {}, { { "a" } })
            test.is_true(errors.is(empty_col_err, errors.INVALID), tostring(empty_col_err))
            local bad_table_err = index.insert_rows_tx(tx, "si_rows; DROP TABLE si_rows", { "id" }, { { "a" } })
            test.is_true(errors.is(bad_table_err, errors.INVALID), tostring(bad_table_err))
            local bad_col_err = index.insert_rows_tx(tx, "si_rows", { "id, 1" }, { { "a" } })
            test.is_true(errors.is(bad_col_err, errors.INVALID), tostring(bad_col_err))
            tx:rollback()

            -- Regression: >999 columns must clamp batch_size to >= 1 instead of 0 (infinite loop).
            local wide_cols: { string } = {}
            local wide_row: { any } = {}
            for i = 1, 1000 do
                wide_cols[i] = "c" .. tostring(i)
                wide_row[i] = i
            end
            local wide_calls = 0
            local stub_tx = {
                execute = function(_self: any, _sql: string, args: { any })
                    wide_calls = wide_calls + 1
                    test.eq(#args, 1000)
                    return {}, nil
                end,
            }
            local wide_err = index.insert_rows_tx(stub_tx, "si_rows", wide_cols, { wide_row })
            test.is_nil(wide_err, tostring(wide_err))
            test.eq(wide_calls, 1)

            for _, bad_limit in ipairs({ 0, -5, 1.5, 100001, 0 / 0, math.huge }) do
                local rows, err = index.dense_search(db, SPEC, vector(1, 0), { partition = uuid.v7(), limit = bad_limit :: any })
                test.is_nil(rows)
                test.is_true(errors.is(err, errors.INVALID), tostring(err))
                local srows, serr = index.search(db, SPEC, vector(1, 0), { partition = uuid.v7(), query_text = "row", limit = bad_limit :: any })
                test.is_nil(srows)
                test.is_true(errors.is(serr, errors.INVALID), tostring(serr))
            end
            db:release()

            local fused = index.fuse(
                { { id = 10, similarity = 0.5 }, { id = "20", similarity = 0.5 } },
                { { id = "20" }, { id = 10 } },
                2,
                false
            )
            test.eq(#fused, 2)

            -- Regression: 3-item mixed number/string tie (10, 2, "15") all with exact
            -- hybrid_score == 1/11 (1/11 dense, 1/11 lexical, 1/22 + 1/22 = 1/11 both)
            -- must satisfy strict weak ordering (numbers ordered before strings).
            local dense_cycle: { any } = { { id = 10, similarity = 0.9 } }
            local lexical_cycle: { any } = { { id = 2 } }
            for r = 2, 11 do
                dense_cycle[r] = { id = "pad-d-" .. tostring(r), similarity = 0.1 }
                lexical_cycle[r] = { id = "pad-l-" .. tostring(r) }
            end
            dense_cycle[12] = { id = "15", similarity = 0.5 }
            lexical_cycle[12] = { id = "15" }
            local tied = index.fuse(dense_cycle, lexical_cycle, 3, false)
            test.eq(#tied, 3)
            test.eq(tied[1].hybrid_score, tied[2].hybrid_score)
            test.eq(tied[2].hybrid_score, tied[3].hybrid_score)
            test.eq(tied[1].id, 2)
            test.eq(tied[2].id, 10)
            test.eq(tied[3].id, "15")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }
