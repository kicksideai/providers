-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Deterministic fail-closed risk merger and Inbox triage card formatter.
-- Enforces effective_risk = max(static_hard_floor, llm_risk_level, fail_closed_floors)
-- and never issues autonomous approval or merge recommendations.

local M = {}

local SEVERITY_RANK: { [string]: integer } = {
    none = 0,
    low = 1,
    medium = 2,
    high = 3,
    critical = 4,
}

local function max_severity(a: string?, b: string?): string
    local sa = (type(a) == "string" and SEVERITY_RANK[a :: string] ~= nil) and (a :: string) or "none"
    local sb = (type(b) == "string" and SEVERITY_RANK[b :: string] ~= nil) and (b :: string) or "none"
    return SEVERITY_RANK[sb] > SEVERITY_RANK[sa] and sb or sa
end
M.max_severity = max_severity

local function inbox_priority(risk: string): string
    if risk == "critical" then return "urgent" end
    if risk == "high" then return "high" end
    if risk == "medium" then return "normal" end
    return "low"
end

local function recommendation_for(risk: string): string
    if risk == "critical" then return "block_and_investigate" end
    if risk == "high" then return "careful_human_review" end
    if risk == "medium" then return "careful_human_review" end
    return "standard_human_review"
end

local function escape_md_cell(value: any): string
    local s = tostring(value or "")
    s = s:gsub("[\r\n]+", " "):gsub("|", "\\|")
    if #s > 180 then s = s:sub(1, 180) .. "..." end
    return s
end

-- Formats a review payload compatible with kickside.inbox:block.review.
function M.format_inbox_review(merged: { [string]: any }): { [string]: any }
    local pr = type(merged.pr) == "table" and merged.pr or {}
    local risk = tostring(merged.effective_risk or "high")
    local repo_label = tostring(pr.owner or "") .. "/" .. tostring(pr.repo or "")
    local pr_num = tostring(pr.number or "")
    local title = "[" .. risk:upper() .. "] Security triage: " .. repo_label .. "#" .. pr_num
        .. (type(pr.title) == "string" and pr.title ~= "" and (" — " .. (pr.title :: string)) or "")

    local lines: { string } = {}
    lines[#lines + 1] = "## External PR Security Triage (" .. risk:upper() .. ")"
    lines[#lines + 1] = ""
    lines[#lines + 1] = "- **PR**: `" .. repo_label .. "#" .. pr_num .. "`"
        .. (type(pr.html_url) == "string" and pr.html_url ~= "" and (" (" .. (pr.html_url :: string) .. ")") or "")
    lines[#lines + 1] = "- **Author**: `" .. tostring(pr.author or "unknown") .. "` (`" .. tostring(pr.author_association or "NONE") .. "`, fork=`" .. tostring(pr.is_fork == true) .. "`)"
    lines[#lines + 1] = "- **Effective Risk**: `" .. risk .. "` (static floor: `" .. tostring(merged.static_hard_floor or "none")
        .. "`, local LLM: `" .. tostring(merged.llm_risk_level or "none") .. "`, LLM status: `" .. tostring(merged.llm_status or "error") .. "`)"
    lines[#lines + 1] = "- **Recommendation**: `" .. tostring(merged.recommendation or "careful_human_review") .. "` (human approval always required)"
    if merged.prompt_injection_detected == true then
        lines[#lines + 1] = "- **ALERT**: Prompt injection attempt detected in untrusted PR content."
    end
    if merged.manual_review_required == true then
        lines[#lines + 1] = "- **Manual Inspection Required**: Automated review escalated due to high-risk findings, truncation, or local LLM error."
    end

    local static_findings = type(merged.static_findings) == "table" and merged.static_findings or {}
    lines[#lines + 1] = ""
    lines[#lines + 1] = "### Deterministic Static Findings (" .. tostring(#static_findings) .. ")"
    if #static_findings == 0 then
        lines[#lines + 1] = "_None detected._"
    else
        lines[#lines + 1] = "| Severity | Rule | File | Explanation |"
        lines[#lines + 1] = "| --- | --- | --- | --- |"
        for _, f in ipairs(static_findings) do
            if type(f) == "table" then
                lines[#lines + 1] = "| `" .. escape_md_cell(f.severity) .. "` | `" .. escape_md_cell(f.rule_id)
                    .. "` | `" .. escape_md_cell(f.file) .. "` | " .. escape_md_cell(f.explanation) .. " |"
            end
        end
    end

    local llm_findings = type(merged.llm_findings) == "table" and merged.llm_findings or {}
    lines[#lines + 1] = ""
    lines[#lines + 1] = "### Local LLM Semantic Findings (" .. tostring(#llm_findings) .. ")"
    if type(merged.llm_summary) == "string" and merged.llm_summary ~= "" then
        lines[#lines + 1] = "> " .. escape_md_cell(merged.llm_summary)
        lines[#lines + 1] = ""
    end
    if #llm_findings == 0 then
        lines[#lines + 1] = "_No additional semantic findings._"
    else
        lines[#lines + 1] = "| Severity | Category | File | Explanation |"
        lines[#lines + 1] = "| --- | --- | --- | --- |"
        for _, f in ipairs(llm_findings) do
            if type(f) == "table" then
                lines[#lines + 1] = "| `" .. escape_md_cell(f.severity) .. "` | `" .. escape_md_cell(f.category)
                    .. "` | `" .. escape_md_cell(f.file) .. "` | " .. escape_md_cell(f.explanation) .. " |"
            end
        end
    end

    local truncated_files = type(merged.truncated_files) == "table" and merged.truncated_files or {}
    if #truncated_files > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "### Uninspected / Truncated Files (" .. tostring(#truncated_files) .. ")"
        for _, tf in ipairs(truncated_files) do
            if type(tf) == "table" then
                lines[#lines + 1] = "- `" .. escape_md_cell(tf.filename) .. "` (`" .. escape_md_cell(tf.reason)
                    .. "`, high_risk_path=`" .. tostring(tf.high_risk_path == true) .. "`)"
            end
        end
    end

    return {
        title = title,
        prompt = title,
        priority = inbox_priority(risk),
        approve_label = "Allow CI / Continue Review",
        reject_label = "Hold / Block PR",
        markdown = table.concat(lines, "\n"),
    }
end

-- Merges deterministic static findings, local LLM semantic findings, and truncation signals.
function M.merge(bundle: { [string]: any }, static_report: { [string]: any }, llm_result: { [string]: any }): { [string]: any }
    local static_floor = type(static_report.hard_floor) == "string" and (static_report.hard_floor :: string) or "none"
    local llm_status = type(llm_result.status) == "string" and (llm_result.status :: string) or "error"
    local llm_risk = type(llm_result.risk_level) == "string" and (llm_result.risk_level :: string) or "none"
    local prompt_injection = llm_result.prompt_injection_detected == true

    local effective = max_severity(static_floor, llm_risk)
    if effective == "none" then
        -- Any external PR still carries baseline "low" triage risk; never "none" once reviewed.
        effective = "low"
    end

    local llm_findings: { any } = {}
    if type(llm_result.findings) == "table" then
        for _, f in ipairs(llm_result.findings) do
            llm_findings[#llm_findings + 1] = f
            if type(f) == "table" and type(f.severity) == "string" then
                effective = max_severity(effective, f.severity)
            end
        end
    end

    local manual_review_required = false

    -- Fail-closed escalation #1: prompt injection always floors at high.
    if prompt_injection then
        effective = max_severity(effective, "high")
        manual_review_required = true
    end

    -- Fail-closed escalation #2: local LLM unavailable / malformed JSON always floors at high.
    if llm_status ~= "ok" then
        effective = max_severity(effective, "high")
        manual_review_required = true
    end

    -- Fail-closed escalation #3: truncated or uninspected files floor at medium (high if high-risk path).
    local truncated_files = type(bundle.truncated_files) == "table" and bundle.truncated_files or {}
    if #truncated_files > 0 then
        local truncated_floor = "medium"
        for _, tf in ipairs(truncated_files) do
            if type(tf) == "table" and tf.high_risk_path == true then
                truncated_floor = "high"
                break
            end
        end
        effective = max_severity(effective, truncated_floor)
        manual_review_required = true
    end

    if effective == "high" or effective == "critical" then
        manual_review_required = true
    end

    local merged: { [string]: any } = {
        status = "reviewed",
        effective_risk = effective,
        static_hard_floor = static_floor,
        llm_risk_level = llm_risk,
        llm_status = llm_status,
        llm_summary = type(llm_result.summary) == "string" and llm_result.summary or "",
        llm_error_code = llm_result.error_code,
        prompt_injection_detected = prompt_injection,
        recommendation = recommendation_for(effective),
        manual_review_required = manual_review_required,
        pr = bundle.pr,
        static_findings = type(static_report.findings) == "table" and static_report.findings or {},
        llm_findings = llm_findings,
        truncated_files = truncated_files,
    }
    merged.inbox_review = M.format_inbox_review(merged)
    return merged
end

return M
