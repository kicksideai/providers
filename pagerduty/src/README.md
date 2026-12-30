<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/pagerduty

Connect PagerDuty incident response and on-call schedules to KickSide via the official PagerDuty REST API v2 (`https://api.pagerduty.com` and EU `https://api.eu.pagerduty.com`) and Webhooks v3 HMAC verification.

## What this module provides

- **Connection (`kickside.pagerduty.connection:connection`)** — Credential-backed Operations connection supporting `read_only` (default) and `read_write` modes, optional `allowed_service_ids` scoping, default `from_email`, encrypted `api_token` and `webhook_secret`, `test_connection` (`GET /abilities` compatible with both account-level and user-level tokens), and lossless paginated discovery across services, escalation policies, and schedules.
- **Typed Client Contract (`kickside.pagerduty:client`)** — 8 read operations (`list_incidents`, `get_incident`, `list_incident_notes`, `list_oncalls`, `list_services`, `list_escalation_policies`, `list_schedules`, `list_users`), 6 write operations (`trigger_incident`, `acknowledge_incident`, `resolve_incident`, `reassign_incident`, `add_incident_note`, `create_maintenance_window`), and constant-time Webhooks v3 `verify_webhook_signature`.
- **Agent Traits & MCP Presets (`kickside.pagerduty.traits`)** — `pagerduty_reader`, `pagerduty_responder`, and `pagerduty_operator` traits plus `preset.reader`, `preset.responder`, and `preset.operator` MCP presets, with `approval.required: true` on every mutating tool and `confirm: true` on resolve, reassign, and maintenance windows.
- **Automation Sources (`kickside.pagerduty.source`)** — `kickside.data:pullable` sources and `kickside.automation.port` entries for `pagerduty_incidents` (delta) and `pagerduty_oncalls` (complete snapshot inventory). Neither declares `reconcile.pull_keys`: nothing is deleted at the destination.
- **Workflow Block (`kickside.pagerduty.block:block.escalate_or_triage_incident`)** — Composable `kickside.block/v1` block that fetches an incident and active on-call responders for its escalation policy, routing to `high_urgency`, `low_urgency`, `resolved`, or `failed` ports.
- **Documentation (`kickside.pagerduty.docs`)** — Embedded `wippy.documentation.page` guides for setup, safety model, and incident workflows.

## Registry namespaces

- `kickside.pagerduty` — `ns.definition`, dependencies, `endpoint_api` requirement, and `kickside.pagerduty:client` contract.
- `kickside.pagerduty.client` — `url_guard`, `webhook`, `api`, and `service`.
- `kickside.pagerduty.connection` — `connection` contract binding and lifecycle/RPC handlers.
- `kickside.pagerduty.traits` — 14 tools, 3 agent traits, and 3 MCP presets.
- `kickside.pagerduty.source` — `pagerduty_incidents` and `pagerduty_oncalls` pullable sources and automation ports.
- `kickside.pagerduty.block` — `block.escalate_or_triage_incident` workflow block.
- `kickside.pagerduty.docs` — Embedded operational guides.
- `kickside.pagerduty.security` — Exact-ID `module_access`, `module_runtime`, split `reader_tools` / `responder_tools` / `operator_tools` (`intent: tool_access`), `provider_http_egress_policy`, `secret_context_dispatch`, `secret_context_read`, `deny_private_http`, `deny_plain_http`, and `deny_metadata_http`.
