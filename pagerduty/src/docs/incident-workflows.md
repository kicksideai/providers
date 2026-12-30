<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# PagerDuty Incident Response Workflows and Automation

Combine `kickside/pagerduty` with `kickside/sentry`, `kickside/datadog`, `kickside/proxmox`, and `kickside/slack` to build end-to-end automated triage, on-call routing, and incident coordination.

## Pullable Automation Sources

- **`kickside.pagerduty.source:pagerduty_incidents`:** Backfills matching incidents via `GET /incidents?date_range=all` with pinned `started_at` and transitions to incremental delta sync via `GET /log_entries?is_overview=true&include[]=incidents` with pinned `until`, capturing every state transition (including older incidents resolving), and enforcing `allowed_service_ids` and strict RFC3339 `backfill_since`. It declares no `reconcile.pull_keys`: PagerDuty lists at most 10000 incidents.
- **`kickside.pagerduty.source:pagerduty_oncalls`:** Complete snapshot inventory (`coverage.mode = "complete"`) of active on-call shifts across schedules and escalation policies, keeping staffing dashboards and escalation lookup tables synchronized. It declares no `reconcile.pull_keys`: PagerDuty lists on-calls for the current time window only.

## Composable Workflow Block (`block.escalate_or_triage_incident`)

Wire `kickside.pagerduty.block:block.escalate_or_triage_incident` into a workflow triggered by `pagerduty_incidents` or a verified Webhooks v3 event:

1. The block fetches the incident along with recent notes and timeline log entries.
2. When `include_oncalls` is enabled and the incident references an escalation policy, it fetches the earliest active on-call responders for that policy.
3. It routes deterministically to one of four output ports:
   - **`high_urgency`:** Open high-urgency incident (`recommended_action: page_and_coordinate`) — ideal for posting an urgent Slack war-room brief or starting an Inbox Review.
   - **`low_urgency`:** Open low-urgency incident (`recommended_action: triage_in_queue`) — ideal for creating a tracked Work or Linear issue.
   - **`resolved`:** Already resolved incident (`recommended_action: close_or_postmortem`) — ideal for closing linked tickets or generating a postmortem draft.
   - **`failed`:** Upstream 5xx, rate limit, or connectivity failure requiring retry.

## Cross-Connector Incident Recipes

- **Sentry + PagerDuty:** Route critical output from `kickside.sentry.block:block.triage_issue` to an approval-gated `pagerduty_trigger_incident` call using the Sentry issue ID as `incident_key` for native PagerDuty deduplication.
- **PagerDuty + Slack:** Feed `pagerduty_incidents` into `block.escalate_or_triage_incident` and post `output.triage_markdown` (listing active on-call responders and recent notes) into the incident response Slack channel.
- **Planned Maintenance:** Before rolling infrastructure changes on Proxmox or Kubernetes, use `pagerduty_create_maintenance_window` with explicit `confirm: true` and human approval to suppress noisy paging during the maintenance window.
