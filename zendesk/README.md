<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/zendesk

Zendesk Support and Help Center connection provider for KickSide targeting the official **Zendesk REST API v2** (`https://<subdomain>.zendesk.com/api/v2`).

This module installs independently into a [KickSide](https://kickside.ai) host and serves AI agents, MCP clients, automation pipelines (including KB10 Help Center ingestion and private internal-note triage), and downstream modules through the typed public contract `kickside.zendesk:client` — callers never read the raw API token.

## Quick start

1. In **Zendesk Admin Center → Apps and integrations → APIs → Zendesk API**, enable **Token access** and create a dedicated API token.
2. In **Connections → Zendesk**, configure:
   - **Subdomain** (`subdomain`): Your Zendesk subdomain (for example `acme` for `https://acme.zendesk.com`). Strictly validated against `^[a-z0-9][a-z0-9-]*$`.
   - **Agent email** (`email`): Email address of the Zendesk agent/admin authenticating via `{email}/token` HTTP Basic Auth.
   - **API token** (`api_token`): Stored encrypted in private component context; never returned to callers.
   - **Access mode** (`access_mode`): `read_only` (default, recommended) or `read_write` (permits approval-gated ticket mutations).
   - **Allow public replies** (`allow_public_replies`): `false` by default — forces private internal notes only unless explicitly opted in.
   - **Allowed group IDs** (`allowed_group_ids`): Optional comma-separated numeric Zendesk group IDs restricting both read and write operations to specific support groups.
   - **Request timeout** (`timeout_seconds`, advanced): HTTP request timeout in seconds (`5`–`120`, default `"15"`).

## Agent capabilities and MCP presets

| Capability / Preset | Tools | Scopes | Approval & Safety |
| --- | --- | --- | --- |
| **Zendesk Reader** (`zendesk_reader` / `preset.reader`) | `ZendeskGetMe`, `ZendeskListTickets`, `ZendeskGetTicket`, `ZendeskListTicketComments`, `ZendeskSearchTickets`, `ZendeskListUsers`, `ZendeskListOrganizations`, `ZendeskListGroups`, `ZendeskListHelpCenterArticles`, `ZendeskGetTicketMetrics` | `state.read` | Read-only (cannot mutate tickets or email customers) |
| **Zendesk Triage** (`zendesk_triage`) | All 10 read tools + `ZendeskAddInternalNote`, `ZendeskUpdateTicket` | `state.read`, `state.write` | Approval-gated internal triage only — **cannot** send public customer replies |
| **Zendesk Support Agent** (`zendesk_agent` / `preset.operator`) | All 10 read tools + `ZendeskAddInternalNote`, `ZendeskUpdateTicket`, `ZendeskCreateTicket`, `ZendeskPostPublicReply` | `state.read`, `state.write` | `approval.required: true` on all 4 write tools; `ZendeskPostPublicReply` double-gated by `confirm: true` and `allow_public_replies: true` |

## Automation sources and sink

- **Zendesk Tickets source** (`kickside.zendesk.source:tickets`): `kickside.data:pullable` source with cursor pagination, `backfill_since`, and reconcile keys for Work, CRM, Dashboards, and SLA alerting pipelines.
- **Zendesk Help Center Articles source** (`kickside.zendesk.source:help_center_articles`): `kickside.data:pullable` source tagged `class: [kickside.docs]` that converts Help Center HTML to clean Markdown so articles sync straight into **KB10**.
- **Zendesk Ticket Internal Note sink** (`kickside.zendesk.sink:ticket_note`): `kickside.data:writable` sink that appends private internal triage notes (`public: false`) only — public replies are unconditionally forbidden.

## Consuming `kickside.zendesk:client` from downstream modules

```lua
local component = require("component")

local client, err = component.open(connection_id, component.ACCESS.READ, "kickside.zendesk:client")
local tickets, list_err = client:list_tickets({ per_page = 25 })
```

For mutating calls (`create_ticket`, `add_internal_note`, `post_public_reply`, `update_ticket`), open the connection with `component.ACCESS.WRITE`. The server enforces component `WRITE` access, `access_mode == "read_write"`, optional `allowed_group_ids`, and (for public replies) `allow_public_replies == true` + `confirm == true`.

## Security guarantees

- **Strict HTTPS:443 `*.zendesk.com` origin guard:** Outbound HTTP functions attach `deny_private_http` and `deny_plain_http`, while `url_guard` enforces `https:443` `*.zendesk.com`, strict subdomain syntax `^[a-z0-9][a-z0-9-]*$`, and rejects userinfo, fragments, and path traversal.
- **Basic Auth & 5xx body redaction:** Raw API tokens, Base64 Basic Auth credentials, and upstream 5xx response bodies are redacted before returning errors.
- **Least-privilege exact-ID policies:** `module_access`, `module_runtime`, `reader_tools`, and `operator_tools` enumerate every entry ID explicitly with zero `*` wildcards.

### Instance endpoints

| Requirement | Default |
| --- | --- |
| [`kickside.zendesk:endpoint_api`](src/_index.yaml) | `https://{subdomain}.zendesk.com` |

## Development

```sh
make -C zendesk lockrefresh
make -C zendesk lint test
make -C zendesk test-pg
```

See [src/README.md](src/README.md) for registry entries, contracts, attached docs, and security policies.
