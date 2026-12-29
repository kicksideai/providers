<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# Notion Connector Guide

Connect Notion workspaces (API version `2025-09-03`) to KickSide agents, MCP clients, Workflows, KB10, and Dashboards using native Wippy HTTP — no host SDK or external binaries required.

## Authentication & Sharing

1. **Notion OAuth 2.0 (recommended):**
   - Configure `client_id` and `client_secret` (stored with `read_access: admin`) in **Settings → Integrations → Notion**.
   - Authorize the workspace in **Connections**; users choose which pages and databases to share during OAuth consent.
2. **Internal Integration Token (`kickside.notion.connection:connection`):**
   - Provide an integration token (`ntn_...` or `secret_...`) stored in encrypted `secret_fields` (`[api_key]`).
   - Share each target page or database with the integration in Notion (**••• → Connections**).
   - Under Notion API `2025-09-03`, databases (containers) and data sources (queryable tables) use separate endpoints and IDs (`get_database` vs. `get_data_source` / `query_data_source`).

## Role-Tiered Agent Traits & MCP Presets

Attach the least-privilege trait via `kickside-connection-trait-picker`:

| Trait ID | Title | Scope | Tools |
|---|---|---|---|
| `kickside.notion.traits:reader` | Notion Reader | Read-only across 17 operations (search, pages, Markdown, blocks, databases, data sources, comments, users, uploads) | `NotionRead` |
| `kickside.notion.traits:writer` | Notion Writer | Approval-gated writes across 17 operations (pages, Markdown updates, blocks, databases, data sources, comments, uploads, move) | `NotionWrite` |
| `kickside.notion.traits:manager` | Notion Manager | Combined read + approval-gated writes | `NotionRead`, `NotionWrite` |

External MCP credentials can mint directly against:
- `kickside.notion.traits:preset.reader` — `NotionRead` (`state.read`)
- `kickside.notion.traits:preset.operator` — `NotionRead` + `NotionWrite` (`state.read`, `state.write`)

## Approval Boundaries & Security

- **Approval gating:** `kickside.notion.traits:write_tool` (`NotionWrite`) declares `meta.approval: { required: true, approve_all: true }`. Every mutation (creating/updating/moving pages, updating Markdown, appending/updating/deleting blocks or comments, creating/updating databases or data sources, file uploads) pauses for explicit human approval in KickSide Inbox and requires `WRITE` access on the Notion connection component.
- **Egress & schema hardening:** Every outbound HTTP function attaches `deny_private_http` and `deny_plain_http`. Tool schemas strictly validate each action's parameters (`additionalProperties: false`) before credentials are resolved.
- **Exact-ID policies:** `module_access` and `module_runtime` enumerate exact entry IDs with zero wildcard grants.

## Larger-System Composability

### Typed Client Contract (`kickside.notion:client`)

Workflows and downstream modules open `kickside.notion:client` bound on `kickside.notion.connection:connection` (`context_required: [component_id]`) to invoke `search`, `get_page`, `get_page_markdown`, `query_data_source`, `list_block_children`, `create_page`, `update_page`, `update_page_markdown`, `append_block_children`, `create_comment`, `run_read`, or `run_write` without touching tokens.

### Automation Sources (`kickside.data:pullable`)

| Port ID | Description | Sync Behavior |
|---|---|---|
| `kickside.notion.source:pages` | Notion Pages | Paginated search sorted by `last_edited_time`, emits archived/trashed pages as `op: "delete"`, reconciles via `pull_pages_keys` |
| `kickside.notion.source:data_source_items` | Notion Data Source Items | Paginated `query_data_source` for a configured `data_source_id`, reconciles via `pull_data_source_items_keys` |

## KickSide Recipes

- **KB10 Wiki Mirror:** Connect `kickside.notion.source:pages` to a Data Sync targeting KB10 (and enrich with `kickside.notion:client.get_page_markdown` in a Workflow) to keep Notion handbooks searchable inside KickSide.
- **Inbox-Reviewed Documentation Editor:** Attach `kickside.notion.traits:manager` to an agent so it searches existing specs with `NotionRead` and proposes page updates via `NotionWrite` routed through human approval.
- **Structured Dashboards:** Sync a Notion CRM, roadmap, or incident tracker via `kickside.notion.source:data_source_items` into KickSide Dashboards.
- **Automated Meeting Notes:** Trigger a Workflow after a call transcript finishes to open `kickside.notion:client.create_page` and publish structured notes directly to a Notion data source.
