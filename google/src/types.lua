-- Shared type surfaces for the Google provider. Reference cross-module via the
-- import alias (e.g. google_types.Result). Google REST payloads are dynamic
-- JSON, so Result.data stays `any`; the Connection handle is the minimal OAuth
-- connection contract surface this provider actually calls.

local M = {}

M.OAUTH_CONTRACT = "kickside.oauth:oauth_connection_contract"
-- The OAuth connection state that asks the person to reconnect the account.
M.NEEDS_REAUTH_STATE = "needs_reauth"
M.CONNECTION_CLASS = "connection"
M.PROVIDER = "google"
M.DEFAULT_TOKEN_TYPE = "Bearer"

-- Uniform envelope returned by every transport and service call. `data` holds
-- the decoded Google response (JSON object/array) or, for raw exports, a
-- { text } table; it is dynamic by nature.
type Result = {
    kind: string?,
    message: string?,
    retryable: boolean?,
    details: any?,
    retry_after_ms: integer?,
    error_kind: string?,
    success: boolean,
    data: any?,
    error: string?,
    status_code: number?,
}

-- The token view returned by the OAuth connection's get_access_token method.
type AccessToken = {
    success: boolean,
    access_token: string?,
    token_type: string?,
    expires_at: number?,
    is_expired: boolean?,
    error: string?,
}

-- An opened kickside.oauth:oauth_connection_contract instance. Wippy's typed
-- colon calls expose methods without an explicit `self` parameter here.
type TokenRequest = { rejected_access_token: string? }

type ConnectionInfo = {
    component_id: string?,
    provider: string?,
    connection_state: string?,
    scopes_granted: string?,
    error: string?,
}
type ReadConnectionInfo = ({ [string]: unknown }) -> (ConnectionInfo?, error?)
type ConnectionWithInfo = { get_info: ReadConnectionInfo }

type Connection = {
    component_id: string?,
    get_access_token: ((TokenRequest?) -> (AccessToken?, any?)),
    get_info: ReadConnectionInfo?,
}

type RequestOptions = {
    deadline: string?,
    max_response_body: number?,
    timeout: string?,
    headers: { [string]: string }?,
    redact_secrets: { string }?,
}

type SearchConsoleArgs = {
    action: string?,
    site_url: string?,
    date_start: string?,
    date_end: string?,
    days: number?,
    dimensions: { string } | string | nil,
    dimension: string?,
    search_type: string?,
    page_contains: string?,
    query_contains: string?,
    country: string?,
    device: string?,
    row_limit: number?,
    start_row: number?,
    sitemap_url: string?,
    inspection_url: string?,
    language_code: string?,
}

type SearchConsoleFilter = { dimension: string, operator: string, expression: string }
type SearchConsoleFilterGroup = { groupType: string, filters: { SearchConsoleFilter } }
type SearchConsoleQuery = {
    startDate: string,
    endDate: string,
    dimensions: { string }?,
    type: string,
    rowLimit: integer,
    startRow: integer?,
    dimensionFilterGroups: { SearchConsoleFilterGroup }?,
}
type SearchConsoleInspection = { siteUrl: string, inspectionUrl: string, languageCode: string? }

type JsonObject = { [string]: unknown }
type SearchConsoleMetrics = { clicks: number?, impressions: number?, ctr: number?, position: number? }
type SearchConsoleAnalyticsRow = { keys: { string }?, clicks: number?, impressions: number?, ctr: number?, position: number? }
type SearchConsoleData = {
    rows: { SearchConsoleAnalyticsRow }?,
    responseAggregationType: string?,
    siteEntry: { { siteUrl: string, permissionLevel: string? } }?,
    sitemap: { JsonObject }?,
    inspectionResult: JsonObject?,
}
type SearchConsoleResponse = {
    success: boolean,
    data: SearchConsoleData?,
    error: string?,
    status_code: number?,
}

type SearchConsoleQueryRow = { [string]: string | number }
type SearchConsoleComparisonRow = {
    page: string?,
    query: string?,
    current: SearchConsoleMetrics?,
    previous: SearchConsoleMetrics?,
    delta_clicks: number?,
    delta_impressions: number?,
    delta_position: number?,
}
type SearchConsolePeriod = {
    clicks: number?,
    impressions: number?,
    ctr: number?,
    position: number?,
    date_start: string,
    date_end: string,
    returned: boolean,
    aggregation_type: string?,
    sample_row_count: integer,
    sample_limit_reached: boolean,
}
type SearchConsoleToolResult = {
    success: boolean,
    error: string?,
    status_code: number?,
    sites: { { site_url: string, permission_level: string? } }?,
    sitemap: JsonObject?,
    sitemaps: { JsonObject }?,
    inspection_result: JsonObject?,
    site_url: string?,
    date_start: string?,
    date_end: string?,
    dimensions: { string }?,
    dimension: string?,
    rows: { SearchConsoleQueryRow } | { SearchConsoleComparisonRow } | nil,
    row_count: integer?,
    row_limit: integer?,
    start_row: integer?,
    next_start_row: integer?,
    aggregation_type: string?,
    current: SearchConsolePeriod?,
    previous: SearchConsolePeriod?,
}

M.RequestOptions = RequestOptions
M.TokenRequest = TokenRequest
M.Connection = Connection
M.ConnectionWithInfo = ConnectionWithInfo
M.Result = Result
M.AccessToken = AccessToken
M.SearchConsoleArgs = SearchConsoleArgs
M.SearchConsoleFilter = SearchConsoleFilter
M.SearchConsoleFilterGroup = SearchConsoleFilterGroup
M.SearchConsoleQuery = SearchConsoleQuery
M.SearchConsoleInspection = SearchConsoleInspection
M.SearchConsoleResponse = SearchConsoleResponse
M.SearchConsoleAnalyticsRow = SearchConsoleAnalyticsRow
M.SearchConsoleMetrics = SearchConsoleMetrics
M.SearchConsoleQueryRow = SearchConsoleQueryRow
M.SearchConsoleComparisonRow = SearchConsoleComparisonRow
M.SearchConsolePeriod = SearchConsolePeriod
M.SearchConsoleToolResult = SearchConsoleToolResult
M.JsonObject = JsonObject

return M
