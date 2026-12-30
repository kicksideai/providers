<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/datadog

Connect Datadog monitoring, metrics, logs, events, downtimes, SLOs, dashboards, and incidents to KickSide via the official Datadog REST API v1 and v2 across US1, US3, US5, EU1, AP1, and US1-FED sites.

## What this module provides

- **Connection (`kickside.datadog.connection:connection`)** — Credential-backed Observability connection supporting `read_only` (default) and `read_write` modes, strict site allowlist (`datadoghq.com`, `us3.datadoghq.com`, `us5.datadoghq.com`, `datadoghq.eu`, `ap1.datadoghq.com`, `ap2.datadoghq.com`, `uk1.datadoghq.com`, `ddog-gov.com`, `us2.ddog-gov.com`), optional `allowed_tags` scoping, encrypted `api_key` and `app_key`, two-step `test_connection` (`GET /api/v1/validate` + `GET /api/v1/monitor?page_size=1`), and lossless paginated resource discovery across monitors, dashboards, and SLOs.
- **Typed Client Contract (`kickside.datadog:client`)** — 9 read operations (`list_monitors`, `get_monitor`, `query_metrics`, `search_logs`, `list_events`, `list_downtimes`, `list_slos`, `list_dashboards`, `list_incidents`) and 5 write operations (`mute_monitor`, `unmute_monitor`, `create_downtime`, `cancel_downtime`, `create_event`).
- **Agent Traits & MCP Presets (`kickside.datadog.traits`)** — `datadog_reader`, `datadog_responder`, and `datadog_operator` traits plus `preset.reader`, `preset.responder`, and `preset.operator` MCP presets, with `approval.required: true` and `approve_all: true` on every mutating tool.
- **Automation Sources (`kickside.datadog.source`)** — `kickside.data:pullable` sources and `kickside.automation.port` entries for `datadog_monitors` (complete inventory with reconciliation) and `datadog_events` (rolling delta stream with overlap lookback).
- **Workflow Block (`kickside.datadog.block:block.triage_monitor`)** — Composite `kickside.block/v1` block that fetches monitor details and recent related events, then routes to `alert`, `warn`, `no_data`, `ok`, or `failed` ports.
- **Documentation (`kickside.datadog.docs`)** — Embedded `wippy.documentation.page` guides for setup, safety guardrails, and observability workflows.

## Registry namespaces

- `kickside.datadog` — `ns.definition`, dependencies, `endpoint_api` requirement, and `kickside.datadog:client` contract.
- `kickside.datadog.client` — `url_guard`, `api`, and `service`.
- `kickside.datadog.connection` — `connection` contract binding, pure read-model `lifecycle`, and live handlers.
- `kickside.datadog.traits` — 14 tools, 3 agent traits, and 3 MCP presets.
- `kickside.datadog.source` — `datadog_monitors` and `datadog_events` pullable sources and ports.
- `kickside.datadog.block` — `block.triage_monitor` composite monitor triage block.
- `kickside.datadog.docs` — Embedded operational guides.
- `kickside.datadog.security` — Exact-ID `module_access`, `module_runtime`, split `reader_tools` / `responder_tools` / `operator_tools` (`intent: tool_access`), `provider_http_egress_policy`, `secret_context_dispatch`, `secret_context_read`, `deny_private_http`, `deny_plain_http`, and `deny_metadata_http`.
