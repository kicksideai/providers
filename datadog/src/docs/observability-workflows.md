<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Datadog Observability Workflows and Monitor Triage

Pair `kickside/datadog` with `kickside/sentry`, `kickside/pagerduty`, `kickside/proxmox`, and `kickside/slack` to automate alert triage, deployment correlation, and maintenance windows.

## Pullable Automation Sources

### Complete Monitor Inventory (`kickside.datadog.source:datadog_monitors`)

Use `datadog_monitors` to mirror Datadog monitor inventory and state changes into KickSide Dashboards or incident boards.

- Runs complete enumeration passes (`coverage.mode = "complete"`) with stable `pass_key`, `scope_key`, and `reconcile.pull_keys` (`pull_monitors_keys`) so deleted monitors reconcile cleanly.
- Preserves exact 64-bit monitor IDs and filters automatically by the connection's `allowed_tags`.
- Accepts optional `group_states` (for example `alert,warn`), `name`, `tags`, and `monitor_tags` filters. The reconcile key listing ignores these filters, so a monitor that stops matching is not deleted.

### Rolling Event Stream (`kickside.datadog.source:datadog_events`)

Use `datadog_events` to stream deploys, alert transitions, and infrastructure events into KickSide automations.

- Runs as a rolling delta stream (`coverage.mode = "delta"`) without reconciliation keys.
- Validates `backfill_since` strictly as RFC3339 (for example `2026-01-01T00:00:00Z`) and walks forward in bounded 7-day chunks up to the current time.
- Applies a 120-second overlap lookback window on incremental polls so late-ingested Datadog events are never dropped, with fixed-width UTC `source_version` for idempotent deduplication.

## Composite Monitor Triage Block (`kickside.datadog.block:block.triage_monitor`)

Wire `block.triage_monitor` into an incident triage workflow whenever a monitor fires or transitions state:

1. Pass `input.monitor_id` (and optional `lookback_minutes`, default `60`).
2. The block fetches the monitor via `service.get_monitor` and recent related events via `service.list_events`.
3. Output routes deterministically to one of five ports:
   - **`alert`:** Monitor is in `Alert` (`recommended_action = "page_and_investigate"`). Route to PagerDuty escalation, Slack incident channel, or Sentry release correlation.
   - **`warn`:** Monitor is in `Warn` (`recommended_action = "investigate"`). Route to team Slack channel or create a Work ticket.
   - **`no_data`:** Monitor is in `No Data` (`recommended_action = "check_telemetry"`). Route to agent/collector health checks (for example Proxmox or Kubernetes node checks).
   - **`ok`:** Monitor has recovered (`recommended_action = "no_action"`). Update existing incident thread with recovery summary.
   - **`failed`:** Upstream error occurred (4xx client/auth/not-found errors fail non-retryably; 429/5xx remain retryable).

## On-Call Agent Capabilities

- Assign **`datadog_reader`** (`preset.reader`) to investigation and root-cause analysis agents that correlate Datadog metrics, logs, SLO burn, and Sentry exceptions without write authority.
- Assign **`datadog_responder`** (`preset.responder`) to on-call responder agents that may propose human-approved monitor mutes/unmutes and incident timeline events.
- Assign **`datadog_operator`** (`preset.operator`) to SRE automation agents managing scheduled maintenance downtimes alongside full responder capabilities.
