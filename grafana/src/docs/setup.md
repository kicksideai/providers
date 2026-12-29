<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Grafana Connector Setup and Configuration

The `kickside/grafana` provider connects KickSide to Grafana Cloud or self-hosted HTTPS Grafana instances (HTTP API v11/v12) using Grafana Service Account Tokens.

## Prerequisites

- A Grafana v11 or v12 instance reachable over public HTTPS port 443 (for example `https://myorg.grafana.net` or `https://grafana.example.com/grafana`).
- A Grafana Service Account with a generated Service Account Token (`glsa_...`).
- Recommended Grafana RBAC roles for the Service Account:
  - **Viewer** for read-only incident investigation (`grafana_reader`, dashboards, datasources, PromQL queries, Unified Alerting rules, active alerts, silences, and annotations).
  - **Editor** (or fine-grained RBAC permissions for `annotations:create` and `alert.silences:write`) when enabling `read_write` mode for approval-gated annotations, silences, and the writable annotation sink.

## Creating a Grafana Service Account Token

1. Open Grafana and navigate to **Administration** -> **Users and access** -> **Service accounts**.
2. Create a new service account (for example `kickside-observability`) with the minimum role required (**Viewer** or **Editor**).
3. Click **Add service account token**, set an expiration window according to your credential rotation policy, and copy the `glsa_...` token.

## Connection Fields

When creating a Grafana connection (`kickside.grafana.connection:connection`), configure:

- **Grafana Base URL (`base_url`, required):** Public `https://` origin on port 443 (optional clean subpath such as `/grafana` is supported). Plain `http://`, IP literals, loopback/private/CGNAT/IMDS hosts, embedded credentials, query strings, and path traversal are rejected.
- **Service Account Token (`service_account_token`, required, encrypted):** Stored in admin-protected encrypted `private_context`. Sent as `Authorization: Bearer <token>`.
- **Organization ID (`org_id`, optional):** Positive integer sent as `X-Grafana-Org-Id` for multi-organization Grafana deployments.
- **Access mode (`access_mode`, default `read_only`):** Set to `read_only` for inspection and sync, or `read_write` to enable approval-gated annotation and silence writes and the writable annotation sink.
- **Allowed Datasource UIDs (`allowed_datasource_uids`, optional):** Comma-separated list of permitted Grafana datasource UIDs (intersected with workspace allowlists).
- **Allowed Folder UIDs (`allowed_folder_uids`, optional):** Comma-separated list of permitted Grafana folder UIDs enforced on dashboard reads, alert rule listing (`list_alert_rules`), annotation reads (`list_annotations` and `pull_annotations`), and dashboard-scoped annotation writes (intersected with workspace allowlists). When `allowed_folder_uids` is configured, `list_alert_rules` strictly filters by `folderUid` and omits any rule group without a verifiable allowed `folderUid` (never falling back to colliding folder titles), `list_annotations` and `pull_annotations` require an explicit `dashboard_uid` inside an allowed folder (unscoped/global annotation reads fail closed with `PERMISSION_DENIED`), and global `create_annotation` calls without `dashboard_uid` create global annotations outside any dashboard folder.
- **Max PromQL query range (`max_query_range_seconds`, default `86400`):** Integer between `60` and `2592000` (30 days) bounding `query_prometheus` windows.
- **Max silence duration (`max_silence_duration_seconds`, default `86400`):** Integer between `60` and `604800` (7 days) bounding `create_silence` duration.
- **Webhook Secret (`webhook_secret`, optional, encrypted):** Shared secret used by zero-egress `verify_webhook_request` for constant-time Bearer or HMAC-SHA256 Alerting webhook verification.
- **Request timeout (`timeout_seconds`, default `15`):** Strict integer between `5` and `120` seconds.

## Workspace Guardrails

Workspace administrators can configure global defaults under **Settings -> Integrations -> Grafana** (`kickside.grafana.settings`):

- `access_mode`: Workspace `read_only` acts as a global kill-switch across all connections; connections may tighten `read_write` down to `read_only`.
- `allowed_datasource_uids` and `allowed_folder_uids`: Intersected with per-connection allowlists so individual connections can only tighten scope.
- `max_query_range_seconds` and `max_silence_duration_seconds`: Enforced via `min(workspace, connection)` so individual connections cannot raise caps above workspace limits.
- `timeout_seconds`: Default HTTP request timeout (`5`–`120` seconds).
- `webhook_secret` (`read_access: admin`): Optional workspace-wide webhook verification fallback readable only by zero-egress `verify_webhook_request`.

## Agent Traits and MCP Presets

- **Grafana Reader (`grafana_reader` / `preset.reader`):** 8 read-only tools (`GrafanaListDashboards`, `GrafanaGetDashboard`, `GrafanaListDatasources`, `GrafanaQueryPrometheus`, `GrafanaListAlerts`, `GrafanaListAlertRules`, `GrafanaListAnnotations`, `GrafanaListSilences`).
- **Grafana Responder (`grafana_responder` / `preset.responder`):** All 8 read tools plus approval-gated `GrafanaCreateAnnotation` and `GrafanaCreateSilence`.
- **Grafana Operator (`grafana_operator` / `preset.operator`):** All 8 read tools plus all 3 approval-gated write tools including `GrafanaExpireSilence`.
