<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# kickside/microsoft

Connect Outlook Mail, Outlook Calendar, and OneDrive to KickSide agents, MCP clients, Workflows, KB10, and Dashboards via Microsoft Graph v1.0.

## Quick start

1. Register an app in Microsoft Entra ID with delegated permissions: `User.Read`, `Mail.ReadWrite`, `Mail.Send`, `Calendars.ReadWrite`, `Files.ReadWrite`, and `offline_access`.
2. Add your Entra application client ID, client secret (`read_access: admin`), and tenant (`common`, `organizations`, `consumers`, verified domain, or GUID) in **Settings → Integrations → Microsoft 365**.
3. Authorize an account in **Connections** (or supply a scoped Microsoft Graph access token).
4. Attach the least-privilege trait to your agent:
   - **Microsoft 365 Reader** (`kickside.microsoft.traits:reader`) — read-only across Mail, Calendar, and OneDrive
   - **Microsoft 365 Mail Reader** (`kickside.microsoft.traits:mail_reader`) — read-only, strictly scoped to Outlook Mail
   - **Microsoft 365 Calendar Reader** (`kickside.microsoft.traits:calendar_reader`) — read-only, strictly scoped to Calendar
   - **Microsoft 365 OneDrive Reader** (`kickside.microsoft.traits:files_reader`) — read-only, strictly scoped to OneDrive
   - **Microsoft 365 Operator** (`kickside.microsoft.traits:operator`) — approval-gated Mail & Calendar writes
   - **Microsoft 365 Manager** (`kickside.microsoft.traits:manager`) — combined read + approval-gated writes

## MCP Presets & Composability

- **MCP Presets (`meta.type: mcp.preset`):** `kickside.microsoft.mcp:reader`, `operator`, `mail_reader`, `calendar_reader`, and `files_reader` — each pinned to exact `meta.tool_ids`.
- **Typed Client Contract:** `kickside.microsoft:client` bound on `kickside.microsoft.connection:connection` so Workflows and downstream modules call Graph safely without reading tokens.
- **Automation Sources (`kickside.data:pullable`):** `kickside.microsoft.source:messages` (delta-cursored Mail with delete tombstones), `kickside.microsoft.source:events` (Calendar), and `kickside.microsoft.source:drive_items` (OneDrive) for KB10, Workflows, and Dashboards.
- **In-App Guide:** Published as `kickside.microsoft.docs:guide` (`connectors/microsoft/guide.md`).

## Privacy & Security

- Outbound HTTP functions enforce `deny_private_http` and `deny_plain_http` and pin requests to HTTPS Microsoft Graph origins (`graph.microsoft.com` unless overridden by host requirements).
- OAuth secrets (`client_secret`, `client_id`) require `read_access: admin`; connection tokens remain inside encrypted `secret_fields` and are redacted from all errors.
- Every mutating tool action (`send_mail`, `create_draft`, `move_message`, `create_event`, `update_event`, `delete_event`) requires explicit human approval (`meta.approval: { required: true, approve_all: true }`) and component `WRITE` access.
- Security policies (`module_access`, `module_runtime`) use exact entry IDs with zero wildcard grants.

## License

[KickSide Community License 1.0](https://github.com/kicksideai/providers/blob/main/LICENSE.md)
