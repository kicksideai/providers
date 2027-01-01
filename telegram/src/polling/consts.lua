local M = {}

-- Process registry name: the id of the owning service entry.
M.HUB_NAME = "kickside.telegram.polling:polling.service"

-- The process that polls one connection.
M.WORKER_ID = "kickside.telegram.polling:worker"

return M
