-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local write_access = require("write_access")
local transport = require("transport")
local repository = require("repository")

return {run = write_access.probe({{transport, {"request"}}}, {read = repository.read, write = repository.write})}
