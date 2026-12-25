<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# Microsoft 365

Connect Microsoft 365 (Outlook Mail, Calendar, and OneDrive) to your KickSide agents via Microsoft Graph v1.0.

## Install

1. Install `kickside/microsoft` from **System → Modules**.
2. In **Settings → Integrations → Microsoft 365**, configure your Microsoft Entra ID app credentials (client ID, client secret, and optional tenant: `common`, `organizations`, `consumers`, domain, or tenant GUID), or connect with a scoped Graph access token directly in **Connections**.

## Capabilities

- **Microsoft 365 Reader** (`microsoft_reader` / `MicrosoftRead`, `state.read`): profile, mail folders, search/list/read Outlook emails & attachments, list calendars & events, list/search/get OneDrive files.
- **Microsoft 365 Operator** (`microsoft_operator` / `MicrosoftWrite`, `state.read` + `state.write`, approval required): send Outlook email, create drafts, move messages, create/update/delete Calendar events.
- **Mailbox Driver methods** (`kickside.microsoft.mailbox:*`): implements all 7 `kickside.mailbox:driver` operations (`describe`, `list_folders`, `search`, `get_messages`, `get_thread`, `get_attachment`, `changes` with Graph delta links and UTF-8 safe body truncation).

## License

[KickSide Community License 1.0](https://github.com/kicksideai/providers/blob/main/LICENSE.md)
