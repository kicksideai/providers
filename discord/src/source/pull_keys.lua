-- Refuses Data Sync reconcile of Discord channel messages.

local core = require("pull_core")

return { pull_keys = function(): any return core.pull_keys() end }
