local test = require("test")
local engines = require("engines")

return test.run_cases(function()
    test.describe("engine query configuration", function()
        test.it("leaves Search analysis off by default and preserves explicit query settings", function()
            for _, kind in ipairs({ "document", "wiki" }) do
                local engine, err = engines.resolve(kind)
                test.is_nil(err)
                local defaults = engine.default_config
                local properties = engine.config_schema.properties
                test.is_nil(defaults.analysis_model)
                for _, key in ipairs({ "summary_model", "chunk_enrichment_model", "analysis_model" }) do
                    test.eq(properties[key].default, defaults[key])
                end
                test.eq(engines.apply_default_config({ analysis_model = "" }, engine).analysis_model, "")
                test.eq(defaults.extra_prompt, "")
                test.eq(defaults.enable_reranking, false)
                test.eq(defaults.rerank_candidate_count, 40)
                test.eq(properties.rerank_candidate_count.default, 40)
                test.not_nil(properties.analysis_model)
                test.not_nil(properties.extra_prompt)
                test.eq(properties.enable_reranking.type, "boolean")
                test.eq(defaults.retrieval_model, kind == "wiki" and "class:nano" or nil)
                test.is_nil(defaults.fallback_node_types)
                local stored = { analysis_model = false, extra_prompt = "Find citations", enable_reranking = true,
                    retrieval_model = "model:old", fallback_node_types = { "chunk" }, query_driver = "agentic",
                    search_limit = 17, max_retrieval_iterations = 6 }
                local config = engines.apply_default_config(stored, engine)
                for key, value in pairs(stored) do test.eq(config[key], value) end
                test.eq(defaults.query_driver, "built-in")
                test.eq(defaults.search_limit, 10)
                test.not_nil(defaults.max_retrieval_iterations)
            end
        end)
    end)
end)
