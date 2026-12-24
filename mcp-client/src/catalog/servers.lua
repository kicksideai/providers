-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Curated catalog of verified official remote Streamable HTTP MCP servers.
-- Zero runtime filesystem I/O: embedded directly in the module bundle.

local M = {}

M.DEFAULT_PROTOCOL_VERSION = "2025-11-25"

local VALID_AUTH = {
    oauth = true,
    bearer = true,
    header = true,
    none = true,
}

M.CATEGORIES = {
    { id = "developer", label = "Developer & Code" },
    { id = "cloud", label = "Cloud & Data" },
    { id = "observability", label = "Observability" },
    { id = "productivity", label = "Productivity" },
    { id = "commerce", label = "Commerce & CRM" },
    { id = "web", label = "Web & Search" },
}

local CATEGORY_SET = {}
for _, c in ipairs(M.CATEGORIES) do CATEGORY_SET[c.id] = true end

M.SERVERS = {
    -- Developer & Code
    {
        id = "github",
        name = "GitHub",
        description = "Repositories, pull requests, issues, workflows, and code search.",
        category = "developer",
        tags = { "git", "code", "pull-requests", "issues" },
        icon = "github",
        transport = "streamable-http",
        url = "https://api.githubcopilot.com/mcp/",
        auth_type = "oauth",
        supported_auth = { "oauth", "bearer" },
        docs_url = "https://docs.github.com/en/copilot/how-tos/provide-context/use-mcp-in-your-ide",
        recommended = true,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },
    {
        id = "linear",
        name = "Linear",
        description = "Issues, projects, cycles, labels, and team roadmaps.",
        category = "developer",
        tags = { "issues", "projects", "planning", "agile" },
        icon = "linear",
        transport = "streamable-http",
        url = "https://mcp.linear.app/mcp",
        auth_type = "oauth",
        supported_auth = { "oauth", "bearer" },
        docs_url = "https://linear.app/docs/mcp",
        recommended = true,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },
    {
        id = "context7",
        name = "Context7",
        description = "Up-to-date, version-specific documentation and code examples for libraries.",
        category = "developer",
        tags = { "docs", "libraries", "reference" },
        icon = "context7",
        transport = "streamable-http",
        url = "https://mcp.context7.com/mcp",
        oauth_url = "https://mcp.context7.com/mcp/oauth",
        auth_type = "header",
        supported_auth = { "header", "bearer", "oauth", "none" },
        header_name = "CONTEXT7_API_KEY",
        docs_url = "https://context7.com/docs/overview",
        recommended = true,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },
    {
        id = "deepwiki",
        name = "DeepWiki",
        description = "Ask questions and inspect architecture docs for public GitHub repositories.",
        category = "developer",
        tags = { "docs", "wiki", "repositories", "public" },
        icon = "deepwiki",
        transport = "streamable-http",
        url = "https://mcp.deepwiki.com/mcp",
        auth_type = "none",
        supported_auth = { "none" },
        docs_url = "https://docs.devin.ai/work-with-devin/deepwiki-mcp",
        recommended = true,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },
    {
        id = "huggingface",
        name = "Hugging Face",
        description = "Search models, datasets, Spaces, papers, and run Gradio tools.",
        category = "developer",
        tags = { "ai", "models", "datasets", "research" },
        icon = "huggingface",
        transport = "streamable-http",
        url = "https://huggingface.co/mcp",
        auth_type = "oauth",
        supported_auth = { "oauth", "bearer" },
        docs_url = "https://huggingface.co/docs/hub/en/agents-mcp",
        recommended = false,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },
    {
        id = "figma",
        name = "Figma",
        description = "Read design context, variables, components, and frames from Figma files.",
        category = "developer",
        tags = { "design", "ui", "components", "tokens" },
        icon = "figma",
        transport = "streamable-http",
        url = "https://mcp.figma.com/mcp",
        auth_type = "oauth",
        supported_auth = { "oauth" },
        docs_url = "https://developers.figma.com/docs/figma-mcp-server/remote-server-installation/",
        recommended = false,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },

    -- Cloud & Data
    {
        id = "cloudflare",
        name = "Cloudflare",
        description = "Manage Workers, KV, R2, D1, DNS, and read Cloudflare documentation.",
        category = "cloud",
        tags = { "infra", "workers", "dns", "edge" },
        icon = "cloudflare",
        transport = "streamable-http",
        url = "https://mcp.cloudflare.com/mcp",
        auth_type = "oauth",
        supported_auth = { "oauth", "bearer" },
        docs_url = "https://developers.cloudflare.com/agents/model-context-protocol/",
        recommended = true,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },
    {
        id = "vercel",
        name = "Vercel",
        description = "Deployments, build logs, projects, and Vercel documentation.",
        category = "cloud",
        tags = { "deploy", "hosting", "logs", "frontend" },
        icon = "vercel",
        transport = "streamable-http",
        url = "https://mcp.vercel.com",
        auth_type = "oauth",
        supported_auth = { "oauth" },
        docs_url = "https://vercel.com/docs/mcp/vercel-mcp",
        recommended = false,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },
    {
        id = "supabase",
        name = "Supabase",
        description = "Projects, Postgres schema, SQL queries, migrations, and Edge Functions.",
        category = "cloud",
        tags = { "database", "postgres", "sql", "storage" },
        icon = "supabase",
        transport = "streamable-http",
        url = "https://mcp.supabase.com/mcp",
        auth_type = "oauth",
        supported_auth = { "oauth" },
        docs_url = "https://supabase.com/docs/guides/getting-started/mcp",
        recommended = true,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },
    {
        id = "neon",
        name = "Neon",
        description = "Serverless Postgres projects, branches, SQL queries, and schema migrations.",
        category = "cloud",
        tags = { "database", "postgres", "sql", "branching" },
        icon = "neon",
        transport = "streamable-http",
        url = "https://mcp.neon.tech/mcp",
        auth_type = "oauth",
        supported_auth = { "oauth", "bearer" },
        docs_url = "https://neon.com/docs/ai/neon-mcp-server",
        recommended = false,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },

    -- Observability
    {
        id = "sentry",
        name = "Sentry",
        description = "Issues, stack traces, release health, and root-cause error analysis.",
        category = "observability",
        tags = { "errors", "debugging", "traces", "alerts" },
        icon = "sentry",
        transport = "streamable-http",
        url = "https://mcp.sentry.dev/mcp",
        auth_type = "oauth",
        supported_auth = { "oauth" },
        docs_url = "https://docs.sentry.io/product/sentry-mcp/",
        recommended = true,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },
    {
        id = "posthog",
        name = "PostHog",
        description = "Product analytics, insights, feature flags, experiments, and error tracking.",
        category = "observability",
        tags = { "analytics", "flags", "events", "experiments" },
        icon = "posthog",
        transport = "streamable-http",
        url = "https://mcp.posthog.com/mcp",
        auth_type = "oauth",
        supported_auth = { "oauth", "bearer" },
        docs_url = "https://posthog.com/docs/model-context-protocol",
        recommended = false,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },
    {
        id = "datadog",
        name = "Datadog",
        description = "Logs, metrics, traces, monitors, dashboards, and incident context.",
        category = "observability",
        tags = { "logs", "metrics", "apm", "incidents" },
        icon = "datadog",
        transport = "streamable-http",
        url = "https://mcp.datadoghq.com/v1/mcp",
        regions = {
            { id = "us", label = "US (us1)", url = "https://mcp.datadoghq.com/v1/mcp" },
            { id = "eu", label = "EU", url = "https://mcp.datadoghq.eu/v1/mcp" },
        },
        auth_type = "oauth",
        supported_auth = { "oauth" },
        docs_url = "https://docs.datadoghq.com/bits_ai/mcp_server/",
        recommended = false,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },
    {
        id = "honeycomb",
        name = "Honeycomb",
        description = "Query telemetry datasets, traces, SLOs, and latency anomalies.",
        category = "observability",
        tags = { "traces", "otel", "slos", "telemetry" },
        icon = "honeycomb",
        transport = "streamable-http",
        url = "https://mcp.honeycomb.io/mcp",
        regions = {
            { id = "us", label = "US", url = "https://mcp.honeycomb.io/mcp" },
            { id = "eu", label = "EU", url = "https://mcp.eu1.honeycomb.io/mcp" },
        },
        auth_type = "oauth",
        supported_auth = { "oauth" },
        docs_url = "https://docs.honeycomb.io/troubleshoot/product-features/mcp/",
        recommended = false,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },

    -- Productivity
    {
        id = "notion",
        name = "Notion",
        description = "Search, read, create, and update pages, wikis, and databases.",
        category = "productivity",
        tags = { "docs", "wiki", "notes", "databases" },
        icon = "notion",
        transport = "streamable-http",
        url = "https://mcp.notion.com/mcp",
        auth_type = "oauth",
        supported_auth = { "oauth" },
        docs_url = "https://developers.notion.com/docs/mcp",
        recommended = true,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },
    {
        id = "atlassian",
        name = "Atlassian",
        description = "Jira issues, boards, sprints, and Confluence pages across Atlassian Cloud.",
        category = "productivity",
        tags = { "jira", "confluence", "issues", "wiki" },
        icon = "atlassian",
        transport = "streamable-http",
        url = "https://mcp.atlassian.com/v2/mcp",
        auth_type = "oauth",
        supported_auth = { "oauth" },
        docs_url = "https://support.atlassian.com/atlassian-rovo-mcp-server/",
        recommended = true,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },
    {
        id = "asana",
        name = "Asana",
        description = "Tasks, projects, portfolios, goals, and workspace search.",
        category = "productivity",
        tags = { "tasks", "projects", "planning" },
        icon = "asana",
        transport = "streamable-http",
        url = "https://mcp.asana.com/v2/mcp",
        auth_type = "oauth",
        supported_auth = { "oauth" },
        docs_url = "https://developers.asana.com/docs/using-asanas-mcp-server",
        recommended = false,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },
    {
        id = "slack",
        name = "Slack",
        description = "Search workspace messages, channels, threads, and post updates.",
        category = "productivity",
        tags = { "chat", "messaging", "channels" },
        icon = "slack",
        transport = "streamable-http",
        url = "https://mcp.slack.com/mcp",
        auth_type = "oauth",
        supported_auth = { "oauth" },
        docs_url = "https://api.slack.com/",
        recommended = false,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },

    -- Commerce & CRM
    {
        id = "stripe",
        name = "Stripe",
        description = "Customers, payments, subscriptions, invoices, refunds, and docs.",
        category = "commerce",
        tags = { "payments", "billing", "subscriptions", "invoices" },
        icon = "stripe",
        transport = "streamable-http",
        url = "https://mcp.stripe.com",
        auth_type = "oauth",
        supported_auth = { "oauth", "bearer" },
        docs_url = "https://docs.stripe.com/mcp",
        recommended = true,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },
    {
        id = "paypal",
        name = "PayPal",
        description = "Invoices, orders, disputes, payments, and shipment tracking.",
        category = "commerce",
        tags = { "payments", "invoices", "orders" },
        icon = "paypal",
        transport = "streamable-http",
        url = "https://mcp.paypal.com/mcp",
        auth_type = "oauth",
        supported_auth = { "oauth" },
        docs_url = "https://developer.paypal.com/tools/mcp-server/",
        recommended = false,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },
    {
        id = "square",
        name = "Square",
        description = "Catalog, orders, payments, customers, and inventory management.",
        category = "commerce",
        tags = { "payments", "pos", "orders", "inventory" },
        icon = "square",
        transport = "streamable-http",
        url = "https://mcp.squareup.com/mcp",
        auth_type = "oauth",
        supported_auth = { "oauth", "bearer" },
        docs_url = "https://developer.squareup.com/docs/mcp",
        recommended = false,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },
    {
        id = "hubspot",
        name = "HubSpot",
        description = "CRM contacts, companies, deals, tickets, and sales engagement.",
        category = "commerce",
        tags = { "crm", "contacts", "deals", "sales" },
        icon = "hubspot",
        transport = "streamable-http",
        url = "https://mcp.hubspot.com",
        auth_type = "oauth",
        supported_auth = { "oauth" },
        docs_url = "https://developers.hubspot.com/",
        recommended = false,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },
    {
        id = "intercom",
        name = "Intercom",
        description = "Conversations, tickets, contacts, and help-center search.",
        category = "commerce",
        tags = { "support", "tickets", "conversations", "crm" },
        icon = "intercom",
        transport = "streamable-http",
        url = "https://mcp.intercom.com/mcp",
        regions = {
            { id = "us", label = "US", url = "https://mcp.intercom.com/mcp" },
            { id = "eu", label = "EU", url = "https://mcp.eu.intercom.com/mcp" },
        },
        auth_type = "oauth",
        supported_auth = { "oauth" },
        docs_url = "https://developers.intercom.com/",
        recommended = false,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },

    -- Web & Search
    {
        id = "webflow",
        name = "Webflow",
        description = "Sites, pages, CMS collections, assets, and publishing workflows.",
        category = "web",
        tags = { "cms", "sites", "publishing", "design" },
        icon = "webflow",
        transport = "streamable-http",
        url = "https://mcp.webflow.com/mcp",
        regions = {
            { id = "us", label = "Global / US", url = "https://mcp.webflow.com/mcp" },
            { id = "eu", label = "EU", url = "https://mcp.eu.webflow.com/mcp" },
        },
        auth_type = "oauth",
        supported_auth = { "oauth" },
        docs_url = "https://developers.webflow.com/data/docs/ai-tools",
        recommended = false,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },
    {
        id = "exa",
        name = "Exa",
        description = "Semantic web search, content extraction, and research answers.",
        category = "web",
        tags = { "search", "web", "research" },
        icon = "exa",
        transport = "streamable-http",
        url = "https://mcp.exa.ai/mcp",
        auth_type = "none",
        supported_auth = { "none", "bearer" },
        docs_url = "https://docs.exa.ai/reference/exa-mcp",
        recommended = false,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },
    {
        id = "firecrawl",
        name = "Firecrawl",
        description = "Scrape, crawl, map, and extract structured markdown from web pages.",
        category = "web",
        tags = { "scraping", "crawling", "web", "markdown" },
        icon = "firecrawl",
        transport = "streamable-http",
        url = "https://mcp.firecrawl.dev/mcp",
        auth_type = "oauth",
        supported_auth = { "oauth", "bearer" },
        docs_url = "https://docs.firecrawl.dev/mcp-server",
        recommended = false,
        verified = true,
        protocol_version = M.DEFAULT_PROTOCOL_VERSION,
    },
}

local BY_ID = {}
for _, server in ipairs(M.SERVERS) do
    BY_ID[server.id] = server
end

local function trim(value: any): string
    if type(value) ~= "string" then return "" end
    return (value:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function copy_array(arr: any): { any }
    local out: { any } = {}
    if type(arr) == "table" then
        for _, v in ipairs(arr) do out[#out + 1] = v end
    end
    return out
end

local function clone_server(entry: any): any
    local out: any = {
        id = entry.id,
        name = entry.name,
        description = entry.description,
        category = entry.category,
        tags = copy_array(entry.tags),
        icon = entry.icon,
        transport = entry.transport,
        url = entry.url,
        oauth_url = entry.oauth_url,
        auth_type = entry.auth_type,
        supported_auth = copy_array(entry.supported_auth),
        header_name = entry.header_name,
        docs_url = entry.docs_url,
        recommended = entry.recommended == true,
        verified = entry.verified == true,
        protocol_version = entry.protocol_version or M.DEFAULT_PROTOCOL_VERSION,
    }
    if type(entry.regions) == "table" then
        local regions = {}
        for _, r in ipairs(entry.regions) do
            regions[#regions + 1] = { id = r.id, label = r.label, url = r.url }
        end
        out.regions = regions
    end
    return out
end

local function is_https_url(value: any): boolean
    if type(value) ~= "string" or value == "" then return false end
    if value:find("%s") then return false end
    return value:match("^https://[^/%s]+") ~= nil
end

function M.validate_entry(entry: any): (boolean, string?)
    if type(entry) ~= "table" then return false, "entry must be a table" end
    if type(entry.id) ~= "string" or not entry.id:match("^[a-z0-9][a-z0-9%-]*$") then
        return false, "invalid id: " .. tostring(entry.id)
    end
    if trim(entry.name) == "" then return false, entry.id .. ": name is required" end
    if trim(entry.description) == "" then return false, entry.id .. ": description is required" end
    if not CATEGORY_SET[entry.category] then return false, entry.id .. ": unknown category " .. tostring(entry.category) end
    if type(entry.tags) ~= "table" or #entry.tags == 0 then return false, entry.id .. ": tags must be non-empty" end
    for _, tag in ipairs(entry.tags) do
        if type(tag) ~= "string" or not tag:match("^[a-z0-9][a-z0-9%-]*$") then
            return false, entry.id .. ": invalid tag " .. tostring(tag)
        end
    end
    if entry.transport ~= "streamable-http" then return false, entry.id .. ": transport must be streamable-http" end
    if not is_https_url(entry.url) then return false, entry.id .. ": url must be https" end
    if entry.oauth_url ~= nil and not is_https_url(entry.oauth_url) then
        return false, entry.id .. ": oauth_url must be https"
    end
    if not VALID_AUTH[entry.auth_type] then return false, entry.id .. ": invalid auth_type" end
    if type(entry.supported_auth) ~= "table" or #entry.supported_auth == 0 then
        return false, entry.id .. ": supported_auth must be non-empty"
    end
    local auth_ok = false
    for _, a in ipairs(entry.supported_auth) do
        if not VALID_AUTH[a] then return false, entry.id .. ": invalid supported_auth entry " .. tostring(a) end
        if a == entry.auth_type then auth_ok = true end
    end
    if not auth_ok then return false, entry.id .. ": auth_type must appear in supported_auth" end
    if entry.auth_type == "header" and trim(entry.header_name) == "" then
        return false, entry.id .. ": header_name required for header auth_type"
    end
    if not is_https_url(entry.docs_url) then return false, entry.id .. ": docs_url must be https" end
    if entry.regions ~= nil then
        if type(entry.regions) ~= "table" or #entry.regions == 0 then
            return false, entry.id .. ": regions must be non-empty when present"
        end
        local seen_regions = {}
        for _, r in ipairs(entry.regions) do
            if type(r) ~= "table" or type(r.id) ~= "string" or trim(r.id) == "" or seen_regions[r.id] then
                return false, entry.id .. ": invalid or duplicate region"
            end
            if trim(r.label) == "" or not is_https_url(r.url) then
                return false, entry.id .. ": region " .. tostring(r.id) .. " needs label and https url"
            end
            seen_regions[r.id] = true
        end
    end
    return true, nil
end

function M.validate_all(): (boolean, string?)
    local seen = {}
    for _, entry in ipairs(M.SERVERS) do
        local ok, err = M.validate_entry(entry)
        if not ok then return false, err end
        if seen[entry.id] then return false, "duplicate server id: " .. entry.id end
        seen[entry.id] = true
    end
    return true, nil
end

local function has_tag(entry: any, wanted: string): boolean
    for _, tag in ipairs(entry.tags or {}) do
        if tag:lower() == wanted then return true end
    end
    return false
end

local function has_auth(entry: any, wanted: string): boolean
    if entry.auth_type == wanted then return true end
    for _, a in ipairs(entry.supported_auth or {}) do
        if a == wanted then return true end
    end
    return false
end

local function matches_query(entry: any, q: string): boolean
    if entry.id:lower():find(q, 1, true) then return true end
    if entry.name:lower():find(q, 1, true) then return true end
    if entry.description:lower():find(q, 1, true) then return true end
    if entry.category:lower():find(q, 1, true) then return true end
    for _, tag in ipairs(entry.tags or {}) do
        if tag:lower():find(q, 1, true) then return true end
    end
    return false
end

function M.list(filter: any?): any
    filter = type(filter) == "table" and filter or {}
    local q = trim(filter.q):lower()
    local category = trim(filter.category):lower()
    local tag = trim(filter.tag):lower()
    local auth_type = trim(filter.auth_type):lower()
    local rec = filter.recommended == true or filter.recommended == "true" or filter.recommended == "1"

    local servers = {}
    for _, entry in ipairs(M.SERVERS) do
        local keep = true
        if category ~= "" and category ~= "all" then
            if category == "recommended" then
                keep = entry.recommended == true
            else
                keep = entry.category == category
            end
        end
        if keep and rec and entry.recommended ~= true then keep = false end
        if keep and tag ~= "" and not has_tag(entry, tag) then keep = false end
        if keep and auth_type ~= "" and not has_auth(entry, auth_type) then keep = false end
        if keep and q ~= "" and not matches_query(entry, q) then keep = false end
        if keep then servers[#servers + 1] = clone_server(entry) end
    end

    local categories = {}
    for _, c in ipairs(M.CATEGORIES) do
        categories[#categories + 1] = { id = c.id, label = c.label }
    end
    return {
        servers = servers,
        categories = categories,
        total = #servers,
    }
end

function M.get(id: any): any?
    if type(id) ~= "string" then return nil end
    local entry = BY_ID[trim(id):lower()]
    if not entry then return nil end
    return clone_server(entry)
end

-- Resolves the endpoint URL strictly from the curated entry (plus an allowlisted
-- region id and optional oauth_url override). Never accepts arbitrary URLs.
function M.resolve_endpoint(entry: any, opts: any?): (string?, error?)
    opts = type(opts) == "table" and opts or {}
    local region = trim(opts.region):lower()
    if region ~= "" then
        if type(entry.regions) ~= "table" then
            return nil, errors.new({ kind = errors.INVALID, message = entry.name .. " does not support region selection" })
        end
        for _, r in ipairs(entry.regions) do
            if r.id == region then return r.url, nil end
        end
        return nil, errors.new({ kind = errors.INVALID, message = "Unknown region '" .. region .. "' for " .. entry.name })
    end
    local auth_type = trim(opts.auth_type):lower()
    if auth_type == "oauth" and type(entry.oauth_url) == "string" and entry.oauth_url ~= "" then
        return entry.oauth_url, nil
    end
    return entry.url, nil
end

function M.build_connection_config(id: any, opts: any?): (any?, error?)
    local entry = M.get(id)
    if not entry then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Unknown catalog server: " .. tostring(id) })
    end
    opts = type(opts) == "table" and opts or {}
    local auth_type = trim(opts.auth_type):lower()
    if auth_type == "" then auth_type = entry.auth_type end
    if not has_auth(entry, auth_type) then
        return nil, errors.new({
            kind = errors.INVALID,
            message = entry.name .. " does not support authentication method '" .. auth_type .. "'",
        })
    end
    local endpoint_url, url_err = M.resolve_endpoint(entry, { region = opts.region, auth_type = auth_type })
    if url_err or not endpoint_url then return nil, url_err end

    local bearer_token = trim(opts.bearer_token)
    local header_name = trim(opts.header_name) ~= "" and trim(opts.header_name) or trim(entry.header_name)
    local header_value = trim(opts.header_value)
    if auth_type == "bearer" and bearer_token == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "bearer_token is required for " .. entry.name })
    end
    if auth_type == "header" and (header_name == "" or header_value == "") then
        return nil, errors.new({ kind = errors.INVALID, message = "API key header_name and header_value are required for " .. entry.name })
    end

    local conn_name = trim(opts.name)
    if conn_name == "" then conn_name = entry.name end

    return {
        catalog_id = entry.id,
        name = conn_name,
        description = entry.description,
        auth_type = auth_type,
        endpoint_url = endpoint_url,
        protocol_version = entry.protocol_version or M.DEFAULT_PROTOCOL_VERSION,
        bearer_token = auth_type == "bearer" and bearer_token or "",
        header_name = auth_type == "header" and header_name or "",
        header_value = auth_type == "header" and header_value or "",
    }, nil
end

return M
