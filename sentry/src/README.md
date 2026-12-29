<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/sentry

Connect Sentry error monitoring and release health to KickSide via the official Sentry REST API v0 (`https://sentry.io`, `https://us.sentry.io`, and `https://de.sentry.io`).

## What this module provides

- **Connection (`kickside.sentry.connection:connection`)** — Credential-backed Observability connection supporting `read_only` (default) and `read_write` modes, optional `allowed_projects` scoping, regional Sentry endpoints, encrypted `auth_token` and `webhook_secret`, `test_connection`, and project resource discovery.
- **Typed Client Contract (`kickside.sentry:client`)** — 8 read operations (`get_organization`, `list_projects`, `list_issues`, `get_issue`, `get_latest_event`, `list_releases`, `get_release_health`, `list_alert_rules`), 4 write operations (`update_issue_status`, `assign_issue`, `add_issue_comment`, `create_deploy`), and constant-time HMAC-SHA256 `verify_webhook_signature`.
- **Agent Traits & MCP Presets (`kickside.sentry.traits`)** — `sentry_reader`, `sentry_triage`, and `sentry_operator` traits plus `preset.reader` and `preset.operator` MCP presets, with `approval.required: true` on every mutating tool and `confirm: true` required to resolve or ignore issues.
- **Automation Sources (`kickside.sentry.source`)** — `kickside.data:pullable` sources and `kickside.automation.port` entries for `sentry_issues` and `sentry_releases`.
- **Workflow Block (`kickside.sentry.block:block.triage_issue`)** — Composite `kickside.block/v1` block that fetches issue details, latest event stack frames, and release health, then routes to `critical`, `standard`, `noise`, or `failed` ports.
- **Documentation (`kickside.sentry.docs`)** — Embedded `wippy.documentation.page` guides for Internal Integration token scopes, webhook HMAC setup, and auto-triage recipes.

## Registry namespaces

- `kickside.sentry` — `ns.definition`, dependencies, `endpoint_api` requirement, and `kickside.sentry:client` contract.
- `kickside.sentry.client` — `url_guard`, `api`, `webhook`, and `service`.
- `kickside.sentry.connection` — `connection` contract binding and handlers.
- `kickside.sentry.traits` — 12 tools, 3 agent traits, and 2 MCP presets.
- `kickside.sentry.source` — `sentry_issues` and `sentry_releases` pullable sources and ports.
- `kickside.sentry.block` — `block.triage_issue` composite triage block.
- `kickside.sentry.docs` — Embedded operational guides.
- `kickside.sentry.security` — Exact-ID `module_access`, `module_runtime`, split `reader_tools` / `triage_tools` / `operator_tools` (`intent: tool_access`), `secret_context_dispatch`, `secret_context_read`, `deny_private_http`, `deny_plain_http`, and `deny_metadata_http`.
