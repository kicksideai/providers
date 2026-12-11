-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local M = {}

type Identity = {origin: string, operation: string, identity_key: string}
type Request = {
    origin: string,
    operation: string,
    identity_key: string,
    idempotency_key: string,
    stable: boolean?,
}
type Audit = {target: string, before_status: string?, after_status: string?}
type Row = {delivery_key: string, payload_hash: string, result_json: string?}
type Reservation = {key: string, stored: string?}

M.Identity = Identity
M.Request = Request
M.Audit = Audit
M.Row = Row
M.Reservation = Reservation
return M
