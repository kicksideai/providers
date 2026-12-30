<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/datadog

Datadog observability connection provider for KickSide targeting the official **Datadog REST API v1 and v2** across all supported Datadog SaaS sites (`datadoghq.com`, `us3.datadoghq.com`, `us5.datadoghq.com`, `datadoghq.eu`, `ap1.datadoghq.com`, `ap2.datadoghq.com`, `uk1.datadoghq.com`, `ddog-gov.com`, and `us2.ddog-gov.com`).

This module installs independently into a [KickSide](https://kickside.ai) host and provides:

- **Typed Service Contract (`kickside.datadog:client`)** — 9 read operations (`list_monitors`, `get_monitor`, `query_metrics`, `search_logs`, `list_events`, `list_downtimes`, `list_slos`, `list_dashboards`, `list_incidents`) and 5 write operations (`mute_monitor`, `unmute_monitor`, `create_downtime`, `cancel_downtime`, `create_event`) gated by `ACCESS.WRITE`, `access_mode == "read_write"`, and optional `allowed_tags` scoping without exposing raw `DD-API-KEY` or `DD-APPLICATION-KEY` credentials.
- **Agent Capabilities & MCP Presets** — `datadog_reader`, `datadog_responder`, and `datadog_operator` traits plus `preset.reader`, `preset.responder`, and `preset.operator` MCP presets.
- **Pullable Automation Sources (`kickside.data:pullable`)** — `datadog_monitors` (complete inventory pass with reconciliation keys) and `datadog_events` (rolling delta stream with strict RFC3339 `backfill_since` and overlap lookback).
- **Composite Triage Workflow Block (`kickside.block/v1`)** — `block.triage_monitor` fetches a monitor and its recent related events, routing cleanly to `alert`, `warn`, `no_data`, `ok`, or `failed` output ports with structured Markdown triage briefs.
- **Embedded Documentation** — `wippy.documentation.page` guides for credential setup, safety guardrails, and observability workflows.

## Quick start

1. In Datadog, create an **API Key** (`Organization Settings -> API Keys`) and a least-privilege **Application Key** (`Organization Settings -> Application Keys`) scoped to the endpoints you need (for example `monitors_read`, `timeseries_query`, `logs_read_data`, `events_read`, `slos_read`, `dashboards_read`, `incident_read`; add `monitors_write`, `monitors_downtime`, and `events_write` only for `read_write` connections).
2. In **Connections -> Datadog**, configure:
   - **Site** (`site`): `datadoghq.com` (US1 default), `us3.datadoghq.com` (US3), `us5.datadoghq.com` (US5), `datadoghq.eu` (EU1), `ap1.datadoghq.com` (AP1), `ap2.datadoghq.com` (AP2), `uk1.datadoghq.com` (UK1), `ddog-gov.com` (US1-FED), or `us2.ddog-gov.com` (US2-FED).
   - **API key** (`api_key`): Stored encrypted in private component context; sent via `DD-API-KEY` and never returned to callers.
   - **Application key** (`app_key`): Stored encrypted in private component context; sent via `DD-APPLICATION-KEY` and never returned to callers.
   - **Access mode** (`access_mode`): `read_only` (default, recommended) or `read_write` (permits approval-gated mute/unmute, downtime scheduling/cancellation, and event creation).
   - **Allowed tags** (`allowed_tags`): Optional comma-separated tag allowlist (for example `env:prod,team:payments`) enforced across monitor, SLO, downtime, log, event, and metric operations.
   - **Request timeout** (`timeout_seconds`): HTTP request timeout in seconds (`5`–`120`, default `"15"`).

## Agent capabilities and MCP presets

- **Datadog Reader** (`datadog_reader` / `preset.reader`, scope `state.read`): `DatadogListMonitors`, `DatadogGetMonitor`, `DatadogQueryMetrics`, `DatadogSearchLogs`, `DatadogListEvents`, `DatadogListDowntimes`, `DatadogListSLOs`, `DatadogListDashboards`, `DatadogListIncidents`.
- **Datadog Responder** (`datadog_responder` / `preset.responder`, scopes `state.read`, `state.write`): All 9 read tools plus approval-gated `DatadogMuteMonitor` (`confirm: true`), `DatadogUnmuteMonitor`, and `DatadogCreateEvent`.
- **Datadog Operator** (`datadog_operator` / `preset.operator`, scopes `state.read`, `state.write`): Full superset of all 9 read tools plus all 5 approval-gated write tools including `DatadogCreateDowntime` (`confirm: true`) and `DatadogCancelDowntime` (`confirm: true`).

## Security guarantees

- **Strict HTTPS:443 site allowlist & egress pinning:** Outbound HTTP entries attach `provider_http_egress_policy`, `deny_private_http`, `deny_plain_http`, and `deny_metadata_http`. `url_guard` permits only `https://api.<site>/api/...` for the 6 official Datadog sites while rejecting redirects, userinfo, fragments, non-canonical IPv4, RFC 4291 private/metadata IPv6, and path traversal.
- **Credential & 5xx redaction:** `DD-API-KEY`, `DD-APPLICATION-KEY`, `api_key`, `app_key`, and upstream 5xx bodies are redacted before returning errors.
- **Exact 64-bit integer ID preservation:** Monitor and event IDs are preserved as exact integer strings (`math.tointeger` -> `tostring`) and serialized via exact unquoted 64-bit JSON integer literals without float64 loss.
- **Least-privilege exact-ID policies:** `module_access`, `module_runtime`, `reader_tools`, `responder_tools`, and `operator_tools` enumerate every entry ID explicitly with zero `*` wildcards and zero tool shadowing.

## Development

```sh
make -C datadog lockrefresh
make -C datadog lint test
make -C datadog test-pg
```

See [src/README.md](src/README.md) for registry namespaces, contracts, automation ports, and workflow blocks.
