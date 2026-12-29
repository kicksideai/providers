<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/pagerduty

PagerDuty incident response and on-call management provider for KickSide targeting the official **PagerDuty REST API v2** (`https://api.pagerduty.com` and EU `https://api.eu.pagerduty.com`) and **PagerDuty Webhooks v3** (`X-PagerDuty-Signature`).

This module installs independently into a [KickSide](https://kickside.ai) host and pairs seamlessly with `kickside/sentry`, `kickside/datadog`, `kickside/proxmox`, and `kickside/slack`:

- **Typed Service Contract (`kickside.pagerduty:client`)** — 8 read operations, 6 write operations (gated by `ACCESS.WRITE`, `access_mode == "read_write"`, `allowed_service_ids`, and a valid `From:` user email), and constant-time HMAC-SHA256 `verify_webhook_signature` supporting multi-key Webhooks v3 rotation without ever exposing raw API tokens or webhook secrets.
- **Agent Capabilities & MCP Presets** — `pagerduty_reader`, `pagerduty_responder`, and `pagerduty_operator` traits plus `preset.reader`, `preset.responder`, and `preset.operator` MCP presets.
- **Pullable Automation Sources (`kickside.data:pullable`)** — `pagerduty_incidents` (delta incident stream with strict RFC3339 `backfill_since` and `allowed_service_ids` enforcement) and `pagerduty_oncalls` (complete active on-call shift inventory).
- **Composable Workflow Block (`kickside.block/v1`)** — `block.escalate_or_triage_incident` fetches an incident with notes/log summary and active on-call responders for its escalation policy, routing cleanly to `high_urgency`, `low_urgency`, `resolved`, or `failed` ports.
- **Embedded Documentation** — `wippy.documentation.page` guides for setup, safety model, and incident response workflows.

## Quick start

1. Create a PagerDuty REST API v2 key (**Integrations → API Access Keys** for an account-level key, or **My Profile → User Settings → Create API User Token** for a user-level key). Use a **Read-Only** key when connecting in `read_only` mode.
2. In **Connections → PagerDuty**, configure:
   - **API token** (`api_token`): Stored encrypted in private component context (`Authorization: Token token=<api_token>`); never returned to callers.
   - **Default From email** (`from_email`): Optional PagerDuty user email sent in the `From:` header required by PagerDuty REST API v2 write endpoints (can also be supplied per write call).
   - **Service region** (`region`): `us` (`https://api.pagerduty.com`, default) or `eu` (`https://api.eu.pagerduty.com`).
   - **Access mode** (`access_mode`): `read_only` (default, recommended) or `read_write` (permits approval-gated incident trigger, acknowledge, resolve, reassign, note, and maintenance window mutations).
   - **Allowed service IDs** (`allowed_service_ids`): Optional comma-separated list of PagerDuty service IDs restricting all incident, service, and maintenance reads and writes.
   - **Advanced**:
     - `webhook_secret`: Optional PagerDuty Webhooks v3 signing secret for `X-PagerDuty-Signature: v1=<hex>` verification.
     - `timeout_seconds`: HTTP request timeout in seconds (`5`–`120`, default `15`).

## Agent capabilities and MCP presets

- **PagerDuty Reader (`pagerduty_reader` / `preset.reader`)**: `pagerduty_list_incidents`, `pagerduty_get_incident`, `pagerduty_list_incident_notes`, `pagerduty_list_oncalls`, `pagerduty_list_services`, `pagerduty_list_escalation_policies`, `pagerduty_list_schedules`, `pagerduty_list_users` (`state.read`, read-only).
- **PagerDuty Responder (`pagerduty_responder` / `preset.responder`)**: All 8 read tools plus `pagerduty_acknowledge_incident`, `pagerduty_add_incident_note`, and `pagerduty_reassign_incident` (`state.read`, `state.write`; `approval.required: true` on all writes; `confirm: true` on reassign).
- **PagerDuty Operator (`pagerduty_operator` / `preset.operator`)**: All 8 read tools plus all 6 write tools (`pagerduty_trigger_incident`, `pagerduty_acknowledge_incident`, `pagerduty_resolve_incident`, `pagerduty_reassign_incident`, `pagerduty_add_incident_note`, `pagerduty_create_maintenance_window`; `approval.required: true` on all writes; `confirm: true` on resolve, reassign, and maintenance windows).

## Security guarantees

- **Strict HTTPS:443 origin pinning:** Outbound HTTP functions enforce `provider_http_egress_policy` (`https://api.(eu.)?pagerduty.com(:443)?/...`), `deny_private_http`, `deny_plain_http`, and `deny_metadata_http`, and `url_guard` blocks metadata hosts, non-canonical IPv4, RFC 4291 IPv6 private/mapped ranges, redirects, and path traversal.
- **Token & 5xx redaction:** API tokens (`Token token=...`), Bearer headers, webhook secrets, and raw 5xx upstream response bodies are redacted before returning errors.
- **Least-privilege exact-ID policies:** `module_access`, `module_runtime`, `reader_tools`, `responder_tools`, and `operator_tools` enumerate every entry ID explicitly with zero `*` wildcards and zero tool shadowing.
- **Service allowlist & read-only default:** Connections default to `read_only`; writes require `ACCESS.WRITE`, `access_mode == "read_write"`, human approval, a valid `From:` email, and pass `allowed_service_ids` enforcement before mutating PagerDuty.

## Development

```sh
make -C pagerduty lockrefresh
make -C pagerduty lint test
make -C pagerduty test-pg
```

See [src/README.md](src/README.md) for registry namespaces, contracts, automation ports, and workflow blocks.
