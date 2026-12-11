local M = {}

M.DEFAULT_RERANK_CANDIDATE_COUNT = 40
M.MAX_RERANK_CANDIDATE_COUNT = 100
M.MAX_STRATEGY_QUERY_LENGTH = 64
M.HYDE_SENTENCES = 5
local OPTIONAL_LIMITS = {
    analysis_candidate_count = 100,
    analysis_preview_bytes = 16000,
    rerank_preview_bytes = 16000,
    hyde_max_bytes = 16000,
    retrieval_timeout_seconds = 300,
}

function M.validate_limits(config: table): any?
    for key, maximum in pairs(OPTIONAL_LIMITS) do
        local value = config[key]
        if value ~= nil and (type(value) ~= "number" or value ~= math.floor(value) or value < 1 or value > maximum) then
            return errors.new({ kind = errors.INVALID, message = key .. " must be an integer between 1 and " .. maximum })
        end
    end
    return nil
end

local RERANK_OVERHEAD = 64
local RERANK_TOKENS_PER_CANDIDATE = 8

-- Reserve space for JSON delimiters, optional whitespace, and one ordinal per
-- passage. Invert the same estimate when the model declares a smaller limit.
function M.rerank_capacity(count: number, output_limit: number?): number
    if not output_limit then return count end
    return math.max(0, math.min(count, math.floor((output_limit - RERANK_OVERHEAD) / RERANK_TOKENS_PER_CANDIDATE)))
end

function M.rerank_candidate_count(config: table): (number?, any?)
    local count = config.rerank_candidate_count
    if count == nil then return M.DEFAULT_RERANK_CANDIDATE_COUNT, nil end
    if type(count) ~= "number" or count ~= math.floor(count) or count < 1 or count > M.MAX_RERANK_CANDIDATE_COUNT then
        return nil, errors.new({ kind = errors.INVALID, message = "rerank_candidate_count must be an integer between 1 and 100" })
    end
    return count, nil
end

function M.document_analysis_options(model: string, count: number, config: table): table
    return {
        model = model,
        temperature = 0.3,
        -- Each decision carries an identity, Boolean and bounded query string.
        max_tokens = 64 + count * (64 + M.MAX_STRATEGY_QUERY_LENGTH),
        timeout = config.retrieval_timeout_seconds or 30
    }
end

function M.rerank_options(model: string, count: number, config: table): table
    return {
        model = model,
        temperature = 0,
        max_tokens = RERANK_OVERHEAD + count * RERANK_TOKENS_PER_CANDIDATE,
        timeout = config.retrieval_timeout_seconds or 20
    }
end

function M.query_embed_options(model: string?, dimensions: number, config: table): table
    return {
        model = model,
        dimensions = dimensions,
        timeout = config.retrieval_timeout_seconds or 30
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

function M.hyde_options(model: string, config: table): table
    return { model = model, temperature = 0.3, max_tokens = 64 + 80 * M.HYDE_SENTENCES,
        timeout = config.retrieval_timeout_seconds or 20 }
end

return M
