-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local driver = require("driver")
return {
    describe = function(req) return driver.describe(req) end,
    list_folders = function(req) return driver.list_folders(req) end,
    search = function(req) return driver.search(req) end,
    get_messages = function(req) return driver.get_messages(req) end,
    get_thread = function(req) return driver.get_thread(req) end,
    get_attachment = function(req) return driver.get_attachment(req) end,
    changes = function(req) return driver.changes(req) end,
}
