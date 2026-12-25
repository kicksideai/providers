-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared typed shapes for kickside/stripe-connection.

export type JsonValue = nil | boolean | number | string | { JsonValue } | { [string]: JsonValue }
export type JsonObject = { [string]: JsonValue }

export type Conn = {
    component_id: string?,
    api_key: string,
    mode: string,
    api_base: string,
    deadline: string?,
}

export type Result = {
    success: boolean,
    status_code: integer?,
    data: JsonValue?,
    error: string?,
    error_code: string?,
    retryable: boolean?,
    request_id: string?,
}

return {}
