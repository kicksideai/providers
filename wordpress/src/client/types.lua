-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local M = {}

M.PROVIDER = "wordpress"
M.API_PATH = "/wp-json/wp/v2"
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

type Result = {
    success: boolean,
    data: any?,
    error: string?,
    upstream_code: string?,
    status_code: integer?,
    headers: { [string]: any }?,
    error_kind: string?,
    retry_after_ms: integer?,
}

type Conn = {
    component_id: string,
    mode: string,
    site_url: string,
    username: string,
    application_password: string,
}

M.Result = Result
M.Conn = Conn

return M
