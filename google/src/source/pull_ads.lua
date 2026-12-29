-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local implementation = require("implementation")

return {
    campaigns = implementation.pull_campaigns,
    campaigns_keys = implementation.pull_campaigns_keys,
    campaign_daily_metrics = implementation.pull_campaign_daily_metrics,
    ad_groups = implementation.pull_ad_groups,
    ad_groups_keys = implementation.pull_ad_groups_keys,
}
