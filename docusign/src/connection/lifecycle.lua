-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pure lifecycle handlers (get_status, delete) via kickside.connection:base_connection.
-- Intentionally imports zero service/client/HTTP/secret libraries.

local base = require("base")

local M = {}

M.get_status = base.get_status
M.delete = base.delete

return M
