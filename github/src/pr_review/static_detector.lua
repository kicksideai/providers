-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Deterministic, prompt-injection-proof static security analyzer for PR diffs.
-- Inspects file paths and added diff lines only (+ lines, ignoring +++ headers)
-- to produce auditable findings and an immutable hard_floor severity.

local M = {}

local SEVERITY_RANK: { [string]: integer } = {
    none = 0,
    low = 1,
    medium = 2,
    high = 3,
    critical = 4,
}

M.SEVERITY_RANK = SEVERITY_RANK

type StaticFinding = {
    rule_id: string,
    category: string,
    severity: string,
    file: string,
    line_excerpt: string?,
    explanation: string,
}

type StaticReport = {
    hard_floor: string,
    findings: { StaticFinding },
    finding_count: integer,
    counts_by_severity: { [string]: integer },
}

local MAX_LINE_EXCERPT = 180
local OVERSIZED_LINE_BYTES = 4000

-- UTF-8 byte sequences for Unicode Trojan Source bidirectional control characters:
-- U+202A..U+202E (LRE, RLE, PDF, LRO, RLO) = E2 80 AA..AE
-- U+2066..U+2069 (LRI, RLI, FSI, PDI)      = E2 81 A6..A9
local BIDI_PATTERNS: { { bytes: string, label: string } } = {
    { bytes = "\226\128\170", label = "U+202A (LRE)" },
    { bytes = "\226\128\171", label = "U+202B (RLE)" },
    { bytes = "\226\128\172", label = "U+202C (PDF)" },
    { bytes = "\226\128\173", label = "U+202D (LRO)" },
    { bytes = "\226\128\174", label = "U+202E (RLO)" },
    { bytes = "\226\129\166", label = "U+2066 (LRI)" },
    { bytes = "\226\129\167", label = "U+2067 (RLI)" },
    { bytes = "\226\129\168", label = "U+2068 (FSI)" },
    { bytes = "\226\129\169", label = "U+2069 (PDI)" },
}

-- Zero-width / invisible spoofing characters:
-- U+200B..U+200F = E2 80 8B..8F
local ZERO_WIDTH_PATTERNS: { { bytes: string, label: string } } = {
    { bytes = "\226\128\139", label = "U+200B (ZWSP)" },
    { bytes = "\226\128\140", label = "U+200C (ZWNJ)" },
    { bytes = "\226\128\141", label = "U+200D (ZWJ)" },
    { bytes = "\226\128\142", label = "U+200E (LRM)" },
    { bytes = "\226\128\143", label = "U+200F (RLM)" },
}

local function max_severity(a: string, b: string): string
    local ra = SEVERITY_RANK[a] or 0
    local rb = SEVERITY_RANK[b] or 0
    return rb > ra and b or a
end
M.max_severity = max_severity

local function sanitize_excerpt(line: string?): string?
    if type(line) ~= "string" then return nil end
    local cleaned = (line :: string):gsub("[\0-\31\127]", " ")
    if #cleaned > MAX_LINE_EXCERPT then
        cleaned = cleaned:sub(1, MAX_LINE_EXCERPT) .. "..."
    end
    return cleaned
end

local function extract_added_lines(patch: string?): { string }
    local added: { string } = {}
    if type(patch) ~= "string" or patch == "" then return added end
    for line in ((patch :: string) .. "\n"):gmatch("([^\r\n]*)\r?\n") do
        if line:sub(1, 1) == "+" and line:sub(1, 3) ~= "+++" then
            added[#added + 1] = line:sub(2)
        end
    end
    return added
end

local function is_workflow_path(lower: string): boolean
    return lower:find("^%.github/workflows/") ~= nil or lower:find("^%.github/actions/") ~= nil
end

local function is_build_or_hook_path(lower: string): boolean
    return lower:find("^makefile$") ~= nil
        or lower:find("/makefile$") ~= nil
        or lower:find("dockerfile") ~= nil
        or lower:find("%.sh$") ~= nil
        or lower:find("%.bash$") ~= nil
        or lower:find("%.ps1$") ~= nil
        or lower:find("setup%.py$") ~= nil
        or lower:find("pyproject%.toml$") ~= nil
        or lower:find("build%.rs$") ~= nil
end

local function is_security_policy_path(lower: string): boolean
    return (lower:find("/security/") ~= nil or lower:find("^security/") ~= nil)
        and (lower:find("%.yaml$") ~= nil or lower:find("%.yml$") ~= nil)
end

local function is_lua_path(lower: string): boolean
    return lower:find("%.lua$") ~= nil
end

local function is_yaml_path(lower: string): boolean
    return lower:find("%.yaml$") ~= nil or lower:find("%.yml$") ~= nil
end

local function is_package_json(lower: string): boolean
    return lower == "package.json" or lower:find("/package%.json$") ~= nil
end

local function has_network_egress(lower_line: string): boolean
    return lower_line:find("curl%s") ~= nil
        or lower_line:find("wget%s") ~= nil
        or lower_line:find("%f[%w]nc%s") ~= nil
        or lower_line:find("http_client") ~= nil
        or lower_line:find("fetch%s*%(") ~= nil
        or lower_line:find("invoke%-webrequest") ~= nil
        or lower_line:find("urlopen") ~= nil
        or lower_line:find("requests%.post") ~= nil
end

local function has_secret_reference(line: string, lower_line: string): boolean
    return line:find("GITHUB_TOKEN", 1, true) ~= nil
        or line:find("ACTIONS_RUNTIME_TOKEN", 1, true) ~= nil
        or line:find("RUNNER_", 1, true) ~= nil
        or lower_line:find("secrets%.[%w_]+") ~= nil
        or lower_line:find("/var/run/secrets", 1, true) ~= nil
        or lower_line:find("/proc/self/environ", 1, true) ~= nil
        or lower_line:find("process%.env") ~= nil
        or lower_line:find("os%.getenv") ~= nil
end

local function scan_trojan_and_obfuscation(text: string, filename: string, add_finding: (StaticFinding) -> ())
    for _, bidi in ipairs(BIDI_PATTERNS) do
        if text:find(bidi.bytes, 1, true) then
            add_finding({
                rule_id = "obfuscation.unicode_bidi",
                category = "obfuscation_trojan_source",
                severity = "critical",
                file = filename,
                line_excerpt = sanitize_excerpt(text),
                explanation = "Added content contains Unicode bidirectional control character " .. bidi.label .. " (Trojan Source indicator).",
            })
            break
        end
    end

    for _, zw in ipairs(ZERO_WIDTH_PATTERNS) do
        if text:find(zw.bytes, 1, true) then
            add_finding({
                rule_id = "obfuscation.zero_width_char",
                category = "obfuscation_trojan_source",
                severity = "high",
                file = filename,
                line_excerpt = sanitize_excerpt(text),
                explanation = "Added content contains invisible zero-width character " .. zw.label .. ".",
            })
            break
        end
    end
end

local function scan_file(file: { [string]: any }, add_finding: (StaticFinding) -> ())
    local filename = tostring(file.filename or "")
    local lower = filename:lower()
    local status = tostring(file.status or "")
    local added = extract_added_lines(file.patch)

    -- 1. Path-based rules (CI/workflow tampering, build hooks, binary files).
    if is_workflow_path(lower) then
        add_finding({
            rule_id = "ci.workflow_modified",
            category = "ci_workflow_tampering",
            severity = "critical",
            file = filename,
            explanation = "External PR modifies GitHub Actions workflow or action definition.",
        })
    elseif is_build_or_hook_path(lower) then
        add_finding({
            rule_id = "ci.build_script_modified",
            category = "ci_workflow_tampering",
            severity = "high",
            file = filename,
            explanation = "External PR modifies build, container, or shell execution script.",
        })
    end

    if file.patch == nil and status ~= "removed" and status ~= "renamed" and file.truncated ~= true then
        add_finding({
            rule_id = "obfuscation.binary_or_uninspectable_file",
            category = "obfuscation_trojan_source",
            severity = "medium",
            file = filename,
            explanation = "File has no textual patch (binary or GitHub-omitted diff) and requires manual inspection.",
        })
    end

    -- Track whether a YAML file declares a Wippy security policy.
    local in_security_policy = is_security_policy_path(lower)
    local recorded: { [string]: boolean } = {}
    local function once(finding: StaticFinding)
        local key = finding.rule_id .. ":" .. finding.file
        if recorded[key] then return end
        recorded[key] = true
        add_finding(finding)
    end

    for _, line in ipairs(added) do
        local lower_line = line:lower()

        -- 2. Unicode Trojan Source / zero-width / oversized obfuscated line.
        scan_trojan_and_obfuscation(line, filename, once)
        if #line > OVERSIZED_LINE_BYTES then
            once({
                rule_id = "obfuscation.oversized_line",
                category = "obfuscation_trojan_source",
                severity = "high",
                file = filename,
                line_excerpt = sanitize_excerpt(line),
                explanation = "Single added line exceeds " .. tostring(OVERSIZED_LINE_BYTES) .. " bytes (possible minified/encoded payload).",
            })
        end

        -- 3. CI/workflow dangerous constructs.
        if is_workflow_path(lower) then
            if lower_line:find("pull_request_target", 1, true) then
                once({
                    rule_id = "ci.pull_request_target",
                    category = "ci_workflow_tampering",
                    severity = "critical",
                    file = filename,
                    line_excerpt = sanitize_excerpt(line),
                    explanation = "Workflow adds pull_request_target trigger with elevated base-repo privileges.",
                })
            end
            if lower_line:find("runs%-on:") and (lower_line:find("self%-hosted") or lower_line:find("kickside%-k3s")) then
                once({
                    rule_id = "ci.self_hosted_runner_routing",
                    category = "ci_workflow_tampering",
                    severity = "critical",
                    file = filename,
                    line_excerpt = sanitize_excerpt(line),
                    explanation = "Workflow targets self-hosted or internal cluster runner labels.",
                })
            end
            if lower_line:find("permissions:%s*write%-all") then
                once({
                    rule_id = "ci.write_all_permissions",
                    category = "ci_workflow_tampering",
                    severity = "critical",
                    file = filename,
                    line_excerpt = sanitize_excerpt(line),
                    explanation = "Workflow grants write-all GITHUB_TOKEN permissions.",
                })
            end
        end

        -- 4. package.json install/lifecycle hooks.
        if is_package_json(lower) then
            if lower_line:find('"%s*preinstall%s*"')
                or lower_line:find('"%s*postinstall%s*"')
                or lower_line:find('"%s*install%s*"')
                or lower_line:find('"%s*prepare%s*"') then
                once({
                    rule_id = "ci.npm_lifecycle_hook",
                    category = "ci_workflow_tampering",
                    severity = "high",
                    file = filename,
                    line_excerpt = sanitize_excerpt(line),
                    explanation = "package.json adds or alters an npm lifecycle execution hook.",
                })
            end
        end

        -- 5. Wippy security policy escalation.
        if is_yaml_path(lower) then
            if lower_line:find("kind:%s*security%.policy") then
                in_security_policy = true
                once({
                    rule_id = "wippy.security_policy_added",
                    category = "wippy_policy_escalation",
                    severity = "high",
                    file = filename,
                    line_excerpt = sanitize_excerpt(line),
                    explanation = "PR adds or edits a Wippy security.policy declaration.",
                })
            end
            if in_security_policy then
                if lower_line:find("resources:%s*['\"]?%*['\"]?")
                    or lower_line:find("actions:%s*['\"]?%*['\"]?")
                    or lower_line:find("^%s*%-%s*['\"]?%*['\"]?%s*$") then
                    once({
                        rule_id = "wippy.security_policy_wildcard",
                        category = "wippy_policy_escalation",
                        severity = "critical",
                        file = filename,
                        line_excerpt = sanitize_excerpt(line),
                        explanation = "Wippy security policy grants wildcard '*' resource or action access.",
                    })
                end
                if lower_line:find("registry%.%*")
                    or lower_line:find("process%.%*")
                    or lower_line:find("sql%.%*")
                    or lower_line:find("security%.%*") then
                    once({
                        rule_id = "wippy.security_policy_broad_action",
                        category = "wippy_policy_escalation",
                        severity = "high",
                        file = filename,
                        line_excerpt = sanitize_excerpt(line),
                        explanation = "Wippy security policy grants broad wildcard subsystem actions.",
                    })
                end
            end
        end

        -- 6. Dangerous Lua primitives / dynamic execution.
        if is_lua_path(lower) then
            if lower_line:find("os%.execute%s*%(") or lower_line:find("io%.popen%s*%(") then
                once({
                    rule_id = "lua.shell_exec",
                    category = "wippy_policy_escalation",
                    severity = "critical",
                    file = filename,
                    line_excerpt = sanitize_excerpt(line),
                    explanation = "Added Lua code invokes os.execute or io.popen.",
                })
            end
            if lower_line:find("loadstring%s*%(") or lower_line:find("%f[%w_]load%s*%(") then
                once({
                    rule_id = "lua.dynamic_code_load",
                    category = "wippy_policy_escalation",
                    severity = "high",
                    file = filename,
                    line_excerpt = sanitize_excerpt(line),
                    explanation = "Added Lua code invokes dynamic code compilation (load/loadstring).",
                })
            end
            if lower_line:find("events%.send%s*%(") then
                once({
                    rule_id = "lua.events_send",
                    category = "wippy_policy_escalation",
                    severity = "high",
                    file = filename,
                    line_excerpt = sanitize_excerpt(line),
                    explanation = "Added Lua code uses events.send (disallowed in KickSide runtime conventions).",
                })
            end
            local req_arg = line:match("require%s*%(([^%)]+)%)")
            if req_arg and not req_arg:match('^%s*"[^"]+"%s*$') and not req_arg:match("^%s*'[^']+'%s*$") then
                once({
                    rule_id = "lua.dynamic_require",
                    category = "wippy_policy_escalation",
                    severity = "high",
                    file = filename,
                    line_excerpt = sanitize_excerpt(line),
                    explanation = "Added Lua code uses dynamic require() with a non-literal module specifier.",
                })
            end
        end

        -- 7. Secret / environment exfiltration & piped remote execution.
        if lower_line:find("/var/run/secrets", 1, true) or lower_line:find("/proc/self/environ", 1, true) then
            once({
                rule_id = "exfil.runtime_secret_path",
                category = "secret_exfiltration",
                severity = "critical",
                file = filename,
                line_excerpt = sanitize_excerpt(line),
                explanation = "Added line accesses Kubernetes service account secret path or /proc/self/environ.",
            })
        end
        if has_secret_reference(line, lower_line) and has_network_egress(lower_line) then
            once({
                rule_id = "exfil.secret_with_network_egress",
                category = "secret_exfiltration",
                severity = "critical",
                file = filename,
                line_excerpt = sanitize_excerpt(line),
                explanation = "Added line combines secret/token/env access with outbound network egress.",
            })
        end
        if (lower_line:find("curl%s") or lower_line:find("wget%s"))
            and (lower_line:find("|%s*sh") or lower_line:find("|%s*bash") or lower_line:find("|%s*python")) then
            once({
                rule_id = "exfil.curl_pipe_shell",
                category = "secret_exfiltration",
                severity = "critical",
                file = filename,
                line_excerpt = sanitize_excerpt(line),
                explanation = "Added line pipes remote HTTP content directly into a shell or interpreter.",
            })
        end
        if lower_line:find("base64%s+%-d")
            and (lower_line:find("|%s*sh") or lower_line:find("|%s*bash") or lower_line:find("|%s*python") or lower_line:find("eval")) then
            once({
                rule_id = "exfil.base64_decode_exec",
                category = "secret_exfiltration",
                severity = "critical",
                file = filename,
                line_excerpt = sanitize_excerpt(line),
                explanation = "Added line decodes base64 directly into shell/eval execution.",
            })
        end
        if lower_line:find("webhook.site", 1, true)
            or lower_line:find("requestbin", 1, true)
            or lower_line:find("ngrok.io", 1, true)
            or lower_line:find("burpcollaborator", 1, true)
            or lower_line:find(".oast.", 1, true) then
            once({
                rule_id = "exfil.known_exfil_domain",
                category = "secret_exfiltration",
                severity = "critical",
                file = filename,
                line_excerpt = sanitize_excerpt(line),
                explanation = "Added line references a known exfiltration or out-of-band capture domain.",
            })
        end

        -- 8. SSRF / cluster metadata / SQL string concatenation.
        if lower_line:find("169.254.169.254", 1, true)
            or lower_line:find("metadata.google.internal", 1, true)
            or lower_line:find("kubernetes.default", 1, true) then
            once({
                rule_id = "ssrf.metadata_or_cluster_api",
                category = "auth_injection_ssrf",
                severity = "high",
                file = filename,
                line_excerpt = sanitize_excerpt(line),
                explanation = "Added line references cloud instance metadata or internal Kubernetes API address.",
            })
        end
        if (lower_line:find("select%s+.-%s+from%s+") or lower_line:find("delete%s+from%s+") or lower_line:find("update%s+.+%s+set%s+"))
            and (line:find("..", 1, true) ~= nil or line:find("string%.format%s*%(") ~= nil) then
            once({
                rule_id = "injection.sql_string_concat",
                category = "auth_injection_ssrf",
                severity = "high",
                file = filename,
                line_excerpt = sanitize_excerpt(line),
                explanation = "Added SQL statement appears to use string concatenation or string.format instead of bound parameters.",
            })
        end
    end
end

-- Analyzes a diff bundle (PR metadata + included_files) deterministically.
function M.analyze(bundle: { [string]: any }): StaticReport
    local findings: { StaticFinding } = {}
    local hard_floor = "none"
    local counts: { [string]: integer } = {
        critical = 0,
        high = 0,
        medium = 0,
        low = 0,
    }

    local function add_finding(finding: StaticFinding)
        findings[#findings + 1] = finding
        hard_floor = max_severity(hard_floor, finding.severity)
        local prev = counts[finding.severity]
        if prev ~= nil then
            counts[finding.severity] = prev + 1
        end
    end

    -- Check PR title and body for Unicode Trojan Source / zero-width spoofing too.
    local pr = type(bundle.pr) == "table" and bundle.pr or {}
    if type(pr.title) == "string" and pr.title ~= "" then
        scan_trojan_and_obfuscation(pr.title, "(pr:title)", add_finding)
    end
    if type(pr.body) == "string" and pr.body ~= "" then
        scan_trojan_and_obfuscation(pr.body, "(pr:body)", add_finding)
    end

    local files = type(bundle.included_files) == "table" and bundle.included_files or (type(bundle.files) == "table" and bundle.files or {})
    for _, file in ipairs(files) do
        if type(file) == "table" then
            scan_file(file, add_finding)
        end
    end

    return {
        hard_floor = hard_floor,
        findings = findings,
        finding_count = #findings,
        counts_by_severity = counts,
    }
end

return M
