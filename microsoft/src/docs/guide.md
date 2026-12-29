<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# Microsoft 365 Connector Guide

Connect Outlook Mail, Outlook Calendar, and OneDrive to KickSide agents, MCP clients, Workflows, KB10, and Dashboards over Microsoft Graph v1.0.

## Authentication & Scopes

Microsoft 365 supports two authentication modes — neither requires host binaries or external SDKs:

1. **Microsoft Entra ID OAuth 2.0 (recommended):**
   - Register a web application in Microsoft Entra ID with PKCE (`S256`).
   - Grant delegated Microsoft Graph permissions according to your least-privilege need:
     - `User.Read`, `openid`, `profile`, `email`, `offline_access` — sign-in, profile, and refresh tokens
     - `Mail.ReadWrite` — read, search, draft, and move Outlook messages
     - `Mail.Send` — send email through Outlook
     - `Calendars.ReadWrite` — read, create, update, and delete Calendar events
     - `Files.ReadWrite` — read and search OneDrive files
   - Configure `client_id`, `client_secret` (stored with `read_access: admin`), and `tenant` (`common`, `organizations`, `consumers`, verified domain, or tenant GUID) in **Settings → Integrations → Microsoft 365**.
   - Authorize accounts in **Connections**.
2. **Direct Access Token (`kickside.microsoft.connection:connection`):**
   - Provide a scoped Microsoft Graph access token stored in encrypted `secret_fields` (`[access_token]`).

## Role-Tiered & Domain-Scoped Traits

Attach only the minimum capability an agent needs via `kickside-connection-trait-picker`:

- **Microsoft 365 Reader** (`kickside.microsoft.traits:reader`) — Read-only across Mail, Calendar, and OneDrive via `MicrosoftRead`.
- **Microsoft 365 Mail Reader** (`kickside.microsoft.traits:mail_reader`) — Read-only, strictly enforced to Mail actions via `MicrosoftMailRead`.
- **Microsoft 365 Calendar Reader** (`kickside.microsoft.traits:calendar_reader`) — Read-only, strictly enforced to Calendar actions via `MicrosoftCalendarRead`.
- **Microsoft 365 OneDrive Reader** (`kickside.microsoft.traits:files_reader`) — Read-only, strictly enforced to OneDrive actions via `MicrosoftFilesRead`.
- **Microsoft 365 Operator** (`kickside.microsoft.traits:operator`) — Approval-gated Mail and Calendar writes via `MicrosoftWrite`.
- **Microsoft 365 Manager** (`kickside.microsoft.traits:manager`) — Combined read (`MicrosoftRead`) plus approval-gated writes (`MicrosoftWrite`).

## MCP Presets

External MCP credentials can be minted directly against these registry presets (`meta.type: mcp.preset`):

- `kickside.microsoft.mcp:reader` — `MicrosoftRead` (`state.read`)
- `kickside.microsoft.mcp:operator` — `MicrosoftRead` + `MicrosoftWrite` (`state.read`, `state.write`)
- `kickside.microsoft.mcp:mail_reader` — `MicrosoftMailRead` (`state.read`)
- `kickside.microsoft.mcp:calendar_reader` — `MicrosoftCalendarRead` (`state.read`)
- `kickside.microsoft.mcp:files_reader` — `MicrosoftFilesRead` (`state.read`)

## Approval Boundaries & Security

- **Approval gating:** `kickside.microsoft.traits:write_tool` (`MicrosoftWrite`) declares `meta.approval: { required: true, approve_all: true }`. Every `send_mail`, `create_draft`, `move_message`, `create_event`, `update_event`, and `delete_event` call pauses for explicit human approval in KickSide Inbox before execution and requires `WRITE` access on the connection component.
- **Egress & SSRF protection:** Outbound HTTP functions enforce `deny_private_http` and `deny_plain_http`, pin HTTPS origins to `https://graph.microsoft.com/v1.0` (or the host-configured `kickside.microsoft:endpoint_api`), reject userinfo/control chars/path traversal, and scrub bearer tokens from all error payloads.
- **Exact-ID policies:** `module_access` and `module_runtime` enumerate exact entry IDs with zero wildcard grants.

## Larger-System Composability

### Typed Client Contract (`kickside.microsoft:client`)

Workflows and downstream modules open `kickside.microsoft:client` against an access-token Microsoft 365 connection component (`kickside.microsoft.connection:connection`, `context_required: [component_id]`) to invoke `get_profile`, `list_mail_folders`, `list_messages`, `get_message`, `list_calendars`, `list_events`, `get_event`, `list_drive_items`, `search_drive`, `get_drive_item`, `send_mail`, `create_draft`, `move_message`, `create_event`, `update_event`, `delete_event`, `run_read`, or `run_write` without ever handling tokens. Note that OAuth-only connections (`kickside.microsoft.oauth:provider`) bind `kickside.oauth:oauth_connection` and are consumed via the agent traits, MCP presets, mailbox driver, and pullable Automation Sources rather than direct `kickside.microsoft:client` contract opening.

### Automation Sources (`kickside.data:pullable`)

- **Outlook Mail Messages** (`kickside.microsoft.source:messages`) — Uses Graph delta links (`@odata.nextLink` / `@odata.deltaLink`), versions `dedup_key` by `lastModifiedDateTime`, and emits `@removed` tombstones as `op: "delete"`.
- **Outlook Calendar Events** (`kickside.microsoft.source:events`) — Cursor-paginated events with optional `calendar_id` and `$filter`, versioned by `lastModifiedDateTime`.
- **OneDrive Files** (`kickside.microsoft.source:drive_items`) — Cursor-paginated items in root or a selected `folder_id`, versioned by `lastModifiedDateTime`.

## KickSide Recipes

- **KB10 Knowledge Sync:** Connect `kickside.microsoft.source:drive_items` or `messages` to a Data Sync pipeline targeting KB10 to index project docs and important threads automatically.
- **Inbox-Reviewed Executive Assistant:** Grant an agent `kickside.microsoft.traits:manager` (or `mail_reader` + `operator`) so it reads incoming threads and calendar availability autonomously, then routes draft/send/invite proposals through KickSide Inbox approval.
- **Workflow Triage:** Schedule a Workflow that opens `kickside.microsoft:client`, inspects new messages in a support folder, classifies priority, and creates follow-up tasks or calendar reminders.
- **Operational Dashboards:** Bind `kickside.microsoft.source:events` and `messages` to Dashboard data tables to track meeting load, unread inbox backlog, and shared OneDrive deliverables.
