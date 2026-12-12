-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local mail = require("mail")

local function run()
    local sharing = assert(mail.library_sharing())
    assert(sharing:share({
        subject = {subject_id = "app:mail_editors", subject_type = "group"},
        access_mask = 3,
    }))
    return {status = "success"}
end

return {run = run}
