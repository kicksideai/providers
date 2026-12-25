-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared typed shapes for kickside/stripe-connection.

local M = {}

type JsonValue = nil | boolean | number | string | { JsonValue } | { [string]: JsonValue }
type JsonObject = { [string]: JsonValue }

type Conn = {
    component_id: string?,
    api_key: string,
    mode: string,
    api_base: string,
    deadline: string?,
}

type Result = {
    success: boolean,
    status_code: integer?,
    data: JsonValue?,
    error: string?,
    error_code: string?,
    retryable: boolean?,
    request_id: string?,
}

M.JsonValue = JsonValue
M.JsonObject = JsonObject
M.Conn = Conn
M.Result = Result

return M
