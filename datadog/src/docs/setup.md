<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Datadog Setup, Sites, and Application Key Scopes

Connect your Datadog organization to KickSide using an organization API key (`DD-API-KEY`) and a scoped Application key (`DD-APPLICATION-KEY`). Both keys are stored encrypted inside the connection component's private runtime context (`read_access: admin`) and are never returned to callers or logs.

## Supported Datadog Sites

Select the exact Datadog SaaS site hosting your organization. The connector derives the API origin strictly as `https://api.<site>` and refuses all other hosts.

- **US1 (`datadoghq.com`, default):** `https://api.datadoghq.com`
- **US3 (`us3.datadoghq.com`):** `https://api.us3.datadoghq.com`
- **US5 (`us5.datadoghq.com`):** `https://api.us5.datadoghq.com`
- **EU1 (`datadoghq.eu`):** `https://api.datadoghq.eu`
- **AP1 (`ap1.datadoghq.com`):** `https://api.ap1.datadoghq.com`
- **US1-FED (`ddog-gov.com`):** `https://api.ddog-gov.com`
- **AP2 (`ap2.datadoghq.com`):** `https://api.ap2.datadoghq.com`
- **UK1 (`uk1.datadoghq.com`):** `https://api.uk1.datadoghq.com`
- **US2-FED (`us2.ddog-gov.com`):** `https://api.us2.ddog-gov.com`

## Recommended Least-Privilege Application Key Scopes

Create a dedicated service account Application Key in **Datadog -> Organization Settings -> Application Keys** and assign only the scopes needed for your connection's access mode.

### Read-Only Mode (`access_mode: read_only`, default)

- `monitors_read` — Required for `DatadogListMonitors`, `DatadogGetMonitor`, `datadog_monitors` source, `block.triage_monitor`, and full `test_connection` verification.
- `timeseries_query` — Required for `DatadogQueryMetrics`.
- `logs_read_data` — Required for `DatadogSearchLogs`.
- `events_read` — Required for `DatadogListEvents`, `datadog_events` source, and event enrichment inside `block.triage_monitor`.
- `monitors_read` (and `monitors_downtime`) — Required for `DatadogListDowntimes`.
- `slos_read` — Required for `DatadogListSLOs` and SLO history summaries.
- `dashboards_read` — Required for `DatadogListDashboards` and dashboard discovery.
- `incident_read` — Required for `DatadogListIncidents`.

### Read & Write Mode (`access_mode: read_write`)

Grant the read scopes above plus only the write scopes you intend to authorize through human-approved workflows:

- `monitors_write` — Required for `DatadogMuteMonitor` and `DatadogUnmuteMonitor`.
- `monitors_downtime` — Required for `DatadogCreateDowntime` and `DatadogCancelDowntime`.
- `events_write` — Required for `DatadogCreateEvent`.

## Connection Verification (`test_connection`)

Running **Test Connection** performs a two-step check:

1. `GET /api/v1/validate` verifies that `api_key` is active and returns `{ valid: true }`.
2. `GET /api/v1/monitor?page_size=1` verifies that `app_key` authenticates against the selected Datadog site.

Any HTTP 401, generic HTTP 403 (invalid Application key), 5xx, or malformed payload fails closed. If `api_key` is valid and `GET /api/v1/monitor` returns HTTP 403 specifically reporting a missing granular `monitors_read` scope, `test_connection` succeeds with a typed `missing_scope` warning so logs-only or metrics-only keys remain usable.
