-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local M = {}

M.PROVIDER = "wordpress"
M.API_PATH = "/wp-json/wp/v2"
M.WC_API_PATH = "/wp-json/wc/v3"
M.MODE_CREDENTIAL = "credential"

-- RATE_LIMIT_BACKOFF_MS is the wait on a 429 without a Retry-After header.
-- WordPress core does not rate limit the REST API; a 429 comes from a host,
-- proxy or security plugin, which documents no default, so one minute is used.
M.RATE_LIMIT_BACKOFF_MS = 60000

-- Result.error_kind values on a failed request.
M.ERROR_TRANSPORT = "transport"
M.ERROR_INVALID_RESPONSE = "invalid_response"
M.ERROR_UNAUTHORIZED = "unauthorized"
M.ERROR_FORBIDDEN = "forbidden"
M.ERROR_NOT_FOUND = "not_found"
M.ERROR_RATE_LIMITED = "rate_limited"
M.ERROR_SERVER = "server_error"
M.ERROR_REQUEST_FAILED = "request_failed"

type Query = {[string]: string | number | boolean}
type Headers = {[string]: string | {string}}
type HttpResponse = {status_code: integer, headers: Headers?, body: string?}
type Upload = {bytes: string, mime: string, filename: string}
type Download = {content: string, content_type: string?}
type Account = {
    id: integer, name: string, slug: string, roles: {string}, capabilities: {[string]: boolean},
    traits: {
        reader: boolean, editor: boolean, publisher: boolean, moderator: boolean, administrator: boolean,
        commerce_reader: boolean, commerce_manager: boolean,
    },
}
type RequestOptions = {headers: {[string]: string}, timeout: string, max_response_body: integer, body: string?}

type Result = {
    success: boolean,
    data: unknown,
    error: string?,
    upstream_code: string?,
    status_code: integer?,
    headers: Headers?,
    error_kind: string?,
    retry_after_ms: integer?,
}

type CredentialContext = {
    site_url: string?,
    username: string?,
    application_password: string?,
    wc_consumer_key: string?,
    wc_consumer_secret: string?,
    wc_access_mode: string?,
}

type Conn = {
    component_id: string,
    mode: string,
    site_url: string,
    username: string,
    application_password: string,
    wc_consumer_key: string?,
    wc_consumer_secret: string?,
    wc_access_mode: string?,
}

type SourceConfig = {
    connection_id: string?, taxonomy: string?, post_type: string?, backfill_since: string?,
    status: string?, role: string?,
}
type Cursor = {scope: string?, page: integer?, size: integer?, last_id: integer?, total: integer?, watermark: string?,
    lower: string?, cutoff: string?, status: string?, filters: boolean?, pass: integer?, digest: string?,
    expected: string?, first: boolean?,
    seen: {[string]: string}?, prev_wm: string?, prev_seen: {[string]: string}?,
    sweep_wm: string?, sweep_seen: {[string]: string}?, active_since: string?}
type PullRequest = {component_id: string?, config: SourceConfig?, limit: integer?, deadline: string?, cursor: Cursor?}
type AttachmentRef = {id: integer?, version: string?, kind: string?, site: string?, selection: string?}
type AttachmentRequest = {component_id: string?, ref: AttachmentRef?, deadline: string?}
type SourceRecord = {id: integer, version: string, bytes: string, title: string, source_url: string, key: string,
    modified: string?, file_url: string?, mime: string?}

type DataError = {
    code: string, message: string, retriable: boolean, scope: string?,
    retry_after_ms: integer?, provider_code: string?, details: {[string]: unknown}?,
}
type WriteResult = {
    success: boolean, result: string?, dest_ref: {[string]: unknown}?, dest_version: string?,
    retry_after_ms: integer?, error: DataError?,
}

type Collection = {
    slug: string, rest_base: string, rest_namespace: string?,
    types: {string}?,
}
M.Cursor = Cursor
M.PullRequest = PullRequest
M.AttachmentRef = AttachmentRef
M.AttachmentRequest = AttachmentRequest
M.SourceRecord = SourceRecord
M.Query = Query
M.Headers = Headers
M.HttpResponse = HttpResponse
M.Upload = Upload
M.Download = Download
M.Account = Account
M.RequestOptions = RequestOptions
M.Collection = Collection
M.DataError = DataError
M.WriteResult = WriteResult
M.Result = Result
M.Conn = Conn
M.CredentialContext = CredentialContext

return M
