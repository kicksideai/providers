local M = {}

M.DEFAULT_RERANK_CANDIDATE_COUNT = 40
M.MAX_RERANK_CANDIDATE_COUNT = 100
M.MAX_STRATEGY_QUERY_LENGTH = 64
M.HYDE_SENTENCES = 5
local RESPONSE_OVERHEAD = 64
local DOCUMENT_DECISION_TOKENS = 64 + M.MAX_STRATEGY_QUERY_LENGTH
local RERANK_TOKENS_PER_CANDIDATE = 8

-- Reserve space for JSON delimiters, optional whitespace, and one ordinal per
-- passage. Invert the same estimate when the model declares a smaller limit.
local function response_capacity(count: number, output_limit: number?, tokens_per_item: number): number
    if not output_limit then return count end
    return math.max(0, math.min(count, math.floor((output_limit - RESPONSE_OVERHEAD) / tokens_per_item)))
end

function M.rerank_capacity(count: number, output_limit: number?): number
    return response_capacity(count, output_limit, RERANK_TOKENS_PER_CANDIDATE)
end

function M.document_analysis_capacity(count: number, output_limit: number?): number
    return response_capacity(count, output_limit, DOCUMENT_DECISION_TOKENS)
end

function M.rerank_candidate_count(config: table): (number?, any?)
    local count = config.rerank_candidate_count
    if count == nil then return M.DEFAULT_RERANK_CANDIDATE_COUNT, nil end
    if type(count) ~= "number" or count ~= math.floor(count) or count < 1 or count > M.MAX_RERANK_CANDIDATE_COUNT then
        return nil, errors.new({ kind = errors.INVALID, message = "rerank_candidate_count must be an integer between 1 and 100" })
    end
    return count, nil
end

function M.document_analysis_options(model: string, count: number): table
    return {
        model = model,
        temperature = 0.3,
        -- Each decision carries an identity, Boolean and bounded query string.
        max_tokens = RESPONSE_OVERHEAD + count * DOCUMENT_DECISION_TOKENS,
        timeout = 30
    }
end

function M.rerank_options(model: string, count: number): table
    return {
        model = model,
        temperature = 0,
        max_tokens = RESPONSE_OVERHEAD + count * RERANK_TOKENS_PER_CANDIDATE,
        timeout = 20
    }
end

function M.query_embed_options(model: string?, dimensions: number): table
    return {
        model = model,
        dimensions = dimensions,
        timeout = 30
    }
end

function M.query_strategy(config: table): (string?, any?)
    local strategy = config.query_strategy
    if strategy == nil then return "plain", nil end
    if strategy ~= "plain" and strategy ~= "hyde" then
        return nil, errors.new({ kind = errors.INVALID, message = "query_strategy must be plain or hyde" })
    end
    return strategy, nil
end

function M.hyde_options(model: string): table
    return { model = model, temperature = 0.3, max_tokens = RESPONSE_OVERHEAD + 80 * M.HYDE_SENTENCES,
        timeout = 20 }
end

return M
