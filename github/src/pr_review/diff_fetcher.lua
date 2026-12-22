-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Read-only GitHub PR metadata and diff fetcher.
-- Never checks out, executes, comments on, approves, or mutates pull requests.

local transport = require("transport")

local M = {}

M.DEFAULT_MAX_DIFF_BYTES = 163840
M.DEFAULT_MAX_PAGES = 10
M.PER_PAGE = 100

local TRUSTED_ASSOCIATIONS: { [string]: boolean } = {
    OWNER = true,
    MEMBER = true,
    COLLABORATOR = true,
}

type PRFile = {
    filename: string,
    previous_filename: string?,
    status: string,
    additions: integer,
    deletions: integer,
    changes: integer,
    patch: string?,
    high_risk_path: boolean,
    truncated: boolean,
    truncation_reason: string?,
}

type TruncatedFile = {
    filename: string,
    status: string,
    reason: string,
    high_risk_path: boolean,
    changes: integer,
}

type PRMetadata = {
    owner: string,
    repo: string,
    number: integer,
    title: string,
    body: string,
    state: string,
    html_url: string,
    author: string,
    author_association: string,
    base_repo: string,
    head_repo: string,
    base_ref: string,
    head_ref: string,
    head_sha: string,
    is_fork: boolean,
    is_external: boolean,
    changed_files: integer,
    additions: integer,
    deletions: integer,
}

type DiffBundle = {
    pr: PRMetadata,
    files: { PRFile },
    included_files: { PRFile },
    truncated_files: { TruncatedFile },
    total_files_fetched: integer,
    pages_truncated: boolean,
    diff_bytes: integer,
    max_diff_bytes: integer,
}

local function trim(value: any): string
    if type(value) ~= "string" then return "" end
    return ((value :: string):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function positive_int(value: any, fallback: integer): integer
    local n = tonumber(value)
    if not n or n < 1 then return fallback end
    return math.floor(n) :: integer
end

local function non_negative_int(value: any): integer
    local n = tonumber(value)
    if not n or n < 0 then return 0 end
    return math.floor(n) :: integer
end

-- High-risk path classification used to prioritize security-critical files
-- before benign code/docs when budgeting large pull requests.
function M.is_high_risk_path(filename: string): boolean
    local lower = filename:lower()
    if lower:find("^%.github/workflows/") or lower:find("^%.github/actions/") or lower:find("^%.github/") then
        return true
    end
    if lower:find("/security/") or lower:find("^security/") then
        return true
    end
    if lower:find("makefile$") or lower:find("/makefile$") or lower:find("^makefile") then
        return true
    end
    if lower:find("dockerfile") then
        return true
    end
    if lower:find("%.sh$") or lower:find("%.bash$") or lower:find("%.zsh$") or lower:find("%.ps1$") then
        return true
    end
    if lower:find("package%.json$") or lower:find("pyproject%.toml$") or lower:find("setup%.py$") then
        return true
    end
    if lower:find("cargo%.toml$") or lower:find("build%.rs$") or lower:find("go%.mod$") then
        return true
    end
    if lower:find("wippy%.yaml$") or lower:find("_index%.yaml$") or lower:find("_index%.yml$") then
        return true
    end
    return false
end

local function path_priority(filename: string): integer
    local lower = filename:lower()
    if lower:find("^%.github/workflows/") or lower:find("^%.github/actions/") then
        return 1
    end
    if lower:find("/security/") or lower:find("^security/") then
        return 2
    end
    if M.is_high_risk_path(filename) then
        return 3
    end
    return 4
end

-- Determines whether a pull request comes from a fork or an external contributor.
function M.classify_external(pr_data: { [string]: any }): (boolean, boolean)
    local base = type(pr_data.base) == "table" and pr_data.base or {}
    local head = type(pr_data.head) == "table" and pr_data.head or {}
    local base_repo_tbl = type(base.repo) == "table" and base.repo or {}
    local head_repo_tbl = type(head.repo) == "table" and head.repo or nil

    local base_full = trim(base_repo_tbl.full_name):lower()
    local head_full = head_repo_tbl and trim(head_repo_tbl.full_name):lower() or ""

    local is_fork = false
    if head_repo_tbl == nil or head_full == "" then
        -- Deleted or inaccessible fork repository: treat conservatively as fork.
        is_fork = true
    elseif base_full ~= "" and head_full ~= base_full then
        is_fork = true
    end

    local association = trim(pr_data.author_association):upper()
    local is_external = is_fork or not TRUSTED_ASSOCIATIONS[association]
    return is_fork, is_external
end

local function shape_pr_metadata(owner: string, repo: string, number: integer, pr_data: { [string]: any }): PRMetadata
    local base = type(pr_data.base) == "table" and pr_data.base or {}
    local head = type(pr_data.head) == "table" and pr_data.head or {}
    local base_repo_tbl = type(base.repo) == "table" and base.repo or {}
    local head_repo_tbl = type(head.repo) == "table" and head.repo or {}
    local user_tbl = type(pr_data.user) == "table" and pr_data.user or {}
    local is_fork, is_external = M.classify_external(pr_data)

    return {
        owner = owner,
        repo = repo,
        number = number,
        title = trim(pr_data.title),
        body = type(pr_data.body) == "string" and (pr_data.body :: string) or "",
        state = trim(pr_data.state),
        html_url = trim(pr_data.html_url),
        author = trim(user_tbl.login),
        author_association = trim(pr_data.author_association):upper(),
        base_repo = trim(base_repo_tbl.full_name),
        head_repo = trim(head_repo_tbl.full_name),
        base_ref = trim(base.ref),
        head_ref = trim(head.ref),
        head_sha = trim(head.sha),
        is_fork = is_fork,
        is_external = is_external,
        changed_files = non_negative_int(pr_data.changed_files),
        additions = non_negative_int(pr_data.additions),
        deletions = non_negative_int(pr_data.deletions),
    }
end

local function shape_files(raw_files: { any }): { PRFile }
    local files: { PRFile } = {}
    for _, item in ipairs(raw_files) do
        if type(item) == "table" then
            local filename = trim(item.filename)
            if filename ~= "" then
                local patch = type(item.patch) == "string" and (item.patch :: string) or nil
                files[#files + 1] = {
                    filename = filename,
                    previous_filename = type(item.previous_filename) == "string" and trim(item.previous_filename) or nil,
                    status = trim(item.status),
                    additions = non_negative_int(item.additions),
                    deletions = non_negative_int(item.deletions),
                    changes = non_negative_int(item.changes),
                    patch = patch,
                    high_risk_path = M.is_high_risk_path(filename),
                    truncated = false,
                    truncation_reason = nil,
                }
            end
        end
    end
    return files
end

-- Applies deterministic high-risk-first budgeting over PR files.
-- Files without a patch (binary or GitHub-omitted oversized files) and files
-- exceeding the byte budget are recorded in truncated_files.
function M.budget_files(files: { PRFile }, max_diff_bytes: integer): ({ PRFile }, { TruncatedFile }, integer)
    local indexed: { { idx: integer, prio: integer, file: PRFile } } = {}
    for i, file in ipairs(files) do
        indexed[#indexed + 1] = { idx = i, prio = path_priority(file.filename), file = file }
    end
    table.sort(indexed, function(a, b)
        if a.prio ~= b.prio then return a.prio < b.prio end
        return a.idx < b.idx
    end)

    local included: { PRFile } = {}
    local truncated: { TruncatedFile } = {}
    local used_bytes: integer = 0

    for _, entry in ipairs(indexed) do
        local file = entry.file
        local copy: PRFile = {
            filename = file.filename,
            previous_filename = file.previous_filename,
            status = file.status,
            additions = file.additions,
            deletions = file.deletions,
            changes = file.changes,
            patch = file.patch,
            high_risk_path = file.high_risk_path,
            truncated = false,
            truncation_reason = nil,
        }

        if copy.patch == nil then
            if copy.status ~= "removed" and copy.status ~= "renamed" then
                copy.truncated = true
                copy.truncation_reason = "patch_omitted_by_github_or_binary"
                truncated[#truncated + 1] = {
                    filename = copy.filename,
                    status = copy.status,
                    reason = "patch_omitted_by_github_or_binary",
                    high_risk_path = copy.high_risk_path,
                    changes = copy.changes,
                }
            end
            included[#included + 1] = copy
        else
            local patch_len = #(copy.patch :: string)
            if used_bytes + patch_len <= max_diff_bytes then
                used_bytes = used_bytes + patch_len
                included[#included + 1] = copy
            else
                local remaining = max_diff_bytes - used_bytes
                if remaining >= 256 then
                    copy.patch = (copy.patch :: string):sub(1, remaining)
                    used_bytes = used_bytes + remaining
                else
                    copy.patch = nil
                end
                copy.truncated = true
                copy.truncation_reason = "diff_byte_budget_exceeded"
                truncated[#truncated + 1] = {
                    filename = copy.filename,
                    status = copy.status,
                    reason = "diff_byte_budget_exceeded",
                    high_risk_path = copy.high_risk_path,
                    changes = copy.changes,
                }
                included[#included + 1] = copy
            end
        end
    end

    return included, truncated, used_bytes
end

-- Fetches PR metadata and all changed file patches read-only via GitHub API.
function M.fetch(args: { [string]: any }, opts: { [string]: any }?): (DiffBundle?, error?)
    if type(args) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "fetch arguments must be a table" })
    end
    local owner = trim(args.owner)
    local repo = trim(args.repo)
    local number_num = tonumber(args.number)
    if owner == "" or repo == "" or not number_num or number_num < 1 or number_num ~= math.floor(number_num) then
        return nil, errors.new({ kind = errors.INVALID, message = "owner, repo, and positive integer number are required" })
    end
    local number = math.floor(number_num) :: integer

    local options = type(opts) == "table" and opts or {}
    local tx: any = options.transport or transport
    local raw_conn_id = trim(args.connection_id)
    local connection_id: string? = raw_conn_id ~= "" and raw_conn_id or nil

    -- Explicitly pass write = false: PR review is strictly read-only.
    local conn, conn_err = tx.connect(connection_id, false)
    if conn_err or not conn then
        return nil, conn_err or errors.new({ kind = errors.UNAVAILABLE, message = "failed to open read-only GitHub connection" })
    end

    local pr_res, pr_err = tx.get_pull(conn, owner, repo, tostring(number))
    if pr_err then return nil, pr_err end
    if type(pr_res) ~= "table" or not pr_res.success or type(pr_res.data) ~= "table" then
        local msg = type(pr_res) == "table" and trim(pr_res.error) or "failed to fetch pull request metadata"
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "GitHub get_pull failed: " .. msg })
    end

    local pr_meta = shape_pr_metadata(owner, repo, number, pr_res.data :: { [string]: any })
    local max_pages = positive_int(args.max_pages, M.DEFAULT_MAX_PAGES)
    local max_diff_bytes = positive_int(args.max_diff_bytes, M.DEFAULT_MAX_DIFF_BYTES)

    -- Skip fetching files when caller only wants external PRs and this PR is internal.
    if args.include_internal ~= true and not pr_meta.is_external then
        return {
            pr = pr_meta,
            files = {},
            included_files = {},
            truncated_files = {},
            total_files_fetched = 0,
            pages_truncated = false,
            diff_bytes = 0,
            max_diff_bytes = max_diff_bytes,
        }, nil
    end

    local raw_files: { any } = {}
    local pages_truncated = false
    for page = 1, max_pages do
        local page_res, page_err = tx.list_pull_files(conn, owner, repo, tostring(number), {
            page = page,
            per_page = M.PER_PAGE,
        })
        if page_err then return nil, page_err end
        if type(page_res) ~= "table" or not page_res.success or type(page_res.data) ~= "table" then
            local msg = type(page_res) == "table" and trim(page_res.error) or "failed to list pull request files"
            return nil, errors.new({ kind = errors.UNAVAILABLE, message = "GitHub list_pull_files failed: " .. msg })
        end
        for _, item in ipairs(page_res.data :: { any }) do
            raw_files[#raw_files + 1] = item
        end
        local has_next = tx.has_next_page and tx.has_next_page(page_res.headers) or false
        if not has_next then
            break
        end
        if page == max_pages then
            pages_truncated = true
        end
    end

    local files = shape_files(raw_files)
    local included, truncated, diff_bytes = M.budget_files(files, max_diff_bytes)

    if pages_truncated then
        truncated[#truncated + 1] = {
            filename = "(additional files beyond page limit)",
            status = "unknown",
            reason = "file_page_limit_exceeded",
            high_risk_path = true,
            changes = math.max(0, pr_meta.changed_files - #files) :: integer,
        }
    end

    return {
        pr = pr_meta,
        files = files,
        included_files = included,
        truncated_files = truncated,
        total_files_fetched = #files,
        pages_truncated = pages_truncated,
        diff_bytes = diff_bytes,
        max_diff_bytes = max_diff_bytes,
    }, nil
end

return M
