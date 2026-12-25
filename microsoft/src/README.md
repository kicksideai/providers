<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# Microsoft 365

Connect Outlook Mail, Calendar, and OneDrive to your agents through Microsoft Graph v1.0.

## Quick start

1. Register an app in Microsoft Entra ID with delegated permissions: `User.Read`, `Mail.ReadWrite`, `Mail.Send`, `Calendars.ReadWrite`, `Files.ReadWrite`, and `offline_access`.
2. Add your Entra application client ID, client secret, and tenant (`common`, `organizations`, `consumers`, domain, or GUID) in **Settings → Integrations → Microsoft 365**.
3. Authorize an account in **Connections** (or supply a scoped Graph access token).
4. Grant agents **Microsoft 365 Reader** for read-only access or **Microsoft 365 Operator** for approval-gated writes.

## Privacy & Security

- Outbound requests are restricted to HTTPS Microsoft Graph endpoints (`graph.microsoft.com` unless overridden by host requirements).
- Access tokens remain inside connection secrets and are redacted from error messages.
- Mutating operations (`send_mail`, `create_draft`, `move_message`, `create_event`, `update_event`, `delete_event`) require explicit approval.

## License

[KickSide Community License 1.0](https://github.com/kicksideai/providers/blob/main/LICENSE.md)
