-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Orchestrates read-only external PR security review:
--   1. Fetch PR metadata & risk-prioritized diff read-only (diff_fetcher)
--   2. Skip internal PRs unless include_internal == true
--   3. Run deterministic prompt-injection-proof static checks (static_detector)
--   4. Run zero-tool local cluster LLM semantic review (llm_reviewer)
--   5. Merge fail-closed risk floor and format Inbox triage card (risk_merger)

local diff_fetcher = require("diff_fetcher")
local static_detector = require("static_detector")
local llm_reviewer = require("llm_reviewer")
local risk_merger = require("risk_merger")

local M = {}

local function pick_non_empty(primary: any, fallback: any): any
    if type(primary) == "string" and primary ~= "" then return primary end
    return fallback
end

function M.review_pull_request(args: { [string]: any }, opts: { [string]: any }?): ({ [string]: any }?, error?)
    if type(args) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "review arguments must be a table" })
    end

    -- Support both flat arguments and KickSide Block envelope { input = ..., config = ... }.
    -- When called with a Block envelope, keep input and config strictly isolated so
    -- untrusted input fields cannot inject llm_endpoint or other config values.
    local has_envelope = type(args.input) == "table" or type(args.config) == "table"
    local input = has_envelope and (type(args.input) == "table" and args.input or {}) or args
    local config = has_envelope and (type(args.config) == "table" and args.config or {}) or args

    local fetch_args: { [string]: any } = {
        owner = input.owner,
        repo = input.repo,
        number = input.number,
        connection_id = pick_non_empty(input.connection_id, config.connection_id),
        include_internal = config.include_internal == true,
        max_diff_bytes = config.max_diff_bytes,
        max_pages = config.max_pages,
    }

    local bundle, fetch_err = diff_fetcher.fetch(fetch_args, opts)
    if fetch_err or not bundle then
        return nil, fetch_err or errors.new({ kind = errors.UNAVAILABLE, message = "failed to fetch pull request diff" })
    end

    if config.include_internal ~= true and not bundle.pr.is_external then
        return {
            status = "skipped",
            skipped_reason = "internal_pr",
            effective_risk = "none",
            static_hard_floor = "none",
            llm_risk_level = "none",
            llm_status = "skipped",
            prompt_injection_detected = false,
            recommendation = "skip_internal",
            manual_review_required = false,
            pr = bundle.pr,
            static_findings = {},
            llm_findings = {},
            truncated_files = {},
        }, nil
    end

    local static_report = static_detector.analyze(bundle)
    local llm_result = llm_reviewer.review(bundle, static_report, config, opts)
    return risk_merger.merge(bundle, static_report, llm_result), nil
end

return M
